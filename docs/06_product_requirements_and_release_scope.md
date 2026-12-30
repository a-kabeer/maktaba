# `docs/06_product_requirements_and_release_scope.md` — Product Requirements & Evidence-Based Release Scope

- **Status:** Phase 1 Final Lock (Frozen Functional SSOT)
- **Product:** Maktabatul Kabeer (`com.maktabatulkabeer.app`)
- **Date:** 2026-12-19
- **Technical SSOT:** `AGENTS.md`, `docs/ADR-001_v1.3_unified.md`, `docs/00_product_workflow_and_copy_guide.md`, `docs/openapi.yaml`, `schemas/sqlite/001`–`004`, `schemas/json/*`
- **Downstream Consumers:** `docs/07_navigation_and_menu_map.md`, `docs/08_domain_workflows_and_state_machines.md`, `docs/09_feature_acceptance_tickets.md`

> **Governance Rule:** This document defines *what* Maktabatul Kabeer does for users across `v1.0`, `v1.1`, and `v1.2`, and *under what technical gates* each capability may ship. It never alters locked technical decisions in `ADR-001_v1.3_unified.md` and never represents unverified backend or platform work as implemented.

---

## 1. Product Vision & Platform Roles

Maktabatul Kabeer is an **offline-first, Urdu-first, cross-platform Islamic digital library** built for everyday reading, Dars-e-Nizami study, and formal scholarly research. Reading, searching downloaded books, taking notes, and copying citations must work reliably with **zero internet connection and zero account**.

| Platform | Primary Role | Core Strength | Explicit Non-Role |
| :--- | :--- | :--- | :--- |
| **Mobile (`apps/mobile`, Flutter)** | Everyday portable reading, offline study, quick lookup, annotations | Full offline SQLite + Rust Tantivy search + PDFium (`pdfrx`), distraction-free 4-tab RTL UX | Multi-pane scholarly docking (`v1.1+` Desktop); bulk corpus authoring |
| **Desktop (`apps/desktop`, Tauri 2 + React)** | Primary scholarly workstation for multi-book reading, research, and citation | Dockable multi-tab panes (`dockview-react`), keyboard navigation, native Rust Tantivy, `pdfjs-dist`, TipTap notes | Running a local Node/Next.js server; embedding production storage/publisher secrets |
| **Web (`apps/web`, Next.js 15)** | Public discovery, SEO landing, universal deep links (`/b/{book_id}/v/{vol}/p/{page}`), online reading & account portal | Zero-install reading, online search via Go `net/http` API backed by Rust Tantivy, Manage Devices, Export/Delete Account | Storing a 50 GB offline library, accessing native SQLite directly, or running local Tantivy indexes |
| **Publisher CLI (`tools/maktaba-ingest`)** | Internal offline build tool for authorized corpus packaging & signing | Deterministic `book.db.zst`, `qpdf` linearization, RFC 8785 + Ed25519 manifests | Never exposed as end-user app UI; never bypasses RC4 encryption on `E:\جبرئیل` |

### 1.1 Minimum Supported Hardware & OS Floor (`MKB-89`)

| Platform | Minimum OS / API Floor | Minimum Hardware / RAM Floor | Rationale & Scope Notes |
| :--- | :--- | :--- | :--- |
| **Android Mobile** | **Android 7.0+ (`API 24+`)** *(explicit `minSdk = 24` pin tracked for implementation; current Gradle template uses `flutter.minSdkVersion`)* | **3–4 GB RAM**, budget/midrange ARM64 SoC (**`arm64-v8a` primary supported target**; `armeabi-v7a` **unverified/provisional** — not claimed supported — until Flutter, Rust/FRB, crypto, and native dependency release artifacts are verified), eMMC 5.1 / UFS 2.x, `>= 500 MB` free OS margin | Reaches everyday South Asian / Madrasa Android hardware without imposing `Android 10.0+` cutoffs; pairs with `MKB-85` API 24+ TLS 1.2+ and bundled Ed25519 and `MKB-87` `Tier A1` profiling. |
| **iOS / iPadOS** | Current Flutter-supported iOS/iPadOS baseline | Supported 64-bit iOS/iPadOS hardware, `>= 500 MB` free OS margin | Enforces iOS ATS (`NSAllowsArbitraryLoads = false`), virtualized pagination, and RAM-aware PDFium DPI caps. |
| **Desktop (`Tauri 2`)** | Windows 10/11 (x64), macOS 14+, modern Linux | **8 GB RAM**, legacy mid-tier **Intel Core i5** (4-core class, no dedicated GPU), SATA/NVMe SSD, `>= 1 GB` free OS margin | Ensures smooth multi-tab scholarly reading and local Rust Tantivy search on everyday laptops without requiring dedicated GPUs (`MKB-87` `Tier D1`). |
| **Web (`Next.js 15`)** | Evergreen Chromium / Firefox / Safari | Desktop + mobile-throttled client profile (`MKB-87` `Tier W1`) | Online reading and server-backed search without local SQLite or local Tantivy RAM footprint. |

- **Reader Stability Requirement (`MKB-89`):** On all supported hardware floors, Unicode readers MUST use **page-chunked virtualized pagination (`<= 500` words per viewport item, never splitting extended grapheme clusters, combining marks, or `ZWNJ`/`ZWJ` sequences, and preserving shaping, BiDi context, and exact source offsets)** and **bounded text-span layout caching** (`docs/08_domain_workflows_and_state_machines.md` §3.2) with **`Mehr Nastaliq Web`** preserved as the mandatory Urdu default. All reader FPS (`>= 55 FPS`) and memory (`< 180 MB` peak RAM on `3–4 GB RAM` Android) thresholds remain **`Proposed Engineering Target — Not Yet Benchmarked`** under `MKB-87` (`TB-6`). The explicit user-controlled Urdu Naskh performance toggle remains exclusively governed by **`MKB-96`**.


---

## 2. User Personas & Scholarly Jobs-to-be-Done (JTBD)

### Persona 1: General Urdu Reader (`عام قاری`)
- **Profile:** Uses Android/iOS mobile primarily; prefers clean Nastaliq (`Mehr Nastaliq Web`), zero technical jargon, and offline reading during commute or low-connectivity periods.
- **Jobs-to-be-Done:**
  - Browse Urdu books by subject or author, download a book once, and read smoothly offline.
  - Resume from the exact last page/scroll position, switch reading themes (`Light`, `Sepia`, `Dark`, `AMOLED`), and bookmark passages without creating an account.

### Persona 2: Dars-e-Nizami / Seminary Student (`طالبِ علم`)
- **Profile:** Uses Mobile and Desktop; works across Urdu commentaries (`شروحات`) and classical Arabic texts (`متون`); relies heavily on footnotes (`حواشی`), diacritics (`اعراب`), and quick lookup.
- **Jobs-to-be-Done:**
  - Read classical texts with separated footnotes (`حواشی`) and non-destructive Harakat toggle.
  - Search exact or broad Urdu/Arabic phrases (`text_exact` default, `text_broad` opt-in) across downloaded books without losing Urdu letter distinctions (`ہ`/`ھ`, `ے`, `ں`, `ۂ`).
  - Keep personal study notes and highlights strictly separate from book text, and optionally sync them between phone and laptop.

### Persona 3: Scholar / Mufti / Researcher (`محقق / مفتی`)
- **Profile:** Primarily Desktop (`Tauri 2`) with Mobile companion; requires edition provenance, print-page fidelity, and multi-book cross-referencing.
- **Jobs-to-be-Done:**
  - Verify whether a book matches its printed edition (`موافق للمطبوع` via `AMD-02`) before citing it in fatwas or papers; clearly see `ترقيم رقمي` when unverified.
  - Copy verbatim passages with structured citations (`حوالہ`) including author, title, volume, page, and configurable Western/Arabic-Indic numerals.
  - Compare Unicode text side-by-side with scanned companion PDFs (`متن + PDF`), organize multi-tab reading sessions, and (in `v1.1`) assemble Research Workspaces (`تحقیقات`) with scoped search (`مجال البحث`) and DOCX/Markdown exports.

### Persona 4: Internal Corpus Publisher / Curator (`ناشر / منتظم` — Non-App Persona)
- **Profile:** Authorized operator running `tools/maktaba-ingest` offline on a publisher workstation.
- **Jobs-to-be-Done:**
  - Ingest authorized, unencrypted source exports (SQLite/JSONL/Shamela/EPUB/Markdown) without modifying read-only `E:\جبرئیل`.
  - Attest edition provenance (`AMD-02`), sign RFC 8785 + Ed25519 manifests, and execute rights takedowns (`rights_status = 'restricted_hidden'`, `is_hidden = 1`).

---

## 3. Hard Release Gates & Data-Safety Invariants

No gated `v1.0` cloud feature may ship unless every prerequisite gate below is **Production-Verified**:

### Gate 1 — Minimum Safe Guest-to-Single-Account Migration Gate (Non-Negotiable)
- **Rule:** If `v1.0` allows a user to work in Guest Mode (`user_data_guest.db`) and later sign in via Email OTP to enable synchronization, **all existing guest local data** (`bookmarks`, `notes`, `highlights`, `reading_progress`, `user_library_items` drafts, `reading_sessions`, `ignored_books`) **must be safely migrated to the signed-in account without silent data loss**.
- **Required `v1.0` Mechanism:** Atomic, idempotent single-account migration using `guest_migration_journal` (`INITIATED → STAGED → PUSHING → VERIFIED → FINALIZED`), topological UUID `id_remap` on collisions, stable `change_id` reuse, and clearing `user_data_guest.db` **only** after 100% of migrated rows are server-acknowledged (`acked`).
- **Hard Fallback Rule:** **If safe Guest-to-Single-Account migration is not implemented and verified end-to-end, account synchronization and Cloud Shelf write actions MUST remain disabled/unavailable in `v1.0`** rather than risking user data loss. Signing in while Gate 1 is unresolved must **never** silently migrate guest data or activate synchronization. Local Guest Mode remains fully functional regardless.
- **`v1.1` Expansion:** Advanced durable migration recovery UI, multi-account switching (`Account A ↔ Account B`), and Smart/Selective Restore workflows ship in `v1.1`.

### Gate 2 — Track B Technical Closure Gates (`TB-1`..`TB-6`)
Every unresolved technical dependency from the Phase 0 audit is tracked explicitly and referenced in the feature matrix below:

| Gate ID | Unresolved Technical Prerequisite | Blocks |
| :--- | :--- | :--- |
| **`TB-1`** | Complete `docs/openapi.yaml` (`BearerAuth`, `ErrorResponse`, all `requestBody`/response schemas, snapshot page fetch `/api/v1/sync/snapshot/page`, privacy preferences, search facets) & wire Go `net/http` handlers (`internal/auth`, `internal/sync`, `internal/account`, Go-to-Rust Tantivy search integration) to live PostgreSQL 16. *(Note: Documenting Google/Apple OAuth & `v1.1` dictionary endpoints in `openapi.yaml` is part of spec closure, **but `v1.0` Email OTP launch does NOT depend on implementing or activating OAuth (`v1.1`)**.)* | All `v1.0 — Gated` Auth, Sync, Account, Cloud Shelf, Web Search features |
| **`TB-2`** | Complete `schemas/json/*` (`db_artifact`/`pdf_artifact`, `client_updated_at`, inline footnote markers, `scroll_ratio`, `book_formats`) & SQLite `CHECK` constraints (`rights_status`, `AMD-02` in `book_meta`, **`sync_outbox.entity_type` AND `sync_state`**) + `passage_id_remap` DDL | Full manifest/sync schema validation, sync state transitions & `v1 → v2` book upgrades |
| **`TB-3`** | Fix DR `deleted_user_ids` scrubber in `03_deployment_and_ops_runbook.md` to use an **off-DB** keyed `HMAC-SHA256` ledger (never stored solely inside the restored PG dump) + provision SMTP/OTP delivery | `v1.0 — Gated` Email OTP & Account Deletion production launch |
| **`TB-4`** | Port missing core architecture contracts (`RequiredFreeDiskBytes`, Sync Conflict Matrix, Guest Migration state machine, 4 freshness states, `AT-01`–`AT-18`) into active `ADR-001_v1.3_unified.md` | Engineering/QA sign-off on Sync, Restore, and Disk Guard |
| **`TB-5`** | Authorized unencrypted corpus export (`C-05`), active production topology provisioning (current Oracle `micro-1`/`micro-2` + Caddy TLS, optional Cloudflare R2, or target static CDN), and offline production Ed25519 keys | Production catalog distribution, production object downloads, and production Web Search *(does NOT block local synthetic QA)* |
| **`TB-6`** | **Mobile-only gate:** Mobile zero-jargon Urdu copy pass (`M-02` — unit-verified), physical Android `arm64-v8a` QA (`M-03`), P0 TalkBack/VoiceOver + 200% RTL font-scaling QA, and Unified Benchmark Harness (`docs/10_release_readiness_and_device_qa.md` §6–§7, `MKB-87`): 5 GB Gate E search (`< 10 ms` warm / `< 300 ms` 500-book), virtualized Nastaliq/Naskh reader (`MKB-89` `<= 500`-word chunks + bounded text-span cache; `>= 55 FPS`, `< 180 MB` peak RAM on 3–4 GB Android API 24+ & 33+), 50-pack flaky download (`>= 99.5%`), Ed25519 verify (`< 1 ms`), and `< 30 MB` provisional `arm64-v8a` `bundletool` split — all **`Proposed Engineering Target — Not Yet Benchmarked`** (`N >= 100` runs, CPU/SoC + thermal state, warm-cache vs. fresh-process vs. genuine OS cold-cache separation) | Mobile `v1.0` store submission *(does NOT block Desktop local search)* |

---

## 4. Seven-Dimension Evidence-Based Feature Matrix

**Legend:**
- **Release:** `v1.0` (Core Offline MVP), `v1.0 — Gated` (ships in `v1.0` only when cited `TB-*` & Gate 1 pass; **ADR Policy (`MKB-88`): PG16 plaintext cloud sync flows `#13`–`#16` / `F-114`–`F-120` remain disabled in production until `P2-6` client-side E2EE verification is complete**), `v1.1` (Scholarly Power & Multi-Account), `v1.2` (Ecosystem & Advanced).
- **Availability:** `Available` (full UX), `Limited` (explicitly scoped subset), `Not Supported` (not offered on that platform).
- **Offline Support:** `Full` (read + write offline), `Read-Only` (cached/downloaded view only), `Limited` (queues changes locally until online), `Online-Only` (requires network).

| Feature / Capability | Release | Platform (Mobile / Desktop / Web) | Availability | Account Requirement | Offline Support | Dependencies | Scope Rationale |
| :--- | :---: | :--- | :--- | :---: | :---: | :--- | :--- |
| **1. Catalog Browse, Category Tree & Filters (Language, Author, Century, Format, `AMD-02` Print-Verified)** | `v1.0` | Mobile, Desktop, Web | Available (all 3) | Both (Guest default) | Full (M/D via `catalog.db`); Online-Only (Web) | `001_catalog.sql`, `GET /api/v1/catalog`, `GET /api/v1/catalog/manifest`, `crates/crypto-jcs`, `TB-5` *(prod distribution only; local QA unblocked)* | Core discovery; local `catalog.db` & Ed25519 manifest already unit-verified. |
| **2. Book Card (`بطاقة الكتاب`) & `AMD-02` Badge (`موافق للمطبوع` / `ترقيم رقمي`)** | `v1.0` | Mobile, Desktop, Web | Available (all 3) | Both | Full (M/D); Online-Only (Web) | `001_catalog.sql` (`books`, `authors`, `publishers`), `002_book.sql` (`book_meta`), `TB-2` | Mandatory fail-closed scholarly trust guardrail (`AMD-02`); unit-verified in Flutter/Desktop. |
| **3. Book Download, Pause/Resume/Cancel, Integrity Check & Local Storage Management** | `v1.0` | Mobile, Desktop; Web: Not Supported | Available (M/D); Not Supported (Web) | Both | Limited (download needs network; installed books Full offline) | `003_local_downloads.sql`, `GET /books/{objectKey}`, `crates/crypto-jcs`, OS WakeLock/`FOREGROUND_SERVICE_DATA_SYNC`, `TB-4`, `TB-5` *(prod object delivery only; local QA unblocked)* | Core offline-first pillar; `resumable_installer` & dual SHA-256 already built; includes explicit cancellation cleanup. |
| **4. Reader — Unicode (`متن`), PDF-Only (`PDF`), Hybrid (`متن + PDF`), PDF+TOC & Page Sync** | `v1.0` | Mobile, Desktop, Web | Available (all 3) | Both | Full (M/D installed books); Online-Only (Web) | `002_book.sql` (`passages`, `toc_nodes`, `page_mappings`), `pdfrx` (M), `pdfjs-dist` (D/W) | Core reading experience across all 4 `book_format` types with verified `page_mappings`. |
| **5. Reader Ergonomics: Separated Footnotes (`حواشی`), Harakat Toggle, 4 Themes & Locked Fonts** | `v1.0` | Mobile, Desktop, Web | Available (all 3) | Both | Full (M/D); Online-Only (Web) | `002_book.sql` (`footnotes`), `config/theme_tokens.json`, 4 direct-bundled SIL OFL 1.1 fonts | Direct-bundled fonts & 4 themes eliminate cold-start/offline rendering issues. |
| **6. Copy-with-Citation (`حوالہ`) with Western / Arabic-Indic Numerals & `AMD-02` Suffix** | `v1.0` | Mobile, Desktop, Web | Available (all 3) | Both | Full (M/D); Online-Only (Web) | `002_book.sql` (`book_meta`), `00_product_workflow_and_copy_guide.md`, OS clipboard | Essential scholarly output (supports both Unicode selection and PDF page-based citations); templates locked in Batch 3. |
| **7. Local Full-Text Search (`text_exact` default, `text_broad` opt-in, In-Book & Global)** | `v1.0` | Mobile, Desktop | Available (M/D); Web uses #8 | Both | Full | `crates/tantivy-index` (`normalizer.rs`), `crates/native_bridge` (M), `TB-6` *(Mobile store release only; does NOT block Desktop)* | Tantivy Urdu-first rules (`ے`, `ں`, `ۂ`, `ZWNJ`, no bare `و` AND) unit-verified (`8/8`). |
| **8. Online Web Full-Text Search (Go `net/http` API + Rust Tantivy Engine)** | `v1.0 — Gated` | Web | Available (Web); Not Supported (M/D) | Both *(Gate is infra readiness, NOT auth)* | Online-Only | Go `net/http` (`GET /api/v1/search`) invoking Rust Tantivy (`crates/tantivy-index`) — Go-to-Rust integration to be implemented and verified under `TB-1`; `TB-1`, `TB-5` | Public Guests search freely once infra is live; zero separate Axum HTTP server. |
| **9. Annotations: Bookmarks, Notes, Highlights (Unicode Scalar & PDF `[0,1]`), Reading Progress** | `v1.0` | Mobile, Desktop; Web: Signed-In Only | Available (M/D); Limited (Web: Signed-In server-persisted) | Both (M/D); Signed-In (Web) | Full (M/D via `004_user_data.sql`); Online-Only (Web via Go API → PG 16) | M/D: `004_user_data.sql`, TipTap (D); Web: Go `net/http` API → PostgreSQL 16 (zero client SQLite), `TB-1`, `TB-2` (Web) | Guest-first local study works with zero account on Mobile & Desktop; Web persists server-side for signed-in users. |
| **10. Ignore List (`قائمة التجاهل`) & Basic Multi-Tab Saved Sessions (`الجلسات المحفوظة`)** | `v1.0` | Desktop (Full); Mobile (Limited: Ignore List + automatic last-open resume); Web (Limited: Signed-In server-persisted Ignore List & session list/restore) | Available (D); Limited (M/W) | Both (M/D); Signed-In (Web) | Full (M/D); Online-Only (Web) | M/D: `004_user_data.sql` (`ignored_books`, `reading_sessions`), `tabs_json.schema.json`; Web: Go API → PG 16, `TB-1`, `TB-2` | Desktop Dockview supports multi-tab sessions; Mobile stays distraction-free; Web uses server-backed persistence. |
| **11. Universal Deep Links (`/b/{book_id}/v/{vol}/p/{page}`) & Web SEO Pages** | `v1.0` | Mobile, Desktop, Web | Available (all 3) | Both | Online-Only (Web); Limited (M/D opens local book if installed) | Next.js App Router, Android App Links, iOS Universal Links, Tauri protocol | Enables sharing exact scholarly passage links across platforms. |
| **12. Passwordless Email OTP Auth + Rotating Refresh Tokens** | `v1.0 — Gated` | Mobile, Desktop, Web | Available (all 3) | Guest → Signed-In | Online-Only (auth); Offline token retention (M/D) | `POST /api/v1/auth/otp/request`, `/api/v1/auth/otp/verify`, `/api/v1/auth/token/refresh`, `/api/v1/auth/logout`; M/D: OS Keystore/Keychain/DPAPI; Web: `HttpOnly; Secure; SameSite=Lax` cookies; `TB-1`, `TB-3` | `internal/auth` unit-verified; gated on HTTP wiring + SMTP setup (`TB-1`, `TB-3`; independent of Gate 1 & `v1.1` OAuth). |
| **13. Minimum Safe Guest-to-Single-Account Migration (Gate 1)** | `v1.0 — Gated` | Mobile, Desktop; Web: Not Supported | Available (M/D) | Guest → Signed-In | Online-Only (push); Crash-safe local journal | `004_user_data.sql` (`guest_migration_journal`), `POST /api/v1/sync/push`, `Gate 1`, `TB-1`, `TB-4` | **Mandatory data-safety gate:** if unverified, cloud sync (#14) & Cloud Shelf write (#15) must stay disabled. |
| **14. Single-Account Delta Sync (Per-User Revisions, Conflict Copies `conflict_of_id`, Safe Sign-Out)** | `v1.0 — Gated` | Mobile, Desktop, Web | Available (all 3) | Signed-In | Limited (M/D queue in `sync_outbox` offline; Web Online-Only) | `POST /api/v1/sync/push`, `GET /api/v1/sync/pull`, `POST /api/v1/sync/snapshot/init`, `GET /api/v1/sync/snapshot/page`, `004_user_data.sql` (M/D), `Gate 1`, `TB-1`, `TB-2`, `TB-4` | `internal/sync` unit-verified; gated on Gate 1 + HTTP/snapshot wiring (`TB-1`, `TB-2`, `TB-4`). |
| **15. Explicit Cloud Shelf (`میری الماری`) & On-Demand Restore (Tap-to-Download)** | `v1.0 — Gated` | Mobile, Desktop (Full); Web (Read-Only View Only) | Available (M/D); Limited: Read-Only (Web) | Signed-In | Limited (M/D Shelf edits queue offline; download needs network); Online-Only (Web) | M/D: `004_user_data.sql` (`user_library_items`, `sync_outbox`), `003_local_downloads.sql`; Web: Go API read-only view (no Add/Remove/Restore/Download); `Gate 1`, `TB-1`, `TB-2` | Strictly explicit Shelf (never mutated by bookmarks/notes); offline-queued Shelf writes require `TB-2`; Web strictly read-only. |
| **16. Manage Devices, Privacy Toggles (`paused_by_privacy`), Data Export & In-App Account Deletion** | `v1.0 — Gated` | Mobile, Desktop, Web | Available (all 3) | Signed-In | Online-Only (account actions); Local privacy toggle works offline (M/D) | `/api/v1/account/*`; Devices/Privacy: `TB-1`; Export/Deletion: `TB-1`, `TB-3` (off-DB HMAC DR scrubber) | Required for Apple/Google store compliance whenever accounts exist; follows own gates independent of Gate 1. |
| **17. Google & Apple OAuth Sign-In** | `v1.1` | Mobile, Desktop, Web | Available (all 3) | Guest → Signed-In | Online-Only | OAuth endpoints (`TB-1` `v1.1` spec), Credential Manager / `ASWebAuthenticationSession` / PKCE / Web `HttpOnly` cookies | Deferred from `v1.0`: documented in `openapi.yaml` (`v1.1` OAuth) and independent of `v1.0` Email OTP launch. |
| **18. Multi-Account Switching (`Account A ↔ Account B`) & Advanced Migration Recovery UI** | `v1.1` | Mobile, Desktop | Available (M/D); Web uses standard sign-out/in | Signed-In | Full (isolated `user_data_{id}.db` + `db_identity` guard) | `004_user_data.sql` (`db_identity`, `guest_migration_journal`), `TB-4` | High UX/edge-case surface; `v1.0` covers single-account + safe guest migration first. |
| **19. Smart & Selective Bulk Restore (`restore_sessions` Queue + 4 Freshness States)** | `v1.1` | Mobile, Desktop | Available (M/D); Not Supported (Web) | Signed-In | Limited (queue persists offline; transfer needs network) | `003_local_downloads.sql` (`restore_sessions`), `device_download_history`, `RequiredFreeDiskBytes`, `TB-4` | Complex multi-book queue & storage-budget UX; `v1.0` uses simpler On-Demand Restore. |
| **20. Research Workspaces (`تحقیقات`) with Ordering & DOCX/RTF/Markdown/HTML/XML Exports** | `v1.1` | Desktop (Full); Mobile (Limited: view/add); Web (Limited: Signed-In Read-Only `/account/workspaces`) | Available (D); Limited (M/W) | Both (M/D); Signed-In (Web) | Full (M/D); Online-Only (Web via Go API) | M/D: `004_user_data.sql` (`research_workspaces`, `workspace_items`), export generators; Web: Go API read-only view | High scholarly value, complex export surface; schema hooks already in `v1.0`. |
| **21. Saved Search Scopes (`مجال البحث` — Static Book Sets & Dynamic Rules) & Search Preview Pane** | `v1.1` | Desktop (Full); Mobile (Available); Web (Limited: Signed-In server-backed scopes) | Available (M/D); Limited (W) | Both (M/D); Signed-In (Web) | Full (M/D); Online-Only (Web via Go API + Tantivy) | M/D: `004_user_data.sql` (`search_scopes`), `rule_json.schema.json`, local Tantivy bitset filters; Web: Go API → PG 16 + server Tantivy | Builds on `v1.0` Tantivy search once core reader & catalog stabilize. |
| **22. Integrated Dictionary / Lughat (`لغت`) UI & Tap-Word Lookup** | `v1.1` | Mobile, Desktop, Web | Available (all 3) | Both | Full (M/D); Online-Only (Web via Go API) | M/D: `002_book.sql` (`dictionary_entries`), local `crates/tantivy-index` (`DictionaryIndex`); Web: Go `net/http` (`GET /api/v1/dictionary`) invoking Rust Tantivy | Backend Tantivy index exists; dedicated UI & dictionary corpus pack ship in `v1.1`. |
| **23. Split-Pane Reader (Matn↔Sharh, Arabic↔Urdu, Ayah↔Tafsir via `passage_anchors`)** | `v1.1` | Desktop (Full dockable split-pane); Mobile (Limited: quick-switch reference sheet); Web (Limited: wide-viewport comparison drawer) | Available (D); Limited (M/W) | Both | Full (M/D); Online-Only (Web) | `002_book.sql` (`passage_anchors`), `dockview-react` (D) | Requires curated `passage_anchors` data and multi-pane layout polish. |
| **24. Mobile Quote & Excerpt Studio (PDFium Page-Range Export, High-DPI PNG) & Voice Search** | `v1.1` | Mobile | Available (M); Not Supported (D/W) | Both | Full (Quote Studio); Limited (Voice Search OS-dependent) | `pdfrx`/PDFium, Android `MediaStore` + **iOS native Share/Save sheet (`UIActivityViewController` / Files / Photos)**, OS Speech API (with permission/denied/unavailable handling) | Mobile-specific scholarly sharing workflow (`AMD-06`); PDF-page-driven entry point. |
| **25. Arabic Root Morphology (`البحث الصرفي`), Hadith Takhrij (`التخريج`), Narrator Bios, Reading Courses, Citation-Grounded AI/MCP** | `v1.2` | Desktop, Web, Mobile (phased) | Planned *(deferred — zero `v1.0`/`v1.1` UI)* | Both (AI/MCP Online-Only) | Mixed | External curated morphology/rijal datasets (`UD-4`), read-only MCP endpoint, `v5.0.1` P3 5-gate Anti-Hallucination guardrails | Requires verified scholarly datasets and editorial pipelines outside `v1.0`/`v1.1`; strictly subject to `ADR-001` §6 Deliberate Anti-Roadmap (zero uncited AI fatwas) & 5-gate citation grounding. |

---

## 5. Cross-Cutting Product & Business Rules

### 5.1 Language, RTL & Typography Rules
- **Default Locale:** Urdu (`ur`, RTL) on first launch for UI strings, catalog sort/filter priority, and search profile (`ur-v1`).
- **Secondary & Tertiary Locales:** Arabic (`ar`, RTL, 6 CLDR plural forms via ICU) and English (`en`, LTR, minimal UI-only).
- **Locked Direct-Bundled Fonts:** `Mehr Nastaliq Web` (mandatory Urdu prose/UI default — **zero silent fallback**), `Amiri` (Arabic reading/Quran/Hadith, plus proposed **explicit user-controlled Urdu Naskh performance toggle** subject to `MKB-96` Urdu glyph & `ZWNJ` shaping verification), `Noto Sans Arabic` (Arabic UI/badges — distinct from unbundled `Noto Naskh Arabic` fallback candidate), `Inter` (English/numerals). Zero external CDNs; zero `Noto Nastaliq Urdu` or `Jameel Noori Nastaleeq`.
- **BiDi Isolation:** All mixed-script citations, book titles, and user notes must apply logical directional spacing and Unicode FSI/PDI (`dir="auto"`) isolation so Latin text or Western numerals never scramble RTL punctuation.
- **P0 Accessibility & 200% RTL Font Scaling (`MKB-87`):** All `v1.0` releases must pass TalkBack (Android) / VoiceOver (iOS) RTL focus traversal and plain-Urdu semantic labeling (zero jargon) plus 200% OS font-scaling checks with zero clipped `Mehr Nastaliq Web` ligatures or overlapping controls (`docs/10_release_readiness_and_device_qa.md` §7).

### 5.2 Offline Degradation & Download Cancellation Matrix (Mobile & Desktop)
Guest Mode and all offline capabilities must operate with **zero network calls and zero blocking login walls**:

| User Action | Offline Behavior (Mobile & Desktop) | User-Facing Feedback (Plain Urdu) |
| :--- | :--- | :--- |
| Browse installed/cached catalog | **Full:** Reads local `catalog.db`; visually distinguishes installed vs not-downloaded books | Passive status indicator: `آف لائن` |
| Read downloaded book, footnotes, Harakat, themes, `حوالہ` | **Full:** 100% functional | None needed (seamless) |
| Search downloaded books (`text_exact` / `text_broad`) | **Full:** Local Rust Tantivy index | None needed |
| Create/edit/delete bookmarks, notes, highlights, progress | **Full:** Persists to `user_data_*.db`; queues in `sync_outbox` if signed in | None needed |
| Tap Download on a non-installed book | **Blocked gracefully:** Shows non-jargon retry message; does not corrupt state | `آپ ابھی آف لائن ہیں۔ کتاب ڈاؤن لوڈ کرنے کے لیے انٹرنیٹ درکار ہے۔` |
| Refresh catalog manifest / Sign in / Manage Devices / Delete Account | **Disabled / Blocked gracefully** with clear offline prompt | `یہ سہولت آن لائن ہونے پر دستیاب ہوگی۔` |
| Sign out while `sync_outbox` has unsynced items | **Blocked by Safe Sign-Out guard:** Prevents silent data loss | `آپ کے کچھ نوٹس ابھی محفوظ نہیں ہوئے۔ باہر نکلنے سے پہلے محفوظ کرنے کا انتظار کریں۔` |

- **Download Cancellation Rule:** Users can explicitly **Cancel (`منسوخ کریں`)** any active or paused download (in addition to Pause/Resume). Cancelling immediately aborts the HTTP transfer, deletes incomplete `.part` and `.tmp` files from `staging/`, and removes or resets the `staging` row in `local_downloads.db` so zero orphan temporary files remain on disk.

### 5.3 Guest vs Signed-In Capability Boundaries & Privacy Reactivation
- **First Launch:** Enters Guest Mode (`user_data_guest.db`) immediately with zero login modal.
- **Public Web Search Without Auth:** On Web, `v1.0 — Gated` for `/search` is an infrastructure/release-readiness gate (`TB-1`, `TB-5`), **not** an authentication wall. Once enabled, Guests search the public corpus freely without signing in.
- **No Implicit Cloud Shelf:** Creating a bookmark, highlight, or note **never** silently adds a book to Cloud Shelf (`user_library_items`). Cloud Shelf changes only via explicit user action (`الماری میں شامل کریں` / `الماری سے ہٹائیں`) on Mobile and Desktop; Web Cloud Shelf is strictly **read-only**.
- **Local Books Survive Sign-Out:** Signing out or revoking a device (`401 DEVICE_REVOKED`) **never** deletes downloaded book files (`books/`) or `catalog.db`.
- **Privacy Toggle Pause & Reactivation (`v1.0 — Gated`):**
  - **Pause:** Turning off sync marks pending `sync_outbox` rows `paused_by_privacy`, keeps local data intact, and leaves cloud records untouched unless explicitly purged.
  - **Reactivation:** Turning sync back on transitions `paused_by_privacy` outbox rows back to `pending` and resumes pushing using their existing stable `change_id`s — guaranteeing zero lost local edits and zero duplicate cloud records.
- **Evidence-Based Store Privacy Disclosures (`MKB-86`):** While Guest Mode is 100% account-free and PG16 plaintext cloud sync remains disabled until `P2-6` E2EE verification (`MKB-88`), store Data Safety / App Privacy labels MUST NOT be pre-promised as `"No data collected"` prior to completing the 4-surface pre-submission audit (CDN/hosting logs, transitive SDKs, download/catalog/typo-report HTTP traffic, and enabled optional account/sync metadata) in `docs/03_deployment_and_ops_runbook.md` §8.2 and `docs/10_release_readiness_and_device_qa.md` §8.

### 5.4 Book Format Behavior Matrix (`book_format`)
| `book_format` | Plain Urdu Label | Reader Behavior |
| :--- | :---: | :--- |
| `unicode` | `متن` | Unicode text pane only; structured footnotes (`حواشی`, if available), Harakat toggle, text search, scalar highlights, text-selection `حوالہ`, dictionary lookup (`v1.1`). PDF toggle hidden. |
| `pdf_only` | `PDF` | PDF renderer only (`pdfrx` on Mobile, `pdfjs-dist` on Desktop/Web); PDF `[0,1]` highlights, page bookmarks, page-number jump, **page-based `حوالہ` citation**, Quote Studio (`v1.1`). Harakat toggle, Unicode text search & dictionary lookup hidden. |
| `hybrid_pdf_unicode` | `متن + PDF` | Both Unicode and PDF modes available. Mode switch is shown **only** when valid `page_mappings(passage_id ↔ pdf_page_no)` exist, preserves reading position on switch, and never fabricates passage-to-page mappings. Controls adapt dynamically to active mode. |
| `pdf_with_toc_index` | `PDF` *(with TOC)* | PDF renderer with navigable `toc_nodes` outline jumping directly to `pdf_page_no`, PDF annotations, **page-based `حوالہ` citation**, Quote Studio (`v1.1`). Unicode text-selection, Harakat & dictionary lookup remain hidden. |

### 5.5 Fail-Closed Print Verification (`AMD-02`) & Rights Takedown Rules
- **Fail-Closed 4-State Print Parity & 3-Level Provenance (`AMD-02` / `MKB-83`):**
  - **4-State `print_parity_status`:** `VERIFIED` (strictly bound to `FULL_EDITION` / `FULL_EDITION:<detail>`), `PARTIAL` (`PARTIAL:<scope>`), `NOT_VERIFIED` (`NONE`), and `MISMATCH` (`MISMATCH:<scope>`). Non-`NOT_VERIFIED` states require `print_parity_evidence_ref` referencing a live **`VERIFIED` `PARITY_AUDIT_LOG`** artifact and UTC `print_parity_verified_at_utc`. Legacy `is_print_verified == 1` is a compatibility projection valid **only** when `effective_print_parity_status == 'VERIFIED'` alongside valid `edition_label`, `publisher_id`, `source_hash`, and verified Ed25519 manifest signature.
  - **3-Level `text_provenance_level` Badging:**
    - `LEVEL_1_PRINT_VERIFIED_PROOFREAD`: Green verification badge + `[ترقيم الكتاب موافق للمطبوع]` — requires `print_parity_status == 'VERIFIED'` + live `VERIFIED` `PARITY_AUDIT_LOG`.
    - `LEVEL_2_DIGITIZED_UNICODE`: Neutral provenance badge stating upstream source, declared `print_parity_coverage`, and explicit parity warning whenever `effective_print_parity_status != 'VERIFIED'`.
    - `LEVEL_3_MACHINE_OCR`: Amber **"Machine OCR — Verify Against Scan"** banner + one-tap scanned-page viewer; always emits `print_parity_status = 'NOT_VERIFIED'` until independently proofread.
  - **Parity-Span Reconciliation & Runtime Suppression:** `edition_parity_spans` enforces non-overlapping volume/page ranges consistent with edition-level `print_parity_status` (zero spans on `NOT_VERIFIED`, zero non-`VERIFIED` spans on `VERIFIED`, zero `MISMATCH` spans on `PARTIAL`, non-empty `offset_note` on `MISMATCH`). If a `PARITY_AUDIT_LOG` artifact is missing, wrong type, or `REVOKED`, runtime evaluation MUST fail closed by downgrading `effective_print_parity_status` to `NOT_VERIFIED` and `effective_text_provenance_level` from `LEVEL_1_PRINT_VERIFIED_PROOFREAD` to `LEVEL_2_DIGITIZED_UNICODE`.
  - **`حوالہ` Citation Caveats (All 4 States):** `VERIFIED` → `[ترقيم الكتاب موافق للمطبوع]` / `[موافق للمطبوع]`; `PARTIAL` → explicit partial-coverage caveat (`ترقيم جزوی موافق للمطبوع` + `print_parity_coverage`); `NOT_VERIFIED` → `ترقيم رقمي` (omit `[موافق للمطبوع]`); `MISMATCH` → explicit pagination-mismatch caveat (`ترقيم میں اختلاف — اصل مطبوعہ سے مراجعت کریں`). Governs Book Cards, Reader headers, `حوالہ` copy, parity search filters, and public Web book pages.
- **Jurisdictional/Edition Rights Governance, Immutable Evidence & Distribution Gate (`MKB-84`):**
  - **Works vs. Editions & Strict Territory Evaluation:** Public distribution is governed by `works` (`underlying_text_status`) separated from `editions`, a `NO DELETE` `jurisdictions` registry (exact territory overrides `GLOBAL`; invalid/unregistered codes fail closed with zero `GLOBAL` fallback), and versioned `rights_manifest` (`critical_edition_apparatus_cleared = 1`, `NO DELETE`, immutable identity, `policy_version + 1`, `overdue_review_policy`, append-only `rights_audit_log`).
  - **Immutable Evidence & Two-Stage Distribution Gate:** `evidence_artifacts` enforces immutable metadata, a single combined `BEFORE UPDATE` trigger (`trg_evidence_artifacts_validate_update`), terminal `REVOKED` state, and append-only `evidence_audit_log`. `content_artifacts` separates `is_rights_eligible` from `is_artifact_ready`, requiring both (`is_distributable = 1`) in parameterized `schemas/sqlite/queries/distribution_gate.sql`.
  - **WORM Security Boundary, Atomic Migrations & Synthetic Labeling:** SQLite constraints/triggers enforce database-level application integrity only; authoritative legal evidence and compliance audit exports MUST reside outside SQLite in WORM / immutable object storage with externally signed audit logs. Forward-only migrations run atomically under `BEGIN IMMEDIATE` + `PRAGMA foreign_keys = ON` + `PRAGMA user_version`, and all non-production fixtures carry **`SYNTHETIC TEST FIXTURE — NOT A LEGAL RIGHTS DETERMINATION`**.
- **Public Attribution & 72-Hour Rights Takedown SLA (`MKB-86`, `is_hidden = 1`) — Operational & Technical Boundaries:**
  1. **Public Attribution & Contact Channel:** Every catalog/book view displays work/edition copyright attribution and links to a dedicated rights-holder contact channel governed by the **72-hour takedown SLA** (`<= 24h` written acknowledgement; `<= 72h` evidence review and temporary distribution suspension) in `docs/03_deployment_and_ops_runbook.md` §8.5.
  2. **Temporary Suspension vs. Final Legal Determination, Verifiable Purge & Emergency Edge-Block Fallback:** A credible claim triggers **temporary distribution suspension** (`rights_manifest` → `RESTRICTED`, `policy_version + 1`, `rights_status = 'restricted_hidden'`, `is_hidden = 1`, Ed25519 manifest re-signing, public catalog/search/Web removal, and `micro-1` plus active CDN/R2 mirror removal/cache purge verified via HTTP `404`/`403`/`410`/`451` probes with recorded UTC purge timestamps and an emergency Caddy/WAF edge-block fallback if cache purge lags or fails, all within 72 hours), strictly distinct from a subsequent **final legal determination** (`REVOKED` + terminal `evidence_artifacts` revocation, or documented reinstatement) with an external WORM audit trail.
  3. **User Annotation Preservation:** Any pre-existing bookmarks, notes, and highlights in `user_data_*.db` remain preserved and readable by the user.
  4. **Already-Downloaded Offline Copies (No Remote-Deletion Guarantee):** Hiding or revoking a public catalog listing and purging `micro-1`/CDN/R2 mirrors stops all new discovery and downloads, but does **not** remotely delete an already-downloaded offline `book.db`/`.pdf` on a user's device; Maktaba never promises technically impossible remote erasure of offline copies.

### 5.6 Zero-Jargon UI Copy Policy & Deliberate Anti-Roadmap (`v5.0.1`)
All UI labels, buttons, tooltips, empty states, and error dialogs across Mobile, Desktop, and Web must obey `docs/00_product_workflow_and_copy_guide.md`. Internal identifiers (`SQLite`, `Tantivy`, `Zstd`, `SHA-256`, `Ed25519`, `hybrid_pdf_unicode`, `REVISION_MISMATCH`, `conflict_of_id`, `API: ok`) must **never** appear in user-facing text. Permanent product guardrails (`ADR-001` §6): zero ads/tracking, zero paywalls on sacred texts, zero mandatory login walls, and zero uncited AI fatwas.

---

## 6. Unresolved Technical Dependencies Summary (Tracked for Phase 4 / Track B)

- **Gate 1 & PG16 E2EE Sync Blocker (`MKB-88`):** Minimum Safe Guest-to-Single-Account Migration (`Gate 1`) and **`P2-6` client-side E2EE verification** must both be verified before enabling cloud sync or Cloud Shelf writes in production. Plaintext PG16 sync remains disabled until `P2-6` E2EE verification; unrelated local offline features remain unaffected.
- **`TB-1`–`TB-6`:** Explicitly scoped in Section 3 and Section 4 above (`TB-2` includes both `sync_outbox.entity_type` and `sync_state` `CHECK` constraints; `TB-5` covers production distribution/downloads/web search without blocking local QA; `TB-6` is Mobile-only; OAuth in `TB-1` does not block `v1.0` Email OTP). `docs/07_navigation_and_menu_map.md` tags every affected menu action with its exact gate ID and implementation status. *(Note: `TB-1`–`TB-4` specification artifacts — `openapi.yaml`, JSON/SQLite/PostgreSQL schemas, off-DB scrubber drill, and `ADR-001 v1.3` — are closed as of `F-10`/`F-11`; runtime HTTP/PG wiring, SMTP/production host provisioning, `P2-6` E2EE sync verification, and Mobile device QA remain gated until Production-Verified.)*
