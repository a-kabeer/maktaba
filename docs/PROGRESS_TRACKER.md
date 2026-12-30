# Maktabatul Kabeer — Master Progress Tracker (A-to-Z)

Last updated: 2026-12-30 *(Reconciled via `MKB-88`)* | Package ID: `com.maktabatulkabeer.app` | Repo: `E:\MaktabatulKabeer\`

> **Rule:** Update this file whenever a task or milestone is completed. Keep rows deliverable-level (concise, scannable, linked to commits/docs).
> **Active SSOT:** `docs/ADR-001_v1.3_unified.md` + root `docs/*.md` (`docs/archive/` holds superseded historical records only; legacy `stage2/` removed).
> **States:** `✅ Unit-Verified` · `🏗️ Scaffolded` · `🚀 Production-Verified` · `⬜ Pending` · `⛔ Blocked`

---

## Live Verified Baseline (2026-12-21)
| Suite / Check | Command | Live Result |
| :--- | :--- | :--- |
| **Go API** | `go test -count=1 ./...` (`services/api`) | **4/4 packages PASS** (`auth`, `crypto`, `storage`, `sync`) |
| **Flutter Mobile** | `flutter test --no-pub -r compact` (`apps/mobile`) | **31/31 tests PASS** (`flutter analyze --no-pub`: 0 issues) |
| **Rust Workspace** | `cargo test --workspace --no-fail-fast` | **8/8 tests PASS** (`crypto-jcs`: 2, `maktaba-ingest`: 3, `tantivy-index`: 3) |

## Verification Addendum (2026-12-22)
| Suite / Check | Command or Evidence | Live Result |
| :--- | :--- | :--- |
| **Go API** | `GOCACHE=target/go-cache go test -count=1 ./...` + `go vet ./...` (`services/api`) | **6/6 packages PASS** (`cmd/api`, `auth`, `config`, `crypto`, `storage`, `sync`); vet PASS |
| **Rust Workspace** | `cargo test --workspace` | **8/8 tests PASS** |
| **Search vertical slice** | `cargo run -p maktaba-ingest -- vertical-slice --out-dir target/search-smoke` | **PASS**; exact/broad Urdu checks, manifest, dictionary and footnotes verified |
| **Go search executable** | `maktaba-search` against the generated index | **PASS**; returned edition, volume and printed-page metadata with 2 Urdu hits |
| **Go API static analysis** | `GOCACHE=target/go-cache go vet ./...` | **PASS** |
| **Desktop** | `npm run build` (`apps/desktop`) | **PASS**; Vite warns that optional WOFF2 references are absent (TTF fallback bundled); JS chunk >500 kB |
| **Web** | `npm run build` (`apps/web`) | **PASS**; Next.js 15 static build completed |
| **Mobile fonts** | Four SIL OFL TTF assets present and registered in `apps/mobile/pubspec.yaml` | **PASS**; all four local asset files verified; Android APK packaging/device rendering still pending |
| **PostgreSQL bootstrap/upgrade** | `0002_preserve_legacy_schema.up.sql` + `0001_init.up.sql` + `0002_preserve_legacy_schema.verify.sql`, and guarded down migration tested on a disposable clone | **PASS**; 20 canonical public tables + 19 archived legacy tables; synthetic legacy row retained; verifier rolls back an incomplete sequence; down migration refuses missing opt-in or populated canonical tables. Persistent volume remains untouched |
| **API SQLite runtime** | `services/api/Dockerfile`; `SQLITE3_BIN` resolver tests; Go API tests | **PASS**; API image installs the SQLite CLI, local processes can configure `SQLITE3_BIN`, and Android-SDK-specific fallback was removed |
| **API HTTP smoke** | Go API on `127.0.0.1:18082` connected to local PostgreSQL; routes exercised with an isolated synthetic fixture | **PASS**; `/health`, catalog, signed-manifest envelope, book detail, and passages returned 200; invalid limit returned 400; unknown edition returned 404; print verification stayed fail-closed |
| **API boundary hardening** | `go test -count=1 ./...` + `go vet ./...` (`GOCACHE=target/go-cache`) | **PASS**; CORS covers contract write verbs and Authorization, supports exact credentialed origins, rejects unlisted origins, and health responses no longer expose database diagnostics |
| **Mobile UI copy pass** | `dart format`; `flutter analyze --no-pub`; `flutter test --no-pub` | **Scaffolded**; common Urdu/Arabic/English navigation, search and settings copy now localized; full Flutter suite/analyzer pass; broader copy review pending |
| **Mobile Flutter suite** | `flutter test --no-pub -r compact` (`apps/mobile`) | **32/32 tests PASS**; includes all 13 Wave 1 F-101–F-105 tests |

## Verification Addendum (2026-12-23)
| Suite / Check | Command or Evidence | Live Result |
| :--- | :--- | :--- |
| **Android `arm64-v8a` Debug APK** | `flutter build apk --debug --target-platform android-arm64 --no-pub` (with `kotlin.incremental=false` in `target/gradle-home/gradle.properties` + Android SDK CMake `3.31.6`) | **PASS** (`401.8s`); `app-debug.apk` (`100.87 MB`) bundles `lib/arm64-v8a/libnative_bridge.so` (`4.91 MB`), `libflutter.so`, `libpdfium.so`, `libpdfrx.so`, and all 4 SIL OFL fonts |
| **Mobile Flutter suite** | `flutter analyze --no-pub` + `flutter test --no-pub -r compact` (`apps/mobile`) | **PASS**; 0 analyzer issues; **40/40 tests PASS** (including FRB bridge, Wave 1 `F-101`–`F-105`, and Phase 6 `M-06`/`M-07` annotation & session suites) |
| **Rust Workspace** | `cargo test --workspace --no-fail-fast` | **8/8 tests PASS** (`crypto-jcs`: 2, `maktaba-ingest`: 3 after aligning `t007_t008` test with strict monotonic anti-rollback, `tantivy-index`: 3) |
| **Go API** | `GOCACHE=target/go-cache go test -count=1 ./...` + `go vet ./...` (`services/api`) | **6/6 packages PASS** (`cmd/api`, `auth`, `config`, `crypto`, `storage`, `sync`); `go vet` PASS |
| **GitHub Actions CI (PR #1)** | Remote workflow `.github/workflows/ci.yml` on `a-kabeer/maktaba` (run `51397328603`, HEAD `8847813`, squash-merged to `main` as `1b81e23`) | **8/8 jobs PASS** (`Compliance Guardrails`, `Go API`, `Web (Next.js)`, `PostgreSQL DDL Conformance`, `Mobile (Flutter)` with `flutter analyze --no-pub` + `flutter test --no-pub` including `M-06/M-07` widget test, `Desktop (Vite + React)`, `API / OpenAPI Contract Conformance`, `Rust Workspace`) |

## Verification Addendum (2026-12-24)
| Suite / Check | Command or Evidence | Live Result |
| :--- | :--- | :--- |
| **GitHub Actions CI (PR #2)** | Remote workflow `.github/workflows/ci.yml` on `a-kabeer/maktaba` (run `51478599333`, HEAD `21cb7c5`, squash-merged to `main` as `26b57fe`) | **8/8 jobs PASS** (`Compliance Guardrails`, `Go API`, `Web (Next.js)`, `PostgreSQL DDL Conformance`, `Mobile (Flutter)` with `flutter analyze --no-pub` 0 issues + `flutter test --no-pub` **41/41 tests PASS** including `M-02` zero-jargon locale tests, `Desktop (Vite + React)`, `API / OpenAPI Contract Conformance`, `Rust Workspace`) |
| **GitHub Actions CI (PR #23)** | Remote workflow `.github/workflows/ci.yml` on `a-kabeer/maktaba` (run `51483019142`, HEAD `4a28cdc`, squash-merged to `main` as `5badeea`) | **8/8 jobs PASS** (`Compliance Guardrails`, `Go API`, `Web (Next.js)`, `PostgreSQL DDL Conformance`, `Mobile (Flutter)`, `Desktop (Vite + React)` with `D-04` Ed25519 JCS + 6-condition AMD-02 verification, `API / OpenAPI Contract Conformance`, `Rust Workspace`; `W-03` Web build PASS) |
| **GitHub Actions CI (PR #24)** | Remote workflow `.github/workflows/ci.yml` on `a-kabeer/maktaba` (run `51513624682`, HEAD `6d2dacc`, squash-merged to `main` as `b055116`) | **8/8 jobs PASS** (`Go API` `go vet` + `go test` including `auth_sync_handlers_test.go` for `TB-1` OTP/JWT/refresh/logout, sync push/pull/410/snapshot & device revoke, `API / OpenAPI Contract Conformance`, `Compliance Guardrails`, `PostgreSQL DDL Conformance`, `Desktop (Vite + React)`, `Web (Next.js)`, `Mobile (Flutter)`, `Rust Workspace`) |
| **GitHub Actions CI (PR #25)** | Remote workflow `.github/workflows/ci.yml` on `a-kabeer/maktaba` (run `51519447046`, HEAD `5ca418f`, squash-merged to `main` as `f080271`) | **8/8 jobs PASS** (`Web (Next.js)` with universal deep-link reader `/b/[bookId]/v/[vol]/p/[page]`, `B-05` passages API wiring & `apps/web/tests/reader.test.mjs`, `Desktop (Vite + React)`, `Go API`, `API / OpenAPI Contract Conformance`, `Compliance Guardrails`, `PostgreSQL DDL Conformance`, `Mobile (Flutter)`, `Rust Workspace`) |
| **GitHub Actions CI (PR #26)** | Remote workflow `.github/workflows/ci.yml` on `a-kabeer/maktaba` (run `51521355107`, HEAD `1ee99b7`, squash-merged to `main` as `fc7c81c`) | **8/8 jobs PASS** (`Rust Workspace` including `crates/desktop-core` signed manifests/AMD-02, Tantivy search/dictionary & `004_user_data.sql` `LocalUserStore` with `db_identity` isolation, `Desktop (Vite + React)` with `apps/desktop/src-tauri/` Tauri 2 shell, `tauriBridge.ts` & `tauriBridge.test.mjs`, `Web (Next.js)`, `Go API`, `API / OpenAPI Contract Conformance`, `Compliance Guardrails`, `PostgreSQL DDL Conformance`, `Mobile (Flutter)`) |
| **GitHub Actions CI (PR #27)** | Remote workflow `.github/workflows/ci.yml` on `a-kabeer/maktaba` (run `51525499111`, HEAD `795a4c0`, squash-merged to `main` as `88b7a01`) | **8/8 jobs PASS** (`Desktop (Vite + React)` wiring `apps/desktop/src/` to `tauriBridge.ts` via `DesktopLocalRepository` (`localPersistence.ts`), Urdu-first `NotesPanel.tsx`, bookmarks/notes/progress/autosave sessions/ignored books & `localPersistence.test.mjs`, `Web (Next.js)`, `Go API`, `API / OpenAPI Contract Conformance`, `Compliance Guardrails`, `PostgreSQL DDL Conformance`, `Mobile (Flutter)`, `Rust Workspace`) |
| **GitHub Actions CI (PR #29)** | Remote workflow `.github/workflows/ci.yml` on `a-kabeer/maktaba` (squash-merged to `main` as `7bf6631`) | **8/8 jobs PASS** (`Go API` `TB-1` PostgreSQL 16 persistence cutover in `services/api/internal/pgstore` for Auth OTP/refresh/devices & Sync push/pull/snapshot, `PostgreSQL DDL Conformance`, `API / OpenAPI Contract Conformance`, `Compliance Guardrails`, `Rust Workspace`, `Desktop (Vite + React)`, `Web (Next.js)`, `Mobile (Flutter)`) |
| **GitHub Actions CI (PR #30)** | Remote workflow `.github/workflows/ci.yml` on `a-kabeer/maktaba` (run `51536754811`, HEAD `b81ecea`, squash-merged to `main` as `e8792e4`) | **8/8 jobs PASS** (`Gate 1` / `F-115` crash-safe Guest-to-Account migration & `AUTHENTICATED_LOCAL_ONLY` isolation in `apps/mobile` (`guest_migration_executor.dart`, `gate1_guest_migration_test.dart`) & `crates/desktop-core` (`migration.rs`), `Mobile (Flutter)`, `Rust Workspace`, `Go API`, `PostgreSQL DDL Conformance`, `API / OpenAPI Contract Conformance`, `Compliance Guardrails`, `Desktop (Vite + React)`, `Web (Next.js)`) |

## Milestone & Baseline Reconciliation Addendum (2026-12-24 – 2026-12-30, PRs #31–#74)
| PR Range / Ref | Scope Merged on `main` | Reconciliation Note |
| :--- | :--- | :--- |
| **PR #40–#44** | Desktop/Mobile Account Export & Deletion UI, Cloud Shelf & Selective Restore UI, Online Web Search (`/search`) | `Unit-Verified` in CI; **PG16 plaintext cloud sync remains disabled in production until `P2-6` E2EE verification (`MKB-88`)** |
| **PR #45–#47** | `C-05`/`O-06` ingest & Ed25519 keygen CLI, Step 4b prod cutover hardening, GHCR deploy workflow for `micro-1` API | Active deployment pipeline targets `micro-1` |
| **PR #48–#49** | Shamila KB reference import & OCR M0/M0.5 contracts (`M1 NO-GO` smoke recorded) | Reference & OCR governance contracts frozen |
| **PR #50–#67** | Mobile/Web/Desktop polish (`MKB-23`, `32`–`44`), SMTP OTP (`MKB-34`), privacy `paused_by_privacy` (`MKB-35`), durable HMAC tombstone ledger (`MKB-37`), Tantivy `/api/v1/dictionary` (`MKB-40`), OAuth claims/4-state restore/PDF quote helpers (`MKB-38`/`39`/`41`), headless `v1.2` AI/Quran guardrails (`MKB-17`/`18`) | Core app & contract slices merged; `v1.2` features remain headless/deferred |
| **PR #68–#69** | Writable index/dict/tombstone envs, NDJSON HMAC scrubber (`MKB-26`/`28`), and Oracle Cloud `micro-1` + `micro-2` topology (`6583117`) | Active production topology (`micro-1`/`micro-2`, optional R2) separated from target static CDN / E2EE architecture |
| **PR #70–#74** | Cloud Android APK build workflow, Web reader `pdf_page_no` fallback, enriched catalog metadata API (`MKB-54`), RTL design system & App Shell (`MKB-55`/`56`, HEAD `bcb219d`) | Latest merged `main` state prior to `MKB-88` SSOT docs PR |

---

## 1. Foundation & Governance
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| F-01 | ADR-001 Rev 1.3 (Unified SSOT), Package Matrix & License Audit | ✅ Unit-Verified | `docs/ADR-001_v1.3_unified.md`; `docs/archive/ADR-001_v1.2_unified.md` archived |
| F-02 | Git baseline commit (`249 files`, clean `.gitignore`) | ✅ Unit-Verified | `479a0c9` |
| F-03 | `AGENTS.md`, `README.md`, Copy Guide, Architecture, API & Ops Runbooks | ✅ Unit-Verified | `6d606eb` + Batch 1 SSOT + Batch 2 OpenAPI/Schemas |
| F-04 | Single theme token source (`config/theme_tokens.json` → Dart/TS/CSS) | ✅ Unit-Verified | `tools/gen_theme_tokens.ps1` |
| F-05 | 4 SIL OFL 1.1 fonts direct-bundled locally (zero CDNs, zero `Noto Nastaliq Urdu` / `Jameel Noori`) | 🏗️ Scaffolded | All four TTF assets verified in Mobile assets, pubspec, and `app-debug.apk` (`100.87 MB`); physical Android device rendering QA remains |
| F-06 | OpenAPI 3.1 (`docs/openapi.yaml`), JSON Schemas (`schemas/json/`), SQL schema sync & corpus policy | ✅ Unit-Verified | `e644156` (`books(book_id, edition_id)`, `book_meta.publisher_name`; account-deletion HMAC ledger is off-DB) |
| F-07 | Urdu-first search rules (`ے`/`ں`/`ۂ`, ZWNJ, no bare `و` AND) + `حوالہ` & sync-conflict UX copy | ✅ Unit-Verified | `9ef3b45` (`normalizer.rs` + unit test + `00_product_workflow_and_copy_guide.md`) |
| F-08 | Batch 4 Ops, SMTP `.env.example`, backup/scrubber drill, SQLite upgrade policy, CI compliance gates & Android 14+ doc | ✅ Unit-Verified | `docs/03_deployment_and_ops_runbook.md`, `docs/05_ci_cd_and_release_signing.md`, `.github/workflows/ci.yml` |
| F-09 | Frozen Functional SSOT (`docs/06` PRD, `docs/07` Menu Map, `docs/08` 9-Domain Workflows, `docs/09` `F-101`–`F-127` Backlog) | ✅ Unit-Verified | Phases 1–3 approved & frozen |
| F-10 | Phase 4 Track B Technical Spec Closure (`openapi.yaml`, JSON/SQLite schemas, `TB-3` off-DB HMAC scrubber, `TB-4` ADR-001 v1.3 port) | ✅ Unit-Verified | Spec Closed (runtime HTTP/PG wiring tracked under `TB-1` & Wave 2) |
| F-11 | Docs & Schemas Strict Audit Reconciliation (`schemas/postgres/001_initial.sql`, 25-path `openapi.yaml`, `AMD-02` `001_catalog.sql`, `edition_id` keys, archive cleanup) | ✅ Unit-Verified | Fresh bootstrap now byte-matches canonical DDL; existing DB volumes still require a reviewed upgrade migration |

## 2. Corpus Pipeline & Search
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| C-01 | Offline CLI ingest (`tools/maktaba-ingest`) & Zstd packing | ✅ Unit-Verified | Dual SHA-256 + `PRAGMA quick_check` |
| C-02 | RFC 8785 JCS + Ed25519 manifest signing (`crates/crypto-jcs`) | ✅ Unit-Verified | `AMD-02` `is_print_verified` enforced |
| C-03 | Rust Tantivy search & dictionary index (`crates/tantivy-index`) | ✅ Unit-Verified | Rust `maktaba-search` CLI reads the persisted index; metadata fields stored; zero SQLite FTS5 |
| C-04 | End-to-end synthetic vertical slice (`sample-ar-001`, `sample-ur-002`) | ✅ Unit-Verified | 2-book synthetic smoke only (`<3 ms` / `<0.2 ms`); **not** a production corpus benchmark (`<10 ms` / `<300 ms` targets remain `Proposed Engineering Target — Not Yet Benchmarked`, governed by `MKB-87`) |
| C-05 | Bulk real Urdu corpus ingest | ⛔ Blocked | `E:\جبرئیل\MaktabaJibreel.mdbx` is RC4-encrypted; needs authorized unencrypted export (runbook in `docs/10_release_readiness_and_device_qa.md`) |

## 3. Backend API, Auth & Sync (`services/api`)
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| B-01 | Local Docker PostgreSQL 16 (`:5433 -> 5432`) & Go API (`:8082`) | ✅ Unit-Verified | `/health`, `/api/v1/catalog`, `/api/v1/catalog/manifest`, `/books/...` |
| B-02 | Hardened OTP auth & rotating opaque refresh tokens (`internal/auth`, `internal/pgstore`) | ✅ Unit-Verified | Wired into Go HTTP routes (`/api/v1/auth/otp/request`, `/otp/verify`, `/token/refresh`, `/logout`, `/account/devices*`) with Ed25519 JWTs, web `HttpOnly` cookies (PR #24 `b055116`), and PostgreSQL 16 persistence cutover (`pgstore`, PR #29 merged `7bf6631`) |
| B-03 | Per-user revision sync engine (`internal/sync`, `internal/pgstore`) | ✅ Unit-Verified | Wired into Go HTTP routes (`/api/v1/sync/push`, `/pull`, `/snapshot/init`, `/snapshot/page`) with conflict copies, `410 RESYNC_REQUIRED`, device revocation (PR #24 `b055116`), and PostgreSQL 16 persistence cutover (`pgstore`, PR #29 merged `7bf6631`); **plaintext PG16 cloud sync remains disabled in production until `P2-6` E2EE verification (`MKB-88`)** |
| B-04 | Go `/api/v1/search` → Rust Tantivy executable | ✅ Unit-Verified | Removed SQLite passage scan; exact `total_hits`; requires matching `TANTIVY_SEARCH_BIN` and `TANTIVY_INDEX_DIR`; verified-only filter is fail-closed pending AMD-02 verification |
| B-05 | Edition-scoped book detail and passage APIs | 🏗️ Scaffolded | OpenAPI-aligned routes, edition/version lookup, rights fail-closed, structured TOC/passages/footnotes/page mappings; live HTTP smoke passes with isolated synthetic public fixture; SQLite CLI is packaged in the API image and configurable via `SQLITE3_BIN` for local runs; Web Reader `/b/[bookId]/v/[vol]/p/[page]` wired to `/passages` & book detail in PR #25 (`f080271`) |

## 4. Clients (Desktop, Web, Mobile)
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| D-01 | Desktop scaffold (`apps/desktop` — Tauri 2, Dockview, TanStack Table, TipTap, **PDF.js**) | ✅ Unit-Verified | `npm run build` passing |
| D-02 | Desktop interactive catalog search, Reader click & `حوالہ` copy | ✅ Unit-Verified | `AMD-02` badge guardrail enforced |
| D-03 | Desktop zero-jargon Urdu UI copy & wider table columns | ✅ Unit-Verified | `c410064` |
| D-04 | Desktop full AMD-02 provenance and signed-manifest verification | ✅ Unit-Verified | RFC 8785 JCS + Web Crypto Ed25519 trust-bundle, revocation, expiry, anti-rollback & 6-condition fail-closed AMD-02 verification wired in `apps/desktop` (PR #23 merged `5badeea`) |
| D-05 | Desktop Tauri 2 Rust backend (`crates/desktop-core`, `apps/desktop/src-tauri/`) & typed IPC bridge | ✅ Unit-Verified | Pure-Rust `desktop-core` (signed manifests/AMD-02, Tantivy search/dictionary, `004_user_data.sql` `LocalUserStore` with strict `db_identity` isolation), Tauri 2 command shell, `tauriBridge.ts` & `tauriBridge.test.mjs` (PR #26 merged `fc7c81c`) |
| D-06 | Desktop React UI wiring for local bookmarks, notes, progress, autosave sessions & ignored books | ✅ Unit-Verified | `DesktopLocalRepository` (`localPersistence.ts`) wired to `tauriBridge.ts` with browser fallback, Urdu-first `NotesPanel.tsx`, Reader/App state persistence & `localPersistence.test.mjs` (PR #27 merged `88b7a01`) |
| W-01 | Web scaffold (`apps/web` — Next.js 15 App Router) | ✅ Unit-Verified | `npm run build` passing |
| W-02 | Web zero-jargon Urdu UI copy pass | ✅ Unit-Verified | `a2b7465` |
| W-03 | Web full AMD-02 provenance and signed-manifest verification | ✅ Unit-Verified | RFC 8785 JCS + Web Crypto Ed25519 trust-bundle, revocation, expiry, anti-rollback & 6-condition fail-closed AMD-02 verification wired in `apps/web` (PR #23 merged `5badeea`) |
| W-04 | Web universal deep-link reader (`/b/[bookId]/v/[vol]/p/[page]`) & `B-05` passages API wiring (`F-106`–`F-108`) | ✅ Unit-Verified | 4-format RTL `WebReaderClient.tsx`, TOC/footnotes, harakat toggle, 4 themes, fail-closed `AMD-02` Hawala citations, PDF `page_mappings` sync & `apps/web/tests/reader.test.mjs` (PR #25 merged `f080271`) |
| M-01 | Mobile 4-tab RTL shell (`apps/mobile` — Riverpod, `go_router`, `pdfrx`, `sqlite3`) | ✅ Unit-Verified | `flutter analyze` clean, `32/32` tests passing |
| W1-01 | Wave 1 `F-101`–`F-105` (Catalog, Signed Manifest, AMD-02, Download Manager, Removal) | ✅ Unit-Verified | `wave1_f101_f105_test.dart`: `13/13` pass; fixtures now include current catalog metadata and edition-scoped paths |
| W2-01 | Gate 1 (`F-115`) crash-safe Guest-to-Single-Account migration & `AUTHENTICATED_LOCAL_ONLY` isolation | ✅ Unit-Verified | Durable SQLite `guest_migration_journal`, strict `db_identity` isolation, topological UUID remap, crash/resume idempotency & 100% ack gate verified on Mobile (`guest_migration_executor.dart`, `gate1_guest_migration_test.dart`) & Desktop (`crates/desktop-core/src/migration.rs`) in CI (PR #30 merged `e8792e4`) |
| M-02 | Mobile zero-jargon Urdu UI copy pass | ✅ Unit-Verified | Localized Library, Search, Reader, and Notes/Settings screens in Urdu/Arabic/English with zero technical jargon; `flutter analyze` clean (0 issues) and `41/41` Flutter tests passing in CI (PR #2 merged `26b57fe`) |
| M-03 | Physical Android device QA (APK, Nastaliq, `pdfrx` scroll) | ⬜ Pending | Run on physical Android device (zero emulator); sign-off checklist in `docs/10_release_readiness_and_device_qa.md` |
| M-04 | Bundle and register all four offline fonts in Flutter | 🏗️ Scaffolded | TTF assets verified, pubspec registered, and packaged in `app-debug.apk`; physical Android device rendering QA remains |
| M-05 | Replace preview search adapter with generated `flutter_rust_bridge` binding | 🏗️ Scaffolded | Generated FRB 2.13.0 Dart/Rust bindings; Dart analysis clean (`0 issues`), `40/40` Flutter tests pass, `8/8` Rust tests pass, host FFI smoke passes, and `app-debug.apk` (`arm64-v8a`) bundles `lib/arm64-v8a/libnative_bridge.so` (`4.91 MB`); physical Android/iOS device verification remains |
| M-06 | F-110 mobile local annotation persistence (notes, Unicode/PDF highlights, reading progress) | ✅ Unit-Verified | `LocalUserDatabase` CRUD/tombstones, Reader UI + `_NotesSettingsTab` highlights list/delete, `_AddNoteDialog` controller lifecycle fix, clipboard citation copy + SnackBar feedback, and end-to-end `M-06/M-07` widget test passing in CI (PR #1 merged `1b81e23`) |
| M-07 | F-111 mobile local reading-session persistence & auto-resume lookup | ✅ Unit-Verified | Schema-aligned `reading_sessions` CRUD, validated tab JSON/index, latest autosave lookup/soft-delete, and app lifecycle/UI autosave resume verified in end-to-end `M-06/M-07` widget test in CI (PR #1 merged `1b81e23`) |
| S-01 | Extract shared React packages (`packages/ui`, `api-client`, `contracts`) | ⬜ Pending | Do when Desktop & Web share multi-screen logic |

## 5. CI, Security & Production Release
| ID | Task | Status | Commit / Note |
| :--- | :--- | :---: | :--- |
| O-01 | GitHub Actions CI workflow (`.github/workflows/ci.yml`) | ✅ Unit-Verified | 8-job workflow (API/OpenAPI contract conformance, PostgreSQL 16 DDL conformance, Compliance Guardrails, Go/Rust/Flutter/Desktop/Web) verified green on GitHub Actions (`1b81e23`) |
| O-02 | Verify CI runs green on GitHub remote | ✅ Unit-Verified | All 8/8 GitHub Actions CI jobs green on remote `a-kabeer/maktaba` through PR #74 (`bcb219d`) |
| O-03 | Provision current prod topology (`micro-1` API/PG16/Caddy/Artifacts + `micro-2` Backup/Standby) | 🏗️ Scaffolded | Updated in PR #69 (`6583117`) & GHCR deploy (PR #47); current infra documented separately from target static CDN/E2EE architecture (`MKB-88`) |
| O-04 | Optional Cloudflare R2 / Target Static CDN artifact distribution | ⬜ Pending *(Optional)* | Optional for current `micro-1`/`micro-2` topology; immutable versioned keys (`books/{book_id}/{edition_id}/v{ver}/...`) preserved for future static CDN |
| O-05 | Automated encrypted PostgreSQL backups (`micro-2` `scp`) + NDJSON HMAC scrubber drill | 🏗️ Scaffolded | `infra/prod/scripts/backup_and_scrub.sh` updated for `MICRO2_BACKUP_TARGET` & NDJSON `tombstones.ndjson` (PR #68/#69); live cron & DR drill pending |
| O-06 | Production Ed25519 signing keys & secret rotation setup | ⬜ Pending | Offline vault/HSM backup with `kid` rollover; checklist in `docs/10_release_readiness_and_device_qa.md` |
| O-07 | Final release build & store submission | ⬜ Pending | Android AAB, Desktop installer, Web deploy |
