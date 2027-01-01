package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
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

	manifest := `{"manifest_version":7,"books":[{"book_id":"rich-ur-001","edition_id":"ed-1","version":1,"book_format":"hybrid_pdf_unicode","is_print_verified":true,"db_artifact":{"url":"books/rich-ur-001/ed-1/v1/book.db.zst"},"pdf_artifact":null}]}`
	writeCatalogManifest(t, root, manifest)

	// Without catalog.db and without a readable per-book book.db, entry must be excluded fail-closed.
	resp, status, err := buildCatalogBooksResponse(context.Background(), root)
	if err != nil || status != 0 {
		t.Fatalf("buildCatalogBooksResponse() = (%d, %v), want (0, nil)", status, err)
	}
	if resp.ManifestVersion != 7 || len(resp.Books) != 0 {
		t.Fatalf("unverified entry without catalog.db or book.db must be excluded, got: %+v", resp)
	}

	// Once a valid public per-book book.db matching (book_id, edition_id, version) exists,
	// backward-compatible legacy fallback succeeds with fail-closed AMD-02.
	initBookDBFromSchema(t, root, "rich-ur-001", "ed-1", 1, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'rich-ur-001', 'ed-1', 1, 'منتخب کتاب', 'ur', 'Nastaliq', 'hybrid_pdf_unicode',
  0, 1, 'open_test', 'rec-rich-1', 'public_domain', '1111111111111111111111111111111111111111111111111111111111111111'
);
`)
	resp, status, err = buildCatalogBooksResponse(context.Background(), root)
	if err != nil || status != 0 {
		t.Fatalf("buildCatalogBooksResponse() with valid per-book DB = (%d, %v), want (0, nil)", status, err)
	}
	if resp.ManifestVersion != 7 || len(resp.Books) != 1 {
		t.Fatalf("unexpected fallback response: %+v", resp)
	}
	book := resp.Books[0]
	if book.BookID != "rich-ur-001" || book.Title != "منتخب کتاب" || book.BookFormat != "hybrid_pdf_unicode" || book.RightsStatus != "public_domain" {
		t.Fatalf("unexpected fallback book: %+v", book)
	}
	if book.IsPrintVerified || book.PrintParityStatus != printParityStatusNotVerified {
		t.Fatalf("buildCatalogBooksResponse() must keep AMD-02 fail-closed: verified=%v status=%q", book.IsPrintVerified, book.PrintParityStatus)
	}
}

func requireSQLite3(t *testing.T) string {
	t.Helper()
	bin, err := resolveSQLiteBinary()
	if err != nil {
		t.Fatalf("sqlite3 CLI required for catalog integration tests: %v", err)
	}
	return bin
}

func execSQLiteScript(t *testing.T, sqliteBin, dbPath, sql string) {
	t.Helper()
	cmd := exec.Command(sqliteBin, dbPath)
	cmd.Stdin = strings.NewReader(sql)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("sqlite3 exec failed on %s: %v\n%s", dbPath, err, string(out))
	}
}

func sha256FileHex(t *testing.T, path string) string {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

func initCatalogDBFromSchema(t *testing.T, root string, seedSQL string) (string, string) {
	t.Helper()
	sqliteBin := requireSQLite3(t)
	schemaBytes, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "schemas", "sqlite", "001_catalog.sql"))
	if err != nil {
		t.Fatalf("read 001_catalog.sql: %v", err)
	}
	catDir := filepath.Join(root, "catalog")
	if err := os.MkdirAll(catDir, 0o755); err != nil {
		t.Fatal(err)
	}
	dbPath := filepath.Join(catDir, "catalog.db")
	execSQLiteScript(t, sqliteBin, dbPath, "PRAGMA foreign_keys = ON;\n"+string(schemaBytes)+"\n"+seedSQL)
	return dbPath, sha256FileHex(t, dbPath)
}

func initBookDBFromSchema(t *testing.T, root, bookID, editionID string, version int, seedSQL string) string {
	t.Helper()
	sqliteBin := requireSQLite3(t)
	schemaBytes, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "schemas", "sqlite", "002_book.sql"))
	if err != nil {
		t.Fatalf("read 002_book.sql: %v", err)
	}
	bookDir := filepath.Join(root, "books", bookID, editionID, fmt.Sprintf("v%d", version))
	if err := os.MkdirAll(bookDir, 0o755); err != nil {
		t.Fatal(err)
	}
	dbPath := filepath.Join(bookDir, "book.db")
	execSQLiteScript(t, sqliteBin, dbPath, "PRAGMA foreign_keys = ON;\n"+string(schemaBytes)+"\n"+seedSQL)
	return dbPath
}

func writeCatalogManifest(t *testing.T, root, content string) {
	t.Helper()
	manifestDir := filepath.Join(root, "manifests")
	if err := os.MkdirAll(manifestDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(manifestDir, "catalog-v1.json"), []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}
}

func strPtr(s string) *string { return &s }

func TestSelectLocalizedNameFallbackAndNullHandling(t *testing.T) {
	cases := []struct {
		name   string
		lang   string
		ur     *string
		ar     *string
		en     *string
		want   *string
	}{
		{"ur prefers ur", "ur", strPtr("اردو نام"), strPtr("الاسم العربي"), strPtr("English Name"), strPtr("اردو نام")},
		{"ur falls back to ar", "ur", strPtr("   "), strPtr("الاسم العربي"), strPtr("English Name"), strPtr("الاسم العربي")},
		{"ur falls back to en", "ur", nil, strPtr("\t\n"), strPtr("English Name"), strPtr("English Name")},
		{"ar prefers ar", "ar", strPtr("اردو نام"), strPtr("الاسم العربي"), strPtr("English Name"), strPtr("الاسم العربي")},
		{"ar falls back to ur", "ar", strPtr("اردو نام"), nil, strPtr("English Name"), strPtr("اردو نام")},
		{"ar falls back to en", "ar", strPtr(" "), strPtr(""), strPtr("English Name"), strPtr("English Name")},
		{"en prefers en", "en", strPtr("اردو نام"), strPtr("الاسم العربي"), strPtr("English Name"), strPtr("English Name")},
		{"en falls back to ur", "en", strPtr("اردو نام"), strPtr("الاسم العربي"), strPtr("  "), strPtr("اردو نام")},
		{"en falls back to ar", "en", nil, strPtr("الاسم العربي"), nil, strPtr("الاسم العربي")},
		{"all null returns nil", "ur", nil, nil, nil, nil},
		{"all whitespace returns nil", "ar", strPtr("  "), strPtr("\t"), strPtr("\n"), nil},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := selectLocalizedName(tc.lang, tc.ur, tc.ar, tc.en)
			if tc.want == nil {
				if got != nil {
					t.Fatalf("got %q, want nil", *got)
				}
				return
			}
			if got == nil || *got != *tc.want {
				t.Fatalf("got %v, want %q", got, *tc.want)
			}
		})
	}
}

func TestBuildCatalogBooksResponseWithValidCatalogDB(t *testing.T) {
	root := t.TempDir()
	seedCatalog := `
INSERT INTO categories (category_id, name_ar, name_ur, name_en, sort_order) VALUES
  ('cat-fiqh', 'الفقه', 'فقہ', 'Jurisprudence', 1),
  ('cat-hadith', 'الحديث', NULL, 'Hadith', 2),
  ('cat-blank', '   ', NULL, '', 3);

INSERT INTO authors (author_id, name_ar, name_ur, name_en) VALUES
  ('auth-1', 'الإمام الأول', 'امام اول', 'First Scholar'),
  ('auth-2', 'الإمام الثاني', NULL, 'Second Scholar'),
  ('auth-blank', NULL, '   ', '');

INSERT INTO publishers (publisher_id, name_ar, name_ur, name_en) VALUES
  ('pub-1', 'دار النشر', 'دار النشر اردو', 'Pub One');

INSERT INTO books (
  book_id, edition_id, version, category_id, publisher_id,
  title_ar, title_ur, title_en, language, rtl_script, book_format,
  is_print_verified, text_provenance_level, print_parity_status,
  print_parity_evidence_ref, print_parity_coverage, print_parity_verified_at_utc,
  edition_label, volume_count, page_count, source_library, source_hash, rights_status, is_hidden
) VALUES
  (
    'book-ur-1', 'ed-1', 1, 'cat-fiqh', 'pub-1',
    'الكتاب الأول', 'پہلی کتاب', 'First Book', 'ur', 'Nastaliq', 'unicode',
    1, 'LEVEL_1_PRINT_VERIFIED_PROOFREAD', 'VERIFIED',
    'ev-parity-001', 'FULL_EDITION', '2026-12-30T10:00:00Z',
    'طبع اول', 2, 420, 'open_test', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', 'public_domain', 0
  ),
  (
    'book-ar-2', 'ed-1', 1, 'cat-hadith', NULL,
    'الكتاب الثاني', NULL, 'Second Book', 'ar', 'Arab', 'unicode',
    0, 'LEVEL_2_DIGITIZED_UNICODE', 'PARTIAL',
    'ev-partial-002', 'PARTIAL:vol1', '2026-12-30T10:00:00Z',
    NULL, 1, 150, 'open_test', 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb', 'authorized_partner', 0
  ),
  (
    'book-en-3', 'ed-1', 1, 'cat-blank', NULL,
    NULL, NULL, 'Third Book', 'en', 'Latn', 'unicode',
    0, 'LEVEL_2_DIGITIZED_UNICODE', 'MISMATCH',
    'ev-mismatch-003', 'MISMATCH:vol1:p12', '2026-12-30T10:00:00Z',
    NULL, 1, 80, 'open_test', 'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc', 'open_license', 0
  ),
  (
    'book-hidden', 'ed-1', 1, 'cat-fiqh', NULL,
    NULL, 'خفیہ کتاب', NULL, 'ur', 'Nastaliq', 'unicode',
    0, 'LEVEL_2_DIGITIZED_UNICODE', 'NOT_VERIFIED',
    NULL, 'NONE', NULL,
    NULL, 1, 50, 'open_test', NULL, 'public_domain', 1
  ),
  (
    'book-restricted', 'ed-1', 1, 'cat-fiqh', NULL,
    NULL, 'ممنوعہ کتاب', NULL, 'ur', 'Nastaliq', 'unicode',
    0, 'LEVEL_2_DIGITIZED_UNICODE', 'NOT_VERIFIED',
    NULL, 'NONE', NULL,
    NULL, 1, 50, 'open_test', NULL, 'restricted_hidden', 0
  ),
  (
    'book-ver-mismatch', 'ed-1', 1, 'cat-fiqh', NULL,
    NULL, 'پرانا ورژن', NULL, 'ur', 'Nastaliq', 'unicode',
    0, 'LEVEL_2_DIGITIZED_UNICODE', 'NOT_VERIFIED',
    NULL, 'NONE', NULL,
    NULL, 1, 50, 'open_test', 'dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd', 'public_domain', 0
  );

INSERT INTO book_authors (book_id, edition_id, author_id, role, sort_order) VALUES
  ('book-ur-1', 'ed-1', 'auth-1', 'author', 0),
  ('book-ar-2', 'ed-1', 'auth-2', 'author', 0),
  ('book-en-3', 'ed-1', 'auth-blank', 'author', 0),
  ('book-ver-mismatch', 'ed-1', 'auth-1', 'author', 0);

INSERT INTO evidence_artifacts (
  evidence_ref, artifact_type, artifact_uri, artifact_sha256,
  verification_state, recorded_by, recorded_at_utc
) VALUES (
  'ev-parity-001', 'PARITY_AUDIT_LOG', 's3://worm/ev-parity-001.json',
  '1111111111111111111111111111111111111111111111111111111111111111',
  'VERIFIED', 'auditor', '2026-12-30T10:00:00Z'
);
`
	_, rawSHA := initCatalogDBFromSchema(t, root, seedCatalog)

	initBookDBFromSchema(t, root, "book-ur-1", "ed-1", 1, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, edition_label, publisher_id, publisher_name, schema_version,
  source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'book-ur-1', 'ed-1', 1, 'پہلی کتاب (مکمل)', 'ur', 'Nastaliq', 'unicode',
  1, 'طبع اول', 'pub-1', 'دار النشر اردو', 1,
  'open_test', 'rec-1', 'public_domain', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
);
INSERT INTO passages (passage_id, seq_no, volume_no, printed_page_no, body_display, content_json)
VALUES ('p1', 1, 1, 1, 'بسم اللہ الرحمن الرحیم', '{"text":"بسم اللہ الرحمن الرحیم"}');
`)

	// Plant public per-book DBs for book-ver-mismatch (v2) and book-missing-from-catalog (v1)
	// to prove stale/unlisted per-book DBs cannot bypass a valid catalog.db.
	initBookDBFromSchema(t, root, "book-ver-mismatch", "ed-1", 2, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'book-ver-mismatch', 'ed-1', 2, 'Stale Bypass Attempt', 'ur', 'Nastaliq', 'unicode',
  0, 1, 'open_test', 'rec-vm', 'public_domain', '2222222222222222222222222222222222222222222222222222222222222222'
);
`)
	initBookDBFromSchema(t, root, "book-missing-from-catalog", "ed-1", 1, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'book-missing-from-catalog', 'ed-1', 1, 'Missing From Catalog', 'ur', 'Nastaliq', 'unicode',
  0, 1, 'open_test', 'rec-mfc', 'public_domain', '3333333333333333333333333333333333333333333333333333333333333333'
);
`)

	manifest := fmt.Sprintf(`{
  "manifest_version": 12,
  "catalog_db": {
    "url": "catalog/catalog.db.zst",
    "sha256_raw": %q,
    "sha256_zst": "2222222222222222222222222222222222222222222222222222222222222222"
  },
  "books": [
    {"book_id":"book-ur-1","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":true,"db_artifact":null,"pdf_artifact":null},
    {"book_id":"book-ar-2","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":false,"db_artifact":null,"pdf_artifact":null},
    {"book_id":"book-en-3","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":false,"db_artifact":null,"pdf_artifact":null},
    {"book_id":"book-hidden","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":false,"db_artifact":null,"pdf_artifact":null},
    {"book_id":"book-restricted","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":false,"db_artifact":null,"pdf_artifact":null},
    {"book_id":"book-ver-mismatch","edition_id":"ed-1","version":2,"book_format":"unicode","is_print_verified":false,"db_artifact":null,"pdf_artifact":null},
    {"book_id":"book-missing-from-catalog","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":false,"db_artifact":null,"pdf_artifact":null}
  ]
}`, rawSHA)
	writeCatalogManifest(t, root, manifest)

	resp, status, err := buildCatalogBooksResponse(context.Background(), root)
	if err != nil || status != 0 {
		t.Fatalf("buildCatalogBooksResponse() = (%d, %v), want (0, nil)", status, err)
	}
	if resp.ManifestVersion != 12 {
		t.Fatalf("manifest_version = %d, want 12", resp.ManifestVersion)
	}
	// hidden, restricted_hidden, version-mismatched, and missing-from-catalog entries must all be excluded -> 3 books remain.
	if len(resp.Books) != 3 {
		t.Fatalf("len(books) = %d, want 3 (hidden, restricted, version-mismatched, and unlisted excluded): %+v", len(resp.Books), resp.Books)
	}

	byID := map[string]catalogBookMetadata{}
	for _, b := range resp.Books {
		byID[b.BookID] = b
	}

	// 1. Urdu book: localized ur author & category, source_hash, book_meta title/excerpt, strict fail-closed AMD-02.
	b1 := byID["book-ur-1"]
	if b1.Title != "پہلی کتاب (مکمل)" {
		t.Errorf("b1.Title = %q", b1.Title)
	}
	if b1.AuthorName == nil || *b1.AuthorName != "امام اول" {
		t.Errorf("b1.AuthorName = %v, want امام اول", b1.AuthorName)
	}
	if b1.CategoryName == nil || *b1.CategoryName != "فقہ" {
		t.Errorf("b1.CategoryName = %v, want فقہ", b1.CategoryName)
	}
	if b1.SourceHash == nil || *b1.SourceHash != "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" {
		t.Errorf("b1.SourceHash = %v", b1.SourceHash)
	}
	if b1.Excerpt != "بسم اللہ الرحمن الرحیم" {
		t.Errorf("b1.Excerpt = %q", b1.Excerpt)
	}
	// Even with VERIFIED in catalog.db + evidence_artifacts + manifest claim, must fail closed without server Ed25519 trust.
	if b1.IsPrintVerified || b1.PrintParityStatus != printParityStatusNotVerified {
		t.Errorf("b1 AMD-02 must fail closed: verified=%v status=%q", b1.IsPrintVerified, b1.PrintParityStatus)
	}

	// 2. Arabic book: ar-first localization, PARTIAL claim without verifiable evidence/trust fails closed.
	b2 := byID["book-ar-2"]
	if b2.AuthorName == nil || *b2.AuthorName != "الإمام الثاني" {
		t.Errorf("b2.AuthorName = %v, want الإمام الثاني", b2.AuthorName)
	}
	if b2.CategoryName == nil || *b2.CategoryName != "الحديث" {
		t.Errorf("b2.CategoryName = %v, want الحديث", b2.CategoryName)
	}
	if b2.IsPrintVerified || b2.PrintParityStatus != printParityStatusNotVerified {
		t.Errorf("b2 PARTIAL without server trust/evidence must fail closed: verified=%v status=%q", b2.IsPrintVerified, b2.PrintParityStatus)
	}

	// 3. English book with blank/whitespace author & category: must return nil (never raw IDs), MISMATCH fails closed.
	b3 := byID["book-en-3"]
	if b3.AuthorName != nil {
		t.Errorf("b3.AuthorName = %q, want nil (never raw author_id)", *b3.AuthorName)
	}
	if b3.CategoryName != nil {
		t.Errorf("b3.CategoryName = %q, want nil (never raw category_id)", *b3.CategoryName)
	}
	if b3.IsPrintVerified || b3.PrintParityStatus != printParityStatusNotVerified {
		t.Errorf("b3 MISMATCH without server trust/evidence must fail closed: verified=%v status=%q", b3.IsPrintVerified, b3.PrintParityStatus)
	}

	// 4. Version-mismatched and unlisted books must not be exposed even with public per-book DBs.
	if _, exists := byID["book-ver-mismatch"]; exists {
		t.Errorf("version-mismatched book must be excluded when valid catalog.db is present")
	}
	if _, exists := byID["book-missing-from-catalog"]; exists {
		t.Errorf("book missing from valid catalog.db must be excluded even with per-book DB")
	}
}

func TestBuildCatalogBooksResponseDegradesOnHashMismatchAndCorruptDB(t *testing.T) {
	seed := `
INSERT INTO categories (category_id, name_ur) VALUES ('cat-1', 'فقہ');
INSERT INTO authors (author_id, name_ur) VALUES ('auth-1', 'مصنف');
INSERT INTO books (book_id, edition_id, version, category_id, title_ur, language, rtl_script, book_format, source_library, rights_status)
VALUES ('book-1', 'ed-1', 1, 'cat-1', 'کتاب', 'ur', 'Nastaliq', 'unicode', 'open_test', 'public_domain');
INSERT INTO book_authors (book_id, edition_id, author_id, role, sort_order) VALUES ('book-1', 'ed-1', 'auth-1', 'author', 0);
`
	seedBookDB := `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'book-1', 'ed-1', 1, 'کتاب (فول بیک)', 'ur', 'Nastaliq', 'unicode',
  0, 1, 'open_test', 'rec-1', 'public_domain', '4444444444444444444444444444444444444444444444444444444444444444'
);
`
	t.Run("hash mismatch ignores catalog.db and falls back to verified public book.db", func(t *testing.T) {
		root := t.TempDir()
		_, _ = initCatalogDBFromSchema(t, root, seed)
		initBookDBFromSchema(t, root, "book-1", "ed-1", 1, seedBookDB)
		manifest := `{
  "manifest_version": 3,
  "catalog_db": {"url":"catalog/catalog.db.zst","sha256_raw":"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"},
  "books": [{"book_id":"book-1","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":true,"db_artifact":null,"pdf_artifact":null}]
}`
		writeCatalogManifest(t, root, manifest)
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 || len(resp.Books) != 1 {
			t.Fatalf("unexpected result: status=%d err=%v books=%d", status, err, len(resp.Books))
		}
		b := resp.Books[0]
		if b.AuthorName != nil || b.CategoryName != nil {
			t.Fatalf("hash-mismatched catalog.db must not be trusted: author=%v cat=%v", b.AuthorName, b.CategoryName)
		}
		if b.IsPrintVerified || b.PrintParityStatus != printParityStatusNotVerified {
			t.Fatalf("must fail closed on hash mismatch: verified=%v status=%q", b.IsPrintVerified, b.PrintParityStatus)
		}
	})

	t.Run("hash mismatch without readable book.db excludes entry fail-closed", func(t *testing.T) {
		root := t.TempDir()
		_, _ = initCatalogDBFromSchema(t, root, seed)
		manifest := `{
  "manifest_version": 3,
  "catalog_db": {"url":"catalog/catalog.db.zst","sha256_raw":"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"},
  "books": [{"book_id":"book-1","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":true,"db_artifact":{"url":"books/book-1/ed-1/v1/book.db.zst"},"pdf_artifact":null}]
}`
		writeCatalogManifest(t, root, manifest)
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 {
			t.Fatalf("unexpected error: status=%d err=%v", status, err)
		}
		if len(resp.Books) != 0 {
			t.Fatalf("entry without verified catalog.db or book.db must be excluded, got %+v", resp.Books)
		}
	})

	t.Run("corrupt catalog.db matching hash degrades gracefully via public book.db", func(t *testing.T) {
		root := t.TempDir()
		catDir := filepath.Join(root, "catalog")
		if err := os.MkdirAll(catDir, 0o755); err != nil {
			t.Fatal(err)
		}
		corruptPath := filepath.Join(catDir, "catalog.db")
		if err := os.WriteFile(corruptPath, []byte("not a valid sqlite database"), 0o600); err != nil {
			t.Fatal(err)
		}
		initBookDBFromSchema(t, root, "book-1", "ed-1", 1, seedBookDB)
		rawSHA := sha256FileHex(t, corruptPath)
		manifest := fmt.Sprintf(`{
  "manifest_version": 4,
  "catalog_db": {"url":"catalog/catalog.db.zst","sha256_raw":%q},
  "books": [{"book_id":"book-1","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":true,"db_artifact":null,"pdf_artifact":null}]
}`, rawSHA)
		writeCatalogManifest(t, root, manifest)
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 || len(resp.Books) != 1 {
			t.Fatalf("corrupt catalog.db should degrade gracefully via public book.db: status=%d err=%v books=%d", status, err, len(resp.Books))
		}
		b := resp.Books[0]
		if b.AuthorName != nil || b.CategoryName != nil || b.IsPrintVerified || b.PrintParityStatus != printParityStatusNotVerified {
			t.Fatalf("unexpected book on corrupt catalog.db: %+v", b)
		}
	})
}

func TestResolveCatalogBookParityFailClosedGuards(t *testing.T) {
	validRow := &catalogDBRow{
		IsPrintVerified:          1,
		PrintParityStatus:        printParityStatusVerified,
		PrintParityEvidenceRef:   strPtr("ev-1"),
		PrintParityCoverage:      "FULL_EDITION",
		PrintParityVerifiedAtUTC: strPtr("2026-12-30T10:00:00Z"),
		EditionLabel:             strPtr("1st Ed"),
		PublisherID:              strPtr("pub-1"),
		SourceHash:               strPtr("abc123"),
		EvidenceArtifactVerified: 1,
	}
	// Server trust false always fails closed.
	if v, s := resolveCatalogBookParity(false, true, validRow); v || s != printParityStatusNotVerified {
		t.Fatalf("serverTrustVerified=false must fail closed, got (%v, %q)", v, s)
	}
	// Missing verified evidence artifact fails closed even if server trust were true.
	noEvidence := *validRow
	noEvidence.EvidenceArtifactVerified = 0
	if v, s := resolveCatalogBookParity(true, true, &noEvidence); v || s != printParityStatusNotVerified {
		t.Fatalf("unverified evidence artifact must fail closed, got (%v, %q)", v, s)
	}
	// Manifest claiming false fails closed.
	if v, s := resolveCatalogBookParity(true, false, validRow); v || s != printParityStatusNotVerified {
		t.Fatalf("manifestClaimedVerified=false must fail closed, got (%v, %q)", v, s)
	}
	// Invalid calendar timestamp (Feb 30) fails closed.
	badTS := *validRow
	badTS.PrintParityVerifiedAtUTC = strPtr("2026-02-30T10:00:00Z")
	if v, s := resolveCatalogBookParity(true, true, &badTS); v || s != printParityStatusNotVerified {
		t.Fatalf("invalid calendar UTC timestamp must fail closed, got (%v, %q)", v, s)
	}
	// PARTIAL / MISMATCH without verified evidence fail closed.
	partialNoEv := &catalogDBRow{
		PrintParityStatus:        printParityStatusPartial,
		PrintParityEvidenceRef:   strPtr("ev-2"),
		PrintParityCoverage:      "PARTIAL:vol1",
		PrintParityVerifiedAtUTC: strPtr("2026-12-30T10:00:00Z"),
		EvidenceArtifactVerified: 0,
	}
	if v, s := resolveCatalogBookParity(true, false, partialNoEv); v || s != printParityStatusNotVerified {
		t.Fatalf("PARTIAL without verified evidence must fail closed, got (%v, %q)", v, s)
	}
}

func TestCatalogBooksHTTPHandler(t *testing.T) {
	// 404 when manifest missing.
	emptyRoot := t.TempDir()
	res404 := httptest.NewRecorder()
	catalogBooksHandler(emptyRoot).ServeHTTP(res404, httptest.NewRequest(http.MethodGet, "/api/v1/catalog/books", nil))
	if res404.Code != http.StatusNotFound {
		t.Fatalf("missing manifest HTTP status = %d, want 404", res404.Code)
	}

	// 503 when manifest JSON is invalid.
	badRoot := t.TempDir()
	writeCatalogManifest(t, badRoot, "{invalid json")
	res503 := httptest.NewRecorder()
	catalogBooksHandler(badRoot).ServeHTTP(res503, httptest.NewRequest(http.MethodGet, "/api/v1/catalog/books", nil))
	if res503.Code != http.StatusServiceUnavailable {
		t.Fatalf("invalid manifest HTTP status = %d, want 503", res503.Code)
	}

	// 200 backward-compatible response on a valid legacy volume (per-book DB confirms public rights).
	legacyRoot := t.TempDir()
	initBookDBFromSchema(t, legacyRoot, "legacy-1", "ed-1", 1, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'legacy-1', 'ed-1', 1, 'Legacy Book', 'ur', 'Nastaliq', 'unicode',
  0, 1, 'open_test', 'rec-legacy-1', 'public_domain', '5555555555555555555555555555555555555555555555555555555555555555'
);
`)
	writeCatalogManifest(t, legacyRoot, `{"manifest_version":5,"books":[{"book_id":"legacy-1","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":true,"db_artifact":null,"pdf_artifact":null}]}`)
	res200 := httptest.NewRecorder()
	catalogBooksHandler(legacyRoot).ServeHTTP(res200, httptest.NewRequest(http.MethodGet, "/api/v1/catalog/books", nil))
	if res200.Code != http.StatusOK {
		t.Fatalf("legacy manifest HTTP status = %d, want 200", res200.Code)
	}
	if ct := res200.Header().Get("Content-Type"); !strings.Contains(ct, "application/json") {
		t.Fatalf("Content-Type = %q, want application/json", ct)
	}
	var raw map[string]any
	if err := json.Unmarshal(res200.Body.Bytes(), &raw); err != nil {
		t.Fatal(err)
	}
	books, ok := raw["books"].([]any)
	if !ok || len(books) != 1 {
		t.Fatalf("unexpected books payload: %s", res200.Body.String())
	}
	entry := books[0].(map[string]any)
	for _, key := range []string{"author_name", "category_name", "source_hash", "print_parity_status", "is_print_verified"} {
		if _, exists := entry[key]; !exists {
			t.Errorf("response missing additive key %q: %s", key, res200.Body.String())
		}
	}
	if entry["author_name"] != nil || entry["category_name"] != nil {
		t.Errorf("expected null author/category fields on legacy manifest without catalog.db: %+v", entry)
	}
	if entry["source_hash"] != "5555555555555555555555555555555555555555555555555555555555555555" {
		t.Errorf("expected source_hash fallback from book_meta on legacy manifest: %+v", entry)
	}
	if entry["is_print_verified"] != false || entry["print_parity_status"] != printParityStatusNotVerified {
		t.Errorf("expected fail-closed AMD-02 on legacy manifest: %+v", entry)
	}
}

func TestCatalogBooksOpenAPIContractConformance(t *testing.T) {
	openAPIPath := filepath.Join("..", "..", "..", "..", "docs", "openapi.yaml")
	openAPIBytes, err := os.ReadFile(openAPIPath)
	if err != nil {
		t.Fatalf("read %s: %v", openAPIPath, err)
	}
	openAPI := string(openAPIBytes)
	for _, needle := range []string{
		"  /api/v1/catalog/books:",
		"CatalogBookMetadata:",
		"CatalogBooksResponse:",
		"author_name:",
		"category_name:",
		"source_hash:",
		"print_parity_status:",
	} {
		if !strings.Contains(openAPI, needle) {
			t.Errorf("docs/openapi.yaml missing required MKB-101 contract entry %q", needle)
		}
	}

	mainBytes, err := os.ReadFile("main.go")
	if err != nil {
		t.Fatalf("read main.go: %v", err)
	}
	if !strings.Contains(string(mainBytes), "GET /api/v1/catalog/books") {
		t.Errorf("services/api/cmd/api/main.go missing route registration %q", "GET /api/v1/catalog/books")
	}
}

func TestBuildCatalogBooksResponseFailClosedFallbackAndIdentityValidation(t *testing.T) {
	artifactManifest := func(bookID, editionID string, version int) string {
		return fmt.Sprintf(`{
  "manifest_version": 9,
  "books": [{
    "book_id": %q,
    "edition_id": %q,
    "version": %d,
    "book_format": "unicode",
    "is_print_verified": true,
    "db_artifact": {"url": "books/%s/%s/v%d/book.db.zst"},
    "pdf_artifact": {"url": "books/%s/%s/v%d/book.pdf"}
  }]
}`, bookID, editionID, version, bookID, editionID, version, bookID, editionID, version)
	}

	t.Run("missing catalog DB + valid public per-book DB succeeds", func(t *testing.T) {
		root := t.TempDir()
		initBookDBFromSchema(t, root, "bk-ok", "ed-1", 1, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'bk-ok', 'ed-1', 1, 'Public Fallback Book', 'ur', 'Nastaliq', 'unicode',
  0, 1, 'open_test', 'rec-ok', 'open_license', '6666666666666666666666666666666666666666666666666666666666666666'
);
`)
		writeCatalogManifest(t, root, artifactManifest("bk-ok", "ed-1", 1))
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 || len(resp.Books) != 1 {
			t.Fatalf("expected 1 book on valid public per-book DB: status=%d err=%v books=%+v", status, err, resp.Books)
		}
		b := resp.Books[0]
		if b.RightsStatus != "open_license" || b.AuthorName != nil || b.CategoryName != nil || b.IsPrintVerified || b.PrintParityStatus != printParityStatusNotVerified {
			t.Fatalf("unexpected fallback book metadata: %+v", b)
		}
	})

	t.Run("missing catalog DB + missing per-book DB excludes entry", func(t *testing.T) {
		root := t.TempDir()
		writeCatalogManifest(t, root, artifactManifest("bk-missing", "ed-1", 1))
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 {
			t.Fatalf("unexpected error: status=%d err=%v", status, err)
		}
		if len(resp.Books) != 0 {
			t.Fatalf("entry with missing per-book DB must not be exposed, got %+v", resp.Books)
		}
	})

	t.Run("corrupt or unreadable per-book DB excludes entry", func(t *testing.T) {
		root := t.TempDir()
		bookDir := filepath.Join(root, "books", "bk-corrupt", "ed-1", "v1")
		if err := os.MkdirAll(bookDir, 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(bookDir, "book.db"), []byte("corrupt sqlite bytes"), 0o600); err != nil {
			t.Fatal(err)
		}
		writeCatalogManifest(t, root, artifactManifest("bk-corrupt", "ed-1", 1))
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 {
			t.Fatalf("unexpected error: status=%d err=%v", status, err)
		}
		if len(resp.Books) != 0 {
			t.Fatalf("corrupt per-book DB must not be exposed, got %+v", resp.Books)
		}
	})

	t.Run("per-book DB with no book_meta row excludes entry", func(t *testing.T) {
		root := t.TempDir()
		initBookDBFromSchema(t, root, "bk-empty", "ed-1", 1, "")
		writeCatalogManifest(t, root, artifactManifest("bk-empty", "ed-1", 1))
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 {
			t.Fatalf("unexpected error: status=%d err=%v", status, err)
		}
		if len(resp.Books) != 0 {
			t.Fatalf("empty book_meta must not be exposed, got %+v", resp.Books)
		}
	})

	t.Run("per-book book_id mismatch excludes entry", func(t *testing.T) {
		root := t.TempDir()
		initBookDBFromSchema(t, root, "bk-id-want", "ed-1", 1, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'bk-id-other', 'ed-1', 1, 'Wrong Book ID', 'ur', 'Nastaliq', 'unicode',
  0, 1, 'open_test', 'rec-1', 'public_domain', '7777777777777777777777777777777777777777777777777777777777777777'
);
`)
		writeCatalogManifest(t, root, artifactManifest("bk-id-want", "ed-1", 1))
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 {
			t.Fatalf("unexpected error: status=%d err=%v", status, err)
		}
		if len(resp.Books) != 0 {
			t.Fatalf("book_id mismatch must not be exposed, got %+v", resp.Books)
		}
	})

	t.Run("per-book edition_id mismatch excludes entry", func(t *testing.T) {
		root := t.TempDir()
		initBookDBFromSchema(t, root, "bk-ed", "ed-want", 1, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'bk-ed', 'ed-other', 1, 'Wrong Edition ID', 'ur', 'Nastaliq', 'unicode',
  0, 1, 'open_test', 'rec-1', 'public_domain', '7777777777777777777777777777777777777777777777777777777777777777'
);
`)
		writeCatalogManifest(t, root, artifactManifest("bk-ed", "ed-want", 1))
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 {
			t.Fatalf("unexpected error: status=%d err=%v", status, err)
		}
		if len(resp.Books) != 0 {
			t.Fatalf("edition_id mismatch must not be exposed, got %+v", resp.Books)
		}
	})

	t.Run("per-book version mismatch excludes entry", func(t *testing.T) {
		root := t.TempDir()
		initBookDBFromSchema(t, root, "bk-ver", "ed-1", 2, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'bk-ver', 'ed-1', 1, 'Stale Version 1', 'ur', 'Nastaliq', 'unicode',
  0, 1, 'open_test', 'rec-1', 'public_domain', '7777777777777777777777777777777777777777777777777777777777777777'
);
`)
		writeCatalogManifest(t, root, artifactManifest("bk-ver", "ed-1", 2))
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 {
			t.Fatalf("unexpected error: status=%d err=%v", status, err)
		}
		if len(resp.Books) != 0 {
			t.Fatalf("version mismatch must not be exposed, got %+v", resp.Books)
		}
	})

	t.Run("per-book restricted_hidden rights status excludes entry", func(t *testing.T) {
		root := t.TempDir()
		initBookDBFromSchema(t, root, "bk-restr", "ed-1", 1, `
INSERT INTO book_meta (
  singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format,
  is_print_verified, schema_version, source_library, source_record_id, rights_status, source_hash
) VALUES (
  1, 'bk-restr', 'ed-1', 1, 'Restricted Book', 'ur', 'Nastaliq', 'unicode',
  0, 1, 'open_test', 'rec-1', 'restricted_hidden', '8888888888888888888888888888888888888888888888888888888888888888'
);
`)
		writeCatalogManifest(t, root, artifactManifest("bk-restr", "ed-1", 1))
		resp, status, err := buildCatalogBooksResponse(context.Background(), root)
		if err != nil || status != 0 {
			t.Fatalf("unexpected error: status=%d err=%v", status, err)
		}
		if len(resp.Books) != 0 {
			t.Fatalf("restricted_hidden entry must remain excluded, got %+v", resp.Books)
		}
	})
}

func TestResolvePdfObjectKeyReturnsManifestKeyOrNil(t *testing.T) {
	root := t.TempDir()
	manifestDir := filepath.Join(root, "manifests")
	if err := os.MkdirAll(manifestDir, 0o755); err != nil {
		t.Fatal(err)
	}
	manifest := `{"manifest_version":2,"books":[
		{"book_id":"pdf-268","edition_id":"ed-1","version":1,"book_format":"pdf_only","is_print_verified":false,"db_artifact":null,"pdf_artifact":{"url":"books/pdf-268/ed-1/v1/book.pdf","sha256_raw":"abc","size_bytes":100,"page_count":64}},
		{"book_id":"uni-3231","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":false,"db_artifact":null,"pdf_artifact":null}
	]}`
	if err := os.WriteFile(filepath.Join(manifestDir, "catalog-v1.json"), []byte(manifest), 0o600); err != nil {
		t.Fatal(err)
	}
	if got := resolvePdfObjectKey(root, "pdf-268", "ed-1"); got != "books/pdf-268/ed-1/v1/book.pdf" {
		t.Fatalf("resolvePdfObjectKey(pdf-268) = %#v, want canonical PDF key", got)
	}
	if got := resolvePdfObjectKey(root, "uni-3231", "ed-1"); got != nil {
		t.Fatalf("resolvePdfObjectKey(uni-3231) = %#v, want nil", got)
	}
	if got := resolvePdfObjectKey(root, "missing", "ed-1"); got != nil {
		t.Fatalf("resolvePdfObjectKey(missing) = %#v, want nil", got)
	}
}

func TestResolveCoverObjectKeyReturnsManifestKeyOrNil(t *testing.T) {
	root := t.TempDir()
	manifestDir := filepath.Join(root, "manifests")
	if err := os.MkdirAll(manifestDir, 0o755); err != nil {
		t.Fatal(err)
	}
	manifest := `{"manifest_version":2,"books":[
		{"book_id":"cov-268","edition_id":"ed-1","version":1,"book_format":"pdf_only","is_print_verified":false,"db_artifact":null,"pdf_artifact":null,"cover_artifact":{"url":"books/cov-268/ed-1/v1/cover.jpg","sha256_raw":"abc","size_bytes":12682}},
		{"book_id":"nocov-3231","edition_id":"ed-1","version":1,"book_format":"unicode","is_print_verified":false,"db_artifact":null,"pdf_artifact":null,"cover_artifact":null}
	]}`
	if err := os.WriteFile(filepath.Join(manifestDir, "catalog-v1.json"), []byte(manifest), 0o600); err != nil {
		t.Fatal(err)
	}
	if got := resolveCoverObjectKey(root, "cov-268", "ed-1"); got != "books/cov-268/ed-1/v1/cover.jpg" {
		t.Fatalf("resolveCoverObjectKey(cov-268) = %#v, want canonical cover key", got)
	}
	if got := resolveCoverObjectKey(root, "nocov-3231", "ed-1"); got != nil {
		t.Fatalf("resolveCoverObjectKey(nocov-3231) = %#v, want nil", got)
	}
	if got := resolveCoverObjectKey(root, "missing", "ed-1"); got != nil {
		t.Fatalf("resolveCoverObjectKey(missing) = %#v, want nil", got)
	}
}
