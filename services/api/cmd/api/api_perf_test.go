package main

import (
	"crypto/sha256"
	"encoding/hex"
	"os"
	"path/filepath"
	"sync"
	"testing"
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
