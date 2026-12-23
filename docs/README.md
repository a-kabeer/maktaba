# Maktabatul Kabeer — Documentation Index

> **Active Single Source of Truth (SSOT):** Only [`ADR-001_v1.3_unified.md`](ADR-001_v1.3_unified.md) and root `docs/*.md` / `docs/openapi.yaml` are authoritative.
> Everything under `docs/archive/` is historical reference only — do not follow superseded specifications in it.

## 1. Architecture & Governance

| Document | Purpose |
| :--- | :--- |
| [ADR-001_v1.3_unified.md](ADR-001_v1.3_unified.md) | Locked architecture decisions (Rev 1.3): Flutter, Tauri 2, Next.js 15, Go `:8082`, PostgreSQL 16 LTS, Rust Tantivy-only search, 4 SIL OFL 1.1 fonts, Cloudflare R2 |
| [04_architecture_and_folder_structure.md](04_architecture_and_folder_structure.md) | Monorepo layout, core architectural principles, and Flutter feature structure |
| [../AGENTS.md](../AGENTS.md) | Permanent operating rules for coding agents and contributors + 28-skill `.agent/skills/` routing table |
| [../README.md](../README.md) | Repository overview, local quick start, and verification commands |

## 2. API, Schemas & Data Contracts

| Document / Path | Purpose |
| :--- | :--- |
| [openapi.yaml](openapi.yaml) | Sole endpoint & payload schema authority (OpenAPI 3.1, 25 paths) |
| [01_api_contract.md](01_api_contract.md) | Operational API overview, CORS rules, artifact key conventions, and backend package contracts |
| [`schemas/postgres/001_initial.sql`](../schemas/postgres/001_initial.sql) | Canonical Cloud PostgreSQL 16 LTS DDL (byte-aligned with `services/api/migrations/0001_init.up.sql`) |
| [`schemas/sqlite/`](../schemas/sqlite/) | Local SQLite schemas (`001_catalog`–`004_user_data`, zero FTS5) |
| [`schemas/json/`](../schemas/json/) | Canonical JSON Schemas for catalog, content, rules, sync, and tabs |

## 3. Product & Frozen Functional SSOT (`00`, `06`–`09`)

| Document | Purpose |
| :--- | :--- |
| [00_product_workflow_and_copy_guide.md](00_product_workflow_and_copy_guide.md) | Urdu-first language priority, locked typography, core user workflows, and zero-jargon copy dictionary |
| [06_product_requirements_and_release_scope.md](06_product_requirements_and_release_scope.md) | Product Requirements Document (PRD), release scope (`v1.0` vs `v1.1`), and technical gates (`Gate 1`, `TB-1`–`TB-6`) |
| [07_navigation_and_menu_map.md](07_navigation_and_menu_map.md) | Cross-platform navigation architecture and menu action gate tags |
| [08_domain_workflows_and_state_machines.md](08_domain_workflows_and_state_machines.md) | End-to-end domain workflows and state machines |
| [09_feature_acceptance_tickets.md](09_feature_acceptance_tickets.md) | Feature acceptance backlog (`F-101`–`F-127`) |

## 4. Operations, Corpus Pipeline & CI/CD

| Document | Purpose |
| :--- | :--- |
| [02_corpus_ingestion_runbook.md](02_corpus_ingestion_runbook.md) | Offline corpus ingestion (`tools/maktaba-ingest`), Zstd packing, Ed25519 manifest signing, and Tantivy index build |
| [03_deployment_and_ops_runbook.md](03_deployment_and_ops_runbook.md) | Local Docker setup, PostgreSQL 16 upgrade bridge, Oracle Cloud A1 + Caddy + R2 target, SMTP, encrypted backups, and key rotation |
| [05_ci_cd_and_release_signing.md](05_ci_cd_and_release_signing.md) | Automated 8-job GitHub Actions CI workflow (`.github/workflows/ci.yml`) and release signing checklist |
| [../SECURITY.md](../SECURITY.md) | Vulnerability reporting, zero-secret Git policy, and security boundaries |

## 5. Status, Audits, Releases & Licensing

| Document | Purpose |
| :--- | :--- |
| [PROGRESS_TRACKER.md](PROGRESS_TRACKER.md) | Master A-to-Z milestone tracker and live verification addenda |
| [FINAL_READINESS_AUDIT.md](FINAL_READINESS_AUDIT.md) | Live verified test/build matrix and remaining pre-launch gates |
| [PACKAGE_MATRIX_AND_LICENSE_AUDIT.md](PACKAGE_MATRIX_AND_LICENSE_AUDIT.md) | Approved dependency matrix and license audit |
| [../CHANGELOG.md](../CHANGELOG.md) | Chronological release and milestone history |
| [../NOTICE](../NOTICE) | Third-party open-source and font attributions |

## 6. Component Onboarding READMEs

- [`services/api/README.md`](../services/api/README.md) — Go `net/http` API (`:8082`) & PostgreSQL 16 Docker (`:5433`)
- [`apps/mobile/README.md`](../apps/mobile/README.md) — Flutter mobile app (`pdfrx`, `sqlite3`, `flutter_rust_bridge`)
- [`apps/desktop/README.md`](../apps/desktop/README.md) — Tauri 2 + React/Vite desktop app (`dockview-react`, PDF.js)
- [`apps/web/README.md`](../apps/web/README.md) — Next.js 15 web app
- [`crates/README.md`](../crates/README.md) — Shared Rust workspace (`tantivy-index`, `crypto-jcs`, `native_bridge`)
- [`tools/maktaba-ingest/README.md`](../tools/maktaba-ingest/README.md) — Offline corpus converter, Zstd packer & manifest signer

## 7. Integrations & Planned Extensions

- **Product MCP Server:** Not yet implemented in this repository. Any future read-only corpus/search MCP integration is deferred to a post-Wave 2 `ADR-002` decision.

## 8. Archived Historical Records

- [`archive/ADR-001_v1.2_unified.md`](archive/ADR-001_v1.2_unified.md) — Superseded by `ADR-001_v1.3_unified.md`
- [`archive/FINAL_READINESS_AUDIT_2026-12-19.md`](archive/FINAL_READINESS_AUDIT_2026-12-19.md) — Superseded by `FINAL_READINESS_AUDIT.md`
- `archive/stage2/` — Superseded early design drafts (read-only historical reference)
