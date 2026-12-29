package main

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"math/big"
	"net/http"
	"net/mail"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"maktabatulkabeer.example.org/api/internal/auth"
	"maktabatulkabeer.example.org/api/internal/config"
	"maktabatulkabeer.example.org/api/internal/pgstore"
	syncengine "maktabatulkabeer.example.org/api/internal/sync"
)

const (
	accessTokenTTL    = 15 * time.Minute
	refreshTokenTTL   = 30 * 24 * time.Hour
	reauthMaxAge      = 5 * time.Minute
	sessionCookieName = "mk_session"
	refreshCookieName = "mk_refresh"
	maxJSONBodyBytes  = 1 << 20 // 1 MiB
	defaultPullLimit  = 200
	maxPullLimit      = 500
)

var canonicalSyncEntityTypes = []string{
	"bookmark",
	"note",
	"highlight",
	"reading_progress",
	"workspace",
	"workspace_item",
	"search_scope",
	"reading_session",
	"ignored_book",
	"library_item",
}

var validSyncEntityTypeSet = func() map[string]bool {
	m := make(map[string]bool, len(canonicalSyncEntityTypes))
	for _, et := range canonicalSyncEntityTypes {
		m[et] = true
	}
	return m
}()

var validPlatformSet = map[string]bool{
	"android": true,
	"ios":     true,
	"desktop": true,
	"web":     true,
}

type apiErrorResponse struct {
	Code    string         `json:"code"`
	Message string         `json:"message"`
	Details map[string]any `json:"details,omitempty"`
}

func writeAPIError(w http.ResponseWriter, status int, code, message string, details map[string]any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(apiErrorResponse{
		Code:    code,
		Message: message,
		Details: details,
	})
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func isValidUUID(s string) bool {
	if len(s) != 36 {
		return false
	}
	for i := 0; i < len(s); i++ {
		c := s[i]
		if i == 8 || i == 13 || i == 18 || i == 23 {
			if c != '-' {
				return false
			}
			continue
		}
		isHex := (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
		if !isHex {
			return false
		}
	}
	return true
}

type deviceRecord struct {
	DeviceID   string     `json:"device_id"`
	UserID     string     `json:"-"`
	DeviceName string     `json:"device_name"`
	Platform   string     `json:"platform"`
	LastSeenAt time.Time  `json:"last_seen_at"`
	RevokedAt  *time.Time `json:"revoked_at"`
}

type accessTokenClaims struct {
	Sub string `json:"sub"`
	Dev string `json:"dev"`
	Fam string `json:"fam"`
	Iat int64  `json:"iat"`
	Exp int64  `json:"exp"`
}

type jwtHeader struct {
	Alg string `json:"alg"`
	Typ string `json:"typ"`
	Kid string `json:"kid"`
}

// AuthSyncHandler wires `internal/auth`, `internal/sync`, and `internal/pgstore`
// to the OpenAPI 3.1 HTTP contract (`TB-1`).
type AuthSyncHandler struct {
	pg              *pgstore.Store
	tombstones      *pgstore.TombstoneLedger
	otpService      *auth.OTPService
	refreshStore  *auth.RefreshTokenStore
	syncEngine    *syncengine.Engine
	jwtPrivateKey ed25519.PrivateKey
	jwtPublicKey  ed25519.PublicKey
	jwtKeyID      string
	secureCookies bool
	nowFn         func() time.Time

	// OTPSender delivers the 6-digit code out-of-band (test hook in unit tests).
	// When nil, smtpSender is used if configured. Codes are never written to logs or HTTP responses.
	OTPSender       func(email, code string) error
	smtpSender      *auth.SMTPSender
	smtpUnavailable bool

	mu                 sync.Mutex
	activeChallengeByE map[string]string
	userIDByEmail      map[string]string
	devicesByUser      map[string]map[string]*deviceRecord
	prefsByUser        map[string]pgstore.AccountPreferences
	exportsByUser      map[string]map[string]pgstore.AccountExport
	exportBytesByUser  map[string]map[string][]byte
	deletedUsers       map[string]bool
}

// NewAuthSyncHandler creates an AuthSyncHandler. When cfg.DatabaseURL is set and
// reachable, PostgreSQL 16 persistence (`pgstore`) is activated automatically.
func NewAuthSyncHandler(cfg config.Config) *AuthSyncHandler {
	var pool *pgxpool.Pool
	if dsn := strings.TrimSpace(cfg.DatabaseURL); dsn != "" {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if p, err := pgxpool.New(ctx, dsn); err == nil {
			if perr := p.Ping(ctx); perr == nil {
				pool = p
			} else {
				p.Close()
			}
		}
	}
	return NewAuthSyncHandlerWithPool(cfg, pool, time.Now)
}

// NewAuthSyncHandlerWithPool creates an AuthSyncHandler backed by an explicit pgxpool.Pool
// (or in-memory fallback when pool is nil).
func NewAuthSyncHandlerWithPool(cfg config.Config, pool *pgxpool.Pool, nowFn func() time.Time) *AuthSyncHandler {
	h := NewAuthSyncHandlerWithClock(cfg, nowFn)
	if pool != nil {
		h.pg = pgstore.New(
			pool,
			[]byte(cfg.ServerOTPPepper),
			[]byte(cfg.BackupTombstonePepper),
			h.nowFn,
		)
		h.pg.SetTombstoneLedger(h.tombstones)
	}
	return h
}

func NewAuthSyncHandlerWithClock(cfg config.Config, nowFn func() time.Time) *AuthSyncHandler {
	if nowFn == nil {
		nowFn = time.Now
	}
	pepper := []byte(cfg.ServerOTPPepper)
	if len(pepper) == 0 {
		pepper = []byte("dev-ephemeral-otp-pepper")
	}
	priv, pub := deriveEd25519KeyPair(cfg.JWTPrivateKeyB64)
	kid := strings.TrimSpace(cfg.JWTKeyID)
	if kid == "" {
		kid = "jwt-dev-1"
	}
	var smtpSender *auth.SMTPSender
	var smtpUnavailable bool
	if cfg.SMTPConfigured() {
		s, err := auth.NewSMTPSender(auth.SMTPConfig{
			Host: cfg.SMTPHost,
			Port: cfg.SMTPPort,
			User: cfg.SMTPUser,
			Pass: cfg.SMTPPass,
			From: cfg.EmailFrom,
		})
		if err != nil {
			log.Printf("WARN: SMTP sender initialization failed: %v", err)
			smtpUnavailable = cfg.Env == "production"
		} else {
			smtpSender = s
		}
	} else if cfg.Env == "production" {
		log.Printf("WARN: SMTP is not configured in production; /api/v1/auth/otp/request will return 503 OTP_DELIVERY_UNAVAILABLE")
		smtpUnavailable = true
	}
	ledger, err := pgstore.NewTombstoneLedger(
		cfg.TombstoneLedgerPath,
		[]byte(cfg.BackupTombstonePepper),
		[]byte(cfg.RefreshTombstonePepper),
	)
	if err != nil {
		log.Printf("WARN: tombstone ledger initialization failed (falling back to in-memory): %v", err)
		ledger, _ = pgstore.NewTombstoneLedger("", []byte(cfg.BackupTombstonePepper), []byte(cfg.RefreshTombstonePepper))
	}
	return &AuthSyncHandler{
		tombstones:         ledger,
		otpService:         auth.NewOTPService(pepper, nowFn),
		refreshStore:       auth.NewRefreshTokenStore(nowFn),
		syncEngine:         syncengine.NewEngine(nowFn),
		jwtPrivateKey:      priv,
		jwtPublicKey:       pub,
		jwtKeyID:           kid,
		secureCookies:      cfg.Env == "production",
		nowFn:              nowFn,
		OTPSender:          nil,
		smtpSender:         smtpSender,
		smtpUnavailable:    smtpUnavailable,
		activeChallengeByE: make(map[string]string),
		userIDByEmail:      make(map[string]string),
		devicesByUser:      make(map[string]map[string]*deviceRecord),
		prefsByUser:        make(map[string]pgstore.AccountPreferences),
		exportsByUser:      make(map[string]map[string]pgstore.AccountExport),
		exportBytesByUser:  make(map[string]map[string][]byte),
		deletedUsers:       make(map[string]bool),
	}
}

func defaultAccountPreferences() pgstore.AccountPreferences {
	return pgstore.AccountPreferences{
		SyncAnnotationsEnabled:   true,
		SyncHistoryEnabled:       true,
		RememberDownloadsEnabled: true,
		WifiOnlyDefault:          true,
		AutoDownloadEnabled:      false,
		PreferredRestoreFormat:   "unicode",
	}
}

func deriveEd25519KeyPair(rawB64 string) (ed25519.PrivateKey, ed25519.PublicKey) {
	trimmed := strings.TrimSpace(rawB64)
	if trimmed != "" {
		if decoded, err := base64.StdEncoding.DecodeString(trimmed); err == nil {
			switch len(decoded) {
			case ed25519.PrivateKeySize:
				priv := ed25519.PrivateKey(decoded)
				return priv, priv.Public().(ed25519.PublicKey)
			case ed25519.SeedSize:
				priv := ed25519.NewKeyFromSeed(decoded)
				return priv, priv.Public().(ed25519.PublicKey)
			}
		}
		seed := sha256.Sum256([]byte(trimmed))
		priv := ed25519.NewKeyFromSeed(seed[:])
		return priv, priv.Public().(ed25519.PublicKey)
	}
	pub, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		// Deterministic fallback only if CSPRNG fails (unreachable on healthy OS).
		seed := sha256.Sum256([]byte("maktaba-fallback-key"))
		priv = ed25519.NewKeyFromSeed(seed[:])
		pub = priv.Public().(ed25519.PublicKey)
	}
	return priv, pub
}

func (h *AuthSyncHandler) RegisterRoutes(mux *http.ServeMux) {
	mux.HandleFunc("POST /api/v1/auth/otp/request", h.handleOTPRequest)
	mux.HandleFunc("POST /api/v1/auth/otp/verify", h.handleOTPVerify)
	mux.HandleFunc("POST /api/v1/auth/token/refresh", h.handleTokenRefresh)
	mux.HandleFunc("POST /api/v1/auth/logout", h.handleLogout)

	mux.HandleFunc("POST /api/v1/sync/push", h.handleSyncPush)
	mux.HandleFunc("GET /api/v1/sync/pull", h.handleSyncPull)
	mux.HandleFunc("POST /api/v1/sync/snapshot/init", h.handleSnapshotInit)
	mux.HandleFunc("GET /api/v1/sync/snapshot/page", h.handleSnapshotPage)

	mux.HandleFunc("GET /api/v1/account/devices", h.handleListDevices)
	mux.HandleFunc("POST /api/v1/account/devices/{deviceId}/revoke", h.handleRevokeDevice)
	mux.HandleFunc("GET /api/v1/account/preferences", h.handleGetPreferences)
	mux.HandleFunc("PATCH /api/v1/account/preferences", h.handlePatchPreferences)
	mux.HandleFunc("POST /api/v1/account/export", h.handleCreateExport)
	mux.HandleFunc("GET /api/v1/account/export/{exportId}", h.handleGetExport)
	mux.HandleFunc("GET /api/v1/account/export/{exportId}/download", h.handleDownloadExport)
	mux.HandleFunc("DELETE /api/v1/account", h.handleDeleteAccount)
}

func decodeJSONBody(r *http.Request, dst any) error {
	limited := io.LimitReader(r.Body, maxJSONBodyBytes)
	dec := json.NewDecoder(limited)
	if err := dec.Decode(dst); err != nil {
		return err
	}
	return nil
}

func generateRandomID() (string, error) {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", err
	}
	// Format as UUIDv4 string.
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[0:4], b[4:6], b[6:8], b[8:10], b[10:16]), nil
}

func generateSixDigitOTP() (string, error) {
	n, err := rand.Int(rand.Reader, big.NewInt(1000000))
	if err != nil {
		return "", err
	}
	return fmt.Sprintf("%06d", n.Int64()), nil
}

func deterministicUserID(normalizedEmail string) string {
	sum := sha256.Sum256([]byte("user:" + normalizedEmail))
	h := hex.EncodeToString(sum[:16])
	return fmt.Sprintf("%s-%s-%s-%s-%s", h[0:8], h[8:12], h[12:16], h[16:20], h[20:32])
}

func (h *AuthSyncHandler) issueAccessJWT(userID, deviceID, familyID string) (string, error) {
	now := h.nowFn().UTC()
	headerBytes, err := json.Marshal(jwtHeader{
		Alg: "EdDSA",
		Typ: "JWT",
		Kid: h.jwtKeyID,
	})
	if err != nil {
		return "", err
	}
	claimsBytes, err := json.Marshal(accessTokenClaims{
		Sub: userID,
		Dev: deviceID,
		Fam: familyID,
		Iat: now.Unix(),
		Exp: now.Add(accessTokenTTL).Unix(),
	})
	if err != nil {
		return "", err
	}
	signingInput := base64.RawURLEncoding.EncodeToString(headerBytes) + "." +
		base64.RawURLEncoding.EncodeToString(claimsBytes)
	sig := ed25519.Sign(h.jwtPrivateKey, []byte(signingInput))
	return signingInput + "." + base64.RawURLEncoding.EncodeToString(sig), nil
}

func (h *AuthSyncHandler) verifyAccessJWT(ctx context.Context, token string) (accessTokenClaims, string, error) {
	parts := strings.Split(token, ".")
	if len(parts) != 3 {
		return accessTokenClaims{}, "UNAUTHORIZED", errors.New("malformed token")
	}
	headerBytes, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		return accessTokenClaims{}, "UNAUTHORIZED", errors.New("invalid header")
	}
	var hdr jwtHeader
	if err := json.Unmarshal(headerBytes, &hdr); err != nil || hdr.Alg != "EdDSA" {
		return accessTokenClaims{}, "UNAUTHORIZED", errors.New("unsupported jwt algorithm")
	}
	sigBytes, err := base64.RawURLEncoding.DecodeString(parts[2])
	if err != nil || len(sigBytes) != ed25519.SignatureSize {
		return accessTokenClaims{}, "UNAUTHORIZED", errors.New("invalid signature encoding")
	}
	signingInput := parts[0] + "." + parts[1]
	if !ed25519.Verify(h.jwtPublicKey, []byte(signingInput), sigBytes) {
		return accessTokenClaims{}, "UNAUTHORIZED", errors.New("invalid signature")
	}
	claimsBytes, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return accessTokenClaims{}, "UNAUTHORIZED", errors.New("invalid claims")
	}
	var claims accessTokenClaims
	if err := json.Unmarshal(claimsBytes, &claims); err != nil || claims.Sub == "" || claims.Dev == "" {
		return accessTokenClaims{}, "UNAUTHORIZED", errors.New("incomplete claims")
	}
	// Check durable deletion tombstone BEFORE token expiry so deleted accounts
	// always receive 401 ACCOUNT_DELETED even with an expired JWT.
	if h.pg != nil {
		if h.pg.IsAccountDeleted(claims.Sub) {
			return accessTokenClaims{}, "ACCOUNT_DELETED", pgstore.ErrAccountDeleted
		}
	} else {
		h.mu.Lock()
		deleted := h.deletedUsers[claims.Sub]
		h.mu.Unlock()
		if deleted || (h.tombstones != nil && h.tombstones.IsDeleted(claims.Sub)) {
			return accessTokenClaims{}, "ACCOUNT_DELETED", errors.New("account deleted")
		}
	}
	if h.nowFn().UTC().Unix() >= claims.Exp {
		return accessTokenClaims{}, "TOKEN_EXPIRED", errors.New("access token expired")
	}
	if h.pg != nil {
		if err := h.pg.CheckDeviceActive(ctx, claims.Sub, claims.Dev); err != nil {
			if errors.Is(err, pgstore.ErrAccountDeleted) {
				return accessTokenClaims{}, "ACCOUNT_DELETED", err
			}
			if errors.Is(err, pgstore.ErrDeviceRevoked) {
				return accessTokenClaims{}, "DEVICE_REVOKED", err
			}
			return accessTokenClaims{}, "UNAUTHORIZED", err
		}
		return claims, "", nil
	}
	if h.syncEngine.IsDeviceRevoked(claims.Sub, claims.Dev) {
		return accessTokenClaims{}, "DEVICE_REVOKED", errors.New("device revoked")
	}
	return claims, "", nil
}

func (h *AuthSyncHandler) authenticate(w http.ResponseWriter, r *http.Request) (accessTokenClaims, bool) {
	rawToken := ""
	authz := strings.TrimSpace(r.Header.Get("Authorization"))
	if strings.HasPrefix(strings.ToLower(authz), "bearer ") {
		rawToken = strings.TrimSpace(authz[7:])
	} else if c, err := r.Cookie(sessionCookieName); err == nil {
		rawToken = strings.TrimSpace(c.Value)
	}
	if rawToken == "" {
		writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "authentication required", nil)
		return accessTokenClaims{}, false
	}
	claims, errCode, err := h.verifyAccessJWT(r.Context(), rawToken)
	if err != nil {
		writeAPIError(w, http.StatusUnauthorized, errCode, "authentication failed", nil)
		return accessTokenClaims{}, false
	}
	return claims, true
}

func (h *AuthSyncHandler) setWebAuthCookies(w http.ResponseWriter, accessToken, refreshToken string) {
	http.SetCookie(w, &http.Cookie{
		Name:     sessionCookieName,
		Value:    accessToken,
		Path:     "/api/v1",
		MaxAge:   int(accessTokenTTL.Seconds()),
		HttpOnly: true,
		Secure:   h.secureCookies,
		SameSite: http.SameSiteLaxMode,
	})
	http.SetCookie(w, &http.Cookie{
		Name:     refreshCookieName,
		Value:    refreshToken,
		Path:     "/api/v1/auth",
		MaxAge:   int(refreshTokenTTL.Seconds()),
		HttpOnly: true,
		Secure:   h.secureCookies,
		SameSite: http.SameSiteLaxMode,
	})
}

func (h *AuthSyncHandler) clearWebAuthCookies(w http.ResponseWriter) {
	http.SetCookie(w, &http.Cookie{
		Name:     sessionCookieName,
		Value:    "",
		Path:     "/api/v1",
		MaxAge:   -1,
		HttpOnly: true,
		Secure:   h.secureCookies,
		SameSite: http.SameSiteLaxMode,
	})
	http.SetCookie(w, &http.Cookie{
		Name:     refreshCookieName,
		Value:    "",
		Path:     "/api/v1/auth",
		MaxAge:   -1,
		HttpOnly: true,
		Secure:   h.secureCookies,
		SameSite: http.SameSiteLaxMode,
	})
}

func (h *AuthSyncHandler) handleOTPRequest(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Email  string `json:"email"`
		Locale string `json:"locale"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid request body", nil)
		return
	}
	email := strings.ToLower(strings.TrimSpace(body.Email))
	parsedEmail, err := mail.ParseAddress(email)
	if err != nil || strings.ContainsAny(email, " \t\r\n") || !strings.EqualFold(parsedEmail.Address, email) {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "valid email is required", nil)
		return
	}
	if body.Locale != "" && body.Locale != "ur" && body.Locale != "ar" && body.Locale != "en" {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "unsupported locale", nil)
		return
	}
	if h.OTPSender == nil && h.smtpUnavailable {
		writeAPIError(w, http.StatusServiceUnavailable, "OTP_DELIVERY_UNAVAILABLE", "verification email delivery is currently unavailable", nil)
		return
	}

	code, err := generateSixDigitOTP()
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to generate code", nil)
		return
	}

	if h.pg != nil {
		if _, err := h.pg.IssueOTP(r.Context(), email, code); err != nil {
			if errors.Is(err, pgstore.ErrResendCooldown) || errors.Is(err, pgstore.ErrRateLimitReached) {
				writeAPIError(w, http.StatusTooManyRequests, "RATE_LIMITED", "too many verification requests", nil)
				return
			}
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to issue challenge", nil)
			return
		}
	} else {
		challengeID, err := generateRandomID()
		if err != nil {
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to create challenge", nil)
			return
		}
		if _, err := h.otpService.Issue(challengeID, email, code); err != nil {
			if errors.Is(err, auth.ErrResendCooldown) || errors.Is(err, auth.ErrRateLimitReached) {
				writeAPIError(w, http.StatusTooManyRequests, "RATE_LIMITED", "too many verification requests", nil)
				return
			}
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to issue challenge", nil)
			return
		}
		h.mu.Lock()
		h.activeChallengeByE[email] = challengeID
		h.mu.Unlock()
	}

	if h.OTPSender != nil {
		if err := h.OTPSender(email, code); err != nil {
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to deliver verification code", nil)
			return
		}
	} else if h.smtpSender != nil {
		if err := h.smtpSender.SendOTP(email, code, body.Locale); err != nil {
			log.Printf("ERROR: SMTP OTP delivery failed: %v", err)
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to deliver verification code", nil)
			return
		}
	}

	writeJSON(w, http.StatusAccepted, map[string]string{"status": "accepted"})
}

func (h *AuthSyncHandler) handleOTPVerify(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Email      string `json:"email"`
		Code       string `json:"code"`
		DeviceID   string `json:"device_id"`
		DeviceName string `json:"device_name"`
		Platform   string `json:"platform"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid request body", nil)
		return
	}
	email := strings.ToLower(strings.TrimSpace(body.Email))
	code := strings.TrimSpace(body.Code)
	deviceID := strings.TrimSpace(body.DeviceID)
	deviceName := strings.TrimSpace(body.DeviceName)
	platform := strings.TrimSpace(body.Platform)

	if email == "" || len(code) != 6 || deviceID == "" || deviceName == "" || !validPlatformSet[platform] {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "missing or invalid verification parameters", nil)
		return
	}

	var userID, familyID, refreshToken string
	if h.pg != nil {
		if !isValidUUID(deviceID) {
			writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "device_id must be a valid UUID", nil)
			return
		}
		var err error
		userID, familyID, refreshToken, err = h.pg.VerifyOTPAndRegisterDevice(
			r.Context(), email, code, deviceID, deviceName, platform, "ur", refreshTokenTTL,
		)
		if err != nil {
			if errors.Is(err, pgstore.ErrDeviceRevoked) {
				writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
				return
			}
			if errors.Is(err, pgstore.ErrInvalidOTP) || errors.Is(err, pgstore.ErrOTPExpired) ||
				errors.Is(err, pgstore.ErrOTPMaxAttempts) || errors.Is(err, pgstore.ErrDeviceMismatch) {
				writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "invalid or expired verification code", nil)
				return
			}
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "verification failed", nil)
			return
		}
	} else {
		h.mu.Lock()
		challengeID := h.activeChallengeByE[email]
		h.mu.Unlock()
		if challengeID == "" {
			writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "invalid or expired verification code", nil)
			return
		}

		if err := h.otpService.VerifyAndConsume(challengeID, email, code); err != nil {
			writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "invalid or expired verification code", nil)
			return
		}

		now := h.nowFn().UTC()
		h.mu.Lock()
		var ok bool
		userID, ok = h.userIDByEmail[email]
		if !ok {
			userID = deterministicUserID(email)
			h.userIDByEmail[email] = userID
		}
		if h.deletedUsers[userID] {
			delete(h.deletedUsers, userID)
		}
		if h.devicesByUser[userID] == nil {
			h.devicesByUser[userID] = make(map[string]*deviceRecord)
		}
		h.devicesByUser[userID][deviceID] = &deviceRecord{
			DeviceID:   deviceID,
			UserID:     userID,
			DeviceName: deviceName,
			Platform:   platform,
			LastSeenAt: now,
			RevokedAt:  nil,
		}
		h.mu.Unlock()

		if h.syncEngine.IsDeviceRevoked(userID, deviceID) {
			writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
			return
		}

		var err error
		familyID, err = generateRandomID()
		if err != nil {
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to create session", nil)
			return
		}
		refreshToken, err = h.refreshStore.Issue(userID, deviceID, familyID, refreshTokenTTL)
		if err != nil {
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to issue refresh token", nil)
			return
		}
	}

	accessToken, err := h.issueAccessJWT(userID, deviceID, familyID)
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to issue access token", nil)
		return
	}

	resp := map[string]any{
		"access_token":       accessToken,
		"expires_in_seconds": int(accessTokenTTL.Seconds()),
		"user_id":            userID,
		"device_id":          deviceID,
	}
	if platform == "web" {
		h.setWebAuthCookies(w, accessToken, refreshToken)
	} else {
		resp["refresh_token"] = refreshToken
	}
	writeJSON(w, http.StatusOK, resp)
}

func (h *AuthSyncHandler) handleTokenRefresh(w http.ResponseWriter, r *http.Request) {
	var body struct {
		RefreshToken string `json:"refresh_token"`
		DeviceID     string `json:"device_id"`
	}
	// Body may be empty when refresh token is sent via HttpOnly cookie.
	_ = decodeJSONBody(r, &body)

	presented := strings.TrimSpace(body.RefreshToken)
	fromCookie := false
	if presented == "" {
		if c, err := r.Cookie(refreshCookieName); err == nil {
			presented = strings.TrimSpace(c.Value)
			fromCookie = true
		}
	}
	if presented == "" {
		writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "refresh token required", nil)
		return
	}

	var (
		nextRefresh string
		userID      string
		deviceID    string
		familyID    string
		isWeb       = fromCookie
	)

	if h.pg != nil {
		var (
			platform string
			err      error
		)
		nextRefresh, userID, deviceID, familyID, platform, err = h.pg.RotateRefreshToken(
			r.Context(), presented, strings.TrimSpace(body.DeviceID), refreshTokenTTL,
		)
		if err != nil {
			if errors.Is(err, pgstore.ErrAccountDeleted) {
				writeAPIError(w, http.StatusUnauthorized, "ACCOUNT_DELETED", "account has been deleted", nil)
				return
			}
			if errors.Is(err, pgstore.ErrDeviceRevoked) {
				writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
				return
			}
			writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "refresh token invalid or revoked", nil)
			return
		}
		if platform == "web" {
			isWeb = true
		}
	} else {
		var err error
		nextRefresh, userID, deviceID, familyID, err = h.refreshStore.Rotate(presented, refreshTokenTTL)
		if err != nil {
			writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "refresh token invalid or revoked", nil)
			return
		}
		if body.DeviceID != "" && body.DeviceID != deviceID {
			h.refreshStore.RevokeFamily(familyID)
			writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "device mismatch", nil)
			return
		}
		h.mu.Lock()
		deleted := h.deletedUsers[userID]
		h.mu.Unlock()
		if deleted {
			writeAPIError(w, http.StatusUnauthorized, "ACCOUNT_DELETED", "account has been deleted", nil)
			return
		}
		if h.syncEngine.IsDeviceRevoked(userID, deviceID) {
			h.refreshStore.RevokeDevice(userID, deviceID)
			writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
			return
		}
		h.mu.Lock()
		if dev := h.devicesByUser[userID][deviceID]; dev != nil {
			dev.LastSeenAt = h.nowFn().UTC()
			if dev.Platform == "web" {
				isWeb = true
			}
		}
		h.mu.Unlock()
	}

	accessToken, err := h.issueAccessJWT(userID, deviceID, familyID)
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to issue access token", nil)
		return
	}

	resp := map[string]any{
		"access_token":       accessToken,
		"expires_in_seconds": int(accessTokenTTL.Seconds()),
		"user_id":            userID,
		"device_id":          deviceID,
	}
	if isWeb {
		h.setWebAuthCookies(w, accessToken, nextRefresh)
	} else {
		resp["refresh_token"] = nextRefresh
	}
	writeJSON(w, http.StatusOK, resp)
}

func (h *AuthSyncHandler) handleLogout(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	if claims.Fam != "" {
		if h.pg != nil {
			_ = h.pg.RevokeFamily(r.Context(), claims.Fam)
		} else {
			h.refreshStore.RevokeFamily(claims.Fam)
		}
	}
	h.clearWebAuthCookies(w)
	w.WriteHeader(http.StatusNoContent)
}

type syncPushChangeDTO struct {
	ChangeID        string          `json:"change_id"`
	EntityType      string          `json:"entity_type"`
	EntityID        string          `json:"entity_id"`
	Operation       string          `json:"operation"`
	BaseRevision    int64           `json:"base_revision"`
	ClientUpdatedAt string          `json:"client_updated_at"`
	DeviceID        string          `json:"device_id"`
	Payload         json.RawMessage `json:"payload"`
}

func (h *AuthSyncHandler) handleSyncPush(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	var body struct {
		DeviceID string              `json:"device_id"`
		Changes  []syncPushChangeDTO `json:"changes"`
	}
	if err := decodeJSONBody(r, &body); err != nil {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid sync push payload", nil)
		return
	}
	if body.DeviceID != "" && body.DeviceID != claims.Dev {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "device_id does not match authenticated device", nil)
		return
	}

	batch := make([]syncengine.IncomingChange, 0, len(body.Changes))
	for _, ch := range body.Changes {
		if ch.ChangeID == "" || ch.EntityID == "" || !validSyncEntityTypeSet[ch.EntityType] {
			writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid sync change item", nil)
			return
		}
		if ch.Operation != string(syncengine.OpUpsert) && ch.Operation != string(syncengine.OpDelete) {
			writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid sync operation", nil)
			return
		}
		clientTime := h.nowFn().UTC()
		if strings.TrimSpace(ch.ClientUpdatedAt) != "" {
			parsed, err := time.Parse(time.RFC3339, ch.ClientUpdatedAt)
			if err != nil {
				writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid client_updated_at timestamp", nil)
				return
			}
			clientTime = parsed.UTC()
		}
		payloadStr := "{}"
		if len(ch.Payload) > 0 {
			payloadStr = string(ch.Payload)
		}
		batch = append(batch, syncengine.IncomingChange{
			ChangeID:        ch.ChangeID,
			EntityType:      ch.EntityType,
			EntityID:        ch.EntityID,
			Operation:       syncengine.ChangeOp(ch.Operation),
			BaseRevision:    ch.BaseRevision,
			ClientUpdatedAt: clientTime,
			PayloadJSON:     payloadStr,
		})
	}

	var (
		pushRes syncengine.PushResult
		err     error
	)
	if h.pg != nil {
		pushRes, err = h.pg.Push(r.Context(), claims.Sub, claims.Dev, batch)
	} else {
		pushRes, err = h.syncEngine.Push(claims.Sub, claims.Dev, batch)
	}
	if err != nil {
		if errors.Is(err, pgstore.ErrAccountDeleted) {
			writeAPIError(w, http.StatusUnauthorized, "ACCOUNT_DELETED", "account has been deleted", nil)
			return
		}
		if errors.Is(err, syncengine.ErrDeviceRevoked) || errors.Is(err, pgstore.ErrDeviceRevoked) {
			writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
			return
		}
		if errors.Is(err, pgstore.ErrInvalidInput) {
			writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid sync change payload", nil)
			return
		}
		if errors.Is(err, syncengine.ErrResyncRequired) {
			minRev := int64(0)
			if h.pg != nil {
				minRev, _ = h.pg.MinAvailableRevision(r.Context(), claims.Sub)
			} else {
				minRev = h.syncEngine.MinAvailableRevision(claims.Sub)
			}
			writeAPIError(w, http.StatusGone, "RESYNC_REQUIRED", "full snapshot resync required", map[string]any{
				"min_available_revision": minRev,
			})
			return
		}
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "sync push failed", nil)
		return
	}

	type pushResultItem struct {
		ChangeID       string          `json:"change_id"`
		Status         string          `json:"status"`
		ServerRevision *int64          `json:"server_revision,omitempty"`
		ServerEntity   json.RawMessage `json:"server_entity,omitempty"`
	}
	results := make([]pushResultItem, 0, len(pushRes.Accepted)+len(pushRes.Conflicts))
	for _, acc := range pushRes.Accepted {
		rev := acc.Revision
		results = append(results, pushResultItem{
			ChangeID:       acc.ChangeID,
			Status:         "acked",
			ServerRevision: &rev,
		})
	}
	for _, conf := range pushRes.Conflicts {
		rev := conf.ServerRevision
		status := "revision_mismatch"
		if conf.ConflictType == "PARENT_DELETED" {
			status = "parent_deleted"
		}
		var rawEntity json.RawMessage
		if json.Valid([]byte(conf.ServerPayload)) {
			rawEntity = json.RawMessage(conf.ServerPayload)
		}
		results = append(results, pushResultItem{
			ChangeID:       conf.ChangeID,
			Status:         status,
			ServerRevision: &rev,
			ServerEntity:   rawEntity,
		})
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"current_revision": pushRes.CurrentRevision,
		"results":          results,
	})
}

func (h *AuthSyncHandler) handleSyncPull(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	sinceRev := int64(0)
	if raw := strings.TrimSpace(r.URL.Query().Get("since_revision")); raw != "" {
		parsed, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || parsed < 0 {
			writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "since_revision must be >= 0", nil)
			return
		}
		sinceRev = parsed
	}
	limit := defaultPullLimit
	if raw := strings.TrimSpace(r.URL.Query().Get("limit")); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 1 || parsed > maxPullLimit {
			writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "limit must be between 1 and 500", nil)
			return
		}
		limit = parsed
	}

	var (
		records     []syncengine.SyncChangeRecord
		currentRev  int64
		minAvailRev int64
		err         error
	)
	if h.pg != nil {
		records, currentRev, minAvailRev, err = h.pg.Pull(r.Context(), claims.Sub, claims.Dev, sinceRev, limit+1)
	} else {
		records, currentRev, err = h.syncEngine.Pull(claims.Sub, claims.Dev, sinceRev, limit+1)
		minAvailRev = h.syncEngine.MinAvailableRevision(claims.Sub)
	}
	if err != nil {
		if errors.Is(err, pgstore.ErrAccountDeleted) {
			writeAPIError(w, http.StatusUnauthorized, "ACCOUNT_DELETED", "account has been deleted", nil)
			return
		}
		if errors.Is(err, syncengine.ErrDeviceRevoked) || errors.Is(err, pgstore.ErrDeviceRevoked) {
			writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
			return
		}
		if errors.Is(err, syncengine.ErrResyncRequired) {
			if h.pg == nil {
				minAvailRev = currentRev
			}
			writeAPIError(w, http.StatusGone, "RESYNC_REQUIRED", "cursor is behind min_available_revision", map[string]any{
				"min_available_revision": minAvailRev,
			})
			return
		}
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "sync pull failed", nil)
		return
	}

	hasMore := len(records) > limit
	if hasMore {
		records = records[:limit]
	}

	type pullChangeDTO struct {
		Revision         int64           `json:"revision"`
		ChangeID         string          `json:"change_id"`
		EntityType       string          `json:"entity_type"`
		EntityID         string          `json:"entity_id"`
		Operation        string          `json:"operation"`
		DeviceID         string          `json:"device_id"`
		ServerReceivedAt string          `json:"server_received_at"`
		Payload          json.RawMessage `json:"payload"`
	}
	changes := make([]pullChangeDTO, 0, len(records))
	for _, rec := range records {
		payload := json.RawMessage(`{}`)
		if json.Valid([]byte(rec.PayloadJSON)) {
			payload = json.RawMessage(rec.PayloadJSON)
		}
		changes = append(changes, pullChangeDTO{
			Revision:         rec.Revision,
			ChangeID:         rec.ChangeID,
			EntityType:       rec.EntityType,
			EntityID:         rec.EntityID,
			Operation:        string(rec.Operation),
			DeviceID:         rec.DeviceID,
			ServerReceivedAt: rec.ServerReceivedAt.UTC().Format(time.RFC3339),
			Payload:          payload,
		})
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"current_revision":       currentRev,
		"min_available_revision": minAvailRev,
		"has_more":               hasMore,
		"changes":                changes,
	})
}

func (h *AuthSyncHandler) handleSnapshotInit(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	var (
		rev int64
		err error
	)
	if h.pg != nil {
		rev, err = h.pg.CurrentRevision(r.Context(), claims.Sub, claims.Dev)
	} else {
		rev, err = h.syncEngine.CurrentRevision(claims.Sub, claims.Dev)
	}
	if err != nil {
		if errors.Is(err, pgstore.ErrAccountDeleted) {
			writeAPIError(w, http.StatusUnauthorized, "ACCOUNT_DELETED", "account has been deleted", nil)
			return
		}
		if errors.Is(err, syncengine.ErrDeviceRevoked) || errors.Is(err, pgstore.ErrDeviceRevoked) {
			writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
			return
		}
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "snapshot init failed", nil)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"snapshot_revision": rev,
		"entity_types":      canonicalSyncEntityTypes,
	})
}

func (h *AuthSyncHandler) handleSnapshotPage(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	rawRev := strings.TrimSpace(r.URL.Query().Get("snapshot_revision"))
	if rawRev == "" {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "snapshot_revision is required", nil)
		return
	}
	snapshotRev, err := strconv.ParseInt(rawRev, 10, 64)
	if err != nil || snapshotRev < 0 {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "snapshot_revision must be >= 0", nil)
		return
	}
	entityType := strings.TrimSpace(r.URL.Query().Get("entity_type"))
	if !validSyncEntityTypeSet[entityType] {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid entity_type", nil)
		return
	}
	afterID := strings.TrimSpace(r.URL.Query().Get("after_id"))
	limit := defaultPullLimit
	if rawLimit := strings.TrimSpace(r.URL.Query().Get("limit")); rawLimit != "" {
		parsed, err := strconv.Atoi(rawLimit)
		if err != nil || parsed < 1 || parsed > maxPullLimit {
			writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "limit must be between 1 and 500", nil)
			return
		}
		limit = parsed
	}

	var (
		items       []syncengine.SnapshotItem
		nextAfterID string
		hasMore     bool
	)
	if h.pg != nil {
		items, nextAfterID, hasMore, err = h.pg.SnapshotPage(r.Context(), claims.Sub, claims.Dev, snapshotRev, entityType, afterID, limit)
	} else {
		items, nextAfterID, hasMore, err = h.syncEngine.SnapshotPage(claims.Sub, claims.Dev, snapshotRev, entityType, afterID, limit)
	}
	if err != nil {
		if errors.Is(err, pgstore.ErrAccountDeleted) {
			writeAPIError(w, http.StatusUnauthorized, "ACCOUNT_DELETED", "account has been deleted", nil)
			return
		}
		if errors.Is(err, syncengine.ErrDeviceRevoked) || errors.Is(err, pgstore.ErrDeviceRevoked) {
			writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
			return
		}
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "snapshot page failed", nil)
		return
	}

	type snapshotItemDTO struct {
		EntityID string          `json:"entity_id"`
		Revision int64           `json:"revision"`
		Payload  json.RawMessage `json:"payload"`
	}
	outItems := make([]snapshotItemDTO, 0, len(items))
	for _, it := range items {
		payload := json.RawMessage(`{}`)
		if json.Valid([]byte(it.PayloadJSON)) {
			payload = json.RawMessage(it.PayloadJSON)
		}
		outItems = append(outItems, snapshotItemDTO{
			EntityID: it.EntityID,
			Revision: it.Revision,
			Payload:  payload,
		})
	}

	var nextCursor any
	if nextAfterID != "" {
		nextCursor = nextAfterID
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"snapshot_revision": snapshotRev,
		"entity_type":       entityType,
		"next_after_id":     nextCursor,
		"has_more":          hasMore,
		"items":             outItems,
	})
}

func (h *AuthSyncHandler) handleListDevices(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	type deviceSummaryDTO struct {
		DeviceID   string  `json:"device_id"`
		DeviceName string  `json:"device_name"`
		Platform   string  `json:"platform"`
		LastSeenAt string  `json:"last_seen_at"`
		RevokedAt  *string `json:"revoked_at"`
		IsCurrent  bool    `json:"is_current"`
	}

	if h.pg != nil {
		devs, err := h.pg.ListDevices(r.Context(), claims.Sub)
		if err != nil {
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to list devices", nil)
			return
		}
		list := make([]deviceSummaryDTO, 0, len(devs))
		for _, d := range devs {
			var revokedStr *string
			if d.RevokedAt != nil {
				formatted := d.RevokedAt.UTC().Format(time.RFC3339)
				revokedStr = &formatted
			}
			list = append(list, deviceSummaryDTO{
				DeviceID:   d.DeviceID,
				DeviceName: d.DeviceName,
				Platform:   d.Platform,
				LastSeenAt: d.LastSeenAt.UTC().Format(time.RFC3339),
				RevokedAt:  revokedStr,
				IsCurrent:  d.DeviceID == claims.Dev,
			})
		}
		writeJSON(w, http.StatusOK, map[string]any{"devices": list})
		return
	}

	h.mu.Lock()
	devs := h.devicesByUser[claims.Sub]
	list := make([]deviceSummaryDTO, 0, len(devs))
	for _, d := range devs {
		var revokedStr *string
		if d.RevokedAt != nil {
			formatted := d.RevokedAt.UTC().Format(time.RFC3339)
			revokedStr = &formatted
		}
		list = append(list, deviceSummaryDTO{
			DeviceID:   d.DeviceID,
			DeviceName: d.DeviceName,
			Platform:   d.Platform,
			LastSeenAt: d.LastSeenAt.UTC().Format(time.RFC3339),
			RevokedAt:  revokedStr,
			IsCurrent:  d.DeviceID == claims.Dev,
		})
	}
	h.mu.Unlock()

	sort.Slice(list, func(i, j int) bool { return list[i].DeviceID < list[j].DeviceID })
	writeJSON(w, http.StatusOK, map[string]any{"devices": list})
}

func (h *AuthSyncHandler) handleRevokeDevice(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	targetID := strings.TrimSpace(r.PathValue("deviceId"))
	if targetID == "" {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "deviceId is required", nil)
		return
	}

	if h.pg != nil {
		if !isValidUUID(targetID) {
			writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "deviceId must be a valid UUID", nil)
			return
		}
		if err := h.pg.RevokeDevice(r.Context(), claims.Sub, targetID); err != nil {
			if errors.Is(err, pgstore.ErrDeviceNotFound) {
				writeAPIError(w, http.StatusNotFound, "NOT_FOUND", "device not found", nil)
				return
			}
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to revoke device", nil)
			return
		}
		w.WriteHeader(http.StatusNoContent)
		return
	}

	now := h.nowFn().UTC()
	h.mu.Lock()
	dev := h.devicesByUser[claims.Sub][targetID]
	if dev == nil {
		h.mu.Unlock()
		writeAPIError(w, http.StatusNotFound, "NOT_FOUND", "device not found", nil)
		return
	}
	if dev.RevokedAt == nil {
		t := now
		dev.RevokedAt = &t
	}
	h.mu.Unlock()

	h.syncEngine.RevokeDevice(claims.Sub, targetID)
	h.refreshStore.RevokeDevice(claims.Sub, targetID)
	w.WriteHeader(http.StatusNoContent)
}

func (h *AuthSyncHandler) handleGetPreferences(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	if h.pg != nil {
		prefs, err := h.pg.GetPreferences(r.Context(), claims.Sub)
		if err != nil {
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to load preferences", nil)
			return
		}
		writeJSON(w, http.StatusOK, prefs)
		return
	}

	h.mu.Lock()
	prefs, exists := h.prefsByUser[claims.Sub]
	if !exists {
		prefs = defaultAccountPreferences()
	}
	h.mu.Unlock()
	writeJSON(w, http.StatusOK, prefs)
}

func (h *AuthSyncHandler) handlePatchPreferences(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	var patch pgstore.AccountPreferencesPatch
	if err := decodeJSONBody(r, &patch); err != nil {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid preferences payload", nil)
		return
	}
	if patch.PreferredRestoreFormat != nil {
		v := *patch.PreferredRestoreFormat
		if v != "unicode" && v != "pdf" && v != "both" {
			writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "preferred_restore_format must be unicode, pdf, or both", nil)
			return
		}
	}

	if h.pg != nil {
		prefs, err := h.pg.PatchPreferences(r.Context(), claims.Sub, patch)
		if err != nil {
			if errors.Is(err, pgstore.ErrInvalidInput) {
				writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "invalid preferences payload", nil)
				return
			}
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to update preferences", nil)
			return
		}
		writeJSON(w, http.StatusOK, prefs)
		return
	}

	h.mu.Lock()
	cur, exists := h.prefsByUser[claims.Sub]
	if !exists {
		cur = defaultAccountPreferences()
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
		cur.PreferredRestoreFormat = *patch.PreferredRestoreFormat
	}
	h.prefsByUser[claims.Sub] = cur
	h.mu.Unlock()

	writeJSON(w, http.StatusOK, cur)
}

func (h *AuthSyncHandler) buildAccountExportJSON(ctx context.Context, userID string) ([]byte, error) {
	now := h.nowFn().UTC()
	bundle := map[string]any{
		"schema_version": "export-v1",
		"user_id":        userID,
		"exported_at":    now.Format(time.RFC3339),
	}
	if h.pg != nil {
		prefs, _ := h.pg.GetPreferences(ctx, userID)
		devices, _ := h.pg.ListDevices(ctx, userID)
		bundle["preferences"] = prefs
		bundle["devices"] = devices
	} else {
		h.mu.Lock()
		prefs, hasPrefs := h.prefsByUser[userID]
		if !hasPrefs {
			prefs = defaultAccountPreferences()
		}
		devices := make([]deviceRecord, 0, len(h.devicesByUser[userID]))
		for _, d := range h.devicesByUser[userID] {
			devices = append(devices, *d)
		}
		h.mu.Unlock()
		bundle["preferences"] = prefs
		bundle["devices"] = devices
	}
	return json.MarshalIndent(bundle, "", "  ")
}

func (h *AuthSyncHandler) handleCreateExport(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	expiresAt := h.nowFn().UTC().Add(24 * time.Hour)
	payload, err := h.buildAccountExportJSON(r.Context(), claims.Sub)
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to generate export", nil)
		return
	}

	if h.pg != nil {
		exp, err := h.pg.CreateExport(r.Context(), claims.Sub)
		if err != nil {
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to create export", nil)
			return
		}
		downloadURL := "/api/v1/account/export/" + exp.ExportID + "/download"
		if ready, merr := h.pg.MarkExportReady(r.Context(), claims.Sub, exp.ExportID, downloadURL, expiresAt); merr == nil {
			exp = ready
		}
		h.mu.Lock()
		if h.exportBytesByUser[claims.Sub] == nil {
			h.exportBytesByUser[claims.Sub] = make(map[string][]byte)
		}
		h.exportBytesByUser[claims.Sub][exp.ExportID] = payload
		h.mu.Unlock()
		writeJSON(w, http.StatusAccepted, exp)
		return
	}

	exportID, err := generateRandomID()
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to create export", nil)
		return
	}
	downloadURL := "/api/v1/account/export/" + exportID + "/download"
	exp := pgstore.AccountExport{
		ExportID:    exportID,
		Status:      "ready",
		DownloadURL: &downloadURL,
		ExpiresAt:   &expiresAt,
	}
	h.mu.Lock()
	if h.exportsByUser[claims.Sub] == nil {
		h.exportsByUser[claims.Sub] = make(map[string]pgstore.AccountExport)
	}
	if h.exportBytesByUser[claims.Sub] == nil {
		h.exportBytesByUser[claims.Sub] = make(map[string][]byte)
	}
	h.exportsByUser[claims.Sub][exportID] = exp
	h.exportBytesByUser[claims.Sub][exportID] = payload
	h.mu.Unlock()

	writeJSON(w, http.StatusAccepted, exp)
}

func (h *AuthSyncHandler) handleGetExport(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	exportID := strings.TrimSpace(r.PathValue("exportId"))
	if exportID == "" {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "exportId is required", nil)
		return
	}

	if h.pg != nil {
		if !isValidUUID(exportID) {
			writeAPIError(w, http.StatusNotFound, "NOT_FOUND", "export not found", nil)
			return
		}
		exp, err := h.pg.GetExport(r.Context(), claims.Sub, exportID)
		if err != nil {
			if errors.Is(err, pgstore.ErrExportNotFound) {
				writeAPIError(w, http.StatusNotFound, "NOT_FOUND", "export not found", nil)
				return
			}
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to load export", nil)
			return
		}
		writeJSON(w, http.StatusOK, exp)
		return
	}

	h.mu.Lock()
	exp, exists := h.exportsByUser[claims.Sub][exportID]
	h.mu.Unlock()
	if !exists {
		writeAPIError(w, http.StatusNotFound, "NOT_FOUND", "export not found", nil)
		return
	}
	writeJSON(w, http.StatusOK, exp)
}

func (h *AuthSyncHandler) handleDownloadExport(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	exportID := strings.TrimSpace(r.PathValue("exportId"))
	if exportID == "" {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "exportId is required", nil)
		return
	}
	h.mu.Lock()
	exp, hasMeta := h.exportsByUser[claims.Sub][exportID]
	payload, hasBytes := h.exportBytesByUser[claims.Sub][exportID]
	h.mu.Unlock()

	if !hasBytes {
		writeAPIError(w, http.StatusNotFound, "NOT_FOUND", "export bundle not found", nil)
		return
	}
	if hasMeta && exp.ExpiresAt != nil && h.nowFn().UTC().After(*exp.ExpiresAt) {
		writeAPIError(w, http.StatusGone, "EXPORT_EXPIRED", "export link has expired", nil)
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Content-Disposition", fmt.Sprintf(`attachment; filename="maktaba-export-%s.json"`, exportID))
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(payload)
}

func (h *AuthSyncHandler) handleDeleteAccount(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}

	// ADR-001 v1.3 / OpenAPI 3.1: account deletion requires recent re-auth (<= 5 min).
	now := h.nowFn().UTC()
	issuedAt := time.Unix(claims.Iat, 0).UTC()
	if now.Sub(issuedAt) > reauthMaxAge {
		writeAPIError(w, http.StatusForbidden, "REAUTH_REQUIRED", "recent re-authentication required before deleting account", nil)
		return
	}

	if h.pg != nil {
		if err := h.pg.DeleteAccount(r.Context(), claims.Sub); err != nil {
			writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to delete account", nil)
			return
		}
		h.mu.Lock()
		delete(h.exportBytesByUser, claims.Sub)
		h.mu.Unlock()
	} else {
		if h.tombstones != nil {
			if err := h.tombstones.Record(claims.Sub, now); err != nil {
				writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to persist deletion tombstone", nil)
				return
			}
		}
		h.mu.Lock()
		h.deletedUsers[claims.Sub] = true
		delete(h.devicesByUser, claims.Sub)
		delete(h.prefsByUser, claims.Sub)
		delete(h.exportsByUser, claims.Sub)
		delete(h.exportBytesByUser, claims.Sub)
		h.mu.Unlock()
		if claims.Fam != "" {
			h.refreshStore.RevokeFamily(claims.Fam)
		}
	}

	h.clearWebAuthCookies(w)
	w.WriteHeader(http.StatusNoContent)
}
