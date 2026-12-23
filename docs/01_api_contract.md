# API Contract (`services/api`)

> **Sole Endpoint & Schema Authority:** **[openapi.yaml](openapi.yaml)** (OpenAPI 3.1, 25 paths), **[`schemas/json/`](../schemas/json/)**, and **[`schemas/postgres/001_initial.sql`](../schemas/postgres/001_initial.sql)**. Do not duplicate payload schemas in this file — keep this document strictly as the operational overview.

- **Local Base URL:** `http://localhost:8082` (avoids port `8080` collision with `SchoolOS.Local.Api`).
- **CORS:** `CORS_ALLOWED_ORIGINS` is a comma-separated exact-origin allow-list. Development may omit it for a non-credentialed wildcard; production should set explicit origins. Exact origins support credentialed browser requests. Preflight allows the contract's read/write verbs and the `Authorization` header; unlisted origins are rejected.
- **Immutable Book Artifact Convention:** Object keys follow `books/{book_id}/{edition_id}/v{version}/{book.db.zst|book.pdf}` in storage and are served via `GET /books/{objectKey}` where `{objectKey}` is the relative path `{book_id}/{edition_id}/v{version}/{filename}` (never double-prefixed with `books/books/`).

## 1. Endpoint Groups (`docs/openapi.yaml` — 25 Paths)

| Group | Paths | Auth | Notes |
| :--- | :--- | :---: | :--- |
| **Health, Catalog & Web Reader** | `GET /health`, `GET /api/v1/catalog`, `GET /api/v1/catalog/manifest`, `GET /api/v1/books/{bookId}/{editionId}`, `GET /api/v1/books/{bookId}/{editionId}/passages`, `GET /books/{objectKey}` | Public | Manifest returns `CatalogManifestEnvelope` (RFC 8785 JCS + Ed25519); artifacts support `Range` + `If-Range` strong `ETag`. |
| **Auth** | `POST /api/v1/auth/otp/request`, `/otp/verify`, `/token/refresh`, `/logout`, plus `v1.1` `/oauth/google`, `/oauth/apple` | Public / Bearer or Cookie | Mobile/Desktop use OS Keystore/Keychain; Web uses Go-managed `HttpOnly; Secure; SameSite=Lax` cookies. |
| **Sync & Snapshot** | `POST /api/v1/sync/push`, `GET /api/v1/sync/pull`, `POST /api/v1/sync/snapshot/init`, `GET /api/v1/sync/snapshot/page` | Bearer or Cookie | Composite-PK entities (`library_item`, `reading_progress`, `ignored_book`) use canonical `{book_id}::{edition_id}` (`cursor_key`) for `entity_id` and `after_id`. |
| **Account, Devices & Privacy** | `GET`/`PATCH /api/v1/account/preferences`, `GET /api/v1/account/devices`, `POST /api/v1/account/devices/{deviceId}/revoke`, `POST /api/v1/account/devices/download-history` (`v1.1`), `POST /api/v1/account/export`, `GET /api/v1/account/export/{exportId}`, `DELETE /api/v1/account` | Bearer or Cookie | Deletion requires ≤5 min re-auth (`403 REAUTH_REQUIRED`). |
| **Web Search & Dictionary** | `GET /api/v1/search`, `GET /api/v1/dictionary` (`v1.1`) | Public | Go `net/http` invokes Rust Tantivy (`crates/tantivy-index`); zero separate Axum HTTP server. |

## 2. Implemented Backend Package Contracts
- **OTP Auth (`internal/auth`):** Keyed `HMAC-SHA256(SERVER_OTP_PEPPER)`, single-use challenges, 60s resend cooldown, 5-attempt lockout, rate limits (`3/15m`, `10/24h`).
- **Tokens (`internal/auth`):** 10–15 min Ed25519 access JWTs + 256-bit CSPRNG opaque refresh tokens (SHA-256 hash stored) with atomic rotation and `family_id` replay revocation.
- **Sync (`internal/sync`):** Gapless per-user revisions (`FOR UPDATE` on `user_sync_state`), idempotent `change_id`, non-destructive `REVISION_MISMATCH` conflict copies, `PARENT_DELETED` guard, tombstones, `410 RESYNC_REQUIRED`, `401 DEVICE_REVOKED` on revoked devices, and `401 ACCOUNT_DELETED` (via indefinite keyed HMAC `user_id` & opaque refresh-token tombstones) on deleted accounts.

## 3. Error Handling Rule
- All API errors conform to `ErrorResponse` (`{ code, message, details? }`) in `docs/openapi.yaml`.
- Never leak stack traces, internal SQL errors, or secret values in HTTP responses.
- Client apps must translate HTTP errors into plain, user-friendly Urdu messages (e.g., `فہرست لوڈ نہ ہو سکی۔`).
