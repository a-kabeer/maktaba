package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"maktabatulkabeer.example.org/api/internal/config"
	"maktabatulkabeer.example.org/api/internal/storage"
)

type HealthResponse struct {
	Status   string `json:"status"`
	Database string `json:"database"`
	Error    string `json:"error,omitempty"`
	TimeUTC  string `json:"time_utc"`
}

func main() {
	cfg, err := config.Load()
	if err != nil {
		log.Fatalf("config error: %v", err)
	}

	localBooksDir := os.Getenv("LOCAL_BOOKS_DIR")
	if localBooksDir == "" {
		localBooksDir = "./data/books"
	}
	store, err := storage.NewLocalStorage(localBooksDir)
	if err != nil {
		log.Fatalf("local storage init error: %v", err)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	pool, err := pgxpool.New(ctx, cfg.DatabaseURL)
	if err != nil {
		log.Fatalf("pgxpool init error: %v", err)
	}
	defer pool.Close()

	mux := http.NewServeMux()

	mux.Handle("GET /health", healthHandler(pool))

	authSyncHandler := NewAuthSyncHandler(cfg)
	authSyncHandler.RegisterRoutes(mux)

	corsHandler := corsMiddleware(mux, cfg.CORSAllowedOrigins)

	mux.HandleFunc("GET /api/v1/catalog", func(w http.ResponseWriter, r *http.Request) {
		rc, _, err := store.Open("manifests/catalog-v1.json")
		if err != nil {
			http.Error(w, "catalog manifest not found", http.StatusNotFound)
			return
		}
		defer rc.Close()

		w.Header().Set("Content-Type", "application/json")
		_, _ = io.Copy(w, rc)
	})

	mux.HandleFunc("GET /api/v1/catalog/manifest", func(w http.ResponseWriter, r *http.Request) {
		mrc, _, err := store.Open("manifests/catalog-v1.json")
		if err != nil {
			http.Error(w, "catalog manifest not found", http.StatusNotFound)
			return
		}
		defer mrc.Close()
		manifestBytes, err := io.ReadAll(mrc)
		if err != nil {
			http.Error(w, "failed to read manifest", http.StatusInternalServerError)
			return
		}

		src, _, err := store.Open("manifests/catalog-v1.sig")
		if err != nil {
			http.Error(w, "catalog signature not found", http.StatusNotFound)
			return
		}
		defer src.Close()
		sigBytes, err := io.ReadAll(src)
		if err != nil {
			http.Error(w, "failed to read signature", http.StatusInternalServerError)
			return
		}

		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]json.RawMessage{
			"manifest":  json.RawMessage(manifestBytes),
			"signature": json.RawMessage(sigBytes),
		})
	})

	mux.HandleFunc("GET /api/v1/catalog/books", func(w http.ResponseWriter, r *http.Request) {
		resp, status, err := buildCatalogBooksResponse(r.Context(), localBooksDir)
		if err != nil {
			log.Printf("catalog books metadata failed: %v", err)
			http.Error(w, "catalog metadata unavailable", status)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(resp)
	})

	mux.HandleFunc("GET /api/v1/books/{book_id}/{edition_id}", func(w http.ResponseWriter, r *http.Request) {
		bookID, editionID := r.PathValue("book_id"), r.PathValue("edition_id")
		dbPath, status := resolveBookDatabase(localBooksDir, bookID, editionID)
		if status != 0 {
			http.Error(w, "book or edition not found", status)
			return
		}
		metaJSON, err := querySQLiteJSON(r.Context(), dbPath, `SELECT book_id, edition_id, version, title, language, rtl_script, book_format, edition_label, publisher_id, publisher_name, source_hash, rights_status, COALESCE((SELECT NULLIF(COUNT(DISTINCT volume_no), 0) FROM passages), 1) AS volume_count, COALESCE((SELECT NULLIF(COUNT(DISTINCT printed_page_no), 0) FROM passages), (SELECT NULLIF(COUNT(DISTINCT pdf_page_no), 0) FROM passages), (SELECT NULLIF(COUNT(*), 0) FROM passages)) AS page_count FROM book_meta LIMIT 1;`)
		if err != nil {
			http.Error(w, "failed to read book metadata", http.StatusInternalServerError)
			return
		}
		tocJSON, err := querySQLiteJSON(r.Context(), dbPath, `SELECT node_id, parent_id, title, start_passage_id, pdf_page_no, sort_order FROM toc_nodes ORDER BY sort_order, node_id;`)
		if err != nil {
			http.Error(w, "failed to read table of contents", http.StatusInternalServerError)
			return
		}
		var metadata []map[string]any
		if err := json.Unmarshal(metaJSON, &metadata); err != nil || len(metadata) == 0 {
			http.Error(w, "book metadata is empty or invalid", http.StatusInternalServerError)
			return
		}
		meta := metadata[0]
		if meta["book_id"] != bookID || meta["edition_id"] != editionID {
			http.Error(w, "book edition metadata mismatch", http.StatusConflict)
			return
		}
		if !rightsStatusIsPublic(meta["rights_status"]) {
			http.Error(w, "book is not publicly available", http.StatusNotFound)
			return
		}
		// The stored flag alone is not sufficient AMD-02 evidence. Until the
		// signed manifest and all six provenance conditions are verified here,
		// keep this endpoint fail-closed.
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"book_id": bookID, "edition_id": editionID, "version": meta["version"],
			"title": meta["title"], "language": meta["language"], "rtl_script": meta["rtl_script"],
			"book_format": meta["book_format"], "is_print_verified": false,
			"edition_label": meta["edition_label"], "publisher_id": meta["publisher_id"],
			"publisher_name": meta["publisher_name"], "source_hash": meta["source_hash"],
			"rights_status": meta["rights_status"], "volume_count": meta["volume_count"],
			"page_count": meta["page_count"], "pdf_object_key": nil, "toc_nodes": json.RawMessage(tocJSON),
		})
	})

	mux.HandleFunc("GET /api/v1/books/{book_id}/{edition_id}/passages", func(w http.ResponseWriter, r *http.Request) {
		bookID, editionID := r.PathValue("book_id"), r.PathValue("edition_id")
		dbPath, status := resolveBookDatabase(localBooksDir, bookID, editionID)
		if status != 0 {
			http.Error(w, "book or edition not found", status)
			return
		}
		readable, err := bookDatabaseIsPublic(r.Context(), dbPath)
		if err != nil {
			http.Error(w, "failed to validate book rights", http.StatusInternalServerError)
			return
		}
		if !readable {
			http.Error(w, "book is not publicly available", http.StatusNotFound)
			return
		}
		query := `SELECT passage_id, seq_no, toc_node_id, volume_no, printed_page_no, pdf_page_no, body_display, content_json FROM passages`
		var clauses []string
		if passageID := strings.TrimSpace(r.URL.Query().Get("passage_id")); passageID != "" {
			clauses = append(clauses, `passage_id = '`+strings.ReplaceAll(passageID, "'", "''")+`'`)
		}
		for _, key := range []string{"volume_no", "printed_page_no", "pdf_page_no"} {
			if raw := r.URL.Query().Get(key); raw != "" {
				value, err := strconv.Atoi(raw)
				if err != nil || value < 1 {
					http.Error(w, key+" must be a positive integer", http.StatusBadRequest)
					return
				}
				clauses = append(clauses, key+" = "+strconv.Itoa(value))
			}
		}
		if len(clauses) > 0 {
			query += ` WHERE ` + strings.Join(clauses, ` AND `)
		}
		limit := 20
		if raw := r.URL.Query().Get("limit"); raw != "" {
			value, err := strconv.Atoi(raw)
			if err != nil || value < 1 || value > 50 {
				http.Error(w, "limit must be between 1 and 50", http.StatusBadRequest)
				return
			}
			limit = value
		}
		query += ` ORDER BY seq_no LIMIT ` + strconv.Itoa(limit) + `;`
		passagesJSON, err := querySQLiteJSON(r.Context(), dbPath, query)
		if err != nil {
			http.Error(w, "failed to read passages", http.StatusInternalServerError)
			return
		}
		passagesJSON, err = decodeJSONArrayJSONField(passagesJSON, "content_json")
		if err != nil {
			http.Error(w, "passage content is invalid", http.StatusInternalServerError)
			return
		}
		footnotesJSON, err := querySQLiteJSON(r.Context(), dbPath, `SELECT footnote_id, passage_id, marker_index, body_display, content_json FROM footnotes ORDER BY passage_id, marker_index;`)
		if err != nil {
			http.Error(w, "failed to read footnotes", http.StatusInternalServerError)
			return
		}
		footnotesJSON, err = decodeJSONArrayJSONField(footnotesJSON, "content_json")
		if err != nil {
			http.Error(w, "footnote content is invalid", http.StatusInternalServerError)
			return
		}
		pageMappingsJSON := json.RawMessage(`[]`)
		hasMappings, err := sqliteHasTable(r.Context(), dbPath, "page_mappings")
		if err != nil {
			http.Error(w, "failed to inspect page mappings", http.StatusInternalServerError)
			return
		}
		if hasMappings {
			pageMappingsJSON, err = querySQLiteJSON(r.Context(), dbPath, `SELECT pdf_edition_id, passage_id, volume_no, printed_page_no, pdf_page_no FROM page_mappings ORDER BY pdf_page_no;`)
			if err != nil {
				http.Error(w, "failed to read page mappings", http.StatusInternalServerError)
				return
			}
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"book_id": bookID, "edition_id": editionID, "is_print_verified": false,
			"passages": passagesJSON, "footnotes": footnotesJSON, "page_mappings": pageMappingsJSON,
		})
	})

	mux.HandleFunc("GET /api/v1/search", func(w http.ResponseWriter, r *http.Request) {
		rawQuery := strings.TrimSpace(r.URL.Query().Get("q"))
		mode := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("mode")))
		if mode == "" {
			mode = "exact"
		}
		if mode != "exact" && mode != "broad" {
			http.Error(w, "mode must be exact or broad", http.StatusBadRequest)
			return
		}
		limit := 20
		if rawLimit := r.URL.Query().Get("limit"); rawLimit != "" {
			parsed, err := strconv.Atoi(rawLimit)
			if err != nil || parsed < 1 || parsed > 100 {
				http.Error(w, "limit must be between 1 and 100", http.StatusBadRequest)
				return
			}
			limit = parsed
		}
		printVerifiedOnly := false
		if raw := r.URL.Query().Get("is_print_verified_only"); raw != "" {
			parsed, err := strconv.ParseBool(raw)
			if err != nil {
				http.Error(w, "is_print_verified_only must be a boolean", http.StatusBadRequest)
				return
			}
			printVerifiedOnly = parsed
		}
		if rawQuery == "" {
			w.Header().Set("Content-Type", "application/json")
			_ = json.NewEncoder(w).Encode(searchResponse{Mode: mode, TotalHits: 0, Hits: []searchResponseHit{}})
			return
		}
		// The index's stored boolean is not an AMD-02 attestation. Until this API
		// verifies the detached signature and all provenance conditions, verified-
		// only requests fail closed and all returned hits remain unverified.
		if printVerifiedOnly {
			w.Header().Set("Content-Type", "application/json")
			_ = json.NewEncoder(w).Encode(searchResponse{Mode: mode, TotalHits: 0, Hits: []searchResponseHit{}})
			return
		}
		totalHits, hits, err := runTantivySearch(r.Context(), cfg.SearchBinary, cfg.TantivyIndexDir, rawQuery, mode, false, limit)
		if err != nil {
			log.Printf("Tantivy search failed: %v", err)
			http.Error(w, "search index unavailable", http.StatusServiceUnavailable)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(searchResponse{Mode: mode, TotalHits: totalHits, Hits: hits})
	})

	mux.HandleFunc("GET /api/v1/dictionary", func(w http.ResponseWriter, r *http.Request) {
		handleDictionaryLookup(w, r, cfg.SearchBinary, resolveDictionaryIndexDir(cfg.TantivyIndexDir))
	})

	mux.HandleFunc("GET /books/{key...}", func(w http.ResponseWriter, r *http.Request) {
		storage.ServeArtifactWithRange(w, r, store, r.PathValue("key"))
	})

	srv := &http.Server{
		Addr:              cfg.ListenAddr,
		Handler:           corsHandler,
		ReadHeaderTimeout: 5 * time.Second,
	}

	go func() {
		log.Printf("Maktabatul Kabeer API listening on %s (storage=%s)", cfg.ListenAddr, localBooksDir)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("server error: %v", err)
		}
	}()

	<-ctx.Done()
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = srv.Shutdown(shutdownCtx)
}

// corsMiddleware supports the write methods used by the auth, sync, and account
// contracts. Wildcard origins are deliberately non-credentialed; cookie-based
// clients must use an explicit origin allow-list.
func corsMiddleware(next http.Handler, allowedOrigins []string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		origin := strings.TrimSpace(r.Header.Get("Origin"))
		allowedOrigin, allowed, wildcard := matchCORSOrigin(origin, allowedOrigins)
		if origin != "" && allowed {
			w.Header().Set("Access-Control-Allow-Origin", allowedOrigin)
			w.Header().Add("Vary", "Origin")
			w.Header().Set("Access-Control-Allow-Methods", "GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS")
			w.Header().Set("Access-Control-Allow-Headers", "Accept, Authorization, Content-Type, Range, If-Range, If-Match, X-Request-ID, Idempotency-Key")
			w.Header().Set("Access-Control-Expose-Headers", "ETag, Content-Range, Accept-Ranges, Content-Length, X-Request-ID")
			w.Header().Set("Access-Control-Max-Age", "600")
			if !wildcard {
				w.Header().Set("Access-Control-Allow-Credentials", "true")
			}
		}
		if r.Method == http.MethodOptions {
			if origin != "" && !allowed {
				http.Error(w, "CORS origin is not allowed", http.StatusForbidden)
				return
			}
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func matchCORSOrigin(origin string, allowedOrigins []string) (allowedOrigin string, allowed, wildcard bool) {
	if origin == "" {
		return "", false, false
	}
	for _, candidate := range allowedOrigins {
		if candidate == "*" {
			return "*", true, true
		}
		if candidate == origin {
			return origin, true, false
		}
	}
	return "", false, false
}

type databasePinger interface {
	Ping(context.Context) error
}

func healthHandler(database databasePinger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		pingCtx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
		defer cancel()

		resp := HealthResponse{
			Status:   "ok",
			Database: "connected",
			TimeUTC:  time.Now().UTC().Format(time.RFC3339),
		}
		statusCode := http.StatusOK

		if err := database.Ping(pingCtx); err != nil {
			log.Printf("health database ping failed")
			resp.Status = "degraded"
			resp.Database = "unreachable"
			resp.Error = "database unavailable"
			statusCode = http.StatusServiceUnavailable
		}

		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(statusCode)
		_ = json.NewEncoder(w).Encode(resp)
	})
}

var validBookID = regexp.MustCompile(`^[a-zA-Z0-9_-]+$`)
var validEditionID = regexp.MustCompile(`^[a-zA-Z0-9_-]+$`)

type localCatalogManifest struct {
	ManifestVersion int `json:"manifest_version"`
	Books           []struct {
		BookID          string          `json:"book_id"`
		EditionID       string          `json:"edition_id"`
		Version         int             `json:"version"`
		BookFormat      string          `json:"book_format"`
		IsPrintVerified bool            `json:"is_print_verified"`
		DbArtifact      json.RawMessage `json:"db_artifact"`
		PdfArtifact     json.RawMessage `json:"pdf_artifact"`
	} `json:"books"`
}

type catalogBookMetadata struct {
	BookID          string          `json:"book_id"`
	EditionID       string          `json:"edition_id"`
	Version         int             `json:"version"`
	Title           string          `json:"title"`
	Language        string          `json:"language"`
	RtlScript       string          `json:"rtl_script"`
	BookFormat      string          `json:"book_format"`
	IsPrintVerified bool            `json:"is_print_verified"`
	EditionLabel    *string         `json:"edition_label"`
	PublisherID     *string         `json:"publisher_id"`
	PublisherName   *string         `json:"publisher_name"`
	RightsStatus    string          `json:"rights_status"`
	VolumeCount     int             `json:"volume_count"`
	PageCount       *int            `json:"page_count"`
	Excerpt         string          `json:"excerpt"`
	DbArtifact      json.RawMessage `json:"db_artifact"`
	PdfArtifact     json.RawMessage `json:"pdf_artifact"`
}

type catalogBooksResponse struct {
	ManifestVersion int                   `json:"manifest_version"`
	Books           []catalogBookMetadata `json:"books"`
}

// buildCatalogBooksResponse enriches catalog manifest entries with live SQLite
// book_meta and first-passage excerpts without modifying the signed manifest.
// Print verification stays strictly fail-closed until full AMD-02 attestation exists.
func buildCatalogBooksResponse(ctx context.Context, booksRoot string) (catalogBooksResponse, int, error) {
	manifestPath := filepath.Join(booksRoot, "manifests", "catalog-v1.json")
	manifestBytes, err := os.ReadFile(manifestPath)
	if err != nil {
		return catalogBooksResponse{}, http.StatusNotFound, err
	}
	var manifest localCatalogManifest
	if err := json.Unmarshal(manifestBytes, &manifest); err != nil {
		return catalogBooksResponse{}, http.StatusServiceUnavailable, err
	}

	items := make([]catalogBookMetadata, 0, len(manifest.Books))
	for _, entry := range manifest.Books {
		dbArt := entry.DbArtifact
		if len(dbArt) == 0 {
			dbArt = json.RawMessage("null")
		}
		pdfArt := entry.PdfArtifact
		if len(pdfArt) == 0 {
			pdfArt = json.RawMessage("null")
		}

		item := catalogBookMetadata{
			BookID:          entry.BookID,
			EditionID:       entry.EditionID,
			Version:         entry.Version,
			Title:           entry.BookID,
			Language:        "ur",
			RtlScript:       "Arab",
			BookFormat:      entry.BookFormat,
			IsPrintVerified: false,
			RightsStatus:    "public_domain",
			VolumeCount:     1,
			Excerpt:         "",
			DbArtifact:      dbArt,
			PdfArtifact:     pdfArt,
		}

		dbPath, status := resolveBookDatabase(booksRoot, entry.BookID, entry.EditionID)
		if status != 0 {
			items = append(items, item)
			continue
		}

		metaJSON, err := querySQLiteJSON(
			ctx,
			dbPath,
			`SELECT book_id, edition_id, version, title, language, rtl_script, book_format, edition_label, publisher_id, publisher_name, rights_status, COALESCE((SELECT NULLIF(COUNT(DISTINCT volume_no), 0) FROM passages), 1) AS volume_count, COALESCE((SELECT NULLIF(COUNT(DISTINCT printed_page_no), 0) FROM passages), (SELECT NULLIF(COUNT(DISTINCT pdf_page_no), 0) FROM passages), (SELECT NULLIF(COUNT(*), 0) FROM passages)) AS page_count, COALESCE((SELECT substr(body_display, 1, 220) FROM passages ORDER BY seq_no LIMIT 1), '') AS excerpt FROM book_meta LIMIT 1;`,
		)
		if err != nil {
			items = append(items, item)
			continue
		}

		var rows []struct {
			BookID        string  `json:"book_id"`
			EditionID     string  `json:"edition_id"`
			Version       int     `json:"version"`
			Title         string  `json:"title"`
			Language      string  `json:"language"`
			RtlScript     string  `json:"rtl_script"`
			BookFormat    string  `json:"book_format"`
			EditionLabel  *string `json:"edition_label"`
			PublisherID   *string `json:"publisher_id"`
			PublisherName *string `json:"publisher_name"`
			RightsStatus  string  `json:"rights_status"`
			VolumeCount   int     `json:"volume_count"`
			PageCount     *int    `json:"page_count"`
			Excerpt       string  `json:"excerpt"`
		}
		if err := json.Unmarshal(metaJSON, &rows); err != nil || len(rows) == 0 {
			items = append(items, item)
			continue
		}
		row := rows[0]
		if !rightsStatusIsPublic(row.RightsStatus) {
			continue
		}
		if row.Title != "" {
			item.Title = row.Title
		}
		if row.Language != "" {
			item.Language = row.Language
		}
		if row.RtlScript != "" {
			item.RtlScript = row.RtlScript
		}
		if row.BookFormat != "" {
			item.BookFormat = row.BookFormat
		}
		item.EditionLabel = row.EditionLabel
		item.PublisherID = row.PublisherID
		item.PublisherName = row.PublisherName
		item.RightsStatus = row.RightsStatus
		if row.VolumeCount > 0 {
			item.VolumeCount = row.VolumeCount
		}
		item.PageCount = row.PageCount
		item.Excerpt = strings.TrimSpace(row.Excerpt)
		items = append(items, item)
	}

	return catalogBooksResponse{
		ManifestVersion: manifest.ManifestVersion,
		Books:           items,
	}, 0, nil
}

// resolveBookDatabase resolves a path only from a manifest entry and validates
// both route identifiers before joining them to the local artifact root.
func resolveBookDatabase(booksRoot, bookID, editionID string) (string, int) {
	if !validBookID.MatchString(bookID) || !validEditionID.MatchString(editionID) {
		return "", http.StatusBadRequest
	}
	manifestPath := filepath.Join(booksRoot, "manifests", "catalog-v1.json")
	manifestBytes, err := os.ReadFile(manifestPath)
	if err != nil {
		return "", http.StatusServiceUnavailable
	}
	var manifest localCatalogManifest
	if err := json.Unmarshal(manifestBytes, &manifest); err != nil {
		return "", http.StatusServiceUnavailable
	}
	for _, entry := range manifest.Books {
		if entry.BookID != bookID || entry.EditionID != editionID || entry.Version < 1 {
			continue
		}
		editionScopedPath := filepath.Join(booksRoot, "books", bookID, editionID, "v"+strconv.Itoa(entry.Version), "book.db")
		if _, err := os.Stat(editionScopedPath); err == nil {
			return editionScopedPath, 0
		}
		// Fallback for legacy pre-edition-scoped synthetic fixtures.
		legacyPath := filepath.Join(booksRoot, "books", bookID, "v"+strconv.Itoa(entry.Version), "book.db")
		if _, err := os.Stat(legacyPath); err == nil {
			return legacyPath, 0
		}
		return "", http.StatusNotFound
	}
	return "", http.StatusNotFound
}

func decodeJSONArrayJSONField(raw json.RawMessage, field string) (json.RawMessage, error) {
	var rows []map[string]json.RawMessage
	if err := json.Unmarshal(raw, &rows); err != nil {
		return nil, err
	}
	for _, row := range rows {
		value, ok := row[field]
		if !ok || string(value) == "null" {
			continue
		}
		var encoded string
		if err := json.Unmarshal(value, &encoded); err != nil {
			return nil, fmt.Errorf("%s is not JSON text: %w", field, err)
		}
		var parsed json.RawMessage
		if err := json.Unmarshal([]byte(encoded), &parsed); err != nil {
			return nil, fmt.Errorf("%s contains invalid JSON: %w", field, err)
		}
		row[field] = parsed
	}
	return json.Marshal(rows)
}

func sqliteHasTable(ctx context.Context, dbPath, table string) (bool, error) {
	if table != "page_mappings" {
		return false, fmt.Errorf("unsupported SQLite table check: %s", table)
	}
	raw, err := querySQLiteJSON(ctx, dbPath, `SELECT COUNT(*) AS table_count FROM sqlite_master WHERE type = 'table' AND name = 'page_mappings';`)
	if err != nil {
		return false, err
	}
	var rows []struct {
		Count int `json:"table_count"`
	}
	if err := json.Unmarshal(raw, &rows); err != nil {
		return false, err
	}
	return len(rows) == 1 && rows[0].Count > 0, nil
}

func rightsStatusIsPublic(value any) bool {
	status, ok := value.(string)
	if !ok {
		return false
	}
	switch status {
	case "public_domain", "authorized_partner", "open_license":
		return true
	default:
		return false
	}
}

func bookDatabaseIsPublic(ctx context.Context, dbPath string) (bool, error) {
	raw, err := querySQLiteJSON(ctx, dbPath, `SELECT rights_status FROM book_meta LIMIT 1;`)
	if err != nil {
		return false, err
	}
	var rows []map[string]any
	if err := json.Unmarshal(raw, &rows); err != nil {
		return false, err
	}
	if len(rows) != 1 {
		return false, nil
	}
	return rightsStatusIsPublic(rows[0]["rights_status"]), nil
}

type searchRequest struct {
	Query             string   `json:"query"`
	Mode              string   `json:"mode"`
	BookIDsFilter     []string `json:"book_ids_filter"`
	PrintVerifiedOnly bool     `json:"print_verified_only"`
	Limit             int      `json:"limit"`
}

type tantivySearchHit struct {
	BookID          string `json:"book_id"`
	EditionID       string `json:"edition_id"`
	PassageID       string `json:"passage_id"`
	VolumeNo        *int64 `json:"volume_no"`
	PrintedPageNo   *int64 `json:"printed_page_no"`
	BodyDisplay     string `json:"body_display"`
	IsPrintVerified bool   `json:"is_print_verified"`
}

type tantivySearchOutput struct {
	TotalHits int                `json:"total_hits"`
	Hits      []tantivySearchHit `json:"hits"`
}

type searchResponse struct {
	Mode      string              `json:"mode"`
	TotalHits int                 `json:"total_hits"`
	Hits      []searchResponseHit `json:"hits"`
}

type searchResponseHit struct {
	BookID          string  `json:"book_id"`
	EditionID       string  `json:"edition_id"`
	PassageID       string  `json:"passage_id"`
	VolumeNo        *int64  `json:"volume_no"`
	PrintedPageNo   *int64  `json:"printed_page_no"`
	Snippet         string  `json:"snippet"`
	MarkOffsets     [][]int `json:"mark_offsets"`
	IsPrintVerified bool    `json:"is_print_verified"`
}

func runTantivySearch(ctx context.Context, binary, indexDir, query, mode string, printVerifiedOnly bool, limit int) (int, []searchResponseHit, error) {
	request := searchRequest{
		Query:             query,
		Mode:              mode,
		BookIDsFilter:     []string{},
		PrintVerifiedOnly: printVerifiedOnly,
		Limit:             limit,
	}
	payload, err := json.Marshal(request)
	if err != nil {
		return 0, nil, err
	}
	cmd := exec.CommandContext(ctx, binary, "--index-dir", indexDir)
	cmd.Stdin = strings.NewReader(string(payload))
	output, err := cmd.Output()
	if err != nil {
		return 0, nil, err
	}
	var searchOutput tantivySearchOutput
	if err := json.Unmarshal(output, &searchOutput); err != nil {
		return 0, nil, err
	}
	hits := make([]searchResponseHit, 0, len(searchOutput.Hits))
	for _, hit := range searchOutput.Hits {
		hits = append(hits, searchResponseHit{
			BookID:          hit.BookID,
			EditionID:       hit.EditionID,
			PassageID:       hit.PassageID,
			VolumeNo:        hit.VolumeNo,
			PrintedPageNo:   hit.PrintedPageNo,
			Snippet:         hit.BodyDisplay,
			MarkOffsets:     [][]int{},
			IsPrintVerified: false,
		})
	}
	return searchOutput.TotalHits, hits, nil
}

type dictionaryResponseHit struct {
	EntryID         string  `json:"entry_id"`
	BookID          string  `json:"book_id"`
	PassageID       string  `json:"passage_id"`
	HeadwordDisplay string  `json:"headword_display"`
	RootAr          *string `json:"root_ar"`
	Score           float32 `json:"score"`
}

type dictionaryResponse struct {
	Mode string                  `json:"mode"`
	Hits []dictionaryResponseHit `json:"hits"`
}

func resolveDictionaryIndexDir(passageIndexDir string) string {
	if override := strings.TrimSpace(os.Getenv("TANTIVY_DICT_INDEX_DIR")); override != "" {
		return override
	}
	return filepath.Join(filepath.Dir(passageIndexDir), "dict")
}

func handleDictionaryLookup(w http.ResponseWriter, r *http.Request, searchBinary, dictIndexDir string) {
	rawQuery := strings.TrimSpace(r.URL.Query().Get("q"))
	mode := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("mode")))
	if mode == "" {
		mode = "exact"
	}
	if mode != "exact" && mode != "broad" {
		http.Error(w, "mode must be exact or broad", http.StatusBadRequest)
		return
	}
	limit := 10
	if rawLimit := r.URL.Query().Get("limit"); rawLimit != "" {
		parsed, err := strconv.Atoi(rawLimit)
		if err != nil || parsed < 1 || parsed > 50 {
			http.Error(w, "limit must be between 1 and 50", http.StatusBadRequest)
			return
		}
		limit = parsed
	}
	if rawQuery == "" {
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(dictionaryResponse{Mode: mode, Hits: []dictionaryResponseHit{}})
		return
	}
	hits, err := runTantivyDictionaryLookup(r.Context(), searchBinary, dictIndexDir, rawQuery, mode, limit)
	if err != nil {
		log.Printf("Tantivy dictionary lookup failed: %v", err)
		http.Error(w, "dictionary index unavailable", http.StatusServiceUnavailable)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(dictionaryResponse{Mode: mode, Hits: hits})
}

func runTantivyDictionaryLookup(ctx context.Context, searchBinary, dictIndexDir, query, mode string, limit int) ([]dictionaryResponseHit, error) {
	reqBody, err := json.Marshal(map[string]any{
		"query": query,
		"mode":  mode,
		"limit": limit,
	})
	if err != nil {
		return nil, err
	}
	cmd := exec.CommandContext(ctx, searchBinary, "--dictionary", "--index-dir", dictIndexDir)
	cmd.Stdin = bytes.NewReader(reqBody)
	output, err := cmd.Output()
	if err != nil {
		return nil, err
	}
	var hits []dictionaryResponseHit
	if err := json.Unmarshal(output, &hits); err != nil {
		return nil, err
	}
	if hits == nil {
		hits = []dictionaryResponseHit{}
	}
	return hits, nil
}

func querySQLiteJSON(ctx context.Context, dbPath, query string) (json.RawMessage, error) {
	sqliteBin, err := resolveSQLiteBinary()
	if err != nil {
		return nil, err
	}
	cmd := exec.CommandContext(ctx, sqliteBin, "-json", "-readonly", dbPath, query)
	out, err := cmd.Output()
	if err != nil {
		return nil, err
	}
	trimmed := strings.TrimSpace(string(out))
	if trimmed == "" {
		return json.RawMessage("[]"), nil
	}
	return json.RawMessage(trimmed), nil
}

func resolveSQLiteBinary() (string, error) {
	if configured := strings.TrimSpace(os.Getenv("SQLITE3_BIN")); configured != "" {
		path, err := exec.LookPath(configured)
		if err != nil {
			return "", fmt.Errorf("SQLITE3_BIN %q could not be resolved: %w", configured, err)
		}
		return path, nil
	}

	path, err := exec.LookPath("sqlite3")
	if err != nil {
		return "", fmt.Errorf("sqlite3 executable not found on PATH; set SQLITE3_BIN to its path: %w", err)
	}
	return path, nil
}
