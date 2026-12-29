package pgstore

import (
	"bufio"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type tombstoneRecord struct {
	UserHMAC    string    `json:"user_hmac"`
	RefreshHMAC string    `json:"refresh_hmac,omitempty"`
	DeletedAt   time.Time `json:"deleted_at"`
}

// TombstoneLedger persists keyed HMAC-SHA256 account-deletion tombstones
// outside PostgreSQL so deleted accounts remain rejected across restarts
// without retaining raw PII or user UUIDs.
type TombstoneLedger struct {
	mu            sync.RWMutex
	path          string
	userPepper    []byte
	refreshPepper []byte
	byUserHMAC    map[string]time.Time
	byRefreshHMAC map[string]time.Time
}

// NewTombstoneLedger initializes a TombstoneLedger backed by an optional
// append-only NDJSON file at path (mode 0600). When path is empty, it operates
// purely in memory.
func NewTombstoneLedger(path string, userPepper, refreshPepper []byte) (*TombstoneLedger, error) {
	if len(userPepper) == 0 {
		userPepper = []byte("dev-ephemeral-tombstone-pepper")
	}
	l := &TombstoneLedger{
		path:          strings.TrimSpace(path),
		userPepper:    append([]byte(nil), userPepper...),
		refreshPepper: append([]byte(nil), refreshPepper...),
		byUserHMAC:    make(map[string]time.Time),
		byRefreshHMAC: make(map[string]time.Time),
	}
	if l.path != "" {
		if err := l.loadFromDisk(); err != nil {
			return nil, err
		}
	}
	return l, nil
}

func (l *TombstoneLedger) loadFromDisk() error {
	f, err := os.Open(l.path)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	defer f.Close()

	scanner := bufio.NewScanner(f)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" {
			continue
		}
		var rec tombstoneRecord
		if err := json.Unmarshal([]byte(line), &rec); err != nil {
			continue
		}
		if rec.UserHMAC != "" {
			l.byUserHMAC[rec.UserHMAC] = rec.DeletedAt
		}
		if rec.RefreshHMAC != "" {
			l.byRefreshHMAC[rec.RefreshHMAC] = rec.DeletedAt
		}
	}
	return scanner.Err()
}

func (l *TombstoneLedger) userDigest(userID string) string {
	mac := hmac.New(sha256.New, l.userPepper)
	mac.Write([]byte("deleted_user:" + strings.TrimSpace(userID)))
	return hex.EncodeToString(mac.Sum(nil))
}

func (l *TombstoneLedger) refreshDigest(userID string) string {
	if len(l.refreshPepper) == 0 {
		return ""
	}
	mac := hmac.New(sha256.New, l.refreshPepper)
	mac.Write([]byte("deleted_refresh:" + strings.TrimSpace(userID)))
	return hex.EncodeToString(mac.Sum(nil))
}

// IsDeleted reports whether userID has a recorded deletion tombstone.
func (l *TombstoneLedger) IsDeleted(userID string) bool {
	uDigest := l.userDigest(userID)
	rDigest := l.refreshDigest(userID)
	l.mu.RLock()
	defer l.mu.RUnlock()
	if _, ok := l.byUserHMAC[uDigest]; ok {
		return true
	}
	if rDigest != "" {
		if _, ok := l.byRefreshHMAC[rDigest]; ok {
			return true
		}
	}
	return false
}

// Record stores the keyed HMAC tombstone(s) in memory and fsyncs to disk if configured.
func (l *TombstoneLedger) Record(userID string, now time.Time) error {
	rec := tombstoneRecord{
		UserHMAC:    l.userDigest(userID),
		RefreshHMAC: l.refreshDigest(userID),
		DeletedAt:   now.UTC(),
	}
	l.mu.Lock()
	defer l.mu.Unlock()

	if l.path != "" {
		if err := os.MkdirAll(filepath.Dir(l.path), 0o700); err != nil {
			return err
		}
		line, err := json.Marshal(rec)
		if err != nil {
			return err
		}
		line = append(line, '\n')
		f, err := os.OpenFile(l.path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
		if err != nil {
			return err
		}
		if _, err := f.Write(line); err != nil {
			_ = f.Close()
			return err
		}
		if err := f.Sync(); err != nil {
			_ = f.Close()
			return err
		}
		if err := f.Close(); err != nil {
			return err
		}
	}

	l.byUserHMAC[rec.UserHMAC] = rec.DeletedAt
	if rec.RefreshHMAC != "" {
		l.byRefreshHMAC[rec.RefreshHMAC] = rec.DeletedAt
	}
	return nil
}
