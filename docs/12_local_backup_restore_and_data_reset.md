# Account-Free Local Backup/Restore & Local Data Reset Specification (`MKB-90`)

- **Status:** Locked Specification (`v1.0` — Offline & Guest-Accessible)
- **Date:** 2026-12-31
- **Ticket:** `MKB-90` (`F-120A`, `F-120B` | `ACT-24A`, `ACT-24B` | PRD Feature `11A`)
- **Architecture & Privacy Alignment:** Preserves `ADR-001`, `MKB-88` (account-free offline-first default; PostgreSQL 16 plaintext cloud sync remains disabled until `P2-6` client-side E2EE verification), `MKB-86` (honest privacy & data-deletion boundaries), and `docs/03_deployment_and_ops_runbook.md` §7 (atomic SQLite migration & `.bak` rollback policy).

---

## 1. Local Backup — Android Storage Access Framework (SAF) & Cross-Platform Parity

Local backup and restore operate **100% offline and account-free** in Guest Mode (`users/user_data_guest.db`) as well as signed-in local mode (`users/user_data_{user_id}.db`), with **zero mandatory cloud storage** and **zero blocking login walls**.

### 1.1 Entry Points
- **Mobile (`apps/mobile`):** `ترتیبات` (Tab 4) → `اسٹوریج اور بیک اپ` → `مقامی بیک اپ بنائیں` (Create Local Backup), `بیک اپ بحال کریں` (Restore Backup), `مقامی ڈیٹا صاف کریں` (Local Data Reset Controls).
- **Desktop (`apps/desktop`):** `فائل` (File) → `مقامی بیک اپ بنائیں` / `بیک اپ بحال کریں` / `مقامی ڈیٹا صاف کریں` (also accessible under Settings).
- **Web (`apps/web`):** Not applicable for native SQLite/SAF local backup (Web holds no client SQLite database; signed-in server data export remains under `ACT-24` / `F-120`).

### 1.2 Android SAF Contract & Minimal Permissions (Verified `2026-12-31`)
- **Zero Runtime Storage Permissions on Launch:** The Android app MUST NOT request `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, or `MANAGE_EXTERNAL_STORAGE` for backup or restore. All shared-storage access is mediated by Android's Storage Access Framework (SAF), granting scoped per-URI access strictly at user selection time.
- **SAF Intents:**
  - **Backup Creation (Default `v1.0` Flow):** `Intent.ACTION_CREATE_DOCUMENT` with `Intent.CATEGORY_OPENABLE`, format MIME type (`application/json`, `text/markdown`, or `application/x-sqlite3` / `application/octet-stream`), and `Intent.EXTRA_TITLE` prefilled with a unique timestamped default filename. **`Intent.ACTION_CREATE_DOCUMENT` CANNOT overwrite existing files**; if a file with the same display name already exists in the chosen location, Android / the document provider creates a separate new document and may automatically append a numeric suffix (e.g., `maktaba-backup-20261231-045600 (1).json`).
  - **Backup Restore Selection (Read-Only Access):** `Intent.ACTION_OPEN_DOCUMENT` with `Intent.CATEGORY_OPENABLE` and format MIME filters. Restore MUST use read-only access (`ContentResolver.openInputStream(uri)`), never request write permissions for restore, and never mutate the source backup URI. (Users may select `.json` or `.db`; `.md` files are recognized and rejected cleanly for relational restore with a plain-Urdu explanation.)
  - **Optional Directory Access:** `Intent.ACTION_OPEN_DOCUMENT_TREE` (API 21+) is NOT required for standard single-file backup/restore; if ever added for batch exports, it MUST respect Android 11+ (API 30+) restricted-directory rules (no root `Downloads/` or `Android/data` access).
- **User-Selected Document Providers & Local Destinations:** Any OS-registered `DocumentsProvider` chosen by the user is supported transparently (device local Downloads/Documents, removable SD card / USB OTG, or user-configured third-party providers such as Nextcloud, Syncthing, or Google Drive). The app **never** requires, bundles, or defaults to any cloud storage SDK.
- **Cross-Platform Parity:** iOS uses the native Files document picker (`UIDocumentPickerViewController` / Share Sheet); Desktop uses Tauri's native OS Save/Open file dialogs.

### 1.3 Safe `v1.0` Backup Behavior: File Naming, Overwrite Limits, Provider Capabilities & Cancellation
- **Prefer Unique Timestamped Backup Files (Default `v1.0` Behavior):** Every backup defaults to a unique timestamped filename `maktaba-backup-YYYYMMDD-HHMMSS.{json|md|db}` (e.g., `maktaba-backup-20261231-045600.json`) created via `ACTION_CREATE_DOCUMENT`. The user may edit the filename inside the system picker. Because `ACTION_CREATE_DOCUMENT` cannot overwrite existing files, prior backups remain preserved and same-name collisions may receive an OS/provider-generated suffix.
- **Never Silently Overwrite an Existing Backup:** The app MUST never silently overwrite any existing user file.
- **Optional Existing-Document Replacement (Provider-Capability-Dependent — No Atomicity Promise):**
  - Updating or replacing an existing SAF document (e.g., a file explicitly chosen via `ACTION_OPEN_DOCUMENT` in an optional replace flow) is **optional, provider-capability-dependent, and never guaranteed**.
  - **Check `FLAG_SUPPORTS_WRITE` Immediately Before Writing:** Before opening an output stream on any existing document URI, the app MUST query `DocumentsContract.Document.COLUMN_FLAGS` and verify `DocumentsContract.Document.FLAG_SUPPORTS_WRITE` immediately before writing.
  - **Do NOT Treat `FLAG_SUPPORTS_WRITE` as an Overwrite or Atomicity Guarantee:** `FLAG_SUPPORTS_WRITE` indicates only that the provider advertised write capability at query time; it does **not** guarantee write success, uniform `"wt"` truncation semantics, or atomic replacement across arbitrary `DocumentsProvider` implementations. The app and its documentation MUST **not** promise atomic replacement across arbitrary `DocumentsProvider`s (a mid-write `IOException`, `SecurityException`, disconnected USB/OTG storage, or cloud provider sync failure during an in-place write can leave the target document truncated or partially written).
  - If `FLAG_SUPPORTS_WRITE` is absent (or write access is refused), the app MUST NOT attempt an in-place write; it MUST preserve the existing document untouched and guide the user to create a new unique timestamped backup via `ACTION_CREATE_DOCUMENT`.
- **Safe Behavior When Provider Rename/Delete Capabilities Are Unavailable:**
  - Arbitrary `DocumentsProvider`s may omit `DocumentsContract.Document.FLAG_SUPPORTS_RENAME` and/or `DocumentsContract.Document.FLAG_SUPPORTS_DELETE`. The app MUST NOT rely on cross-provider temp-file-and-rename patterns on SAF destinations.
  - **Staged Local Generation First:** The app MUST generate and validate the complete backup file inside an app-private temporary directory (`staging/backup_{uuid}/`) before opening the SAF output stream, minimizing the window of incomplete remote writes.
  - **Write Failure Cleanup:** If writing to a newly created SAF document fails mid-stream (e.g., full storage, disconnected USB/OTG, or provider I/O error), the app MUST close streams safely, delete `staging/backup_{uuid}/`, leave live `user_data_*.db` untouched, and attempt best-effort cleanup via `DocumentsContract.deleteDocument()` **only** when `FLAG_SUPPORTS_DELETE` is set on that URI. If `FLAG_SUPPORTS_DELETE` is unavailable or deletion fails, the app MUST NOT crash or claim atomic cleanup—it informs the user in plain Urdu that the backup did not complete and that a partial file may remain at the destination for manual removal.
- **Cancellation Safety:** If the user cancels the OS picker (`RESULT_CANCELED`) or cancels mid-export, the app aborts cleanly, deletes temporary staging files in `staging/backup_{uuid}/`, leaves live `user_data_*.db` untouched, and displays a neutral cancellation message (`بیک اپ منسوخ کر دیا گیا۔`).

### 1.4 Verified Official Android Primary Documentation (`2026-12-31`)
1. Android Developers — *Access documents and other files from shared storage* (`ACTION_CREATE_DOCUMENT` non-overwrite & numeric-suffix behavior, `ACTION_OPEN_DOCUMENT`, `FLAG_SUPPORTS_WRITE`): `https://developer.android.com/training/data-storage/shared/documents-files`
2. Android Developers — *Open files using the Storage Access Framework*: `https://developer.android.com/guide/topics/providers/document-provider`
3. Android Developers — *`DocumentsContract.Document` API Reference* (`FLAG_SUPPORTS_WRITE`, `FLAG_SUPPORTS_DELETE`, `FLAG_SUPPORTS_RENAME`): `https://developer.android.com/reference/kotlin/android/provider/DocumentsContract.Document`
4. Android Developers — *`DocumentsContract` API Reference* (`deleteDocument`, `renameDocument`): `https://developer.android.com/reference/android/provider/DocumentsContract`
5. Android Developers — *Create a custom document provider* (provider capability flags): `https://developer.android.com/guide/topics/providers/create-document-provider`
6. Android Developers — *Data and file storage overview*: `https://developer.android.com/training/data-storage`
7. Android Developers — *Sensitive Data Stored in External Storage*: `https://developer.android.com/privacy-and-security/risks/sensitive-data-external-storage`

---

## 2. Three Backup Format Contracts

All three formats export **user-created data** grounded in `schemas/sqlite/004_user_data.sql` (`users/user_data_{guest|user_id}.db`). Downloaded book binaries (`books/`), `catalog.db`, `device/local_downloads.db`, local Tantivy search indexes, auth tokens, and internal sync/migration journals (`sync_outbox`, `sync_metadata`, `guest_migration_journal`) are excluded from JSON and Markdown exports and are never relied upon for account-free restore.

### 2.1 Format 1: JSON Structured Backup (`.json`)
- **Role:** Primary portable, inspectable, **losslessly restorable** structured backup for cross-device and cross-version account-free recovery.
- **Required Top-Level Envelope:**
  - `format_id`: `"maktaba.local_backup.json"`
  - `backup_schema_version`: integer (`1` for initial release)
  - `source_db_schema_version`: integer matching `db_identity.schema_version` in `004_user_data.sql`
  - `app_version`: semantic version string
  - `exported_at_utc`: ISO-8601 UTC timestamp
  - `db_kind`: `"guest"` or `"user"` (informational only; restore targets the active local DB without creating an account)
  - `table_counts`: map of each exported table name to its exact integer row count
  - `sha256_payload`: lowercase hex SHA-256 checksum computed over the canonicalized UTF-8 `data` payload
  - `data`: arrays for all **10 user-created tables** from `schemas/sqlite/004_user_data.sql`: `user_library_items`, `bookmarks`, `notes`, `highlights`, `reading_progress`, `research_workspaces`, `workspace_items`, `search_scopes`, `reading_sessions`, `ignored_books`
  - `preferences` *(optional)*: non-sensitive UI/reading preferences snapshot (theme, per-script font scale, Harakat default, citation numerals, app language)
- **Validation Rules:**
  1. Valid UTF-8 and well-formed JSON; `format_id == "maktaba.local_backup.json"`.
  2. `backup_schema_version` is a supported integer (`<=` installed app's max supported backup schema version; newer versions fail closed).
  3. Recomputed `sha256_payload` matches declared digest and every `table_counts[t]` matches `len(data[t])`.
  4. Every row satisfies `004_user_data.sql` types, primary keys, and `CHECK` constraints (`bookmarks`: `passage_id IS NOT NULL OR pdf_page_no IS NOT NULL`; `highlights`: `anchor_type IN ('unicode','pdf')` with valid scalar `[char_start, char_end)` or PDF `[0,1]` `pdf_rects_norm_json`; `reading_progress`: `scroll_ratio BETWEEN 0.0 AND 1.0`).
  5. Relational integrity verified: every `workspace_items.workspace_id` references an existing `research_workspaces.id` (in payload or target DB in Merge mode), and `conflict_of_id` references contain no self-cycles.

### 2.2 Format 2: Markdown Human-Readable Export (`.md`)
- **Role:** Portable, plain-text scholarly reading and archival export (UTF-8, RTL-safe Markdown with YAML frontmatter: `format_id: maktaba.local_backup.markdown`, `backup_schema_version: 1`, `exported_at_utc`, `app_version`, `restore_supported: false`). **NOT a full relational restore format.**
- **Explicit Lossless vs. Non-Lossless Contract:**

| Information Category | Exported in Markdown? | Losslessly Restorable? | Exact Scope / Reason |
| :--- | :---: | :---: | :--- |
| **Notes (`notes.body_markdown`, book/passage ref, timestamps)** | Yes | **No (Reference Only)** | Prose text and citations are readable, but internal UUIDs, `conflict_of_id` lineage, and revision metadata are not round-trippable. |
| **Bookmarks (`bookmarks.label`, passage/page ref)** | Yes | **No (Reference Only)** | Labels and passage/page references are exported for reading, not relational DB reconstruction. |
| **Highlights (quoted excerpt, color label, book/page ref)** | Yes | **No** | Exact Unicode scalar offsets (`[char_start, char_end)`) and normalized PDF `[0,1]` bounding-box rectangles (`pdf_rects_norm_json`) cannot be reconstructed losslessly from prose Markdown. |
| **Research Workspaces (titles & ordered item summaries)** | Yes | **No** | Outline is human-readable, but `workspace_items` foreign-key UUIDs and relational bindings are not restored from `.md`. |
| **Reading Progress, Saved Sessions (`tabs_json`), Search Scopes (`rule_json`), Ignored Books, Shelf State** | Summary only (or omitted) | **No** | Machine-structured JSON blobs and device/scroll state are omitted or summarized; use `.json` or `.db` for full restore. |

- **Restore Rejection Policy:** Selecting a `.md` file in `بیک اپ بحال کریں` MUST be rejected before touching local data, explaining in plain Urdu that Markdown exports are for human reading/archiving and that `.json` or `.db` is required for full restore.

### 2.3 Format 3: SQLite Database Snapshot (`.db`)
- **Role:** Exact, single-file SQLite database snapshot of `users/user_data_{guest|user_id}.db` for power users and deterministic local recovery.
- **Export Mechanism:** Created safely via SQLite's Online Backup API (`sqlite3_backup_*` or `VACUUM INTO`) into an app-private staging file after WAL checkpointing, producing a **self-contained single `.db` file** with zero dependency on external `-wal` or `-shm` sidecars.
- **Integrity & Version Compatibility Rules (No Invented Guarantees):**
  1. Valid SQLite 3 magic header (`SQLite format 3\0`).
  2. `PRAGMA integrity_check;` returns `ok`.
  3. `PRAGMA foreign_keys = ON; PRAGMA foreign_key_check;` returns zero rows.
  4. `db_identity` contains `singleton_id = 1` with a valid integer `schema_version`, and all required `004_user_data.sql` user tables exist.
  5. **Schema Version Compatibility:**
     - `backup.schema_version == current.schema_version`: eligible for direct atomic swap after validation.
     - `backup.schema_version < current.schema_version` (within supported migration floor): eligible **only** after running the `docs/03` §7 atomic forward-migration pipeline on the **staged copy** and re-verifying `PRAGMA integrity_check;` + `PRAGMA foreign_key_check;`.
     - `backup.schema_version > current.schema_version`: **rejected fail-closed** (never downgraded or force-opened; user is instructed to update the app).
  6. **Internal Sync/Migration Sanitization:** Restoring a local `.db` snapshot into Guest Mode resets stale `sync_outbox`, `sync_metadata`, and `guest_migration_journal` rows and sets `db_identity.db_kind = 'guest'`, `owner_user_id = NULL` so a local restore never injects orphaned sync cursors or fabricated sessions.
- **Honest Encryption Status & Security Boundary (No Fabricated Guarantees):**
  - **Current `v1.0` Baseline:** `ADR-001` and `schemas/sqlite/004_user_data.sql` use standard `sqlite3` (`WAL` mode) with **no SQLCipher or application-layer database encryption implemented in `v1.0`**. On-device protection relies on OS app-private internal storage sandboxing and OS file-based encryption.
  - **External/SAF Export Risk:** Exporting `.db`, `.json`, or `.md` to external/shared storage via SAF places user data outside the app-private sandbox, where OS file-based encryption does **not** isolate files from other authorized apps or storage providers (per Android sensitive-data external-storage guidance).
  - **Mandatory Disclosure:** Before writing any `v1.0` local backup, the app MUST display an explicit plain-Urdu warning that the exported file is **unencrypted** and should be stored in a trusted location. UI copy, documentation, and store listings MUST NOT claim `"encrypted local backups"` or `"SQLCipher"` until a dedicated, audited passphrase-based authenticated-encryption envelope (e.g., Argon2id + AEAD) is implemented in a future milestone.

---

## 3. Restore Workflow & Atomic Rollback

1. **Read-Only Access & Isolated Staging (Zero Mutation of Live Data):** Open the user-selected SAF URI via `ACTION_OPEN_DOCUMENT` using read-only `ContentResolver.openInputStream(uri)` (never requesting write flags or modifying the backup file) and copy the complete stream into app-private `staging/restore_{uuid}/`. Live `users/user_data_*.db` MUST remain untouched until 100% of validation passes.
2. **Format Identification & Fail-Closed Rejection:** Identify format via magic bytes/content (not extension alone). Reject immediately with a plain-Urdu error if the file is empty, truncated, corrupt, Markdown (`.md`), unrecognized, checksum/schema invalid, FK-broken, or from a newer unsupported `schema_version`, deleting `staging/restore_{uuid}/` without touching live data.
3. **Duplicate & Conflicting Record Handling (Explicit User Selection Before Commit):**
   - **SQLite `.db` — Full Replace (`موجودہ ڈیٹا تبدیل کریں`):** Requires explicit destructive warning and confirmation that current local annotations will be replaced by the validated snapshot.
   - **JSON `.json` — User Selects Mode:**
     - **Merge Mode (`ملا کر بحال کریں` — Default for JSON):** Matches rows by primary key (`id` or `(book_id, edition_id)`). Identical rows are skipped idempotently; new rows are inserted; conflicting edits to `notes` or `research_workspaces` preserve **both** versions via `conflict_of_id` (`ADR-001` §5.2 — never silent overwrite); scalar `reading_progress` conflicts retain the newer `updated_at` timestamp.
     - **Replace Mode (`موجودہ ڈیٹا تبدیل کریں`):** Clears the 10 user-created tables and inserts the validated JSON payload after explicit destructive confirmation.
4. **Pre-Restore Rollback Snapshot (`docs/03` §7):** Before mutating the live DB, checkpoint WAL (`PRAGMA wal_checkpoint(TRUNCATE);`) and create a verified self-contained local rollback copy `user_data_*.db.pre_restore.bak` inside app-private storage (after verifying sufficient free disk space).
5. **Atomic Local Restore or Automatic Rollback on Failure:**
   - **JSON:** Execute within a single transaction (`BEGIN IMMEDIATE ... COMMIT`) with `PRAGMA foreign_keys = ON;`, verifying `PRAGMA foreign_key_check;` and `PRAGMA quick_check;` before `COMMIT`. Any error issues `ROLLBACK`, leaves live data intact, and removes staging.
   - **SQLite:** Complete any forward migration and `PRAGMA integrity_check;` + `PRAGMA foreign_key_check;` on the **staged** DB first (ensuring the staged DB has no pending `-wal`/`-shm` sidecars). Checkpoint and close active live DB connections, remove stale `-wal`/`-shm` sidecars for `user_data_*.db`, atomically rename/swap the validated staged DB into `user_data_*.db` on the app-private local filesystem, reopen, and run post-swap `PRAGMA quick_check;`. On any failure at any step, close handles, remove any partial `-wal`/`-shm` sidecars, immediately restore `user_data_*.db.pre_restore.bak`, reopen, verify `PRAGMA quick_check;`, and report rollback.
6. **Success & Failure Reporting:** On success, delete `staging/restore_{uuid}/` and `.pre_restore.bak`, refresh UI state, and show a plain-Urdu summary with exact counts (restored notes/bookmarks/highlights/workspaces, skipped duplicates, conflict copies created). On failure, show the exact plain-Urdu reason and confirm that existing local data was preserved unchanged.

---

## 4. Local Data Reset Controls (Four Separate, Clearly Labelled Controls)

`ترتیبات → اسٹوریج اور بیک اپ → مقامی ڈیٹا صاف کریں` MUST present **four independent, clearly labelled controls** mapped directly to the on-device database and storage architecture (no ambiguous single "wipe all" button without category clarity):

| Control | Urdu UI Label | Exact Local Storage / DB Target | Preserved Intact | Confirmation Tier & Impact |
| :--- | :--- | :--- | :--- | :--- |
| **1. User-Created Data** | `ذاتی نوٹس اور محفوظات صاف کریں` | Clears all 10 user-created tables in `users/user_data_{guest\|user_id}.db` (`bookmarks`, `notes`, `highlights`, `reading_progress`, `user_library_items`, `research_workspaces`, `workspace_items`, `search_scopes`, `reading_sessions`, `ignored_books`) and re-initializes clean `db_identity`. | Downloaded `books/`, `local_downloads.db`, `catalog.db`, Tantivy index, app preferences. | **High (2-step destructive modal):** Shows item counts, warns action is irreversible locally, recommends exporting a local backup first, requires explicit destructive confirm. |
| **2. Downloaded Books & Offline Content** | `ڈاؤن لوڈ شدہ کتابیں صاف کریں` | Deletes `books/{book_id}/{edition_id}/v{ver}/` (`book.db`, `book.pdf`), clears `device/local_downloads.db` (`local_downloads`, `restore_sessions`, `restore_session_items`), and clears book entries from the local Tantivy index. *(Optional separate toggle to refresh cached `catalog.db`.)* | `user_data_*.db` (all annotations preserved per `F-105`), app preferences. | **High (2-step destructive modal):** Shows book count and reclaimed MB/GB, warns re-downloading requires internet, confirms user notes stay safe. |
| **3. Search Indexes & Disposable Caches** | `تلاش کا اشاریہ اور عارضی کیش صاف کریں` | Deletes local Tantivy search index files (`crates/tantivy-index` on-device dir), `staging/` incomplete `.part`/`.tmp` downloads, and reader text-span / PDF render caches. | `user_data_*.db`, downloaded `books/`, `local_downloads.db`, `catalog.db`, app preferences. | **Standard (1-step confirmation):** Explains disposable caches are freed and search index rebuilds automatically from installed books. |
| **4. Application Preferences & Settings** | `ایپ کی ترتیبات بحال کریں` | Resets local UI/reading preferences (theme, per-script font size/line height, Harakat default, citation numerals `123`/`١٢٣`, app language) to factory defaults. | `user_data_*.db`, downloaded `books/`, `local_downloads.db`, `catalog.db`, search index. | **Standard (1-step confirmation):** Explains only display/reading preferences reset; all books and notes remain untouched. |

- **Cancellation & Post-Reset Verification:** Cancelling any confirmation dialog aborts cleanly with zero filesystem or DB writes. After executing a confirmed reset, the app verifies completion (`PRAGMA quick_check;` + zero rows in cleared tables for Control 1; empty `books/` + verified reclaimed space for Control 2; clean `staging/` + index rebuild queued for Control 3; factory prefs reloaded for Control 4) and displays a plain-Urdu confirmation.
- **Explicit Remote & Exported Backup Non-Deletion Boundary (`MKB-86` / `MKB-88`):** Every destructive reset confirmation modal and settings footer MUST explicitly state that resetting local data on this device **NEVER** deletes remote cloud copies (if optional account sync is enabled after `P2-6`) and **NEVER** deletes or modifies previously exported SAF or local backup files (`.json`, `.md`, `.db`).
- **Private On-Device Document Import Reconciliation (`MKB-91` — Proposed Implementation Target):** `v1.0` SAF backups (`ACT-24A`) export/restore `user_data_*.db` only and exclude proposed `private_imports/files/` and `private_imports/private_imports.db` (`005_private_imports.sql`); restoring a backup MUST never delete or mutate `private_imports/`. Reset Controls 1, 2, and 4 preserve `private_imports/` intact; Control 3 additionally clears disposable `private_imports/cache/` and `private_imports/staging/` (preserving imported files and `private_imports.db`); bulk clearing of private imported documents is handled exclusively by the dedicated `ذاتی درآمد شدہ دستاویزات صاف کریں` control specified in `docs/13_private_on_device_document_import_and_isolation_firewall.md` §5.2 once implemented.

---

## 5. State Machines & Plain-Urdu UI Copy (Zero Jargon)

- **Backup State Machine:** `IDLE` → `PICKING_DESTINATION (SAF)` → `STAGING_EXPORT` → `CHECKING_PROVIDER_CAPABILITIES` → `STREAMING_TO_SAF` → `BACKUP_COMPLETED` *(or `CANCELLED` / `BACKUP_FAILED` with staging cleanup + best-effort `deleteDocument` only if `FLAG_SUPPORTS_DELETE`)*
- **Restore State Machine:** `IDLE` → `PICKING_SOURCE (SAF_READ_ONLY)` → `STAGING_COPY` → `VALIDATING_INTEGRITY_AND_FK` → `SELECTING_MODE_AND_CONFIRMING` → `CREATING_ROLLBACK_BAK` → `APPLYING_ATOMIC_LOCAL_SWAP` → `POST_SWAP_VERIFY` → `RESTORE_COMPLETED` *(pre-swap error → `RESTORE_REJECTED_DATA_UNTOUCHED`; mid-swap error → `ROLLBACK_FROM_BAK` → `RESTORE_FAILED_ROLLED_BACK`)*
- **Reset State Machine:** `IDLE` → `CATEGORY_SELECTED` → `CONFIRMING_DESTRUCTIVE_SCOPE` → `EXECUTING_SCOPED_RESET` → `POST_RESET_VERIFY` → `RESET_COMPLETED` *(cancel → `IDLE` with zero writes)*
- **Standard Urdu Copy:**
  - Unencrypted export warning: `یہ بیک اپ فائل انکرپٹڈ نہیں ہے؛ اسے کسی محفوظ مقام پر رکھیں۔`
  - Markdown restore rejection: `مارک ڈاؤن (.md) فائل صرف مطالعے اور محفوظ رکھنے کے لیے ہے۔ مکمل بحالی کے لیے JSON (.json) یا SQLite (.db) بیک اپ منتخب کریں۔`
  - Corrupt/unsupported rejection: `یہ بیک اپ فائل خراب، نامکمل یا موجودہ ورژن کے لیے غیر موزوں ہے۔ آپ کا موجودہ ڈیٹا بالکل محفوظ اور برقرار ہے۔`
  - Local reset boundary notice: `اس عمل سے صرف اس آلے کا مقامی ڈیٹا صاف ہوگا؛ پہلے سے ایکسپورٹ کی گئی بیک اپ فائلیں یا کلاؤڈ کاپیاں حذف نہیں ہوں گی۔`

---

## 6. Given/When/Then Verification Scenarios

1. **Given** an offline Guest Mode user on Android (API 24+–35) with zero runtime storage permissions granted, **When** they tap `مقامی بیک اپ بنائیں`, select JSON, and choose a destination via Android SAF (`ACTION_CREATE_DOCUMENT`), **Then** the app shows the unencrypted-export warning, stages and validates unique timestamped `maktaba-backup-YYYYMMDD-HHMMSS.json` (`backup_schema_version`, `table_counts`, `sha256_payload`), streams it to the SAF URI (never overwriting an existing file; allowing OS/provider suffixing on same-name collision), makes zero network calls, and requests zero storage permissions.
2. **Given** a user cancels the Android SAF picker (`RESULT_CANCELED`) during backup creation, **When** control returns to the app, **Then** no destination file is written, temporary staging files are deleted, and `user_data_*.db` remains untouched.
3. **Given** a SAF `DocumentsProvider` lacks `FLAG_SUPPORTS_WRITE` on an existing document or lacks `FLAG_SUPPORTS_DELETE`/`FLAG_SUPPORTS_RENAME` when a mid-stream write fails, **When** backup execution handles the error, **Then** the app never silently overwrites or promises atomic SAF replacement, cleans up app-private `staging/backup_{uuid}/`, keeps live `user_data_*.db` intact, falls back to creating a new timestamped file (or reports that a partial destination file may require manual removal if `FLAG_SUPPORTS_DELETE` is absent), and exits cleanly.
4. **Given** a user selects a Markdown (`.md`) export in `بیک اپ بحال کریں` via read-only `ACTION_OPEN_DOCUMENT` (`openInputStream`), **When** pre-restore validation inspects the staged file, **Then** it is rejected cleanly before touching `user_data_*.db` with the plain-Urdu notice explaining that `.json` or `.db` is required for full relational restore.
5. **Given** a user selects a truncated, corrupted, checksum-mismatched, FK-broken (`workspace_items.workspace_id` missing parent), or newer unsupported `schema_version` backup file via read-only `openInputStream`, **When** staged validation runs in `staging/restore_{uuid}/`, **Then** restore fails closed, existing `user_data_*.db` remains 100% unchanged, and a plain-Urdu rejection message is shown.
6. **Given** a valid `.db` backup passes `PRAGMA integrity_check;` and `PRAGMA foreign_key_check;`, **When** an I/O fault is injected during atomic local swap, **Then** the app cleans any partial `-wal`/`-shm` sidecars, restores `user_data_*.db.pre_restore.bak`, verifies `PRAGMA quick_check;`, cleans staging, and preserves all pre-existing user data.
7. **Given** a valid `.json` backup is restored in Merge Mode (`ملا کر بحال کریں`) with a modified duplicate note `id`, **When** the transaction commits, **Then** both versions are preserved via `conflict_of_id` (zero silent overwrite), identical rows are skipped idempotently, and exact restored/skipped/conflict counts are reported.
8. **Given** a user runs **Control 2 (`ڈاؤن لوڈ شدہ کتابیں صاف کریں`)** and confirms the 2-step warning, **When** reset completes, **Then** `books/` and `local_downloads.db` are cleared and disk space is reclaimed, while `user_data_*.db` annotations, app preferences, and previously exported SAF backup files remain intact.
9. **Given** a user runs **Control 1 (`ذاتی نوٹس اور محفوظات صاف کریں`)** and confirms the 2-step warning (stating exported backups and any cloud copies are unaffected), **When** reset completes, **Then** all 10 user-created tables in `user_data_*.db` are emptied, post-reset `PRAGMA quick_check;` passes with a valid `db_identity` row, and `books/`, app preferences, and previously exported SAF backup files remain untouched.
