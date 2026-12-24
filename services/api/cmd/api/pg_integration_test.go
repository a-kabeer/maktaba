package main

import (
	"context"
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"maktabatulkabeer.example.org/api/internal/config"
)

func openHTTPTestPool(t *testing.T) *pgxpool.Pool {
	t.Helper()
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set; skipping live HTTP + PostgreSQL 16 integration test")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()

	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatalf("pgxpool.New: %v", err)
	}
	t.Cleanup(pool.Close)

	if err := pool.Ping(ctx); err != nil {
		t.Fatalf("pool.Ping: %v", err)
	}

	ddl, err := os.ReadFile(filepath.Join("..", "..", "migrations", "0001_init.up.sql"))
	if err != nil {
		t.Fatalf("read 0001_init.up.sql: %v", err)
	}
	if _, err := pool.Exec(ctx, string(ddl)); err != nil {
		t.Fatalf("apply 0001_init.up.sql: %v", err)
	}
	if _, err := pool.Exec(ctx, `TRUNCATE TABLE users, email_otp_challenges RESTART IDENTITY CASCADE`); err != nil {
		t.Fatalf("truncate tables: %v", err)
	}
	return pool
}

func TestHTTPPostgreSQL16EndToEndFlow(t *testing.T) {
	pool := openHTTPTestPool(t)
	now := time.Date(2026, 12, 24, 9, 0, 0, 0, time.UTC)

	cfg := config.Config{
		Env:                   "development",
		ServerOTPPepper:       "pg-http-otp-pepper",
		BackupTombstonePepper: "pg-http-tombstone-pepper",
		JWTPrivateKeyB64:      "pg-http-ed25519-seed-material",
		JWTKeyID:              "jwt-pg-test-1",
	}
	h := NewAuthSyncHandlerWithPool(cfg, pool, func() time.Time { return now })
	var capturedOTP string
	h.OTPSender = func(_, code string) error {
		capturedOTP = code
		return nil
	}
	mux := http.NewServeMux()
	h.RegisterRoutes(mux)

	devA := "11111111-1111-4111-8111-111111111111"
	devB := "22222222-2222-4222-8222-222222222222"

	// 1. OTP Login on Device A + refresh rotation + replay detection
	accessA, refreshA1, userID, _ := loginTestDevice(t, mux, &capturedOTP, "pg-e2e@example.org", devA, "Pixel 9", "android")
	rotRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/token/refresh", map[string]any{
		"refresh_token": refreshA1,
		"device_id":     devA,
	}, "", nil)
	if rotRes.Code != http.StatusOK {
		t.Fatalf("pg refresh status = %d, want 200 (body=%s)", rotRes.Code, rotRes.Body.String())
	}
	replayRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/token/refresh", map[string]any{
		"refresh_token": refreshA1,
		"device_id":     devA,
	}, "", nil)
	if replayRes.Code != http.StatusUnauthorized {
		t.Fatalf("pg replay status = %d, want 401", replayRes.Code)
	}

	// 2. Push note + reading_progress -> conflict -> pull -> prune 410 -> snapshot/init + snapshot/page
	noteID := "33333333-3333-4333-8333-333333333333"
	pushRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/sync/push", map[string]any{
		"device_id": devA,
		"changes": []map[string]any{
			{
				"change_id":         "44444444-4444-4444-8444-444444444444",
				"entity_type":       "note",
				"entity_id":         noteID,
				"operation":         "upsert",
				"base_revision":     0,
				"client_updated_at": now.Format(time.RFC3339),
				"payload": map[string]any{
					"book_id":       "sample-ur-002",
					"edition_id":    "ed-1",
					"body_markdown": "پہلا نوٹ",
				},
			},
			{
				"change_id":         "55555555-5555-4555-8555-555555555555",
				"entity_type":       "reading_progress",
				"entity_id":         "sample-ur-002::ed-1",
				"operation":         "upsert",
				"base_revision":     0,
				"client_updated_at": now.Format(time.RFC3339),
				"payload": map[string]any{
					"book_id":      "sample-ur-002",
					"edition_id":   "ed-1",
					"active_mode":  "unicode",
					"scroll_ratio": 0.55,
				},
			},
		},
	}, accessA, nil)
	if pushRes.Code != http.StatusOK {
		t.Fatalf("pg push status = %d, want 200 (body=%s)", pushRes.Code, pushRes.Body.String())
	}

	conflictRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/sync/push", map[string]any{
		"device_id": devA,
		"changes": []map[string]any{
			{
				"change_id":         "66666666-6666-4666-8666-666666666666",
				"entity_type":       "note",
				"entity_id":         noteID,
				"operation":         "upsert",
				"base_revision":     0,
				"client_updated_at": now.Format(time.RFC3339),
				"payload": map[string]any{
					"book_id":       "sample-ur-002",
					"edition_id":    "ed-1",
					"body_markdown": "متصادم",
				},
			},
		},
	}, accessA, nil)
	if conflictRes.Code != http.StatusOK {
		t.Fatalf("pg conflict push status = %d, want 200", conflictRes.Code)
	}
	var confBody struct {
		Results []struct {
			Status string `json:"status"`
		} `json:"results"`
	}
	if err := json.Unmarshal(conflictRes.Body.Bytes(), &confBody); err != nil {
		t.Fatal(err)
	}
	if len(confBody.Results) != 1 || confBody.Results[0].Status != "revision_mismatch" {
		t.Fatalf("expected revision_mismatch, got %+v", confBody)
	}

	if err := h.pg.PruneBefore(context.Background(), userID, 2); err != nil {
		t.Fatalf("PruneBefore: %v", err)
	}
	resyncRes := doJSONRequest(t, mux, http.MethodGet, "/api/v1/sync/pull?since_revision=1", nil, accessA, nil)
	if resyncRes.Code != http.StatusGone {
		t.Fatalf("pg stale pull status = %d, want 410", resyncRes.Code)
	}
	snapInit := doJSONRequest(t, mux, http.MethodPost, "/api/v1/sync/snapshot/init", nil, accessA, nil)
	if snapInit.Code != http.StatusOK {
		t.Fatalf("pg snapshot init status = %d, want 200", snapInit.Code)
	}
	snapPage := doJSONRequest(t, mux, http.MethodGet, "/api/v1/sync/snapshot/page?snapshot_revision=2&entity_type=reading_progress", nil, accessA, nil)
	if snapPage.Code != http.StatusOK {
		t.Fatalf("pg snapshot page status = %d, want 200 (body=%s)", snapPage.Code, snapPage.Body.String())
	}

	// 3. Second device + revoke -> 401 DEVICE_REVOKED
	now = now.Add(2 * time.Minute)
	accessB, _, _, _ := loginTestDevice(t, mux, &capturedOTP, "pg-e2e@example.org", devB, "Desktop", "desktop")
	revRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/account/devices/"+devB+"/revoke", nil, accessA, nil)
	if revRes.Code != http.StatusNoContent {
		t.Fatalf("pg revoke status = %d, want 204 (body=%s)", revRes.Code, revRes.Body.String())
	}
	blocked := doJSONRequest(t, mux, http.MethodGet, "/api/v1/account/preferences", nil, accessB, nil)
	if blocked.Code != http.StatusUnauthorized {
		t.Fatalf("pg revoked device status = %d, want 401", blocked.Code)
	}

	// 4. Preferences + Export + Account Deletion with <=5m re-auth enforcement
	patchPrefs := doJSONRequest(t, mux, http.MethodPatch, "/api/v1/account/preferences", map[string]any{
		"sync_annotations_enabled": false,
	}, accessA, nil)
	if patchPrefs.Code != http.StatusOK {
		t.Fatalf("pg patch prefs status = %d, want 200 (body=%s)", patchPrefs.Code, patchPrefs.Body.String())
	}
	expCreate := doJSONRequest(t, mux, http.MethodPost, "/api/v1/account/export", nil, accessA, nil)
	if expCreate.Code != http.StatusAccepted {
		t.Fatalf("pg create export status = %d, want 202 (body=%s)", expCreate.Code, expCreate.Body.String())
	}
	var expBody struct {
		ExportID string `json:"export_id"`
	}
	if err := json.Unmarshal(expCreate.Body.Bytes(), &expBody); err != nil {
		t.Fatal(err)
	}
	expGet := doJSONRequest(t, mux, http.MethodGet, "/api/v1/account/export/"+expBody.ExportID, nil, accessA, nil)
	if expGet.Code != http.StatusOK {
		t.Fatalf("pg get export status = %d, want 200", expGet.Code)
	}

	// Advance clock >5m -> 403 REAUTH_REQUIRED, then fresh OTP login -> 204 DELETE -> 401 ACCOUNT_DELETED
	now = now.Add(6 * time.Minute)
	staleDel := doJSONRequest(t, mux, http.MethodDelete, "/api/v1/account", nil, accessA, nil)
	if staleDel.Code != http.StatusForbidden {
		t.Fatalf("pg stale delete status = %d, want 403", staleDel.Code)
	}
	freshA, _, _, _ := loginTestDevice(t, mux, &capturedOTP, "pg-e2e@example.org", devA, "Pixel 9", "android")
	delOK := doJSONRequest(t, mux, http.MethodDelete, "/api/v1/account", nil, freshA, nil)
	if delOK.Code != http.StatusNoContent {
		t.Fatalf("pg delete account status = %d, want 204 (body=%s)", delOK.Code, delOK.Body.String())
	}
	afterDel := doJSONRequest(t, mux, http.MethodGet, "/api/v1/account/devices", nil, freshA, nil)
	if afterDel.Code != http.StatusUnauthorized {
		t.Fatalf("pg post-delete status = %d, want 401", afterDel.Code)
	}
	var delErr apiErrorResponse
	if err := json.Unmarshal(afterDel.Body.Bytes(), &delErr); err != nil || delErr.Code != "ACCOUNT_DELETED" {
		t.Fatalf("expected ACCOUNT_DELETED, got %+v", delErr)
	}
}
