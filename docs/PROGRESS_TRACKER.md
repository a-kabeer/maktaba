# Maktabatul Kabeer — Master Progress Tracker (A-to-Z)

Last updated: 2026-12-21 | Package ID: `com.maktabatulkabeer.app` | Repo: `E:\MaktabatulKabeer\`

> **Rule:** Update this file whenever a task or milestone is completed. Keep rows deliverable-level (concise, scannable, linked to commits/docs).
> **Active SSOT:** `docs/ADR-001_v1.3_unified.md` + root `docs/*.md` (`docs/stage2/` is archived).
> **States:** `✅ Unit-Verified` · `🏗️ Scaffolded` · `🚀 Production-Verified` · `⬜ Pending` · `⛔ Blocked`

---

## Live Verified Test Baseline (2026-12-21)
| Suite | Command | Live Result |
| :--- | :--- | :--- |
| **Go API** | `go test -count=1 ./...` (`services/api`) | **4/4 packages PASS** (`auth`, `crypto`, `storage`, `sync`) |
| **Flutter Mobile** | `flutter test --no-pub -r compact` (`apps/mobile`) | **31/31 tests PASS** (`flutter analyze --no-pub`: 0 issues) |
| **Rust Workspace** | `cargo test --workspace --no-fail-fast` | **8/8 tests PASS** (`crypto-jcs`: 2, `maktaba-ingest`: 3, `tantivy-index`: 3) |

---

## 1. Foundation & Governance
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| F-01 | ADR-001 Rev 1.3 (Unified SSOT), Package Matrix & License Audit | ✅ Unit-Verified | `docs/ADR-001_v1.3_unified.md`, `docs/stage2/` archived |
| F-02 | Git baseline commit (`249 files`, clean `.gitignore`) | ✅ Unit-Verified | `479a0c9` |
| F-03 | `AGENTS.md`, `README.md`, Copy Guide, Architecture, API & Ops Runbooks | ✅ Unit-Verified | `6d606eb` + Batch 1 SSOT + Batch 2 OpenAPI/Schemas |
| F-06 | OpenAPI 3.1 (`docs/openapi.yaml`), JSON Schemas (`schemas/json/`), SQL schema sync & corpus policy | ✅ Unit-Verified | `e644156` (`books(book_id, edition_id)`, `book_meta.publisher_name`, `deleted_user_ids`) |
| F-07 | Urdu-first search rules (`ے`/`ں`/`ۂ`, ZWNJ, no bare `و` AND) + `حوالہ` & sync-conflict UX copy | ✅ Unit-Verified | `9ef3b45` (`normalizer.rs` + unit test + `00_product_workflow_and_copy_guide.md`) |
| F-08 | Batch 4 Ops, SMTP `.env.example`, backup/scrubber drill, SQLite upgrade policy, CI compliance gates & Android 14+ doc | ✅ Unit-Verified | `docs/03_deployment_and_ops_runbook.md`, `docs/05_ci_cd_and_release_signing.md`, `.github/workflows/ci.yml` |
| F-09 | Frozen Functional SSOT (`docs/06` PRD, `docs/07` Menu Map, `docs/08` 9-Domain Workflows, `docs/09` `F-101`–`F-127` Backlog) | ✅ Unit-Verified | Phases 1–3 approved & frozen |
| F-10 | Phase 4 Track B Technical Spec Closure (`openapi.yaml`, JSON/SQLite schemas, `TB-3` off-DB HMAC scrubber, `TB-4` ADR-001 v1.3 port) | ✅ Unit-Verified | Ready for `F-101`–`F-127` implementation |
| F-04 | Single theme token source (`config/theme_tokens.json` → Dart/TS/CSS) | ✅ Unit-Verified | `tools/gen_theme_tokens.ps1` |
| F-05 | 4 SIL OFL 1.1 fonts direct-bundled locally (zero CDNs, zero `Noto Nastaliq Urdu` / `Jameel Noori`) | ✅ Unit-Verified | `Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, `Inter` |

## 2. Corpus Pipeline & Search
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| C-01 | Offline CLI ingest (`tools/maktaba-ingest`) & Zstd packing | ✅ Done | Dual SHA-256 + `PRAGMA quick_check` |
| C-02 | RFC 8785 JCS + Ed25519 manifest signing (`crates/crypto-jcs`) | ✅ Done | `AMD-02` `is_print_verified` enforced |
| C-03 | Rust Tantivy search & dictionary index (`crates/tantivy-index`) | ✅ Done | Exclusive engine; zero SQLite FTS5 |
| C-04 | End-to-end synthetic vertical slice (`sample-ar-001`, `sample-ur-002`) | ✅ Done | Verified `<3 ms` cold, `<0.2 ms` warm |
| C-05 | Bulk real Urdu corpus ingest | ⛔ Blocked | `E:\جبرئیل\MaktabaJibreel.mdbx` is RC4-encrypted; needs authorized unencrypted export |

## 3. Backend API, Auth & Sync (`services/api`)
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| B-01 | Local Docker PostgreSQL 16 (`:5433 -> 5432`) & Go API (`:8082`) | ✅ Done | `/health`, `/api/v1/catalog`, `/api/v1/catalog/manifest`, `/books/...` |
| B-02 | Hardened OTP auth & rotating opaque refresh tokens (`internal/auth`) | ✅ Done | Unit tests passing |
| B-03 | Per-user revision sync engine (`internal/sync`) | ✅ Done | Conflict copies, tombstones, `410 RESYNC_REQUIRED` |

## 4. Clients (Desktop, Web, Mobile)
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| D-01 | Desktop scaffold (`apps/desktop` — Tauri 2, Dockview, TanStack Table, TipTap, **PDF.js**) | ✅ Unit-Verified | `npm run build` passing |
| D-02 | Desktop interactive catalog search, Reader click & `حوالہ` copy | ✅ Done | `AMD-02` badge guardrail enforced |
| D-03 | Desktop zero-jargon Urdu UI copy & wider table columns | ✅ Done | `c410064` |
| W-01 | Web scaffold (`apps/web` — Next.js 15 App Router) | ✅ Done | `npm run build` passing |
| W-02 | Web zero-jargon Urdu UI copy pass | ✅ Done | `a2b7465` |
| M-01 | Mobile 4-tab RTL shell (`apps/mobile` — Riverpod, `go_router`, `pdfrx`, `sqlite3`) | ✅ Done | `flutter analyze` clean, `31/31` tests passing |
| W1-01 | Wave 1 `F-101`–`F-105` (Catalog, Signed Manifest, AMD-02, Download Manager, Removal) | ✅ Unit-Verified | `wave1_f101_f105_test.dart`, `download_manager.dart` (`bookVersion` fix) |
| M-02 | Mobile zero-jargon Urdu UI copy pass | ⬜ Pending | Mirror Desktop/Web copy guide |
| M-03 | Physical Android device QA (APK, Nastaliq, `pdfrx` scroll) | ⬜ Pending | Run on real Android device/emulator |
| S-01 | Extract shared React packages (`packages/ui`, `api-client`, `contracts`) | ⬜ Pending | Do when Desktop & Web share multi-screen logic |

## 5. CI, Security & Production Release
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| O-01 | GitHub Actions CI workflow (`.github/workflows/ci.yml`) | ✅ Unit-Verified | `da7beaa` + Batch 4 `compliance-gates` (6 jobs; font check covers `config/` & `apps/`) |
| O-02 | Verify CI runs green on GitHub remote | ⬜ Pending | Push repo and confirm all 5 jobs pass |
| O-03 | Provision Oracle Cloud A1 (`Caddy` TLS, Docker Compose) | ⬜ Pending | See `docs/03_deployment_and_ops_runbook.md` |
| O-04 | Provision Cloudflare R2 bucket for `.db.zst` / `.pdf` artifacts | ⬜ Pending | Immutable versioned keys |
| O-05 | Automated encrypted PostgreSQL backups + restore test | ⬜ Pending | Daily off-site retention |
| O-06 | Production Ed25519 signing keys & secret rotation setup | ⬜ Pending | Offline vault/HSM backup with `kid` rollover |
| O-07 | Final release build & store submission | ⬜ Pending | Android AAB, Desktop installer, Web deploy |
