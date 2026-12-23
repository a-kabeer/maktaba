# Maktabatul Kabeer

Offline-first, Urdu-first cross-platform Islamic digital library (`com.maktabatulkabeer.app`).

- **Default Language:** Urdu (`ur`, RTL) for both UI and books. Arabic (`ar`, RTL) is secondary/future-ready; English (`en`) is minimal UI-only.
- **Typography (Self-Hosted SIL OFL 1.1):** `Mehr Nastaliq Web` (Urdu), `Amiri` (Arabic reading), `Noto Sans Arabic` (Arabic UI), `Inter` (English/numerals). Zero `Noto Nastaliq Urdu`, zero external CDNs.
- **Search:** Rust **Tantivy** (`text_exact` default, `text_broad` opt-in; zero SQLite FTS5).
- **Print Fidelity (`AMD-02`):** `موافق للمطبوع` is displayed only when edition provenance and cryptographic verification pass.

## Repository Structure

| Path | Purpose |
| :--- | :--- |
| `apps/mobile/` | Flutter mobile app (Riverpod, `go_router`, `pdfrx`, `sqlite3`, `flutter_rust_bridge`) |
| `apps/desktop/` | Tauri 2 + React/Vite desktop app (`dockview-react`, TanStack Table, TipTap, PDF.js) |
| `apps/web/` | Next.js 15 web app (App Router) |
| `services/api/` | Go `net/http` API (`:8082`) + PostgreSQL 16 LTS Docker (`:5433 -> 5432`) |
| `crates/` | Shared Rust crates (`tantivy-index`, `crypto-jcs`, `native_bridge`) |
| `tools/maktaba-ingest/` | Offline corpus ingest, Zstd packing, RFC 8785 + Ed25519 signing |
| `schemas/` | Canonical PostgreSQL 16 DDL, SQLite schemas (zero FTS5), and JSON Schemas |
| `config/` | `app_config.json` & `theme_tokens.json` (single source for Dart/TS/CSS tokens) |
| `docs/` | Master index (`docs/README.md`), ADR-001 v1.3, OpenAPI 3.1, audits, and runbooks |
| `.agent/skills/` | 28 project-specific AI agent skills (indexed in `AGENTS.md`) |

## Local Quick Start

Run commands from the repository root:

```bash
# 1. Start local PostgreSQL 16 LTS (host port 5433 -> 5432)
cd services/api
cp .env.example .env   # configure POSTGRES_PASSWORD, TANTIVY_SEARCH_BIN, TANTIVY_INDEX_DIR
docker compose up -d

# 2. Run Go API (port 8082)
go run ./cmd/api

# 3. Desktop UI (Vite on :1420)
cd ../../apps/desktop
npm install
npm run dev

# 4. Web UI (Next.js on :3000)
cd ../web
npm install
npm run dev
```

*(On Windows PowerShell, use `Copy-Item .env.example .env` instead of `cp`.)*

## Verification Commands

- **Go API:** `go vet ./... && go test ./...` (`services/api`)
- **Desktop:** `npm run build` (`apps/desktop`)
- **Web:** `npm run build` (`apps/web`)
- **Mobile:** `flutter analyze --no-pub && flutter test --no-pub` (`apps/mobile`)
- **Rust:** `cargo test --workspace` (repo root)

## Key Docs (Active SSOT)

> Only `docs/ADR-001_v1.3_unified.md`, root `docs/*.md`, and `docs/openapi.yaml` are active. **`docs/archive/` (`ADR-001_v1.2_unified.md` & `stage2/`) is archived (legacy reference only).**

- [docs/README.md](docs/README.md) — **Master Documentation Index** (all active docs, schemas & component READMEs)
- [AGENTS.md](AGENTS.md) — Mandatory agent & contributor rules + 28-skill routing table
- [docs/ADR-001_v1.3_unified.md](docs/ADR-001_v1.3_unified.md) — Active Architecture Decision Record (Rev 1.3)
- [docs/openapi.yaml](docs/openapi.yaml) — Formal OpenAPI 3.1 contract (25 paths)
- [docs/00_product_workflow_and_copy_guide.md](docs/00_product_workflow_and_copy_guide.md) — Urdu-first workflows & zero-jargon copy guide
- [docs/01_api_contract.md](docs/01_api_contract.md) — API operational overview
- [docs/02_corpus_ingestion_runbook.md](docs/02_corpus_ingestion_runbook.md) — Offline corpus ingestion & Tantivy indexing
- [docs/03_deployment_and_ops_runbook.md](docs/03_deployment_and_ops_runbook.md) — Local/production deployment, backups & key rotation
- [docs/04_architecture_and_folder_structure.md](docs/04_architecture_and_folder_structure.md) — Monorepo layout & architectural principles
- [docs/05_ci_cd_and_release_signing.md](docs/05_ci_cd_and_release_signing.md) — 8-job CI workflow & release signing checklist
- [docs/06_product_requirements_and_release_scope.md](docs/06_product_requirements_and_release_scope.md) — PRD & release scope
- [docs/07_navigation_and_menu_map.md](docs/07_navigation_and_menu_map.md) — Navigation & menu map
- [docs/08_domain_workflows_and_state_machines.md](docs/08_domain_workflows_and_state_machines.md) — Domain workflows & state machines
- [docs/09_feature_acceptance_tickets.md](docs/09_feature_acceptance_tickets.md) — Feature acceptance tickets (`F-101`–`F-127`)
- [docs/PROGRESS_TRACKER.md](docs/PROGRESS_TRACKER.md) — Master milestone & test tracker
- [docs/PACKAGE_MATRIX_AND_LICENSE_AUDIT.md](docs/PACKAGE_MATRIX_AND_LICENSE_AUDIT.md) — Approved packages & license audit
- [docs/FINAL_READINESS_AUDIT.md](docs/FINAL_READINESS_AUDIT.md) — Readiness audit (with live verified test counts)
- [CHANGELOG.md](CHANGELOG.md) · [SECURITY.md](SECURITY.md) · [NOTICE](NOTICE) · [LICENSE](LICENSE)
