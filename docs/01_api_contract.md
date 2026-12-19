# API Contract (`services/api`)

> **Formal Specification:** See **[openapi.yaml](openapi.yaml)** (OpenAPI 3.1) and **[`schemas/json/`](../schemas/json/)** for full Auth, Sync (`REVISION_MISMATCH`, `PARENT_DELETED`, `410 RESYNC_REQUIRED`), Account/Devices, Catalog, and Web Search schemas.

Local base URL: `http://localhost:8082` (avoids port `8080` collision with `SchoolOS.Local.Api`).
CORS: Development mode allows cross-origin requests from local Desktop (`:1420`) and Web (`:3000`) dev servers.

## 1. Endpoints

| Method | Path | Auth | Description |
| :--- | :--- | :---: | :--- |
| `GET` | `/health` | Public | Returns service and PostgreSQL connectivity status |
| `GET` | `/api/v1/catalog` | Public | Returns current catalog book list from `manifests/catalog-v1.json` |
| `GET` | `/api/v1/catalog/manifest` | Public | Returns `{ manifest, signature }` for Ed25519 verification |
| `GET` | `/books/{key}` | Public | Serves immutable book artifacts (e.g., `books/<book_id>/v1/book.db.zst`) |

## 2. Example Responses

### `GET /health`
```json
{
  "status": "ok",
  "database": "connected"
}
```

### `GET /api/v1/catalog`
```json
{
  "schema_version": 1,
  "books": [
    {
      "book_id": "sample-ar-001",
      "edition_id": "ed-1",
      "book_format": "unicode",
      "is_print_verified": false,
      "version": 1,
      "language": "ar",
      "rights_status": "public_domain",
      "db_artifact": {
        "object_key": "books/sample-ar-001/v1/book.db.zst",
        "compressed_bytes": 1048576,
        "uncompressed_bytes": 4194304,
        "zst_sha256": "<64-char-hex>",
        "db_sha256": "<64-char-hex>"
      }
    }
  ]
}
```

## 3. Sync & Auth Contract (Implemented Packages)
- **OTP Auth (`internal/auth`):** Keyed `HMAC-SHA256(SERVER_OTP_PEPPER)`, single-use challenges, 60s resend cooldown, 5-attempt lockout, rate limits (`3/15m`, `10/24h`).
- **Tokens (`internal/auth`):** 256-bit CSPRNG opaque refresh tokens (SHA-256 hash stored) with atomic rotation and `family_id` replay revocation.
- **Sync (`internal/sync`):** Gapless per-user revisions (`FOR UPDATE` on `user_sync_state`), idempotent `change_id`, non-destructive `REVISION_MISMATCH` conflict copies, tombstones, `410 RESYNC_REQUIRED`, `401 DEVICE_REVOKED` on revoked devices, and `401 ACCOUNT_DELETED` (via indefinite keyed HMAC `user_id` & opaque refresh-token tombstones) on deleted accounts.

## 4. Error Handling Rule
- Never leak stack traces, internal SQL errors, or secret values in HTTP responses.
- Client apps must translate HTTP errors into plain, user-friendly Urdu messages (e.g., `فہرست لوڈ نہ ہو سکی۔`).
