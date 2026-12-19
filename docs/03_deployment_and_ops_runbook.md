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
