package storage

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestServeArtifactWithRangeHandles206_200_412_416(t *testing.T) {
	dir := t.TempDir()
	bookDir := filepath.Join(dir, "books", "b1", "v1")
	if err := os.MkdirAll(bookDir, 0o755); err != nil {
		t.Fatal(err)
	}
	content := []byte("0123456789abcdef")
	if err := os.WriteFile(filepath.Join(bookDir, "book.db.zst"), content, 0o644); err != nil {
		t.Fatal(err)
	}

	st, err := NewLocalStorage(dir)
	if err != nil {
		t.Fatal(err)
	}

	// 1. Initial full request returns strong ETag + Accept-Ranges
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/books/books/b1/v1/book.db.zst", nil)
	ServeArtifactWithRange(rec, req, st, "books/b1/v1/book.db.zst")
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	etag := rec.Header().Get("ETag")
	if len(etag) < 4 || etag[0] != '"' || etag[len(etag)-1] != '"' {
		t.Fatalf("expected strong quoted ETag, got %q", etag)
	}
	if rec.Header().Get("Accept-Ranges") != "bytes" {
		t.Fatalf("expected Accept-Ranges: bytes, got %q", rec.Header().Get("Accept-Ranges"))
	}

	// 2. Matching If-Range + Range returns 206 Partial Content with Content-Range & ETag
	rec206 := httptest.NewRecorder()
	req206 := httptest.NewRequest(http.MethodGet, "/books/books/b1/v1/book.db.zst", nil)
	req206.Header.Set("Range", "bytes=8-")
	req206.Header.Set("If-Range", etag)
	ServeArtifactWithRange(rec206, req206, st, "books/b1/v1/book.db.zst")
	if rec206.Code != http.StatusPartialContent {
		t.Fatalf("expected 206, got %d", rec206.Code)
	}
	if rec206.Header().Get("Content-Range") != "bytes 8-15/16" {
		t.Fatalf("unexpected Content-Range: %q", rec206.Header().Get("Content-Range"))
	}
	if rec206.Body.String() != "89abcdef" {
		t.Fatalf("unexpected partial body: %q", rec206.Body.String())
	}

	// 3. Mismatched If-Range returns full 200 OK replacement
	rec200 := httptest.NewRecorder()
	req200 := httptest.NewRequest(http.MethodGet, "/books/books/b1/v1/book.db.zst", nil)
	req200.Header.Set("Range", "bytes=8-")
	req200.Header.Set("If-Range", `"stale-etag"`)
	ServeArtifactWithRange(rec200, req200, st, "books/b1/v1/book.db.zst")
	if rec200.Code != http.StatusOK {
		t.Fatalf("expected 200 on stale If-Range, got %d", rec200.Code)
	}
	if rec200.Body.String() != string(content) {
		t.Fatalf("expected full body on 200 replacement, got %q", rec200.Body.String())
	}

	// 4. Mismatched If-Match returns 412 Precondition Failed
	rec412 := httptest.NewRecorder()
	req412 := httptest.NewRequest(http.MethodGet, "/books/books/b1/v1/book.db.zst", nil)
	req412.Header.Set("If-Match", `"stale-etag"`)
	ServeArtifactWithRange(rec412, req412, st, "books/b1/v1/book.db.zst")
	if rec412.Code != http.StatusPreconditionFailed {
		t.Fatalf("expected 412, got %d", rec412.Code)
	}

	// 5. Out-of-bounds Range returns 416 Range Not Satisfiable
	rec416 := httptest.NewRecorder()
	req416 := httptest.NewRequest(http.MethodGet, "/books/books/b1/v1/book.db.zst", nil)
	req416.Header.Set("Range", "bytes=999-")
	req416.Header.Set("If-Range", etag)
	ServeArtifactWithRange(rec416, req416, st, "books/b1/v1/book.db.zst")
	if rec416.Code != http.StatusRequestedRangeNotSatisfiable {
		t.Fatalf("expected 416, got %d", rec416.Code)
	}
	if rec416.Header().Get("Content-Range") != "bytes */16" {
		t.Fatalf("unexpected 416 Content-Range: %q", rec416.Header().Get("Content-Range"))
	}
}

func TestServeArtifactWithRangeImageContentTypes(t *testing.T) {
	dir := t.TempDir()
	bookDir := filepath.Join(dir, "books", "mj-268", "ed-1", "v1")
	if err := os.MkdirAll(bookDir, 0o755); err != nil {
		t.Fatal(err)
	}
	cases := []struct {
		name string
		want string
	}{
		{"cover.jpg", "image/jpeg"},
		{"cover.jpeg", "image/jpeg"},
		{"cover.png", "image/png"},
		{"cover.webp", "image/webp"},
		{"book.pdf", "application/pdf"},
	}
	st, err := NewLocalStorage(dir)
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range cases {
		if err := os.WriteFile(filepath.Join(bookDir, tc.name), []byte("stub"), 0o644); err != nil {
			t.Fatal(err)
		}
		key := "books/mj-268/ed-1/v1/" + tc.name
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/books/"+key, nil)
		ServeArtifactWithRange(rec, req, st, key)
		if rec.Code != http.StatusOK {
			t.Fatalf("%s: expected 200, got %d", tc.name, rec.Code)
		}
		if got := rec.Header().Get("Content-Type"); got != tc.want {
			t.Fatalf("%s: expected Content-Type %q, got %q", tc.name, tc.want, got)
		}
	}
}
