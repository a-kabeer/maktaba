# `BUILD_PLAYBOOK_T001_T025.md` — Maktabatul Kabeer Implementation Playbook (Rev 1.3)

**Product:** Maktabatul Kabeer (`com.maktabatulkabeer.app`)  
**Domain Placeholder:** `maktabatulkabeer.example.org`  
**License:** Private & Proprietary  
**Architecture Baseline:** `ADR-001` Rev 1.3 + `docs/00`–`docs/06`  
**Hard Constraints:** Rust Tantivy **exclusively** (zero SQLite FTS5), `<10 ms` p95 Gate E benchmark, offline publisher CLI for `E:\جبرئیل` (no client RC4), zero unverified `موافق للمطبوع` badges.

---

## Phase 1: Foundation & Identity Setup

| Task | Title | Dependencies | Key Deliverables & Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **`T-001`** | **Repository & Toolchain Initialization** | None | Monorepo layout (`apps/mobile`, `apps/desktop`, `apps/web`, `crates/search-core`, `services/api`, `tools/maktaba-ingest`); lock `com.maktabatulkabeer.app` in Android/iOS/Tauri configs; pin Flutter 3.x, Rust, `cargo-ndk`, Go 1.22+; Proprietary license headers. |
| **`T-002`** | **Environment & Endpoint Parameterization** | `T-001` | Typed config loader for `maktabatulkabeer.example.org` API/CDN URLs, Dev (`LocalCaddyStorage`) vs Prod (`CloudflareR2Storage`) flags, zero hardcoded secrets in client binaries. |
| **`T-003`** | **Local SQLite Initialization Scripts** | `T-001` | Deterministic DDL migrations for `catalog.db` (`mode=ro&immutable=1`), `book.db` (`mode=ro&immutable=1`), `local_downloads.db` (`WAL`), `user_data_{guest\|user_id}.db` (`WAL`, `PRAGMA foreign_keys=ON`). CI check confirms zero `fts5` virtual tables. |
| **`T-004`** | **PostgreSQL 18.7 Server Schema** | `T-001` | Reversible SQL migrations (`sqlc` + `pgx/v5`) for `users`, `auth_identities`, `email_otp_challenges`, `devices`, `refresh_tokens`, `user_sync_state`, `sync_changes`, annotations, `workspace_items`, `search_scopes`, `reading_sessions`, `ignored_books`, `user_library_items`, `device_download_history`. |
| **`T-005`** | **Cryptographic Identity & JCS Module** | `T-001` | `db_identity` validator (`SessionContext` guard), Ed25519 keypair/signature verifier (`kid` + `revoked_key_ids` + anti-rollback), and **RFC 8785 (JCS)** JSON canonicalizer shared by Go API, Rust core, and publisher CLI. |

---

## Phase 2: Corpus Ingestion & Offline Pipeline (`AMD-01`, `AMD-03`)

| Task | Title | Dependencies | Key Deliverables & Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **`T-006`** | **Offline Publisher CLI Parser (`E:\جبرئیل`)** | `T-003` | `maktaba-ingest` CLI (runs offline on publisher workstation only) reading authorized `E:\جبرئیل` `ContentF`, `ContentP`, `Title`, `PDF`, `Thumbnails`; parses tags into `content_json` + NFC `body_display`; separates `footnotes`; maps `BookTypes` → `book_format`; preserves `is_print_verified` only with provenance. |
| **`T-007`** | **Zstd Compressor & Immutable `book.db` Packer** | `T-006` | Deterministic `book.db` builder (`VACUUM` + `PRAGMA quick_check`), Zstd level-19 `.db.zst` packer, `qpdf` PDF linearization, WebP thumbnail generator, dual SHA-256 computation. |
| **`T-008`** | **Cloudflare R2 Signed Manifest Generator** | `T-005`, `T-007` | Emits `catalog-v{N}.json` (`db_artifact`, optional `pdf_artifact`, `font_packs`) canonicalized via RFC 8785 + signed `.sig` (`Ed25519`), uploads immutable artifacts to R2/LocalCaddy. |
| **`T-009`** | **Client Resumable Downloader & Atomic Installer** | `T-003`, `T-008` | Chunked HTTP Range downloader (Android `WakeLock`/`WorkManager`, iOS `URLSession`), `RequiredFreeDiskBytes(S, K)` pre-flight guard (`AT-06`), dual SHA-256 + `PRAGMA quick_check` + atomic `rename()`, incremental Tantivy index trigger. |
| **`T-010`** | **Durable Guest Migration Journal** | `T-003`, `T-005` | `guest_migration_journal` state machine (`INITIATED→STAGED→PUSHING→VERIFIED→FINALIZED`), topological `id_remap` (`AT-03`), crash-safe `change_id` reuse (`AT-02`), post-ack cleanup. |

---

## Phase 3: Search & Dictionary Engine (Rust Tantivy — `AMD-07`)

| Task | Title | Dependencies | Key Deliverables & Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **`T-011`** | **Rust Tantivy Core Indexer (`search-core`)** | `T-001` | Tantivy `MmapDirectory` index (`doc_type='passage'` + facets `author_id`, `category_id`, `century_hijri`, `book_format`, `is_print_verified`, `is_footnote`) with `ar-v1`, `ur-v1`, `en-v1` tokenizers and incremental per-book segment updates. |
| **`T-012`** | **Dual-Profile Character Normalization (`islamic-text-norm`)** | `T-011` | `body_exact` (NFC + tatweel strip; **never** collapses `ہ`, `ھ`, `ة`) and `body_broad` (keeps `U+06BE ھ` distinct from `U+06C1 ہ`), emitting 0-based Unicode scalar `[start, end)` offset maps for `<mark>` highlighting (`AT-05`). |
| **`T-013`** | **Dictionary Headword Tantivy Index & Lookup** | `T-011`, `T-012` | Dedicated `index/dict/` Tantivy index over `dictionary_entries` (`headword_display`, `headword_exact`, `headword_broad`, `root_ar`) supporting exact, prefix, and broad lookup in `<10 ms` p95. |
| **`T-014`** | **Flutter-Rust FFI Bridge (`flutter_rust_bridge` v2)** | `T-011`–`T-013` | Async non-blocking FFI bindings for `aarch64-linux-android`, `armv7-linux-androideabi`, `aarch64-apple-ios`; bounded mobile `IndexWriter` heap (15–32 MB). |
| **`T-015`** | **Gate E Automated Tantivy Benchmarks** | `T-014` | Criterion + mobile integration benchmarks on 5 GB representative corpus proving **`<10 ms` p95** dictionary & term search latency, measuring $\alpha_{\text{idx}}$ and peak RSS. |

---

## Phase 4: UI/UX, BiDi, Verification & Hadith Accuracy (`AMD-02`, `AMD-04`)

| Task | Title | Dependencies | Key Deliverables & Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **`T-016`** | **Flutter Typography & RTL/BiDi Engine** | `T-001` | Logical directional layouts (`EdgeInsetsDirectional`), `dir="auto"`/FSI-PDI BiDi isolation, per-script fonts (`Amiri` bundled + signed on-demand Nastaliq R2 font pack), Harakat toggle, Light/Sepia/Dark/AMOLED (≥4.5:1 contrast). |
| **`T-017`** | **Strict `is_print_verified` (`موافق للمطبوع`) UI Guardrail** | `T-003`, `T-016` | UI & citation formatter suppress `موافق للمطبوع` badge and *"Print-Verified Only"* claims unless `is_print_verified == 1` + valid provenance metadata exist in Ed25519-verified `book_meta` (`AT-17`). |
| **`T-018`** | **Edition-Aware Hadith & Ayah Resolution (`passage_anchors`)** | `T-003`, `T-016` | Resolves `ref_uri` (`hadith:...`, `quran:...`) to exact `passage_id` + `char_offset` without duplicating passage text; powers `حوالہ` Copy-with-Citation with Arabic-Indic/Western numeral toggle. |
| **`T-019`** | **ICU Plural Rules & Localization (`ar`, `ur`, `en`)** | `T-016` | Externalized ICU MessageFormat bundles (Arabic 6 CLDR plural forms, Urdu/English 2 forms); zero hardcoded UI strings or string concatenations. |
| **`T-020`** | **Interactive Reader, `page_mappings` & Annotations** | `T-009`, `T-016`–`T-019` | Synchronized Unicode ↔ PDFium reader (`page_mappings`), RAM-capped PDFium DPI (`AMD-06`), separated `footnotes` drawer, bookmarks, notes, scalar & `[0,1]` PDF highlights (`AT-12`), `reading_sessions`. |

---

## Phase 5: Security, Sync & Quality Assurance

| Task | Title | Dependencies | Key Deliverables & Acceptance Criteria |
| :--- | :--- | :--- | :--- |
| **`T-021`** | **Transactional Per-User Revision Sync** | `T-004`, `T-010`, `T-020` | Go `POST /sync/push` (`SELECT ... FOR UPDATE` on `user_sync_state`), `GET /sync/pull`, `410 RESYNC_REQUIRED` + `snapshot_revision` pagination, conflict copies for `notes`/`research_workspaces`, `paused_by_privacy`, Safe Sign-Out (`AT-01`, `AT-04`, `AT-10`, `AT-11`, `AT-14`, `AT-15`). |
| **`T-022`** | **HMAC-SHA256 OTP, OAuth JWT & Secure Storage** | `T-004`, `T-005` | Go OTP endpoint (`code_hmac`, atomic `consumed_at`, rate limits, `AT-08`), Google/Apple `RS256` JWKS validator (`AT-09`), rotating refresh tokens, OS Keystore/Keychain storage, Account Export & 24h Deletion + `deleted_user_ids` DR scrubber (`AT-16`). |
| **`T-023`** | **Comprehensive Unit & Integration Test Suites** | `T-021`, `T-022` | Full automated CI coverage of `AT-01`–`AT-18`, SQLite migrations, FFI Tantivy bindings, and Guest migration recovery. |
| **`T-024`** | **Concurrency, Load & Battery-Drain Testing** | `T-015`, `T-023` | Multi-device sync stress, Oracle A1 ARM64 load test, Android `arm64-v8a` (≤ 3 GB RAM) 5 GB indexing/search RSS & `WakeLock` battery-drain profiling. |
| **`T-025`** | **Final End-to-End Audit & Production Release** | `T-024` | Verify `com.maktabatulkabeer.app` lock, zero FTS5/RC4, `<10 ms` p95 Gate E sign-off, R2 staging-to-prod cutover, signed AAB/IPA/Tauri binaries, and Production Readiness Report. |
