# Maktabatul Kabeer

Offline-first, Urdu-first cross-platform Islamic digital library (`com.maktabatulkabeer.app`).

- **Default Language:** Urdu (`ur`, RTL) for both UI and books. Arabic (`ar`, RTL) is secondary/future-ready; English (`en`) is minimal UI-only.
- **Typography (Self-Hosted SIL OFL 1.1):** `Mehr Nastaliq Web` (Urdu), `Amiri` (Arabic reading), `Noto Sans Arabic` (Arabic UI), `Inter` (English/numerals). Zero `Noto Nastaliq Urdu`, zero external CDNs.
- **Search:** Rust **Tantivy** (`text_exact` default, `text_broad` opt-in; zero SQLite FTS5).
- **Print Fidelity (`AMD-02`):** `موافق للمطبوع` is displayed only when edition provenance and cryptographic verification pass.

## Repository Structure

| Path | Purpose |
| :--- | :--- |
| `apps/mobile/` | Flutter mobile app (Riverpod, go_router, pdfrx, sqlite3) |
| `apps/desktop/` | Tauri 2 + React/Vite desktop app (dockview-react, TanStack Table, TipTap, PDF.js) |
| `apps/web/` | Next.js 15 web app |
| `services/api/` | Go API (`:8082`) + PostgreSQL 16 Docker (`:5433 -> 5432`) |
| `crates/` | Shared Rust crates (`tantivy-index`, `crypto-jcs`, `native_bridge`) |
| `tools/maktaba-ingest/` | Offline corpus ingest, Zstd packing, RFC 8785 + Ed25519 signing |
| `config/` | `app_config.json` & `theme_tokens.json` (single source for Dart/TS/CSS tokens) |
| `docs/` | ADR, audits, package matrix, and operational runbooks |

## Local Quick Start

```powershell
# 1. Start local PostgreSQL (host port 5433 -> 5432)
cd E:\MaktabatulKabeer\services\api
copy .env.example .env   # if not present
docker compose up -d

# 2. Run Go API (port 8082)
go run ./cmd/api

# 3. Desktop UI (Vite)
cd E:\MaktabatulKabeer\apps\desktop
npm install
npm run dev

# 4. Web UI (Next.js)
cd E:\MaktabatulKabeer\apps\web
npm install
npm run dev
```

## Verification Commands

- **Go API:** `go vet ./... && go test ./...` (`services/api`)
- **Desktop:** `npm run build` (`apps/desktop`)
- **Web:** `npm run build` (`apps/web`)
- **Mobile:** `flutter analyze --no-pub && flutter test --no-pub` (`apps/mobile`)
- **Rust:** `cargo test --workspace` (repo root)

## Key Docs (Active SSOT)

> Only `docs/ADR-001_v1.3_unified.md` and root `docs/*.md` are active. **`docs/archive/` (`ADR-001_v1.2_unified.md` & `stage2/`) is archived (legacy reference only).**

- [AGENTS.md](AGENTS.md) — Mandatory agent & contributor rules + 28-skill routing table
- [docs/ADR-001_v1.3_unified.md](docs/ADR-001_v1.3_unified.md) — Active Architecture Decision Record (Rev 1.3)
- [docs/06_product_requirements_and_release_scope.md](docs/06_product_requirements_and_release_scope.md) — PRD & release scope
- [docs/07_navigation_and_menu_map.md](docs/07_navigation_and_menu_map.md) — Navigation & menu map
- [docs/08_domain_workflows_and_state_machines.md](docs/08_domain_workflows_and_state_machines.md) — Domain workflows & state machines
- [docs/09_feature_acceptance_tickets.md](docs/09_feature_acceptance_tickets.md) — Feature acceptance tickets
- [docs/PROGRESS_TRACKER.md](docs/PROGRESS_TRACKER.md) — Master milestone & test tracker
- [docs/PACKAGE_MATRIX_AND_LICENSE_AUDIT.md](docs/PACKAGE_MATRIX_AND_LICENSE_AUDIT.md) — Approved packages & license audit
- [docs/FINAL_READINESS_AUDIT.md](docs/FINAL_READINESS_AUDIT.md) — Readiness audit (with live verified test counts)
