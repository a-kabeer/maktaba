package main

import (
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"maktabatulkabeer.example.org/api/internal/auth"
	"maktabatulkabeer.example.org/api/internal/config"
	syncengine "maktabatulkabeer.example.org/api/internal/sync"
)

const (
	accessTokenTTL     = 15 * time.Minute
	refreshTokenTTL    = 30 * 24 * time.Hour
	sessionCookieName  = "mk_session"
	refreshCookieName  = "mk_refresh"
	maxJSONBodyBytes   = 1 << 20 // 1 MiB
	defaultPullLimit   = 200
	maxPullLimit       = 500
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

// AuthSyncHandler wires `internal/auth` and `internal/sync` to the OpenAPI 3.1 HTTP contract (`TB-1`).
type AuthSyncHandler struct {
	otpService    *auth.OTPService
	refreshStore  *auth.RefreshTokenStore
	syncEngine    *syncengine.Engine
	jwtPrivateKey ed25519.PrivateKey
	jwtPublicKey  ed25519.PublicKey
	jwtKeyID      string
	secureCookies bool
	nowFn         func() time.Time

	// OTPSender delivers the 6-digit code out-of-band (SMTP in production, test hook in unit tests).
	// Codes are never written to logs or HTTP responses.
	OTPSender func(email, code string) error

	mu                 sync.Mutex
	activeChallengeByE map[string]string
	userIDByEmail      map[string]string
	devicesByUser      map[string]map[string]*deviceRecord
}

func NewAuthSyncHandler(cfg config.Config) *AuthSyncHandler {
	return NewAuthSyncHandlerWithClock(cfg, time.Now)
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
	return &AuthSyncHandler{
		otpService:         auth.NewOTPService(pepper, nowFn),
		refreshStore:       auth.NewRefreshTokenStore(nowFn),
		syncEngine:         syncengine.NewEngine(nowFn),
		jwtPrivateKey:      priv,
		jwtPublicKey:       pub,
		jwtKeyID:           kid,
		secureCookies:      cfg.Env == "production",
		nowFn:              nowFn,
		OTPSender:          func(string, string) error { return nil },
		activeChallengeByE: make(map[string]string),
		userIDByEmail:      make(map[string]string),
		devicesByUser:      make(map[string]map[string]*deviceRecord),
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

func (h *AuthSyncHandler) verifyAccessJWT(token string) (accessTokenClaims, string, error) {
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
	if h.nowFn().UTC().Unix() >= claims.Exp {
		return accessTokenClaims{}, "TOKEN_EXPIRED", errors.New("access token expired")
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
	claims, errCode, err := h.verifyAccessJWT(rawToken)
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
	if email == "" || !strings.Contains(email, "@") || strings.ContainsAny(email, " \t\r\n") {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "valid email is required", nil)
		return
	}
	if body.Locale != "" && body.Locale != "ur" && body.Locale != "ar" && body.Locale != "en" {
		writeAPIError(w, http.StatusBadRequest, "BAD_REQUEST", "unsupported locale", nil)
		return
	}

	challengeID, err := generateRandomID()
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to create challenge", nil)
		return
	}
	code, err := generateSixDigitOTP()
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to generate code", nil)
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

	if h.OTPSender != nil {
		if err := h.OTPSender(email, code); err != nil {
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
	userID, ok := h.userIDByEmail[email]
	if !ok {
		userID = deterministicUserID(email)
		h.userIDByEmail[email] = userID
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

	familyID, err := generateRandomID()
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to create session", nil)
		return
	}
	refreshToken, err := h.refreshStore.Issue(userID, deviceID, familyID, refreshTokenTTL)
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to issue refresh token", nil)
		return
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

	nextRefresh, userID, deviceID, familyID, err := h.refreshStore.Rotate(presented, refreshTokenTTL)
	if err != nil {
		writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "refresh token invalid or revoked", nil)
		return
	}
	if body.DeviceID != "" && body.DeviceID != deviceID {
		h.refreshStore.RevokeFamily(familyID)
		writeAPIError(w, http.StatusUnauthorized, "UNAUTHORIZED", "device mismatch", nil)
		return
	}
	if h.syncEngine.IsDeviceRevoked(userID, deviceID) {
		h.refreshStore.RevokeDevice(userID, deviceID)
		writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
		return
	}

	accessToken, err := h.issueAccessJWT(userID, deviceID, familyID)
	if err != nil {
		writeAPIError(w, http.StatusInternalServerError, "INTERNAL_ERROR", "failed to issue access token", nil)
		return
	}

	isWeb := fromCookie
	h.mu.Lock()
	if dev := h.devicesByUser[userID][deviceID]; dev != nil {
		dev.LastSeenAt = h.nowFn().UTC()
		if dev.Platform == "web" {
			isWeb = true
		}
	}
	h.mu.Unlock()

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
		h.refreshStore.RevokeFamily(claims.Fam)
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

	pushRes, err := h.syncEngine.Push(claims.Sub, claims.Dev, batch)
	if err != nil {
		if errors.Is(err, syncengine.ErrDeviceRevoked) {
			writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
			return
		}
		if errors.Is(err, syncengine.ErrResyncRequired) {
			writeAPIError(w, http.StatusGone, "RESYNC_REQUIRED", "full snapshot resync required", map[string]any{
				"min_available_revision": h.syncEngine.MinAvailableRevision(claims.Sub),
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

	records, currentRev, err := h.syncEngine.Pull(claims.Sub, claims.Dev, sinceRev, limit+1)
	if err != nil {
		if errors.Is(err, syncengine.ErrDeviceRevoked) {
			writeAPIError(w, http.StatusUnauthorized, "DEVICE_REVOKED", "device has been revoked", nil)
			return
		}
		if errors.Is(err, syncengine.ErrResyncRequired) {
			writeAPIError(w, http.StatusGone, "RESYNC_REQUIRED", "cursor is behind min_available_revision", map[string]any{
				"min_available_revision": currentRev,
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
		"min_available_revision": h.syncEngine.MinAvailableRevision(claims.Sub),
		"has_more":               hasMore,
		"changes":                changes,
	})
}

func (h *AuthSyncHandler) handleSnapshotInit(w http.ResponseWriter, r *http.Request) {
	claims, ok := h.authenticate(w, r)
	if !ok {
		return
	}
	rev, err := h.syncEngine.CurrentRevision(claims.Sub, claims.Dev)
	if err != nil {
		if errors.Is(err, syncengine.ErrDeviceRevoked) {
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

	items, nextAfterID, hasMore, err := h.syncEngine.SnapshotPage(claims.Sub, claims.Dev, snapshotRev, entityType, afterID, limit)
	if err != nil {
		if errors.Is(err, syncengine.ErrDeviceRevoked) {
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
