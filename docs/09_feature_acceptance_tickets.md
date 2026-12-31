# `docs/09_feature_acceptance_tickets.md` — Vertical Feature Implementation Backlog & Acceptance Tickets

- **Status:** Frozen Phase 3 Functional SSOT (Locked to Frozen SSOT: `docs/06`, `docs/07`, `docs/08`)
- **Product:** Maktabatul Kabeer (`com.maktabatulkabeer.app`)
- **Date:** 2026-12-19
- **Upstream SSOT:** `AGENTS.md`, `docs/ADR-001_v1.3_unified.md`, `docs/00_product_workflow_and_copy_guide.md`, `docs/06_product_requirements_and_release_scope.md`, `docs/07_navigation_and_menu_map.md`, `docs/08_domain_workflows_and_state_machines.md`
- **Ticket Range:** `F-101`–`F-127` (27 vertical implementation tickets across 3 release waves; Feature `25` explicitly deferred to `v1.2`)

> **Engineering Backlog Rule:** Every ticket below translates the frozen Phase 1–2 specifications directly into a build-ready vertical slice without reopening product architecture. Planned APIs and integrations are explicitly tagged (`Planned — TB-X` / `Integration Pending`) and never represented as already implemented. All locked identifiers (`1`–`25`, `ACT-01`–`ACT-31`, `Domain 1`–`9`, `Gate 1`, `TB-1`–`TB-6`) are preserved verbatim.

---

## 1. Release Wave Execution Order & Traceability Matrix

| Ticket | Title | Release | Domain(s) | PRD Feature(s) | Action ID(s) | Implementation Status | Gates |
| :--- | :--- | :---: | :---: | :---: | :--- | :--- | :--- |
| **`F-101`** | Catalog Discovery, Filters, Hidden Books & Guest-Local Ignore List | `v1.0` | D1 | `1`, `10` | `ACT-01`, `ACT-15` | `Existing — Verified` *(prod R2: `Planned — TB-5`)* | `TB-5` *(prod only; local QA: `None`)* |
| **`F-102`** | Signed Catalog Manifest Refresh & Atomic Swap | `v1.0` | D1 | `1` | `ACT-02` | `Integration Pending` | `TB-2`, `TB-5` *(prod only)* |
| **`F-103`** | Book Card & Fail-Closed 6-Condition `AMD-02` Provenance | `v1.0` | D1 | `2` | `ACT-03` | `Existing — Verified` *(DB `CHECK`: `Planned — TB-2`)* | `TB-2` |
| **`F-104`** | Download Manager: Disk Guard, `If-Range`/`ETag`, Atomic DB+PDF Set & Reconciliation | `v1.0` | D2 | `3` | `ACT-04` | `Integration Pending` | `TB-4`, `TB-5` *(prod delivery only)* |
| **`F-105`** | Local Book Binary Deletion & Annotation Isolation | `v1.0` | D2 | `3` | `ACT-05` | `Schema Ready` | `None` |
| **`F-106`** | Four-Format Reader, TOC Jump, Page Mapping & RAM-Aware PDF | `v1.0` | D3 | `4` | `ACT-06`, `ACT-07` | `Existing — Verified` (M) / `Schema Ready` (D) / `Integration Pending` (W) | `None` |
| **`F-107`** | Reader Ergonomics: Structured Footnotes, Harakat, 4 Themes & Locked Fonts | `v1.0` | D3 | `5` | `ACT-08`, `ACT-09` | `Existing — Verified` (M/D) / `Integration Pending` (W) | `None` |
| **`F-108`** | Copy-with-Citation (`حوالہ` — Unicode & PDF) & Universal Deep Links | `v1.0` | D3 | `6`, `11` | `ACT-10`, `ACT-16` | `Existing — Verified` (`ACT-10`) / `Integration Pending` (`ACT-16`) | `None` |
| **`F-109`** | Local Full-Text Search (Rust Tantivy `text_exact`/`text_broad`, Urdu Rules) | `v1.0` | D4 | `7` | `ACT-11` | `Existing — Verified` *(Mobile 5 GB Gate E: `Planned — TB-6`)* | `TB-6` *(Mobile store only; Desktop: `None`)* |
| **`F-110`** | Local Guest Annotations (Bookmarks, Notes, Highlights, Progress) | `v1.0` | D5 | `9` | `ACT-13` | `Schema Ready` | `None` *(M/D local)* |
| **`F-111`** | Local Reading Sessions (Desktop Multi-Tab & Mobile Auto-Resume) | `v1.0` | D7 | `10` | `ACT-14` | `Schema Ready` | `None` *(M/D local)* |
| **`F-112`** | Offline Publisher CLI (`maktaba-ingest`) & Separate `TB-5` Publishing + Rights Takedown | `v1.0` *(Internal)* | D9 | Persona 4 | Offline CLI | `Existing — Verified` (CLI) / `Planned — TB-5` (R2 publish) | `C-05`, `TB-2`, `TB-5` |
| **`F-113`** | Online Web Full-Text Search (`/search` — Go `net/http` + Rust Tantivy) | `v1.0 — Gated` | D4 | `8` | `ACT-12` | `Planned — TB-1` | `TB-1`, `TB-5` *(infra gate, Guest-accessible)* |
| **`F-114`** | Email OTP Auth, Rotating Refresh Tokens, Safe Sign-Out & `AUTHENTICATED_LOCAL_ONLY` | `v1.0 — Gated` | D8 | `12` | `ACT-17`, `ACT-21` | `Integration Pending` *(HTTP/SMTP `Planned — TB-1/TB-3`)* | `TB-1`, `TB-3` *(independent of Gate 1)* |
| **`F-115`** | Gate 1: Minimum Safe Guest-to-Single-Account Migration & Crash/Session Recovery | `v1.0 — Gated` | D8 | `13` | `ACT-18` | `Integration Pending` | `Gate 1`, `TB-1`, `TB-4` |
| **`F-116`** | Single-Account Delta Sync, Conflict Copy Resolution, `410` Snapshot & Web Draft Guard | `v1.0 — Gated` | D5 | `9`, `14` | `ACT-13`, `ACT-19` | `Integration Pending` *(HTTP/snapshot `Planned — TB-1`)* | `Gate 1`, `TB-1`, `TB-2`, `TB-4` |
| **`F-117`** | Explicit Cloud Shelf (M/D Full, Web Read-Only), On-Demand Restore & Web Sessions/Ignore | `v1.0 — Gated` | D7 | `10`, `15` | `ACT-14`, `ACT-15`, `ACT-20` | `Schema Ready` (M/D) / `Planned — TB-1` (W/sync) | `Gate 1`, `TB-1`, `TB-2` |
| **`F-118`** | Privacy Toggles (`v1.0` Fields Only) & Idempotent `paused_by_privacy` Reactivation | `v1.0 — Gated` | D9 | `16` | `ACT-22` | `Planned — TB-1` | `TB-1` *(independent of Gate 1)* |
| **`F-119`** | Manage & Revoke Devices (`401 DEVICE_REVOKED` Safe Sign-Out) | `v1.0 — Gated` | D9 | `16` | `ACT-23` | `Planned — TB-1` | `TB-1` *(independent of Gate 1)* |
| **`F-120`** | Cloud Data Export & In-App Account Deletion (Indefinite HMAC Tombstones & `401 ACCOUNT_DELETED`) | `v1.0 — Gated` | D9 | `16` | `ACT-24` | `Planned — TB-1` | `TB-1`, `TB-3` *(independent of Gate 1)* |
| **`F-120A`** | Account-Free Local SAF Backup & Restore (JSON / Markdown / SQLite, Atomic Rollback — `MKB-90`) | `v1.0` | `docs/12` | `11A` | `ACT-24A` | `Spec Locked — MKB-90` | `None` *(Offline & Guest-Accessible)* |
| **`F-120B`** | 4-Category Local Data Reset Controls (User Data, Books, Indexes/Caches, Prefs — `MKB-90`) | `v1.0` | `docs/12` | `11A` | `ACT-24B` | `Spec Locked — MKB-90` | `None` *(Offline & Guest-Accessible)* |
| **`F-121`** | Google & Apple OAuth Sign-In | `v1.1` | D8 | `17` | `ACT-25` | `Planned — TB-1` | `TB-1` (`v1.1` OAuth) |
| **`F-122`** | Multi-Account Switching (`db_identity` Guard) & Smart/Selective Bulk Restore | `v1.1` | D8, D9 | `18`, `19` | `ACT-26` | `Schema Ready` | `TB-1`, `TB-4` |
| **`F-123`** | Saved Search Scopes (`مجال البحث`) & Desktop Search Preview Pane | `v1.1` | D4 | `21` | `ACT-27` | `Schema Ready` (M/D) / `Planned — TB-1` (W) | `TB-1` (W), `TB-2` |
| **`F-124`** | Research Workspaces (`تحقیقات`), `409 PARENT_DELETED` Guard & Scholarly Exports | `v1.1` | D5 | `20` | `ACT-28` | `Schema Ready` (M/D) / `Planned — TB-1` (W) | `TB-1` (W) |
| **`F-125`** | Integrated Dictionary / Lughat (`لغت`) — Local & Web Tantivy Headword Lookup | `v1.1` | D6 | `22` | `ACT-29` | `Existing — Verified` (engine) / `Planned — TB-1` (W route) | `TB-1` (`v1.1` dict route), `TB-5` (W) |
| **`F-126`** | Split-Pane Reader & Ayah/Hadith Anchor Jump (`passage_anchors`) | `v1.1` | D3 | `23` | `ACT-30` | `Schema Ready` | `None` |
| **`F-127`** | Mobile PDF Quote Studio (`MediaStore` / `UIActivityViewController`) & Voice Search | `v1.1` | D3, D4 | `24` | `ACT-31` | `Planned — v1.1` | `None` |

> **Deferred Scope Guardrail (`v1.2`):** PRD Feature **`25`** (Arabic Root Morphology `البحث الصرفي`, Hadith Takhrij `التخريج`, Narrator Bios, Reading Courses, Citation-Grounded AI/MCP) is strictly deferred to `v1.2`. **Zero tickets, menu entries, or UI stubs** are authorized in `v1.0` or `v1.1`.

---

## 2. Wave 1 — `v1.0` Core Offline & Public Reading MVP (`F-101`–`F-112`)

### `F-101` — Catalog Discovery, Filters, Hidden Books & Guest-Local Ignore List
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available` for catalog; Ignore List is Signed-In Only under `F-117`)
- **Traceability:** Domain 1 | PRD Features `1`, `10` | `ACT-01`, `ACT-15`
- **Entry Points:** Mobile Tab 1 (`کتب خانہ`, `فلٹر`); Desktop `فائل → کتب خانہ کھولیں` + Catalog Pane; Web `/` and `/library`
- **Implementation Status:** `Existing — Verified` *(production catalog distribution: `Planned — TB-5`)*
- **Dependencies:** M/D: `001_catalog.sql` (`books`, `categories`, `authors`, `book_authors`, `publishers`), `004_user_data.sql` (`ignored_books`); Web: `GET /api/v1/catalog`
- **Track B Gates:** `TB-5` *(production distribution only; local synthetic QA: `None`)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** Mobile or Desktop is offline with local `catalog.db`, **When** the user opens `کتب خانہ` and filters by Urdu + Author + Format (`متن`/`PDF`/`متن + PDF`), **Then** matching books render in RTL Urdu-priority order with zero network calls or login walls.
  2. **Given** a Guest user on Mobile or Desktop ignores a book (`نظرانداز کریں`) while cloud sync is unavailable, **When** `نظرانداز کتابیں چھپائیں` is toggled on, **Then** the book is hidden locally via `user_data_guest.db:ignored_books` with zero cloud dependency.
  3. **Given** a refreshed catalog marks an already-installed book `is_hidden = 1`, **When** the user browses `کتب خانہ`, **Then** the book disappears from public listings and new downloads without automatically deleting its already-installed local binary in `books/`.

### `F-102` — Signed Catalog Manifest Refresh & Atomic Swap
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Not Supported`)
- **Traceability:** Domain 1 | PRD Feature `1` | `ACT-02`
- **Entry Points:** Mobile Tab 1 `دوبارہ جانچیں` pill; Desktop Catalog Pane `دوبارہ جانچیں`
- **Implementation Status:** `Integration Pending`
- **Dependencies:** `GET /api/v1/catalog/manifest`, `crates/crypto-jcs` (RFC 8785 JCS + Ed25519), Zstd decompress, `PRAGMA quick_check`, atomic `catalog.db` swap
- **Track B Gates:** `TB-2`, `TB-5` *(production only)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a valid newer manifest (`manifest_version > highest_verified`, unexpired `expires_at`, valid Ed25519 signature), **When** the user taps `دوبارہ جانچیں`, **Then** the client downloads `catalog.db.zst`, verifies dual SHA-256 and `PRAGMA quick_check == ok`, and atomically replaces `catalog.db`.
  2. **Given** an attacker serves a rolled-back `manifest_version`, expired manifest, revoked `kid`, or tampered signature, **When** verification runs, **Then** the update transitions to `REJECTED_KEEP_PREVIOUS`, existing `catalog.db` stays intact, and plain Urdu copy (`فہرست تازہ نہیں ہو سکی۔ موجودہ فہرست محفوظ ہے۔`) is displayed.

### `F-103` — Book Card (`بطاقة الكتاب`) & Fail-Closed 6-Condition `AMD-02` Provenance
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 1 | PRD Feature `2` | `ACT-03`
- **Entry Points:** Mobile Book Card Modal; Desktop Book Card Panel; Web `/b/{book_id}`
- **Implementation Status:** `Existing — Verified` *(SQLite `CHECK` enforcement: `Planned — TB-2`)*
- **Dependencies:** M/D: `001_catalog.sql`, `002_book.sql` (`book_meta`), `print_verification.dart`; Web: `GET /api/v1/catalog` + SSR `/b/{book_id}`
- **Track B Gates:** `TB-2`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a book (downloaded or not downloaded) where all six provenance conditions pass (`catalog.db:books.is_print_verified == 1`, independently validated `book_meta.is_print_verified == 1` attestation, valid `edition_label`, `publisher_id`, `source_hash`, and verified Ed25519 manifest signature), **When** opened on Mobile, Desktop, or `/b/{book_id}`, **Then** the badge displays `موافق للمطبوع` and matches `صرف موافق للمطبوع`.
  2. **Given** any single provenance condition is `NULL`, missing, unavailable, or fails independent validation (even if `catalog.db` marks `is_print_verified = 1`), **When** opened on Mobile, Desktop, or Web, **Then** the badge fails closed to `ترقيم رقمي` and the book is excluded from `صرف موافق للمطبوع`.

### `F-104` — Download Manager: Disk Guard, `If-Range`/`ETag` Resume, Atomic DB+PDF Artifact-Set & Post-Rename Reconciliation
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Not Supported`)
- **Traceability:** Domain 2 | PRD Feature `3` | `ACT-04`
- **Entry Points:** Mobile Book Card (`ڈاؤن لوڈ کریں` / `روکیں` / `جاری رکھیں` / `منسوخ کریں`), Tab 1 Downloads icon, Tab 4 Storage; Desktop Book Card, `فائل → ڈاؤن لوڈ منیجر`
- **Implementation Status:** `Integration Pending`
- **Dependencies:** `GET /books/{objectKey}`, `003_local_downloads.sql`, `crates/crypto-jcs`, `PRAGMA quick_check`, `crates/tantivy-index`, Android `FOREGROUND_SERVICE_DATA_SYNC`, iOS `URLSession`
- **Track B Gates:** `TB-4` (disk formula), `TB-5` *(production R2 delivery only; local QA unblocked)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** free disk space is below `RequiredFreeDiskBytes(S, K)` (`K=2` Mobile / `K=4` Desktop, OS margin 500 MB / 1 GB), **When** the user taps `ڈاؤن لوڈ کریں`, **Then** the download is blocked pre-flight with the plain Urdu storage notice.
  2. **Given** a download pauses at 50% against version A (`ETag` A) and the server replaces the object with version B (`ETag` B), **When** the user resumes, **Then** `If-Range` + explicit `ETag`/`Content-Range` validation (`206`/`200`/`412`/`416`) rejects appending to the stale `.part`, deletes `.part`, and restarts cleanly from byte `0` against refreshed verified metadata.
  3. **Given** a `hybrid_pdf_unicode` book verifies `book.db` inside `staging/{book_id}_v{ver}/` and then `pdf_artifact` fails or the user taps `منسوخ کریں`, **When** cleanup runs, **Then** the entire `staging/{book_id}_v{ver}/` directory is deleted and no partial book is exposed in `books/{book_id}/v{ver}/`; if a previously installed valid version (`v{old}`) already exists on disk, that previous version and its usable `INSTALLED` status are preserved untouched, returning to `NOT_INSTALLED` **only** when no valid installed version exists.
  4. **Given** all required artifacts pass verification and `staging/{book_id}_v{ver}/` is atomically renamed to `books/{book_id}/v{ver}/`, **When** the app crashes before `local_downloads.db` commits `installed` and restarts, **Then** startup reconciliation validates the committed artifact set and reconciles `local_downloads.db` to `INSTALLED` (triggering `INDEXING` if needed) without deleting or redownloading the valid book.
  5. **Given** a download pauses at 60% against an unchanged remote object (matching strong `ETag`), **When** the user taps `جاری رکھیں` and the server responds with `206 Partial Content` and matching `ETag` and `Content-Range`, **Then** transfer resumes from the existing `.part` byte offset without restarting from byte `0`, passes dual checksum + `PRAGMA quick_check` verification, and commits atomically to `INSTALLED`.

### `F-105` — Local Book Binary Deletion & Annotation Isolation
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Not Supported`)
- **Traceability:** Domain 2 | PRD Feature `3` | `ACT-05`
- **Entry Points:** Book Card `آلے سے ہٹائیں`, Mobile Tab 4 Storage & Library, Desktop Download Manager
- **Implementation Status:** `Schema Ready`
- **Dependencies:** `003_local_downloads.sql`, local filesystem (`books/{book_id}/v{ver}/*`), `crates/tantivy-index` (`Term(book_id)` deletion)
- **Track B Gates:** `None`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** an installed book has 5 notes and 2 bookmarks in `user_data_*.db`, **When** the user confirms `آلے سے ہٹائیں`, **Then** `books/{book_id}/v{ver}/*` (`book.db` and `book.pdf`) and its Tantivy `Term(book_id)` segment are removed while all 5 notes and 2 bookmarks remain intact in `user_data_*.db`.

### `F-106` — Four-Format Book Reader, TOC Jump, Page Mapping & RAM-Aware PDF Rendering
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 3 | PRD Feature `4` | `ACT-06`, `ACT-07`
- **Entry Points:** Book Card `مطالعہ کریں`, Search Result jump, Bookmark/Note jump, Desktop `dockview-react` Reader tab, Web `/b/{book_id}/v/{vol}/p/{page}`
- **Implementation Status:** `Existing — Verified` (M) / `Schema Ready` (D) / `Integration Pending` (W SSR route)
- **Dependencies:** M/D: `002_book.sql` (`passages`, `toc_nodes`, `page_mappings`, `book_meta`), `pdfrx` (M), `pdfjs-dist` (D); Web: Go API + Next.js SSR + `pdfjs-dist`
- **Track B Gates:** `None`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** books of each format (`unicode`, `pdf_only`, `hybrid_pdf_unicode`, `pdf_with_toc_index`), **When** opened in Reader, **Then** the Reader enters the matching ready state (`READY_UNICODE`, `READY_PDF`, `READY_UNICODE ↔ READY_PDF`, `READY_PDF_WITH_TOC`) and hides controls invalid for that format (e.g., Harakat/Unicode selection/Dictionary hidden in PDF-only modes).
  2. **Given** a `hybrid_pdf_unicode` book has verified `page_mappings` for passage P → PDF page 14, **When** the user toggles `متن` ↔ `PDF`, **Then** it switches directly to page 14; if `page_mappings` is absent for the passage, the toggle stays hidden/disabled without guessing.
  3. **Given** Mobile runs on a $\le 3$ GB RAM device vs. a $> 3$ GB RAM device, **When** rendering a PDF page via `pdfrx`, **Then** render DPI caps at `150 DPI` ($\le 3$ GB) and `300 DPI` ($> 3$ GB, subject to measured memory safety).
  4. **Given** a corrupt `book.db`, missing `book.pdf`, `pdfrx`/`pdfjs-dist` init error, or invalid `toc_nodes` target, **When** encountered, **Then** the Reader transitions cleanly to its defined failure state (`BOOK_CORRUPT_RECOVERY`, `PDF_ARTIFACT_MISSING`, `PDF_RENDER_ERROR`, or non-blocking Urdu TOC notice) without crashing.

### `F-107` — Reader Ergonomics: Structured Footnotes (`حواشی`), Harakat Toggle, 4 Themes & Locked Fonts
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 3 | PRD Feature `5` | `ACT-08`, `ACT-09`
- **Entry Points:** Reader `(¬1)` footnote pill / `حواشی` drawer, Reader `ظاہری ترتیبات` (Themes, Fonts, Harakat, Numerals)
- **Implementation Status:** `Existing — Verified` (M/D) / `Integration Pending` (W passage response)
- **Dependencies:** `002_book.sql` (`footnotes`), `config/theme_tokens.json` (`Light`, `Sepia`, `Dark`, `AMOLED`), 4 direct-bundled SIL OFL 1.1 fonts (`Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, `Inter`), Web `localStorage`
- **Track B Gates:** `None`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a Unicode book with structured `footnotes` records, **When** the user taps `(¬1)` or toggles Harakat, **Then** `حواشی` opens from `footnotes` via batch query and Harakat strips `[\u064B-\u065F\u0670]` at render time only without mutating `body_display` or scalar highlight offsets.
  2. **Given** a `pdf_only` book with no structured `footnotes` records, **When** rendered, **Then** the `حواشی` control is hidden and the Reader never fabricates footnotes via OCR or PDF text extraction.
  3. **Given** the app runs offline, **When** switching across all 4 themes and 4 locked fonts, **Then** zero external CDN font requests occur and neither `Noto Nastaliq Urdu` nor `Jameel Noori Nastaleeq` is loaded.

### `F-108` — Copy-with-Citation (`حوالہ` — Unicode & PDF Page-Based) & Universal Deep Links
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 3 | PRD Features `6`, `11` | `ACT-10`, `ACT-16`
- **Entry Points:** Reader Unicode selection menu (`حوالہ`), PDF toolbar page-based `حوالہ`, Desktop `Ctrl+Shift+C`, Reader `ربط شیئر کریں`, OS Universal/App Links & Web `/b/{book_id}/v/{vol}/p/{page}`
- **Implementation Status:** `Existing — Verified` (`ACT-10`) / `Integration Pending` (`ACT-16`)
- **Dependencies:** `002_book.sql` (`book_meta`), `00_product_workflow_and_copy_guide.md` templates, OS/Browser Clipboard & Share Sheet, Android App Links, iOS Universal Links, Tauri protocol, Next.js App Router
- **Track B Gates:** `None`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a user copies text in Unicode mode or taps page-based `حوالہ` in `pdf_only`/`pdf_with_toc_index`, **When** copied, **Then** the citation formats author, title, volume, page, and chosen numeral style, appending `[موافق للمطبوع]` **only** if all 6 `AMD-02` checks pass.
  2. **Given** a user opens `/b/{book_id}/v/{vol}/p/{page}` on Mobile while offline and the book is not installed, **When** the deep link routes, **Then** the app opens the Book Card showing the plain Urdu offline download notice instead of crashing.

### `F-109` — Local Full-Text Search (Rust Tantivy `text_exact` Default / `text_broad` Opt-In)
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Not Supported` — uses `F-113`)
- **Traceability:** Domain 4 | PRD Feature `7` | `ACT-11`
- **Entry Points:** Mobile Tab 2 (`تلاش`), Reader `کتاب میں تلاش`; Desktop `Ctrl+K` Global Search, `Ctrl+F` In-Book Search, Search Pane
- **Implementation Status:** `Existing — Verified` *(Mobile 5 GB Gate E benchmark & copy pass: `Planned — TB-6`)*
- **Dependencies:** `crates/tantivy-index` (`normalizer.rs`), `crates/native_bridge` (M), `002_book.sql` (`passages`), zero SQLite FTS5
- **Track B Gates:** `TB-6` *(Mobile store submission only; Desktop: `None`)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** locally installed books containing `قرآن و سنت`, `خوب‌صورت`, and `گھر`, **When** searching `قرآن و سنت` in default `متنِ اصل` (`text_exact`), **Then** bare `و` is treated as a normal word (never boolean `AND`) and `ZWNJ` is preserved.
  2. **Given** a user switches to opt-in `وسیع تلاش` (`text_broad`), **When** searching `گھر` or `خوبصورت`, **Then** `ZWNJ` collapses (`خوب‌صورت` matches `خوبصورت`) while `ھ` (`U+06BE`), `ے`, `ں`, and `ۂ` remain distinct from `ہ`/`ی`/`ن`.
  3. **Given** zero books are installed locally, **When** opening `تلاش`, **Then** the empty state prompts `تلاش کے لیے پہلے کتب خانے سے کوئی کتاب ڈاؤن لوڈ کریں۔` without errors.

### `F-110` — Local Guest Annotations (Bookmarks, Notes, Highlights, Reading Progress)
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Not Supported` for Guest — Signed-In Web covered in `F-116`)
- **Traceability:** Domain 5 | PRD Feature `9` | `ACT-13`
- **Entry Points:** Mobile Tab 3 (`محفوظات`), Reader selection/PDF toolbar; Desktop `نوٹس اور تحقیق`, TipTap Notes Pane, Reader right-click (`Ctrl+D`, `Ctrl+Shift+N`)
- **Implementation Status:** `Schema Ready`
- **Dependencies:** `004_user_data.sql` (`user_data_guest.db`: `bookmarks`, `notes`, `highlights`, `reading_progress`), TipTap (D)
- **Track B Gates:** `None` *(M/D local Guest)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a Guest user is offline on Mobile or Desktop, **When** they create a Unicode highlight (`[char_start, char_end)` scalar offsets over NFC `body_display`), a PDF highlight (`[0.0, 1.0]` normalized rects), a note, and a bookmark, **Then** all records persist to `user_data_guest.db` with `LOCAL_ONLY` state and zero `sync_outbox` rows.
  2. **Given** a user creates 3 bookmarks and 2 notes in a book, **When** checking `user_library_items`, **Then** the book was NOT implicitly added to Cloud Shelf.

### `F-111` — Local Reading Sessions (Desktop Multi-Tab & Mobile Auto-Resume)
- **Release:** `v1.0`
- **Platform:** Desktop (`Available` — full multi-tab), Mobile (`Limited` — automatic last-open book/page resume), Web (`Not Supported` locally — Signed-In Web covered in `F-117`)
- **Traceability:** Domain 7 | PRD Feature `10` | `ACT-14`
- **Entry Points:** Desktop `فائل → محفوظ نشست کھولیں` / `موجودہ نشست محفوظ کریں` (`Ctrl+S`); Mobile Tab 3 (`حالیہ مطالعہ`)
- **Implementation Status:** `Schema Ready`
- **Dependencies:** `004_user_data.sql` (`reading_sessions`), `tabs_json.schema.json`, `dockview-react` (D)
- **Track B Gates:** `None` *(M/D local)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a Desktop user opens 3 `dockview-react` Reader tabs and saves a session (`Ctrl+S`), **When** reopening the session later offline, **Then** all 3 tabs restore their exact passages and modes.
  2. **Given** a saved Desktop session references 1 uninstalled or hidden (`is_hidden = 1`) book alongside 2 installed books, **When** opened, **Then** the 2 valid tabs open cleanly and a non-blocking banner lists the skipped book with `ڈاؤن لوڈ کریں` where eligible.

### `F-112` — Internal Offline Publisher CLI (`tools/maktaba-ingest`) & Separate `TB-5` Production Publishing + 3-Way Rights Takedown
- **Release:** `v1.0` *(Internal Non-App Tooling)*
- **Platform:** Offline Publisher Workstation CLI (`Never exposed in Mobile, Desktop, or Web UI`)
- **Traceability:** Domain 9 | Persona 4 (Internal Curator) | Offline CLI
- **Entry Points:** Offline operator workstation `tools/maktaba-ingest` (Stage 1) + Separate authorized publishing pipeline (Stage 2)
- **Implementation Status:** `Existing — Verified` (CLI unit tests) / `Planned — TB-5` (production R2 publishing pipeline)
- **Dependencies:** `tools/maktaba-ingest`, `crates/crypto-jcs`, `qpdf`, authorized unencrypted corpus export (`C-05`), offline Ed25519 keys, Cloudflare R2 (`TB-5`)
- **Track B Gates:** `C-05`, `TB-2`, `TB-5`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** `tools/maktaba-ingest` runs on an authorized unencrypted export (`C-05`), **When** packaging a book, **Then** it operates strictly offline with zero network calls and zero Cloudflare R2 credentials, never modifies read-only `E:\جبرئیل` (zero RC4 bypass), verifies `PRAGMA quick_check == ok`, and emits a signed RFC 8785 + Ed25519 artifact bundle.
  2. **Given** the separate Stage 2 production publishing process receives a signed bundle under `TB-5`, **When** publishing, **Then** it verifies bundle checksums and Ed25519 signature before uploading immutable versioned objects to Cloudflare R2.
  3. **Given** an operator sets `rights_status = 'restricted_hidden'` and `is_hidden = 1` and signs a new manifest, **When** clients refresh `catalog.db`, **Then** the book disappears from public discovery and new downloads while existing user annotations stay readable and already-installed local binaries remain untouched.

---

## 3. Wave 2 — `v1.0 — Gated` Cloud, Auth, Sync, Web Search & Store Compliance (`F-113`–`F-120`)

### `F-113` — Online Web Full-Text Search (`/search` — Go `net/http` + Rust Tantivy)
- **Release:** `v1.0 — Gated` *(infrastructure gate, NOT an authentication wall)*
- **Platform:** Web (`Available`); Mobile/Desktop (`Not Supported` — use `F-109`)
- **Traceability:** Domain 4 | PRD Feature `8` | `ACT-12`
- **Entry Points:** Web `/search`
- **Implementation Status:** `Planned — TB-1`
- **Dependencies:** Go `net/http` (`GET /api/v1/search`) invoking Rust Tantivy (`crates/tantivy-index`) via Go-to-Rust integration (`TB-1`, zero separate Axum HTTP server), server-side Tantivy index (`TB-5`)
- **Track B Gates:** `TB-1`, `TB-5`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** `TB-1` and `TB-5` pass and a Web visitor is NOT signed in, **When** they search on `/search`, **Then** Go `net/http` invokes Rust Tantivy (`text_exact` default, `text_broad` opt-in) and returns paginated results with 0-based scalar `<mark>` offsets without any login prompt.
  2. **Given** the user filters Web `/search` by `صرف موافق للمطبوع`, **When** facets evaluate, **Then** Web applies the exact same 6-condition fail-closed `AMD-02` provenance rule as Domain 1.

### `F-114` — Email OTP Authentication, Rotating Refresh Tokens, Safe Sign-Out & `AUTHENTICATED_LOCAL_ONLY`
- **Release:** `v1.0 — Gated`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 8 | PRD Feature `12` | `ACT-17`, `ACT-21`
- **Entry Points:** Mobile Tab 4 (`ترتیبات → اکاؤنٹ میں داخل ہوں`, `اکاؤنٹ سے باہر نکلیں`); Desktop `اکاؤنٹ → ای میل سے داخل ہوں`, `اکاؤنٹ سے باہر نکلیں`; Web `/account`
- **Implementation Status:** `Integration Pending` *(Go `internal/auth` unit-verified; HTTP & SMTP `Planned — TB-1/TB-3`)*
- **Dependencies:** `POST /api/v1/auth/otp/request`, `/otp/verify`, `/token/refresh`, `/logout`; M/D: OS Keystore/Keychain/DPAPI; Web: `HttpOnly; Secure; SameSite=Lax` cookies; SMTP provider (`TB-3`)
- **Track B Gates:** `TB-1`, `TB-3` *(independent of `Gate 1` and `v1.1` OAuth)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a Guest user on Mobile or Desktop has 20 notes (or 0 notes) in `user_data_guest.db` and `Gate 1` is NOT active, **When** they complete Email OTP authentication, **Then** the client enters `AUTHENTICATED_LOCAL_ONLY`, `user_data_guest.db` remains untouched and active for all reads and new `LOCAL_ONLY` writes, zero rows enter `sync_outbox`, no empty account DB replaces `user_data_guest.db`, Cloud Shelf writes remain disabled, and the account UI explains that local data migration is not yet available.
  2. **Given** a stolen rotated refresh token is replayed to `POST /api/v1/auth/token/refresh`, **When** detected, **Then** the server revokes the entire `family_id`, returns `401`, and the client executes Safe Sign-Out preserving `books/` and local data.
  3. **Given** a signed-in M/D user has 1 unsynced item in `sync_outbox`, **When** they tap `اکاؤنٹ سے باہر نکلیں`, **Then** Safe Sign-Out blocks silent sign-out with the plain Urdu warning; on Web, logout clears `HttpOnly` cookies and React Query cache.

### `F-115` — Gate 1: Minimum Safe Guest-to-Single-Account Migration & Crash/Session-Expiry Recovery
- **Release:** `v1.0 — Gated`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Not Supported` — no local Guest DB)
- **Traceability:** Domain 8 | PRD Feature `13` | `ACT-18`
- **Entry Points:** Automatic post-OTP transition (or `AUTHENTICATED_LOCAL_ONLY` → `INITIATED` once `Gate 1` activates)
- **Implementation Status:** `Integration Pending`
- **Dependencies:** `004_user_data.sql` (`guest_migration_journal`, `db_identity`), `POST /api/v1/sync/push`
- **Track B Gates:** **`Gate 1`**, `TB-1`, `TB-4`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a Guest user has notes, bookmarks, highlights, reading progress, and sessions in `user_data_guest.db` and signs in with `Gate 1` active, **When** the app crashes mid-`PUSHING` after 2 of 6 items are pushed, **Then** on restart it resumes from `guest_migration_journal` reusing the identical UUIDv7 `change_id`s, creates zero duplicates, and clears `user_data_guest.db` **only** after 100% of rows reach `VERIFIED` (`acked`).
  2. **Given** the authentication session expires during an interrupted migration, **When** the user re-authenticates, **Then** `guest_migration_journal` and all original `change_id`s are preserved intact and migration resumes idempotently to `FINALIZED`.
  3. **Given** a `db_identity` mismatch is detected when opening a user DB, **When** checked, **Then** the app hard-refuses DB open to prevent cross-account leakage.

### `F-116` — Single-Account Delta Sync, Conflict Copy Resolution, `410` Snapshot Hydration & Web Signed-In Draft Protection
- **Release:** `v1.0 — Gated`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available` — Signed-In server-persisted via Go API → PG 16, zero client SQLite)
- **Traceability:** Domain 5 | PRD Features `9`, `14` | `ACT-13`, `ACT-19`
- **Entry Points:** Background sync engine, Mobile/Desktop `ابھی ہم آہنگ کریں` & `متنازعہ نسخے` compare modal, Web `/b/...` & `/account`
- **Implementation Status:** `Integration Pending` *(Go `internal/sync` unit-verified; HTTP & `/snapshot/page` `Planned — TB-1`)*
- **Dependencies:** `POST /api/v1/sync/push`, `GET /api/v1/sync/pull`, `POST /api/v1/sync/snapshot/init`, `GET /api/v1/sync/snapshot/page`, `004_user_data.sql` (`sync_outbox`, `conflict_of_id`)
- **Track B Gates:** **`Gate 1`**, `TB-1`, `TB-2`, `TB-4`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** Device A and Device B both edit the same note offline, **When** Device B pushes after Device A, **Then** the server returns `409 REVISION_MISMATCH`, Device B creates a non-destructive `conflict_of_id` copy with the plain Urdu compare banner, and resolving the conflict (`keep server`/`keep local`/`keep both`) writes idempotent UUIDv7 `change_id`s safely retryable across network drops.
  2. **Given** a device was offline >90 days (`cursor < min_available_revision`) with 2 unsynced local notes, **When** it syncs, **Then** `410 RESYNC_REQUIRED` triggers pinned snapshot hydration (`snapshot_revision = R`) while preserving both unsynced local notes in `sync_outbox` and pushing them cleanly afterward.
  3. **Given** a signed-in Web user loses connectivity while writing a note before submitting, **When** offline, **Then** unsent text stays in browser memory, a clear offline warning is shown without claiming the note was saved, retry remains available on reconnect, and `beforeunload`/route guard warns before navigation loss.

### `F-117` — Explicit Cloud Shelf (`میری الماری`), On-Demand Restore & Web Server-Persisted Sessions/Ignore List
- **Release:** `v1.0 — Gated`
- **Platform:** Mobile (`Available` — Cloud Shelf + On-Demand Restore), Desktop (`Available` — Cloud Shelf + On-Demand Restore), Web (`Limited: Strictly Read-Only` Cloud Shelf; Signed-In server-persisted Sessions & Ignore List)
- **Traceability:** Domain 7 | PRD Features `10`, `15` | `ACT-14`, `ACT-15`, `ACT-20`
- **Entry Points:** Mobile Tab 1 `میری الماری` chip & Book Card; Desktop `اکاؤنٹ → میری الماری` & Book Card; Web `/account`
- **Implementation Status:** `Schema Ready` (M/D) / `Planned — TB-1` (W/sync)
- **Dependencies:** M/D: `004_user_data.sql` (`user_library_items`, `reading_sessions`, `ignored_books`, `sync_outbox`), `003_local_downloads.sql`; Web: Go API → PostgreSQL 16
- **Track B Gates:** **`Gate 1`**, `TB-1`, `TB-2` *(cross-device session sync also requires `TB-4` and `Gate 1` migration coverage)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a signed-in user opens `/account` on Web, **When** viewing `میری الماری`, **Then** only read-only viewing and online reading links appear — Add, Remove, On-Demand Restore, and Download controls are completely absent.
  2. **Given** Mobile or Desktop is offline with no cached Cloud Shelf snapshot yet (`UNLOADED_NO_SNAPSHOT`), **When** the user opens `میری الماری`, **Then** an explicit offline/unloaded state is shown rather than an empty shelf pretending the server confirmed zero saved books.
  3. **Given** a signed-in M/D user removes a book from Cloud Shelf, **When** checking `محفوظ کتابیں`, **Then** the local downloaded `book.db`/`.pdf` remains installed and readable offline.
  4. **Given** a signed-in Web user saves or restores a reading session on `/account` or ignores a book, **When** persisted via Go API → PostgreSQL 16 (zero client SQLite), **Then** the saved session list restores accurately on `/account` and the ignored book stays hidden when `نظرانداز کتابیں چھپائیں` is active across sessions.
  5. **Given** a signed-in user reads a book and creates bookmarks, notes, and highlights in it without tapping `الماری میں شامل کریں`, **When** they open `میری الماری`, **Then** the book was NOT automatically added to Cloud Shelf (Cloud Shelf mutates strictly on intentional user Add/Remove actions).

### `F-118` — Privacy Toggles (`v1.0` Fields Only) & Idempotent `paused_by_privacy` Reactivation
- **Release:** `v1.0 — Gated`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 9 | PRD Feature `16` | `ACT-22`
- **Entry Points:** Mobile Tab 4 `ترتیبات → رازداری کی ترتیبات`; Desktop `اکاؤنٹ → رازداری کی ترتیبات`; Web `/account/privacy`
- **Implementation Status:** `Planned — TB-1`
- **Dependencies:** `PATCH /api/v1/account/preferences` (updating `v1.0` fields `sync_annotations_enabled`, `sync_history_enabled`, `remember_downloads_enabled` in PostgreSQL `restore_preferences`; `v1.1` Smart Restore fields excluded from `v1.0`), M/D `004_user_data.sql` (`sync_outbox`)
- **Track B Gates:** `TB-1` *(independent of `Gate 1`)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a signed-in M/D user disables annotation sync, edits 2 notes offline, and later re-enables sync, **When** the device reconnects, **Then** both rows transition from `paused_by_privacy` back to `pending` and push once using their original `change_id`s with zero duplicates.
  2. **Given** a `v1.0` client calls `PATCH /api/v1/account/preferences`, **When** inspecting the UI and payload, **Then** only `v1.0` privacy toggles are exposed (`wifi_only_default`, `auto_download_enabled`, `preferred_restore_format` remain deferred to `v1.1`).

### `F-119` — Manage & Revoke Devices (`401 DEVICE_REVOKED` Safe Sign-Out)
- **Release:** `v1.0 — Gated`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 9 | PRD Feature `16` | `ACT-23`
- **Entry Points:** Mobile Tab 4 `ترتیبات → منسلک آلات`; Desktop `اکاؤنٹ → منسلک آلات`; Web `/account/devices`
- **Implementation Status:** `Planned — TB-1`
- **Dependencies:** `GET /api/v1/account/devices`, `POST /api/v1/account/devices/{deviceId}/revoke`
- **Track B Gates:** `TB-1` *(independent of `Gate 1`)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a signed-in user has two active devices registered, **When** they open `منسلک آلات` on Mobile, Desktop, or Web `/account/devices`, **Then** the client calls `GET /api/v1/account/devices` and displays all registered active devices with device metadata before any revocation action is attempted.
  2. **Given** Device A revokes Device B via `POST /api/v1/account/devices/{deviceId}/revoke`, **When** Device B next calls an authenticated endpoint, **Then** the server returns `401 DEVICE_REVOKED`, Device B clears its session credentials, safely preserves unsynced local `user_data_{U}.db` data and downloaded `books/`, and displays the plain Urdu revocation notice.

### `F-120` — Data Export & In-App Account Deletion (Indefinite Keyed HMAC Tombstones & `401 ACCOUNT_DELETED`)
- **Release:** `v1.0 — Gated`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 9 | PRD Feature `16` | `ACT-24`
- **Entry Points:** Mobile Tab 4 `اپنا ڈیٹا حاصل کریں`, `اکاؤنٹ مستقل ختم کریں`; Desktop `اکاؤنٹ → ڈیٹا ایکسپورٹ`, `اکاؤنٹ ختم کریں`; Web `/account/privacy`
- **Implementation Status:** `Planned — TB-1`
- **Dependencies:** `POST /api/v1/account/export`, `DELETE /api/v1/account`, `POST /api/v1/auth/token/refresh`, auth middleware tombstone lookup, off-DB keyed HMAC `deleted_user_ids` + refresh-token tombstone ledger (`TB-3`)
- **Track B Gates:** `TB-1`, `TB-3` *(independent of `Gate 1`)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a user initiates `DELETE /api/v1/account` with a session older than 5 minutes, **When** submitted, **Then** the server rejects with `403 REAUTH_REQUIRED` without mutating account state until fresh OTP re-authentication completes.
  2. **Given** a user completes deletion on Device A (with 30-day backup expiry and offline-device disclosures shown), **When** deletion runs, **Then** keyed HMAC tombstones for `user_id` and active opaque refresh tokens/families are recorded **before** hard-delete and retained indefinitely, Device A wipes its local `user_data_{U}.db` and tokens while keeping `books/`, and a DR restore of a 7-day-old PostgreSQL backup scrubs the deleted user cleanly via the off-DB ledger.
  3. **Given** the deleted account's PostgreSQL rows were hard-deleted >30 days ago and offline Device B reconnects with an expired access JWT and its opaque refresh token, **When** Device B calls either an authenticated endpoint or `POST /api/v1/auth/token/refresh`, **Then** the server matches the indefinitely retained keyed HMAC tombstone (never storing raw `user_id`, never treating an expired JWT as valid, and never resurrecting the account), returns `401 ACCOUNT_DELETED` (distinct from `401 DEVICE_REVOKED`), and Device B clears its credentials and local `user_data_{U}.db` while preserving `books/`.
  4. **Given** a signed-in user requests `اپنا ڈیٹا حاصل کریں` (`POST /api/v1/account/export`), **When** the export completes, **Then** the generated JSON/ZIP bundle contains all permitted user data (annotations, bookmarks, reading progress, Cloud Shelf, preferences) in the required schema structure and does NOT delete, revoke, or mutate the account or any active session.

### `F-120A` — Account-Free Local SAF Backup & Restore (JSON / Markdown / SQLite, Atomic Rollback — `MKB-90`)
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Not Supported` — no client SQLite DB)
- **Traceability:** Local Backup/Reset (`docs/12`) | PRD Feature `11A` | `ACT-24A`
- **Entry Points:** Mobile Tab 4 `ترتیبات → اسٹوریج اور بیک اپ` (`مقامی بیک اپ بنائیں`, `بیک اپ بحال کریں`); Desktop `فائل → مقامی بیک اپ بنائیں` / `بیک اپ بحال کریں`
- **Implementation Status:** `Spec Locked — MKB-90`
- **Dependencies:** Android SAF (`ACTION_CREATE_DOCUMENT`, `ACTION_OPEN_DOCUMENT`), iOS `UIDocumentPickerViewController`, Tauri native file dialogs, `schemas/sqlite/004_user_data.sql`, `docs/12_local_backup_restore_and_data_reset.md`, `docs/03` §7 atomic migration/rollback policy
- **Track B Gates:** `None` *(100% offline & Guest-accessible; zero dependency on `Gate 1` or `P2-6` E2EE sync)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** an offline Guest Mode user on Android (API 24+–35) with zero runtime storage permissions granted, **When** they create a JSON, Markdown, or SQLite backup via Android SAF (`ACTION_CREATE_DOCUMENT`), **Then** the app shows the unencrypted-export disclosure, stages and validates a unique timestamped artifact (`maktaba-backup-YYYYMMDD-HHMMSS.{json|md|db}`) locally before streaming to the SAF URI (never silently overwriting existing files; honoring OS/provider suffixing on same-name collision, checking `FLAG_SUPPORTS_WRITE` immediately before any optional existing-document write without promising atomic SAF replacement, and handling write failures, missing `FLAG_SUPPORTS_DELETE`/`FLAG_SUPPORTS_RENAME`, or cancellation cleanly), and requests zero `READ/WRITE/MANAGE_EXTERNAL_STORAGE` permissions.
  2. **Given** a user exports a Markdown (`.md`) backup and selects it in `بیک اپ بحال کریں` via read-only `ACTION_OPEN_DOCUMENT` (`openInputStream`), **When** pre-restore validation runs on the staged copy, **Then** the app rejects `.md` cleanly (preserving existing local data) and explains in plain Urdu that Markdown is a human-readable reference export and `.json` or `.db` is required for full relational restore.
  3. **Given** a user selects a corrupt, truncated, checksum-mismatched, FK-broken (`workspace_items.workspace_id` missing parent), or newer unsupported `schema_version` `.json`/`.db` file via read-only `openInputStream`, **When** staged validation (`PRAGMA integrity_check;`, `PRAGMA foreign_key_check;`, JSON schema/SHA-256 check) runs in `staging/restore_{uuid}/`, **Then** the restore fails closed before touching `user_data_*.db` and displays a plain-Urdu rejection message.
  4. **Given** a valid `.db` or `.json` backup fails mid-swap due to an I/O error or transaction failure, **When** error handling runs, **Then** the app cleans any partial `-wal`/`-shm` sidecars, rolls back atomically on app-private local storage (restoring `user_data_*.db.pre_restore.bak` or issuing SQLite `ROLLBACK`), verifies `PRAGMA quick_check;`, and preserves 100% of pre-existing user data.
  5. **Given** a valid `.json` backup is restored in Merge Mode (`ملا کر بحال کریں`) with a modified duplicate note `id`, **When** restore commits, **Then** both versions are preserved via `conflict_of_id` (zero silent overwrite), identical rows are skipped idempotently, and the plain-Urdu completion summary reports exact restored/skipped/conflict counts.

### `F-120B` — 4-Category Local Data Reset Controls (`MKB-90`)
- **Release:** `v1.0`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Not Supported` — no local SQLite/offline book store)
- **Traceability:** Local Backup/Reset (`docs/12`) | PRD Feature `11A` | `ACT-24B`
- **Entry Points:** Mobile Tab 4 `ترتیبات → اسٹوریج اور بیک اپ → مقامی ڈیٹا صاف کریں`; Desktop `فائل / ترتیبات → مقامی ڈیٹا صاف کریں`
- **Implementation Status:** `Spec Locked — MKB-90`
- **Dependencies:** `schemas/sqlite/004_user_data.sql`, `schemas/sqlite/003_local_downloads.sql`, `books/`, `crates/tantivy-index`, `staging/`, local preferences store, `docs/12_local_backup_restore_and_data_reset.md` §4
- **Track B Gates:** `None` *(100% offline & Guest-accessible)*
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a user opens `مقامی ڈیٹا صاف کریں`, **When** the screen renders, **Then** four separate, clearly labelled controls are shown—(1) User-Created Data (`ذاتی نوٹس اور محفوظات صاف کریں`), (2) Downloaded Books & Offline Content (`ڈاؤن لوڈ شدہ کتابیں صاف کریں`), (3) Search Indexes & Disposable Caches (`تلاش کا اشاریہ اور عارضی کیش صاف کریں`), and (4) Application Preferences & Settings (`ایپ کی ترتیبات بحال کریں`)—along with the explicit boundary notice that local reset never deletes remote cloud copies or previously exported SAF/local backup files.
  2. **Given** a user taps Control 1 or Control 2 and cancels at the 2-step destructive confirmation modal, **When** dismissed, **Then** zero files or database rows are deleted.
  3. **Given** a user confirms Control 2 (`ڈاؤن لوڈ شدہ کتابیں صاف کریں`), **When** reset completes, **Then** `books/` and `local_downloads.db` are cleared and disk space is reclaimed, while `user_data_*.db` annotations, app preferences, and previously exported SAF backup files remain intact.
  4. **Given** a user confirms Control 1 (`ذاتی نوٹس اور محفوظات صاف کریں`), **When** reset completes, **Then** all 10 user-created tables in `user_data_*.db` are emptied, post-reset `PRAGMA quick_check;` passes with a valid `db_identity` row, and `books/`, app preferences, and previously exported SAF backup files remain untouched.
  5. **Given** a user confirms Control 3 (Search Indexes & Caches) or Control 4 (App Preferences), **When** reset completes, **Then** only that targeted category is cleared/re-initialized (`staging/` + Tantivy index + render caches for Control 3; UI/reading prefs to defaults for Control 4) while all other categories remain intact.

---

## 4. Wave 3 — `v1.1` Scholarly Power, Multi-Account & Companion Features (`F-121`–`F-127`)

### `F-121` — Google & Apple OAuth Sign-In
- **Release:** `v1.1`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 8 | PRD Feature `17` | `ACT-25`
- **Entry Points:** Sign-In modal on Mobile Tab 4, Desktop `اکاؤنٹ`, Web `/account`
- **Implementation Status:** `Planned — TB-1` (`v1.1` OAuth endpoints)
- **Dependencies:** `POST /api/v1/auth/oauth/google`, `POST /api/v1/auth/oauth/apple`; M/D: Credential Manager / `ASWebAuthenticationSession` / PKCE; Web: `HttpOnly; Secure; SameSite=Lax` cookies
- **Track B Gates:** `TB-1` (`v1.1` OAuth)
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a user chooses Google or Apple Sign-In on Mobile, Desktop, or Web, **When** OAuth verification succeeds, **Then** tokens are stored via platform-appropriate storage (OS Keystore/Keychain on M/D; `HttpOnly` cookies on Web) and Guest migration follows `Gate 1` rules identically to Email OTP.

### `F-122` — Multi-Account Switching (`db_identity` Guard) & Smart/Selective Bulk Restore
- **Release:** `v1.1`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Not Supported` for bulk restore; standard sign-out/in)
- **Traceability:** Domains 8 & 9 | PRD Features `18`, `19` | `ACT-26`
- **Entry Points:** Mobile Tab 4 (`اکاؤنٹ تبدیل کریں`, `کتب بحال کریں`); Desktop `اکاؤنٹ → اکاؤنٹ تبدیل کریں`, `کتب بحال کریں`
- **Implementation Status:** `Schema Ready`
- **Dependencies:** `004_user_data.sql` (`db_identity`, `guest_migration_journal`), `003_local_downloads.sql` (`restore_sessions`, `restore_session_items`), `device_download_history`, `restore_preferences` Smart Restore fields (`wifi_only_default`, `auto_download_enabled`, `preferred_restore_format`), `RequiredFreeDiskBytes(S, K)`
- **Track B Gates:** `TB-1`, `TB-4`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a user switches from Account A to Account B on Mobile or Desktop, **When** switching, **Then** Account A's DB handle and in-memory state are torn down cleanly before opening `user_data_{B}.db` and verifying `db_identity.owner_user_id == B`.
  2. **Given** a user launches Smart/Selective Bulk Restore, **When** selecting books across the 4 freshness states, **Then** `RequiredFreeDiskBytes(S, K)` validates total storage budget pre-flight and persists the queue in `restore_sessions` across restarts.

### `F-123` — Saved Search Scopes (`مجال البحث`) & Desktop Search Preview Pane
- **Release:** `v1.1`
- **Platform:** Desktop (`Available` — Full + Preview Pane), Mobile (`Available`), Web (`Limited` — Signed-In server-backed scopes)
- **Traceability:** Domain 4 | PRD Feature `21` | `ACT-27`
- **Entry Points:** Mobile Tab 2 Scopes selector; Desktop Search Pane Scopes & Preview Pane; Web `/search` (Signed-In)
- **Implementation Status:** `Schema Ready` (M/D) / `Planned — TB-1` (W)
- **Dependencies:** M/D: `004_user_data.sql` (`search_scopes`), `rule_json.schema.json`, local Tantivy bitset filters; Web: Go API → PostgreSQL 16 + server Tantivy (`GET /api/v1/search`)
- **Track B Gates:** `TB-1` (W), `TB-2`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a user creates a Saved Search Scope (static book set or dynamic `rule_json` filter), **When** executing a search within that scope offline on M/D (or online signed-in on Web), **Then** only matching books in the scope are searched and the scope syncs via Clamped LWW with tombstone.
  2. **Given** a Desktop user runs a search and selects a result hit in the Search Pane, **When** highlighted, **Then** the Desktop Search Preview Pane renders the matching passage context with highlighted terms, and activating navigation opens the exact corresponding passage in the Reader tab.

### `F-124` — Research Workspaces (`تحقیقات`), `409 PARENT_DELETED` Guard & Scholarly Exports
- **Release:** `v1.1`
- **Platform:** Desktop (`Available` — Full + Exports), Mobile (`Limited` — view/add items), Web (`Limited` — Signed-In Read-Only `/account/workspaces`)
- **Traceability:** Domain 5 | PRD Feature `20` | `ACT-28`
- **Entry Points:** Desktop `نوٹس اور تحقیق → تحقیقات`; Mobile Tab 3 `تحقیقات`; Web `/account/workspaces`
- **Implementation Status:** `Schema Ready` (M/D) / `Planned — TB-1` (W)
- **Dependencies:** M/D: `004_user_data.sql` (`research_workspaces`, `workspace_items`), DOCX/RTF/Markdown/HTML/XML export generators (D); Web: Go API read-only view
- **Track B Gates:** `TB-1` (W)
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a Desktop researcher adds passages/notes to a workspace, reorders via `sort_order`, and exports to DOCX or Markdown, **When** exported, **Then** structured citations (`حوالہ`) and exact ordering are preserved offline.
  2. **Given** Device B pushes a `workspace_item` whose parent workspace was deleted on Device A (`409 PARENT_DELETED`), **When** syncing, **Then** Device B preserves the item locally in a recovery state and prompts the user rather than silently discarding it.
  3. **Given** a user opens `تحقیقات` on Mobile vs. `/account/workspaces` on Web (Signed-In), **When** interacting with a workspace, **Then** Mobile supports viewing workspaces and adding passages/notes locally, while Web renders strictly read-only workspace inspection and passage jump links with zero mutation or export controls.

### `F-125` — Integrated Dictionary / Lughat (`لغت`) — Local & Web Tantivy Headword Lookup
- **Release:** `v1.1`
- **Platform:** Mobile (`Available`), Desktop (`Available`), Web (`Available`)
- **Traceability:** Domain 6 | PRD Feature `22` | `ACT-29`
- **Entry Points:** Mobile Tab 2 (`تلاش → لغت`), Unicode Reader selection (`لغت`); Desktop `تلاش → لغت`, Unicode Reader right-click; Web `/dictionary` & Unicode Reader word-tap
- **Implementation Status:** `Existing — Verified` (engine) / `Planned — TB-1` (Web `GET /api/v1/dictionary`)
- **Dependencies:** M/D: `002_book.sql` (`dictionary_entries`), local `crates/tantivy-index` (`DictionaryIndex`, zero FTS5); Web: Go `net/http` (`GET /api/v1/dictionary`) invoking Rust Tantivy
- **Track B Gates:** `TB-1` (`v1.1` dict route), `TB-5` (Web index)
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a `pdf_only` or `pdf_with_toc_index` book is open, **When** opening the Reader menu, **Then** `لغت` lookup is hidden.
  2. **Given** Mobile or Desktop is offline with an installed dictionary (`is_dictionary = 1`), **When** tapping a word in Unicode mode, **Then** `DictionaryIndex` resolves exact → prefix → broad → stored `root_ar` metadata (`<10 ms` p95 target, without introducing `v1.2` Arabic Root Morphology) with zero network calls; if zero dictionaries are installed, transitions to `NO_DICTIONARY_INSTALLED` linking to downloadable dictionaries.

### `F-126` — Split-Pane Reader & Ayah/Hadith Anchor Jump (`passage_anchors`)
- **Release:** `v1.1`
- **Platform:** Desktop (`Available` — full `dockview-react` split-pane), Mobile (`Limited` — quick-switch reference bottom sheet `موازنہ شیٹ`), Web (`Limited` — wide-viewport comparison drawer)
- **Traceability:** Domain 3 | PRD Feature `23` | `ACT-30`
- **Entry Points:** Desktop `dockview-react` Split-Pane action; Mobile Reader `موازنہ شیٹ`; Web wide-viewport comparison drawer
- **Implementation Status:** `Schema Ready`
- **Dependencies:** `002_book.sql` (`passage_anchors`), `dockview-react` (D)
- **Track B Gates:** `None`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** two installed books share a `passage_anchors` link (e.g., Matn ↔ Sharh), **When** the user invokes Split-Pane (Desktop) or `موازنہ شیٹ` (Mobile), **Then** the linked commentary/reference passage opens synchronized to the anchor offline.

### `F-127` — Mobile PDF Quote Studio (`اقتباس تیار کریں`) & Voice Search (`آواز سے تلاش`)
- **Release:** `v1.1`
- **Platform:** Mobile (`Available`); Desktop/Web (`Not Supported`)
- **Traceability:** Domains 3 & 4 | PRD Feature `24` | `ACT-31`
- **Entry Points:** Mobile PDF Reader toolbar (`اقتباس تیار کریں` — PDF modes only); Mobile Tab 2 Search bar mic (`آواز سے تلاش`)
- **Implementation Status:** `Planned — v1.1`
- **Dependencies:** `pdfrx`/PDFium page-range renderer, Android `MediaStore`, iOS `UIActivityViewController` (Share/Files/Photos), OS Speech API
- **Track B Gates:** `None`
- **Acceptance Criteria (Given/When/Then):**
  1. **Given** a Mobile user is in a PDF reading mode (`pdf_only`, `pdf_with_toc_index`, or `hybrid_pdf_unicode` PDF view), **When** they tap `اقتباس تیار کریں` and select a specific page range `[start_page, end_page]`, **Then** the app renders high-DPI PNG/PDF offline containing **strictly** the selected page-range boundaries (excluding any unintended pages before `start_page` or after `end_page`) and exports via Android `MediaStore` or iOS `UIActivityViewController`.
  2. **Given** a Mobile user taps `آواز سے تلاش` when microphone permission is denied or OS speech service is unavailable, **When** checked, **Then** the app displays the plain Urdu permission/unavailable fallback (`مائیکروفون کی اجازت درکار ہے` / `آواز کی سہولت اس وقت دستیاب نہیں`) while keeping keyboard search fully functional.
  3. **Given** microphone permission is granted and the OS speech service is available on Mobile, **When** the user taps `آواز سے تلاش` and speaks an Urdu search phrase, **Then** the recognized Urdu text populates the search box and triggers the normal search workflow (`QUERYING` → `RESULTS_READY`) while keyboard search remains fully available.
