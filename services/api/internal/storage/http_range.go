package storage

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
)

// ServeArtifactWithRange serves immutable book/catalog artifacts with strong ETag,
// If-Match (412), If-Range (206 vs full 200), and strict Range validation (416).
func ServeArtifactWithRange(w http.ResponseWriter, r *http.Request, store *LocalStorage, key string) {
	f, size, err := store.OpenFile(key)
	if err != nil {
		if errors.Is(err, ErrInvalidKey) {
			http.Error(w, "invalid book path", http.StatusBadRequest)
			return
		}
		http.Error(w, "book artifact not found", http.StatusNotFound)
		return
	}
	defer f.Close()

	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		http.Error(w, "failed to read artifact", http.StatusInternalServerError)
		return
	}
	if _, err := f.Seek(0, io.SeekStart); err != nil {
		http.Error(w, "failed to rewind artifact", http.StatusInternalServerError)
		return
	}
	strongETag := fmt.Sprintf("\"%s\"", hex.EncodeToString(h.Sum(nil)))

	contentType := "application/octet-stream"
	lowerKey := strings.ToLower(key)
	switch {
	case strings.HasSuffix(lowerKey, ".pdf"):
		contentType = "application/pdf"
	case strings.HasSuffix(lowerKey, ".jpg"), strings.HasSuffix(lowerKey, ".jpeg"):
		contentType = "image/jpeg"
	case strings.HasSuffix(lowerKey, ".png"):
		contentType = "image/png"
	case strings.HasSuffix(lowerKey, ".webp"):
		contentType = "image/webp"
	}
	w.Header().Set("Content-Type", contentType)
	w.Header().Set("Accept-Ranges", "bytes")
	w.Header().Set("ETag", strongETag)

	if ifMatch := strings.TrimSpace(r.Header.Get("If-Match")); ifMatch != "" {
		if ifMatch != "*" && ifMatch != strongETag {
			w.WriteHeader(http.StatusPreconditionFailed)
			return
		}
	}

	rangeHeader := strings.TrimSpace(r.Header.Get("Range"))
	if rangeHeader != "" {
		ifRange := strings.TrimSpace(r.Header.Get("If-Range"))
		// Per RFC 9110: if If-Range is present and does not strong-match ETag,
		// ignore Range and return full 200 OK replacement.
		if ifRange == "" || ifRange == strongETag {
			start, end, ok := parseSingleByteRange(rangeHeader, size)
			if !ok {
				w.Header().Set("Content-Range", fmt.Sprintf("bytes */%d", size))
				w.WriteHeader(http.StatusRequestedRangeNotSatisfiable)
				return
			}
			length := end - start + 1
			if _, err := f.Seek(start, io.SeekStart); err != nil {
				http.Error(w, "failed to seek artifact", http.StatusInternalServerError)
				return
			}
			w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", start, end, size))
			w.Header().Set("Content-Length", strconv.FormatInt(length, 10))
			w.WriteHeader(http.StatusPartialContent)
			if r.Method != http.MethodHead {
				_, _ = io.CopyN(w, f, length)
			}
			return
		}
	}

	w.Header().Set("Content-Length", strconv.FormatInt(size, 10))
	w.WriteHeader(http.StatusOK)
	if r.Method != http.MethodHead {
		_, _ = io.Copy(w, f)
	}
}

func parseSingleByteRange(header string, size int64) (int64, int64, bool) {
	if size <= 0 || !strings.HasPrefix(header, "bytes=") {
		return 0, 0, false
	}
	spec := strings.TrimSpace(strings.TrimPrefix(header, "bytes="))
	if strings.Contains(spec, ",") {
		return 0, 0, false
	}
	parts := strings.SplitN(spec, "-", 2)
	if len(parts) != 2 {
		return 0, 0, false
	}
	startStr := strings.TrimSpace(parts[0])
	endStr := strings.TrimSpace(parts[1])
	if startStr == "" {
		// Suffix range: bytes=-N
		suffix, err := strconv.ParseInt(endStr, 10, 64)
		if err != nil || suffix <= 0 {
			return 0, 0, false
		}
		if suffix > size {
			suffix = size
		}
		return size - suffix, size - 1, true
	}
	start, err := strconv.ParseInt(startStr, 10, 64)
	if err != nil || start < 0 || start >= size {
		return 0, 0, false
	}
	var end int64
	if endStr == "" {
		end = size - 1
	} else {
		end, err = strconv.ParseInt(endStr, 10, 64)
		if err != nil || end < start {
			return 0, 0, false
		}
		if end >= size {
			end = size - 1
		}
	}
	return start, end, true
}
