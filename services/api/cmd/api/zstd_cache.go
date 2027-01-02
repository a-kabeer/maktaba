package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

type dbArtifactMeta struct {
	URL               string `json:"url"`
	Sha256Zst         string `json:"sha256_zst"`
	Sha256Raw         string `json:"sha256_raw"`
	CompressedBytes   int64  `json:"compressed_bytes"`
	UncompressedBytes int64  `json:"uncompressed_bytes"`
}

type flightCall struct {
	wg   sync.WaitGroup
	path string
	err  error
}

type cachedDBEntry struct {
	key      string
	path     string
	size     int64
	lastUsed time.Time
}

// BookDBCache decompresses edition-scoped `book.db.zst` files on demand with:
//   - version-aware cache key (book_id/edition_id/version/sha256_zst)
//   - singleflight deduplication per key
//   - SHA-256 integrity verification on both compressed and raw bytes
//   - atomic temp-file + rename writes
//   - bounded LRU eviction by total bytes and entry count
type BookDBCache struct {
	dir        string
	maxBytes   int64
	maxEntries int

	mu        sync.Mutex
	entries   map[string]*cachedDBEntry
	totalSize int64
	inflight  map[string]*flightCall
}

func NewBookDBCache(dir string, maxBytes int64, maxEntries int) *BookDBCache {
	if dir == "" {
		dir = filepath.Join(os.TempDir(), "maktaba-bookdb-cache")
	}
	if maxBytes <= 0 {
		maxBytes = 256 * 1024 * 1024 // 256 MiB bounded default
	}
	if maxEntries <= 0 {
		maxEntries = 64
	}
	return &BookDBCache{
		dir:        dir,
		maxBytes:   maxBytes,
		maxEntries: maxEntries,
		entries:    make(map[string]*cachedDBEntry),
		inflight:   make(map[string]*flightCall),
	}
}

var (
	defaultBookDBCacheOnce sync.Once
	defaultBookDBCache     *BookDBCache
)

func getBookDBCache() *BookDBCache {
	defaultBookDBCacheOnce.Do(func() {
		dir := os.Getenv("BOOK_DB_CACHE_DIR")
		defaultBookDBCache = NewBookDBCache(dir, 256*1024*1024, 64)
	})
	return defaultBookDBCache
}

func parseDBArtifactMeta(raw json.RawMessage) (dbArtifactMeta, error) {
	if len(raw) == 0 || string(raw) == "null" {
		return dbArtifactMeta{}, errors.New("missing db_artifact")
	}
	var m dbArtifactMeta
	if err := json.Unmarshal(raw, &m); err != nil {
		return dbArtifactMeta{}, err
	}
	return m, nil
}

func (c *BookDBCache) cacheKey(bookID, editionID string, version int, shaZst string) string {
	return fmt.Sprintf("%s__%s__v%d__%s", bookID, editionID, version, shaZst)
}

func (c *BookDBCache) GetOrDecompress(zstPath, bookID, editionID string, version int, meta dbArtifactMeta) (string, error) {
	key := c.cacheKey(bookID, editionID, version, meta.Sha256Zst)

	// Fast path: cache hit
	c.mu.Lock()
	if ent, ok := c.entries[key]; ok {
		if st, err := os.Stat(ent.path); err == nil && st.Size() == ent.size {
			ent.lastUsed = time.Now()
			path := ent.path
			c.mu.Unlock()
			return path, nil
		}
		c.totalSize -= ent.size
		delete(c.entries, key)
	}
	// Singleflight deduplication
	if call, ok := c.inflight[key]; ok {
		c.mu.Unlock()
		call.wg.Wait()
		return call.path, call.err
	}
	call := &flightCall{}
	call.wg.Add(1)
	c.inflight[key] = call
	c.mu.Unlock()

	path, size, err := c.decompressAtomic(zstPath, key, meta)

	c.mu.Lock()
	delete(c.inflight, key)
	if err == nil {
		c.entries[key] = &cachedDBEntry{
			key:      key,
			path:     path,
			size:     size,
			lastUsed: time.Now(),
		}
		c.totalSize += size
		c.evictLocked()
	}
	call.path = path
	call.err = err
	call.wg.Done()
	c.mu.Unlock()
	return path, err
}

func runZstdDecompress(zstPath, tmpOutPath string) error {
	if custom := strings.TrimSpace(os.Getenv("ZSTD_BIN")); custom != "" {
		cmd := exec.Command(custom, "-d", "-f", "-o", tmpOutPath, zstPath)
		if out, err := cmd.CombinedOutput(); err != nil {
			return fmt.Errorf("zstd decompress failed: %w (%s)", err, strings.TrimSpace(string(out)))
		}
		return nil
	}
	if zstdPath, err := exec.LookPath("zstd"); err == nil {
		cmd := exec.Command(zstdPath, "-d", "-f", "-o", tmpOutPath, zstPath)
		if out, err := cmd.CombinedOutput(); err != nil {
			return fmt.Errorf("zstd decompress failed: %w (%s)", err, strings.TrimSpace(string(out)))
		}
		return nil
	}
	ingestBin := strings.TrimSpace(os.Getenv("MAKTABA_INGEST_BIN"))
	if ingestBin == "" {
		ingestBin = "maktaba-ingest"
	}
	if path, err := exec.LookPath(ingestBin); err == nil {
		cmd := exec.Command(path, "decompress", "--input", zstPath, "--output", tmpOutPath)
		if out, err := cmd.CombinedOutput(); err != nil {
			return fmt.Errorf("maktaba-ingest decompress failed: %w (%s)", err, strings.TrimSpace(string(out)))
		}
		return nil
	}
	return errors.New("no zstd decompressor available (install zstd or set ZSTD_BIN/MAKTABA_INGEST_BIN)")
}

func (c *BookDBCache) decompressAtomic(zstPath, key string, meta dbArtifactMeta) (string, int64, error) {
	if err := os.MkdirAll(c.dir, 0o700); err != nil {
		return "", 0, err
	}
	finalPath := filepath.Join(c.dir, key+".db")
	// Reuse existing verified cached file across restarts.
	if meta.Sha256Raw != "" {
		if existingSize, ok := verifyCacheFileSHA256(finalPath, meta.Sha256Raw); ok {
			return finalPath, existingSize, nil
		}
	}

	// Verify compressed file hash before decompressing (fail-closed).
	if meta.Sha256Zst != "" {
		if _, ok := verifyCacheFileSHA256(zstPath, meta.Sha256Zst); !ok {
			return "", 0, fmt.Errorf("db.zst sha256 mismatch for %s", key)
		}
	}

	tmpFile, err := os.CreateTemp(c.dir, key+".tmp.*")
	if err != nil {
		return "", 0, err
	}
	tmpPath := tmpFile.Name()
	_ = tmpFile.Close()
	cleanup := true
	defer func() {
		if cleanup {
			_ = os.Remove(tmpPath)
		}
	}()

	if err := runZstdDecompress(zstPath, tmpPath); err != nil {
		return "", 0, err
	}

	rawSize, rawOK := verifyCacheFileSHA256(tmpPath, meta.Sha256Raw)
	if meta.Sha256Raw != "" && !rawOK {
		return "", 0, fmt.Errorf("decompressed db sha256 mismatch for %s", key)
	}
	if meta.Sha256Raw == "" {
		st, err := os.Stat(tmpPath)
		if err != nil {
			return "", 0, err
		}
		rawSize = st.Size()
	}

	if err := os.Rename(tmpPath, finalPath); err != nil {
		_ = os.Remove(finalPath)
		if err2 := os.Rename(tmpPath, finalPath); err2 != nil {
			return "", 0, err2
		}
	}
	cleanup = false
	return finalPath, rawSize, nil
}

func (c *BookDBCache) evictLocked() {
	if c.totalSize <= c.maxBytes && len(c.entries) <= c.maxEntries {
		return
	}
	items := make([]*cachedDBEntry, 0, len(c.entries))
	for _, e := range c.entries {
		items = append(items, e)
	}
	sort.Slice(items, func(i, j int) bool {
		return items[i].lastUsed.Before(items[j].lastUsed)
	})
	for _, e := range items {
		if c.totalSize <= c.maxBytes && len(c.entries) <= c.maxEntries {
			break
		}
		_ = os.Remove(e.path)
		c.totalSize -= e.size
		delete(c.entries, e.key)
	}
}

func verifyCacheFileSHA256(path, wantHex string) (int64, bool) {
	f, err := os.Open(path)
	if err != nil {
		return 0, false
	}
	defer f.Close()
	h := sha256.New()
	n, err := io.Copy(h, f)
	if err != nil {
		return 0, false
	}
	if wantHex == "" {
		return n, true
	}
	return n, hex.EncodeToString(h.Sum(nil)) == wantHex
}
