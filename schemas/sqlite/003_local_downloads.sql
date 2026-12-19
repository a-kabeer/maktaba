-- Maktabatul Kabeer: device/local_downloads.db (WAL mode, device-wide)
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS local_downloads (
  book_id               TEXT NOT NULL,
  edition_id            TEXT NOT NULL,
  format                TEXT NOT NULL CHECK (format IN ('unicode','pdf')),
  book_version          INTEGER NOT NULL,
  relative_path         TEXT NOT NULL,
  compressed_size_bytes INTEGER NOT NULL,
  installed_size_bytes  INTEGER NOT NULL,
  sha256                TEXT NOT NULL,
  etag                  TEXT NULL,
  index_state           TEXT NOT NULL DEFAULT 'pending' CHECK (index_state IN ('pending','indexed','not_applicable')),
  status                TEXT NOT NULL CHECK (status IN ('staging','verified','installed','corrupt','pending_gc')),
  installed_at          TEXT NOT NULL,
  last_verified_at      TEXT NOT NULL,
  PRIMARY KEY (book_id, edition_id, format, book_version)
);
CREATE INDEX IF NOT EXISTS idx_local_dl_status ON local_downloads(status);

CREATE TABLE IF NOT EXISTS restore_sessions (
  session_id           TEXT PRIMARY KEY,
  owner_user_id        TEXT NOT NULL,
  source_device_id     TEXT NULL,
  mode                 TEXT NOT NULL CHECK (mode IN ('selective','smart')),
  wifi_only            INTEGER NOT NULL DEFAULT 1,
  concurrency_limit    INTEGER NOT NULL,
  total_items          INTEGER NOT NULL,
  completed_items      INTEGER NOT NULL DEFAULT 0,
  total_transfer_bytes INTEGER NOT NULL,
  downloaded_bytes     INTEGER NOT NULL DEFAULT 0,
  status               TEXT NOT NULL CHECK (status IN ('active','paused','completed','cancelled','failed')),
  created_at           TEXT NOT NULL,
  updated_at           TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_restore_sess_owner_status ON restore_sessions(owner_user_id, status);

CREATE TABLE IF NOT EXISTS restore_session_items (
  session_id       TEXT NOT NULL REFERENCES restore_sessions(session_id) ON DELETE CASCADE,
  book_id          TEXT NOT NULL,
  edition_id       TEXT NOT NULL,
  format           TEXT NOT NULL CHECK (format IN ('unicode','pdf')),
  book_version     INTEGER NOT NULL,
  status           TEXT NOT NULL CHECK (status IN ('queued','downloading','verifying','installed','failed','skipped')),
  bytes_downloaded INTEGER NOT NULL DEFAULT 0,
  last_error       TEXT NULL,
  updated_at       TEXT NOT NULL,
  PRIMARY KEY (session_id, book_id, edition_id, format)
);
