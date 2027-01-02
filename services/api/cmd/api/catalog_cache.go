package main

import (
	"context"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

type catalogCacheKey struct {
	booksRoot     string
	manifestSize  int64
	manifestMtime time.Time
	catalogSize   int64
	catalogMtime  time.Time
}

type catalogVersionKey struct {
	BookID    string
	EditionID string
	Version   int
}

type catalogCacheEntry struct {
	key               catalogCacheKey
	response          catalogBooksResponse
	publicSet         map[catalogBookKey]struct{}
	publicVersionSet  map[catalogVersionKey]struct{}
	publicBookIDs     []string
}

type CatalogMemoryCache struct {
	mu    sync.RWMutex
	entry *catalogCacheEntry
}

var globalCatalogCache = &CatalogMemoryCache{}

func (c *CatalogMemoryCache) Invalidate() {
	c.mu.Lock()
	c.entry = nil
	c.mu.Unlock()
}

func (c *CatalogMemoryCache) IsPublicBook(ctx context.Context, booksRoot, bookID, editionID string) bool {
	resp, status, err := c.GetOrLoad(ctx, booksRoot)
	if err != nil || status != http.StatusOK {
		return false
	}
	c.mu.RLock()
	ent := c.entry
	c.mu.RUnlock()
	if ent != nil && ent.publicSet != nil {
		_, ok := ent.publicSet[catalogBookKey{BookID: bookID, EditionID: editionID}]
		return ok
	}
	for _, b := range resp.Books {
		if b.BookID == bookID && b.EditionID == editionID && rightsStatusIsPublic(b.RightsStatus) {
			return true
		}
	}
	return false
}

// IsPublicArtifactKey validates exact (book_id, edition_id, version) authorization
// and blocks path traversal or unexpected filenames on direct file downloads.
func (c *CatalogMemoryCache) IsPublicArtifactKey(ctx context.Context, booksRoot, rawKey string) (string, bool) {
	if rawKey == "" || strings.Contains(rawKey, "\\") || strings.Contains(rawKey, "\x00") {
		return "", false
	}
	key := strings.TrimPrefix(filepath.ToSlash(rawKey), "/")
	if strings.Contains(key, "..") {
		return "", false
	}
	parts := strings.Split(key, "/")
	if len(parts) != 5 || parts[0] != "books" {
		return "", false
	}
	bookID, editionID, verSeg, filename := parts[1], parts[2], parts[3], parts[4]
	if !validBookID.MatchString(bookID) || !validEditionID.MatchString(editionID) {
		return "", false
	}
	if !strings.HasPrefix(verSeg, "v") || len(verSeg) < 2 {
		return "", false
	}
	version, err := strconv.Atoi(verSeg[1:])
	if err != nil || version < 1 {
		return "", false
	}
	switch strings.ToLower(filename) {
	case "book.db.zst", "book.pdf", "cover.jpg", "cover.jpeg", "cover.png", "cover.webp":
	default:
		return "", false
	}
	if _, status, err := c.GetOrLoad(ctx, booksRoot); err != nil || status != http.StatusOK {
		return "", false
	}
	c.mu.RLock()
	ent := c.entry
	c.mu.RUnlock()
	if ent == nil {
		return "", false
	}
	if _, ok := ent.publicVersionSet[catalogVersionKey{BookID: bookID, EditionID: editionID, Version: version}]; !ok {
		return "", false
	}
	return key, true
}

// PublicBookIDs returns the deduplicated sorted list of public book IDs for
// pre-ranking query-level search filtering.
func (c *CatalogMemoryCache) PublicBookIDs(ctx context.Context, booksRoot string) ([]string, bool) {
	if _, status, err := c.GetOrLoad(ctx, booksRoot); err != nil || status != http.StatusOK {
		return nil, false
	}
	c.mu.RLock()
	ent := c.entry
	c.mu.RUnlock()
	if ent == nil {
		return nil, false
	}
	return ent.publicBookIDs, true
}

func statSig(path string) (int64, time.Time) {
	st, err := os.Stat(path)
	if err != nil {
		return -1, time.Time{}
	}
	return st.Size(), st.ModTime()
}

func (c *CatalogMemoryCache) GetOrLoad(ctx context.Context, booksRoot string) (catalogBooksResponse, int, error) {
	mSize, mMtime := statSig(filepath.Join(booksRoot, "manifests", "catalog-v1.json"))
	cSize, cMtime := statSig(filepath.Join(booksRoot, "catalog", "catalog.db"))
	key := catalogCacheKey{
		booksRoot:     booksRoot,
		manifestSize:  mSize,
		manifestMtime: mMtime,
		catalogSize:   cSize,
		catalogMtime:  cMtime,
	}

	c.mu.RLock()
	if c.entry != nil && c.entry.key == key {
		resp := c.entry.response
		c.mu.RUnlock()
		return resp, http.StatusOK, nil
	}
	c.mu.RUnlock()

	resp, status, err := buildCatalogBooksResponse(ctx, booksRoot)
	if err != nil {
		return catalogBooksResponse{}, status, err
	}
	// Deterministic ordering by (book_id, edition_id, version).
	sort.Slice(resp.Books, func(i, j int) bool {
		if resp.Books[i].BookID != resp.Books[j].BookID {
			return resp.Books[i].BookID < resp.Books[j].BookID
		}
		if resp.Books[i].EditionID != resp.Books[j].EditionID {
			return resp.Books[i].EditionID < resp.Books[j].EditionID
		}
		return resp.Books[i].Version < resp.Books[j].Version
	})

	publicSet := make(map[catalogBookKey]struct{}, len(resp.Books))
	publicVersionSet := make(map[catalogVersionKey]struct{}, len(resp.Books))
	seenBookIDs := make(map[string]struct{}, len(resp.Books))
	for _, b := range resp.Books {
		if rightsStatusIsPublic(b.RightsStatus) {
			publicSet[catalogBookKey{BookID: b.BookID, EditionID: b.EditionID}] = struct{}{}
			publicVersionSet[catalogVersionKey{BookID: b.BookID, EditionID: b.EditionID, Version: b.Version}] = struct{}{}
			seenBookIDs[b.BookID] = struct{}{}
		}
	}
	publicBookIDs := make([]string, 0, len(seenBookIDs))
	for bid := range seenBookIDs {
		publicBookIDs = append(publicBookIDs, bid)
	}
	sort.Strings(publicBookIDs)

	c.mu.Lock()
	c.entry = &catalogCacheEntry{
		key:              key,
		response:         resp,
		publicSet:        publicSet,
		publicVersionSet: publicVersionSet,
		publicBookIDs:    publicBookIDs,
	}
	c.mu.Unlock()
	return resp, http.StatusOK, nil
}

type catalogFilterOptions struct {
	Lang              string
	Format            string
	Category          string
	Query             string
	PrintVerifiedOnly bool
	Limit             int
	Offset            int
	HasPagination     bool
}

func parseCatalogFilterOptions(r *http.Request) catalogFilterOptions {
	q := r.URL.Query()
	opts := catalogFilterOptions{
		Lang:              strings.ToLower(strings.TrimSpace(q.Get("lang"))),
		Format:            strings.ToLower(strings.TrimSpace(q.Get("format"))),
		Category:          strings.TrimSpace(q.Get("category")),
		Query:             strings.ToLower(strings.TrimSpace(q.Get("q"))),
		PrintVerifiedOnly: strings.EqualFold(strings.TrimSpace(q.Get("print_verified_only")), "true") || q.Get("print_verified_only") == "1",
	}
	if rawLimit := strings.TrimSpace(q.Get("limit")); rawLimit != "" {
		if v, err := strconv.Atoi(rawLimit); err == nil && v > 0 {
			if v > 500 {
				v = 500
			}
			opts.Limit = v
			opts.HasPagination = true
		}
	}
	if rawOffset := strings.TrimSpace(q.Get("offset")); rawOffset != "" {
		if v, err := strconv.Atoi(rawOffset); err == nil && v >= 0 {
			opts.Offset = v
			opts.HasPagination = true
		}
	}
	return opts
}

func filterAndPaginateCatalog(resp catalogBooksResponse, opts catalogFilterOptions) (catalogBooksResponse, int) {
	filtered := make([]catalogBookMetadata, 0, len(resp.Books))
	for _, b := range resp.Books {
		// Fail closed: restricted_hidden or non-public books are NEVER exposed.
		if !rightsStatusIsPublic(b.RightsStatus) {
			continue
		}
		if opts.Lang != "" && strings.ToLower(b.Language) != opts.Lang {
			continue
		}
		if opts.Format != "" && strings.ToLower(b.BookFormat) != opts.Format {
			continue
		}
		if opts.PrintVerifiedOnly && !b.IsPrintVerified {
			continue
		}
		if opts.Category != "" {
			if b.CategoryName == nil || !strings.Contains(strings.ToLower(*b.CategoryName), strings.ToLower(opts.Category)) {
				continue
			}
		}
		if opts.Query != "" {
			matchTitle := strings.Contains(strings.ToLower(b.Title), opts.Query)
			matchAuthor := b.AuthorName != nil && strings.Contains(strings.ToLower(*b.AuthorName), opts.Query)
			matchID := strings.Contains(strings.ToLower(b.BookID), opts.Query)
			if !matchTitle && !matchAuthor && !matchID {
				continue
			}
		}
		filtered = append(filtered, b)
	}
	total := len(filtered)
	if !opts.HasPagination {
		return catalogBooksResponse{ManifestVersion: resp.ManifestVersion, Total: total, Books: filtered}, total
	}
	start := opts.Offset
	if start > total {
		start = total
	}
	limit := opts.Limit
	if limit <= 0 {
		limit = 50
	}
	end := start + limit
	if end > total {
		end = total
	}
	return catalogBooksResponse{
		ManifestVersion: resp.ManifestVersion,
		Total:           total,
		Books:           filtered[start:end],
	}, total
}
