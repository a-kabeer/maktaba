package pgstore

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	syncengine "maktabatulkabeer.example.org/api/internal/sync"
)

var (
	ErrResendCooldown   = errors.New("otp resend cooldown active")
	ErrRateLimitReached = errors.New("otp rate limit reached")
	ErrInvalidOTP       = errors.New("invalid otp code")
	ErrOTPExpired       = errors.New("otp expired")
	ErrOTPMaxAttempts   = errors.New("otp max attempts reached")
	ErrTokenUnknown     = errors.New("refresh token unknown")
	ErrTokenExpired     = errors.New("refresh token expired")
	ErrReplayDetected   = errors.New("refresh token replay detected")
	ErrDeviceRevoked    = errors.New("device revoked")
	ErrAccountDeleted   = errors.New("account deleted")
	ErrDeviceNotFound   = errors.New("device not found")
	ErrDeviceMismatch   = errors.New("device mismatch")
	ErrExportNotFound   = errors.New("export not found")
	ErrInvalidInput     = errors.New("invalid input")
)

const (
	otpTTL            = 10 * time.Minute
	otpResendCooldown = 60 * time.Second
	otpMaxAttempts    = 5
	otpMaxPer15Min    = 3
	otpMaxPer24Hours  = 10
	clampPastWindow   = 365 * 24 * time.Hour
	clampFutureSkew   = 60 * time.Second
)

// DeviceSummary matches OpenAPI DeviceSummary.
type DeviceSummary struct {
	DeviceID   string
	DeviceName string
	Platform   string
	LastSeenAt time.Time
	RevokedAt  *time.Time
}

// AccountPreferences matches OpenAPI AccountPreferencesPatch / restore_preferences.
type AccountPreferences struct {
	SyncAnnotationsEnabled   bool   `json:"sync_annotations_enabled"`
	SyncHistoryEnabled       bool   `json:"sync_history_enabled"`
	RememberDownloadsEnabled bool   `json:"remember_downloads_enabled"`
	WifiOnlyDefault          bool   `json:"wifi_only_default"`
	AutoDownloadEnabled      bool   `json:"auto_download_enabled"`
	PreferredRestoreFormat   string `json:"preferred_restore_format"`
}

// AccountPreferencesPatch holds optional partial updates.
type AccountPreferencesPatch struct {
	SyncAnnotationsEnabled   *bool   `json:"sync_annotations_enabled,omitempty"`
	SyncHistoryEnabled       *bool   `json:"sync_history_enabled,omitempty"`
	RememberDownloadsEnabled *bool   `json:"remember_downloads_enabled,omitempty"`
	WifiOnlyDefault          *bool   `json:"wifi_only_default,omitempty"`
	AutoDownloadEnabled      *bool   `json:"auto_download_enabled,omitempty"`
	PreferredRestoreFormat   *string `json:"preferred_restore_format,omitempty"`
}

// AccountExport matches OpenAPI AccountExportStatusResponse / account_exports.
type AccountExport struct {
	ExportID    string     `json:"export_id"`
	Status      string     `json:"status"`
	DownloadURL *string    `json:"download_url"`
	ExpiresAt   *time.Time `json:"expires_at"`
}

// Store implements PostgreSQL 16 persistence for Auth, Sync, Devices, and Account endpoints (`TB-1`).
type Store struct {
	pool            *pgxpool.Pool
	otpPepper       []byte
	tombstonePepper []byte
	nowFn           func() time.Time

	// Off-DB keyed HMAC deletion ledger (never stored in PostgreSQL per ADR-001 v1.3).
	tombstones *TombstoneLedger
}

func New(pool *pgxpool.Pool, otpPepper, tombstonePepper []byte, nowFn func() time.Time) *Store {
	if nowFn == nil {
		nowFn = time.Now
	}
	if len(otpPepper) == 0 {
		otpPepper = []byte("dev-ephemeral-otp-pepper")
	}
	ledger, _ := NewTombstoneLedger("", tombstonePepper, nil)
	return &Store{
		pool:       pool,
		otpPepper:  append([]byte(nil), otpPepper...),
		nowFn:      nowFn,
		tombstones: ledger,
	}
}

// SetTombstoneLedger attaches a durable off-DB TombstoneLedger to the Store.
func (s *Store) SetTombstoneLedger(ledger *TombstoneLedger) {
	if ledger != nil {
		s.tombstones = ledger
	}
}

func (s *Store) computeOTPHMAC(email, code string) string {
	mac := hmac.New(sha256.New, s.otpPepper)
	mac.Write([]byte(strings.ToLower(strings.TrimSpace(email)) + ":" + strings.TrimSpace(code)))
	return hex.EncodeToString(mac.Sum(nil))
}

func (s *Store) IsAccountDeleted(userID string) bool {
	if s.tombstones == nil {
		return false
	}
	return s.tombstones.IsDeleted(userID)
}

func (s *Store) recordAccountDeleted(userID string, now time.Time) error {
	if s.tombstones == nil {
		return nil
	}
	return s.tombstones.Record(userID, now)
}

func hashRefreshToken(raw string) string {
	sum := sha256.Sum256([]byte(raw))
	return hex.EncodeToString(sum[:])
}

func generateOpaqueToken() (string, error) {
	var b [32]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(b[:]), nil
}

func generateUUIDv4() (string, error) {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", err
	}
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[0:4], b[4:6], b[6:8], b[8:10], b[10:16]), nil
}

func clampClientTime(clientTime, now time.Time) time.Time {
	if clientTime.IsZero() {
		return now
	}
	minT := now.Add(-clampPastWindow)
	maxT := now.Add(clampFutureSkew)
	if clientTime.Before(minT) {
		return minT
	}
	if clientTime.After(maxT) {
		return maxT
	}
	return clientTime
}

// IssueOTP enforces cooldown and rate limits, invalidates prior active challenges, and stores a keyed HMAC challenge.
func (s *Store) IssueOTP(ctx context.Context, email, code string) (string, error) {
	normEmail := strings.ToLower(strings.TrimSpace(email))
	if normEmail == "" || strings.TrimSpace(code) == "" {
		return "", ErrInvalidInput
	}
	now := s.nowFn().UTC()

	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return "", err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext($1))`, "otp:"+normEmail); err != nil {
		return "", err
	}

	var lastCreated time.Time
	err = tx.QueryRow(ctx,
		`SELECT created_at FROM email_otp_challenges WHERE email = $1 ORDER BY created_at DESC LIMIT 1`,
		normEmail,
	).Scan(&lastCreated)
	if err == nil {
		if now.Sub(lastCreated) < otpResendCooldown {
			return "", ErrResendCooldown
		}
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return "", err
	}

	var count15m, count24h int
	if err := tx.QueryRow(ctx,
		`SELECT
			COUNT(*) FILTER (WHERE created_at >= $2),
			COUNT(*) FILTER (WHERE created_at >= $3)
		 FROM email_otp_challenges
		 WHERE email = $1`,
		normEmail, now.Add(-15*time.Minute), now.Add(-24*time.Hour),
	).Scan(&count15m, &count24h); err != nil {
		return "", err
	}
	if count15m >= otpMaxPer15Min || count24h >= otpMaxPer24Hours {
		return "", ErrRateLimitReached
	}

	if _, err := tx.Exec(ctx,
		`UPDATE email_otp_challenges
		 SET invalidated_at = $2
		 WHERE email = $1 AND consumed_at IS NULL AND invalidated_at IS NULL`,
		normEmail, now,
	); err != nil {
		return "", err
	}

	challengeID, err := generateUUIDv4()
	if err != nil {
		return "", err
	}
	codeHMAC := s.computeOTPHMAC(normEmail, code)
	if _, err := tx.Exec(ctx,
		`INSERT INTO email_otp_challenges (id, email, code_hmac_hex, attempt_count, expires_at, created_at)
		 VALUES ($1::uuid, $2, $3, 0, $4, $5)`,
		challengeID, normEmail, codeHMAC, now.Add(otpTTL), now,
	); err != nil {
		return "", err
	}

	if err := tx.Commit(ctx); err != nil {
		return "", err
	}
	return challengeID, nil
}

// VerifyOTPAndRegisterDevice atomically consumes the OTP, upserts user/device/sync state, and issues a refresh token.
func (s *Store) VerifyOTPAndRegisterDevice(
	ctx context.Context,
	email, code, deviceID, deviceName, platform, locale string,
	refreshTTL time.Duration,
) (userID, familyID, refreshToken string, err error) {
	normEmail := strings.ToLower(strings.TrimSpace(email))
	if locale == "" {
		locale = "ur"
	}
	now := s.nowFn().UTC()

	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return "", "", "", err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var (
		challengeID  string
		storedHMAC   string
		attemptCount int
		expiresAt    time.Time
	)
	err = tx.QueryRow(ctx,
		`SELECT id::text, code_hmac_hex, attempt_count, expires_at
		 FROM email_otp_challenges
		 WHERE email = $1 AND consumed_at IS NULL AND invalidated_at IS NULL
		 ORDER BY created_at DESC
		 LIMIT 1
		 FOR UPDATE`,
		normEmail,
	).Scan(&challengeID, &storedHMAC, &attemptCount, &expiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", "", "", ErrInvalidOTP
	}
	if err != nil {
		return "", "", "", err
	}

	if now.After(expiresAt) {
		return "", "", "", ErrOTPExpired
	}
	if attemptCount >= otpMaxAttempts {
		return "", "", "", ErrOTPMaxAttempts
	}

	expectedHMAC := s.computeOTPHMAC(normEmail, code)
	if subtle.ConstantTimeCompare([]byte(expectedHMAC), []byte(storedHMAC)) != 1 {
		if _, uerr := tx.Exec(ctx,
			`UPDATE email_otp_challenges SET attempt_count = attempt_count + 1 WHERE id = $1::uuid`,
			challengeID,
		); uerr != nil {
			return "", "", "", uerr
		}
		if cerr := tx.Commit(ctx); cerr != nil {
			return "", "", "", cerr
		}
		if attemptCount+1 >= otpMaxAttempts {
			return "", "", "", ErrOTPMaxAttempts
		}
		return "", "", "", ErrInvalidOTP
	}

	if _, err := tx.Exec(ctx,
		`UPDATE email_otp_challenges SET consumed_at = $2 WHERE id = $1::uuid`,
		challengeID, now,
	); err != nil {
		return "", "", "", err
	}

	if err := tx.QueryRow(ctx,
		`INSERT INTO users (email, locale, created_at, updated_at)
		 VALUES ($1, $2, $3, $3)
		 ON CONFLICT (email) DO UPDATE SET updated_at = EXCLUDED.updated_at
		 RETURNING id::text`,
		normEmail, locale, now,
	).Scan(&userID); err != nil {
		return "", "", "", err
	}

	if _, err := tx.Exec(ctx,
		`INSERT INTO auth_identities (user_id, provider, provider_subject, created_at)
		 VALUES ($1::uuid, 'email_otp', $2, $3)
		 ON CONFLICT (provider, provider_subject) DO NOTHING`,
		userID, normEmail, now,
	); err != nil {
		return "", "", "", err
	}

	if _, err := tx.Exec(ctx,
		`INSERT INTO user_sync_state (user_id, current_revision, min_available_revision, updated_at)
		 VALUES ($1::uuid, 0, 0, $2)
		 ON CONFLICT (user_id) DO NOTHING`,
		userID, now,
	); err != nil {
		return "", "", "", err
	}

	if _, err := tx.Exec(ctx,
		`INSERT INTO restore_preferences (user_id, updated_at)
		 VALUES ($1::uuid, $2)
		 ON CONFLICT (user_id) DO NOTHING`,
		userID, now,
	); err != nil {
		return "", "", "", err
	}

	var existingRevokedAt *time.Time
	var existingOwner string
	err = tx.QueryRow(ctx,
		`SELECT user_id::text, revoked_at FROM devices WHERE id = $1::uuid FOR UPDATE`,
		deviceID,
	).Scan(&existingOwner, &existingRevokedAt)
	if err == nil {
		if existingOwner != userID {
			return "", "", "", ErrDeviceMismatch
		}
		if existingRevokedAt != nil {
			return "", "", "", ErrDeviceRevoked
		}
		if _, err := tx.Exec(ctx,
			`UPDATE devices SET device_name = $2, platform = $3, last_seen_at = $4 WHERE id = $1::uuid`,
			deviceID, deviceName, platform, now,
		); err != nil {
			return "", "", "", err
		}
	} else if errors.Is(err, pgx.ErrNoRows) {
		if _, err := tx.Exec(ctx,
			`INSERT INTO devices (id, user_id, device_name, platform, last_seen_at, created_at)
			 VALUES ($1::uuid, $2::uuid, $3, $4, $5, $5)`,
			deviceID, userID, deviceName, platform, now,
		); err != nil {
			return "", "", "", err
		}
	} else {
		return "", "", "", err
	}

	familyID, err = generateUUIDv4()
	if err != nil {
		return "", "", "", err
	}
	refreshToken, err = generateOpaqueToken()
	if err != nil {
		return "", "", "", err
	}
	if _, err := tx.Exec(ctx,
		`INSERT INTO refresh_tokens (user_id, device_id, family_id, token_sha256, expires_at, created_at)
		 VALUES ($1::uuid, $2::uuid, $3::uuid, $4, $5, $6)`,
		userID, deviceID, familyID, hashRefreshToken(refreshToken), now.Add(refreshTTL), now,
	); err != nil {
		return "", "", "", err
	}

	if err := tx.Commit(ctx); err != nil {
		return "", "", "", err
	}
	return userID, familyID, refreshToken, nil
}

// RotateRefreshToken atomically rotates an opaque refresh token and revokes the entire family on replay.
func (s *Store) RotateRefreshToken(
	ctx context.Context,
	presentedRaw, expectedDeviceID string,
	refreshTTL time.Duration,
) (nextRaw, userID, deviceID, familyID, platform string, err error) {
	now := s.nowFn().UTC()
	digest := hashRefreshToken(presentedRaw)

	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return "", "", "", "", "", err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var (
		tokenID   string
		rotatedAt *time.Time
		revokedAt *time.Time
		expiresAt time.Time
	)
	err = tx.QueryRow(ctx,
		`SELECT id::text, user_id::text, device_id::text, family_id::text, rotated_at, revoked_at, expires_at
		 FROM refresh_tokens
		 WHERE token_sha256 = $1
		 FOR UPDATE`,
		digest,
	).Scan(&tokenID, &userID, &deviceID, &familyID, &rotatedAt, &revokedAt, &expiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", "", "", "", "", ErrTokenUnknown
	}
	if err != nil {
		return "", "", "", "", "", err
	}

	if s.IsAccountDeleted(userID) {
		return "", "", "", "", "", ErrAccountDeleted
	}

	if rotatedAt != nil || revokedAt != nil {
		if _, uerr := tx.Exec(ctx,
			`UPDATE refresh_tokens SET revoked_at = $2 WHERE family_id = $1::uuid AND revoked_at IS NULL`,
			familyID, now,
		); uerr != nil {
			return "", "", "", "", "", uerr
		}
		if cerr := tx.Commit(ctx); cerr != nil {
			return "", "", "", "", "", cerr
		}
		return "", "", "", "", "", ErrReplayDetected
	}

	if now.After(expiresAt) {
		return "", "", "", "", "", ErrTokenExpired
	}

	if expectedDeviceID != "" && expectedDeviceID != deviceID {
		_, _ = tx.Exec(ctx,
			`UPDATE refresh_tokens SET revoked_at = $2 WHERE family_id = $1::uuid AND revoked_at IS NULL`,
			familyID, now,
		)
		_ = tx.Commit(ctx)
		return "", "", "", "", "", ErrDeviceMismatch
	}

	var devRevokedAt *time.Time
	err = tx.QueryRow(ctx,
		`SELECT platform, revoked_at FROM devices WHERE id = $1::uuid AND user_id = $2::uuid FOR UPDATE`,
		deviceID, userID,
	).Scan(&platform, &devRevokedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", "", "", "", "", ErrDeviceRevoked
	}
	if err != nil {
		return "", "", "", "", "", err
	}
	if devRevokedAt != nil {
		_, _ = tx.Exec(ctx,
			`UPDATE refresh_tokens SET revoked_at = $3 WHERE user_id = $1::uuid AND device_id = $2::uuid AND revoked_at IS NULL`,
			userID, deviceID, now,
		)
		_ = tx.Commit(ctx)
		return "", "", "", "", "", ErrDeviceRevoked
	}

	if _, err := tx.Exec(ctx,
		`UPDATE refresh_tokens SET rotated_at = $2 WHERE id = $1::uuid`,
		tokenID, now,
	); err != nil {
		return "", "", "", "", "", err
	}

	nextRaw, err = generateOpaqueToken()
	if err != nil {
		return "", "", "", "", "", err
	}
	if _, err := tx.Exec(ctx,
		`INSERT INTO refresh_tokens (user_id, device_id, family_id, token_sha256, expires_at, created_at)
		 VALUES ($1::uuid, $2::uuid, $3::uuid, $4, $5, $6)`,
		userID, deviceID, familyID, hashRefreshToken(nextRaw), now.Add(refreshTTL), now,
	); err != nil {
		return "", "", "", "", "", err
	}

	if _, err := tx.Exec(ctx,
		`UPDATE devices SET last_seen_at = $2 WHERE id = $1::uuid`,
		deviceID, now,
	); err != nil {
		return "", "", "", "", "", err
	}

	if err := tx.Commit(ctx); err != nil {
		return "", "", "", "", "", err
	}
	return nextRaw, userID, deviceID, familyID, platform, nil
}

// RevokeFamily revokes all active refresh tokens in a session family (used on logout).
func (s *Store) RevokeFamily(ctx context.Context, familyID string) error {
	_, err := s.pool.Exec(ctx,
		`UPDATE refresh_tokens SET revoked_at = $2 WHERE family_id = $1::uuid AND revoked_at IS NULL`,
		familyID, s.nowFn().UTC(),
	)
	return err
}

// CheckDeviceActive verifies the account is not deleted and the device is active (not revoked).
func (s *Store) CheckDeviceActive(ctx context.Context, userID, deviceID string) error {
	if s.IsAccountDeleted(userID) {
		return ErrAccountDeleted
	}
	var revokedAt *time.Time
	err := s.pool.QueryRow(ctx,
		`SELECT revoked_at FROM devices WHERE id = $1::uuid AND user_id = $2::uuid`,
		deviceID, userID,
	).Scan(&revokedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		var exists bool
		if uerr := s.pool.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM users WHERE id = $1::uuid)`, userID).Scan(&exists); uerr == nil && !exists {
			return ErrAccountDeleted
		}
		return ErrDeviceRevoked
	}
	if err != nil {
		return err
	}
	if revokedAt != nil {
		return ErrDeviceRevoked
	}
	return nil
}

// ListDevices returns all registered devices for a user ordered by device_id.
func (s *Store) ListDevices(ctx context.Context, userID string) ([]DeviceSummary, error) {
	rows, err := s.pool.Query(ctx,
		`SELECT id::text, device_name, platform, last_seen_at, revoked_at
		 FROM devices
		 WHERE user_id = $1::uuid
		 ORDER BY id::text ASC`,
		userID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var out []DeviceSummary
	for rows.Next() {
		var d DeviceSummary
		if err := rows.Scan(&d.DeviceID, &d.DeviceName, &d.Platform, &d.LastSeenAt, &d.RevokedAt); err != nil {
			return nil, err
		}
		out = append(out, d)
	}
	return out, rows.Err()
}

// RevokeDevice marks a device revoked and revokes all of its refresh tokens atomically.
func (s *Store) RevokeDevice(ctx context.Context, userID, targetDeviceID string) error {
	now := s.nowFn().UTC()
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	tag, err := tx.Exec(ctx,
		`UPDATE devices
		 SET revoked_at = COALESCE(revoked_at, $3)
		 WHERE id = $1::uuid AND user_id = $2::uuid`,
		targetDeviceID, userID, now,
	)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrDeviceNotFound
	}

	if _, err := tx.Exec(ctx,
		`UPDATE refresh_tokens
		 SET revoked_at = COALESCE(revoked_at, $3)
		 WHERE user_id = $1::uuid AND device_id = $2::uuid`,
		userID, targetDeviceID, now,
	); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// CurrentRevision returns the user's current sync revision after verifying device status.
func (s *Store) CurrentRevision(ctx context.Context, userID, deviceID string) (int64, error) {
	if err := s.CheckDeviceActive(ctx, userID, deviceID); err != nil {
		return 0, err
	}
	var rev int64
	err := s.pool.QueryRow(ctx,
		`SELECT current_revision FROM user_sync_state WHERE user_id = $1::uuid`,
		userID,
	).Scan(&rev)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	return rev, err
}

// MinAvailableRevision returns the lowest revision available for incremental pull.
func (s *Store) MinAvailableRevision(ctx context.Context, userID string) (int64, error) {
	var minRev int64
	err := s.pool.QueryRow(ctx,
		`SELECT min_available_revision FROM user_sync_state WHERE user_id = $1::uuid`,
		userID,
	).Scan(&minRev)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	return minRev, err
}

// PruneBefore advances min_available_revision and prunes older sync_changes rows.
func (s *Store) PruneBefore(ctx context.Context, userID string, minAvailableRev int64) error {
	now := s.nowFn().UTC()
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	if _, err := tx.Exec(ctx,
		`UPDATE user_sync_state
		 SET min_available_revision = GREATEST(min_available_revision, $2),
		     tombstone_pruned_before = $3,
		     updated_at = $3
		 WHERE user_id = $1::uuid`,
		userID, minAvailableRev, now,
	); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx,
		`DELETE FROM sync_changes WHERE user_id = $1::uuid AND revision < $2`,
		userID, minAvailableRev,
	); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// Push serializes per-user sync mutations with `SELECT ... FOR UPDATE` on `user_sync_state`,
// enforces idempotency, conflict copies (`REVISION_MISMATCH`), parent checks (`PARENT_DELETED`),
// and materializes each entity into its canonical PostgreSQL 16 table.
func (s *Store) Push(ctx context.Context, userID, deviceID string, batch []syncengine.IncomingChange) (syncengine.PushResult, error) {
	if err := s.CheckDeviceActive(ctx, userID, deviceID); err != nil {
		if errors.Is(err, ErrDeviceRevoked) {
			return syncengine.PushResult{}, syncengine.ErrDeviceRevoked
		}
		return syncengine.PushResult{}, err
	}

	now := s.nowFn().UTC()
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return syncengine.PushResult{}, err
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var currentRev int64
	err = tx.QueryRow(ctx,
		`SELECT current_revision
		 FROM user_sync_state
		 WHERE user_id = $1::uuid
		 FOR UPDATE`,
		userID,
	).Scan(&currentRev)
	if errors.Is(err, pgx.ErrNoRows) {
		if _, ierr := tx.Exec(ctx,
			`INSERT INTO user_sync_state (user_id, current_revision, min_available_revision, updated_at)
			 VALUES ($1::uuid, 0, 0, $2)`,
			userID, now,
		); ierr != nil {
			return syncengine.PushResult{}, ierr
		}
		currentRev = 0
	} else if err != nil {
		return syncengine.PushResult{}, err
	}

	res := syncengine.PushResult{}

	for _, ch := range batch {
		// 1. Idempotent change_id replay check.
		var existingRev int64
		err := tx.QueryRow(ctx,
			`SELECT revision FROM sync_changes WHERE user_id = $1::uuid AND change_id = $2::uuid`,
			userID, ch.ChangeID,
		).Scan(&existingRev)
		if err == nil {
			res.Accepted = append(res.Accepted, syncengine.AcceptedChange{
				ChangeID: ch.ChangeID,
				Revision: existingRev,
				Replayed: true,
			})
			continue
		} else if !errors.Is(err, pgx.ErrNoRows) {
			return syncengine.PushResult{}, err
		}

		// 2. Non-destructive conflict copy check for notes & research_workspaces.
		if ch.Operation == syncengine.OpUpsert && (ch.EntityType == "note" || ch.EntityType == "workspace") {
			curRev, deleted, serverJSON, found, err := fetchConflictCandidateTx(ctx, tx, userID, ch.EntityType, ch.EntityID)
			if err != nil {
				return syncengine.PushResult{}, err
			}
			if found && !deleted && ch.BaseRevision < curRev {
				res.Conflicts = append(res.Conflicts, syncengine.ConflictRecord{
					ChangeID:       ch.ChangeID,
					ConflictType:   "REVISION_MISMATCH",
					EntityType:     ch.EntityType,
					EntityID:       ch.EntityID,
					ServerRevision: curRev,
					ServerPayload:  serverJSON,
				})
				continue
			}
		}

		// 3. Parent existence check for workspace_item.
		if ch.Operation == syncengine.OpUpsert && ch.EntityType == "workspace_item" {
			var wsPayload struct {
				WorkspaceID string `json:"workspace_id"`
			}
			_ = json.Unmarshal([]byte(ch.PayloadJSON), &wsPayload)
			if strings.TrimSpace(wsPayload.WorkspaceID) == "" {
				return syncengine.PushResult{}, ErrInvalidInput
			}
			var parentActive bool
			if err := tx.QueryRow(ctx,
				`SELECT EXISTS(
					SELECT 1 FROM research_workspaces
					WHERE user_id = $1::uuid AND id = $2::uuid AND deleted_at IS NULL
				)`,
				userID, wsPayload.WorkspaceID,
			).Scan(&parentActive); err != nil {
				return syncengine.PushResult{}, err
			}
			if !parentActive {
				res.Conflicts = append(res.Conflicts, syncengine.ConflictRecord{
					ChangeID:       ch.ChangeID,
					ConflictType:   "PARENT_DELETED",
					EntityType:     ch.EntityType,
					EntityID:       ch.EntityID,
					ServerRevision: currentRev,
				})
				continue
			}
		}

		// 4. Assign next gapless per-user revision and write sync_changes + canonical table.
		currentRev++
		clamped := clampClientTime(ch.ClientUpdatedAt, now)
		payload := ch.PayloadJSON
		if strings.TrimSpace(payload) == "" || !json.Valid([]byte(payload)) {
			payload = "{}"
		}

		if _, err := tx.Exec(ctx,
			`INSERT INTO sync_changes (
				user_id, revision, change_id, device_id, entity_type, entity_id,
				operation, client_updated_at, server_received_at, payload_json
			) VALUES ($1::uuid, $2, $3::uuid, $4::uuid, $5, $6, $7, $8, $9, $10::jsonb)`,
			userID, currentRev, ch.ChangeID, deviceID, ch.EntityType, ch.EntityID,
			string(ch.Operation), clamped, now, payload,
		); err != nil {
			return syncengine.PushResult{}, err
		}

		if err := applyEntityMutationTx(ctx, tx, userID, deviceID, currentRev, clamped, now, ch, payload); err != nil {
			return syncengine.PushResult{}, err
		}

		res.Accepted = append(res.Accepted, syncengine.AcceptedChange{
			ChangeID: ch.ChangeID,
			Revision: currentRev,
		})
	}

	if _, err := tx.Exec(ctx,
		`UPDATE user_sync_state SET current_revision = $2, updated_at = $3 WHERE user_id = $1::uuid`,
		userID, currentRev, now,
	); err != nil {
		return syncengine.PushResult{}, err
	}
	if _, err := tx.Exec(ctx,
		`UPDATE devices SET last_sync_at = $2, last_seen_at = $2 WHERE id = $1::uuid`,
		deviceID, now,
	); err != nil {
		return syncengine.PushResult{}, err
	}

	if err := tx.Commit(ctx); err != nil {
		return syncengine.PushResult{}, err
	}
	res.CurrentRevision = currentRev
	return res, nil
}

// Pull returns incremental changes after `sinceRev` or ErrResyncRequired (410) when behind min_available_revision.
func (s *Store) Pull(ctx context.Context, userID, deviceID string, sinceRev int64, limit int) ([]syncengine.SyncChangeRecord, int64, int64, error) {
	if err := s.CheckDeviceActive(ctx, userID, deviceID); err != nil {
		if errors.Is(err, ErrDeviceRevoked) {
			return nil, 0, 0, syncengine.ErrDeviceRevoked
		}
		return nil, 0, 0, err
	}

	var currentRev, minAvailRev int64
	err := s.pool.QueryRow(ctx,
		`SELECT current_revision, min_available_revision FROM user_sync_state WHERE user_id = $1::uuid`,
		userID,
	).Scan(&currentRev, &minAvailRev)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, 0, 0, nil
	}
	if err != nil {
		return nil, 0, 0, err
	}
	if sinceRev > 0 && sinceRev < minAvailRev {
		return nil, currentRev, minAvailRev, syncengine.ErrResyncRequired
	}

	rows, err := s.pool.Query(ctx,
		`SELECT revision, change_id::text, entity_type, entity_id, operation,
		        payload_json::text, device_id::text, server_received_at
		 FROM sync_changes
		 WHERE user_id = $1::uuid AND revision > $2
		 ORDER BY revision ASC
		 LIMIT $3`,
		userID, sinceRev, limit,
	)
	if err != nil {
		return nil, 0, 0, err
	}
	defer rows.Close()

	var out []syncengine.SyncChangeRecord
	for rows.Next() {
		var (
			rec syncengine.SyncChangeRecord
			op  string
		)
		if err := rows.Scan(
			&rec.Revision, &rec.ChangeID, &rec.EntityType, &rec.EntityID,
			&op, &rec.PayloadJSON, &rec.DeviceID, &rec.ServerReceivedAt,
		); err != nil {
			return nil, 0, 0, err
		}
		rec.Operation = syncengine.ChangeOp(op)
		out = append(out, rec)
	}
	return out, currentRev, minAvailRev, rows.Err()
}

// SnapshotPage performs keyset pagination over canonical PostgreSQL entity tables
// using `id::text` for UUID-PK tables and generated `cursor_key` (`book_id::edition_id`) for composite-PK tables.
func (s *Store) SnapshotPage(
	ctx context.Context,
	userID, deviceID string,
	snapshotRev int64,
	entityType, afterID string,
	limit int,
) ([]syncengine.SnapshotItem, string, bool, error) {
	if err := s.CheckDeviceActive(ctx, userID, deviceID); err != nil {
		if errors.Is(err, ErrDeviceRevoked) {
			return nil, "", false, syncengine.ErrDeviceRevoked
		}
		return nil, "", false, err
	}
	if limit <= 0 {
		limit = 200
	}
	if limit > 500 {
		limit = 500
	}

	query, err := snapshotQueryForEntityType(entityType)
	if err != nil {
		return nil, "", false, err
	}

	rows, err := s.pool.Query(ctx, query, userID, snapshotRev, afterID, limit+1)
	if err != nil {
		return nil, "", false, err
	}
	defer rows.Close()

	var items []syncengine.SnapshotItem
	for rows.Next() {
		var it syncengine.SnapshotItem
		it.EntityType = entityType
		if err := rows.Scan(&it.EntityID, &it.Revision, &it.PayloadJSON); err != nil {
			return nil, "", false, err
		}
		items = append(items, it)
	}
	if err := rows.Err(); err != nil {
		return nil, "", false, err
	}

	hasMore := len(items) > limit
	if hasMore {
		items = items[:limit]
	}
	nextAfterID := ""
	if len(items) > 0 {
		nextAfterID = items[len(items)-1].EntityID
	}
	return items, nextAfterID, hasMore, nil
}

func snapshotQueryForEntityType(entityType string) (string, error) {
	switch entityType {
	case "bookmark":
		return `SELECT id::text, revision, row_to_json(t)::text FROM bookmarks t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR id::text > $3)
		        ORDER BY id::text ASC LIMIT $4`, nil
	case "note":
		return `SELECT id::text, revision, row_to_json(t)::text FROM notes t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR id::text > $3)
		        ORDER BY id::text ASC LIMIT $4`, nil
	case "highlight":
		return `SELECT id::text, revision, row_to_json(t)::text FROM highlights t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR id::text > $3)
		        ORDER BY id::text ASC LIMIT $4`, nil
	case "workspace":
		return `SELECT id::text, revision, row_to_json(t)::text FROM research_workspaces t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR id::text > $3)
		        ORDER BY id::text ASC LIMIT $4`, nil
	case "workspace_item":
		return `SELECT id::text, revision, row_to_json(t)::text FROM workspace_items t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR id::text > $3)
		        ORDER BY id::text ASC LIMIT $4`, nil
	case "search_scope":
		return `SELECT id::text, revision, row_to_json(t)::text FROM search_scopes t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR id::text > $3)
		        ORDER BY id::text ASC LIMIT $4`, nil
	case "reading_session":
		return `SELECT id::text, revision, row_to_json(t)::text FROM reading_sessions t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR id::text > $3)
		        ORDER BY id::text ASC LIMIT $4`, nil
	case "library_item":
		return `SELECT cursor_key, revision, row_to_json(t)::text FROM user_library_items t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR cursor_key > $3)
		        ORDER BY cursor_key ASC LIMIT $4`, nil
	case "reading_progress":
		return `SELECT cursor_key, revision, row_to_json(t)::text FROM reading_progress t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR cursor_key > $3)
		        ORDER BY cursor_key ASC LIMIT $4`, nil
	case "ignored_book":
		return `SELECT cursor_key, revision, row_to_json(t)::text FROM ignored_books t
		        WHERE user_id = $1::uuid AND revision <= $2 AND deleted_at IS NULL AND ($3 = '' OR cursor_key > $3)
		        ORDER BY cursor_key ASC LIMIT $4`, nil
	default:
		return "", ErrInvalidInput
	}
}

func fetchConflictCandidateTx(ctx context.Context, tx pgx.Tx, userID, entityType, entityID string) (rev int64, deleted bool, serverJSON string, found bool, err error) {
	var query string
	switch entityType {
	case "note":
		query = `SELECT revision, deleted_at IS NOT NULL, row_to_json(t)::text
		         FROM notes t WHERE user_id = $1::uuid AND id = $2::uuid`
	case "workspace":
		query = `SELECT revision, deleted_at IS NOT NULL, row_to_json(t)::text
		         FROM research_workspaces t WHERE user_id = $1::uuid AND id = $2::uuid`
	default:
		return 0, false, "", false, nil
	}
	err = tx.QueryRow(ctx, query, userID, entityID).Scan(&rev, &deleted, &serverJSON)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, false, "", false, nil
	}
	if err != nil {
		return 0, false, "", false, err
	}
	return rev, deleted, serverJSON, true, nil
}

func splitCompositeEntityID(entityID string, fallbackBookID, fallbackEditionID string) (string, string) {
	if parts := strings.SplitN(entityID, "::", 2); len(parts) == 2 && parts[0] != "" && parts[1] != "" {
		return parts[0], parts[1]
	}
	bookID := strings.TrimSpace(fallbackBookID)
	if bookID == "" {
		bookID = entityID
	}
	editionID := strings.TrimSpace(fallbackEditionID)
	if editionID == "" {
		editionID = "ed-1"
	}
	return bookID, editionID
}

func applyEntityMutationTx(
	ctx context.Context,
	tx pgx.Tx,
	userID, deviceID string,
	rev int64,
	clampedClientTime, now time.Time,
	ch syncengine.IncomingChange,
	payload string,
) error {
	var deletedAt *time.Time
	if ch.Operation == syncengine.OpDelete {
		t := now
		deletedAt = &t
	}

	switch ch.EntityType {
	case "note":
		var p struct {
			BookID       string  `json:"book_id"`
			EditionID    string  `json:"edition_id"`
			PassageID    *string `json:"passage_id"`
			PDFPageNo    *int    `json:"pdf_page_no"`
			BodyMarkdown string  `json:"body_markdown"`
			ConflictOfID *string `json:"conflict_of_id"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		if p.BookID == "" {
			p.BookID = "unknown"
		}
		if p.EditionID == "" {
			p.EditionID = "ed-1"
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO notes (
				user_id, id, book_id, edition_id, passage_id, pdf_page_no,
				body_markdown, conflict_of_id, revision, client_updated_at, server_received_at, device_id, deleted_at
			) VALUES ($1::uuid, $2::uuid, $3, $4, $5, $6, $7, $8::uuid, $9, $10, $11, $12::uuid, $13)
			ON CONFLICT (user_id, id) DO UPDATE SET
				book_id = EXCLUDED.book_id,
				edition_id = EXCLUDED.edition_id,
				passage_id = EXCLUDED.passage_id,
				pdf_page_no = EXCLUDED.pdf_page_no,
				body_markdown = CASE WHEN EXCLUDED.deleted_at IS NULL THEN EXCLUDED.body_markdown ELSE notes.body_markdown END,
				conflict_of_id = EXCLUDED.conflict_of_id,
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				device_id = EXCLUDED.device_id,
				deleted_at = EXCLUDED.deleted_at`,
			userID, ch.EntityID, p.BookID, p.EditionID, p.PassageID, p.PDFPageNo,
			p.BodyMarkdown, p.ConflictOfID, rev, clampedClientTime, now, deviceID, deletedAt,
		)
		return err

	case "bookmark":
		var p struct {
			BookID    string  `json:"book_id"`
			EditionID string  `json:"edition_id"`
			PassageID *string `json:"passage_id"`
			PDFPageNo *int    `json:"pdf_page_no"`
			Page      *int    `json:"page"`
			Label     *string `json:"label"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		if p.BookID == "" {
			p.BookID = "unknown"
		}
		if p.EditionID == "" {
			p.EditionID = "ed-1"
		}
		if p.PDFPageNo == nil && p.Page != nil && *p.Page >= 1 {
			p.PDFPageNo = p.Page
		}
		if p.PassageID == nil && p.PDFPageNo == nil {
			one := 1
			p.PDFPageNo = &one
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO bookmarks (
				user_id, id, book_id, edition_id, passage_id, pdf_page_no, label,
				revision, client_updated_at, server_received_at, device_id, deleted_at
			) VALUES ($1::uuid, $2::uuid, $3, $4, $5, $6, $7, $8, $9, $10, $11::uuid, $12)
			ON CONFLICT (user_id, id) DO UPDATE SET
				book_id = EXCLUDED.book_id,
				edition_id = EXCLUDED.edition_id,
				passage_id = EXCLUDED.passage_id,
				pdf_page_no = EXCLUDED.pdf_page_no,
				label = EXCLUDED.label,
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				device_id = EXCLUDED.device_id,
				deleted_at = EXCLUDED.deleted_at`,
			userID, ch.EntityID, p.BookID, p.EditionID, p.PassageID, p.PDFPageNo, p.Label,
			rev, clampedClientTime, now, deviceID, deletedAt,
		)
		return err

	case "highlight":
		var p struct {
			BookID           string          `json:"book_id"`
			EditionID        string          `json:"edition_id"`
			AnchorType       string          `json:"anchor_type"`
			PassageID        *string         `json:"passage_id"`
			CharStart        *int            `json:"char_start"`
			CharEnd          *int            `json:"char_end"`
			PDFPageNo        *int            `json:"pdf_page_no"`
			PDFRectsNormJSON json.RawMessage `json:"pdf_rects_norm_json"`
			Color            string          `json:"color"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		if p.BookID == "" {
			p.BookID = "unknown"
		}
		if p.EditionID == "" {
			p.EditionID = "ed-1"
		}
		if p.AnchorType == "" {
			p.AnchorType = "unicode"
		}
		if p.Color == "" {
			p.Color = "yellow"
		}
		var rectsArg any
		if len(p.PDFRectsNormJSON) > 0 && string(p.PDFRectsNormJSON) != "null" {
			rectsArg = string(p.PDFRectsNormJSON)
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO highlights (
				user_id, id, book_id, edition_id, anchor_type, passage_id, char_start, char_end,
				pdf_page_no, pdf_rects_norm_json, color, revision, client_updated_at, server_received_at, device_id, deleted_at
			) VALUES ($1::uuid, $2::uuid, $3, $4, $5, $6, $7, $8, $9, $10::jsonb, $11, $12, $13, $14, $15::uuid, $16)
			ON CONFLICT (user_id, id) DO UPDATE SET
				anchor_type = EXCLUDED.anchor_type,
				passage_id = EXCLUDED.passage_id,
				char_start = EXCLUDED.char_start,
				char_end = EXCLUDED.char_end,
				pdf_page_no = EXCLUDED.pdf_page_no,
				pdf_rects_norm_json = EXCLUDED.pdf_rects_norm_json,
				color = EXCLUDED.color,
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				device_id = EXCLUDED.device_id,
				deleted_at = EXCLUDED.deleted_at`,
			userID, ch.EntityID, p.BookID, p.EditionID, p.AnchorType, p.PassageID, p.CharStart, p.CharEnd,
			p.PDFPageNo, rectsArg, p.Color, rev, clampedClientTime, now, deviceID, deletedAt,
		)
		return err

	case "reading_progress":
		var p struct {
			BookID      string  `json:"book_id"`
			EditionID   string  `json:"edition_id"`
			PassageID   *string `json:"passage_id"`
			PDFPageNo   *int    `json:"pdf_page_no"`
			ActiveMode  string  `json:"active_mode"`
			ScrollRatio float64 `json:"scroll_ratio"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		bookID, editionID := splitCompositeEntityID(ch.EntityID, p.BookID, p.EditionID)
		if p.ActiveMode != "pdf" {
			p.ActiveMode = "unicode"
		}
		if p.ScrollRatio < 0 {
			p.ScrollRatio = 0
		}
		if p.ScrollRatio > 1 {
			p.ScrollRatio = 1
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO reading_progress (
				user_id, book_id, edition_id, passage_id, pdf_page_no, active_mode, scroll_ratio,
				device_id, revision, client_updated_at, server_received_at, deleted_at
			) VALUES ($1::uuid, $2, $3, $4, $5, $6, $7, $8::uuid, $9, $10, $11, $12)
			ON CONFLICT (user_id, book_id, edition_id) DO UPDATE SET
				passage_id = EXCLUDED.passage_id,
				pdf_page_no = EXCLUDED.pdf_page_no,
				active_mode = EXCLUDED.active_mode,
				scroll_ratio = EXCLUDED.scroll_ratio,
				device_id = EXCLUDED.device_id,
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				deleted_at = EXCLUDED.deleted_at`,
			userID, bookID, editionID, p.PassageID, p.PDFPageNo, p.ActiveMode, p.ScrollRatio,
			deviceID, rev, clampedClientTime, now, deletedAt,
		)
		return err

	case "workspace":
		var p struct {
			Title        string  `json:"title"`
			Description  *string `json:"description"`
			ConflictOfID *string `json:"conflict_of_id"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		if p.Title == "" {
			p.Title = "تحقیق"
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO research_workspaces (
				user_id, id, title, description, conflict_of_id,
				revision, client_updated_at, server_received_at, device_id, deleted_at
			) VALUES ($1::uuid, $2::uuid, $3, $4, $5::uuid, $6, $7, $8, $9::uuid, $10)
			ON CONFLICT (user_id, id) DO UPDATE SET
				title = EXCLUDED.title,
				description = EXCLUDED.description,
				conflict_of_id = EXCLUDED.conflict_of_id,
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				device_id = EXCLUDED.device_id,
				deleted_at = EXCLUDED.deleted_at`,
			userID, ch.EntityID, p.Title, p.Description, p.ConflictOfID,
			rev, clampedClientTime, now, deviceID, deletedAt,
		)
		return err

	case "workspace_item":
		var p struct {
			WorkspaceID    string  `json:"workspace_id"`
			ItemType       string  `json:"item_type"`
			BookID         string  `json:"book_id"`
			EditionID      string  `json:"edition_id"`
			PassageID      *string `json:"passage_id"`
			EndPassageID   *string `json:"end_passage_id"`
			StartPage      *int    `json:"start_page"`
			EndPage        *int    `json:"end_page"`
			IncludePDFScan bool    `json:"include_pdf_scan"`
			RefEntityID    *string `json:"ref_entity_id"`
			SortOrder      int     `json:"sort_order"`
			Annotation     *string `json:"annotation"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		if p.ItemType == "" {
			p.ItemType = "passage"
		}
		if p.BookID == "" {
			p.BookID = "unknown"
		}
		if p.EditionID == "" {
			p.EditionID = "ed-1"
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO workspace_items (
				user_id, id, workspace_id, item_type, book_id, edition_id, passage_id, end_passage_id,
				start_page, end_page, include_pdf_scan, ref_entity_id, sort_order, annotation,
				revision, client_updated_at, server_received_at, device_id, deleted_at
			) VALUES ($1::uuid, $2::uuid, $3::uuid, $4, $5, $6, $7, $8, $9, $10, $11, $12::uuid, $13, $14, $15, $16, $17, $18::uuid, $19)
			ON CONFLICT (user_id, id) DO UPDATE SET
				item_type = EXCLUDED.item_type,
				sort_order = EXCLUDED.sort_order,
				annotation = EXCLUDED.annotation,
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				device_id = EXCLUDED.device_id,
				deleted_at = EXCLUDED.deleted_at`,
			userID, ch.EntityID, p.WorkspaceID, p.ItemType, p.BookID, p.EditionID, p.PassageID, p.EndPassageID,
			p.StartPage, p.EndPage, p.IncludePDFScan, p.RefEntityID, p.SortOrder, p.Annotation,
			rev, clampedClientTime, now, deviceID, deletedAt,
		)
		return err

	case "search_scope":
		var p struct {
			Name           string          `json:"name"`
			ScopeType      string          `json:"scope_type"`
			BookIDsJSON    json.RawMessage `json:"book_ids_json"`
			RuleJSON       json.RawMessage `json:"rule_json"`
			SavedQueryJSON json.RawMessage `json:"saved_query_json"`
			SortOrder      int             `json:"sort_order"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		if p.Name == "" {
			p.Name = "تلاش کا دائرہ"
		}
		if p.ScopeType != "dynamic_rule" {
			p.ScopeType = "static_books"
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO search_scopes (
				user_id, id, name, scope_type, book_ids_json, rule_json, saved_query_json, sort_order,
				revision, client_updated_at, server_received_at, device_id, deleted_at
			) VALUES ($1::uuid, $2::uuid, $3, $4, $5::jsonb, $6::jsonb, $7::jsonb, $8, $9, $10, $11, $12::uuid, $13)
			ON CONFLICT (user_id, id) DO UPDATE SET
				name = EXCLUDED.name,
				scope_type = EXCLUDED.scope_type,
				book_ids_json = EXCLUDED.book_ids_json,
				rule_json = EXCLUDED.rule_json,
				saved_query_json = EXCLUDED.saved_query_json,
				sort_order = EXCLUDED.sort_order,
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				device_id = EXCLUDED.device_id,
				deleted_at = EXCLUDED.deleted_at`,
			userID, ch.EntityID, p.Name, p.ScopeType,
			nullableJSONArg(p.BookIDsJSON), nullableJSONArg(p.RuleJSON), nullableJSONArg(p.SavedQueryJSON), p.SortOrder,
			rev, clampedClientTime, now, deviceID, deletedAt,
		)
		return err

	case "reading_session":
		var p struct {
			Name         string          `json:"name"`
			TabsJSON     json.RawMessage `json:"tabs_json"`
			ActiveTabIdx int             `json:"active_tab_idx"`
			IsAutosave   bool            `json:"is_autosave"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		if p.Name == "" {
			p.Name = "مطالعہ"
		}
		tabs := "[]"
		if len(p.TabsJSON) > 0 && json.Valid(p.TabsJSON) {
			tabs = string(p.TabsJSON)
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO reading_sessions (
				user_id, id, name, tabs_json, active_tab_idx, is_autosave,
				revision, client_updated_at, server_received_at, device_id, deleted_at
			) VALUES ($1::uuid, $2::uuid, $3, $4::jsonb, $5, $6, $7, $8, $9, $10::uuid, $11)
			ON CONFLICT (user_id, id) DO UPDATE SET
				name = EXCLUDED.name,
				tabs_json = EXCLUDED.tabs_json,
				active_tab_idx = EXCLUDED.active_tab_idx,
				is_autosave = EXCLUDED.is_autosave,
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				device_id = EXCLUDED.device_id,
				deleted_at = EXCLUDED.deleted_at`,
			userID, ch.EntityID, p.Name, tabs, p.ActiveTabIdx, p.IsAutosave,
			rev, clampedClientTime, now, deviceID, deletedAt,
		)
		return err

	case "ignored_book":
		var p struct {
			BookID    string `json:"book_id"`
			EditionID string `json:"edition_id"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		bookID, editionID := splitCompositeEntityID(ch.EntityID, p.BookID, p.EditionID)
		_, err := tx.Exec(ctx,
			`INSERT INTO ignored_books (
				user_id, book_id, edition_id, revision, client_updated_at, server_received_at, device_id, deleted_at
			) VALUES ($1::uuid, $2, $3, $4, $5, $6, $7::uuid, $8)
			ON CONFLICT (user_id, book_id, edition_id) DO UPDATE SET
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				device_id = EXCLUDED.device_id,
				deleted_at = EXCLUDED.deleted_at`,
			userID, bookID, editionID, rev, clampedClientTime, now, deviceID, deletedAt,
		)
		return err

	case "library_item":
		var p struct {
			BookID          string `json:"book_id"`
			EditionID       string `json:"edition_id"`
			PreferredFormat string `json:"preferred_format"`
			AddedAt         string `json:"added_at"`
		}
		_ = json.Unmarshal([]byte(payload), &p)
		bookID, editionID := splitCompositeEntityID(ch.EntityID, p.BookID, p.EditionID)
		if p.PreferredFormat != "pdf" && p.PreferredFormat != "both" {
			p.PreferredFormat = "unicode"
		}
		addedAt := clampedClientTime
		if parsed, perr := time.Parse(time.RFC3339, p.AddedAt); perr == nil {
			addedAt = parsed.UTC()
		}
		_, err := tx.Exec(ctx,
			`INSERT INTO user_library_items (
				user_id, book_id, edition_id, preferred_format, added_at,
				revision, client_updated_at, server_received_at, device_id, deleted_at
			) VALUES ($1::uuid, $2, $3, $4, $5, $6, $7, $8, $9::uuid, $10)
			ON CONFLICT (user_id, book_id, edition_id) DO UPDATE SET
				preferred_format = EXCLUDED.preferred_format,
				revision = EXCLUDED.revision,
				client_updated_at = EXCLUDED.client_updated_at,
				server_received_at = EXCLUDED.server_received_at,
				device_id = EXCLUDED.device_id,
				deleted_at = EXCLUDED.deleted_at`,
			userID, bookID, editionID, p.PreferredFormat, addedAt,
			rev, clampedClientTime, now, deviceID, deletedAt,
		)
		return err

	default:
		return ErrInvalidInput
	}
}

func nullableJSONArg(raw json.RawMessage) any {
	if len(raw) == 0 || string(raw) == "null" {
		return nil
	}
	return string(raw)
}

// GetPreferences returns the user's privacy & Smart Restore preferences.
func (s *Store) GetPreferences(ctx context.Context, userID string) (AccountPreferences, error) {
	var prefs AccountPreferences
	err := s.pool.QueryRow(ctx,
		`SELECT sync_annotations_enabled, sync_history_enabled, remember_downloads_enabled,
		        wifi_only_default, auto_download_enabled, preferred_restore_format
		 FROM restore_preferences
		 WHERE user_id = $1::uuid`,
		userID,
	).Scan(
		&prefs.SyncAnnotationsEnabled,
		&prefs.SyncHistoryEnabled,
		&prefs.RememberDownloadsEnabled,
		&prefs.WifiOnlyDefault,
		&prefs.AutoDownloadEnabled,
		&prefs.PreferredRestoreFormat,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return AccountPreferences{
			SyncAnnotationsEnabled:   true,
			SyncHistoryEnabled:       true,
			RememberDownloadsEnabled: true,
			WifiOnlyDefault:          true,
			AutoDownloadEnabled:      false,
			PreferredRestoreFormat:   "unicode",
		}, nil
	}
	return prefs, err
}

// PatchPreferences updates selected fields in restore_preferences and returns the resulting row.
func (s *Store) PatchPreferences(ctx context.Context, userID string, patch AccountPreferencesPatch) (AccountPreferences, error) {
	now := s.nowFn().UTC()
	cur, err := s.GetPreferences(ctx, userID)
	if err != nil {
		return AccountPreferences{}, err
	}
	if patch.SyncAnnotationsEnabled != nil {
		cur.SyncAnnotationsEnabled = *patch.SyncAnnotationsEnabled
	}
	if patch.SyncHistoryEnabled != nil {
		cur.SyncHistoryEnabled = *patch.SyncHistoryEnabled
	}
	if patch.RememberDownloadsEnabled != nil {
		cur.RememberDownloadsEnabled = *patch.RememberDownloadsEnabled
	}
	if patch.WifiOnlyDefault != nil {
		cur.WifiOnlyDefault = *patch.WifiOnlyDefault
	}
	if patch.AutoDownloadEnabled != nil {
		cur.AutoDownloadEnabled = *patch.AutoDownloadEnabled
	}
	if patch.PreferredRestoreFormat != nil {
		v := *patch.PreferredRestoreFormat
		if v != "unicode" && v != "pdf" && v != "both" {
			return AccountPreferences{}, ErrInvalidInput
		}
		cur.PreferredRestoreFormat = v
	}

	_, err = s.pool.Exec(ctx,
		`INSERT INTO restore_preferences (
			user_id, sync_annotations_enabled, sync_history_enabled, remember_downloads_enabled,
			wifi_only_default, auto_download_enabled, preferred_restore_format, updated_at
		) VALUES ($1::uuid, $2, $3, $4, $5, $6, $7, $8)
		ON CONFLICT (user_id) DO UPDATE SET
			sync_annotations_enabled = EXCLUDED.sync_annotations_enabled,
			sync_history_enabled = EXCLUDED.sync_history_enabled,
			remember_downloads_enabled = EXCLUDED.remember_downloads_enabled,
			wifi_only_default = EXCLUDED.wifi_only_default,
			auto_download_enabled = EXCLUDED.auto_download_enabled,
			preferred_restore_format = EXCLUDED.preferred_restore_format,
			updated_at = EXCLUDED.updated_at`,
		userID,
		cur.SyncAnnotationsEnabled,
		cur.SyncHistoryEnabled,
		cur.RememberDownloadsEnabled,
		cur.WifiOnlyDefault,
		cur.AutoDownloadEnabled,
		cur.PreferredRestoreFormat,
		now,
	)
	return cur, err
}

// CreateExport enqueues a non-destructive user data export in account_exports.
func (s *Store) CreateExport(ctx context.Context, userID string) (AccountExport, error) {
	now := s.nowFn().UTC()
	var exp AccountExport
	err := s.pool.QueryRow(ctx,
		`INSERT INTO account_exports (user_id, status, created_at)
		 VALUES ($1::uuid, 'queued', $2)
		 RETURNING export_id::text, status, expires_at`,
		userID, now,
	).Scan(&exp.ExportID, &exp.Status, &exp.ExpiresAt)
	return exp, err
}

// GetExport retrieves an account export owned by userID.
func (s *Store) GetExport(ctx context.Context, userID, exportID string) (AccountExport, error) {
	var (
		exp       AccountExport
		objectKey *string
	)
	err := s.pool.QueryRow(ctx,
		`SELECT export_id::text, status, object_key, expires_at
		 FROM account_exports
		 WHERE user_id = $1::uuid AND export_id = $2::uuid`,
		userID, exportID,
	).Scan(&exp.ExportID, &exp.Status, &objectKey, &exp.ExpiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return AccountExport{}, ErrExportNotFound
	}
	if err != nil {
		return AccountExport{}, err
	}
	if exp.Status == "ready" && objectKey != nil && *objectKey != "" {
		url := *objectKey
		exp.DownloadURL = &url
	}
	return exp, nil
}

// MarkExportReady transitions an account_exports row to 'ready' with its download path and expiry.
func (s *Store) MarkExportReady(ctx context.Context, userID, exportID, downloadURL string, expiresAt time.Time) (AccountExport, error) {
	var exp AccountExport
	err := s.pool.QueryRow(ctx,
		`UPDATE account_exports
		 SET status = 'ready', object_key = $3, expires_at = $4
		 WHERE user_id = $1::uuid AND export_id = $2::uuid
		 RETURNING export_id::text, status, expires_at`,
		userID, exportID, downloadURL, expiresAt.UTC(),
	).Scan(&exp.ExportID, &exp.Status, &exp.ExpiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return AccountExport{}, ErrExportNotFound
	}
	if err != nil {
		return AccountExport{}, err
	}
	url := downloadURL
	exp.DownloadURL = &url
	return exp, nil
}

// DeleteAccount records a durable keyed HMAC-SHA256 tombstone in the off-DB deletion ledger
// BEFORE deleting the user row (ON DELETE CASCADE removes all child records).
func (s *Store) DeleteAccount(ctx context.Context, userID string) error {
	now := s.nowFn().UTC()
	if err := s.recordAccountDeleted(userID, now); err != nil {
		return err
	}
	if _, err := s.pool.Exec(ctx, `DELETE FROM users WHERE id = $1::uuid`, userID); err != nil {
		return err
	}
	return nil
}
