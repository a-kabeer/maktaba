# Deployment & Operations Runbook

## 1. Local Development Environment
| Service | Host Port | Notes |
| :--- | :---: | :--- |
| PostgreSQL 16 (`maktabatul_kabeer_pg16`) | `5433 -> 5432` | Avoids collision with local Postgres on `5432` |
| Go API (`services/api/cmd/api`) | `8082` | Avoids collision with `SchoolOS.Local.Api` on `8080` |
| Desktop Vite (`apps/desktop`) | `1420` | Tauri 2 + React dev server |
| Web Next.js (`apps/web`) | `3000` | Next.js 15 dev server |

```powershell
# Start PostgreSQL
cd E:\MaktabatulKabeer\services\api
copy .env.example .env   # configure POSTGRES_PASSWORD
docker compose up -d

# Start Go API
go run ./cmd/api
```

## 2. Production Target Architecture (Oracle Cloud Always Free A1)
- **Host:** ARM64, 2 OCPU, 12 GB RAM running Docker Compose.
- **Reverse Proxy:** **Caddy** with automatic HTTPS/TLS and strict CORS restricted to production origins.
- **Database:** PostgreSQL with automated daily encrypted backups (`pg_dump` + age/GPG) and independent off-site retention.
- **Object Storage:** **Cloudflare R2** for immutable versioned `.db.zst` and `.pdf` artifacts (zero egress fees).

## 3. Secrets & Key Rotation
- Never commit `.env`, database passwords, `SERVER_OTP_PEPPER`, JWT secrets, or Ed25519 private keys to Git.
- Rotate `SERVER_OTP_PEPPER` and signing keys via versioned key IDs (`kid`) so existing signed manifests remain verifiable during rollover.
- Keep offline backups of Ed25519 production signing keys separate from the API server.

## 4. Health & Rollback Checklist
1. Check `GET /health` returns HTTP `200` with `{"status":"ok","database":"connected"}`.
2. Verify `GET /api/v1/catalog/manifest` signature before promoting a new catalog manifest.
3. Because book artifacts are immutable and versioned (`v1`, `v2`), rollback means pointing the signed manifest back to the previous verified artifact version.

## 5. Email OTP / SMTP Configuration
- **Provider-agnostic env vars** (see `services/api/.env.example`): `SMTP_HOST`, `SMTP_PORT` (`587` STARTTLS), `SMTP_USER`, `SMTP_PASS`, `EMAIL_FROM`.
- **DNS Checklist (Before Production Launch):**
  - `SPF`: authorize chosen SMTP relay (`v=spf1 ... ~all`).
  - `DKIM`: enable provider 2048-bit DKIM signing selector.
  - `DMARC`: start with `v=DMARC1; p=quarantine; rua=mailto:dmarc@<domain>`, tighten to `p=reject` after verification.
- **Security Rule:** Never log OTP codes, SMTP passwords, or raw email headers in application logs.
- **Plain Urdu/Arabic OTP Email Template (10-min expiry):**
  - **Subject:** `مکتبۃ الکبیر — تصدیقی کوڈ`
  - **Body:** `آپ کا تصدیقی کوڈ: {CODE} — یہ کوڈ 10 منٹ کے لیے کارآمد ہے۔ اگر آپ نے یہ درخواست نہیں کی تو اس ای میل کو نظرانداز کریں۔`

## 6. Observability, Backups & Recovery (Oracle A1)
- **Structured Logging:** Go `log/slog` JSON logs (no secrets/PII/OTP codes) + Caddy JSON access logs.
- **Disk Usage Alerts:** **75% warning**, **85% critical** (page/alert immediately before PostgreSQL WAL fills disk).
- **RPO / RTO Targets:** **RPO ≤ 24 hours** (daily encrypted dumps; tighten to WAL archiving later), **RTO ≤ 2 hours**.
- **Daily Encrypted Backup (`pg_dump` + `age`):**
  ```bash
  pg_dump --format=custom --no-owner "$DATABASE_URL" | age -r "$BACKUP_AGE_PUBLIC_KEY" > "backup_$(date -u +%F).dump.age"
  ```
- **Off-DB Keyed HMAC `deleted_user_ids` & Refresh-Token Tombstone Ledger (`TB-3`):**
  - Before hard-deleting PostgreSQL `users`, `devices`, and `refresh_tokens`, the API records two fixed-size, non-PII keyed HMAC tombstones (zero raw `user_id`, zero raw tokens, retained **indefinitely**):
    1. `HMAC-SHA256(BACKUP_TOMBSTONE_PEPPER, user_id)` appended to an **off-DB** `deleted_user_ids` ledger (e.g., isolated Cloudflare R2 bucket, never stored solely inside the restored PG dump) and exposed to auth middleware.
    2. `HMAC-SHA256(REFRESH_TOMBSTONE_PEPPER, token_hash)` (or `family_id` hash) written to the refresh-tombstone store so `POST /api/v1/auth/token/refresh` returns `401 ACCOUNT_DELETED` even after PostgreSQL hard-deletion.
- **Post-Restore Off-DB `deleted_user_ids` Scrubber Drill:**
  ```sql
  -- 1. Load the off-DB R2 ledger into a temporary staging table (columns: user_id_hmac TEXT).
  -- 2. Run immediately after restoring a PostgreSQL backup before opening public traffic:
  CREATE EXTENSION IF NOT EXISTS pgcrypto;
  DELETE FROM users u
  USING tmp_offdb_deleted_user_hmacs d
  WHERE encode(hmac(u.id::text, current_setting('app.backup_tombstone_pepper'), 'sha256'), 'hex') = d.user_id_hmac;
  ```

## 7. Client SQLite Schema Upgrade Policy (`user_data_*.db`)
1. Before running any `schema_version` migration (e.g., `1 → 2`), create a local backup copy: `user_data_*.db.bak`.
2. Execute all DDL/DML changes inside a single **atomic transaction** (`BEGIN ... COMMIT`).
3. Run `PRAGMA quick_check;` and verify row counts match expectations.
4. On any error, `ROLLBACK` and restore `user_data_*.db.bak` cleanly; never leave a half-migrated database.

## 8. Store & Android 14+ Compliance Checklist
- **Android 14+ Background Downloads (`AMD-06`):** Declare `FOREGROUND_SERVICE_DATA_SYNC` permission and show a persistent progress notification during active book downloads; stop the service cleanly on completion/cancellation.
- **Play Store Data Safety / App Store Privacy:** Disclose email (optional account only), cloud-synced user annotations/settings, zero third-party ad SDKs, zero tracking/analytics SDKs.
- **In-App Account Deletion:** Accessible inside Account Settings, requires fresh re-auth (≤ 5 min), records indefinite non-PII keyed HMAC tombstones (`user_id` + opaque refresh tokens/families) in the off-DB ledger **before** hard-deleting PostgreSQL rows (24h SLA), discloses 30-day rolling backup expiry and offline-device retention until reconnect (`401 ACCOUNT_DELETED`) or manual removal, and wipes local `user_data_{user_id}.db` while leaving downloaded public `books/` intact.
