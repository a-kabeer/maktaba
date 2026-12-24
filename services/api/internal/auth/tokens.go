package auth

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"sync"
	"time"
)

var (
	ErrRefreshTokenInvalid  = errors.New("401 REFRESH_TOKEN_INVALID")
	ErrRefreshTokenReplayed = errors.New("401 REFRESH_TOKEN_REPLAYED_FAMILY_REVOKED")
)

type storedRefreshToken struct {
	UserID    string
	DeviceID  string
	FamilyID  string
	TokenHash string
	ExpiresAt time.Time
	RotatedAt *time.Time
	RevokedAt *time.Time
}

// RefreshTokenStore implements 256-bit CSPRNG opaque refresh tokens stored as SHA-256 hashes
// with atomic rotation and `family_id` replay revocation (`T-022`).
type RefreshTokenStore struct {
	mu     sync.Mutex
	nowFn  func() time.Time
	byHash map[string]*storedRefreshToken
}

func NewRefreshTokenStore(nowFn func() time.Time) *RefreshTokenStore {
	if nowFn == nil {
		nowFn = time.Now
	}
	return &RefreshTokenStore{
		nowFn:  nowFn,
		byHash: make(map[string]*storedRefreshToken),
	}
}

func hashToken(raw string) string {
	sum := sha256.Sum256([]byte(raw))
	return hex.EncodeToString(sum[:])
}

func generateOpaqueToken() (string, error) {
	var b [32]byte // 256-bit CSPRNG
	if _, err := rand.Read(b[:]); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(b[:]), nil
}

func (s *RefreshTokenStore) Issue(userID, deviceID, familyID string, ttl time.Duration) (string, error) {
	raw, err := generateOpaqueToken()
	if err != nil {
		return "", err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	h := hashToken(raw)
	s.byHash[h] = &storedRefreshToken{
		UserID:    userID,
		DeviceID:  deviceID,
		FamilyID:  familyID,
		TokenHash: h,
		ExpiresAt: s.nowFn().UTC().Add(ttl),
	}
	return raw, nil
}

// Rotate atomically consumes `presentedRaw` and issues a successor inside the same `family_id`.
// Presenting an already-rotated token immediately revokes the ENTIRE `family_id`.
func (s *RefreshTokenStore) Rotate(presentedRaw string, ttl time.Duration) (newRaw, userID, deviceID, familyID string, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	h := hashToken(presentedRaw)
	rec, ok := s.byHash[h]
	if !ok {
		return "", "", "", "", ErrRefreshTokenInvalid
	}
	if rec.RevokedAt != nil {
		return "", "", "", "", ErrRefreshTokenReplayed
	}
	now := s.nowFn().UTC()
	if rec.RotatedAt != nil {
		// Replay attack detected -> revoke entire token family!
		for _, tok := range s.byHash {
			if tok.FamilyID == rec.FamilyID {
				t := now
				tok.RevokedAt = &t
			}
		}
		return "", "", "", "", ErrRefreshTokenReplayed
	}
	if !now.Before(rec.ExpiresAt) {
		return "", "", "", "", ErrRefreshTokenInvalid
	}

	nextRaw, genErr := generateOpaqueToken()
	if genErr != nil {
		return "", "", "", "", genErr
	}
	t := now
	rec.RotatedAt = &t
	nextHash := hashToken(nextRaw)
	s.byHash[nextHash] = &storedRefreshToken{
		UserID:    rec.UserID,
		DeviceID:  rec.DeviceID,
		FamilyID:  rec.FamilyID,
		TokenHash: nextHash,
		ExpiresAt: now.Add(ttl),
	}
	return nextRaw, rec.UserID, rec.DeviceID, rec.FamilyID, nil
}

// RevokeFamily revokes all refresh tokens belonging to `familyID` (e.g., on logout).
func (s *RefreshTokenStore) RevokeFamily(familyID string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.nowFn().UTC()
	for _, tok := range s.byHash {
		if tok.FamilyID == familyID && tok.RevokedAt == nil {
			t := now
			tok.RevokedAt = &t
		}
	}
}

// RevokeDevice revokes all refresh tokens issued for `(userID, deviceID)`.
func (s *RefreshTokenStore) RevokeDevice(userID, deviceID string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.nowFn().UTC()
	for _, tok := range s.byHash {
		if tok.UserID == userID && tok.DeviceID == deviceID && tok.RevokedAt == nil {
			t := now
			tok.RevokedAt = &t
		}
	}
}
