package storage

import (
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
)

var (
	ErrInvalidKey = errors.New("invalid object key")
	ErrNotFound   = errors.New("object not found")
)

// ObjectStorage abstracts shared immutable book artifact access (local FS in Track A dev, R2 in prod).
type ObjectStorage interface {
	Open(key string) (io.ReadCloser, int64, error)
}

// LocalStorage serves immutable book artifacts from a local directory with strict path-traversal protection.
type LocalStorage struct {
	baseDir string
}

func NewLocalStorage(baseDir string) (*LocalStorage, error) {
	abs, err := filepath.Abs(baseDir)
	if err != nil {
		return nil, err
	}
	if err := os.MkdirAll(abs, 0o755); err != nil {
		return nil, err
	}
	return &LocalStorage{baseDir: abs}, nil
}

func (s *LocalStorage) resolve(key string) (string, error) {
	cleaned := strings.TrimSpace(strings.ReplaceAll(key, "\\", "/"))
	if cleaned == "" || strings.HasPrefix(cleaned, "/") || strings.Contains(cleaned, "..") {
		return "", ErrInvalidKey
	}
	full := filepath.Join(s.baseDir, filepath.FromSlash(cleaned))
	absFull, err := filepath.Abs(full)
	if err != nil {
		return "", ErrInvalidKey
	}
	rel, err := filepath.Rel(s.baseDir, absFull)
	if err != nil || rel == "." || strings.HasPrefix(rel, "..") {
		return "", ErrInvalidKey
	}
	return absFull, nil
}

func (s *LocalStorage) OpenFile(key string) (*os.File, int64, error) {
	full, err := s.resolve(key)
	if err != nil {
		return nil, 0, err
	}
	f, err := os.Open(full)
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return nil, 0, ErrNotFound
		}
		return nil, 0, err
	}
	info, err := f.Stat()
	if err != nil || info.IsDir() {
		_ = f.Close()
		return nil, 0, ErrNotFound
	}
	return f, info.Size(), nil
}

func (s *LocalStorage) Open(key string) (io.ReadCloser, int64, error) {
	return s.OpenFile(key)
}
