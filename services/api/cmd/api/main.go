package main

import (
	"context"
	"encoding/json"
	"errors"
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
	"unicode"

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

	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		pingCtx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
		defer cancel()

		resp := HealthResponse{
			Status:   "ok",
			Database: "connected",
			TimeUTC:  time.Now().UTC().Format(time.RFC3339),
		}
		statusCode := http.StatusOK

		if err := pool.Ping(pingCtx); err != nil {
			resp.Status = "degraded"
			resp.Database = "unreachable"
			resp.Error = err.Error()
			statusCode = http.StatusServiceUnavailable
		}

		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(statusCode)
		_ = json.NewEncoder(w).Encode(resp)
	})

	corsHandler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if cfg.Env == "development" {
			w.Header().Set("Access-Control-Allow-Origin", "*")
			w.Header().Set("Access-Control-Allow-Methods", "GET, OPTIONS")
			w.Header().Set("Access-Control-Allow-Headers", "Accept, Content-Type")
			if r.Method == http.MethodOptions {
				w.WriteHeader(http.StatusNoContent)
				return
			}
		}
		mux.ServeHTTP(w, r)
	})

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

	mux.HandleFunc("GET /api/v1/books/{book_id}/passages", func(w http.ResponseWriter, r *http.Request) {
		bookID := r.PathValue("book_id")
		if !validBookID.MatchString(bookID) {
			http.Error(w, "invalid book_id", http.StatusBadRequest)
			return
		}
		dbPath := filepath.Join(localBooksDir, "books", bookID, "v1", "book.db")
		if _, err := os.Stat(dbPath); err != nil {
			http.Error(w, "book database not found", http.StatusNotFound)
			return
		}

		metaJSON, err := querySQLiteJSON(r.Context(), dbPath, "SELECT * FROM book_meta LIMIT 1;")
		if err != nil {
			http.Error(w, "failed to read book_meta", http.StatusInternalServerError)
			return
		}
		passagesJSON, err := querySQLiteJSON(r.Context(), dbPath, "SELECT passage_id, seq_no, volume_no, printed_page_no, body_display FROM passages ORDER BY seq_no;")
		if err != nil {
			http.Error(w, "failed to read passages", http.StatusInternalServerError)
			return
		}
		footnotesJSON, err := querySQLiteJSON(r.Context(), dbPath, "SELECT footnote_id, passage_id, marker_index, body_display FROM footnotes ORDER BY passage_id, marker_index;")
		if err != nil {
			http.Error(w, "failed to read footnotes", http.StatusInternalServerError)
			return
		}

		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]json.RawMessage{
			"book_meta": metaJSON,
			"passages":  passagesJSON,
			"footnotes": footnotesJSON,
		})
	})

	mux.HandleFunc("GET /api/v1/search", func(w http.ResponseWriter, r *http.Request) {
		rawQuery := strings.TrimSpace(r.URL.Query().Get("q"))
		mode := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("mode")))
		if mode != "broad" {
			mode = "exact"
		}
		if rawQuery == "" {
			w.Header().Set("Content-Type", "application/json")
			_ = json.NewEncoder(w).Encode(map[string]any{"query": "", "mode": mode, "hits": []any{}})
			return
		}

		needle := normalizeForSearch(rawQuery, mode == "broad")
		booksRoot := filepath.Join(localBooksDir, "books")
		entries, err := os.ReadDir(booksRoot)
		if err != nil {
			http.Error(w, "books directory unavailable", http.StatusInternalServerError)
			return
		}

		type searchHit struct {
			BookID          string `json:"book_id"`
			PassageID       string `json:"passage_id"`
			VolumeNo        int    `json:"volume_no"`
			PrintedPageNo   int    `json:"printed_page_no"`
			BodyDisplay     string `json:"body_display"`
			IsPrintVerified bool   `json:"is_print_verified"`
		}
		hits := []searchHit{}

		for _, ent := range entries {
			if !ent.IsDir() || !validBookID.MatchString(ent.Name()) {
				continue
			}
			dbPath := filepath.Join(booksRoot, ent.Name(), "v1", "book.db")
			if _, err := os.Stat(dbPath); err != nil {
				continue
			}
			rawPassages, err := querySQLiteJSON(r.Context(), dbPath, "SELECT passage_id, volume_no, printed_page_no, body_display FROM passages ORDER BY seq_no;")
			if err != nil {
				continue
			}
			var rows []struct {
				PassageID     string `json:"passage_id"`
				VolumeNo      int    `json:"volume_no"`
				PrintedPageNo int    `json:"printed_page_no"`
				BodyDisplay   string `json:"body_display"`
			}
			if json.Unmarshal(rawPassages, &rows) != nil {
				continue
			}
			for _, row := range rows {
				hay := normalizeForSearch(row.BodyDisplay, mode == "broad")
				if strings.Contains(hay, needle) {
					hits = append(hits, searchHit{
						BookID:          ent.Name(),
						PassageID:       row.PassageID,
						VolumeNo:        row.VolumeNo,
						PrintedPageNo:   row.PrintedPageNo,
						BodyDisplay:     row.BodyDisplay,
						IsPrintVerified: false,
					})
				}
			}
		}

		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{
			"query": rawQuery,
			"mode":  mode,
			"hits":  hits,
		})
	})

	mux.HandleFunc("GET /books/{key...}", func(w http.ResponseWriter, r *http.Request) {
		key := r.PathValue("key")
		rc, size, err := store.Open(key)
		if err != nil {
			if errors.Is(err, storage.ErrInvalidKey) {
				http.Error(w, "invalid book path", http.StatusBadRequest)
				return
			}
			http.Error(w, "book artifact not found", http.StatusNotFound)
			return
		}
		defer rc.Close()

		w.Header().Set("Content-Type", "application/octet-stream")
		w.Header().Set("Content-Length", strconv.FormatInt(size, 10))
		_, _ = io.Copy(w, rc)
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

var validBookID = regexp.MustCompile(`^[a-zA-Z0-9_-]+$`)

func querySQLiteJSON(ctx context.Context, dbPath, query string) (json.RawMessage, error) {
	sqliteBin := "sqlite3"
	if p, err := exec.LookPath("sqlite3"); err == nil {
		sqliteBin = p
	} else if _, err := os.Stat(`C:\Android\sdk\platform-tools\sqlite3.exe`); err == nil {
		sqliteBin = `C:\Android\sdk\platform-tools\sqlite3.exe`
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

// Normalizes Arabic/Urdu for Exact vs Broad search while keeping ہ (U+06C1),
// ھ (U+06BE), and ة (U+0629) strictly distinct.
func normalizeForSearch(s string, broad bool) string {
	var b strings.Builder
	for _, r := range s {
		if r == '\u0640' { // tatweel
			continue
		}
		if broad {
			if (r >= '\u064B' && r <= '\u065F') || r == '\u0670' {
				continue
			}
			switch r {
			case 'أ', 'إ', 'آ', 'ٱ':
				r = 'ا'
			case 'ى', 'ی':
				r = 'ي'
			case 'ک':
				r = 'ك'
			}
		}
		b.WriteRune(unicode.ToLower(r))
	}
	return b.String()
}
