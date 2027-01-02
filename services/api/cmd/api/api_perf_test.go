package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"
)

func sha256HexBytes(b []byte) string {
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:])
}

func TestBookDBCacheDecompressVerifySingleflightAndEvict(t *testing.T) {
	// Use the real release maktaba-ingest decompress subcommand when present on this host.
	ingestBin := filepath.Join("..", "..", "..", "..", "target", "release", "maktaba-ingest.exe")
	if _, err := os.Stat(ingestBin); err != nil {
		ingestBin = filepath.Join("..", "..", "..", "..", "target", "release", "maktaba-ingest")
	}
	if _, err := os.Stat(ingestBin); err != nil {
		t.Skip("release maktaba-ingest binary not built; skipping local zstd decompression test")
	}
	t.Setenv("MAKTABA_INGEST_BIN", ingestBin)

	// Use real fixture if available (read-only), otherwise skip.
	realZst := `E:\Maktaba-Data\maktaba-final\books\mj-10\ed-1\v1\book.db.zst`
	zstBytes, err := os.ReadFile(realZst)
	if err != nil {
		t.Skip("real fixture book.db.zst not present on host")
	}
	meta := dbArtifactMeta{
		Sha256Zst:         "100fe8f5f3eeba3301687423075fd821b668fe67ee05b6dac4a9aabb96903e38",
		Sha256Raw:         "9071ef3a26f0aaeb8dd74a4c58c206814a4a8a05b377edffa4be7f3d5420a0bd",
		CompressedBytes:   int64(len(zstBytes)),
		UncompressedBytes: 163840,
	}

	dir := t.TempDir()
	cache := NewBookDBCache(filepath.Join(dir, "cache"), 1024*1024, 1)

	// 1. Concurrent singleflight decompression
	var wg sync.WaitGroup
	paths := make([]string, 8)
	errs := make([]error, 8)
	for i := 0; i < 8; i++ {
		wg.Add(1)
		go func(idx int) {
			defer wg.Done()
			paths[idx], errs[idx] = cache.GetOrDecompress(realZst, "mj-10", "ed-1", 1, meta)
		}(i)
	}
	wg.Wait()
	for i := 0; i < 8; i++ {
		if errs[i] != nil {
			t.Fatalf("goroutine %d failed: %v", i, errs[i])
		}
		if paths[i] != paths[0] {
			t.Fatalf("expected identical cached path, got %q vs %q", paths[i], paths[0])
		}
	}
	got, err := os.ReadFile(paths[0])
	if err != nil || int64(len(got)) != meta.UncompressedBytes || sha256HexBytes(got) != meta.Sha256Raw {
		t.Fatalf("decompressed mismatch: err=%v len=%d", err, len(got))
	}

	// 2. Hash mismatch fails closed
	badMeta := meta
	badMeta.Sha256Raw = "0000000000000000000000000000000000000000000000000000000000000000"
	if _, err := cache.GetOrDecompress(realZst, "mj-10-bad", "ed-1", 1, badMeta); err == nil {
		t.Fatalf("expected hash mismatch error")
	}

	// 3. Eviction enforces maxEntries=1
	if _, err := cache.GetOrDecompress(realZst, "mj-10-second", "ed-1", 1, meta); err != nil {
		t.Fatalf("second book decompress failed: %v", err)
	}
	cache.mu.Lock()
	count := len(cache.entries)
	cache.mu.Unlock()
	if count != 1 {
		t.Fatalf("expected cache count=1 after eviction, got %d", count)
	}
}

func TestFilterAndPaginateCatalogExcludesRestrictedAndSorts(t *testing.T) {
	cat := "فقہ"
	auth := "مصنف"
	resp := catalogBooksResponse{
		ManifestVersion: 5,
		Books: []catalogBookMetadata{
			{BookID: "b1", EditionID: "ed-1", Version: 1, Title: "الف", Language: "ur", BookFormat: "unicode", RightsStatus: "public_domain", CategoryName: &cat, AuthorName: &auth},
			{BookID: "b2", EditionID: "ed-1", Version: 1, Title: "ب", Language: "ar", BookFormat: "unicode", RightsStatus: "public_domain"},
			{BookID: "b3", EditionID: "ed-1", Version: 1, Title: "مخفی", Language: "ur", BookFormat: "unicode", RightsStatus: "restricted_hidden"},
			{BookID: "b4", EditionID: "ed-1", Version: 1, Title: "خالی", Language: "ur", BookFormat: "unicode", RightsStatus: ""},
		},
	}

	out, total := filterAndPaginateCatalog(resp, catalogFilterOptions{})
	if total != 2 || len(out.Books) != 2 {
		t.Fatalf("expected 2 public books, got total=%d len=%d", total, len(out.Books))
	}
	for _, b := range out.Books {
		if b.BookID == "b3" || b.BookID == "b4" {
			t.Fatalf("restricted/empty rights book leaked: %s", b.BookID)
		}
	}

	outUr, totalUr := filterAndPaginateCatalog(resp, catalogFilterOptions{Lang: "ur"})
	if totalUr != 1 || outUr.Books[0].BookID != "b1" {
		t.Fatalf("expected only b1 for lang=ur, got total=%d books=%+v", totalUr, outUr.Books)
	}

	outPage, totalPage := filterAndPaginateCatalog(resp, catalogFilterOptions{Limit: 1, Offset: 1, HasPagination: true})
	if totalPage != 2 || len(outPage.Books) != 1 || outPage.Books[0].BookID != "b2" {
		t.Fatalf("pagination mismatch: total=%d books=%+v", totalPage, outPage.Books)
	}
}

func TestBookDBCacheDoesNotEvictPinnedReader(t *testing.T) {
	ingestBin := filepath.Join("..", "..", "..", "..", "target", "release", "maktaba-ingest.exe")
	if _, err := os.Stat(ingestBin); err != nil {
		t.Skip("release maktaba-ingest binary not built")
	}
	t.Setenv("MAKTABA_INGEST_BIN", ingestBin)

	realZst := `E:\Maktaba-Data\maktaba-final\books\mj-10\ed-1\v1\book.db.zst`
	zstBytes, err := os.ReadFile(realZst)
	if err != nil {
		t.Skip("real fixture book.db.zst not present")
	}
	meta := dbArtifactMeta{
		Sha256Zst:         "100fe8f5f3eeba3301687423075fd821b668fe67ee05b6dac4a9aabb96903e38",
		Sha256Raw:         "9071ef3a26f0aaeb8dd74a4c58c206814a4a8a05b377edffa4be7f3d5420a0bd",
		CompressedBytes:   int64(len(zstBytes)),
		UncompressedBytes: 163840,
	}

	cache := NewBookDBCache(t.TempDir(), 1024*1024, 1)
	p1, release1, err := cache.Acquire(realZst, "mj-pin-1", "ed-1", 1, meta)
	if err != nil {
		t.Fatal(err)
	}
	// Evict pressure by acquiring a second entry while p1 is still pinned.
	_, release2, err := cache.Acquire(realZst, "mj-pin-2", "ed-1", 1, meta)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(p1); err != nil {
		t.Fatalf("pinned DB file was evicted while active reader held reference: %v", err)
	}
	release2()
	// Now release p1 -> deferred eviction MUST remove it immediately.
	release1()
	if _, err := os.Stat(p1); !os.IsNotExist(err) {
		t.Fatalf("expected evicted DB file to be removed once refCount dropped to 0")
	}
}

func TestSearchWorkerPoolBackpressureCancelAndRecovery(t *testing.T) {
	// 1. Backpressure rejects immediately when queueSlots are full.
	p := NewSearchWorkerPool("nonexistent-bin", "nonexistent-dir", 1, false)
	defer p.Close()
	for i := 0; i < cap(p.queueSlots); i++ {
		p.queueSlots <- struct{}{}
	}
	if _, err := p.QueryRaw(context.Background(), []byte(`{"query":"x"}`)); err != ErrSearchQueueFull {
		t.Fatalf("expected ErrSearchQueueFull, got %v", err)
	}
	for i := 0; i < cap(p.queueSlots); i++ {
		<-p.queueSlots
	}

	// 2. Cancelled context fails cleanly without spawning a worker.
	cctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := p.QueryRaw(cctx, []byte(`{"query":"x"}`)); err == nil {
		t.Fatalf("expected context cancellation error")
	}

	// 3. Crash recovery against real release maktaba-search binary & index.
	searchBin := filepath.Join("..", "..", "..", "..", "target", "release", "maktaba-search.exe")
	realIdx := `E:\Maktaba-Data\maktaba-final\tantivy_index\passages`
	if _, err := os.Stat(searchBin); err != nil {
		t.Skip("release maktaba-search binary not built")
	}
	if _, err := os.Stat(filepath.Join(realIdx, "meta.json")); err != nil {
		t.Skip("real tantivy index not present")
	}
	rp := NewSearchWorkerPool(searchBin, realIdx, 1, false)
	defer rp.Close()

	payload := []byte(`{"query":"حکمت","mode":"broad","include_total":false,"limit":3}`)
	if _, err := rp.Search(context.Background(), payload); err != nil {
		t.Fatalf("initial search failed: %v", err)
	}
	// Simulate sudden worker crash.
	rp.all[0].mu.Lock()
	rp.all[0].killLocked()
	rp.all[0].mu.Unlock()
	// Next query MUST auto-restart worker and succeed.
	out, err := rp.Search(context.Background(), payload)
	if err != nil || len(out.Hits) == 0 {
		t.Fatalf("worker failed to recover after crash: err=%v hits=%d", err, len(out.Hits))
	}
}

func TestSynthetic10kCatalogFilterAndPaginate(t *testing.T) {
	// SYNTHETIC data (not real books) to verify 10,000+ catalog scaling.
	const n = 10500
	books := make([]catalogBookMetadata, 0, n)
	for i := 0; i < n; i++ {
		lang := "ur"
		if i%10 == 0 {
			lang = "ar"
		}
		rights := "public_domain"
		if i%25 == 0 {
			rights = "restricted_hidden"
		}
		books = append(books, catalogBookMetadata{
			BookID:       fmt.Sprintf("syn-%05d", i),
			EditionID:    "ed-1",
			Version:      1,
			Title:        fmt.Sprintf("کتاب نمونہ %d", i),
			Language:     lang,
			BookFormat:   "unicode",
			RightsStatus: rights,
		})
	}
	resp := catalogBooksResponse{ManifestVersion: 99, Books: books}
	t0 := time.Now()
	out, total := filterAndPaginateCatalog(resp, catalogFilterOptions{Lang: "ur", Limit: 50, Offset: 100, HasPagination: true})
	elapsed := time.Since(t0)
	if len(out.Books) != 50 || total == 0 {
		t.Fatalf("unexpected 10k synthetic result: total=%d len=%d", total, len(out.Books))
	}
	t.Logf("SYNTHETIC 10,500-book catalog filter+paginate: total_public_ur=%d returned=%d elapsed=%v", total, len(out.Books), elapsed)
}

func TestIsPublicArtifactKeyAuthzAndPathTraversal(t *testing.T) {
	// Preload a deterministic cache entry without relying on external sqlite3.
	root := t.TempDir()
	manDir := filepath.Join(root, "manifests")
	if err := os.MkdirAll(manDir, 0o755); err != nil {
		t.Fatal(err)
	}
	manPath := filepath.Join(manDir, "catalog-v1.json")
	if err := os.WriteFile(manPath, []byte(`{"manifest_version":1,"books":[]}`), 0o600); err != nil {
		t.Fatal(err)
	}
	mSize, mMtime := statSig(manPath)
	cSize, cMtime := statSig(filepath.Join(root, "catalog", "catalog.db"))

	cache := &CatalogMemoryCache{
		entry: &catalogCacheEntry{
			key: catalogCacheKey{booksRoot: root, manifestSize: mSize, manifestMtime: mMtime, catalogSize: cSize, catalogMtime: cMtime},
			publicSet: map[catalogBookKey]struct{}{
				{BookID: "mj-10", EditionID: "ed-1"}: {},
			},
			publicVersionSet: map[catalogVersionKey]struct{}{
				{BookID: "mj-10", EditionID: "ed-1", Version: 1}: {},
			},
			publicBookIDs: []string{"mj-10"},
		},
	}

	allow := []string{
		"books/mj-10/ed-1/v1/cover.jpg",
		"books/mj-10/ed-1/v1/book.pdf",
		"books/mj-10/ed-1/v1/book.db.zst",
	}
	for _, k := range allow {
		if got, ok := cache.IsPublicArtifactKey(context.Background(), root, k); !ok || got != k {
			t.Fatalf("expected ALLOW for %q, got ok=%v key=%q", k, ok, got)
		}
	}

	deny := []string{
		"catalog/catalog.db",
		"books/mj-10/ed-1/v1/book.db",            // raw uncompressed DB denied
		"books/mj-10/ed-1/v2/cover.jpg",          // wrong version denied
		"books/mj-10/ed-2/v1/cover.jpg",          // wrong edition denied
		"books/hidden-1/ed-1/v1/book.pdf",        // restricted/unknown book denied
		"books/mj-10/ed-1/v1/../../hidden.pdf",   // traversal denied
		`books\mj-10\ed-1\v1\cover.jpg`,          // backslash denied
		"books/mj-10/ed-1/v1/secret.txt",         // unknown filename denied
		"books/mj-10/ed-1/v1/cover.jpg\x00.pdf",  // null byte denied
	}
	for _, k := range deny {
		if _, ok := cache.IsPublicArtifactKey(context.Background(), root, k); ok {
			t.Fatalf("expected DENY for %q, got ALLOW", k)
		}
	}
}
