package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestHandleDictionaryLookupValidationAndEmptyQuery(t *testing.T) {
	t.Run("empty query returns empty hits without invoking binary", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/dictionary?q=", nil)
		rr := httptest.NewRecorder()
		handleDictionaryLookup(rr, req, "nonexistent-binary", t.TempDir())
		if rr.Code != http.StatusOK {
			t.Fatalf("status = %d, want 200", rr.Code)
		}
		var resp dictionaryResponse
		if err := json.Unmarshal(rr.Body.Bytes(), &resp); err != nil {
			t.Fatalf("invalid json: %v", err)
		}
		if resp.Mode != "exact" || len(resp.Hits) != 0 {
			t.Fatalf("unexpected response: %+v", resp)
		}
	})

	t.Run("invalid mode returns 400", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/dictionary?q=علم&mode=fuzzy", nil)
		rr := httptest.NewRecorder()
		handleDictionaryLookup(rr, req, "nonexistent-binary", t.TempDir())
		if rr.Code != http.StatusBadRequest {
			t.Fatalf("status = %d, want 400", rr.Code)
		}
	})

	t.Run("limit out of range returns 400", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/dictionary?q=علم&limit=99", nil)
		rr := httptest.NewRecorder()
		handleDictionaryLookup(rr, req, "nonexistent-binary", t.TempDir())
		if rr.Code != http.StatusBadRequest {
			t.Fatalf("status = %d, want 400", rr.Code)
		}
	})
}
