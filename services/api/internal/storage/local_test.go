package storage

import (
	"errors"
	"io"
	"os"
	"path/filepath"
	"testing"
)

func TestLocalStorageServesFileAndBlocksTraversal(t *testing.T) {
	dir := t.TempDir()
	bookPath := filepath.Join(dir, "books", "b1", "v1")
	if err := os.MkdirAll(bookPath, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(bookPath, "book.db.zst"), []byte("hello"), 0o644); err != nil {
		t.Fatal(err)
	}

	st, err := NewLocalStorage(dir)
	if err != nil {
		t.Fatal(err)
	}

	rc, size, err := st.Open("books/b1/v1/book.db.zst")
	if err != nil {
		t.Fatalf("expected open to succeed, got %v", err)
	}
	defer rc.Close()
	data, _ := io.ReadAll(rc)
	if size != 5 || string(data) != "hello" {
		t.Fatalf("unexpected content: size=%d data=%q", size, data)
	}

	for _, badKey := range []string{"../secret.txt", "/etc/passwd", "books/../../secret"} {
		if _, _, err := st.Open(badKey); !errors.Is(err, ErrInvalidKey) {
			t.Fatalf("expected ErrInvalidKey for %q, got %v", badKey, err)
		}
	}
}
