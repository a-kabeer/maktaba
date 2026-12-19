# `docs/02_database_schema_and_sync.md` — SQLite & PostgreSQL 18.7 Schemas and Sync Protocol (Rev 1.3)

**Scope:** Complete logical DDL for local SQLite databases (`catalog.db`, `book.db`, `local_downloads.db`, `user_data_{guest|user_id}.db`) and cloud PostgreSQL 18.7, plus transactional per-user revision sync, conflict resolution, tombstones, and durable guest migration.

> **Rev 1.3 Rule:** SQLite FTS5 virtual tables are **prohibited** for production search or dictionary indexing. All full-text and dictionary indexing is handled exclusively by Rust Tantivy (`docs/03_search_and_dictionary_tantivy.md`).

---

## 1. Local SQLite Storage Boundaries

| File | Open Mode | Scope | Purpose |
| :--- | :--- | :--- | :--- |
| `catalog/catalog.db` | `mode=ro&immutable=1` | Device-wide | Master catalog (`categories`, `authors`, `publishers`, `books`, `book_authors`, `font_packs`). |
| `books/{book_id}/v{ver}/book.db` | `mode=ro&immutable=1` | Device-wide | Authoritative NFC Unicode text, `toc_nodes`, `passages`, `footnotes`, `page_mappings`, `dictionary_entries`, `passage_anchors`. |
| `device/local_downloads.db` | `WAL` + `FK=ON` | Device-wide | `local_downloads`, `restore_sessions`, `restore_session_items`. |
| `users/user_data_guest.db` | `WAL` + `FK=ON` | Guest (`owner_user_id IS NULL`) | Guest annotations, `search_scopes`, `reading_sessions`, `ignored_books`, `guest_migration_journal`. |
| `users/user_data_{user_id}.db` | `WAL` + `FK=ON` | Account (`owner_user_id = {user_id}`) | Authenticated user's synced data, `sync_outbox`, `sync_metadata`. |

---

## 2. Local SQLite Logical DDL

### 2.1 `catalog/catalog.db`
```sql
CREATE TABLE categories (
  category_id TEXT PRIMARY KEY,
  parent_id   TEXT NULL REFERENCES categories(category_id),
  name_ar     TEXT NULL,
  name_ur     TEXT NULL,
  name_en     TEXT NULL,
  sort_order  INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX idx_cat_parent_sort ON categories(parent_id, sort_order);

CREATE TABLE authors (
  author_id       TEXT PRIMARY KEY,
  name_ar         TEXT NULL,
  name_ur         TEXT NULL,
  name_en         TEXT NULL,
  death_hijri     INTEGER NULL,
  death_ce        INTEGER NULL,
  century_hijri   INTEGER NULL,
  is_contemporary INTEGER NOT NULL DEFAULT 0,
  biography_json  TEXT NULL
);
CREATE INDEX idx_authors_century ON authors(century_hijri, death_hijri);

CREATE TABLE publishers (
  publisher_id TEXT PRIMARY KEY,
  name_ar      TEXT NULL,
  name_ur      TEXT NULL,
  name_en      TEXT NULL,
  intro_text   TEXT NULL
);

CREATE TABLE books (
  book_id               TEXT PRIMARY KEY,
  edition_id            TEXT NOT NULL,
  version               INTEGER NOT NULL,
  category_id           TEXT NOT NULL REFERENCES categories(category_id),
  publisher_id          TEXT NULL REFERENCES publishers(publisher_id),
  title_ar              TEXT NULL,
  title_ur              TEXT NULL,
  title_en              TEXT NULL,
  language              TEXT NOT NULL,
  rtl_script            TEXT NOT NULL,
  book_format           TEXT NOT NULL CHECK (book_format IN ('unicode','pdf_only','hybrid_pdf_unicode','pdf_with_toc_index')),
  has_companion_pdf     INTEGER NOT NULL DEFAULT 0,
  is_print_verified     INTEGER NOT NULL DEFAULT 0,
  is_dictionary         INTEGER NOT NULL DEFAULT 0,
  dict_source_lang      TEXT NULL,
  dict_target_lang      TEXT NULL,
  edition_label         TEXT NULL,
  pub_year_hijri        INTEGER NULL,
  pub_year_ce           INTEGER NULL,
  volume_count          INTEGER NOT NULL DEFAULT 1,
  page_count            INTEGER NULL,
  sort_key              INTEGER NOT NULL DEFAULT 0,
  thumb_hash            TEXT NULL,
  db_compressed_bytes   INTEGER NULL,
  db_uncompressed_bytes INTEGER NULL,
  db_sha256             TEXT NULL,
  pdf_bytes             INTEGER NULL,
  pdf_sha256            TEXT NULL,
  source_library        TEXT NOT NULL,
  rights_status         TEXT NOT NULL,
  is_hidden             INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX idx_books_cat_sort ON books(category_id, sort_key);
CREATE INDEX idx_books_lang_fmt ON books(language, book_format);
CREATE INDEX idx_books_print ON books(is_print_verified);
CREATE INDEX idx_books_dict ON books(is_dictionary);

CREATE TABLE book_authors (
  book_id    TEXT NOT NULL REFERENCES books(book_id),
  author_id  TEXT NOT NULL REFERENCES authors(author_id),
  role       TEXT NOT NULL CHECK (role IN ('author','editor_muhaqqiq','translator','commentator')),
  sort_order INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (book_id, author_id, role)
);
CREATE INDEX idx_ba_author ON book_authors(author_id, book_id);
```

### 2.2 `books/{book_id}/v{ver}/book.db`
```sql
CREATE TABLE book_meta (
  singleton_id      INTEGER PRIMARY KEY CHECK (singleton_id = 1),
  book_id           TEXT NOT NULL,
  edition_id        TEXT NOT NULL,
  version           INTEGER NOT NULL,
  title             TEXT NOT NULL,
  language          TEXT NOT NULL,
  rtl_script        TEXT NOT NULL,
  book_format       TEXT NOT NULL,
  is_print_verified INTEGER NOT NULL,
  is_dictionary     INTEGER NOT NULL DEFAULT 0,
  edition_label     TEXT NULL,
  schema_version    INTEGER NOT NULL,
  source_library    TEXT NOT NULL,
  source_record_id  TEXT NOT NULL,
  rights_status     TEXT NOT NULL,
  source_hash       TEXT NOT NULL
);

CREATE TABLE toc_nodes (
  node_id          TEXT PRIMARY KEY,
  parent_id        TEXT NULL,
  title            TEXT NOT NULL,
  start_passage_id TEXT NULL,
  pdf_page_no      INTEGER NULL,
  sort_order       INTEGER NOT NULL
);
CREATE INDEX idx_toc_parent_sort ON toc_nodes(parent_id, sort_order);

CREATE TABLE passages (
  passage_id      TEXT PRIMARY KEY,
  seq_no          INTEGER NOT NULL UNIQUE,
  toc_node_id     TEXT NULL,
  volume_no       INTEGER NULL,
  printed_page_no INTEGER NULL,
  pdf_page_no     INTEGER NULL,
  content_json    TEXT NOT NULL,
  body_display    TEXT NOT NULL
);
CREATE INDEX idx_passages_vol_page ON passages(volume_no, printed_page_no, seq_no);
CREATE INDEX idx_passages_pdf_page ON passages(pdf_page_no);

CREATE TABLE footnotes (
  footnote_id   TEXT PRIMARY KEY,
  passage_id    TEXT NOT NULL REFERENCES passages(passage_id),
  marker_index  INTEGER NOT NULL,
  content_json  TEXT NOT NULL,
  body_display  TEXT NOT NULL
);
CREATE INDEX idx_footnotes_passage ON footnotes(passage_id, marker_index);

CREATE TABLE page_mappings (
  id              INTEGER PRIMARY KEY,
  pdf_edition_id  TEXT NOT NULL,
  passage_id      TEXT NULL,
  volume_no       INTEGER NULL,
  printed_page_no INTEGER NULL,
  pdf_page_no     INTEGER NOT NULL CHECK (pdf_page_no >= 1),
  char_start      INTEGER NULL,
  char_end        INTEGER NULL,
  bbox_norm_json  TEXT NULL
);
CREATE INDEX idx_pm_passage ON page_mappings(pdf_edition_id, passage_id);
CREATE INDEX idx_pm_page ON page_mappings(pdf_edition_id, pdf_page_no);

CREATE TABLE dictionary_entries (
  entry_id         TEXT PRIMARY KEY,
  headword_display TEXT NOT NULL,
  headword_exact   TEXT NOT NULL,
  headword_broad   TEXT NOT NULL,
  root_ar          TEXT NULL,
  passage_id       TEXT NOT NULL,
  printed_page_no  INTEGER NULL
);
CREATE INDEX idx_dict_exact ON dictionary_entries(headword_exact);

CREATE TABLE passage_anchors (
  anchor_id   TEXT PRIMARY KEY,
  ref_uri     TEXT NOT NULL,
  passage_id  TEXT NOT NULL,
  char_offset INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX idx_anchors_ref ON passage_anchors(ref_uri, passage_id);
```

### 2.3 `users/user_data_{guest|user_id}.db`
Contains `db_identity`, `sync_metadata`, `sync_outbox`, `guest_migration_journal` (guest DB only), `user_library_items`, `bookmarks`, `notes`, `highlights`, `reading_progress`, `research_workspaces`, `workspace_items`, `search_scopes`, `reading_sessions`, and `ignored_books` — enforcing `CHECK ((db_kind = 'guest' AND owner_user_id IS NULL) OR (db_kind = 'user' AND owner_user_id IS NOT NULL))` on `db_identity` and matching `owner_user_id` invariants on all tables.

---

## 3. PostgreSQL 18.7 Cloud Schema & Per-User Revision Sync

- **Core Tables:** `users`, `auth_identities`, `email_otp_challenges`, `devices`, `refresh_tokens`, `user_sync_state`, `sync_changes`, `user_library_items`, `device_download_history`, `restore_preferences`, `bookmarks`, `notes`, `highlights`, `reading_progress`, `research_workspaces`, `workspace_items` (normalized; zero `items_json`), `search_scopes`, `reading_sessions`, `ignored_books`.
- **Transactional Per-User Revision Counter (`P0-1`, `P0-2`):**
  1. Validate `devices.revoked_at IS NULL`.
  2. `SELECT current_revision FROM user_sync_state WHERE user_id = $1 FOR UPDATE;`
  3. Check `sync_changes(user_id, change_id)` for idempotent replay; if new, increment `next_rev = current_revision + 1`, upsert/tombstone entity, insert into `sync_changes`, update `user_sync_state` and `devices.last_sync_at`, commit.
- **Conflict Resolution:**
  - `reading_progress`: Clamped LWW (`[now - 365d, now + 60s]`) with tie-breaker `(clamped_client_updated_at, server_received_at, device_id)`.
  - `notes` / `research_workspaces`: Non-destructive conflict copy (`REVISION_MISMATCH` → new UUID with `conflict_of_id`).
  - `workspace_items`: Independent item-level sync + `PARENT_DELETED` check.
  - `user_library_items` / `search_scopes` / `reading_sessions` / `ignored_books`: Clamped LWW with tombstone (`deleted_at`).
- **Tombstone Retention & Stale Cursor (`P1-5`):**
  - 90-day tombstone retention; pruning updates `tombstone_pruned_before` & `min_available_revision`.
  - Pull with `cursor < min_available_revision` returns `410 RESYNC_REQUIRED`, triggering `snapshot_revision`-pinned keyset pagination (`revision <= R AND deleted_at IS NULL AND id > after_id`) while preserving local `sync_outbox`.

---

## 4. Durable Guest-to-Account Migration (`P0-3`, `P0-4`)
State machine in `guest_migration_journal`: `INITIATED → STAGED → PUSHING → VERIFIED → FINALIZED`.
1. Assert `db_identity.db_kind = 'guest' AND owner_user_id IS NULL`.
2. Hydrate target `user_data_{U}.db` (`cursor = 0`).
3. Topological `id_remap` for UUID collisions (parents `research_workspaces`, `notes`, `bookmarks`, `highlights`, `search_scopes`, `reading_sessions` before children `workspace_items`, `conflict_of_id`) + persist permanent UUIDv7 `change_id`.
4. Push batches reusing journal `change_id`s; delete migrated rows from `user_data_guest.db` **only** after 100% of rows are `acked`.
