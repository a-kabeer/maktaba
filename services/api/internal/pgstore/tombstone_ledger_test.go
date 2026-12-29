package pgstore

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestTombstoneLedgerPersistsAcrossReloadWithoutRawUserID(t *testing.T) {
	dir := t.TempDir()
	ledgerPath := filepath.Join(dir, "tombstones.ndjson")
	userPepper := []byte("test-backup-pepper-123")
	refreshPepper := []byte("test-refresh-pepper-456")
	userID := "11111111-2222-4333-8444-555555555555"

	l1, err := NewTombstoneLedger(ledgerPath, userPepper, refreshPepper)
	if err != nil {
		t.Fatalf("NewTombstoneLedger failed: %v", err)
	}
	if l1.IsDeleted(userID) {
		t.Fatal("expected user to not be deleted initially")
	}
	if err := l1.Record(userID, time.Date(2026, 12, 29, 12, 0, 0, 0, time.UTC)); err != nil {
		t.Fatalf("Record failed: %v", err)
	}

	rawBytes, err := os.ReadFile(ledgerPath)
	if err != nil {
		t.Fatalf("ReadFile failed: %v", err)
	}
	raw := string(rawBytes)
	if strings.Contains(raw, userID) {
		t.Fatal("tombstone ledger must not persist raw user UUID")
	}
	if !strings.Contains(raw, `"refresh_hmac"`) {
		t.Fatal("expected refresh_hmac digest when refresh pepper is configured")
	}

	l2, err := NewTombstoneLedger(ledgerPath, userPepper, refreshPepper)
	if err != nil {
		t.Fatalf("reload NewTombstoneLedger failed: %v", err)
	}
	if !l2.IsDeleted(userID) {
		t.Fatal("expected deleted user to remain tombstoned after reload")
	}
	if l2.IsDeleted("99999999-2222-4333-8444-555555555555") {
		t.Fatal("unrelated user must not be marked deleted")
	}
}
