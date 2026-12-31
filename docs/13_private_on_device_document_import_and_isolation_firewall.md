# Private On-Device Document Import & Public-Catalog Isolation Firewall (`MKB-91`)

**Status:** Specification Locked — **Not Yet Implemented or Verified** (`MKB-91` — `v5.0.1` P1-6, Sec. 3.2 Hard Firewall, Risk #1 Mitigation #3; Reconciled with `MKB-86`, `MKB-87`, `MKB-88`, `MKB-89`, and `MKB-90`)  
**Scope & Implementation Boundary:** Documentation and architectural specification only. **This documentation PR does NOT implement or establish the filesystem/database firewall, parser pipelines, or UI controls.** Zero application code, SQLite/PostgreSQL schema migrations, parser dependencies, or infrastructure modifications are introduced here. All isolation and zero-upload invariants defined below are **mandatory design requirements — unverified until application implementation and physical QA pass (`docs/10` §10)**.

---

## 1. Scope, Deliberate Anti-Roadmap Boundary & Platform Availability

### 1.1 Explicit Rejection of Direct-to-Public Crowdsourced Uploads
- **Permanently Rejected (`ADR-001` §6 / `v5.0.1` Anti-Roadmap):** Unmoderated direct-to-public crowdsourced `PDF`/`EPUB`/`DOC` publishing or user file uploads to shared Maktaba servers are **permanently rejected**. Public catalog additions occur **exclusively** through the offline editorial ingestion and jurisdictional/edition rights-clearance pipeline (`tools/maktaba-ingest`, `MKB-84`, `docs/02_corpus_ingestion_runbook.md`).
- **Authorized Alternative — Strictly Private On-Device Import (`P1-6`):** Once implemented and QA-verified, users may import their own legally owned local documents into a proposed device-local sandbox (`private_imports/` — proposed implementation target) to read and annotate inside the Maktaba reader with **`0` bytes uploaded** to any server, CDN, or shared catalog.

### 1.2 Platform & Per-Format Release Availability (Honest Architectural Boundary)
| Platform | Overall Availability | Per-Format Release Availability | Proposed Storage & Runtime Basis *(Not Yet Implemented)* |
| :--- | :---: | :--- | :--- |
| **Mobile (`apps/mobile` — Android API 24+–35 & iOS)** | **Limited** *(Planned `v1.1`, Account-Free & 100% Offline)* | **PDF:** Planned (`pdfrx` approved contract)<br>**TXT:** Planned (native local processing)<br>**EPUB:** **Blocked / Not Available** *(until parser passes §2.2 gate)* | Proposed app-private sandbox `private_imports/` + proposed local SQLite `private_imports/private_imports.db` (`005_private_imports.sql`); read-only OS file picker (Android SAF `ACTION_OPEN_DOCUMENT` / iOS `UIDocumentPickerViewController`). |
| **Desktop (`apps/desktop` — Tauri 2)** | **Limited** *(Planned `v1.1`, Account-Free & 100% Offline)* | **PDF:** Planned (`pdfjs-dist` approved contract)<br>**TXT:** Planned (native local processing)<br>**EPUB:** **Blocked / Not Available** *(until parser passes §2.2 gate)* | Proposed app-data sandbox `private_imports/` + proposed local SQLite `private_imports/private_imports.db` (`005_private_imports.sql`); Tauri native read-only file-open dialog (`tauri-plugin-dialog` / scoped `fs` copy). |
| **Web (`apps/web` — Next.js 15)** | **Not Supported** | **PDF / TXT / EPUB:** Not Supported | Consistent with `docs/07` §3 ("Web Explicit Non-Features: no local offline downloads, no local Tantivy indexing, no direct SQLite access, no Guest-mode persistent browser annotations"). Uploading private files to Next.js/Go servers would violate the `0 bytes uploaded` requirement. *(Any future ephemeral client-only browser File API viewer would require a separate specification and must still enforce `0 bytes uploaded`.)* |

> **No Premature EPUB Commitment:** Including EPUB in this specification defines the required validation, sanitization, and isolation contract **only** if a compliant parser is later approved. **EPUB import is explicitly `Blocked / Not Available` until a permissive parser passes the complete §2.2 Parser & Dependency Gate; if no acceptable parser passes, EPUB remains deferred.**

---

## 2. Per-Format Import Contracts (`PDF`, `TXT`, and Gated `EPUB`)

### 2.1 Format Capability & Release-Gate Matrix
| Format | Release Gate Status | Extensions / MIME | Validation & Magic-Byte Check | Metadata Extraction (Best-Effort, Untrusted) | Reader & Annotation Capabilities *(Once Implemented)* |
| :--- | :---: | :--- | :--- | :--- | :--- |
| **PDF** | **Planned (`v1.1`)** — Existing approved PDF parser contracts (`pdfrx` M / `pdfjs-dist` D) | `.pdf` (`application/pdf`) | Verify `%PDF-1.` / `%PDF-2.` header signature within first 1,024 bytes + structural open check via `pdfrx` (Mobile) / `pdfjs-dist` (Desktop); reject encrypted/password-locked PDFs unless user explicitly supplies a password in-session (never persisted to disk or logs), and reject truncated/corrupt cross-reference tables. | Title, author, page count, PDF outline/bookmarks (if present), sanitized & truncated (`<= 256` chars, strip control chars); fallback to sanitized filename stem. | Page-by-page PDF canvas (`pdfrx` RAM-capped at 150/300 DPI per `MKB-89` / `docs/08` §3.2; `pdfjs-dist` worker on Desktop), page jump, PDF outline TOC (if present), local-only page bookmarks, PDF `[0,1]` highlights, notes, and reading progress stored in proposed `private_imports/private_imports.db`. **No** `AMD-02` badge, **no** public `حوالہ` catalog provenance claim, **no** Harakat toggle. |
| **TXT** | **Planned (`v1.1`)** — Native local processing | `.txt` (`text/plain`) | Verify non-binary content (reject NUL-heavy / executable / archive magic bytes such as `MZ`, `\x7fELF`, `PK\x03\x04`, `%PDF-`), detect UTF-8 / UTF-16LE / UTF-16BE BOM or validate UTF-8 decoding with bounded replacement handling; enforce max file-size cap (§4.3). | Sanitized filename stem as title, byte size, detected encoding, estimated chunk count. | Streamed deterministic chunking (`<= 500` words/chunk at safe paragraph/sentence/whitespace boundaries preserving grapheme clusters, combining marks, and `ZWNJ`/`ZWJ` per `MKB-89`), 4 themes, direct-bundled fonts, BiDi isolation, Harakat toggle, in-document search, and local-only bookmarks/notes/highlights/progress in proposed `private_imports/private_imports.db`. |
| **EPUB** | **Blocked / Not Available** *(Deferred unless §2.2 parser gate passes)* | `.epub` (`application/epub+zip`) | Verify ZIP local file header (`50 4B 03 04`), uncompressed `mimetype` entry (`application/epub+zip`), valid `META-INF/container.xml`, and OPF package manifest; enforce ZIP-bomb, entry-count, and `../` path-traversal checks (§4.3); reject DRM-encrypted EPUBs (`META-INF/encryption.xml` with unsupported DRM / `rights.xml`) cleanly. | OPF Dublin Core `dc:title`, `dc:creator`, `dc:language`, TOC (`nav.xhtml` / `toc.ncx`), chapter spine order; sanitized & truncated (`<= 256` chars); fallback to sanitized filename stem. | Sanitized XHTML-to-text/structured-block rendering through the `MKB-89` virtualized pagination engine (`<= 500` words/chunk, BiDi `FSI`/`PDI` isolation, 4 themes, direct-bundled fonts, non-destructive Harakat toggle), chapter TOC jump, in-document search, and local-only bookmarks/notes/highlights/progress in proposed `private_imports/private_imports.db`. **Zero** script execution, **zero** remote resource fetches. **Must remain disabled/hidden in UI until §2.2 passes.** |

### 2.2 Mandatory EPUB Parser & Dependency Gate (Release Blocker for EPUB)
`docs/PACKAGE_MATRIX_AND_LICENSE_AUDIT.md` currently approves `pdfrx` (Mobile PDF) and `pdfjs-dist` (Desktop/Web PDF), with **no approved client-side EPUB parser**. Before EPUB import may be implemented, exposed in the file picker, or marketed as supported, any candidate EPUB parser MUST pass **all six** acceptance criteria below and be recorded in `docs/PACKAGE_MATRIX_AND_LICENSE_AUDIT.md`:
1. **Permissive License & Complete Transitive Dependency Audit:** Direct package and **every transitive dependency** must carry an approved permissive license (`MIT`, `Apache-2.0`, `BSD-2-Clause`, `BSD-3-Clause`, `ISC`, or `Zlib`), verified across full lockfiles (`pubspec.lock`, `Cargo.lock`, `package-lock.json`).
2. **Zero GPL/AGPL Dependencies:** Zero direct or transitive `GPL`, `AGPL`, or copyleft-incompatible dependencies.
3. **Zero Unapproved Telemetry:** Static and runtime audit confirming zero analytics, crash-reporting, remote font/CDN fetches, or phone-home network calls.
4. **Security Maintenance & Vulnerability Review:** Active upstream maintenance, clean CVE/security-advisory review, and documented safe XML/ZIP parsing behavior (no XXE/entity-expansion vulnerabilities).
5. **Memory & Resource-Exhaustion Protections:** Supports streaming extraction with enforceable limits for ZIP-bomb decompression ratio (`<= 100:1`), max entry count (`<= 5,000`), max uncompressed size (`<= 300 MB`), `../` path-traversal rejection, and XHTML active-content/external-URL stripping (§4.3).
6. **Provisional Binary-Size Budget Compliance:** Measured `bundletool` `arm64-v8a` APK/AAB delta stays within the **`< 30 MB` provisional mobile binary-size budget** (`MKB-87` / `ADR-001` §5).

- **Fail-Closed Deferral Rule:** **If no candidate EPUB parser satisfies all six criteria, EPUB import remains deferred (`Blocked / Not Available`)** and `.epub` (`application/epub+zip`) MUST be omitted from the runtime file-picker MIME filters and UI copy while `PDF` and `TXT` proceed independently.

### 2.3 End-to-End Import, Cancellation & Error-Handling Workflow *(Target Implementation Contract)*
1. **File Selection (Minimum Permissions):**
   - **Android (`API 24+`–`35`):** Invoke `Intent.ACTION_OPEN_DOCUMENT` (`CATEGORY_OPENABLE`) with explicit MIME filter for enabled formats only (`application/pdf`, `text/plain`; add `application/epub+zip` **only** if §2.2 passes) and read-only stream access via `ContentResolver.openInputStream(uri)`. Request **zero** `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, or `MANAGE_EXTERNAL_STORAGE` permissions and **never** request broad directory tree grants (`ACTION_OPEN_DOCUMENT_TREE`).
   - **iOS:** Invoke `UIDocumentPickerViewController` (`asCopy: true` or security-scoped read-only copy into app-private staging).
   - **Desktop (Tauri 2):** Invoke native read-only file-open dialog filtered to enabled formats only (`.pdf`, `.txt`; `.epub` only if §2.2 passes).
2. **Staged Copy & Disk-Space Pre-Check:**
   - Pre-check available app-private storage (`>= 2.5 × source_file_size + 50 MB` safety buffer) before copying; abort cleanly if disk space is insufficient.
   - Stream the source file into proposed `private_imports/staging/{import_uuid}/source.part` while computing local `sha256` (used solely for local duplicate detection and integrity; never transmitted) and enforcing the hard byte-size limit during streaming (never buffer entire files into RAM).
3. **Validation & Metadata Extraction (Off-UI-Thread):**
   - Run magic-byte verification, format-specific structural validation, resource-limit checks (§4.3), and sanitized metadata extraction in a background worker/isolate (`Isolate` on Flutter; Rust/Web Worker on Tauri).
   - Check proposed `private_imports/private_imports.db` for an existing active document with the same `sha256`: if found, prompt the user in plain Urdu to **Open Existing (`موجودہ دستاویز کھولیں`)** or **Import as Separate Copy (`نئی کاپی شامل کریں`)** without silently overwriting anything.
4. **Atomic Commit to Proposed `private_imports/`:**
   - Assign a fresh UUIDv7 `doc_id` (namespace-prefixed `priv_{uuid}` so it can never collide with public catalog `book_id`s).
   - Move validated file atomically via same-filesystem rename from `private_imports/staging/{import_uuid}/source.part` → `private_imports/files/{doc_id}.{ext}`.
   - Commit the metadata row in proposed `private_imports/private_imports.db` (`BEGIN IMMEDIATE` transaction), then delete `private_imports/staging/{import_uuid}/`.
5. **Cancellation & Error Handling:**
   - **Picker Cancelled (`RESULT_CANCELED`):** Return immediately to `IDLE` with zero filesystem or database writes.
   - **Mid-Import Cancel (`منسوخ کریں`) or Validation Failure:** Abort stream/worker immediately, delete `private_imports/staging/{import_uuid}/` completely, write zero rows to `private_imports.db`, leave all existing private documents and public catalog books untouched, and display a plain-Urdu error reason (corrupt file, DRM/encrypted, oversized, unsupported format, or insufficient disk space).
   - **Crash Recovery:** On app startup, sweep and delete any orphaned directories under `private_imports/staging/` and reconcile any uncommitted `private_imports/files/{doc_id}.*` lacking a `private_imports.db` row.

---

## 3. Public-Catalog Isolation Firewall (Mandatory Requirements — Unverified Until Implementation & QA)

> **Implementation & Verification Status:** The six-surface isolation firewall below defines **mandatory architectural requirements**. This documentation PR does **not** implement or establish the firewall; zero-upload, zero-sync, and zero-public-indexing remain **Unverified** until application code is implemented and passes the physical QA evidence gate in §3.2 and `docs/10` §10.

### 3.1 Six-Surface Isolation Requirements
Privately imported documents MUST NEVER cross into public distribution, public indexing, cloud sync, or telemetry pipelines unless an explicitly approved future feature specification authorizes and audits a new boundary.

| Boundary Surface | Mandatory Hard Isolation Requirement | Proposed Enforcement Design *(Not Yet Implemented)* |
| :--- | :--- | :--- |
| **1. Public Catalog DB & Signed Manifests** | Private documents MUST NEVER be written to `catalog.db` (`001_catalog.sql`), `books/{book_id}/{edition_id}/v{ver}/`, `device/local_downloads.db` (`003_local_downloads.sql`), `restore_sessions`, or any Ed25519 manifest. | Proposed physical directory separation (`private_imports/` vs. `books/` and `device/`) + proposed separate SQLite DB (`private_imports/private_imports.db`) + `priv_` namespace prefix rejected by catalog/download queries. |
| **2. Public Search Indexes & Tantivy** | Private document text/metadata MUST NEVER be inserted into the local public catalog Tantivy index (`crates/tantivy-index` catalog index dir), saved public `search_scopes`, or server-side Web Tantivy (`GET /api/v1/search`). | Public global search (`تلاش`) must query only the signed catalog Tantivy index. In-document search inside an open private `TXT` *(or future audited `EPUB`)* must run strictly within the isolated private document view (or a future physically separate `private_imports/private_index/` never merged with catalog search). |
| **3. Public APIs & Catalog Endpoints** | Zero endpoints in `docs/openapi.yaml` or Go `services/api` may accept private document binaries, private titles, or `priv_*` IDs. Public deep links (`/b/{book_id}/v/{vol}/p/{page}`) MUST be disabled for private imports. | Client must disable `ربط شیئر کریں` (Share Deep Link) and `الماری میں شامل کریں` (Cloud Shelf) on all private documents; `priv_*` IDs must be rejected if ever passed to catalog/sync API builders. |
| **4. CDN / Static Distribution** | Private files MUST NEVER touch `micro-1`, Cloudflare R2, or any future static CDN or editorial ingestion queue (`tools/maktaba-ingest`). | Client apps must contain zero upload code paths for private documents; `0` bytes transmitted off-device must be proven via §3.2 network instrumentation. |
| **5. Optional Account & Sync Metadata** | Private document metadata, file hashes, and private-document annotations (bookmarks, notes, highlights, reading progress) MUST NEVER enter `users/user_data_*.db` (`004_user_data.sql`), `user_library_items` (Cloud Shelf), `sync_outbox`, `guest_migration_journal`, `POST /api/v1/sync/push`, or Cloud PostgreSQL 16. | Storing all private-document metadata and annotations in proposed physically separate `private_imports/private_imports.db` (`005_private_imports.sql`) avoids coupling with `004_user_data.sql` sync tables, `Gate 1` guest migration, and `P2-6` cloud sync once implemented and verified. |
| **6. Analytics, Telemetry & Diagnostic Logs** | Private filenames, extracted titles/authors, file paths, `sha256` hashes, text excerpts, and private annotation contents MUST NEVER appear in analytics, crash reports, telemetry payloads, HTTP headers, or unredacted diagnostic logs. | Reconciled with `MKB-86` 4-surface privacy audit (`docs/03` §8.2): any local error/diagnostic log emitted during import failure may record only a generic error code (e.g., `IMPORT_ERR_INVALID_MAGIC`, `IMPORT_ERR_SIZE_LIMIT`), never filename, path, or content. |

### 3.2 Mandatory Zero-Upload & Isolation Verification Evidence Gate *(Unverified Until Physical QA)*
Before Private On-Device Document Import may ship to users, QA MUST produce and archive passing evidence artifacts across **all five** inspection surfaces on physical Android (`API 24+` and `API 33+`) and Desktop builds:
1. **Network Instrumentation Evidence:** Controlled proxy/packet capture (e.g., `mitmproxy` / Wireshark / Android Studio Network Profiler) plus Airplane Mode runs across full import → open → scroll/read → in-document search → bookmark/note/highlight → delete flows, including adversarial fixtures containing external `http://`/`https://` image/CSS/font URLs and PDF `/URI` actions, demonstrating **`0` outbound bytes** and zero DNS/TLS requests triggered by private documents.
2. **Database Inspection Evidence:** Before/after SQLite inspection (`SELECT COUNT(*)` and `priv_%` pattern scans) on `catalog.db`, `device/local_downloads.db`, and `users/user_data_*.db` proving **`0` rows inserted or mutated** by private import, annotation, or deletion flows, while confirming expected rows exist solely in `private_imports/private_imports.db`.
3. **Tantivy Isolation Evidence:** Embed unique high-entropy canary tokens inside imported private documents; verify global public search (`تلاش`) returns **`0` hits** for every canary token and verify catalog Tantivy index directory modification timestamps/segment hashes remain unchanged across private import and delete cycles.
4. **Sync-Outbox Inspection Evidence:** Inspect `users/user_data_*.db` (`sync_outbox`, `user_library_items`, `guest_migration_journal`) and captured sync push request bodies (when signed-in test mode is active) confirming **`0` outbox entries or cloud payloads** reference any `priv_*` ID, private file hash, or private annotation.
5. **Diagnostic-Log Inspection Evidence:** Capture full Android `logcat`, Desktop stdout/stderr/Tauri logs, and simulated error/crash logs across both successful imports and rejected/malformed fixtures; run automated substring scans proving **`0` occurrences** of test filenames, source URIs/paths, extracted titles/authors, `sha256` hashes, or private text/note excerpts (only generic error codes permitted).

---

## 4. On-Device Privacy & Security

### 4.1 Proposed Local-Only Storage Boundaries & Honest Encryption Disclosure
- **Proposed Directory Layout *(Implementation Target — Not Yet Created)*:** Once implemented, all private import artifacts must reside exclusively inside app-private storage:
  - `private_imports/files/{doc_id}.{ext}` *(proposed)* — validated imported document copy (read-only after atomic commit).
  - `private_imports/private_imports.db` *(proposed; DDL deferred to implementation-phase `005_private_imports.sql`)* — dedicated local SQLite (`WAL`, `PRAGMA foreign_keys = ON`) holding `private_documents`, `private_bookmarks`, `private_notes`, `private_highlights`, and `private_reading_progress`.
  - `private_imports/cache/{doc_id}/` *(proposed)* — disposable render thumbnails, sanitized extracted text chunks, or layout metrics.
  - `private_imports/staging/{import_uuid}/` *(proposed)* — ephemeral import workspace, always deleted on commit, cancel, error, or startup sweep.
- **No Fabricated Encryption Claims (`MKB-90` Alignment):** Consistent with `docs/12_local_backup_restore_and_data_reset.md` §2.3, files in proposed `private_imports/` will rely on **OS app-private sandbox permissions** and **OS-level file-based / full-disk encryption (FBE/FDE)**—not app-level SQLCipher or custom at-rest encryption. This specification does **not** claim app-level encryption at rest.

### 4.2 Minimum Necessary File Permissions
- Android MUST use SAF `ACTION_OPEN_DOCUMENT` (`openInputStream`) only at explicit user import time — zero `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, or `MANAGE_EXTERNAL_STORAGE`, and zero `takePersistableUriPermission` retention (because the app copies the file into `private_imports/files/` and immediately releases the external URI handle).
- Desktop MUST use the OS file-open dialog via Tauri without requesting persistent broad home-directory access.

### 4.3 Untrusted Document Validation, Resource-Exhaustion Protections & Honest Parser Isolation Limits
Because user-supplied `PDF`, `TXT`, and (if later approved) `EPUB` files are **untrusted input**, the target import pipeline MUST enforce fail-closed validation and resource caps:
- **Hard Resource Caps (Proposed Engineering Limits — Tuneable During Implementation QA):**
  - **Max Source File Size:** `250 MB` for `.pdf`, `100 MB` for `.epub` *(if approved)*, `50 MB` for `.txt` (reject cleanly before full copy if exceeded).
  - **EPUB ZIP-Bomb & Archive Protections *(Required Before §2.2 Approval)*:** Reject archives with `> 5,000` ZIP entries, total uncompressed size `> 300 MB`, single-entry decompression ratio `> 100:1`, nested ZIP bombs, symlinks, absolute paths (`/etc/...`), or path traversal (`../` or `..\`).
  - **PDF & Text Complexity Bounds:** Enforce per-page render timeout, RAM-aware DPI cap (`150 DPI` on `<= 3 GB RAM`, `300 DPI` on `> 3 GB RAM` with `150 DPI` fallback on 4 GB `Tier A1` per `MKB-89`), and `<= 500` words/chunk virtualized text pagination.
- **Active Content & Network Stripping:**
  - **EPUB XHTML Sanitization *(Required Before §2.2 Approval)*:** Strictly strip `<script>`, `<iframe>`, `<object>`, `<embed>`, `<form>`, `<audio>`/`<video>` remote sources, inline `on*` event handlers, `javascript:` URLs, and **all** external `http://`/`https://` stylesheet, font, and image fetches (`0` network requests triggered by opening a private document).
  - **PDF Active Content Suppression:** Disable automatic execution of PDF `/JavaScript`, `/JS`, `/OpenAction`, `/AA`, `/Launch`, and auto-fetched remote `/URI` resources; require explicit user confirmation before opening any external hyperlink.
- **Honest Parser Isolation Limitation (No Unsupported Security Claims):**
  - Parsing and rendering must run off the UI thread (Flutter background `Isolate` / Tauri Rust thread or `pdfjs-dist` Web Worker) to protect responsiveness and enforce timeouts.
  - **Explicit Security Boundary:** On Mobile, `pdfrx` invokes native PDFium **in-process** within the app sandbox, and in-process Dart/Rust parsers share the application address space. This architecture **does NOT provide OS-kernel out-of-process parser sandboxing** (e.g., Android `isolatedProcess` / `seccomp` helper processes) against native memory-corruption exploits in third-party parser libraries. True out-of-process parser isolation is a future security hardening item and MUST NOT be claimed in `v1.0`/`v1.1` user or store documentation.

### 4.4 Metadata, Temporary Files, Deletion & Cache Cleanup
- **Metadata Hygiene:** Strip/ignore EXIF or extraneous XML metadata not needed for title/author/TOC display; never log extracted metadata.
- **Per-Document Deletion (`آلے سے ہٹائیں`):** Deleting a private document must atomically remove its proposed `private_imports.db` metadata and private annotations (`ON DELETE CASCADE`), delete `private_imports/files/{doc_id}.{ext}`, and delete `private_imports/cache/{doc_id}/`, then verify reclaimed storage. Deleting a private document **never** affects public catalog `books/`, `catalog.db`, or `user_data_*.db`.
- **Cache Cleanup:** Disposable `private_imports/cache/` and orphaned `private_imports/staging/` are cleared by Local Reset Control 3 (`تلاش کا اشاریہ اور عارضی کیش صاف کریں`) without deleting imported files in `private_imports/files/`.

---

## 5. Architecture & UX Reconciliation (`MKB-88`, `MKB-90`, Navigation & Schemas)

### 5.1 Reconciliation with `MKB-88` (Offline-First / Account-Free)
- Private on-device import is designed to work **100% offline in Guest Mode** with zero account, zero login prompt, and zero dependency on `Gate 1` or `P2-6` E2EE cloud sync.

### 5.2 Reconciliation with `MKB-90` (SAF Backup/Restore & Local Data Reset)
- **SAF Backup/Restore (`ACT-24A`, `docs/12`):** `v1.0` SAF backups (`JSON`, `Markdown`, `SQLite`) export and restore `user_data_*.db` (public catalog annotations only). Proposed `private_imports/files/` and `private_imports/private_imports.db` are **excluded** from `user_data_*.db` backups so backup files remain compact and never accidentally mix private files into catalog-annotation snapshots. Restoring a `user_data_*.db` backup **never** deletes or modifies `private_imports/`.
- **Local Data Reset Controls (`ACT-24B`, `docs/12` §4):**
  - **Control 1 (User-Created Data):** Clears `user_data_*.db` only; preserves `private_imports/`.
  - **Control 2 (Downloaded Books & Offline Content):** Clears signed catalog `books/` and `local_downloads.db` only; preserves `private_imports/`.
  - **Control 3 (Search Indexes & Disposable Caches):** Clears catalog Tantivy index, download `staging/`, AND disposable `private_imports/cache/` + `private_imports/staging/` (preserving `private_imports/files/` and `private_imports/private_imports.db`).
  - **Control 4 (Application Preferences & Settings):** Resets UI preferences only; preserves `private_imports/`.
  - **Dedicated Private-Imports Reset Control (`ذاتی درآمد شدہ دستاویزات صاف کریں` — `ACT-32` / Settings → Storage):** When private imports are implemented, Settings → Storage must present a dedicated, clearly labelled destructive control (2-step confirmation showing document count and reclaimed MB/GB) that clears `private_imports/files/`, `private_imports/cache/`, `private_imports/staging/`, and `private_imports/private_imports.db` while explicitly preserving public catalog `books/`, `user_data_*.db`, exported SAF backups, and remote cloud copies.

### 5.3 Visual Distinction & Navigation Reconciliation (`docs/07`)
- **Mobile (`apps/mobile`):** Dedicated `ذاتی دستاویزات` (Private Documents) sub-tab/chip inside Tab 1 (`کتب خانہ`) with an explicit `+ دستاویز درآمد کریں` (`Import Document`) button; never mixed into `تمام کتابیں` (All Public Catalog Books) or `میری الماری` (Cloud Shelf).
- **Desktop (`apps/desktop`):** `فائل → ذاتی دستاویز درآمد کریں` (`Import Private Document`) + dedicated `ذاتی دستاویزات` section in the Library sidebar, opening in a clearly badged `dockview-react` Reader tab.
- **Web (`apps/web`):** `Not Supported` — zero import buttons, routes, or file-upload forms.
- **Visual Distinction Guardrails (Reader & Cards):** Every private document card and Reader header MUST display the neutral local-only badge **`ذاتی دستاویز — صرف اس آلے پر`** (*Private Document — On This Device Only*), MUST **omit** all public `AMD-02` badges (`موافق للمطبوع` / `ترقيم رقمي`), MUST **hide** Cloud Shelf (`الماری میں شامل کریں`) and public Deep Link (`ربط شیئر کریں`), and MUST **not** emit public catalog `حوالہ` provenance strings.

### 5.4 SQLite Schema Separation Contract (Proposed Targets — No `.sql` Changes in This PR)
- **`schemas/sqlite/003_local_downloads.sql` (Existing, Unchanged):** Remains strictly for signed public catalog downloads (`local_downloads`, `restore_sessions`, `restore_session_items`). Private imports MUST NEVER insert rows into `local_downloads`.
- **`schemas/sqlite/004_user_data.sql` (Existing, Unchanged):** Remains strictly for public-catalog user annotations and optional sync (`sync_outbox`, `user_library_items`, `guest_migration_journal`). Private-document annotations MUST NOT enter `004_user_data.sql` tables to prevent any `sync_outbox` or `Gate 1` guest-migration leakage.
- **Proposed Implementation-Phase Schema Target (`005_private_imports.sql` → `private_imports/private_imports.db`):** Not yet created. Implementation of `F-128` will introduce a dedicated local-only schema file (`schemas/sqlite/005_private_imports.sql` — proposed target) defining `private_documents`, `private_bookmarks`, `private_notes`, `private_highlights`, and `private_reading_progress` (all keyed by `doc_id` with `ON DELETE CASCADE` and zero sync columns).

---

## 6. State Machine, Plain-Urdu UI Copy & Verification Scenarios

### 6.1 Private Import State Machine
- **States:** `IDLE` → `PICKING_FILE (READ_ONLY)` → `CHECKING_DISK_AND_STAGING` → `VALIDATING_AND_EXTRACTING` → `DUPLICATE_PROMPT (optional)` → `COMMITTING_ATOMICALLY` → `IMPORT_COMPLETED`
- **Failure / Cancel Transitions:**
  - `PICKING_FILE` → (`user cancels`) → `IDLE` (zero writes).
  - `CHECKING_DISK_AND_STAGING` / `VALIDATING_AND_EXTRACTING` → (`user taps منسوخ کریں` OR `invalid magic / corrupt / DRM / zip-bomb / size limit / low disk`) → `CLEANING_STAGING` → `IMPORT_CANCELLED` / `IMPORT_REJECTED` (zero partial files, zero DB rows).

### 6.2 Plain-Urdu UI Copy (Zero Jargon — `docs/00`)
- Section / Badge: `ذاتی دستاویزات`, `ذاتی دستاویز — صرف اس آلے پر`
- Import Action: `دستاویز درآمد کریں`
- Privacy Notice (Import Sheet): `یہ دستاویز صرف آپ کے اس آلے پر محفوظ رہے گی؛ اسے کبھی انٹرنیٹ یا عوامی کتب خانے میں اپ لوڈ نہیں کیا جاتا۔`
- Corrupt / Unsupported / DRM Rejection: `یہ فائل کھولی یا درآمد نہیں کی جا سکی (ممکن ہے فائل خراب ہو، پاس ورڈ/تحفظ سے بند ہو یا غیر موزوں فارمیٹ میں ہو)۔`
- Size Limit Rejection: `یہ فائل مقررہ حد سے زیادہ بڑی ہے، اس لیے درآمد نہیں کی جا سکی۔`
- Delete Confirmation: `کیا آپ یہ ذاتی دستاویز اور اس کے تمام نوٹس اس آلے سے ہٹانا چاہتے ہیں؟ اصل فائل جو آپ کے آلے کے دوسرے فولڈر میں ہے محفوظ رہے گی۔`

### 6.3 Given/When/Then Verification Scenarios *(Unverified — Required in Physical QA)*
1. **Given** an offline Guest Mode user on Android (`API 24+`–`35`) in Airplane Mode with zero runtime storage permissions granted, **When** they tap `دستاویز درآمد کریں` and select a valid local `.pdf` or `.txt` via `ACTION_OPEN_DOCUMENT`, **Then** the file is staged, validated, committed to `private_imports/files/{doc_id}.{ext}`, indexed only in `private_imports/private_imports.db`, opened with the `ذاتی دستاویز — صرف اس آلے پر` badge (no `AMD-02` badge, no Cloud Shelf, no public Deep Link), with `0` bytes transmitted off-device and zero storage permission prompts.
2. **Given** a user selects a malformed `.pdf` (renamed `.zip`/random bytes), an oversized file exceeding the format cap, or *(once EPUB passes §2.2)* a path-traversal, zip-bomb, or DRM-locked `.epub`, **When** staged validation runs, **Then** import fails closed, `private_imports/staging/{import_uuid}/` is deleted completely, zero rows are written to `private_imports.db`, and a plain-Urdu rejection notice is shown without logging the filename, path, or content.
3. **Given** a user imports a private document and adds bookmarks, highlights, and notes, **When** QA runs §3.2 network instrumentation, database inspection (`catalog.db` / `local_downloads.db` / `user_data_*.db`), Tantivy canary-token search, `sync_outbox` inspection, diagnostic-log scan, and `v1.0` SAF backup (`ACT-24A`), **Then** `0` bytes are transmitted, `0` private rows/tokens/logs leak across any surface, and `user_data_*.db` backups exclude `private_imports/`.
4. **Given** a user runs Local Data Reset Control 2 (`ڈاؤن لوڈ شدہ کتابیں صاف کریں`) or Control 1 (`ذاتی نوٹس اور محفوظات صاف کریں`), **When** reset completes, **Then** `private_imports/files/` and `private_imports/private_imports.db` remain 100% intact; when the user deletes a single private document or confirms the dedicated Private Imports Reset Control, its file, cache, and `private_imports.db` rows are removed cleanly while public `books/` and `user_data_*.db` stay intact.

---

## 7. Outstanding Implementation Gates & Reconciled Contradictions
1. **EPUB Parser & Dependency Gate (`Blocked / Not Available`):** `docs/PACKAGE_MATRIX_AND_LICENSE_AUDIT.md` currently approves `pdfrx` (Mobile PDF) and `pdfjs-dist` (Desktop/Web PDF), with **no** approved client-side EPUB parser. EPUB remains **Blocked / Not Available** until a candidate parser passes all six §2.2 criteria (permissive license + full transitive audit, zero GPL/AGPL, zero telemetry, security/CVE review, ZIP-bomb/memory protections, and `< 30 MB` provisional `arm64-v8a` budget compliance). If none passes, EPUB stays deferred.
2. **Proposed Firewall & Schema Implementation (`005_private_imports.sql`, `private_imports/`, `private_imports.db`):** This documentation PR does **not** implement or establish the filesystem/database firewall. Creating `schemas/sqlite/005_private_imports.sql` and wiring the isolated `private_imports/` storage/reader pipeline are tracked as implementation-phase work while `003_local_downloads.sql` and `004_user_data.sql` remain untouched.
3. **Zero-Upload & Six-Surface Verification Gate (Unverified):** Zero-upload, zero-sync, zero-public-indexing, and zero-log-leakage are mandatory design requirements that remain **Unverified** until application implementation passes all five §3.2 / `docs/10` §10 physical QA evidence checks.
4. **Web Platform Reconciliation:** Because `docs/07` §3 prohibits client SQLite and persistent local storage on Web (`apps/web`), private on-device import is explicitly scoped to Mobile and Desktop (`Not Supported` on Web) rather than introducing server-side uploads that would violate the `0 bytes uploaded` requirement.
5. **In-Process Parser Isolation Honesty:** Mobile `pdfrx` (PDFium) runs in-process; out-of-process OS-kernel parser sandboxing is not present in the current architecture and is explicitly marked as a future hardening milestone rather than claimed as an existing guarantee.
