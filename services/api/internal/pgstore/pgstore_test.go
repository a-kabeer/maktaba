package pgstore

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"maktabatulkabeer.example.org/api/internal/auth"
	syncengine "maktabatulkabeer.example.org/api/internal/sync"
)

func openTestPool(t *testing.T) *pgxpool.Pool {
	t.Helper()
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set; skipping live PostgreSQL 16 integration test")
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

	migrationPath := filepath.Join("..", "..", "migrations", "0001_init.up.sql")
	ddl, err := os.ReadFile(migrationPath)
	if err != nil {
		t.Fatalf("read migration: %v", err)
	}
	if _, err := pool.Exec(ctx, string(ddl)); err != nil {
		t.Fatalf("apply 0001_init.up.sql: %v", err)
	}
	if _, err := pool.Exec(ctx, `TRUNCATE TABLE users, email_otp_challenges RESTART IDENTITY CASCADE`); err != nil {
		t.Fatalf("truncate tables: %v", err)
	}
	return pool
}

func TestPGStoreAuthSyncSnapshotPreferencesExportAndDelete(t *testing.T) {
	pool := openTestPool(t)
	now := time.Date(2026, 12, 24, 8, 0, 0, 0, time.UTC)
	st := New(pool, []byte("pg-test-otp-pepper"), []byte("pg-test-tombstone-pepper"), func() time.Time { return now })
	ctx := context.Background()

	// 1. Issue OTP + enforce 60s cooldown
	if _, err := st.IssueOTP(ctx, "pg-user@example.org", "123456"); err != nil {
		t.Fatalf("IssueOTP failed: %v", err)
	}
	if _, err := st.IssueOTP(ctx, "pg-user@example.org", "654321"); !errors.Is(err, auth.ErrResendCooldown) {
		t.Fatalf("expected ErrResendCooldown, got %v", err)
	}

	// 2. Verify OTP & register device
	devA := "11111111-1111-4111-8111-111111111111"
	userID, _, refresh1, err := st.VerifyOTPAndRegisterDevice(
		ctx, "pg-user@example.org", "123456", devA, "Pixel 9", "android", "ur", 30*24*time.Hour,
	)
	if err != nil || userID == "" || refresh1 == "" {
		t.Fatalf("VerifyOTPAndRegisterDevice failed: userID=%q err=%v", userID, err)
	}

	// 3. Rotate refresh token & verify replay revokes family
	refresh2, _, _, _, _, err := st.RotateRefreshToken(ctx, refresh1, devA, 30*24*time.Hour)
	if err != nil || refresh2 == "" || refresh2 == refresh1 {
		t.Fatalf("RotateRefreshToken failed: err=%v", err)
	}
	if _, _, _, _, _, err := st.RotateRefreshToken(ctx, refresh1, devA, 30*24*time.Hour); !errors.Is(err, auth.ErrReplayDetected) {
		t.Fatalf("expected ErrReplayDetected on replay, got %v", err)
	}
	if _, _, _, _, _, err := st.RotateRefreshToken(ctx, refresh2, devA, 30*24*time.Hour); !errors.Is(err, auth.ErrReplayDetected) {
		t.Fatalf("expected family revocation on refresh2, got %v", err)
	}

	// 4. Push note (UUID-PK) + reading_progress (composite cursor_key) + idempotent replay
	noteID := "22222222-2222-4222-8222-222222222222"
	chg1 := "33333333-3333-4333-8333-333333333333"
	chg2 := "44444444-4444-4444-8444-444444444444"
	pushRes, err := st.Push(ctx, userID, devA, []syncengine.IncomingChange{
		{
			ChangeID:        chg1,
			EntityType:      "note",
			EntityID:        noteID,
			Operation:       syncengine.OpUpsert,
			BaseRevision:    0,
			ClientUpdatedAt: now,
			PayloadJSON:     `{"book_id":"sample-ur-002","edition_id":"ed-1","body_markdown":"اول نوٹ"}`,
		},
		{
			ChangeID:        chg2,
			EntityType:      "reading_progress",
			EntityID:        "sample-ur-002::ed-1",
			Operation:       syncengine.OpUpsert,
			BaseRevision:    0,
			ClientUpdatedAt: now,
			PayloadJSON:     `{"book_id":"sample-ur-002","edition_id":"ed-1","active_mode":"unicode","scroll_ratio":0.42}`,
		},
	})
	if err != nil || pushRes.CurrentRevision != 2 || len(pushRes.Accepted) != 2 {
		t.Fatalf("Push failed: res=%+v err=%v", pushRes, err)
	}

	// Stale base_revision on note returns REVISION_MISMATCH
	chg3 := "55555555-5555-4555-8555-555555555555"
	confRes, err := st.Push(ctx, userID, devA, []syncengine.IncomingChange{
		{
			ChangeID:        chg3,
			EntityType:      "note",
			EntityID:        noteID,
			Operation:       syncengine.OpUpsert,
			BaseRevision:    0,
			ClientUpdatedAt: now,
			PayloadJSON:     `{"book_id":"sample-ur-002","edition_id":"ed-1","body_markdown":"متصادم"}`,
		},
	})
	if err != nil || len(confRes.Conflicts) != 1 || confRes.Conflicts[0].ConflictType != "REVISION_MISMATCH" {
		t.Fatalf("expected REVISION_MISMATCH, got res=%+v err=%v", confRes, err)
	}

	// 5. Pull + 410 RESYNC_REQUIRED after PruneBefore + SnapshotPage (UUID & composite cursor_key)
	recs, curRev, _, err := st.Pull(ctx, userID, devA, 0, 10)
	if err != nil || curRev != 2 || len(recs) != 2 {
		t.Fatalf("Pull failed: len=%d curRev=%d err=%v", len(recs), curRev, err)
	}
	if err := st.PruneBefore(ctx, userID, 2); err != nil {
		t.Fatalf("PruneBefore failed: %v", err)
	}
	if _, _, _, err := st.Pull(ctx, userID, devA, 1, 10); !errors.Is(err, syncengine.ErrResyncRequired) {
		t.Fatalf("expected ErrResyncRequired, got %v", err)
	}
	noteSnap, _, hasMore, err := st.SnapshotPage(ctx, userID, devA, 2, "note", "", 10)
	if err != nil || hasMore || len(noteSnap) != 1 || noteSnap[0].EntityID != noteID {
		t.Fatalf("note snapshot failed: items=%+v err=%v", noteSnap, err)
	}
	rpSnap, _, _, err := st.SnapshotPage(ctx, userID, devA, 2, "reading_progress", "", 10)
	if err != nil || len(rpSnap) != 1 || rpSnap[0].EntityID != "sample-ur-002::ed-1" {
		t.Fatalf("reading_progress cursor_key snapshot failed: items=%+v err=%v", rpSnap, err)
	}

	// 6. Preferences & Export
	falseVal := false
	prefs, err := st.PatchPreferences(ctx, userID, AccountPreferencesPatch{SyncHistoryEnabled: &falseVal})
	if err != nil || prefs.SyncHistoryEnabled {
		t.Fatalf("PatchPreferences failed: prefs=%+v err=%v", prefs, err)
	}
	exp, err := st.CreateExport(ctx, userID)
	if err != nil || exp.Status != "queued" {
		t.Fatalf("CreateExport failed: exp=%+v err=%v", exp, err)
	}
	gotExp, err := st.GetExport(ctx, userID, exp.ExportID)
	if err != nil || gotExp.ExportID != exp.ExportID {
		t.Fatalf("GetExport failed: exp=%+v err=%v", gotExp, err)
	}

	// 7. Delete account cascades all rows and marks off-DB HMAC tombstone
	if err := st.DeleteAccount(ctx, userID); err != nil {
		t.Fatalf("DeleteAccount failed: %v", err)
	}
	if !st.IsAccountDeleted(userID) {
		t.Fatal("expected IsAccountDeleted == true after DeleteAccount")
	}
	if err := st.CheckDeviceActive(ctx, userID, devA); !errors.Is(err, ErrAccountDeleted) {
		t.Fatalf("expected ErrAccountDeleted after DeleteAccount, got %v", err)
	}
}
