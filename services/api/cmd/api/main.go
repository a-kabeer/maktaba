package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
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

	// Prewarm catalog cache and verify index attestation on startup (never on each search).
	if prewarmed, pStatus, pErr := globalCatalogCache.GetOrLoad(ctx, localBooksDir); pErr == nil && pStatus == http.StatusOK {
		pubIDs, _ := globalCatalogCache.PublicBookIDs(ctx, localBooksDir)
		ok := globalIndexAttestation.IsVerifiedFastPath(localBooksDir, cfg.TantivyIndexDir, uint64(prewarmed.ManifestVersion), len(pubIDs))
		_, reason := globalIndexAttestation.Status()
		log.Printf("catalog prewarmed: manifest_v=%d public_books=%d index_fast_path=%v (%s)", prewarmed.ManifestVersion, len(pubIDs), ok, reason)
	} else {
		log.Printf("catalog prewarm skipped (status=%d err=%v)", pStatus, pErr)
	}

	mux.HandleFunc("GET /ready", func(w http.ResponseWriter, r *http.Request) {
		resp, status, err := globalCatalogCache.GetOrLoad(r.Context(), localBooksDir)
		if err != nil || status != http.StatusOK {
			http.Error(w, "catalog not ready", http.StatusServiceUnavailable)
			return
		}
		metaPath := filepath.Join(cfg.TantivyIndexDir, "meta.json")
		if _, err := os.Stat(metaPath); err != nil {
			http.Error(w, "search index not ready", http.StatusServiceUnavailable)
			return
		}
		// Probe the actual persistent search worker (not merely meta.json existence).
		probeCtx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()
		probePayload, _ := json.Marshal(searchRequest{
			Query:         "ready_probe",
			Mode:          "exact",
			BookIDsFilter: []string{},
			Limit:         1,
		})
		if _, err := getSearchWorkerPool(cfg.SearchBinary, cfg.TantivyIndexDir).Search(probeCtx, probePayload); err != nil {
			http.Error(w, "search worker not ready", http.StatusServiceUnavailable)
			return
		}
		attOK, attReason := globalIndexAttestation.Status()
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"status":           "ready",
			"manifest_version": resp.ManifestVersion,
			"public_books":     len(resp.Books),
			"search_index":     "available",
			"search_worker":    "ok",
			"index_fast_path":  attOK,
			"index_status":     attReason,
		})
	})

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

	mux.HandleFunc("GET /api/v1/catalog/books", catalogBooksHandler(localBooksDir))

	mux.HandleFunc("GET /api/v1/books/{book_id}/{edition_id}", func(w http.ResponseWriter, r *http.Request) {
		bookID, editionID := r.PathValue("book_id"), r.PathValue("edition_id")
		dbPath, release, status := resolveBookDatabasePinned(localBooksDir, bookID, editionID)
		if status != 0 {
			http.Error(w, "book or edition not found", status)
			return
		}
		defer release()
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
			"page_count": meta["page_count"],
			"pdf_object_key": resolvePdfObjectKey(localBooksDir, bookID, editionID),
			"cover_object_key": resolveCoverObjectKey(localBooksDir, bookID, editionID),
			"toc_nodes": json.RawMessage(tocJSON),
		})
	})

	mux.HandleFunc("GET /api/v1/books/{book_id}/{edition_id}/passages", func(w http.ResponseWriter, r *http.Request) {
		bookID, editionID := r.PathValue("book_id"), r.PathValue("edition_id")
		dbPath, release, status := resolveBookDatabasePinned(localBooksDir, bookID, editionID)
		if status != 0 {
			http.Error(w, "book or edition not found", status)
			return
		}
		defer release()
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
		publicBookIDs, ok := globalCatalogCache.PublicBookIDs(r.Context(), localBooksDir)
		if !ok || len(publicBookIDs) == 0 {
			w.Header().Set("Content-Type", "application/json")
			_ = json.NewEncoder(w).Encode(searchResponse{Mode: mode, TotalHits: 0, Hits: []searchResponseHit{}})
			return
		}
		// Verified public-only index fast path: skips sending thousands of book_ids_filter terms
		// ONLY when the signed index attestation matches manifest_version, catalog.db, meta.json,
		// and every immutable segment file SHA-256 (verified once per generation, never per query).
		// Fails closed to pre-ranking book_ids_filter on any failure or rights change.
		queryBookFilter := publicBookIDs
		fastPathVerified := false
		if catResp, cStatus, cErr := globalCatalogCache.GetOrLoad(r.Context(), localBooksDir); cErr == nil && cStatus == http.StatusOK {
			if globalIndexAttestation.IsVerifiedFastPath(localBooksDir, cfg.TantivyIndexDir, uint64(catResp.ManifestVersion), len(publicBookIDs)) {
				queryBookFilter = []string{}
				fastPathVerified = true
			}
		}
		// Fail closed if fallback filter cannot safely fit inside the 1 MiB search request limit.
		if !fastPathVerified {
			if filterBytes, mErr := json.Marshal(queryBookFilter); mErr != nil || len(filterBytes) > 512*1024 {
				http.Error(w, "search authorization filter unavailable", http.StatusServiceUnavailable)
				return
			}
		}
		totalHits, hits, err := runTantivySearchWithFilter(r.Context(), cfg.SearchBinary, cfg.TantivyIndexDir, rawQuery, mode, false, limit, queryBookFilter)
		if err != nil {
			log.Printf("Tantivy search failed: %v", err)
			http.Error(w, "search index unavailable", http.StatusServiceUnavailable)
			return
		}
		// Defense-in-depth edition-level rights check after query-level book_id filtering.
		publicHits := make([]searchResponseHit, 0, len(hits))
		for _, h := range hits {
			if globalCatalogCache.IsPublicBook(r.Context(), localBooksDir, h.BookID, h.EditionID) {
				publicHits = append(publicHits, h)
			}
		}
		if len(publicHits) != len(hits) {
			totalHits = len(publicHits)
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(searchResponse{Mode: mode, TotalHits: totalHits, Hits: publicHits})
	})

	mux.HandleFunc("GET /api/v1/dictionary", func(w http.ResponseWriter, r *http.Request) {
		handleDictionaryLookup(w, r, cfg.SearchBinary, resolveDictionaryIndexDir(cfg.TantivyIndexDir))
	})

	mux.HandleFunc("GET /books/{key...}", func(w http.ResponseWriter, r *http.Request) {
		key, ok := globalCatalogCache.IsPublicArtifactKey(r.Context(), localBooksDir, r.PathValue("key"))
		if !ok {
			http.Error(w, "book artifact not found", http.StatusNotFound)
			return
		}
		storage.ServeArtifactWithRange(w, r, store, key)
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

type localCatalogDBArtifact struct {
	URL       string `json:"url"`
	ObjectKey string `json:"object_key"`
	Sha256Raw string `json:"sha256_raw"`
	DbSha256  string `json:"db_sha256"`
	Sha256Zst string `json:"sha256_zst"`
	ZstSha256 string `json:"zst_sha256"`
}

type localCatalogManifest struct {
	ManifestVersion int                     `json:"manifest_version"`
	CatalogDb       *localCatalogDBArtifact `json:"catalog_db"`
	Books           []struct {
		BookID          string          `json:"book_id"`
		EditionID       string          `json:"edition_id"`
		Version         int             `json:"version"`
		BookFormat      string          `json:"book_format"`
		IsPrintVerified bool            `json:"is_print_verified"`
		DbArtifact      json.RawMessage `json:"db_artifact"`
		PdfArtifact     json.RawMessage `json:"pdf_artifact"`
		CoverArtifact   json.RawMessage `json:"cover_artifact"`
	} `json:"books"`
}

const (
	canonicalCatalogDBZstURL     = "catalog/catalog.db.zst"
	printParityStatusNotVerified = "NOT_VERIFIED"
	printParityStatusVerified    = "VERIFIED"
	printParityStatusPartial     = "PARTIAL"
	printParityStatusMismatch    = "MISMATCH"
)

var validSHA256Hex = regexp.MustCompile(`^[0-9a-f]{64}$`)

type catalogBookMetadata struct {
	BookID            string          `json:"book_id"`
	EditionID         string          `json:"edition_id"`
	Version           int             `json:"version"`
	Title             string          `json:"title"`
	AuthorName        *string         `json:"author_name"`
	CategoryName      *string         `json:"category_name"`
	Language          string          `json:"language"`
	RtlScript         string          `json:"rtl_script"`
	BookFormat        string          `json:"book_format"`
	IsPrintVerified   bool            `json:"is_print_verified"`
	PrintParityStatus string          `json:"print_parity_status"`
	EditionLabel      *string         `json:"edition_label"`
	PublisherID       *string         `json:"publisher_id"`
	PublisherName     *string         `json:"publisher_name"`
	SourceHash        *string         `json:"source_hash"`
	RightsStatus      string          `json:"rights_status"`
	VolumeCount       int             `json:"volume_count"`
	PageCount         *int            `json:"page_count"`
	Excerpt           string          `json:"excerpt"`
	DbArtifact        json.RawMessage `json:"db_artifact"`
	PdfArtifact       json.RawMessage `json:"pdf_artifact"`
	CoverArtifact     json.RawMessage `json:"cover_artifact"`
}

type catalogBooksResponse struct {
	ManifestVersion int                   `json:"manifest_version"`
	Total           int                   `json:"total"`
	Books           []catalogBookMetadata `json:"books"`
}

type catalogBookKey struct {
	BookID    string
	EditionID string
}

type catalogDBRow struct {
	BookID                   string  `json:"book_id"`
	EditionID                string  `json:"edition_id"`
	Version                  int     `json:"version"`
	Language                 string  `json:"language"`
	RtlScript                string  `json:"rtl_script"`
	BookFormat               string  `json:"book_format"`
	TitleAr                  *string `json:"title_ar"`
	TitleUr                  *string `json:"title_ur"`
	TitleEn                  *string `json:"title_en"`
	EditionLabel             *string `json:"edition_label"`
	PublisherID              *string `json:"publisher_id"`
	PublisherNameAr          *string `json:"publisher_name_ar"`
	PublisherNameUr          *string `json:"publisher_name_ur"`
	PublisherNameEn          *string `json:"publisher_name_en"`
	SourceHash               *string `json:"source_hash"`
	RightsStatus             string  `json:"rights_status"`
	IsHidden                 int     `json:"is_hidden"`
	VolumeCount              int     `json:"volume_count"`
	PageCount                *int    `json:"page_count"`
	IsPrintVerified          int     `json:"is_print_verified"`
	PrintParityStatus        string  `json:"print_parity_status"`
	PrintParityEvidenceRef   *string `json:"print_parity_evidence_ref"`
	PrintParityCoverage      string  `json:"print_parity_coverage"`
	PrintParityVerifiedAtUTC *string `json:"print_parity_verified_at_utc"`
	CategoryNameAr           *string `json:"category_name_ar"`
	CategoryNameUr           *string `json:"category_name_ur"`
	CategoryNameEn           *string `json:"category_name_en"`
	AuthorNameAr             *string `json:"author_name_ar"`
	AuthorNameUr             *string `json:"author_name_ur"`
	AuthorNameEn             *string `json:"author_name_en"`
	EvidenceArtifactVerified int     `json:"evidence_artifact_verified"`
}

const catalogBooksBatchQuery = `SELECT
  b.book_id,
  b.edition_id,
  b.version,
  b.language,
  b.rtl_script,
  b.book_format,
  b.title_ar,
  b.title_ur,
  b.title_en,
  b.edition_label,
  b.publisher_id,
  p.name_ar AS publisher_name_ar,
  p.name_ur AS publisher_name_ur,
  p.name_en AS publisher_name_en,
  b.source_hash,
  b.rights_status,
  b.is_hidden,
  b.volume_count,
  b.page_count,
  b.is_print_verified,
  b.print_parity_status,
  b.print_parity_evidence_ref,
  b.print_parity_coverage,
  b.print_parity_verified_at_utc,
  c.name_ar AS category_name_ar,
  c.name_ur AS category_name_ur,
  c.name_en AS category_name_en,
  (SELECT a.name_ar FROM book_authors ba JOIN authors a ON a.author_id = ba.author_id WHERE ba.book_id = b.book_id AND ba.edition_id = b.edition_id AND ba.role = 'author' ORDER BY ba.sort_order ASC, ba.author_id ASC LIMIT 1) AS author_name_ar,
  (SELECT a.name_ur FROM book_authors ba JOIN authors a ON a.author_id = ba.author_id WHERE ba.book_id = b.book_id AND ba.edition_id = b.edition_id AND ba.role = 'author' ORDER BY ba.sort_order ASC, ba.author_id ASC LIMIT 1) AS author_name_ur,
  (SELECT a.name_en FROM book_authors ba JOIN authors a ON a.author_id = ba.author_id WHERE ba.book_id = b.book_id AND ba.edition_id = b.edition_id AND ba.role = 'author' ORDER BY ba.sort_order ASC, ba.author_id ASC LIMIT 1) AS author_name_en,
  CASE WHEN ea.evidence_ref IS NOT NULL THEN 1 ELSE 0 END AS evidence_artifact_verified
FROM books b
LEFT JOIN categories c ON c.category_id = b.category_id
LEFT JOIN publishers p ON p.publisher_id = b.publisher_id
LEFT JOIN evidence_artifacts ea
  ON ea.evidence_ref = b.print_parity_evidence_ref
 AND ea.artifact_type = 'PARITY_AUDIT_LOG'
 AND ea.verification_state = 'VERIFIED';`

func catalogBooksHandler(localBooksDir string) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		resp, status, err := globalCatalogCache.GetOrLoad(r.Context(), localBooksDir)
		if err != nil {
			log.Printf("catalog books metadata failed: %v", err)
			http.Error(w, "catalog metadata unavailable", status)
			return
		}
		opts := parseCatalogFilterOptions(r)
		out, _ := filterAndPaginateCatalog(resp, opts)
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(out)
	}
}

func trimOptionalString(value *string) *string {
	if value == nil {
		return nil
	}
	trimmed := strings.TrimSpace(*value)
	if trimmed == "" {
		return nil
	}
	return &trimmed
}

// selectLocalizedName resolves a display name in book-language-first fallback order:
//   - "ur" (and default): ur -> ar -> en
//   - "ar": ar -> ur -> en
//   - "en": en -> ur -> ar
// Returns nil when all localized fields are NULL or whitespace-only (never falls back to raw IDs).
func selectLocalizedName(lang string, nameUr, nameAr, nameEn *string) *string {
	var order []*string
	switch strings.ToLower(strings.TrimSpace(lang)) {
	case "ar":
		order = []*string{nameAr, nameUr, nameEn}
	case "en":
		order = []*string{nameEn, nameUr, nameAr}
	default:
		order = []*string{nameUr, nameAr, nameEn}
	}
	for _, candidate := range order {
		if trimmed := trimOptionalString(candidate); trimmed != nil {
			return trimmed
		}
	}
	return nil
}

func normalizeManifestObjectPath(raw string) string {
	return strings.TrimPrefix(strings.TrimSpace(raw), "/")
}

// validateCatalogDBDescriptor checks that the manifest catalog_db descriptor points to
// catalog/catalog.db.zst, has no conflicting canonical/legacy aliases, and provides a
// valid 64-char lowercase hex SHA-256 for the uncompressed catalog/catalog.db file.
func validateCatalogDBDescriptor(art *localCatalogDBArtifact) (string, bool) {
	if art == nil {
		return "", false
	}
	urlPath := normalizeManifestObjectPath(art.URL)
	objPath := normalizeManifestObjectPath(art.ObjectKey)
	if urlPath != "" && objPath != "" && urlPath != objPath {
		return "", false
	}
	effectivePath := urlPath
	if effectivePath == "" {
		effectivePath = objPath
	}
	if effectivePath != canonicalCatalogDBZstURL {
		return "", false
	}

	rawLegacy := strings.ToLower(strings.TrimSpace(art.Sha256Raw))
	rawCanon := strings.ToLower(strings.TrimSpace(art.DbSha256))
	if rawLegacy != "" && rawCanon != "" && rawLegacy != rawCanon {
		return "", false
	}
	expectedRaw := rawLegacy
	if expectedRaw == "" {
		expectedRaw = rawCanon
	}
	if !validSHA256Hex.MatchString(expectedRaw) {
		return "", false
	}

	zstLegacy := strings.ToLower(strings.TrimSpace(art.Sha256Zst))
	zstCanon := strings.ToLower(strings.TrimSpace(art.ZstSha256))
	if zstLegacy != "" && zstCanon != "" && zstLegacy != zstCanon {
		return "", false
	}

	return expectedRaw, true
}

func verifyFileSHA256(path, expectedHex string) bool {
	info, err := os.Stat(path)
	if err != nil || info.IsDir() || info.Size() == 0 {
		return false
	}
	f, err := os.Open(path)
	if err != nil {
		return false
	}
	defer f.Close()

	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return false
	}
	return hex.EncodeToString(h.Sum(nil)) == expectedHex
}

// loadCatalogDBMetadata verifies LOCAL_BOOKS_DIR/catalog/catalog.db against the manifest
// catalog_db descriptor and SHA-256, then executes a single batch SQLite query for all rows.
// Returns nil when catalog.db is missing, invalid, or hash-mismatched so callers degrade
// gracefully without breaking legacy consumers.
func loadCatalogDBMetadata(ctx context.Context, booksRoot string, manifest localCatalogManifest) map[catalogBookKey]catalogDBRow {
	expectedRawSHA, ok := validateCatalogDBDescriptor(manifest.CatalogDb)
	if !ok {
		return nil
	}
	catalogDBPath := filepath.Join(booksRoot, "catalog", "catalog.db")
	if !verifyFileSHA256(catalogDBPath, expectedRawSHA) {
		return nil
	}
	rawJSON, err := querySQLiteJSON(ctx, catalogDBPath, catalogBooksBatchQuery)
	if err != nil {
		return nil
	}
	var rows []catalogDBRow
	if err := json.Unmarshal(rawJSON, &rows); err != nil {
		return nil
	}
	indexed := make(map[catalogBookKey]catalogDBRow, len(rows))
	for _, row := range rows {
		indexed[catalogBookKey{BookID: row.BookID, EditionID: row.EditionID}] = row
	}
	return indexed
}

func isValidCalendarUTCTimestamp(ts string) bool {
	if len(ts) != len("2006-01-02T15:04:05Z") {
		return false
	}
	parsed, err := time.Parse("2006-01-02T15:04:05Z", ts)
	if err != nil {
		return false
	}
	return parsed.UTC().Format("2006-01-02T15:04:05Z") == ts
}

// resolveCatalogBookParity enforces the strict AMD-02 fail-closed trust boundary.
// Independent server-side cryptographic manifest verification (Ed25519 trust bundle)
// AND a live VERIFIED PARITY_AUDIT_LOG record in evidence_artifacts are both required
// before emitting is_print_verified=true or any audited non-NOT_VERIFIED parity status.
// Until both prerequisites are provisioned, serverTrustVerified is false and every
// VERIFIED, PARTIAL, and MISMATCH claim fails closed to (false, "NOT_VERIFIED").
func resolveCatalogBookParity(
	serverTrustVerified bool,
	manifestClaimedVerified bool,
	catRow *catalogDBRow,
) (bool, string) {
	if !serverTrustVerified || catRow == nil || catRow.EvidenceArtifactVerified == 0 {
		return false, printParityStatusNotVerified
	}
	evidenceRef := trimOptionalString(catRow.PrintParityEvidenceRef)
	verifiedAt := trimOptionalString(catRow.PrintParityVerifiedAtUTC)
	if evidenceRef == nil || verifiedAt == nil || !isValidCalendarUTCTimestamp(*verifiedAt) {
		return false, printParityStatusNotVerified
	}
	status := strings.TrimSpace(catRow.PrintParityStatus)
	coverage := strings.TrimSpace(catRow.PrintParityCoverage)

	switch status {
	case printParityStatusVerified:
		coverageFull := coverage == "FULL_EDITION" ||
			(strings.HasPrefix(coverage, "FULL_EDITION:") && strings.TrimSpace(strings.TrimPrefix(coverage, "FULL_EDITION:")) != "")
		if manifestClaimedVerified &&
			catRow.IsPrintVerified == 1 &&
			coverageFull &&
			trimOptionalString(catRow.EditionLabel) != nil &&
			trimOptionalString(catRow.PublisherID) != nil &&
			trimOptionalString(catRow.SourceHash) != nil {
			return true, printParityStatusVerified
		}
	case printParityStatusPartial:
		if strings.HasPrefix(coverage, "PARTIAL:") && strings.TrimSpace(strings.TrimPrefix(coverage, "PARTIAL:")) != "" {
			return false, printParityStatusPartial
		}
	case printParityStatusMismatch:
		if strings.HasPrefix(coverage, "MISMATCH:") && strings.TrimSpace(strings.TrimPrefix(coverage, "MISMATCH:")) != "" {
			return false, printParityStatusMismatch
		}
	}
	return false, printParityStatusNotVerified
}

// buildCatalogBooksResponse enriches catalog manifest entries with verified catalog/catalog.db
// metadata (author, category, source_hash, visibility/rights) and per-book SQLite book_meta
// excerpts without modifying the signed manifest.
// AMD-02 trust boundary: the Go API currently lacks a server-side Ed25519 manifest trust bundle
// and MKB-102 does not populate evidence_artifacts, so print verification stays strictly
// fail-closed (is_print_verified=false, print_parity_status="NOT_VERIFIED").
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

	// One batch SQLite query against verified catalog/catalog.db (nil if missing/invalid/hash mismatch).
	catalogRows := loadCatalogDBMetadata(ctx, booksRoot, manifest)

	// Prerequisite gate: server-side Ed25519 trust bundle is not yet configured in services/api.
	const serverManifestTrustVerified = false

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
		coverArt := entry.CoverArtifact
		if len(coverArt) == 0 {
			coverArt = json.RawMessage("null")
		}

		var matchedCatRow *catalogDBRow
		publicRightsConfirmed := false
		if catalogRows != nil {
			// When a verified catalog.db is available, require an exact (book_id, edition_id, version)
			// match with is_hidden=0 and public rights_status; never let stale per-book metadata bypass
			// a missing or version-mismatched catalog entry.
			row, exists := catalogRows[catalogBookKey{BookID: entry.BookID, EditionID: entry.EditionID}]
			if !exists || row.IsHidden != 0 || !rightsStatusIsPublic(row.RightsStatus) || row.Version != entry.Version {
				continue
			}
			rowCopy := row
			matchedCatRow = &rowCopy
			publicRightsConfirmed = true
		}

		// Never default an unverified or unavailable book to public_domain.
		item := catalogBookMetadata{
			BookID:            entry.BookID,
			EditionID:         entry.EditionID,
			Version:           entry.Version,
			Title:             entry.BookID,
			AuthorName:        nil,
			CategoryName:      nil,
			Language:          "ur",
			RtlScript:         "Arab",
			BookFormat:        entry.BookFormat,
			IsPrintVerified:   false,
			PrintParityStatus: printParityStatusNotVerified,
			SourceHash:        nil,
			RightsStatus:      "",
			VolumeCount:       1,
			Excerpt:           "",
			DbArtifact:        dbArt,
			PdfArtifact:       pdfArt,
			CoverArtifact:     coverArt,
		}

		// Apply verified catalog.db metadata first (overridden by matching book_meta where richer).
		if matchedCatRow != nil {
			if strings.TrimSpace(matchedCatRow.Language) != "" {
				item.Language = strings.TrimSpace(matchedCatRow.Language)
			}
			if strings.TrimSpace(matchedCatRow.RtlScript) != "" {
				item.RtlScript = strings.TrimSpace(matchedCatRow.RtlScript)
			}
			if strings.TrimSpace(matchedCatRow.BookFormat) != "" {
				item.BookFormat = strings.TrimSpace(matchedCatRow.BookFormat)
			}
			if localizedTitle := selectLocalizedName(item.Language, matchedCatRow.TitleUr, matchedCatRow.TitleAr, matchedCatRow.TitleEn); localizedTitle != nil {
				item.Title = *localizedTitle
			}
			item.EditionLabel = trimOptionalString(matchedCatRow.EditionLabel)
			item.PublisherID = trimOptionalString(matchedCatRow.PublisherID)
			item.PublisherName = selectLocalizedName(item.Language, matchedCatRow.PublisherNameUr, matchedCatRow.PublisherNameAr, matchedCatRow.PublisherNameEn)
			item.SourceHash = trimOptionalString(matchedCatRow.SourceHash)
			item.RightsStatus = matchedCatRow.RightsStatus
			if matchedCatRow.VolumeCount > 0 {
				item.VolumeCount = matchedCatRow.VolumeCount
			}
			if matchedCatRow.PageCount != nil && *matchedCatRow.PageCount > 0 {
				item.PageCount = matchedCatRow.PageCount
			}
		}

		// Look up uncompressed per-book DB directly without re-parsing catalog-v1.json 3,838 times.
		dbPath := ""
		status := http.StatusNotFound
		if entry.Version >= 1 {
			edPath := filepath.Join(booksRoot, "books", entry.BookID, entry.EditionID, "v"+strconv.Itoa(entry.Version), "book.db")
			if _, err := os.Stat(edPath); err == nil {
				dbPath, status = edPath, 0
			} else {
				legPath := filepath.Join(booksRoot, "books", entry.BookID, "v"+strconv.Itoa(entry.Version), "book.db")
				if _, err := os.Stat(legPath); err == nil {
					dbPath, status = legPath, 0
				}
			}
		}
		if status == 0 {
			metaJSON, err := querySQLiteJSON(
				ctx,
				dbPath,
				`SELECT book_id, edition_id, version, title, language, rtl_script, book_format, edition_label, publisher_id, publisher_name, source_hash, rights_status, COALESCE((SELECT NULLIF(COUNT(DISTINCT volume_no), 0) FROM passages), 1) AS volume_count, COALESCE((SELECT NULLIF(COUNT(DISTINCT printed_page_no), 0) FROM passages), (SELECT NULLIF(COUNT(DISTINCT pdf_page_no), 0) FROM passages), (SELECT NULLIF(COUNT(*), 0) FROM passages)) AS page_count, COALESCE((SELECT substr(body_display, 1, 220) FROM passages ORDER BY seq_no LIMIT 1), '') AS excerpt FROM book_meta LIMIT 1;`,
			)
			if err == nil {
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
					SourceHash    *string `json:"source_hash"`
					RightsStatus  string  `json:"rights_status"`
					VolumeCount   int     `json:"volume_count"`
					PageCount     *int    `json:"page_count"`
					Excerpt       string  `json:"excerpt"`
				}
				if err := json.Unmarshal(metaJSON, &rows); err == nil && len(rows) > 0 {
					row := rows[0]
					// Require exact (book_id, edition_id, version) match before trusting book_meta.
					if row.BookID == entry.BookID && row.EditionID == entry.EditionID && row.Version == entry.Version {
						if !rightsStatusIsPublic(row.RightsStatus) {
							continue
						}
						publicRightsConfirmed = true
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
						if label := trimOptionalString(row.EditionLabel); label != nil {
							item.EditionLabel = label
						}
						if pubID := trimOptionalString(row.PublisherID); pubID != nil {
							item.PublisherID = pubID
						}
						if pubName := trimOptionalString(row.PublisherName); pubName != nil {
							item.PublisherName = pubName
						}
						if item.SourceHash == nil {
							item.SourceHash = trimOptionalString(row.SourceHash)
						}
						item.RightsStatus = row.RightsStatus
						if row.VolumeCount > 0 {
							item.VolumeCount = row.VolumeCount
						}
						if row.PageCount != nil {
							item.PageCount = row.PageCount
						}
						item.Excerpt = strings.TrimSpace(row.Excerpt)
					}
				}
			}
		}

		// Fail closed: never expose an entry or its artifacts unless public rights are independently confirmed.
		if !publicRightsConfirmed || !rightsStatusIsPublic(item.RightsStatus) {
			continue
		}

		// Resolve localized author/category names using effective book language.
		if matchedCatRow != nil {
			item.AuthorName = selectLocalizedName(item.Language, matchedCatRow.AuthorNameUr, matchedCatRow.AuthorNameAr, matchedCatRow.AuthorNameEn)
			item.CategoryName = selectLocalizedName(item.Language, matchedCatRow.CategoryNameUr, matchedCatRow.CategoryNameAr, matchedCatRow.CategoryNameEn)
		}

		item.IsPrintVerified, item.PrintParityStatus = resolveCatalogBookParity(
			serverManifestTrustVerified,
			entry.IsPrintVerified,
			matchedCatRow,
		)

		items = append(items, item)
	}

	return catalogBooksResponse{
		ManifestVersion: manifest.ManifestVersion,
		Books:           items,
	}, 0, nil
}

// resolveCoverObjectKey returns the canonical cover image key from the catalog
// manifest when the edition declares a `cover_artifact.url`, or nil otherwise.
func resolveCoverObjectKey(booksRoot, bookID, editionID string) any {
	if !validBookID.MatchString(bookID) || !validEditionID.MatchString(editionID) {
		return nil
	}
	manifestPath := filepath.Join(booksRoot, "manifests", "catalog-v1.json")
	manifestBytes, err := os.ReadFile(manifestPath)
	if err != nil {
		return nil
	}
	var manifest localCatalogManifest
	if err := json.Unmarshal(manifestBytes, &manifest); err != nil {
		return nil
	}
	for _, entry := range manifest.Books {
		if entry.BookID != bookID || entry.EditionID != editionID {
			continue
		}
		if len(entry.CoverArtifact) == 0 || string(entry.CoverArtifact) == "null" {
			return nil
		}
		var art struct {
			URL string `json:"url"`
		}
		if err := json.Unmarshal(entry.CoverArtifact, &art); err != nil {
			return nil
		}
		url := strings.TrimSpace(art.URL)
		if url == "" || !strings.HasPrefix(url, "books/") || strings.Contains(url, "..") {
			return nil
		}
		return url
	}
	return nil
}

// resolvePdfObjectKey returns the canonical PDF artifact key from the catalog
// manifest when the edition declares a `pdf_artifact.url`, or nil otherwise.
func resolvePdfObjectKey(booksRoot, bookID, editionID string) any {
	if !validBookID.MatchString(bookID) || !validEditionID.MatchString(editionID) {
		return nil
	}
	manifestPath := filepath.Join(booksRoot, "manifests", "catalog-v1.json")
	manifestBytes, err := os.ReadFile(manifestPath)
	if err != nil {
		return nil
	}
	var manifest localCatalogManifest
	if err := json.Unmarshal(manifestBytes, &manifest); err != nil {
		return nil
	}
	for _, entry := range manifest.Books {
		if entry.BookID != bookID || entry.EditionID != editionID {
			continue
		}
		if len(entry.PdfArtifact) == 0 || string(entry.PdfArtifact) == "null" {
			return nil
		}
		var art struct {
			URL string `json:"url"`
		}
		if err := json.Unmarshal(entry.PdfArtifact, &art); err != nil {
			return nil
		}
		url := strings.TrimSpace(art.URL)
		if url == "" || !strings.HasPrefix(url, "books/") || strings.Contains(url, "..") {
			return nil
		}
		return url
	}
	return nil
}

// resolveBookDatabase preserves the legacy helper signature for callers/tests.
func resolveBookDatabase(booksRoot, bookID, editionID string) (string, int) {
	path, release, status := resolveBookDatabasePinned(booksRoot, bookID, editionID)
	if release != nil {
		release()
	}
	return path, status
}

// resolveBookDatabasePinned resolves a path only from a manifest entry, validates
// both route identifiers, and returns a release function pinning cached .db files
// against LRU eviction while the caller is reading them.
func resolveBookDatabasePinned(booksRoot, bookID, editionID string) (string, func(), int) {
	noop := func() {}
	if !validBookID.MatchString(bookID) || !validEditionID.MatchString(editionID) {
		return "", noop, http.StatusBadRequest
	}
	manifestPath := filepath.Join(booksRoot, "manifests", "catalog-v1.json")
	manifestBytes, err := os.ReadFile(manifestPath)
	if err != nil {
		return "", noop, http.StatusServiceUnavailable
	}
	var manifest localCatalogManifest
	if err := json.Unmarshal(manifestBytes, &manifest); err != nil {
		return "", noop, http.StatusServiceUnavailable
	}
	for _, entry := range manifest.Books {
		if entry.BookID != bookID || entry.EditionID != editionID || entry.Version < 1 {
			continue
		}
		editionScopedPath := filepath.Join(booksRoot, "books", bookID, editionID, "v"+strconv.Itoa(entry.Version), "book.db")
		if _, err := os.Stat(editionScopedPath); err == nil {
			return editionScopedPath, noop, 0
		}
		// Fallback for compressed edition-scoped book.db.zst (decompress-on-read with integrity check, pinning & LRU cache).
		editionScopedZst := filepath.Join(booksRoot, "books", bookID, editionID, "v"+strconv.Itoa(entry.Version), "book.db.zst")
		if _, err := os.Stat(editionScopedZst); err == nil {
			meta, mErr := parseDBArtifactMeta(entry.DbArtifact)
			if mErr != nil {
				log.Printf("book %s/%s db_artifact parse failed: %v", bookID, editionID, mErr)
				return "", noop, http.StatusServiceUnavailable
			}
			cachedPath, release, cErr := getBookDBCache().Acquire(editionScopedZst, bookID, editionID, entry.Version, meta)
			if cErr != nil {
				log.Printf("book %s/%s db.zst decompress failed: %v", bookID, editionID, cErr)
				return "", noop, http.StatusServiceUnavailable
			}
			return cachedPath, release, 0
		}
		// Fallback for legacy pre-edition-scoped synthetic fixtures.
		legacyPath := filepath.Join(booksRoot, "books", bookID, "v"+strconv.Itoa(entry.Version), "book.db")
		if _, err := os.Stat(legacyPath); err == nil {
			return legacyPath, noop, 0
		}
		return "", noop, http.StatusNotFound
	}
	return "", noop, http.StatusNotFound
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
	return runTantivySearchWithFilter(ctx, binary, indexDir, query, mode, printVerifiedOnly, limit, []string{})
}

func runTantivySearchWithFilter(ctx context.Context, binary, indexDir, query, mode string, printVerifiedOnly bool, limit int, bookIDsFilter []string) (int, []searchResponseHit, error) {
	if bookIDsFilter == nil {
		bookIDsFilter = []string{}
	}
	request := searchRequest{
		Query:             query,
		Mode:              mode,
		BookIDsFilter:     bookIDsFilter,
		PrintVerifiedOnly: printVerifiedOnly,
		Limit:             limit,
	}
	payload, err := json.Marshal(request)
	if err != nil {
		return 0, nil, err
	}
	searchOutput, err := getSearchWorkerPool(binary, indexDir).Search(ctx, payload)
	if err != nil {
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
	raw, err := getDictionaryWorkerPool(searchBinary, dictIndexDir).QueryRaw(ctx, reqBody)
	if err != nil {
		return nil, err
	}
	var hits []dictionaryResponseHit
	if err := json.Unmarshal(raw, &hits); err != nil {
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
