# `docs/04_security_auth_crypto.md` — Security, Auth & Cryptographic Contracts (Rev 1.3)

**Scope:** Passwordless Email OTP, Google/Apple OAuth JWT validation, rotating refresh tokens, RFC 8785 + Ed25519 manifest signing, multi-account `db_identity` isolation, privacy toggles, and account deletion DR scrubbing for `com.maktabatulkabeer.app`.

---

## 1. Passwordless Email + 6-Digit OTP (`P1-2`, `T-022`)
- **Storage:** Never store plaintext OTPs or unsalted hashes. Compute:
  `code_hmac = HMAC-SHA256(SERVER_OTP_PEPPER, canonical_email || ":" || challenge_id || ":" || six_digit_code)`
  Compare using constant-time `hmac.Equal`.
- **Atomic One-Time Consumption:**
  1. Single PostgreSQL transaction increments `attempts = attempts + 1` where `id = $1 AND consumed_at IS NULL AND invalidated_at IS NULL AND expires_at > NOW() AND attempts < 5`.
  2. If `code_hmac` matches, execute `UPDATE email_otp_challenges SET consumed_at = NOW() WHERE id = $1 AND consumed_at IS NULL RETURNING id`. If 0 rows returned, reject with `401 OTP_ALREADY_USED`.
- **Rate Limits:** 10-min TTL, max 5 attempts, 60s resend cooldown (new send sets `invalidated_at = NOW()` on prior unconsumed challenges), max 3 sends / 15 min, max 10 sends / 24h + Caddy/Go IP rate limits.

---

## 2. Google & Apple Server-Side JWT Validation (`P1-3`)
- **No Embedded WebViews:** Use Android Credential Manager, iOS `ASWebAuthenticationSession`/`AuthenticationServices`, Desktop loopback PKCE, and Web `HttpOnly; Secure; SameSite=Lax` cookies.
- **Validation Checklist:**
  1. Fetch/cache official Google (`https://www.googleapis.com/oauth2/v3/certs`) and Apple (`https://appleid.apple.com/auth/keys`) JWKS; allow `RS256` **only** (reject `none`, `HS*`).
  2. Verify `iss`, `aud` (matching `com.maktabatulkabeer.app` / platform client IDs), `exp > now - 60s`, `iat <= now + 60s`, and single-use `nonce`.
  3. Key identity strictly on `(provider, sub)`. Auto-link by email **only** if `email_verified = true` on both sides. Persist Apple `display_name` on first authorization.

---

## 3. Session & Refresh-Token Rotation
- **Access Token:** 10–15 min Ed25519 JWT (`sub`, `did`, `kid`, `iat`, `exp`).
- **Refresh Token:** 256-bit CSPRNG opaque token stored as `token_sha256` with `family_id`. Atomic rotation (`WHERE rotated_at IS NULL AND revoked_at IS NULL`); presenting a rotated token revokes the entire `family_id` and forces re-auth.
- **OS Keystore:** Android Keystore (AES-GCM / EncryptedSharedPreferences), iOS Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), macOS Keychain / Windows DPAPI.

---

## 4. RFC 8785 (JCS) + Ed25519 Manifest Signing (`P1-7`, `T-005`, `T-008`)
- Canonicalize `catalog-v{N}.json` strictly per **RFC 8785 (JCS)** before hashing (`payload_sha256`) and signing with Ed25519.
- Clients bundle active + rotation `kid` public keys + root-signed `revoked_key_ids` check.
- Reject online manifest updates where `now > expires_at` or `manifest_version < highest_verified_manifest_version` (anti-rollback). Installed local books remain readable offline indefinitely.

---

## 5. Multi-Account Isolation, Privacy & DR Deletion (`P0-5`, `P1-10`, `P1-11`)
- **`db_identity` Guard:** Every `user_data_*.db` open verifies `(db_kind, owner_user_id)` matches `SessionContext`; mismatch panics/refuses open.
- **Safe Sign-Out:** Checks `sync_outbox`; if unsynced items remain offline, blocks silent sign-out and preserves `user_data_{A}.db` locally while keeping `books/` untouched.
- **Privacy Toggles:** Turning off sync marks pending outbox items `paused_by_privacy` without deleting local or cloud data unless explicitly purged.
- **Account Deletion:** 5-min re-auth gate → immediate token/device revocation → 24h live purge SLA → 30-day rolling R2 backup expiry disclosure → append `HMAC-SHA256(BACKUP_TOMBSTONE_PEPPER, user_id)` to non-PII `deleted_user_ids` ledger for mandatory post-restore DR scrubbing.
