-- Maktabatul Kabeer: users/user_data_{guest|user_id}.db (WAL mode, strictly per-account)
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS db_identity (
  singleton_id   INTEGER PRIMARY KEY CHECK (singleton_id = 1),
  db_kind        TEXT NOT NULL CHECK (db_kind IN ('guest','user')),
  owner_user_id  TEXT NULL,
  schema_version INTEGER NOT NULL,
  created_at     TEXT NOT NULL,
  CHECK ((db_kind = 'guest' AND owner_user_id IS NULL) OR (db_kind = 'user' AND owner_user_id IS NOT NULL))
);

CREATE TABLE IF NOT EXISTS sync_metadata (
  singleton_id              INTEGER PRIMARY KEY CHECK (singleton_id = 1),
  owner_user_id             TEXT NULL,
  device_id                 TEXT NOT NULL,
  last_pulled_revision      INTEGER NOT NULL DEFAULT 0,
  last_successful_sync_at   TEXT NULL,
  tombstone_resync_required INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS sync_outbox (
  change_id         TEXT PRIMARY KEY,
  owner_user_id     TEXT NULL,
  entity_type       TEXT NOT NULL CHECK (entity_type IN ('bookmark','note','highlight','reading_progress','workspace','workspace_item','search_scope','reading_session','ignored_book','library_item')),
  entity_id         TEXT NOT NULL,
  operation         TEXT NOT NULL CHECK (operation IN ('upsert','delete')),
  base_revision     INTEGER NOT NULL DEFAULT 0,
  client_updated_at TEXT NOT NULL,
  payload_json      TEXT NOT NULL,
  status            TEXT NOT NULL CHECK (status IN ('pending','paused_by_privacy','in_flight','failed')),
  attempt_count     INTEGER NOT NULL DEFAULT 0,
  created_at        TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_outbox_status_created ON sync_outbox(status, created_at);
CREATE INDEX IF NOT EXISTS idx_outbox_entity ON sync_outbox(entity_type, entity_id);

CREATE TABLE IF NOT EXISTS guest_migration_journal (
  migration_id       TEXT NOT NULL,
  target_user_id     TEXT NOT NULL,
  source_entity_type TEXT NOT NULL,
  source_entity_id   TEXT NOT NULL,
  target_entity_id   TEXT NOT NULL,
  change_id          TEXT NOT NULL,
  status             TEXT NOT NULL CHECK (status IN ('staged','pushed','acked','failed')),
  server_revision    INTEGER NULL,
  attempts           INTEGER NOT NULL DEFAULT 0,
  last_error         TEXT NULL,
  created_at         TEXT NOT NULL,
  updated_at         TEXT NOT NULL,
  PRIMARY KEY (migration_id, source_entity_type, source_entity_id),
  UNIQUE (migration_id, change_id)
);
CREATE INDEX IF NOT EXISTS idx_gmj_target_status ON guest_migration_journal(target_user_id, status);

CREATE TABLE IF NOT EXISTS user_library_items (
  book_id          TEXT NOT NULL,
  edition_id       TEXT NOT NULL,
  owner_user_id    TEXT NULL,
  preferred_format TEXT NOT NULL CHECK (preferred_format IN ('unicode','pdf','both')),
  added_at         TEXT NOT NULL,
  revision         INTEGER NOT NULL DEFAULT 0,
  updated_at       TEXT NOT NULL,
  deleted_at       TEXT NULL,
  sync_state       TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
  PRIMARY KEY (book_id, edition_id)
);
CREATE INDEX IF NOT EXISTS idx_uli_active ON user_library_items(deleted_at, updated_at);

CREATE TABLE IF NOT EXISTS bookmarks (
  id            TEXT PRIMARY KEY,
  owner_user_id TEXT NULL,
  book_id       TEXT NOT NULL,
  edition_id    TEXT NOT NULL,
  passage_id    TEXT NULL,
  pdf_page_no   INTEGER NULL,
  label         TEXT NULL,
  revision      INTEGER NOT NULL DEFAULT 0,
  updated_at    TEXT NOT NULL,
  deleted_at    TEXT NULL,
  sync_state    TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
  CHECK (passage_id IS NOT NULL OR pdf_page_no IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_bm_book ON bookmarks(book_id, edition_id, deleted_at) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS notes (
  id             TEXT PRIMARY KEY,
  owner_user_id  TEXT NULL,
  book_id        TEXT NOT NULL,
  edition_id     TEXT NOT NULL,
  passage_id     TEXT NULL,
  pdf_page_no    INTEGER NULL,
  body_markdown  TEXT NOT NULL,
  conflict_of_id TEXT NULL,
  revision       INTEGER NOT NULL DEFAULT 0,
  updated_at     TEXT NOT NULL,
  deleted_at     TEXT NULL,
  sync_state     TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy'))
);
CREATE INDEX IF NOT EXISTS idx_notes_book ON notes(book_id, edition_id, deleted_at);
CREATE INDEX IF NOT EXISTS idx_notes_conflict ON notes(conflict_of_id);

CREATE TABLE IF NOT EXISTS highlights (
  id                  TEXT PRIMARY KEY,
  owner_user_id       TEXT NULL,
  book_id             TEXT NOT NULL,
  edition_id          TEXT NOT NULL,
  anchor_type         TEXT NOT NULL CHECK (anchor_type IN ('unicode','pdf')),
  passage_id          TEXT NULL,
  char_start          INTEGER NULL,
  char_end            INTEGER NULL,
  pdf_page_no         INTEGER NULL,
  pdf_rects_norm_json TEXT NULL,
  color               TEXT NOT NULL,
  revision            INTEGER NOT NULL DEFAULT 0,
  updated_at          TEXT NOT NULL,
  deleted_at          TEXT NULL,
  sync_state          TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
  CHECK (
    (anchor_type = 'unicode' AND passage_id IS NOT NULL AND char_start >= 0 AND char_end > char_start)
    OR (anchor_type = 'pdf' AND pdf_page_no >= 1 AND pdf_rects_norm_json IS NOT NULL)
  )
);
CREATE INDEX IF NOT EXISTS idx_hl_book ON highlights(book_id, edition_id, deleted_at);

CREATE TABLE IF NOT EXISTS reading_progress (
  book_id       TEXT NOT NULL,
  edition_id    TEXT NOT NULL,
  owner_user_id TEXT NULL,
  passage_id    TEXT NULL,
  pdf_page_no   INTEGER NULL,
  active_mode   TEXT NOT NULL CHECK (active_mode IN ('unicode','pdf')),
  scroll_ratio  REAL NOT NULL CHECK (scroll_ratio >= 0.0 AND scroll_ratio <= 1.0),
  device_id     TEXT NOT NULL,
  revision      INTEGER NOT NULL DEFAULT 0,
  updated_at    TEXT NOT NULL,
  deleted_at    TEXT NULL,
  sync_state    TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
  PRIMARY KEY (book_id, edition_id)
);
CREATE INDEX IF NOT EXISTS idx_rp_recent ON reading_progress(updated_at DESC);

CREATE TABLE IF NOT EXISTS research_workspaces (
  id             TEXT PRIMARY KEY,
  owner_user_id  TEXT NULL,
  title          TEXT NOT NULL,
  description    TEXT NULL,
  conflict_of_id TEXT NULL,
  revision       INTEGER NOT NULL DEFAULT 0,
  updated_at     TEXT NOT NULL,
  deleted_at     TEXT NULL,
  sync_state     TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy'))
);
CREATE INDEX IF NOT EXISTS idx_rw_active ON research_workspaces(deleted_at, updated_at);

CREATE TABLE IF NOT EXISTS workspace_items (
  id               TEXT PRIMARY KEY,
  owner_user_id    TEXT NULL,
  workspace_id     TEXT NOT NULL REFERENCES research_workspaces(id) ON DELETE CASCADE,
  item_type        TEXT NOT NULL CHECK (item_type IN ('passage','bookmark','note','highlight','page_range')),
  book_id          TEXT NOT NULL,
  edition_id       TEXT NOT NULL,
  passage_id       TEXT NULL,
  end_passage_id   TEXT NULL,
  start_page       INTEGER NULL,
  end_page         INTEGER NULL,
  include_pdf_scan INTEGER NOT NULL DEFAULT 0,
  ref_entity_id    TEXT NULL,
  sort_order       INTEGER NOT NULL,
  annotation       TEXT NULL,
  revision         INTEGER NOT NULL DEFAULT 0,
  updated_at       TEXT NOT NULL,
  deleted_at       TEXT NULL,
  sync_state       TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy'))
);
CREATE INDEX IF NOT EXISTS idx_wi_ws_sort ON workspace_items(workspace_id, sort_order, deleted_at);

CREATE TABLE IF NOT EXISTS search_scopes (
  id               TEXT PRIMARY KEY,
  owner_user_id    TEXT NULL,
  name             TEXT NOT NULL,
  scope_type       TEXT NOT NULL CHECK (scope_type IN ('static_books','dynamic_rule')),
  book_ids_json    TEXT NULL,
  rule_json        TEXT NULL,
  saved_query_json TEXT NULL,
  sort_order       INTEGER NOT NULL DEFAULT 0,
  revision         INTEGER NOT NULL DEFAULT 0,
  updated_at       TEXT NOT NULL,
  deleted_at       TEXT NULL,
  sync_state       TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy'))
);
CREATE INDEX IF NOT EXISTS idx_ss_active ON search_scopes(deleted_at, sort_order);

CREATE TABLE IF NOT EXISTS reading_sessions (
  id             TEXT PRIMARY KEY,
  owner_user_id  TEXT NULL,
  name           TEXT NOT NULL,
  tabs_json      TEXT NOT NULL,
  active_tab_idx INTEGER NOT NULL DEFAULT 0,
  is_autosave    INTEGER NOT NULL DEFAULT 0,
  revision       INTEGER NOT NULL DEFAULT 0,
  updated_at     TEXT NOT NULL,
  deleted_at     TEXT NULL,
  sync_state     TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy'))
);
CREATE INDEX IF NOT EXISTS idx_rs_active ON reading_sessions(deleted_at, updated_at DESC);

CREATE TABLE IF NOT EXISTS ignored_books (
  book_id       TEXT NOT NULL,
  edition_id    TEXT NOT NULL,
  owner_user_id TEXT NULL,
  revision      INTEGER NOT NULL DEFAULT 0,
  updated_at    TEXT NOT NULL,
  deleted_at    TEXT NULL,
  sync_state    TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
  PRIMARY KEY (book_id, edition_id)
);
CREATE INDEX IF NOT EXISTS idx_ib_active ON ignored_books(deleted_at);
