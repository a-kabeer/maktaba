package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

type fakeDatabasePinger struct{ err error }

func (f fakeDatabasePinger) Ping(context.Context) error { return f.err }

func TestHealthHandlerDoesNotExposeDatabaseErrorDetails(t *testing.T) {
	secretDetail := "dial tcp 10.0.0.7:5432: password authentication failed"
	res := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/health", nil)
	healthHandler(fakeDatabasePinger{err: errors.New(secretDetail)}).ServeHTTP(res, req)

	if res.Code != http.StatusServiceUnavailable {
		t.Fatalf("health status = %d, want 503", res.Code)
	}
	var body HealthResponse
	if err := json.Unmarshal(res.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if body.Error != "database unavailable" {
		t.Fatalf("health error = %q, want generic message", body.Error)
	}
	if strings.Contains(res.Body.String(), "10.0.0.7") || strings.Contains(res.Body.String(), "password authentication") {
		t.Fatalf("health response leaked database diagnostics: %s", res.Body.String())
	}
}

func TestCORSMiddlewareAllowsContractWritePreflightForExplicitOrigin(t *testing.T) {
	handler := corsMiddleware(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	}), []string{"https://reader.example.org"})

	req := httptest.NewRequest(http.MethodOptions, "/api/v1/sync/push", nil)
	req.Header.Set("Origin", "https://reader.example.org")
	req.Header.Set("Access-Control-Request-Method", http.MethodPost)
	req.Header.Set("Access-Control-Request-Headers", "authorization,content-type")
	res := httptest.NewRecorder()
	handler.ServeHTTP(res, req)

	if res.Code != http.StatusNoContent {
		t.Fatalf("preflight status = %d, want 204", res.Code)
	}
	if got := res.Header().Get("Access-Control-Allow-Origin"); got != "https://reader.example.org" {
		t.Fatalf("allow-origin = %q", got)
	}
	if got := res.Header().Get("Access-Control-Allow-Credentials"); got != "true" {
		t.Fatalf("allow-credentials = %q, want true for explicit origin", got)
	}
	for _, method := range []string{"POST", "PATCH", "DELETE"} {
		if !strings.Contains(res.Header().Get("Access-Control-Allow-Methods"), method) {
			t.Errorf("allow-methods does not include %s", method)
		}
	}
	if !strings.Contains(strings.ToLower(res.Header().Get("Access-Control-Allow-Headers")), "authorization") {
		t.Fatal("allow-headers does not include Authorization")
	}
}

func TestCORSMiddlewareRejectsUnlistedOriginAndKeepsWildcardNonCredentialed(t *testing.T) {
	next := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusOK) })
	blocked := httptest.NewRecorder()
	blockedReq := httptest.NewRequest(http.MethodOptions, "/api/v1/auth/otp/verify", nil)
	blockedReq.Header.Set("Origin", "https://attacker.example")
	corsMiddleware(next, []string{"https://reader.example.org"}).ServeHTTP(blocked, blockedReq)
	if blocked.Code != http.StatusForbidden {
		t.Fatalf("unlisted origin status = %d, want 403", blocked.Code)
	}

	wildcard := httptest.NewRecorder()
	wildcardReq := httptest.NewRequest(http.MethodOptions, "/api/v1/search", nil)
	wildcardReq.Header.Set("Origin", "http://localhost:3000")
	corsMiddleware(next, []string{"*"}).ServeHTTP(wildcard, wildcardReq)
	if got := wildcard.Header().Get("Access-Control-Allow-Origin"); got != "*" {
		t.Fatalf("wildcard allow-origin = %q", got)
	}
	if got := wildcard.Header().Get("Access-Control-Allow-Credentials"); got != "" {
		t.Fatalf("wildcard must not allow credentials, got %q", got)
	}
}

func TestResolveBookDatabaseUsesManifestEditionAndVersion(t *testing.T) {
	root := t.TempDir()
	manifestDir := filepath.Join(root, "manifests")
	bookDir := filepath.Join(root, "books", "sample-ur", "v3")
	if err := os.MkdirAll(manifestDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(bookDir, 0o755); err != nil {
		t.Fatal(err)
	}
	dbPath := filepath.Join(bookDir, "book.db")
	if err := os.WriteFile(dbPath, []byte("test"), 0o600); err != nil {
		t.Fatal(err)
	}
	manifest := `{"books":[{"book_id":"sample-ur","edition_id":"ed-3","version":3}]}`
	if err := os.WriteFile(filepath.Join(manifestDir, "catalog-v1.json"), []byte(manifest), 0o600); err != nil {
		t.Fatal(err)
	}

	got, status := resolveBookDatabase(root, "sample-ur", "ed-3")
	if status != 0 || got != dbPath {
		t.Fatalf("resolveBookDatabase() = (%q, %d), want (%q, 0)", got, status, dbPath)
	}
	if _, status := resolveBookDatabase(root, "sample-ur", "other-edition"); status != http.StatusNotFound {
		t.Fatalf("unknown edition status = %d, want 404", status)
	}
	if _, status := resolveBookDatabase(root, "..", "ed-3"); status != http.StatusBadRequest {
		t.Fatalf("invalid book ID status = %d, want 400", status)
	}

	// Canonical ADR-001 edition-scoped path takes precedence over legacy path.
	editionDir := filepath.Join(root, "books", "sample-ur", "ed-3", "v3")
	if err := os.MkdirAll(editionDir, 0o755); err != nil {
		t.Fatal(err)
	}
	editionDbPath := filepath.Join(editionDir, "book.db")
	if err := os.WriteFile(editionDbPath, []byte("edition-scoped"), 0o600); err != nil {
		t.Fatal(err)
	}
	gotEdition, status := resolveBookDatabase(root, "sample-ur", "ed-3")
	if status != 0 || gotEdition != editionDbPath {
		t.Fatalf("resolveBookDatabase() edition-scoped = (%q, %d), want (%q, 0)", gotEdition, status, editionDbPath)
	}
}

func TestDecodeJSONArrayJSONField(t *testing.T) {
	input := json.RawMessage(`[{"passage_id":"p1","content_json":"{\"text\":\"متن\"}"}]`)
	got, err := decodeJSONArrayJSONField(input, "content_json")
	if err != nil {
		t.Fatal(err)
	}
	var rows []map[string]json.RawMessage
	if err := json.Unmarshal(got, &rows); err != nil {
		t.Fatal(err)
	}
	var content map[string]string
	if err := json.Unmarshal(rows[0]["content_json"], &content); err != nil {
		t.Fatal(err)
	}
	if content["text"] != "متن" {
		t.Fatalf("decoded content = %#v, want Arabic JSON object", content)
	}
}

func TestRightsStatusIsPublicFailsClosed(t *testing.T) {
	for _, status := range []string{"public_domain", "authorized_partner", "open_license"} {
		if !rightsStatusIsPublic(status) {
			t.Errorf("rights status %q should be public", status)
		}
	}
	for _, status := range []any{"restricted_hidden", "public_domain_test", "", nil, 1} {
		if rightsStatusIsPublic(status) {
			t.Errorf("rights status %#v must fail closed", status)
		}
	}
}

func TestResolveSQLiteBinaryHonorsExplicitPath(t *testing.T) {
	dir := t.TempDir()
	name := "sqlite3"
	if runtime.GOOS == "windows" {
		name += ".exe"
	}
	want := filepath.Join(dir, name)
	if err := os.WriteFile(want, []byte("test executable placeholder"), 0o700); err != nil {
		t.Fatal(err)
	}
	if runtime.GOOS != "windows" {
		if err := os.Chmod(want, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("SQLITE3_BIN", want)

	got, err := resolveSQLiteBinary()
	if err != nil {
		t.Fatal(err)
	}
	if filepath.Clean(got) != filepath.Clean(want) {
		t.Fatalf("resolveSQLiteBinary() = %q, want %q", got, want)
	}
}

func TestResolveSQLiteBinaryUsesPathWhenOverrideIsUnset(t *testing.T) {
	dir := t.TempDir()
	name := "sqlite3"
	if runtime.GOOS == "windows" {
		name += ".exe"
	}
	want := filepath.Join(dir, name)
	if err := os.WriteFile(want, []byte("test executable placeholder"), 0o700); err != nil {
		t.Fatal(err)
	}
	if runtime.GOOS != "windows" {
		if err := os.Chmod(want, 0o700); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("SQLITE3_BIN", "")
	t.Setenv("PATH", dir)

	got, err := resolveSQLiteBinary()
	if err != nil {
		t.Fatal(err)
	}
	if filepath.Clean(got) != filepath.Clean(want) {
		t.Fatalf("resolveSQLiteBinary() = %q, want %q", got, want)
	}
}

func TestResolveSQLiteBinaryReportsInvalidOverride(t *testing.T) {
	t.Setenv("SQLITE3_BIN", filepath.Join(t.TempDir(), "missing-sqlite3"))
	if _, err := resolveSQLiteBinary(); err == nil || !strings.Contains(err.Error(), "SQLITE3_BIN") {
		t.Fatalf("resolveSQLiteBinary() error = %v, want SQLITE3_BIN resolution error", err)
	}
}

func TestBuildCatalogBooksResponseHandlesMissingAndFallbackEntries(t *testing.T) {
	root := t.TempDir()
	if _, status, err := buildCatalogBooksResponse(context.Background(), root); err == nil || status != http.StatusNotFound {
		t.Fatalf("missing manifest = (%d, %v), want (404, err)", status, err)
	}

	manifestDir := filepath.Join(root, "manifests")
	if err := os.MkdirAll(manifestDir, 0o755); err != nil {
		t.Fatal(err)
	}
	manifest := `{"manifest_version":7,"books":[{"book_id":"rich-ur-001","edition_id":"ed-1","version":1,"book_format":"hybrid_pdf_unicode","is_print_verified":true,"db_artifact":null,"pdf_artifact":null}]}`
	if err := os.WriteFile(filepath.Join(manifestDir, "catalog-v1.json"), []byte(manifest), 0o600); err != nil {
		t.Fatal(err)
	}

	resp, status, err := buildCatalogBooksResponse(context.Background(), root)
	if err != nil || status != 0 {
		t.Fatalf("buildCatalogBooksResponse() = (%d, %v), want (0, nil)", status, err)
	}
	if resp.ManifestVersion != 7 || len(resp.Books) != 1 {
		t.Fatalf("unexpected response: %+v", resp)
	}
	book := resp.Books[0]
	if book.BookID != "rich-ur-001" || book.Title != "rich-ur-001" || book.BookFormat != "hybrid_pdf_unicode" {
		t.Fatalf("unexpected fallback book: %+v", book)
	}
	// Strictly fail-closed even if manifest flag is true.
	if book.IsPrintVerified {
		t.Fatal("buildCatalogBooksResponse() must keep is_print_verified fail-closed (false)")
	}
}
