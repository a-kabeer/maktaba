package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"maktabatulkabeer.example.org/api/internal/config"
)

func newTestAuthSyncMux(t *testing.T, clock *time.Time) (*AuthSyncHandler, *http.ServeMux, *string) {
	t.Helper()
	cfg := config.Config{
		Env:              "development",
		ServerOTPPepper:  "unit-test-otp-pepper",
		JWTPrivateKeyB64: "unit-test-ed25519-seed-material",
		JWTKeyID:         "jwt-test-1",
	}
	h := NewAuthSyncHandlerWithClock(cfg, func() time.Time { return *clock })
	var capturedOTP string
	h.OTPSender = func(_, code string) error {
		capturedOTP = code
		return nil
	}
	mux := http.NewServeMux()
	h.RegisterRoutes(mux)
	return h, mux, &capturedOTP
}

func doJSONRequest(t *testing.T, mux http.Handler, method, target string, body any, bearer string, cookies []*http.Cookie) *httptest.ResponseRecorder {
	t.Helper()
	var reader *bytes.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		reader = bytes.NewReader(raw)
	} else {
		reader = bytes.NewReader(nil)
	}
	req := httptest.NewRequest(method, target, reader)
	req.Header.Set("Content-Type", "application/json")
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	for _, c := range cookies {
		req.AddCookie(c)
	}
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func loginTestDevice(t *testing.T, mux http.Handler, capturedOTP *string, email, deviceID, deviceName, platform string) (accessToken, refreshToken, userID string, cookies []*http.Cookie) {
	t.Helper()
	reqRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/otp/request", map[string]any{
		"email":  email,
		"locale": "ur",
	}, "", nil)
	if reqRes.Code != http.StatusAccepted {
		t.Fatalf("otp request status = %d, want 202 (body=%s)", reqRes.Code, reqRes.Body.String())
	}
	if len(*capturedOTP) != 6 {
		t.Fatalf("captured OTP = %q, want 6 digits", *capturedOTP)
	}

	verRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/otp/verify", map[string]any{
		"email":       email,
		"code":        *capturedOTP,
		"device_id":   deviceID,
		"device_name": deviceName,
		"platform":    platform,
	}, "", nil)
	if verRes.Code != http.StatusOK {
		t.Fatalf("otp verify status = %d, want 200 (body=%s)", verRes.Code, verRes.Body.String())
	}
	var payload struct {
		AccessToken      string `json:"access_token"`
		RefreshToken     string `json:"refresh_token"`
		ExpiresInSeconds int    `json:"expires_in_seconds"`
		UserID           string `json:"user_id"`
		DeviceID         string `json:"device_id"`
	}
	if err := json.Unmarshal(verRes.Body.Bytes(), &payload); err != nil {
		t.Fatal(err)
	}
	if payload.AccessToken == "" || payload.UserID == "" || payload.DeviceID != deviceID {
		t.Fatalf("unexpected verify payload: %+v", payload)
	}
	if payload.ExpiresInSeconds < 600 || payload.ExpiresInSeconds > 900 {
		t.Fatalf("expires_in_seconds = %d, want 600..900", payload.ExpiresInSeconds)
	}
	return payload.AccessToken, payload.RefreshToken, payload.UserID, verRes.Result().Cookies()
}

func TestAuthOTPRefreshReplayAndLogout(t *testing.T) {
	now := time.Date(2026, 12, 24, 5, 0, 0, 0, time.UTC)
	_, mux, otp := newTestAuthSyncMux(t, &now)

	// 1. Mobile OTP login + immediate resend hits 429 cooldown
	access1, refresh1, _, _ := loginTestDevice(t, mux, otp, "reader@example.org", "dev-1", "Pixel 9", "android")
	if refresh1 == "" {
		t.Fatal("expected refresh_token in response for android platform")
	}

	cooldownRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/otp/request", map[string]any{
		"email": "reader@example.org",
	}, "", nil)
	if cooldownRes.Code != http.StatusTooManyRequests {
		t.Fatalf("immediate resend status = %d, want 429", cooldownRes.Code)
	}

	// 2. Rotate refresh token
	rotRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/token/refresh", map[string]any{
		"refresh_token": refresh1,
		"device_id":     "dev-1",
	}, "", nil)
	if rotRes.Code != http.StatusOK {
		t.Fatalf("refresh rotate status = %d, want 200 (body=%s)", rotRes.Code, rotRes.Body.String())
	}
	var rotBody struct {
		AccessToken  string `json:"access_token"`
		RefreshToken string `json:"refresh_token"`
	}
	if err := json.Unmarshal(rotRes.Body.Bytes(), &rotBody); err != nil {
		t.Fatal(err)
	}
	if rotBody.RefreshToken == "" || rotBody.RefreshToken == refresh1 {
		t.Fatal("expected distinct rotated refresh token")
	}

	// 3. Replaying old refresh1 revokes entire family -> both refresh1 and refresh2 fail 401
	replayRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/token/refresh", map[string]any{
		"refresh_token": refresh1,
	}, "", nil)
	if replayRes.Code != http.StatusUnauthorized {
		t.Fatalf("replayed refresh status = %d, want 401", replayRes.Code)
	}
	afterReplayRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/token/refresh", map[string]any{
		"refresh_token": rotBody.RefreshToken,
	}, "", nil)
	if afterReplayRes.Code != http.StatusUnauthorized {
		t.Fatalf("family-revoked refresh status = %d, want 401", afterReplayRes.Code)
	}

	// 4. Logout returns 204
	logoutRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/logout", nil, access1, nil)
	if logoutRes.Code != http.StatusNoContent {
		t.Fatalf("logout status = %d, want 204", logoutRes.Code)
	}

	// 5. Web login sets HttpOnly cookies and works via cookie auth
	now = now.Add(2 * time.Minute)
	_, webRefreshBody, _, cookies := loginTestDevice(t, mux, otp, "reader@example.org", "dev-web", "Chrome", "web")
	if webRefreshBody != "" {
		t.Fatal("web platform must deliver refresh token via HttpOnly cookie, not JSON body")
	}
	if len(cookies) < 2 {
		t.Fatalf("expected mk_session and mk_refresh cookies, got %d", len(cookies))
	}
	devListRes := doJSONRequest(t, mux, http.MethodGet, "/api/v1/account/devices", nil, "", cookies)
	if devListRes.Code != http.StatusOK {
		t.Fatalf("cookie-authed devices status = %d, want 200", devListRes.Code)
	}
}

func TestSyncPushPullConflictSnapshotAnd410Resync(t *testing.T) {
	now := time.Date(2026, 12, 24, 6, 0, 0, 0, time.UTC)
	h, mux, otp := newTestAuthSyncMux(t, &now)

	access, _, userID, _ := loginTestDevice(t, mux, otp, "sync@example.org", "dev-a", "Desktop", "desktop")

	// 1. Push two entities (note + bookmark)
	pushRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/sync/push", map[string]any{
		"device_id": "dev-a",
		"changes": []map[string]any{
			{
				"change_id":         "chg-1",
				"entity_type":       "note",
				"entity_id":         "note-1",
				"operation":         "upsert",
				"base_revision":     0,
				"client_updated_at": now.Format(time.RFC3339),
				"payload":           map[string]any{"body_markdown": "اول نوٹ"},
			},
			{
				"change_id":         "chg-2",
				"entity_type":       "bookmark",
				"entity_id":         "bm-1",
				"operation":         "upsert",
				"base_revision":     0,
				"client_updated_at": now.Format(time.RFC3339),
				"payload":           map[string]any{"book_id": "sample-ur-002", "page": 12},
			},
		},
	}, access, nil)
	if pushRes.Code != http.StatusOK {
		t.Fatalf("push status = %d, want 200 (body=%s)", pushRes.Code, pushRes.Body.String())
	}
	var pushBody struct {
		CurrentRevision int64 `json:"current_revision"`
		Results         []struct {
			ChangeID       string `json:"change_id"`
			Status         string `json:"status"`
			ServerRevision int64  `json:"server_revision"`
		} `json:"results"`
	}
	if err := json.Unmarshal(pushRes.Body.Bytes(), &pushBody); err != nil {
		t.Fatal(err)
	}
	if pushBody.CurrentRevision != 2 || len(pushBody.Results) != 2 {
		t.Fatalf("unexpected push response: %+v", pushBody)
	}

	// 2. Stale base_revision on note returns revision_mismatch (non-destructive)
	conflictRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/sync/push", map[string]any{
		"device_id": "dev-a",
		"changes": []map[string]any{
			{
				"change_id":         "chg-3",
				"entity_type":       "note",
				"entity_id":         "note-1",
				"operation":         "upsert",
				"base_revision":     0,
				"client_updated_at": now.Format(time.RFC3339),
				"payload":           map[string]any{"body_markdown": "متصادم متن"},
			},
		},
	}, access, nil)
	if conflictRes.Code != http.StatusOK {
		t.Fatalf("conflict push status = %d, want 200", conflictRes.Code)
	}
	var conflictBody struct {
		Results []struct {
			Status         string          `json:"status"`
			ServerRevision int64           `json:"server_revision"`
			ServerEntity   json.RawMessage `json:"server_entity"`
		} `json:"results"`
	}
	if err := json.Unmarshal(conflictRes.Body.Bytes(), &conflictBody); err != nil {
		t.Fatal(err)
	}
	if len(conflictBody.Results) != 1 || conflictBody.Results[0].Status != "revision_mismatch" || conflictBody.Results[0].ServerRevision != 1 {
		t.Fatalf("expected revision_mismatch at rev 1, got %+v", conflictBody)
	}

	// 3. Pull with limit=1 paginates with has_more=true
	pullRes := doJSONRequest(t, mux, http.MethodGet, "/api/v1/sync/pull?since_revision=0&limit=1", nil, access, nil)
	if pullRes.Code != http.StatusOK {
		t.Fatalf("pull status = %d, want 200", pullRes.Code)
	}
	var pullBody struct {
		CurrentRevision int64             `json:"current_revision"`
		HasMore         bool              `json:"has_more"`
		Changes         []json.RawMessage `json:"changes"`
	}
	if err := json.Unmarshal(pullRes.Body.Bytes(), &pullBody); err != nil {
		t.Fatal(err)
	}
	if pullBody.CurrentRevision != 2 || !pullBody.HasMore || len(pullBody.Changes) != 1 {
		t.Fatalf("unexpected pull page: %+v", pullBody)
	}

	// 4. Prune triggers 410 RESYNC_REQUIRED -> client recovers via snapshot/init + snapshot/page
	h.syncEngine.PruneBefore(userID, 2)
	resyncRes := doJSONRequest(t, mux, http.MethodGet, "/api/v1/sync/pull?since_revision=1", nil, access, nil)
	if resyncRes.Code != http.StatusGone {
		t.Fatalf("stale pull status = %d, want 410", resyncRes.Code)
	}
	var resyncErr apiErrorResponse
	if err := json.Unmarshal(resyncRes.Body.Bytes(), &resyncErr); err != nil || resyncErr.Code != "RESYNC_REQUIRED" {
		t.Fatalf("expected RESYNC_REQUIRED error, got %+v", resyncErr)
	}

	initRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/sync/snapshot/init", nil, access, nil)
	if initRes.Code != http.StatusOK {
		t.Fatalf("snapshot init status = %d, want 200", initRes.Code)
	}
	pageRes := doJSONRequest(t, mux, http.MethodGet, "/api/v1/sync/snapshot/page?snapshot_revision=2&entity_type=note", nil, access, nil)
	if pageRes.Code != http.StatusOK {
		t.Fatalf("snapshot page status = %d, want 200 (body=%s)", pageRes.Code, pageRes.Body.String())
	}
	var pageBody struct {
		HasMore bool              `json:"has_more"`
		Items   []json.RawMessage `json:"items"`
	}
	if err := json.Unmarshal(pageRes.Body.Bytes(), &pageBody); err != nil {
		t.Fatal(err)
	}
	if pageBody.HasMore || len(pageBody.Items) != 1 {
		t.Fatalf("unexpected snapshot page: %+v", pageBody)
	}
}

func TestDeviceRevocationBlocksSyncAndRefresh(t *testing.T) {
	now := time.Date(2026, 12, 24, 7, 0, 0, 0, time.UTC)
	_, mux, otp := newTestAuthSyncMux(t, &now)

	accessA, _, _, _ := loginTestDevice(t, mux, otp, "devices@example.org", "dev-a", "Phone", "android")
	now = now.Add(2 * time.Minute)
	accessB, refreshB, _, _ := loginTestDevice(t, mux, otp, "devices@example.org", "dev-b", "Tablet", "ios")

	// Device A revokes Device B
	revRes := doJSONRequest(t, mux, http.MethodPost, "/api/v1/account/devices/dev-b/revoke", nil, accessA, nil)
	if revRes.Code != http.StatusNoContent {
		t.Fatalf("revoke status = %d, want 204 (body=%s)", revRes.Code, revRes.Body.String())
	}

	// Device B is immediately blocked on sync with 401 DEVICE_REVOKED
	blockedSync := doJSONRequest(t, mux, http.MethodGet, "/api/v1/sync/pull?since_revision=0", nil, accessB, nil)
	if blockedSync.Code != http.StatusUnauthorized {
		t.Fatalf("revoked device sync status = %d, want 401", blockedSync.Code)
	}
	var errResp apiErrorResponse
	if err := json.Unmarshal(blockedSync.Body.Bytes(), &errResp); err != nil || errResp.Code != "DEVICE_REVOKED" {
		t.Fatalf("expected DEVICE_REVOKED, got %+v", errResp)
	}

	// Device B's refresh token is also revoked
	blockedRefresh := doJSONRequest(t, mux, http.MethodPost, "/api/v1/auth/token/refresh", map[string]any{
		"refresh_token": refreshB,
	}, "", nil)
	if blockedRefresh.Code != http.StatusUnauthorized {
		t.Fatalf("revoked device refresh status = %d, want 401", blockedRefresh.Code)
	}
}

func TestAccountPreferencesExportAndDeletionReauth(t *testing.T) {
	now := time.Date(2026, 12, 24, 8, 0, 0, 0, time.UTC)
	_, mux, otp := newTestAuthSyncMux(t, &now)

	access, _, _, _ := loginTestDevice(t, mux, otp, "account@example.org", "dev-acct", "Desktop", "desktop")

	// 1. GET & PATCH preferences
	getPrefs := doJSONRequest(t, mux, http.MethodGet, "/api/v1/account/preferences", nil, access, nil)
	if getPrefs.Code != http.StatusOK {
		t.Fatalf("get prefs status = %d, want 200", getPrefs.Code)
	}
	patchPrefs := doJSONRequest(t, mux, http.MethodPatch, "/api/v1/account/preferences", map[string]any{
		"sync_history_enabled":     false,
		"preferred_restore_format": "both",
	}, access, nil)
	if patchPrefs.Code != http.StatusOK {
		t.Fatalf("patch prefs status = %d, want 200 (body=%s)", patchPrefs.Code, patchPrefs.Body.String())
	}
	var prefsBody struct {
		SyncHistoryEnabled     bool   `json:"sync_history_enabled"`
		PreferredRestoreFormat string `json:"preferred_restore_format"`
	}
	if err := json.Unmarshal(patchPrefs.Body.Bytes(), &prefsBody); err != nil {
		t.Fatal(err)
	}
	if prefsBody.SyncHistoryEnabled || prefsBody.PreferredRestoreFormat != "both" {
		t.Fatalf("unexpected patched prefs: %+v", prefsBody)
	}

	// Invalid preferred_restore_format returns 400
	badPrefs := doJSONRequest(t, mux, http.MethodPatch, "/api/v1/account/preferences", map[string]any{
		"preferred_restore_format": "invalid",
	}, access, nil)
	if badPrefs.Code != http.StatusBadRequest {
		t.Fatalf("bad prefs status = %d, want 400", badPrefs.Code)
	}

	// 2. POST, GET, and download export bundle
	expCreate := doJSONRequest(t, mux, http.MethodPost, "/api/v1/account/export", nil, access, nil)
	if expCreate.Code != http.StatusAccepted {
		t.Fatalf("create export status = %d, want 202 (body=%s)", expCreate.Code, expCreate.Body.String())
	}
	var expBody struct {
		ExportID    string  `json:"export_id"`
		Status      string  `json:"status"`
		DownloadURL *string `json:"download_url"`
	}
	if err := json.Unmarshal(expCreate.Body.Bytes(), &expBody); err != nil {
		t.Fatal(err)
	}
	if expBody.ExportID == "" || expBody.Status != "ready" || expBody.DownloadURL == nil {
		t.Fatalf("unexpected export body: %+v", expBody)
	}
	expGet := doJSONRequest(t, mux, http.MethodGet, "/api/v1/account/export/"+expBody.ExportID, nil, access, nil)
	if expGet.Code != http.StatusOK {
		t.Fatalf("get export status = %d, want 200", expGet.Code)
	}
	expDownload := doJSONRequest(t, mux, http.MethodGet, *expBody.DownloadURL, nil, access, nil)
	if expDownload.Code != http.StatusOK {
		t.Fatalf("download export status = %d, want 200 (body=%s)", expDownload.Code, expDownload.Body.String())
	}
	if !strings.Contains(expDownload.Body.String(), `"schema_version": "export-v1"`) {
		t.Fatalf("unexpected export download payload: %s", expDownload.Body.String())
	}

	// 3. DELETE /api/v1/account after >5m requires re-auth (403 REAUTH_REQUIRED)
	now = now.Add(6 * time.Minute)
	staleDel := doJSONRequest(t, mux, http.MethodDelete, "/api/v1/account", nil, access, nil)
	if staleDel.Code != http.StatusForbidden {
		t.Fatalf("stale delete status = %d, want 403", staleDel.Code)
	}
	var delErr apiErrorResponse
	if err := json.Unmarshal(staleDel.Body.Bytes(), &delErr); err != nil || delErr.Code != "REAUTH_REQUIRED" {
		t.Fatalf("expected REAUTH_REQUIRED, got %+v", delErr)
	}

	// 4. Fresh re-auth allows DELETE /api/v1/account -> 204, then token fails with 401 ACCOUNT_DELETED
	freshAccess, _, _, _ := loginTestDevice(t, mux, otp, "account@example.org", "dev-acct", "Desktop", "desktop")
	delOK := doJSONRequest(t, mux, http.MethodDelete, "/api/v1/account", nil, freshAccess, nil)
	if delOK.Code != http.StatusNoContent {
		t.Fatalf("fresh delete status = %d, want 204 (body=%s)", delOK.Code, delOK.Body.String())
	}
	afterDel := doJSONRequest(t, mux, http.MethodGet, "/api/v1/account/preferences", nil, freshAccess, nil)
	if afterDel.Code != http.StatusUnauthorized {
		t.Fatalf("post-delete status = %d, want 401", afterDel.Code)
	}
	var deletedErr apiErrorResponse
	if err := json.Unmarshal(afterDel.Body.Bytes(), &deletedErr); err != nil || deletedErr.Code != "ACCOUNT_DELETED" {
		t.Fatalf("expected ACCOUNT_DELETED, got %+v", deletedErr)
	}

	// 5. Expired access token for deleted account still returns 401 ACCOUNT_DELETED (not TOKEN_EXPIRED).
	now = now.Add(2 * time.Hour)
	expiredAfterDel := doJSONRequest(t, mux, http.MethodGet, "/api/v1/account/preferences", nil, freshAccess, nil)
	if expiredAfterDel.Code != http.StatusUnauthorized {
		t.Fatalf("expired post-delete status = %d, want 401", expiredAfterDel.Code)
	}
	var expiredDeletedErr apiErrorResponse
	if err := json.Unmarshal(expiredAfterDel.Body.Bytes(), &expiredDeletedErr); err != nil || expiredDeletedErr.Code != "ACCOUNT_DELETED" {
		t.Fatalf("expected ACCOUNT_DELETED on expired JWT, got %+v", expiredDeletedErr)
	}
}
