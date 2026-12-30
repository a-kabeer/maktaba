# `docs/08_domain_workflows_and_state_machines.md` — Domain Workflows, Failure Modes & State Machines

- **Status:** Frozen Phase 2 Functional SSOT (Locked to Frozen Phase 1 SSOT: `docs/06` & `docs/07`)
- **Product:** Maktabatul Kabeer (`com.maktabatulkabeer.app`)
- **Date:** 2026-12-19
- **Upstream SSOT:** `AGENTS.md`, `docs/ADR-001_v1.3_unified.md`, `docs/00_product_workflow_and_copy_guide.md`, `docs/06_product_requirements_and_release_scope.md`, `docs/07_navigation_and_menu_map.md`
- **Downstream Consumer:** `docs/09_feature_acceptance_tickets.md`

> **Failure-First Contract:** Every domain below follows the standardized **10-part workflow contract** and specifies failure, interruption, offline, conflict, and revocation outcomes with the same precision as happy paths. Planned APIs and integrations are explicitly tagged (`Planned — TB-X` / `Integration Pending`) and never represented as already implemented.

---

## Domain 1: Library Discovery & Book Card (`کتب خانہ` / `بطاقة الكتاب`) — `v1.0`

### 1.1 Entry Points & Required Permissions
- **Mobile:** Tab 1 (`کتب خانہ`), Filter Bottom Sheet (`فلٹر`), Book Card Modal (`بطاقة الكتاب`), Catalog Refresh pill (`دوبارہ جانچیں`) — `ACT-01`, `ACT-02`, `ACT-03`, `ACT-15`.
- **Desktop:** `فائل → کتب خانہ کھولیں`, Catalog Pane, Filter controls, Book Card panel.
- **Web:** `/` (featured catalog), `/library` (full catalog), `/b/{book_id}` (SEO Book Card landing page).
- **Permissions:** Guest and Signed-In (`Both`). Zero login wall on any platform.

### 1.2 Preconditions & Business Rules
- **Urdu-First Default:** Catalog opens with Urdu (`ur`) priority sorting and RTL layout.
- **Fail-Closed 4-State Print Parity & 3-Level Provenance (`AMD-02` / `MKB-83`):** `موافق للمطبوع` (`LEVEL_1_PRINT_VERIFIED_PROOFREAD`) and the *"Print-Verified Only"* (`صرف موافق للمطبوع` / `print_parity_status=VERIFIED`) filter match **only** when ALL provenance conditions hold: (1) `print_parity_status == 'VERIFIED'` with `print_parity_coverage` matching `FULL_EDITION` (or `FULL_EDITION:<detail>`), (2) live **`VERIFIED` `PARITY_AUDIT_LOG`** artifact referenced by `print_parity_evidence_ref` + UTC `print_parity_verified_at_utc`, (3) reconciled `edition_parity_spans` (zero non-`VERIFIED` spans), (4) valid `edition_label`, `publisher_id`, and `source_hash` matching both `catalog.db:books` and `book_meta`, and (5) verified Ed25519 manifest signature (legacy `is_print_verified == 1` is a compatibility projection of this exact state). Whenever parity evidence is missing, wrong type, or **`REVOKED`**, runtime evaluation MUST suppress the trusted badge and downgrade `effective_print_parity_status` to `NOT_VERIFIED` and `effective_text_provenance_level` from `LEVEL_1_PRINT_VERIFIED_PROOFREAD` to `LEVEL_2_DIGITIZED_UNICODE`. Non-`VERIFIED` states display their explicit provenance badge (`PARTIAL` with declared coverage, `NOT_VERIFIED` as `ترقيم رقمي`, `MISMATCH` with divergence warning; `LEVEL_3_MACHINE_OCR` with amber verify-against-scan banner) identically across **Mobile, Desktop, and Web**.
- **Hidden Books (`is_hidden = 1`):** Excluded from public catalog listings, filters, and new downloads after manifest refresh, **without** automatically deleting already-installed local book binaries (`book.db`/`.pdf`) on Mobile or Desktop.
- **Ignore List (`قائمة التجاهل`):** Ignored books are hidden when `نظرانداز کتابیں چھپائیں` is toggled on. Guest-local ignore operations (`ignored_books` in `user_data_guest.db`) remain fully functional on Mobile and Desktop regardless of cloud synchronization availability; cross-device sync remains gated by `Gate 1` + `TB-1` + `TB-2` (Web Signed-In only via `TB-1` + `TB-2`).
- **Gates:** Local synthetic catalog QA works with zero gates; production catalog distribution requires `TB-5`; manifest/schema `CHECK` enforcement requires `TB-2`.

### 1.3 Normal End-to-End User Journey
- **Mobile & Desktop:** User opens `کتب خانہ` → queries local `catalog.db` (`001_catalog.sql`) → optionally filters by Category, Author, Hijri Century, Language, Format (`متن`/`PDF`/`متن + PDF`), or `صرف موافق للمطبوع` → taps a book row → opens Book Card (`بطاقة الكتاب`) showing provenance, format, download state, and actions (`مطالعہ کریں`, `ڈاؤن لوڈ کریں`, `نظرانداز کریں`, and `الماری میں شامل کریں` if gated Cloud Shelf is active). Tapping `دوبارہ جانچیں` fetches `GET /api/v1/catalog/manifest`, verifies RFC 8785 JCS + Ed25519 signature + `expires_at` + monotonic `manifest_version`, downloads new `catalog.db.zst`, verifies dual SHA-256 + `PRAGMA quick_check`, and atomically swaps `catalog.db`.
- **Web:** User navigates to `/library` → Next.js fetches `GET /api/v1/catalog` → filters/searches catalog → clicks a book → opens `/b/{book_id}` with SEO metadata, fail-closed `AMD-02` badge, TOC preview, `مطالعہ کریں` button, and `ایپ میں کھولیں` deep-link banner.

### 1.4 State Machine & Transitions
- **Catalog States:** `CACHED_READY` → (`دوبارہ جانچیں`) → `MANIFEST_FETCHING` → `VERIFYING_SIGNATURE` → (`valid & newer version`) → `SWAPPING_CATALOG` → `CACHED_READY`.
- **Failure Transitions:**
  - `VERIFYING_SIGNATURE` → (`invalid signature`, `revoked kid`, `expired`, or `manifest_version < highest_verified`) → `REJECTED_KEEP_PREVIOUS` → returns cleanly to `CACHED_READY` without touching existing `catalog.db`.
  - `SWAPPING_CATALOG` → (`SHA-256 mismatch` or `PRAGMA quick_check != ok`) → deletes staged temp file → returns to `CACHED_READY`.

### 1.5 Offline Behavior
- **Mobile & Desktop:** 100% functional against local `catalog.db` (`mode=ro&immutable=1`), including Guest-local and Signed-In local `ignored_books` filtering. Status pill shows `آف لائن`. Installed books remain clearly badged and openable; `دوبارہ جانچیں` shows a non-blocking offline toast.
- **Web:** Online-Only; shows browser offline notice.

### 1.6 Loading, Empty, Error & Retry States
- **Loading:** Skeleton rows + `فہرست لوڈ ہو رہی ہے…`.
- **Empty (No Filter Match):** `کوئی کتاب نہیں ملی۔` + `فلٹر صاف کریں` reset button.
- **Manifest/API Error:** `فہرست لوڈ نہ ہو سکی۔` + `دوبارہ کوشش کریں` retry button (never exposes raw HTTP/Ed25519 errors).

### 1.7 Synchronization & Conflict Handling
- `catalog.db` is read-only shared distribution (never synced per user).
- `ignored_books` (`ACT-15`) works locally in Guest Mode with zero sync dependency; cross-device sync uses Clamped LWW with tombstone (`deleted_at`) only when signed in and `Gate 1` + `TB-1` + `TB-2` are active.

### 1.8 Data Persistence & Deletion Behavior
- **Mobile & Desktop:** `catalog/catalog.db` (device-wide, never deleted on sign-out); `ignored_books` in `user_data_*.db`. Marking a book `is_hidden = 1` in a refreshed manifest hides it from discovery and new downloads without deleting existing local binaries in `books/`.
- **Web:** Stateless SSR/API read from `GET /api/v1/catalog`; signed-in `ignored_books` persisted in PostgreSQL 16 via Go API (`Planned — TB-1`).

### 1.9 Urdu UI Copy & Messages (Zero Jargon)
- Status: `آن لائن` / `آف لائن` / `دوبارہ جانچیں`
- Formats: `متن`, `PDF`, `متن + PDF`
- Print Badge: `موافق للمطبوع` (verified) / `ترقيم رقمي` (default/unverified)
- Manifest rejected/error: `فہرست تازہ نہیں ہو سکی۔ موجودہ فہرست محفوظ ہے۔`

### 1.10 Given/When/Then Acceptance Scenarios
1. **Given** a book with `is_print_verified = 1` in `catalog.db` but missing `publisher_id`, unverified metadata, or invalid signature (whether downloaded or not), **When** the user opens its Book Card on Mobile, Desktop, or `/b/{book_id}`, **Then** the badge displays `ترقيم رقمي` and the book is excluded from `صرف موافق للمطبوع`.
2. **Given** an attacker serves a rolled-back `manifest_version` during `دوبارہ جانچیں`, **When** the client verifies the manifest, **Then** the update is rejected, the previous `catalog.db` stays intact, and a plain Urdu error is shown.
3. **Given** Mobile is offline with local `catalog.db`, **When** the user filters by Urdu + Author (or toggles local `ignored_books`), **Then** matching books render immediately with zero network errors.

---

## Domain 2: Download Manager & Storage Safety (`ڈاؤن لوڈ منیجر`) — `v1.0`

### 2.1 Entry Points & Required Permissions
- **Mobile:** Book Card (`ڈاؤن لوڈ کریں` / `روکیں` / `جاری رکھیں` / `منسوخ کریں` / `آلے سے ہٹائیں`), Tab 1 Downloads icon, Tab 4 Storage & Library (`ACT-04`, `ACT-05`).
- **Desktop:** Book Card, `فائل → ڈاؤن لوڈ منیجر`.
- **Web:** **Not Supported** (no local offline book downloads).
- **Permissions:** Guest and Signed-In (`Both`). Android 14+ requires `FOREGROUND_SERVICE_DATA_SYNC` notification for active background downloads.

### 2.2 Preconditions & Business Rules
- **Concurrency-Aware Disk Guard (`TB-4`):** Before starting a download batch $S$ with concurrency $K$ (`K=2` Mobile, `K=4` Desktop), verify free disk $\ge \text{RequiredFreeDiskBytes}(S, K)$ (accounting for uncompressed DB + PDF sizes, top-$K$ staging `.part`+`.tmp`, index headroom $\alpha_{\text{idx}}$, and OS margin: 500 MB Mobile / 1 GB Desktop). Block gracefully if insufficient space.
- **HTTP Object Identity Validation (Resume Safety):** Persist the expected artifact `version` and strong `ETag` (or equivalent immutable object validator) in `local_downloads.db` for every in-flight DB or PDF transfer. On HTTP `Range` resume, always send `If-Range` and handle responses strictly:
  - `206 Partial Content`: Explicitly compare the response `ETag` against the persisted strong `ETag` and validate `Content-Range` before appending bytes.
  - `200 OK`: Treat as a complete replacement response — discard the old `.part` file and write from byte `0`; **never** append to the old partial file.
  - `412 Precondition Failed`: Handle failed precondition, discard the stale `.part` file, and restart using refreshed manifest/object metadata.
  - `416 Range Not Satisfiable`: Reconcile the requested range against remote object length; discard stale `.part` and restart safely from byte `0` if invalid or mismatched.
  - **Hard Invariant:** Never combine bytes from different artifact versions.
- **Atomic Artifact-Set Installation Transaction (DB & Independent PDF Artifact Verification):**
  - Download all required artifacts for the book's format into a version-specific staging directory (`staging/{book_id}_v{ver}/`):
    - **Database artifact (`db_artifact`):** Streams to `staging/{book_id}_v{ver}/book.db.zst.part` → verifies `zst_sha256` → decompresses to `staging/{book_id}_v{ver}/book.db.tmp` computing `db_sha256` → verifies `db_sha256` + `PRAGMA quick_check == ok` → finalizes `staging/{book_id}_v{ver}/book.db` and deletes `.part`.
    - **PDF artifact (`pdf_artifact` for `pdf_only`, `hybrid_pdf_unicode`, `pdf_with_toc_index`):** Independently streams to `staging/{book_id}_v{ver}/book.pdf.part` with its own persisted `version` + strong `ETag` validator → verifies `pdf_sha256` + metadata (via `book.pdf.tmp`) → finalizes `staging/{book_id}_v{ver}/book.pdf` and deletes `.part`.
  - **All-or-Nothing Commit:** Do **not** expose the book as installed until **every** required artifact in the set passes verification. Commit the complete artifact set atomically via a same-filesystem directory `rename()` (`staging/{book_id}_v{ver}/` → `books/{book_id}/v{ver}/`). Where directory-level atomic installation is unavailable on a target filesystem, use a durable installation journal and rollback/recovery procedure so no partially installed version can ever be exposed.
  - **Post-Rename Crash Reconciliation:** If the application crashes after `staging/{book_id}_v{ver}/` is atomically renamed into `books/{book_id}/v{ver}/` but before `local_downloads.db` commits `installed`, startup reconciliation MUST detect the final version directory, verify its committed artifact-set identity and required files (`book.db` + `PRAGMA quick_check`, and `book.pdf` + `pdf_sha256` where required), and reconcile `local_downloads.db` to `installed` (scheduling background Tantivy indexing if `index_state != 'indexed'`). Never delete or redownload a valid committed book merely because the database status update was interrupted; roll back only when the final artifact set is incomplete or invalid.
  - On cancellation or failure of any artifact, remove every staged artifact in `staging/{book_id}_v{ver}/` without leaving a partially installed version.
- **Cancellation Rule:** Explicit **Cancel (`منسوخ کریں`)** aborts HTTP transfers immediately, deletes the entire version staging directory `staging/{book_id}_v{ver}/` (all DB and PDF `.part`/`.tmp`/staged files), and removes/resets the `staging` row in `local_downloads.db`.
- **Data Separation:** Deleting a local book binary (`آلے سے ہٹائیں`) removes `books/{book_id}/v{ver}/*` (both `book.db` and `book.pdf`) and its Tantivy segment (`Term(book_id)`), and **never** deletes bookmarks, notes, or highlights in `user_data_*.db`.
- **Gates:** Local synthetic QA unblocked; production R2 object delivery requires `TB-5`; disk formula sign-off requires `TB-4`.

### 2.3 Normal End-to-End User Journey
- **Mobile & Desktop:** User taps `ڈاؤن لوڈ کریں` → pre-flight disk check passes → client creates version staging directory `staging/{book_id}_v{ver}/` and persists expected artifact `version` + strong `ETag` in `local_downloads.db` → HTTP `Range` download (sending `If-Range`, comparing response `ETag` against persisted strong `ETag` on `206`, and validating `Content-Range`) streams `db_artifact` into `staging/{book_id}_v{ver}/book.db.zst.part` (Android foreground notification / iOS `URLSession`) → verifies `zst_sha256` → decompresses to `book.db.tmp` computing `db_sha256` → verifies `db_sha256` + `PRAGMA quick_check` → finalizes staged `book.db` and deletes `.part`. For PDF-bearing formats, `pdf_artifact` independently downloads to `staging/{book_id}_v{ver}/book.pdf.part`, verifies `pdf_sha256` + metadata, and finalizes staged `book.pdf`. Only after **all** required artifacts verify does the client commit the entire artifact set atomically via same-filesystem directory `rename()` (`staging/{book_id}_v{ver}/` → `books/{book_id}/v{ver}/`, or durable installation journal with rollback where directory rename is unavailable) → marks `installed` in `local_downloads.db` → triggers background incremental Tantivy index (`crates/tantivy-index`) for Unicode books → marks superseded `v{old}` as `pending_gc`.

### 2.4 State Machine & Transitions
- **States:** `NOT_INSTALLED` → `QUEUED` → `DOWNLOADING` ↔ `PAUSED` → `VERIFYING` → `INDEXING` → `INSTALLED`.
- **Failure, Object-Change & Crash Recovery Transitions:**
  - `DOWNLOADING` → (`network drop` / `app killed`) → `PAUSED` (retains `.part` byte offset, `version`, and strong `ETag` for validated HTTP `If-Range` resume).
  - `PAUSED` → (`resume attempted`, but server returns `200 OK` full replacement, `412`, `416`, mismatched `ETag` on `206`, or invalid `Content-Range`) → discards stale `.part` immediately (never appends mixed-version bytes) → restarts `DOWNLOADING` from byte `0` against refreshed verified metadata.
  - `DOWNLOADING` / `PAUSED` → (`user taps منسوخ کریں`) → `CANCELLED` (removes entire `staging/{book_id}_v{ver}/` directory and resets staging row) → `NOT_INSTALLED`.
  - `VERIFYING` → (`SHA-256 mismatch`, `quick_check fail`, or failure of any required artifact in the DB+PDF set) → `CORRUPT` (rolls back and deletes entire `staging/{book_id}_v{ver}/` directory, prompts clean retry) → `NOT_INSTALLED`.
  - **App Crash Mid-`VERIFYING` / Pre-Rename:** Because the artifact-set directory `rename()` (or durable installation journal commit) has not completed, no partially installed book is exposed. On next launch, startup reconciliation inspects the staging directory/journal, cleans incomplete `.tmp` files or rolls back any uncommitted artifact set, and either resumes verification from intact `.part` files matching expected `version`/validators or resets cleanly to `PAUSED`/`NOT_INSTALLED`.
  - **App Crash Post-Rename / Pre-DB-Commit:** If `books/{book_id}/v{ver}/` already exists on disk while `local_downloads.db` still shows an incomplete state, startup reconciliation validates the committed artifact-set identity and all required files in `books/{book_id}/v{ver}/`: if valid, reconciles `local_downloads.db` directly to `INSTALLED` (triggering `INDEXING` if needed) without deleting or redownloading the book; if incomplete or invalid, removes the broken directory and rolls back to `NOT_INSTALLED`.
  - **App Crash Mid-`INDEXING`:** `book.db` is already atomically installed and readable, while `local_downloads` records `index_state != 'indexed'`. On next launch, startup reconciliation automatically resumes/re-runs incremental Tantivy indexing for `Term(book_id)` cleanly without corrupting or duplicating segments.
  - `INSTALLED` → (`user taps آلے سے ہٹائیں`) → removes book files (`book.db`, `book.pdf`) + Tantivy terms → `NOT_INSTALLED`.

### 2.5 Offline Behavior
- **Mobile & Desktop:** Starting a new download offline is blocked with a clear Urdu notice. An active download interrupted by network loss transitions cleanly to `PAUSED` (never `CORRUPT`) and resumes via validated HTTP `If-Range` when connectivity returns. Installed books remain 100% readable offline.

### 2.6 Loading, Empty, Error & Retry States
- **Loading:** Determinate progress bar (`%` + downloaded MB / total MB) with Pause & Cancel buttons.
- **Empty:** `ابھی کوئی کتاب ڈاؤن لوڈ نہیں ہو رہی۔`
- **Insufficient Disk:** `اس آلے میں کافی جگہ دستیاب نہیں۔ کچھ جگہ خالی کر کے دوبارہ کوشش کریں۔`
- **Corrupt / Network Error:** `کتاب ڈاؤن لوڈ نہیں ہو سکی۔ انٹرنیٹ چیک کر کے دوبارہ کوشش کریں۔` + `دوبارہ کوشش کریں`.

### 2.7 Synchronization & Conflict Handling
- `local_downloads.db` is strictly device-local and **never synced**.
- Optional `device_download_history` reporting occurs only when signed in and privacy toggle permits (`v1.1` Smart Restore uses 4 freshness states).

### 2.8 Data Persistence & Deletion Behavior
- **Mobile & Desktop:** `device/local_downloads.db` (`WAL`) + `books/{book_id}/v{ver}/book.db` + optional `book.pdf`. Survives sign-out and account deletion.

### 2.9 Urdu UI Copy & Messages (Zero Jargon)
- Actions: `ڈاؤن لوڈ کریں`, `روکیں`, `جاری رکھیں`, `منسوخ کریں`, `آلے سے ہٹائیں`, `دوبارہ کوشش کریں`
- Offline download attempt: `آپ ابھی آف لائن ہیں۔ کتاب ڈاؤن لوڈ کرنے کے لیے انٹرنیٹ درکار ہے۔`
- Delete confirmation: `کیا آپ اس کتاب کی فائل آلے سے ہٹانا چاہتے ہیں؟ آپ کے نوٹس اور بک مارکس محفوظ رہیں گے۔`

### 2.10 Given/When/Then Acceptance Scenarios
1. **Given** a download reaches 60% and the network drops, **When** connectivity returns and the user taps `جاری رکھیں` against an unchanged remote object (`ETag` matches), **Then** transfer resumes from the `.part` byte offset via HTTP `If-Range`, passes dual SHA-256 + `PRAGMA quick_check`, and reaches `INSTALLED`.
2. **Given** a download is paused at 40%, **When** the user taps `منسوخ کریں`, **Then** all DB and PDF `.part`/`.tmp` files are deleted immediately, no orphan staging rows remain, and status returns to `NOT_INSTALLED`.
3. **Given** free disk space is below `RequiredFreeDiskBytes(S, K)`, **When** the user taps `ڈاؤن لوڈ کریں`, **Then** the download is blocked pre-flight with the plain Urdu storage message.
4. **Given** an installed book has 5 user notes, **When** the user taps `آلے سے ہٹائیں`, **Then** `book.db` (and `book.pdf` if present) and its Tantivy segment are deleted while all 5 notes remain intact in `user_data_*.db`.
5. **Given** a download pauses at 50% against artifact version A (`ETag` A) and the server replaces the object with version B (`ETag` B) before resume, **When** the user taps `جاری رکھیں`, **Then** `If-Range` / `ETag` validation detects the mismatch (never appending to the stale `.part`), discards the stale `.part` file without combining bytes, and restarts cleanly from byte `0` against the new verified artifact.
6. **Given** a `hybrid_pdf_unicode` book download verifies `book.db` inside `staging/{book_id}_v{ver}/` and then the PDF download fails or the app crashes before commit, **When** the app recovers or the user cancels, **Then** no partially installed book is exposed in `books/{book_id}/v{ver}/`, all staged artifacts in `staging/{book_id}_v{ver}/` are rolled back/cleaned, and the book remains `NOT_INSTALLED`.
7. **Given** all required artifacts pass verification and `staging/{book_id}_v{ver}/` is atomically renamed to `books/{book_id}/v{ver}/`, **When** the app crashes before `local_downloads.db` commits `installed` and then restarts, **Then** startup reconciliation detects and verifies the committed artifact set in `books/{book_id}/v{ver}/` and reconciles `local_downloads.db` to `INSTALLED` without deleting or redownloading the valid book.

---

## Domain 3: Book Reader (`مطالعہ`) — `v1.0` *(Split-Pane & Quote Studio: `v1.1`)*

### 3.1 Entry Points & Required Permissions
- **Mobile:** Book Card `مطالعہ کریں`, Search Result jump, Saved Bookmark/Note/History jump, Universal Deep Link (`/b/{id}/v/{v}/p/{p}`) — `ACT-06`–`ACT-10`, `ACT-16`, `ACT-30`, `ACT-31`.
- **Desktop:** Double-click catalog row / Book Card, open Saved Session tab, Search Result jump, Deep Link.
- **Web:** `/b/{book_id}/v/{vol}/p/{page}`.
- **Permissions:** Guest and Signed-In (`Both`).

### 3.2 Preconditions & Business Rules
- **Format-Conditional Controls (Locked to `docs/07` Section 5.2):**
  - `unicode`: Unicode text, Harakat toggle, structured `حواشی` (if available), Unicode text selection, scalar highlights, selection `حوالہ`, `v1.1` Dictionary lookup; PDF switch hidden.
  - `pdf_only`: PDF renderer (`pdfrx` Mobile / `pdfjs-dist` Desktop & Web), PDF `[0,1]` annotations, page jump, **page-based `حوالہ`**, `v1.1` Mobile PDF Quote Studio; Harakat, Unicode selection, in-book Unicode search, and Dictionary hidden.
  - `hybrid_pdf_unicode`: Both modes; `متن` ↔ `PDF` toggle shown **only** when valid `page_mappings(passage_id ↔ pdf_page_no)` exist, preserving reading position on switch and never fabricating mappings.
  - `pdf_with_toc_index`: PDF renderer + navigable `فہرستِ مضامین` (`toc_nodes` → `pdf_page_no`), PDF annotations, **page-based `حوالہ`**, `v1.1` Quote Studio; Unicode/Harakat/Dictionary hidden.
- **Structured Footnotes vs. PDF Content:** Footnote controls (`حواشی`) display **only** structured footnote records from `footnotes` (verified ingestion metadata). The Reader must **never** invent, scrape, or fabricate footnote records via OCR or PDF text extraction from ordinary PDF page content.
- **Fail-Closed 4-State Print Parity & `حوالہ` Caveats (`AMD-02` / `MKB-83`):** Reader header badge, span-level page indicator (`edition_parity_spans`), and `حوالہ` citation output follow runtime `effective_print_parity_status` and `effective_text_provenance_level`:
  - **`VERIFIED` (`LEVEL_1_PRINT_VERIFIED_PROOFREAD` with live `VERIFIED` `PARITY_AUDIT_LOG`):** Display green verified badge and append `[ترقيم الكتاب موافق للمطبوع]` / `[موافق للمطبوع]`.
  - **`PARTIAL` (`LEVEL_2_DIGITIZED_UNICODE`):** Display partial-parity badge with `print_parity_coverage` (and span status for current `volume_number`/`page`); append explicit partial-parity caveat on `حوالہ` copy (`ترقيم جزوی موافق للمطبوع — غیر تصدیق شدہ صفحات پر اصل مطبوعہ سے مراجعت کریں`).
  - **`NOT_VERIFIED` (or revoked/invalid evidence fallback):** Display `ترقيم رقمي` (and amber **"Machine OCR — Verify Against Scan"** banner + scan toggle if `LEVEL_3_MACHINE_OCR`) and omit `[موافق للمطبوع]`.
  - **`MISMATCH`:** Display mismatch warning with span `offset_note` when present, and append explicit divergence caveat on `حوالہ` copy (`ترقيم میں اختلاف — اصل مطبوعہ سے مطابقت کی تصدیق ضروری ہے`).
- **Virtualized Nastaliq Pagination, Text-Span Layout Caching & Memory Guardrails (`MKB-89`):**
  - **Page-Chunked Virtualized Pagination (`<= 500` Words/Item & Unicode Boundary Safety):** Unicode readers (Mobile Flutter, Desktop Tauri/React, and Web) MUST NEVER render a full book or full chapter inside a single `Text` / `RichText` / DOM text container. Render content strictly through a virtualized viewport list (`ListView.builder` / `SliverList` on Flutter; virtualized scroll windowing on Desktop/Web) where each viewport item is bounded to **`<= 500` words** aligned to print-page or paragraph boundaries. Any single `passage` exceeding `500` words MUST be deterministically sub-chunked at safe sentence, paragraph, or whitespace boundaries that **NEVER split extended grapheme clusters, combining marks (including Arabic/Urdu harakat/diacritics), or `ZWNJ` (`U+200C`) / `ZWJ` (`U+200D`) sequences**.
  - **Shaping, BiDi Context & Lossless Offset Preservation:** Deterministic sub-chunking MUST preserve Arabic/Urdu contextual glyph shaping and BiDi directional context (mixed RTL/LTR runs, numerals, and Unicode `FSI`/`PDI` isolation) across chunk boundaries without scrambling punctuation or ligatures, and MUST retain exact source offsets `(passage_id, chunk_index, chunk_char_offset)` in 0-based Unicode scalar coordinates over NFC `body_display` so Unicode scalar highlights (`[char_start, char_end)`), Tantivy search `<mark>` offsets, non-destructive Harakat stripping, separated `footnotes` markers, and `hybrid_pdf_unicode` `page_mappings(passage_id ↔ pdf_page_no)` remain exact with zero offset drift.
  - **Bounded Text-Span Layout Caching & Eviction:** Cache shaped Nastaliq/Naskh text-span layout metrics (`TextPainter` / `TextSpan` glyph shaping and measured chunk heights) in a **bounded LRU cache** sized for the active viewport plus a small neighbor prefetch window (e.g., active chunk `± 2–3` chunks) rather than retaining unbounded chapter layouts in memory. Invalidate cached entries deterministically whenever font size, OS `textScaleFactor` (up to `200%`), theme, Harakat toggle, or viewport width changes, and evict non-visible entries immediately on OS memory-pressure callbacks (`didHaveMemoryPressure` / Android `onTrimMemory`).
  - **Scrolling Performance & Memory Constraints (Reconciled with `MKB-87`):** Reader scroll smoothness and memory safety are verified exclusively via the `MKB-87` reader benchmark harness (`docs/10_release_readiness_and_device_qa.md` §6.4.2) on `Tier A1` (`3–4 GB RAM` Android `API 24+` & `33+`) across `Corpus R1` (1,500-page Urdu Nastaliq in `Mehr Nastaliq Web`) and `Corpus R2` (2,000-page Arabic Hadith in `Amiri`): **`>= 55 FPS` sustained scroll** and **`< 180 MB` peak RAM** across 60 s sustained scroll and `N >= 100` random TOC/page jumps in separated cool-baseline and sustained post-load thermal regimes — both strictly **`Proposed Engineering Target — Not Yet Benchmarked`**.
  - **Default Font & `MKB-96` Scope Boundary:** **`Mehr Nastaliq Web`** remains the mandatory Urdu default with zero silent fallback. Any explicit user-controlled Urdu Naskh performance toggle (`Amiri` / fallback candidate) is governed exclusively by **`MKB-96`** and is neither duplicated nor pre-approved here.
- **RAM-Aware PDF Rendering (Mobile — Authoritative Rule):** Cap `pdfrx` render resolution at **150 DPI** on devices with **$\le 3$ GB RAM** and **300 DPI** on devices with **$> 3$ GB RAM**, with a mandatory conditional fallback on **4 GB `Tier A1` devices** stepping down from **300 DPI to 150 DPI** if `MKB-87` §6.4.2 profiling shows 300 DPI exceeding the `< 180 MB` peak RAM target (`Proposed Engineering Target — Not Yet Benchmarked`).
- **Non-Destructive Harakat:** Strips `[\u064B-\u065F\u0670]` at render time only; never mutates `body_display` or scalar highlight offsets.

### 3.3 Normal End-to-End User Journey
- **Mobile:** Opens full-screen Reader (`مطالعہ`) → loads last `reading_progress` (or deep-link target) → taps `(¬1)` pill to open `حواشی` bottom sheet (batch query per page) → long-presses Unicode text to copy `حوالہ` / highlight / add note / bookmark (or uses PDF toolbar for page-based `حوالہ`, PDF highlight, and `v1.1` Quote Studio `اقتباس تیار کریں` → Android `MediaStore` / iOS `UIActivityViewController`).
- **Desktop:** Opens inside a `dockview-react` Reader tab → docks `فہرستِ مضامین` and `حواشی` panes alongside text → uses `Ctrl+G` (jump page), `Ctrl+Shift+C` (`حوالہ`), `Ctrl+D` (bookmark), `Ctrl+F` (in-book search) → in `v1.1` opens Split-Pane (Matn↔Sharh via `passage_anchors`).
- **Web:** Loads `/b/{book_id}/v/{vol}/p/{page}` via Next.js SSR + Go API → renders Unicode or `pdfjs-dist` with `ایپ میں کھولیں` deep-link banner → Guest can read, toggle theme/Harakat, and copy `حوالہ`; Signed-In user can save annotations server-side.

### 3.4 State Machine & Transitions
- **Format-Aware Ready States:**
  - `unicode`: `LOADING_PASSAGE` → `READY_UNICODE`
  - `pdf_only`: `LOADING_PASSAGE` → `READY_PDF`
  - `hybrid_pdf_unicode`: `LOADING_PASSAGE` → `READY_UNICODE` ↔ (`verified page_mappings`) ↔ `READY_PDF`
  - `pdf_with_toc_index`: `LOADING_PASSAGE` → `READY_PDF_WITH_TOC`
- **Failure Transitions:**
  - **Corrupt Local Book DB:** `LOADING_PASSAGE` → (`book.db` corrupt or unreadable on M/D) → `BOOK_CORRUPT_RECOVERY` (marks `corrupt` in `local_downloads.db`, offers `دوبارہ ڈاؤن لوڈ کریں`).
  - **Missing PDF Artifact:** `LOADING_PASSAGE` / `READY_UNICODE` → (`book.pdf` missing on M/D) → `PDF_ARTIFACT_MISSING` (for `pdf_only`/`pdf_with_toc_index`, offers `دوبارہ ڈاؤن لوڈ کریں`; for `hybrid_pdf_unicode`, keeps `READY_UNICODE` usable while disabling PDF switch with a clear re-download prompt).
  - **PDF Renderer Initialization Failure:** `LOADING_PASSAGE` → (`pdfrx` or `pdfjs-dist` worker/init failure) → `PDF_RENDER_ERROR` (displays plain Urdu retry notice; never crashes the app).
  - **Invalid TOC Reference:** `READY_UNICODE` / `READY_PDF_WITH_TOC` → (`toc_nodes` points to missing `passage_id` or out-of-range `pdf_page_no`) → remains safely on current valid page and shows a non-blocking Urdu notice.
  - **Missing Passage Mapping:** `READY_UNICODE` → (`user requests PDF switch` on Hybrid, but `page_mappings` is empty for current passage) → switch remains hidden or disabled with neutral notice (never guesses page number).
  - **Missing Book on Deep Link:** Deep Link target `book_id` not installed on M/D → redirects to Book Card (`بطاقة الكتاب`) with `ڈاؤن لوڈ کریں` prompt.

### 3.5 Offline Behavior
- **Mobile & Desktop:** 100% functional for installed books (including `حواشی`, Harakat, themes, `حوالہ`, local annotations). Deep link for a non-installed book opens Book Card showing offline download notice.
- **Web:** Online-Only.

### 3.6 Loading, Empty, Error & Retry States
- **Loading:** Passage skeleton / PDF page spinner.
- **Empty TOC / Empty Footnotes:** TOC/Footnotes control hidden when no structured data exists.
- **Corrupt Local File / Missing PDF Artifact:** `کتاب کی فائل خراب یا نامکمل ہے۔ براہِ کرم دوبارہ ڈاؤن لوڈ کریں۔` + `دوبارہ ڈاؤن لوڈ کریں`.
- **PDF Renderer Failure:** `PDF صفحہ دکھایا نہیں جا سکا۔ دوبارہ کوشش کریں۔` + `دوبارہ کوشش کریں`.
- **Invalid TOC Target:** `فہرست کا یہ حوالہ دستیاب نہیں۔`

### 3.7 Synchronization & Conflict Handling
- `reading_progress` syncs via Clamped LWW (`[now - 365d, now + 60s]`) with deterministic tie-breaker `(clamped_client_updated_at, server_received_at, device_id)` when signed in (`Gate 1`, `TB-1`, `TB-2`, `TB-4`).

### 3.8 Data Persistence & Deletion Behavior
- **Mobile & Desktop:** Reads immutable `book.db` (`mode=ro&immutable=1`) / `book.pdf`; saves `reading_progress` in `user_data_*.db` and display preferences locally.
- **Web:** Reads via Go API; stores display preferences in browser `localStorage` and signed-in `reading_progress` in PostgreSQL 16 via Go API (`Planned — TB-1`).

### 3.9 Urdu UI Copy & Messages (Zero Jargon)
- Controls: `فہرستِ مضامین`, `حواشی`, `صفحہ پر جائیں`, `ظاہری ترتیبات`, `حوالہ`, `نقل کریں`, `نشان لگائیں`, `نوٹ لکھیں`, `بک مارک`, `ربط شیئر کریں`
- Citation copied toast: `حوالہ کاپی ہو گیا۔`
- Quote Studio (`v1.1` PDF mode only): `اقتباس تیار کریں`

### 3.10 Given/When/Then Acceptance Scenarios
1. **Given** a `hybrid_pdf_unicode` book with verified `page_mappings` at passage P (mapped to PDF page 14), **When** the user switches `متن` → `PDF`, **Then** the PDF opens at page 14 without front-matter drift.
2. **Given** a `pdf_only` book, **When** opened on Mobile or Desktop, **Then** Harakat toggle, Unicode selection menu, and Dictionary lookup are hidden, while page-based `حوالہ`, PDF highlight, and page bookmark remain active.
3. **Given** a `v1.0` user opens a deep link for a book not yet downloaded while offline, **When** the app routes the link, **Then** it opens the Book Card showing the offline notice instead of crashing.
4. **Given** a 1,500-page Urdu Nastaliq book containing a 1,800-word passage is opened on a `3–4 GB RAM` Android API 24+ device (`Mehr Nastaliq Web` default), **When** the user scrolls or jumps via TOC, **Then** the reader renders only virtualized `<= 500`-word chunks via a bounded text-span LRU cache (never allocating a whole-chapter text widget) while preserving exact scalar highlight, search `<mark>`, and `page_mappings` offsets.
5. **Given** the OS delivers a memory-pressure callback (`onTrimMemory` / `didHaveMemoryPressure`) or the user changes OS font scaling up to `200%` during Nastaliq reading, **When** the reader handles the event, **Then** non-visible text-span cache entries are evicted or invalidated cleanly with zero OOM crash, zero clipped Nastaliq ligatures, and preserved `reading_progress`.
6. **Given** a `> 500`-word Urdu/Arabic passage whose naive split point lands inside an extended grapheme cluster, combining mark/diacritic sequence, or `ZWNJ` (`U+200C`) / `ZWJ` (`U+200D`) compound word (e.g., `خوب‌صورت` or diacritized Arabic text), **When** the reader deterministically sub-chunks the passage into `<= 500`-word items, **Then** the split snaps to a safe whitespace/sentence/paragraph boundary without breaking any grapheme cluster, combining mark, or `ZWNJ`/`ZWJ` sequence, preserving Arabic/Urdu shaping and exact 0-based Unicode scalar source offsets for highlights and search `<mark>` spans.
7. **Given** a `> 500`-word RTL Urdu/Arabic passage containing inline LTR Latin text or Western numerals (BiDi runs) and a user highlight spanning across a sub-chunk boundary, **When** the reader renders the virtualized chunks, **Then** BiDi directional context (`FSI`/`PDI` isolation) is preserved across chunk boundaries with zero scrambled punctuation and exact `[char_start, char_end)` source offsets.

---

## Domain 4: Search & Saved Scopes (`تلاش` & `مجال البحث`) — `v1.0` *(Web Search: `v1.0 — Gated`; Scopes & Voice Search: `v1.1`)*

### 4.1 Entry Points & Required Permissions
- **Mobile:** Tab 2 (`تلاش`), Reader In-Book Search (`کتاب میں تلاش`), `v1.1` Voice Search mic (`آواز سے تلاش`), `v1.1` Scopes selector (`ACT-11`, `ACT-27`, `ACT-31`).
- **Desktop:** `Ctrl+K` Global Search, `Ctrl+F` In-Book Search, Search Pane, `v1.1` Scopes & Preview Pane.
- **Web:** `/search` (`ACT-12`).
- **Permissions:** Guest and Signed-In (`Both`). **`/search` `v1.0 — Gated` is an infrastructure gate (`TB-1`, `TB-5`), NOT an authentication wall.**

### 4.2 Preconditions & Business Rules
- **Engine Lock:** Rust Tantivy exclusively (`crates/tantivy-index`); zero SQLite FTS5.
- **Web Search Architecture:** Go `net/http` serves `GET /api/v1/search` and invokes Rust Tantivy (`crates/tantivy-index`) via a Go-to-Rust integration to be implemented and verified under `TB-1` (zero separate Axum HTTP server).
- **Fail-Closed `AMD-02` Facet Parity:** Web search facets and the `صرف موافق للمطبوع` (`print_parity_status=VERIFIED`) filter on Mobile, Desktop, and Web apply the **exact same fail-closed 4-state provenance & parity-span rule** as Domain 1 (Catalog) — books lacking full provenance verification or live `VERIFIED` `PARITY_AUDIT_LOG` evidence never match `صرف موافق للمطبوع`.
- **Urdu-First Normalization (`normalizer.rs`):**
  - Default mode `متنِ اصل` (`text_exact`): NFC + Tatweel strip only; preserves `ہ`, `ھ`, `ة`, `ے`, `ں`, `ۂ`, and `ZWNJ` (`U+200C`).
  - Opt-in mode `وسیع تلاش` (`text_broad`): strips harakat/tatweel, folds Alif/Hamza/Yeh/Kaf/`ه`/`ہ` while keeping `ھ` (`U+06BE`), `ے`, `ں`, `ۂ` distinct, and collapses `ZWNJ` (`خوب‌صورت` matches `خوبصورت`).
  - Bare `و` is **never** a boolean `AND` operator (`قرآن و سنت` stays a normal query); explicit `AND`/`OR`/`NOT` or UI filters control boolean logic.
- **Gates:** Desktop local search has **zero** Track B blockers; Mobile store release requires `TB-6` (5 GB Gate E `<10 ms` p95); Web `/search` requires `TB-1` + `TB-5`; Web Saved Scopes (`v1.1`) require `TB-1` + `TB-2`.

### 4.3 Normal End-to-End User Journey
- **Mobile & Desktop:** User enters query → selects `متنِ اصل` (default) or `وسیع تلاش` → optionally applies facets (`زمرہ`, `مصنف`, `صدی ہجری`, `صرف موافق للمطبوع`, `صرف متن` / `صرف حواشی`, or `v1.1` Saved Scope) → Rust Tantivy executes on background worker thread (never blocks UI) → returns hits with 0-based Unicode scalar `<mark>` offsets → results group by book → tapping a hit opens Reader directly at `passage_id` with highlighted term.
- **Web:** Guest or Signed-In user opens `/search` → Go `net/http` `GET /api/v1/search?q=...&mode=exact` invokes Rust Tantivy → returns paginated hits + scalar offsets → clicking a hit opens `/b/{book_id}/v/{vol}/p/{page}`.
- **Mobile Voice Search (`v1.1`):** User taps `آواز سے تلاش` → checks OS microphone permission → captures Urdu/Arabic speech → populates search box and triggers query.

### 4.4 State Machine & Transitions
- **Search States:** `IDLE` → `QUERYING` → `RESULTS_READY` | `EMPTY_RESULTS` | `SEARCH_ERROR`.
- **Voice Search (`v1.1`) States:** `MIC_IDLE` → (`tap`) → `PERMISSION_CHECK` → (`granted`) → `LISTENING` → `TRANSCRIBED` → `QUERYING`.
  - Failure transitions: `PERMISSION_DENIED` (shows settings guidance, keeps keyboard search active); `SPEECH_SERVICE_UNAVAILABLE` (shows plain Urdu fallback, hides/disables mic gracefully).

### 4.5 Offline Behavior
- **Mobile & Desktop:** 100% functional across all locally installed books via local `MmapDirectory` Tantivy index.
- **Web:** Online-Only; shows offline message.

### 4.6 Loading, Empty, Error & Retry States
- **Loading:** Inline progress indicator without freezing typing.
- **Empty (No Local Books Installed):** `تلاش کے لیے پہلے کتب خانے سے کوئی کتاب ڈاؤن لوڈ کریں۔`
- **Empty (No Match in `متنِ اصل`):** `کوئی نتیجہ نہیں ملا۔` + one-tap suggestion `وسیع تلاش آزمائیں` (switch to `text_broad`).
- **Web Search Unavailable / Error:** `تلاش مکمل نہ ہو سکی۔ دوبارہ کوشش کریں۔`

### 4.7 Synchronization & Conflict Handling
- Search queries are ephemeral (not synced).
- `search_scopes` (`v1.1`, `ACT-27`) sync via Clamped LWW with tombstone (`deleted_at`) across Mobile, Desktop, and Web (server-backed PG 16 on Web).

### 4.8 Data Persistence & Deletion Behavior
- **Mobile & Desktop:** Local Tantivy index segments on device filesystem; `search_scopes` in `user_data_*.db`. Deleting a book removes `Term(book_id)` from Tantivy.
- **Web:** Server-side Tantivy index behind Go API; signed-in `search_scopes` persisted in PostgreSQL 16 via Go API (`Planned — TB-1`).

### 4.9 Urdu UI Copy & Messages (Zero Jargon)
- Modes: `متنِ اصل` (Exact) / `وسیع تلاش` (Broad)
- Scope filters: `صرف متن`, `صرف حواشی`, `صرف موافق للمطبوع`
- Voice Search (`v1.1`): `آواز سے تلاش`, `مائیکروفون کی اجازت درکار ہے`, `آواز کی سہولت اس وقت دستیاب نہیں`

### 4.10 Given/When/Then Acceptance Scenarios
1. **Given** a book contains `قرآن و سنت` and `خوب‌صورت`, **When** the user searches `قرآن و سنت` in `متنِ اصل`, **Then** `و` is treated as a normal word and matches the exact phrase without boolean syntax errors.
2. **Given** a user searches `گھر` in `وسیع تلاش`, **When** Tantivy normalizes the query, **Then** `ھ` (`U+06BE`) is NOT collapsed into `ہ` (`U+06C1`) and `گر` does not produce false matches.
3. **Given** Web `/search` is enabled (`TB-1` + `TB-5` passed) and the user is NOT signed in, **When** the Guest submits a search on `/search`, **Then** results are returned without any login prompt.

---

## Domain 5: Annotations & Research Workspaces (`نوٹس`, `بک مارکس`, `تحقیقات`) — `v1.0` *(Workspaces: `v1.1`)*

### 5.1 Entry Points & Required Permissions
- **Mobile:** Tab 3 (`محفوظات`), Reader Text Selection Menu / PDF Toolbar, Bookmarks & Notes lists (`ACT-13`, `ACT-19`, `ACT-28`).
- **Desktop:** `نوٹس اور تحقیق` menu, TipTap Notes Pane, Reader Right-Click Context Menu (`Ctrl+D`, `Ctrl+Shift+N`), `v1.1` Research Workspaces Pane.
- **Web:** `/b/{book_id}/v/{vol}/p/{page}` (Signed-In annotation controls), `/account` (Notes/Bookmarks list), `/account/workspaces` (`v1.1` Signed-In Read-Only view).
- **Permissions:** Mobile & Desktop: `Both` (Guest writes to `user_data_guest.db`); Web: `Signed-In Only`.

### 5.2 Preconditions & Business Rules
- **Canonical Anchor Integrity:** Unicode highlights store 0-based `[char_start, char_end)` **Unicode scalar offsets** over NFC `body_display`; PDF highlights store normalized `[0.0, 1.0]` top-left upright rects (`pdf_rects_norm_json`).
- **No Implicit Cloud Shelf:** Creating any bookmark, highlight, or note **never** adds the book to Cloud Shelf (`user_library_items`).
- **Non-Destructive Conflict Copies (`notes` & `research_workspaces`):** Server returns `409 REVISION_MISMATCH` if `base_revision < current.revision`; client **never overwrites** either version — it saves the local edit as a new UUID with `conflict_of_id` pointing to the server version and surfaces a plain Urdu comparison banner.
- **Workspace Item Orphan Guard (`workspace_items`):** If parent workspace was deleted on another device (`409 PARENT_DELETED`), client preserves the item locally in a recovery state and prompts the user rather than silently discarding it.
- **`AUTHENTICATED_LOCAL_ONLY` Annotation Contract (`Gate 1` Unresolved):** When a Mobile/Desktop user is authenticated via Email OTP while `Gate 1` is unresolved (Domain 8), all new annotations, edits, bookmarks, highlights, and reading progress continue to be written to `user_data_guest.db` as `LOCAL_ONLY`, existing local data remains available, **zero** synchronization mutations are added to `sync_outbox`, and Cloud Shelf writes remain disabled. The normal `Gate 1` migration workflow is the **only** route to transferring those records into `user_data_{user_id}.db`.
- **Gates:** M/D local annotations require **zero** Track B gates; Web persistence & cross-device sync require `Gate 1` + `TB-1` + `TB-2` + `TB-4`.

### 5.3 Normal End-to-End User Journey
- **Mobile & Desktop:** User selects text (or PDF region) → taps `نشان لگائیں` / `نوٹ لکھیں` / `بک مارک` → writes immediately to `004_user_data.sql` (`user_data_guest.db` in Guest or `AUTHENTICATED_LOCAL_ONLY` mode with zero `sync_outbox` writes; `user_data_{user_id}.db` + UUIDv7 `change_id` in `sync_outbox` only when fully `AUTHENTICATED` with `Gate 1` active and sync enabled) → visible immediately in `محفوظات` / Notes Pane. In `v1.1` Desktop, user adds passages/notes/page ranges into a Research Workspace (`تحقیقات`), reorders via `sort_order`, and exports to DOCX/RTF/Markdown/HTML/XML.
- **Web (Signed-In):** User creates/edits a note or bookmark on `/b/...` → submits via Go API (`POST /api/v1/sync/push`, `Planned — TB-1`) → persisted directly in PostgreSQL 16 (zero client SQLite). In `v1.1`, `/account/workspaces` provides read-only inspection and passage jump.

### 5.4 State Machine & Transitions
- **Annotation Sync States:** `LOCAL_ONLY` (Guest **and** `AUTHENTICATED_LOCAL_ONLY` — zero `sync_outbox` writes) | `PENDING_SYNC` (in `sync_outbox`, only when `AUTHENTICATED` + `Gate 1` active) → `IN_FLIGHT` → `SYNCED` | `PAUSED_BY_PRIVACY` | `CONFLICT_COPY_CREATED` (`conflict_of_id != NULL`).
- **Conflict Resolution Flow (`notes` — Idempotent & Safely Retryable):** `CONFLICT_COPY_CREATED` → user opens side-by-side Urdu compare view → chooses `موجودہ نسخہ رکھیں` (keep server, soft-delete conflict copy) OR `اپنا نسخہ رکھیں` (update main note with local text, soft-delete conflict copy) OR `دونوں محفوظ رکھیں` (clear `conflict_of_id` to keep both as independent notes) → writes resolution mutation(s) with persistent UUIDv7 `change_id`(s) into `sync_outbox` → `SYNCED`. If a network interruption occurs mid-resolution push, retrying with the identical `change_id`(s) is strictly idempotent and produces zero duplicate notes or lost edits.

### 5.5 Offline Behavior
- **Mobile & Desktop:** 100% full read/write offline. Signed-in edits accumulate in `sync_outbox` (`status = 'pending'`) and push idempotently upon reconnect.
- **Web (Signed-In Draft Protection):** Online-Only (no persistent Guest browser annotations). If a signed-in user loses connectivity while composing a note or annotation before submitting:
  - Preserve the unsent editor content in current browser memory (React/TipTap state).
  - Display a clear offline warning (`آپ کا انٹرنیٹ منقطع ہے۔ آپ کی تحریر محفوظ نہیں ہوئی، انٹرنیٹ بحال ہونے پر دوبارہ کوشش کریں۔`).
  - Never claim the note was saved.
  - Keep the submit/retry action ready when connectivity returns.
  - Warn before page navigation or tab close (`beforeunload` / route guard) if unsaved text would otherwise be lost.

### 5.6 Loading, Empty, Error & Retry States
- **Empty Notes:** `ابھی کوئی نوٹ محفوظ نہیں۔ مطالعہ کے دوران کسی بھی عبارت پر نوٹ لکھیں۔`
- **Conflict Banner:** `اس نوٹ کا ایک اور نسخہ محفوظ ہو گیا ہے تاکہ آپ کی کوئی تحریر ضائع نہ ہو۔ براہِ کرم دونوں نسخوں کا موازنہ کر لیں۔`
- **Sync Retry:** Failed outbox pushes stay `failed`/`pending` with exponential backoff and reuse the identical `change_id` so server deduplication prevents duplicate rows.

### 5.7 Synchronization & Conflict Handling
- `bookmarks` / `highlights`: Distinct UUIDs coexist (union); same UUID resolves by clamped LWW.
- `notes` / `research_workspaces`: Non-destructive `409 REVISION_MISMATCH` → `conflict_of_id` copy. Resolution mutations themselves reuse stable UUIDv7 `change_id`s so interrupted resolution syncs are idempotent and safely retryable.
- `workspace_items`: Independent item-level sync; `409 PARENT_DELETED` triggers local recovery prompt.
- `410 RESYNC_REQUIRED` (stale cursor beyond 90-day tombstone window): client runs `POST /api/v1/sync/snapshot/init` + `GET /api/v1/sync/snapshot/page` keyset pagination (`revision <= R`) while **preserving local `sync_outbox`**, then resumes incremental pull from `R`.

### 5.8 Data Persistence & Deletion Behavior
- **Mobile & Desktop:** `user_data_guest.db` or `user_data_{user_id}.db` (`WAL`, `FK=ON`). Soft-delete sets `deleted_at` (tombstone) for sync propagation; never touches `book.db`.
- **Web:** PostgreSQL 16 via Go API (`Planned — TB-1`).

### 5.9 Urdu UI Copy & Messages (Zero Jargon)
- Conflict resolution buttons: `دونوں کا موازنہ کریں`, `یہ نسخہ رکھیں`, `دونوں محفوظ رکھیں`
- Delete undo snackbar: `نوٹ حذف کر دیا گیا۔` + `واپس لائیں`
- Web unsaved draft navigation warning: `آپ کی تحریر ابھی محفوظ نہیں ہوئی۔ صفحہ چھوڑنے پر یہ ضائع ہو سکتی ہے۔`

### 5.10 Given/When/Then Acceptance Scenarios
1. **Given** Device A and Device B both edit the same note offline, **When** Device A syncs first and Device B pushes later, **Then** the server returns `409 REVISION_MISMATCH`, Device B creates a non-destructive conflict copy with `conflict_of_id`, and displays the plain Urdu comparison banner with zero data loss.
2. **Given** a signed-in user's device was offline for >90 days (`cursor < min_available_revision`) and has 2 unsynced local notes, **When** it syncs, **Then** the server returns `410 RESYNC_REQUIRED`, the client hydrates via pinned snapshot (`snapshot_revision = R`), preserves both unsynced local notes in `sync_outbox`, and pushes them cleanly afterward.
3. **Given** a user creates 3 bookmarks in a book, **When** they open `میری الماری` (Cloud Shelf), **Then** the book was NOT implicitly added to Cloud Shelf.

---

## Domain 6: Dictionary / Lughat (`لغت`) — `v1.1`

### 6.1 Entry Points & Required Permissions
- **Mobile:** Tab 2 (`تلاش → لغت`), Reader Unicode Text Selection Menu (`لغت` — hidden in PDF-only/PDF modes) — `ACT-29`.
- **Desktop:** `تلاش → لغت`, Reader Right-Click Context Menu (`لغت میں دیکھیں` — Unicode modes only).
- **Web:** `/dictionary` route, Reader word-tap sheet on `/b/{book_id}/v/{vol}/p/{page}` (Unicode modes only).
- **Permissions:** Guest and Signed-In (`Both`).

### 6.2 Preconditions & Business Rules
- **Engine Lock:** Dedicated Rust Tantivy headword index (`DictionaryIndex` in `crates/tantivy-index` over `dictionary_entries`); **zero SQLite FTS5** and zero slow `LIKE '%...%'` queries.
- **Format Guard:** Dictionary word-tap is enabled **only** in Unicode reading modes (`unicode`, `hybrid_pdf_unicode` Unicode); hidden in `pdf_only` and `pdf_with_toc_index`.
- **Web Architecture:** Web invokes Go `net/http` (`GET /api/v1/dictionary` — `Planned — TB-1` `v1.1` addition) backed by Rust Tantivy (zero local Tantivy in browser).
- **Lookup Order & `v1.2` Scope Boundary:** Exact headword (`headword_exact`) → Prefix autocomplete → Broad fallback (`headword_broad`, keeping `ھ`, `ے`, `ں`, `ۂ` distinct) → stored `root_ar` dictionary metadata field (if present in `dictionary_entries`). Reading stored `root_ar` metadata is a simple index lookup and does **NOT** introduce the full Arabic Root Morphology / morphological analyzer feature deferred to `v1.2`.
- **Gates:** Mobile/Desktop require at least one installed dictionary book (`is_dictionary = 1`); Web requires `TB-1` (`v1.1` dict route) + `TB-5`.

### 6.3 Normal End-to-End User Journey
- **Mobile & Desktop:** User taps a word in Reader (or types a headword in `لغت` tab) → `DictionaryIndex` resolves exact/prefix/broad matches (`<10 ms` p95 target) → displays grouped definitions across installed dictionaries (Urdu & Arabic) → tapping *"مکمل صفحہ دیکھیں"* jumps directly to `passage_id` inside the dictionary's `book.db`.
- **Web:** User opens `/dictionary` (or taps a word in Unicode Reader) → Go API `GET /api/v1/dictionary?q=...` queries Rust Tantivy → renders matching entries with links to `/b/{dict_book_id}/v/{vol}/p/{page}`.

### 6.4 State Machine & Transitions
- **States:** `IDLE` → `LOOKING_UP` → `EXACT_MATCH` | `BROAD_FALLBACK_MATCH` | `NO_DICTIONARY_INSTALLED` | `NO_ENTRY_FOUND` | `LOOKUP_ERROR`.
- **Failure Transition:** If a user taps `لغت` on Mobile/Desktop with zero dictionary books installed → transitions to `NO_DICTIONARY_INSTALLED` with a one-tap link to filtered `کتب خانہ` (`لغات ڈاؤن لوڈ کریں`).

### 6.5 Offline Behavior
- **Mobile & Desktop:** 100% offline once at least one dictionary `book.db` (`is_dictionary = 1`) is installed.
- **Web:** Online-Only.

### 6.6 Loading, Empty, Error & Retry States
- **Loading:** Compact inline spinner inside lookup sheet.
- **No Dictionary Installed (M/D):** `لغت استعمال کرنے کے لیے پہلے کتب خانے سے کوئی لغت ڈاؤن لوڈ کریں۔` + `لغات دیکھیں`.
- **Not Found:** `اس لفظ کا اندراج دستیاب لغات میں نہیں ملا۔`
- **Web Error:** `لغت کی تلاش مکمل نہ ہو سکی۔ دوبارہ کوشش کریں۔`

### 6.7 Synchronization & Conflict Handling
- Dictionary lookups are read-only and ephemeral (not synced).

### 6.8 Data Persistence & Deletion Behavior
- **Mobile & Desktop:** Read-only `dictionary_entries` in dictionary `book.db` + dedicated Tantivy `index/dict/` segments. Deleting a dictionary book removes its entries from `index/dict/`.
- **Web:** Server-side Tantivy dictionary index behind Go API (`Planned — TB-1`).

### 6.9 Urdu UI Copy & Messages (Zero Jargon)
- Entry labels: `لغت`, `لغت میں دیکھیں`, `مکمل اندراج پڑھیں`, `لغات ڈاؤن لوڈ کریں`

### 6.10 Given/When/Then Acceptance Scenarios
1. **Given** a `pdf_only` book is open, **When** the user opens the Reader menu, **Then** `لغت` lookup is hidden.
2. **Given** Mobile is offline with an Urdu dictionary installed, **When** the user taps a word in a Unicode book, **Then** matching definitions appear in a bottom sheet from local Tantivy with zero network calls.
3. **Given** Mobile has zero dictionary books installed, **When** the user opens the `لغت` tab, **Then** a clear Urdu prompt links directly to downloadable dictionaries in `کتب خانہ`.

---

## Domain 7: Cloud Shelf (`میری الماری`) & Saved Reading Sessions (`الجلسات المحفوظة`) — `v1.0 — Gated` *(Sessions: `v1.0` local on Desktop)*

### 7.1 Entry Points & Required Permissions
- **Mobile:** Tab 1 (`کتب خانہ → میری الماری` chip), Book Card (`الماری میں شامل کریں` / `الماری سے ہٹائیں`), Tab 3 (`حالیہ مطالعہ` automatic last-open resume) — `ACT-14`, `ACT-20`.
- **Desktop:** `اکاؤنٹ → میری الماری`, Book Card, `فائل → محفوظ نشست کھولیں` / `موجودہ نشست محفوظ کریں` (`Ctrl+S`).
- **Web:** `/account` (Strictly **Read-Only** Cloud Shelf view + Signed-In server-persisted Saved Sessions list).
- **Permissions:**
  - **Cloud Shelf:** Signed-In Only; gated on **`Gate 1` + `TB-1` + `TB-2`**. **Web is strictly Read-Only** (View only — no Add, Remove, On-Demand Restore, or Download).
  - **Saved Reading Sessions:** Desktop `Both` (Full local multi-tab save/restore); Mobile `Both` (Limited: local automatic last-open book/page resume); Web `Signed-In Only` (Limited: server-persisted session list/restore via Go API).

### 7.2 Preconditions & Business Rules
- **Explicit Cloud Shelf Invariant (No Implicit Add):** `user_library_items` is mutated **exclusively** by explicit Shelf Add/Remove actions on Mobile and Desktop. Bookmarks, notes, highlights, or downloads never implicitly add a book to Cloud Shelf.
- **Separation of Shelf vs Local Downloads:** Removing a book from Cloud Shelf does **not** delete its local `book.db`/`.pdf` on disk; deleting a local book binary does **not** remove it from Cloud Shelf.
- **On-Demand Restore (`v1.0 — Gated`, M/D only):** Tapping a Cloud Shelf item not yet installed on the current device triggers Domain 2 (`ACT-04`) single-book download. (Bulk Smart/Selective Restore is deferred to `v1.1`.)
- **Gates:** Cloud Shelf write/sync requires `Gate 1` + `TB-1` + `TB-2`; Web sessions require `TB-1` + `TB-2`.

### 7.3 Normal End-to-End User Journey
- **Mobile & Desktop (Cloud Shelf):** Signed-in user taps `الماری میں شامل کریں` on Book Card → inserts/updates `user_library_items` in `004_user_data.sql` + queues `sync_outbox` row → syncs across devices → on a second device, user opens `میری الماری`, sees the book marked `آلے پر موجود نہیں`, taps it to trigger On-Demand Restore (`ACT-04`).
- **Desktop (Saved Sessions):** User arranges multiple `dockview-react` Reader tabs → presses `Ctrl+S` → enters session name → persists `tabs_json` (`tabs_json.schema.json`) to `reading_sessions` → later opens `محفوظ نشست کھولیں` to restore exact tabs, passages, and modes.
- **Web:** Signed-in user opens `/account` → views Read-Only Cloud Shelf (clicking a book opens `/b/{book_id}` online) and views/restores server-persisted Saved Sessions via Go API (`Planned — TB-1`).

### 7.4 State Machine & Transitions
- **Cloud Shelf Item States (M/D):** `NOT_ON_SHELF` ↔ (`explicit Add/Remove`) ↔ `ON_SHELF_LOCAL_ABSENT` → (`On-Demand Restore`) → `ON_SHELF_INSTALLED`.
- **Cloud Shelf Snapshot State (M/D):** `UNLOADED_NO_SNAPSHOT` → (`initial online pull succeeds`) → `CACHED_SNAPSHOT_READY` (`0` or more items).
- **Failure Transition:** If a Saved Session references a `book_id` that is no longer installed on Desktop or was hidden (`is_hidden = 1`), opening the session restores all valid tabs and displays a non-blocking banner listing skipped/missing books with `ڈاؤن لوڈ کریں` where eligible.

### 7.5 Offline Behavior
- **Mobile & Desktop (Cloud Shelf):**
  - If a cached Cloud Shelf snapshot exists (`CACHED_SNAPSHOT_READY`), viewing Cloud Shelf and adding/removing Shelf items (queued in `sync_outbox`) work fully offline; tapping On-Demand Restore on a non-installed book while offline shows the Domain 2 offline notice.
  - **If no cached shelf snapshot exists yet (`UNLOADED_NO_SNAPSHOT`) while offline:** Display an explicit offline/unloaded state (`الماری کی معلومات ابھی لوڈ نہیں ہو سکیں — دیکھنے کے لیے انٹرنیٹ سے منسلک ہوں`) and **never** display an empty shelf as though the server confirmed the account has zero saved books.
- **Mobile & Desktop (Reading Sessions):** Local Desktop multi-tab save/restore and Mobile local automatic last-open resume work 100% offline.
- **Web:** Online-Only.

### 7.6 Loading, Empty, Error & Retry States
- **Empty Cloud Shelf (Confirmed Cached Snapshot):** `آپ کی الماری ابھی خالی ہے۔ پسندیدہ کتابوں کو یہاں محفوظ کریں۔`
- **Offline Without Cached Shelf Snapshot:** `الماری کی معلومات ابھی محفوظ نہیں ہو سکیں۔ دیکھنے کے لیے انٹرنیٹ سے منسلک ہوں۔` + `دوبارہ کوشش کریں`.
- **Empty Saved Sessions (Desktop):** `ابھی کوئی محفوظ نشست موجود نہیں۔`
- **Sync/Load Error:** `الماری کی معلومات لوڈ نہ ہو سکیں۔ دوبارہ کوشش کریں۔`

### 7.7 Synchronization & Conflict Handling
Cloud Shelf and Reading Sessions have separate persistence and synchronization contracts:
- **Cloud Shelf (`user_library_items`):** Mobile & Desktop local state plus gated cloud synchronization via **Clamped LWW with tombstone (`deleted_at`)** (`Gate 1` + `TB-1` + `TB-2` + `TB-4`). Re-adding a previously removed Shelf book updates `deleted_at = NULL` with the latest clamped timestamp. Web is strictly Read-Only.
- **Desktop Saved Sessions (`reading_sessions`):** Full local multi-tab save/restore (`v1.0` local).
- **Mobile Reading Sessions:** Local automatic last-open book/page resume (`v1.0` local).
- **Web Saved Sessions:** Signed-in server-backed list/restore in PostgreSQL 16 via Go API (`v1.0 — Gated`, `TB-1` + `TB-2`).
- **Cross-Device Session Synchronization:** Enabled **only** when explicitly supported and all required gates (`Gate 1` + `TB-1` + `TB-2` + `TB-4`) pass (Clamped LWW with tombstone). Whenever Mobile/Desktop saved sessions are synchronized across devices, their Guest-to-Account migration must also be covered by **`Gate 1`** (`guest_migration_journal` + topological `id_remap`).

### 7.8 Data Persistence & Deletion Behavior
- **Mobile & Desktop:** `user_library_items` and `reading_sessions` in `user_data_*.db`. Removing a Shelf item sets `deleted_at` (never deletes local `books/`).
- **Web:** PostgreSQL 16 via Go API (`Planned — TB-1`).

### 7.9 Urdu UI Copy & Messages (Zero Jargon)
- Cloud Shelf: `میری الماری`, `الماری میں شامل کریں`, `الماری سے ہٹائیں`, `آلے پر ڈاؤن لوڈ کریں`
- Sessions: `محفوظ نشستیں`, `موجودہ نشست محفوظ کریں`, `نشست کھولیں`

### 7.10 Given/When/Then Acceptance Scenarios
1. **Given** a signed-in user opens `/account` on Web, **When** viewing `میری الماری`, **Then** only read-only viewing and online reading links appear — Add, Remove, and Local Restore controls are absent.
2. **Given** a signed-in user removes a book from Cloud Shelf on Mobile, **When** they check `محفوظ کتابیں`, **Then** the local downloaded `book.db` remains installed and readable offline.
3. **Given** `Gate 1` is unresolved, **When** a user views Book Card or Settings, **Then** Cloud Shelf Add/Remove controls remain hidden/disabled.

---

## Domain 8: Guest Onboarding, Migration & Multi-Account — `v1.0 — Gated` *(OAuth, Multi-Account & Smart Restore: `v1.1`)*

### 8.1 Entry Points & Required Permissions
- **Mobile:** First launch (Guest Mode), Tab 4 (`ترتیبات → اکاؤنٹ میں داخل ہوں`, `اکاؤنٹ سے باہر نکلیں`); `v1.1` `اکاؤنٹ تبدیل کریں`, `کتب بحال کریں` — `ACT-17`, `ACT-18`, `ACT-21`, `ACT-25`, `ACT-26`.
- **Desktop:** First launch (Guest Mode), `اکاؤنٹ → ای میل سے داخل ہوں`, `اکاؤنٹ سے باہر نکلیں`.
- **Web:** `/account` (Email OTP Sign-In, Logout; no Guest-to-Account migration since Web has no local Guest DB).
- **Permissions:** Guest → Signed-In transition.

### 8.2 Preconditions & Business Rules
- **Zero-Prompt Guest Launch:** First launch on Mobile/Desktop opens directly into Guest Mode (`user_data_guest.db`, `db_identity.db_kind = 'guest'`, `owner_user_id IS NULL`) with zero login modal.
- **Decoupled Gate Rule & `AUTHENTICATED_LOCAL_ONLY` Contract (Locked to `docs/07` Section 5.1):**
  - Email OTP Sign-In (`ACT-17`) requires `TB-1` + `TB-3` (independent of `v1.1` OAuth).
  - Minimum Safe Guest-to-Single-Account Migration (`ACT-18`) requires **`Gate 1` + `TB-1` + `TB-4`**.
  - **Hard Safety Invariant (Blocked Migration):** If Email OTP succeeds while `Gate 1` has not passed production verification, the client MUST enter **`AUTHENTICATED_LOCAL_ONLY`**:
    - Authentication succeeds (tokens are stored and non-sync account controls permitted by `TB-1`/`TB-3` remain accessible).
    - `user_data_guest.db` remains untouched and continues to be the active local data source: existing notes, bookmarks, highlights, and reading progress remain available, and all new annotations/edits continue to be written to `user_data_guest.db` as `LOCAL_ONLY`.
    - **No synchronization mutations are added to `sync_outbox`**, and Synchronization and Cloud Shelf writes remain unavailable.
    - The account interface explains clearly in plain Urdu that local data migration is not yet available.
    - No empty `user_data_{user_id}.db` silently replaces `user_data_guest.db`.
    - When `Gate 1` becomes available, the normal `Gate 1` migration process is the **only** route to transferring those records (original + newly created local edits) from `user_data_guest.db` into `user_data_{user_id}.db`.
    - **No Empty-Guest Bypass:** Even an empty `user_data_guest.db` MUST NOT be treated as permission to bypass the release-level `Gate 1` synchronization restriction.
- **Platform Token Storage:** Mobile/Desktop store rotating opaque refresh tokens in native OS Keystore/Keychain/DPAPI; Web uses Go-managed `HttpOnly; Secure; SameSite=Lax` cookies (never Keystore/Keychain).
- **OTP Hardening:** Keyed `HMAC-SHA256`, atomic single-use `consumed_at`, 10-min TTL, 5 max attempts, 60s resend cooldown (invalidating prior challenges), rate limits `3/15m` and `10/24h`.
- **Safe Sign-Out:** Checks `sync_outbox` on M/D; blocks silent sign-out if unsynced items remain; preserves `books/` and `catalog.db`; on Web clears `HttpOnly` cookies & browser query cache.
- **`v1.1` Scope:** Google & Apple OAuth (`ACT-25`), Multi-Account Switching (`Account A ↔ Account B` with strict `db_identity` teardown-before-switch), and Smart/Selective Bulk Restore (`restore_sessions` + 4 freshness states, `ACT-26`).

### 8.3 Normal End-to-End User Journey
- **Mobile & Desktop (Email OTP + Gate 1 Migration):** User works in Guest Mode → taps `ای میل سے داخل ہوں` → enters email → `POST /api/v1/auth/otp/request` (`Planned — TB-1`, SMTP `TB-3`) → enters 6-digit code → `POST /api/v1/auth/otp/verify` issues 10–15 min Ed25519 JWT + rotating refresh token.
  - **Path A (`Gate 1` NOT Active):** Client enters `AUTHENTICATED_LOCAL_ONLY`. `user_data_guest.db` stays active and untouched, no empty account DB replaces it, sync stays disabled, and the account screen shows the plain Urdu migration-unavailable notice.
  - **Path B (`Gate 1` Active):** App asserts `db_identity` is guest → hydrates `user_data_{U}.db` (`cursor = 0`) → if `user_data_guest.db` has records, runs topological `id_remap` (parents before children) + writes permanent UUIDv7 `change_id`s to `guest_migration_journal` → pushes idempotently via `POST /api/v1/sync/push` → clears `user_data_guest.db` **only** after 100% of journal rows are `acked`.
- **Web (Email OTP):** User visits `/account` → completes Email OTP → server sets `HttpOnly; Secure; SameSite=Lax` cookies → user accesses synced account views. Logout calls `POST /api/v1/auth/logout` and clears cookies + React Query cache.

### 8.4 State Machine & Transitions
- **OTP Auth States:** `ENTER_EMAIL` → `OTP_SENT` (60s resend timer) → `VERIFYING` → (`Gate 1` active) `AUTHENTICATED` | (`Gate 1` inactive) `AUTHENTICATED_LOCAL_ONLY` | `OTP_INVALID` (up to 5 attempts) | `OTP_EXPIRED` | `RATE_LIMITED` (`429`).
- **Blocked-Migration Recovery Transition:** `AUTHENTICATED_LOCAL_ONLY` → (`Gate 1` later becomes active) → `INITIATED` (runs full durable migration from untouched `user_data_guest.db`) → `AUTHENTICATED`.
- **Guest Migration State Machine (`guest_migration_journal`):** `INITIATED` → `STAGED` (topological `id_remap` + UUIDv7 `change_id`s persisted) → `PUSHING` → `VERIFIED` (100% `acked`) → `FINALIZED` (guest rows cleared).
- **Failure & Crash Recovery Transitions:**
  - **App Crash or Network Drop Mid-`PUSHING`:** On next launch, app detects incomplete `guest_migration_journal`, **reuses the exact persisted `change_id`s** (`UNIQUE(user_id, change_id)` prevents duplicates), and resumes pushing. `user_data_guest.db` is **never** cleared until `VERIFIED`.
  - **Auth Session Expiry Mid-Migration:** If the authentication session expires during an interrupted migration, the client prompts for re-authentication while **preserving `guest_migration_journal` and all original UUIDv7 `change_id` values** intact; once re-authenticated, migration resumes idempotently using the exact persisted `change_id`s with zero duplicates.
  - **Refresh Token Replay Detected:** Server revokes entire `family_id`, returns `401`, client triggers Safe Sign-Out (preserving unsynced local data and `books/`) and prompts fresh OTP sign-in.
  - **`db_identity` Mismatch on Open:** Hard-refuses DB open to prevent Account A → Account B leakage.

### 8.5 Offline Behavior
- **Mobile & Desktop:** Guest Mode works 100% offline. Starting Email OTP offline is disabled with plain Urdu offline notice. Signed-in users (including `AUTHENTICATED_LOCAL_ONLY`) continue reading and annotating offline against their active local DB; Safe Sign-Out blocks if `sync_outbox` has unsynced items.
- **Web:** Online-Only.

### 8.6 Loading, Empty, Error & Retry States
- **OTP Sending / Verifying:** Disabled submit button + progress indicator.
- **Invalid / Expired OTP:** `تصدیقی کوڈ درست نہیں یا مدت ختم ہو چکی ہے۔ دوبارہ کوشش کریں۔`
- **Rate Limited (`429`):** `بہت زیادہ کوششیں ہو گئیں۔ براہِ کرم تھوڑی دیر بعد دوبارہ کوشش کریں۔`
- **Blocked Migration (`AUTHENTICATED_LOCAL_ONLY`):** `آپ اکاؤنٹ میں داخل ہو چکے ہیں، لیکن مقامی ڈیٹا کی منتقلی اور ہم آہنگی ابھی دستیاب نہیں۔ آپ کے تمام مقامی نوٹس اور بک مارکس محفوظ ہیں۔`
- **Migration Interrupted:** `آپ کے محفوظ نوٹس اکاؤنٹ میں منتقل کیے جا رہے ہیں — انٹرنیٹ بحال ہونے پر منتقلی خودکار مکمل ہو جائے گی۔`

### 8.7 Synchronization & Conflict Handling
- Idempotent `change_id` reuse guarantees zero duplicate annotations even if migration or push requests are retried multiple times over flaky connections.
- Topological `id_remap` prevents UUID collisions between Guest data and existing Account data without breaking `workspace_items` or `conflict_of_id` references.

### 8.8 Data Persistence & Deletion Behavior
- **Mobile & Desktop:** `users/user_data_guest.db` (kept untouched in `AUTHENTICATED_LOCAL_ONLY`; cleared **only** at `FINALIZED`) and `users/user_data_{user_id}.db` (isolated on disk; preserved on Safe Sign-Out). Local `books/` and `catalog.db` are never deleted.
- **Web:** `HttpOnly` cookies cleared on logout; server records stay in PostgreSQL 16.

### 8.9 Urdu UI Copy & Messages (Zero Jargon)
- Sign-In: `ای میل سے داخل ہوں`, `تصدیقی کوڈ بھیجیں`, `6 ہندسوں کا کوڈ درج کریں`, `دوبارہ کوڈ بھیجیں`
- Safe Sign-Out (Unsynced): `آپ کے کچھ نوٹس ابھی محفوظ نہیں ہوئے۔ باہر نکلنے سے پہلے محفوظ کرنے کا انتظار کریں۔`
- Safe Sign-Out (Clean): `کیا آپ اکاؤنٹ سے باہر نکلنا چاہتے ہیں؟ آپ کی ڈاؤن لوڈ شدہ کتابیں اس آلے پر محفوظ رہیں گی۔`

### 8.10 Given/When/Then Acceptance Scenarios
1. **Given** a Guest user has 4 notes and 2 bookmarks in `user_data_guest.db` and signs in via Email OTP with `Gate 1` active, **When** the app crashes after 2 of 6 migration items are pushed, **Then** on restart the app resumes from `guest_migration_journal` reusing the same `change_id`s, creates zero duplicates, and clears `user_data_guest.db` only after all 6 are `acked`.
2. **Given** a signed-in user has 1 unsynced note offline, **When** they tap `اکاؤنٹ سے باہر نکلیں`, **Then** Safe Sign-Out blocks silent sign-out with the plain Urdu warning and preserves the note.
3. **Given** a stolen rotated refresh token is replayed, **When** presented to `POST /api/v1/auth/token/refresh`, **Then** the server revokes the entire `family_id`, returns `401`, and forces re-authentication without deleting local books.
4. **Given** a Guest user has 20 notes (or even 0 notes) in `user_data_guest.db` and Email OTP is operational while `Gate 1` has not passed verification, **When** the user completes Email OTP authentication, **Then** the client enters `AUTHENTICATED_LOCAL_ONLY`, `user_data_guest.db` remains untouched and active, no empty account DB replaces it, synchronization remains unavailable, and the account screen explains that local data migration is not yet available.

---

## Domain 9: Privacy, Devices, Account Deletion & Publisher Lifecycle — `v1.0 — Gated` *(Publisher CLI: Internal Offline Tool)*

### 9.1 Entry Points & Required Permissions
- **Mobile:** Tab 4 (`ترتیبات → رازداری کی ترتیبات`, `منسلک آلات`, `اپنا ڈیٹا حاصل کریں`, `اکاؤنٹ مستقل ختم کریں`) — `ACT-22`, `ACT-23`, `ACT-24`.
- **Desktop:** `اکاؤنٹ` menu (`رازداری کی ترتیبات`, `منسلک آلات`, `ڈیٹا ایکسپورٹ`, `اکاؤنٹ ختم کریں`).
- **Web:** `/account/devices`, `/account/privacy`, `/privacy`.
- **Internal Publisher CLI (Non-App):** Offline publisher workstation running `tools/maktaba-ingest` (never exposed in Mobile, Desktop, or Web UI).
- **Permissions:** Account controls: `Signed-In Only`; Public `/privacy` page: `Both`; Publisher CLI: Authorized internal operator only.

### 9.2 Preconditions & Business Rules
- **Per-Feature Gates (Decoupled from `Gate 1`):**
  - Manage Devices (`ACT-23`) & Privacy Toggles (`ACT-22`): `TB-1`.
  - Data Export & In-App Account Deletion (`ACT-24`): `TB-1` + `TB-3`.
- **Privacy Toggle Pause & Idempotent Reactivation:** Disabling sync marks pending `sync_outbox` rows `paused_by_privacy` (preserving local and cloud data); re-enabling transitions `paused_by_privacy` back to `pending` and pushes idempotently using existing `change_id`s with zero duplicates.
- **Distinct Revocation vs. Deletion Outcomes (`401 DEVICE_REVOKED` vs `401 ACCOUNT_DELETED`):**
  - **Device Revocation (`401 DEVICE_REVOKED`):** Revoking Device B from Device A immediately invalidates Device B's tokens. On Device B's next server interaction, receiving `401 DEVICE_REVOKED` triggers local Safe Sign-Out — clearing credentials while safely preserving locally unsynced `user_data_{U}.db` data (as well as `books/` and `catalog.db`).
  - **Account Deletion (`401 ACCOUNT_DELETED`):** Requires fresh re-authentication within 5 minutes → revokes all sessions/tokens immediately → records the non-PII keyed `HMAC-SHA256(BACKUP_TOMBSTONE_PEPPER, user_id)` deletion tombstone **before** account records are removed → 24-hour live hard-delete SLA → discloses 30-day rolling encrypted backup expiry → persists the keyed HMAC tombstone in an **off-DB** `deleted_user_ids` ledger (e.g., isolated R2 bucket) so any DR restore scrubs deleted users cleanly (`TB-3`).
    - **Indefinite Non-PII Tombstone Retention & Opaque Refresh-Token Detection:**
      - **Indefinite Retention:** Because the keyed HMAC tombstones are fixed-size, non-PII hashes containing zero raw `user_id` or personal data, they are retained **indefinitely** in the off-DB deletion ledger and auth/refresh tombstone lookup store (exceeding both the 30-day rolling backup window and any offline device reconnection horizon).
      - **Pre-Deletion Capture for Both JWT & Opaque Refresh Tokens:** Before hard-deleting PostgreSQL `users`, `devices`, and `refresh_tokens`, the deletion workflow records: (a) the keyed `HMAC-SHA256(BACKUP_TOMBSTONE_PEPPER, user_id)` in the `deleted_user_ids` ledger/store, and (b) keyed `HMAC-SHA256(REFRESH_TOMBSTONE_PEPPER, token_hash)` (or `family_id` hash) tombstones for the user's active opaque refresh tokens/families.
      - **Normal Authenticated Requests:** If a returning device presents a server-signed access JWT (even if expired), the auth middleware may inspect its `sub` (`user_id`) claim **strictly for deletion-tombstone lookup** via keyed HMAC — **never** treating an expired access JWT as a valid authentication credential — and returns `401 ACCOUNT_DELETED` if matched (or standard `401 TOKEN_EXPIRED` / `401 UNAUTHORIZED` otherwise).
      - **Refresh Endpoint (`POST /api/v1/auth/token/refresh`):** When a returning device with an expired access JWT submits its opaque refresh token and no active row exists in `refresh_tokens`, the refresh endpoint checks the keyed HMAC refresh-tombstone store. If matched, it returns `401 ACCOUNT_DELETED` (distinct from a generic invalid/revoked session), never issues new tokens, and never resurrects the account.
    - The **initiating device (Device A)** immediately wipes its local `user_data_{U}.db` and OS Keystore tokens while preserving `books/` and `catalog.db`.
    - **Other devices (e.g., Device B when powered off or offline)** cannot receive an immediate remote deletion command and may retain local cached `user_data_{U}.db` until they reconnect or are manually cleared. On Device B's next authenticated server interaction, the server returns `401 ACCOUNT_DELETED` (distinct from `401 DEVICE_REVOKED`), and Device B clears its credentials and performs the prescribed local `user_data_{U}.db` cleanup (while keeping public `books/` and `catalog.db`).
- **Strict Separation of Offline Publisher CLI vs. Production Publishing (`C-05` + `TB-5`):**
  1. **Offline Ingestion & Signing (`tools/maktaba-ingest`):** Strictly offline CLI with **zero network access and zero Cloudflare R2 or production upload credentials**; enforces a read-only boundary on `E:\جبرئیل` (zero RC4 bypass), ingests authorized unencrypted exports only (`C-05`), enforces `AMD-02` attestation, and emits deterministic `book.db`/`.db.zst`/`.pdf` + RFC 8785 JCS + Ed25519 signed manifests.
  2. **Authorized Production Publishing (`TB-5`):** A separate, controlled publishing process validates the signed artifact bundle's checksums and Ed25519 signature and uploads immutable versioned objects to Cloudflare R2. Actual corpus ingestion and R2 production publishing are blocked by `C-05` and `TB-5`.
  - **Jurisdictional/Edition Rights Governance, Immutable Evidence & Distribution Gate (`MKB-84`):**
    - Before any edition is promoted to public distribution, parameterized fail-closed `schemas/sqlite/queries/distribution_gate.sql` MUST evaluate both **Rights Eligibility (`is_rights_eligible`)** — separating `works.underlying_text_status` from `rights_manifest.critical_edition_apparatus_cleared`, enforcing active `jurisdictions` with exact territory override over `GLOBAL` (zero `GLOBAL` fallback for invalid codes), verifying live `VERIFIED` `evidence_artifacts` (`LEGAL_MEMO`/`PUBLISHER_GRANT`/`LICENSE_SNAPSHOT`), checking `effective_from_utc`/`expires_at_utc`/`overdue_review_policy`, and `OFFLINE_BUNDLE_DISTRIBUTION` — and **Artifact Readiness (`is_artifact_ready`)** against immutable `content_artifacts`. Both must pass (`is_distributable = 1`).
    - `rights_manifest` (`NO DELETE`, immutable identity, `policy_version + 1`, append-only `rights_audit_log`) and `evidence_artifacts` (`NO DELETE`, single combined `trg_evidence_artifacts_validate_update`, terminal `REVOKED`, append-only `evidence_audit_log`) enforce database-level application integrity only; authoritative legal evidence and compliance audit exports MUST be stored externally in WORM / immutable object storage with externally signed audit logs. Migrations run forward-only inside atomic `BEGIN IMMEDIATE` transactions (`PRAGMA foreign_keys = ON`, `PRAGMA user_version`), and non-production fixtures carry **`SYNTHETIC TEST FIXTURE — NOT A LEGAL RIGHTS DETERMINATION`**.
  - **3-Way Rights Takedown:** Transitioning `rights_manifest.distribution_clearance` to `REVOKED`/`RESTRICTED` (with incremented `policy_version`) and projecting `rights_status = 'restricted_hidden'` + `is_hidden = 1` in a re-signed manifest removes public discovery and new downloads while keeping user annotations intact and treating already-downloaded local binaries as a distinct, separate concern.

### 9.3 Normal End-to-End User Journey
- **Privacy Toggles:** Signed-in user toggles off `نوٹس اور نشانات ہم آہنگ کریں` → calls `PATCH /api/v1/account/preferences` (`Planned — TB-1`) updating `v1.0` privacy fields (`sync_annotations_enabled`, `sync_history_enabled`, `remember_downloads_enabled`) and marks local `sync_outbox` rows `paused_by_privacy` → later toggles back on → rows return to `pending` and sync cleanly.
- **Manage Devices:** User opens `منسلک آلات` → `GET /api/v1/account/devices` (`Planned — TB-1`) → taps `آلہ ہٹائیں` on an old device → `POST /api/v1/account/devices/{deviceId}/revoke` → old device receives `401 DEVICE_REVOKED` on next request and signs out safely (preserving unsynced local data).
- **Export & Account Deletion:** User taps `اپنا ڈیٹا حاصل کریں` → `POST /api/v1/account/export` (`202` queued JSON/ZIP bundle). For deletion, user taps `اکاؤنٹ مستقل ختم کریں` → completes 5-min fresh OTP re-auth → confirms permanent deletion + 30-day backup expiry disclosure + offline-device disclosure → `DELETE /api/v1/account` (`204`) → Device A wipes its local `user_data_{U}.db` and session tokens while keeping downloaded public `books/` intact; any other device receiving `401 ACCOUNT_DELETED` on next reconnect executes local `user_data_{U}.db` cleanup.
- **Internal Publisher Workflow (Two Separated Stages — Production Blocked on `C-05` + `TB-5`):**
  1. **Offline Ingestion & Signing (`tools/maktaba-ingest`):** On an air-gapped/offline workstation with zero R2 credentials, operator runs `maktaba-ingest` on authorized unencrypted source (`C-05`) → builds deterministic `book.db` (`PRAGMA quick_check == ok`) + Zstd level-19 `.db.zst` + linearized `.pdf` → signs RFC 8785 JCS manifest with offline Ed25519 key (`kid`) to produce a signed artifact bundle.
  2. **Authorized Production Publishing (`TB-5`):** A separate controlled publishing process validates the signed artifact bundle's checksums and Ed25519 signature, then uploads versioned immutable objects to Cloudflare R2.

### 9.4 State Machine & Transitions
- **Device Session States:**
  - `ACTIVE` → (`user revokes device`) → `REVOKED` → (`client receives 401 DEVICE_REVOKED`) → `LOCAL_SAFE_SIGNED_OUT` (credentials cleared, unsynced local `user_data_{U}.db` preserved).
  - `ACTIVE` → (`account deleted`) → `ACCOUNT_DELETED_PENDING_CLIENT_CLEANUP` → (`initiating device immediate` OR `other device receives 401 ACCOUNT_DELETED on reconnect`) → `LOCAL_ACCOUNT_DATA_WIPED` (credentials + `user_data_{U}.db` cleared, `books/` preserved).
- **Account Deletion States:** `ACTIVE` → `REAUTH_REQUIRED` → (`fresh OTP <= 5 min`) → `DELETION_CONFIRMED` → `TOMBSTONE_RECORDED_AND_TOKENS_REVOKED` (keyed HMAC `user_id` and opaque refresh-token/family tombstones written before deletion and exposed to auth middleware + refresh endpoint) → `LIVE_HARD_DELETED` (≤ 24h; non-PII HMAC tombstones retained indefinitely).
- **Failure Transition:** If `DELETE /api/v1/account` is called with a stale auth token (`> 5 min`), server rejects with `403 REAUTH_REQUIRED` and prompts fresh OTP verification without mutating account state.

### 9.5 Offline Behavior
- **Mobile & Desktop:** Local privacy toggle works offline (immediately pauses/unpauses local `sync_outbox` and syncs preference when online). Manage Devices, Export, and Account Deletion require connectivity and show plain Urdu offline notice when offline. An offline secondary device retains its local cached `user_data_{U}.db` until it reconnects (receiving `401 ACCOUNT_DELETED`) or is manually cleared by the user.
- **Web:** Online-Only (except static `/privacy` page if cached).

### 9.6 Loading, Empty, Error & Retry States
- **Loading Devices:** Skeleton list.
- **Re-Auth Required:** `اکاؤنٹ ختم کرنے سے پہلے براہِ کرم اپنی شناخت دوبارہ تصدیق کریں۔`
- **Device Revoked Notice (on revoked device):** `اس آلے کی رسائی ختم کر دی گئی ہے۔ جاری رکھنے کے لیے دوبارہ داخل ہوں۔ آپ کی ڈاؤن لوڈ شدہ کتابیں محفوظ ہیں۔`
- **Account Deleted Notice (on reconnecting secondary device):** `یہ اکاؤنٹ مستقل ختم کر دیا گیا ہے۔ اس آلے سے اکاؤنٹ کا مقامی ڈیٹا صاف کر دیا گیا ہے، جبکہ ڈاؤن لوڈ شدہ کتابیں محفوظ ہیں۔`

### 9.7 Synchronization & Conflict Handling
- **Privacy Preferences (`v1.0 — Gated`):** `PATCH /api/v1/account/preferences` (`TB-1`) synchronizes only the **`v1.0` privacy toggle fields** (`sync_annotations_enabled`, `sync_history_enabled`, `remember_downloads_enabled`, persisted in PostgreSQL `restore_preferences`) per user via Clamped LWW. Smart Restore fields (`wifi_only_default`, `auto_download_enabled`, `preferred_restore_format`) remain strictly scoped to the `v1.1` Smart/Selective Restore workflow (`ACT-26`) and are not exposed in `v1.0`.
- Reactivated `paused_by_privacy` rows reuse original `change_id`s so zero duplicate mutations occur on `POST /api/v1/sync/push`.

### 9.8 Data Persistence & Deletion Behavior
- **Cloud:** Keyed `HMAC-SHA256` tombstones for both `user_id` and active opaque refresh tokens/families are recorded **before** hard-delete and retained **indefinitely** (zero raw `user_id`, zero raw tokens, zero PII) across both the auth/refresh tombstone lookup store and the off-DB `deleted_user_ids` DR scrubber ledger (`TB-3`). Hard-delete cascades across `users`, `auth_identities`, `devices`, `refresh_tokens`, `sync_changes`, and all user annotation tables within 24h.
- **Local (M/D):** Initiating device immediately wipes `user_data_{user_id}.db` and OS Keystore tokens while preserving `books/` and `catalog.db`. Offline secondary devices cannot be wiped remotely while disconnected and perform the same local `user_data_{user_id}.db` cleanup on their next authenticated interaction (`401 ACCOUNT_DELETED`) or when manually cleared.
- **Web:** Clears `HttpOnly` cookies and browser cache.

### 9.9 Urdu UI Copy & Messages (Zero Jargon)
- Controls: `رازداری کی ترتیبات`, `منسلک آلات`, `آلہ ہٹائیں`, `اپنا ڈیٹا حاصل کریں`, `اکاؤنٹ مستقل ختم کریں`
- Deletion disclosure: `آپ کا اکاؤنٹ اور کلاؤڈ پر محفوظ تمام نوٹس مستقل طور پر ختم کر دیے جائیں گے۔ محفوظ بیک اپس سے مکمل اخراج میں 30 دن لگ سکتے ہیں۔ آف لائن آلات پر موجود مقامی ڈیٹا ان کے دوبارہ آن لائن ہونے یا دستی طور پر صاف کرنے تک برقرار رہ سکتا ہے۔ اس آلے پر موجود کتابیں محفوظ رہیں گی۔`

### 9.10 Given/When/Then Acceptance Scenarios
1. **Given** a signed-in user disables sync on Mobile, edits 2 notes offline, and later re-enables sync, **When** the device connects, **Then** both notes transition from `paused_by_privacy` to `pending`, push once with their original `change_id`s, and produce zero duplicates.
2. **Given** Device A revokes Device B via `POST /api/v1/account/devices/{deviceId}/revoke`, **When** Device B next calls `GET /api/v1/sync/pull`, **Then** the server returns `401 DEVICE_REVOKED`, Device B clears its session tokens, safely preserves unsynced local data and downloaded `books/`, and displays the plain Urdu notice.
3. **Given** a user completes In-App Account Deletion and a 7-day-old PostgreSQL backup is later restored in a DR drill, **When** the post-restore scrubber runs against the off-DB keyed HMAC `deleted_user_ids` ledger, **Then** the deleted user's rows are purged immediately and never resurrected.
4. **Given** an internal publisher sets `rights_status = 'restricted_hidden'` and `is_hidden = 1` and signs a new manifest, **When** clients refresh `catalog.db`, **Then** the book disappears from public catalog and search listings while existing user notes in `user_data_*.db` remain readable.
5. **Given** a user completes In-App Account Deletion on Device A while Device B is powered off/offline, **When** Device A finishes deletion, **Then** Device A wipes its own `user_data_{U}.db` and tokens immediately; and **When** Device B later reconnects and calls an authenticated API endpoint, **Then** the server returns `401 ACCOUNT_DELETED` (distinct from `401 DEVICE_REVOKED`), and Device B clears its credentials and performs local `user_data_{U}.db` cleanup while preserving downloaded `books/`.
6. **Given** a deleted account's PostgreSQL records (`users`, `devices`, `refresh_tokens`) have already been hard-deleted within the 24-hour SLA while the non-PII keyed HMAC tombstone is retained indefinitely, **When** a returning offline secondary device (Device B) sends an authenticated request using its prior session/token claims, **Then** the authentication middleware identifies the deleted account via the keyed HMAC tombstone (without retaining the raw `user_id` or treating an expired JWT as valid), returns `401 ACCOUNT_DELETED` instead of a generic invalid-session error, and Device B clears its credentials and local `user_data_{U}.db`.
7. **Given** a deleted account's PostgreSQL records (including `refresh_tokens`) were hard-deleted more than 30 days ago and Device B reconnects with an expired access JWT and its stored opaque refresh token, **When** Device B calls `POST /api/v1/auth/token/refresh`, **Then** the refresh endpoint matches the opaque refresh token against the indefinitely retained keyed HMAC refresh-tombstone store (with zero raw `user_id` stored and zero account resurrection), returns `401 ACCOUNT_DELETED` rather than a generic invalid-session error, and Device B clears its credentials and performs local `user_data_{U}.db` cleanup while preserving `books/`.
