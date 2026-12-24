use crate::error::DesktopCoreError;
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum DbKind {
    Guest,
    User,
}

impl DbKind {
    pub fn as_str(&self) -> &'static str {
        match self {
            DbKind::Guest => "guest",
            DbKind::User => "user",
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct BookmarkRecord {
    pub id: String,
    pub book_id: String,
    pub edition_id: String,
    pub passage_id: Option<String>,
    pub pdf_page_no: Option<i64>,
    pub label: Option<String>,
    pub updated_at: String,
    pub deleted_at: Option<String>,
    pub sync_state: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct NoteRecord {
    pub id: String,
    pub book_id: String,
    pub edition_id: String,
    pub passage_id: Option<String>,
    pub pdf_page_no: Option<i64>,
    pub body_markdown: String,
    pub conflict_of_id: Option<String>,
    pub updated_at: String,
    pub deleted_at: Option<String>,
    pub sync_state: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct HighlightRecord {
    pub id: String,
    pub book_id: String,
    pub edition_id: String,
    pub anchor_type: String,
    pub passage_id: Option<String>,
    pub char_start: Option<i64>,
    pub char_end: Option<i64>,
    pub pdf_page_no: Option<i64>,
    pub pdf_rects_norm_json: Option<String>,
    pub color: String,
    pub updated_at: String,
    pub deleted_at: Option<String>,
    pub sync_state: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ReadingProgressRecord {
    pub book_id: String,
    pub edition_id: String,
    pub passage_id: Option<String>,
    pub pdf_page_no: Option<i64>,
    pub active_mode: String,
    pub scroll_ratio: f64,
    pub device_id: String,
    pub updated_at: String,
    pub deleted_at: Option<String>,
    pub sync_state: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ReadingSessionRecord {
    pub id: String,
    pub name: String,
    pub tabs_json: String,
    pub active_tab_idx: i64,
    pub is_autosave: bool,
    pub updated_at: String,
    pub deleted_at: Option<String>,
    pub sync_state: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct IgnoredBookRecord {
    pub book_id: String,
    pub edition_id: String,
    pub updated_at: String,
    pub deleted_at: Option<String>,
    pub sync_state: String,
}

/// Relational local user-data store aligned with `schemas/sqlite/004_user_data.sql`.
/// Enforces strict `db_identity` isolation between guest and signed-in accounts.
pub struct LocalUserStore {
    conn: Connection,
    db_kind: DbKind,
    owner_user_id: Option<String>,
}

const SCHEMA_SQL: &str = r#"
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;

CREATE TABLE IF NOT EXISTS db_identity (
  singleton_id  INTEGER PRIMARY KEY CHECK (singleton_id = 1),
  db_kind       TEXT NOT NULL CHECK (db_kind IN ('guest', 'user')),
  owner_user_id TEXT NULL
);

CREATE TABLE IF NOT EXISTS bookmarks (
  id            TEXT PRIMARY KEY,
  owner_user_id TEXT NULL,
  book_id       TEXT NOT NULL,
  edition_id    TEXT NOT NULL,
  passage_id    TEXT NULL,
  pdf_page_no   INTEGER NULL CHECK (pdf_page_no IS NULL OR pdf_page_no >= 1),
  label         TEXT NULL,
  revision      INTEGER NOT NULL DEFAULT 0,
  updated_at    TEXT NOT NULL,
  deleted_at    TEXT NULL,
  sync_state    TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
  CHECK (passage_id IS NOT NULL OR pdf_page_no IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_bm_book ON bookmarks(book_id, edition_id, deleted_at);

CREATE TABLE IF NOT EXISTS notes (
  id             TEXT PRIMARY KEY,
  owner_user_id  TEXT NULL,
  book_id        TEXT NOT NULL,
  edition_id     TEXT NOT NULL,
  passage_id     TEXT NULL,
  pdf_page_no    INTEGER NULL CHECK (pdf_page_no IS NULL OR pdf_page_no >= 1),
  body_markdown  TEXT NOT NULL,
  conflict_of_id TEXT NULL,
  revision       INTEGER NOT NULL DEFAULT 0,
  updated_at     TEXT NOT NULL,
  deleted_at     TEXT NULL,
  sync_state     TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy'))
);
CREATE INDEX IF NOT EXISTS idx_notes_book ON notes(book_id, edition_id, deleted_at);

CREATE TABLE IF NOT EXISTS highlights (
  id                  TEXT PRIMARY KEY,
  owner_user_id       TEXT NULL,
  book_id             TEXT NOT NULL,
  edition_id          TEXT NOT NULL,
  anchor_type         TEXT NOT NULL CHECK (anchor_type IN ('unicode', 'pdf')),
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
  pdf_page_no   INTEGER NULL CHECK (pdf_page_no IS NULL OR pdf_page_no >= 1),
  active_mode   TEXT NOT NULL CHECK (active_mode IN ('unicode', 'pdf')),
  scroll_ratio  REAL NOT NULL CHECK (scroll_ratio >= 0.0 AND scroll_ratio <= 1.0),
  device_id     TEXT NOT NULL,
  revision      INTEGER NOT NULL DEFAULT 0,
  updated_at    TEXT NOT NULL,
  deleted_at    TEXT NULL,
  sync_state    TEXT NOT NULL CHECK (sync_state IN ('local_only','pending','synced','conflict','paused_by_privacy')),
  PRIMARY KEY (book_id, edition_id)
);

CREATE TABLE IF NOT EXISTS reading_sessions (
  id             TEXT PRIMARY KEY,
  owner_user_id  TEXT NULL,
  name           TEXT NOT NULL,
  tabs_json      TEXT NOT NULL,
  active_tab_idx INTEGER NOT NULL DEFAULT 0,
  is_autosave    INTEGER NOT NULL DEFAULT 0 CHECK (is_autosave IN (0, 1)),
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
"#;

impl LocalUserStore {
    pub fn open(
        db_path: &Path,
        db_kind: DbKind,
        owner_user_id: Option<String>,
    ) -> Result<Self, DesktopCoreError> {
        if db_kind == DbKind::Guest && owner_user_id.is_some() {
            return Err(DesktopCoreError::Validation(
                "guest database cannot have an owner_user_id".into(),
            ));
        }
        if db_kind == DbKind::User
            && owner_user_id
                .as_deref()
                .map(|s| s.trim().is_empty())
                .unwrap_or(true)
        {
            return Err(DesktopCoreError::Validation(
                "user database requires a non-empty owner_user_id".into(),
            ));
        }

        if let Some(parent) = db_path.parent() {
            if !parent.as_os_str().is_empty() {
                let _ = std::fs::create_dir_all(parent);
            }
        }

        let conn = Connection::open(db_path)?;
        conn.execute_batch(SCHEMA_SQL)?;

        let existing: Option<(String, Option<String>)> = conn
            .query_row(
                "SELECT db_kind, owner_user_id FROM db_identity WHERE singleton_id = 1",
                [],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .optional()?;

        match existing {
            Some((stored_kind, stored_owner)) => {
                if stored_kind != db_kind.as_str() || stored_owner != owner_user_id {
                    return Err(DesktopCoreError::DbIdentityMismatch {
                        expected: format!("{}:{:?}", db_kind.as_str(), owner_user_id),
                        found: format!("{}:{:?}", stored_kind, stored_owner),
                    });
                }
            }
            None => {
                conn.execute(
                    "INSERT INTO db_identity (singleton_id, db_kind, owner_user_id) VALUES (1, ?1, ?2)",
                    params![db_kind.as_str(), owner_user_id],
                )?;
            }
        }

        Ok(Self {
            conn,
            db_kind,
            owner_user_id,
        })
    }

    pub fn db_kind(&self) -> &DbKind {
        &self.db_kind
    }

    fn effective_sync_state(&self, requested: &str) -> String {
        if self.db_kind == DbKind::Guest {
            "local_only".to_string()
        } else if requested.trim().is_empty() {
            "pending".to_string()
        } else {
            requested.to_string()
        }
    }

    pub fn upsert_bookmark(&self, record: &BookmarkRecord) -> Result<(), DesktopCoreError> {
        if record.passage_id.is_none() && record.pdf_page_no.is_none() {
            return Err(DesktopCoreError::Validation(
                "bookmark requires passage_id or pdf_page_no".into(),
            ));
        }
        let sync_state = self.effective_sync_state(&record.sync_state);
        self.conn.execute(
            "INSERT INTO bookmarks (id, owner_user_id, book_id, edition_id, passage_id, pdf_page_no, label, updated_at, deleted_at, sync_state)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)
             ON CONFLICT(id) DO UPDATE SET
               passage_id = excluded.passage_id,
               pdf_page_no = excluded.pdf_page_no,
               label = excluded.label,
               updated_at = excluded.updated_at,
               deleted_at = excluded.deleted_at,
               sync_state = excluded.sync_state",
            params![
                record.id,
                self.owner_user_id,
                record.book_id,
                record.edition_id,
                record.passage_id,
                record.pdf_page_no,
                record.label,
                record.updated_at,
                record.deleted_at,
                sync_state,
            ],
        )?;
        Ok(())
    }

    pub fn list_bookmarks(
        &self,
        book_id: Option<&str>,
        include_deleted: bool,
    ) -> Result<Vec<BookmarkRecord>, DesktopCoreError> {
        let mut sql = String::from(
            "SELECT id, book_id, edition_id, passage_id, pdf_page_no, label, updated_at, deleted_at, sync_state FROM bookmarks WHERE 1=1",
        );
        if !include_deleted {
            sql.push_str(" AND deleted_at IS NULL");
        }
        if book_id.is_some() {
            sql.push_str(" AND book_id = ?1");
        }
        sql.push_str(" ORDER BY updated_at DESC");

        let mut stmt = self.conn.prepare(&sql)?;
        let mapper = |row: &rusqlite::Row<'_>| {
            Ok(BookmarkRecord {
                id: row.get(0)?,
                book_id: row.get(1)?,
                edition_id: row.get(2)?,
                passage_id: row.get(3)?,
                pdf_page_no: row.get(4)?,
                label: row.get(5)?,
                updated_at: row.get(6)?,
                deleted_at: row.get(7)?,
                sync_state: row.get(8)?,
            })
        };

        let rows = if let Some(bid) = book_id {
            stmt.query_map(params![bid], mapper)?
                .collect::<Result<Vec<_>, _>>()?
        } else {
            stmt.query_map([], mapper)?
                .collect::<Result<Vec<_>, _>>()?
        };
        Ok(rows)
    }

    pub fn soft_delete_bookmark(
        &self,
        id: &str,
        deleted_at: &str,
    ) -> Result<bool, DesktopCoreError> {
        let sync_state = self.effective_sync_state("pending");
        let changed = self.conn.execute(
            "UPDATE bookmarks SET deleted_at = ?1, updated_at = ?1, sync_state = ?2 WHERE id = ?3",
            params![deleted_at, sync_state, id],
        )?;
        Ok(changed > 0)
    }

    pub fn upsert_note(&self, record: &NoteRecord) -> Result<(), DesktopCoreError> {
        let sync_state = self.effective_sync_state(&record.sync_state);
        self.conn.execute(
            "INSERT INTO notes (id, owner_user_id, book_id, edition_id, passage_id, pdf_page_no, body_markdown, conflict_of_id, updated_at, deleted_at, sync_state)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
             ON CONFLICT(id) DO UPDATE SET
               passage_id = excluded.passage_id,
               pdf_page_no = excluded.pdf_page_no,
               body_markdown = excluded.body_markdown,
               conflict_of_id = excluded.conflict_of_id,
               updated_at = excluded.updated_at,
               deleted_at = excluded.deleted_at,
               sync_state = excluded.sync_state",
            params![
                record.id,
                self.owner_user_id,
                record.book_id,
                record.edition_id,
                record.passage_id,
                record.pdf_page_no,
                record.body_markdown,
                record.conflict_of_id,
                record.updated_at,
                record.deleted_at,
                sync_state,
            ],
        )?;
        Ok(())
    }

    pub fn list_notes(
        &self,
        book_id: Option<&str>,
        include_deleted: bool,
    ) -> Result<Vec<NoteRecord>, DesktopCoreError> {
        let mut sql = String::from(
            "SELECT id, book_id, edition_id, passage_id, pdf_page_no, body_markdown, conflict_of_id, updated_at, deleted_at, sync_state FROM notes WHERE 1=1",
        );
        if !include_deleted {
            sql.push_str(" AND deleted_at IS NULL");
        }
        if book_id.is_some() {
            sql.push_str(" AND book_id = ?1");
        }
        sql.push_str(" ORDER BY updated_at DESC");

        let mut stmt = self.conn.prepare(&sql)?;
        let mapper = |row: &rusqlite::Row<'_>| {
            Ok(NoteRecord {
                id: row.get(0)?,
                book_id: row.get(1)?,
                edition_id: row.get(2)?,
                passage_id: row.get(3)?,
                pdf_page_no: row.get(4)?,
                body_markdown: row.get(5)?,
                conflict_of_id: row.get(6)?,
                updated_at: row.get(7)?,
                deleted_at: row.get(8)?,
                sync_state: row.get(9)?,
            })
        };

        let rows = if let Some(bid) = book_id {
            stmt.query_map(params![bid], mapper)?
                .collect::<Result<Vec<_>, _>>()?
        } else {
            stmt.query_map([], mapper)?
                .collect::<Result<Vec<_>, _>>()?
        };
        Ok(rows)
    }

    pub fn soft_delete_note(&self, id: &str, deleted_at: &str) -> Result<bool, DesktopCoreError> {
        let sync_state = self.effective_sync_state("pending");
        let changed = self.conn.execute(
            "UPDATE notes SET deleted_at = ?1, updated_at = ?1, sync_state = ?2 WHERE id = ?3",
            params![deleted_at, sync_state, id],
        )?;
        Ok(changed > 0)
    }

    pub fn upsert_highlight(&self, record: &HighlightRecord) -> Result<(), DesktopCoreError> {
        match record.anchor_type.as_str() {
            "unicode" => {
                let valid = record.passage_id.is_some()
                    && record.char_start.map(|s| s >= 0).unwrap_or(false)
                    && match (record.char_start, record.char_end) {
                        (Some(s), Some(e)) => e > s,
                        _ => false,
                    };
                if !valid {
                    return Err(DesktopCoreError::Validation(
                        "unicode highlight requires passage_id and 0 <= char_start < char_end".into(),
                    ));
                }
            }
            "pdf" => {
                let valid = record.pdf_page_no.map(|p| p >= 1).unwrap_or(false)
                    && record
                        .pdf_rects_norm_json
                        .as_deref()
                        .map(|s| !s.trim().is_empty())
                        .unwrap_or(false);
                if !valid {
                    return Err(DesktopCoreError::Validation(
                        "pdf highlight requires pdf_page_no >= 1 and pdf_rects_norm_json".into(),
                    ));
                }
            }
            other => {
                return Err(DesktopCoreError::Validation(format!(
                    "unsupported highlight anchor_type: {other}"
                )));
            }
        }

        let sync_state = self.effective_sync_state(&record.sync_state);
        self.conn.execute(
            "INSERT INTO highlights (id, owner_user_id, book_id, edition_id, anchor_type, passage_id, char_start, char_end, pdf_page_no, pdf_rects_norm_json, color, updated_at, deleted_at, sync_state)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)
             ON CONFLICT(id) DO UPDATE SET
               anchor_type = excluded.anchor_type,
               passage_id = excluded.passage_id,
               char_start = excluded.char_start,
               char_end = excluded.char_end,
               pdf_page_no = excluded.pdf_page_no,
               pdf_rects_norm_json = excluded.pdf_rects_norm_json,
               color = excluded.color,
               updated_at = excluded.updated_at,
               deleted_at = excluded.deleted_at,
               sync_state = excluded.sync_state",
            params![
                record.id,
                self.owner_user_id,
                record.book_id,
                record.edition_id,
                record.anchor_type,
                record.passage_id,
                record.char_start,
                record.char_end,
                record.pdf_page_no,
                record.pdf_rects_norm_json,
                record.color,
                record.updated_at,
                record.deleted_at,
                sync_state,
            ],
        )?;
        Ok(())
    }

    pub fn upsert_reading_progress(
        &self,
        record: &ReadingProgressRecord,
    ) -> Result<(), DesktopCoreError> {
        if !(0.0..=1.0).contains(&record.scroll_ratio) {
            return Err(DesktopCoreError::Validation(
                "scroll_ratio must be within [0.0, 1.0]".into(),
            ));
        }
        let sync_state = self.effective_sync_state(&record.sync_state);
        self.conn.execute(
            "INSERT INTO reading_progress (book_id, edition_id, owner_user_id, passage_id, pdf_page_no, active_mode, scroll_ratio, device_id, updated_at, deleted_at, sync_state)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
             ON CONFLICT(book_id, edition_id) DO UPDATE SET
               passage_id = excluded.passage_id,
               pdf_page_no = excluded.pdf_page_no,
               active_mode = excluded.active_mode,
               scroll_ratio = excluded.scroll_ratio,
               device_id = excluded.device_id,
               updated_at = excluded.updated_at,
               deleted_at = excluded.deleted_at,
               sync_state = excluded.sync_state",
            params![
                record.book_id,
                record.edition_id,
                self.owner_user_id,
                record.passage_id,
                record.pdf_page_no,
                record.active_mode,
                record.scroll_ratio,
                record.device_id,
                record.updated_at,
                record.deleted_at,
                sync_state,
            ],
        )?;
        Ok(())
    }

    pub fn get_reading_progress(
        &self,
        book_id: &str,
        edition_id: &str,
    ) -> Result<Option<ReadingProgressRecord>, DesktopCoreError> {
        let row = self
            .conn
            .query_row(
                "SELECT book_id, edition_id, passage_id, pdf_page_no, active_mode, scroll_ratio, device_id, updated_at, deleted_at, sync_state
                 FROM reading_progress
                 WHERE book_id = ?1 AND edition_id = ?2 AND deleted_at IS NULL",
                params![book_id, edition_id],
                |r| {
                    Ok(ReadingProgressRecord {
                        book_id: r.get(0)?,
                        edition_id: r.get(1)?,
                        passage_id: r.get(2)?,
                        pdf_page_no: r.get(3)?,
                        active_mode: r.get(4)?,
                        scroll_ratio: r.get(5)?,
                        device_id: r.get(6)?,
                        updated_at: r.get(7)?,
                        deleted_at: r.get(8)?,
                        sync_state: r.get(9)?,
                    })
                },
            )
            .optional()?;
        Ok(row)
    }

    pub fn save_reading_session(
        &self,
        record: &ReadingSessionRecord,
    ) -> Result<(), DesktopCoreError> {
        let parsed: serde_json::Value = serde_json::from_str(&record.tabs_json)
            .map_err(|_| DesktopCoreError::Validation("tabs_json must be valid JSON".into()))?;
        let tabs = parsed
            .as_array()
            .ok_or_else(|| DesktopCoreError::Validation("tabs_json must be a JSON array".into()))?;
        if record.active_tab_idx < 0
            || (!tabs.is_empty() && (record.active_tab_idx as usize) >= tabs.len())
        {
            return Err(DesktopCoreError::Validation(
                "active_tab_idx out of bounds for tabs_json".into(),
            ));
        }

        let sync_state = self.effective_sync_state(&record.sync_state);
        self.conn.execute(
            "INSERT INTO reading_sessions (id, owner_user_id, name, tabs_json, active_tab_idx, is_autosave, updated_at, deleted_at, sync_state)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
             ON CONFLICT(id) DO UPDATE SET
               name = excluded.name,
               tabs_json = excluded.tabs_json,
               active_tab_idx = excluded.active_tab_idx,
               is_autosave = excluded.is_autosave,
               updated_at = excluded.updated_at,
               deleted_at = excluded.deleted_at,
               sync_state = excluded.sync_state",
            params![
                record.id,
                self.owner_user_id,
                record.name,
                record.tabs_json,
                record.active_tab_idx,
                if record.is_autosave { 1 } else { 0 },
                record.updated_at,
                record.deleted_at,
                sync_state,
            ],
        )?;
        Ok(())
    }

    pub fn get_latest_autosave_session(
        &self,
    ) -> Result<Option<ReadingSessionRecord>, DesktopCoreError> {
        let row = self
            .conn
            .query_row(
                "SELECT id, name, tabs_json, active_tab_idx, is_autosave, updated_at, deleted_at, sync_state
                 FROM reading_sessions
                 WHERE is_autosave = 1 AND deleted_at IS NULL
                 ORDER BY updated_at DESC
                 LIMIT 1",
                [],
                |r| {
                    Ok(ReadingSessionRecord {
                        id: r.get(0)?,
                        name: r.get(1)?,
                        tabs_json: r.get(2)?,
                        active_tab_idx: r.get(3)?,
                        is_autosave: r.get::<_, i64>(4)? == 1,
                        updated_at: r.get(5)?,
                        deleted_at: r.get(6)?,
                        sync_state: r.get(7)?,
                    })
                },
            )
            .optional()?;
        Ok(row)
    }

    pub fn set_ignored_book(
        &self,
        book_id: &str,
        edition_id: &str,
        ignored: bool,
        timestamp: &str,
    ) -> Result<(), DesktopCoreError> {
        let sync_state = self.effective_sync_state("pending");
        let deleted_at: Option<&str> = if ignored { None } else { Some(timestamp) };
        self.conn.execute(
            "INSERT INTO ignored_books (book_id, edition_id, owner_user_id, updated_at, deleted_at, sync_state)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(book_id, edition_id) DO UPDATE SET
               updated_at = excluded.updated_at,
               deleted_at = excluded.deleted_at,
               sync_state = excluded.sync_state",
            params![
                book_id,
                edition_id,
                self.owner_user_id,
                timestamp,
                deleted_at,
                sync_state,
            ],
        )?;
        Ok(())
    }

    pub fn list_ignored_books(&self) -> Result<Vec<IgnoredBookRecord>, DesktopCoreError> {
        let mut stmt = self.conn.prepare(
            "SELECT book_id, edition_id, updated_at, deleted_at, sync_state
             FROM ignored_books
             WHERE deleted_at IS NULL
             ORDER BY book_id, edition_id",
        )?;
        let rows = stmt
            .query_map([], |r| {
                Ok(IgnoredBookRecord {
                    book_id: r.get(0)?,
                    edition_id: r.get(1)?,
                    updated_at: r.get(2)?,
                    deleted_at: r.get(3)?,
                    sync_state: r.get(4)?,
                })
            })?
            .collect::<Result<Vec<_>, _>>()?;
        Ok(rows)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_db_path(label: &str) -> std::path::PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("maktaba_desktop_user_{label}_{nanos}.db"))
    }

    #[test]
    fn enforces_strict_guest_and_user_db_identity_isolation() {
        let path = temp_db_path("identity");
        {
            let store = LocalUserStore::open(&path, DbKind::Guest, None).unwrap();
            assert_eq!(store.db_kind(), &DbKind::Guest);
        }

        // Opening the guest DB as a signed-in user must fail closed.
        let err = LocalUserStore::open(&path, DbKind::User, Some("user-123".into()));
        assert!(matches!(err, Err(DesktopCoreError::DbIdentityMismatch { .. })));

        // Re-opening as guest succeeds.
        assert!(LocalUserStore::open(&path, DbKind::Guest, None).is_ok());

        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn persists_bookmarks_notes_tombstones_sessions_and_ignored_books() {
        let path = temp_db_path("crud");
        let store = LocalUserStore::open(&path, DbKind::Guest, None).unwrap();

        // Bookmark upsert + soft delete
        store
            .upsert_bookmark(&BookmarkRecord {
                id: "bm-1".into(),
                book_id: "sample-ur-002".into(),
                edition_id: "ed-1".into(),
                passage_id: Some("p-1".into()),
                pdf_page_no: None,
                label: Some("اہم حوالہ".into()),
                updated_at: "2026-12-24T10:00:00Z".into(),
                deleted_at: None,
                sync_state: "pending".into(), // forced to local_only for guest
            })
            .unwrap();
        let active_bm = store.list_bookmarks(Some("sample-ur-002"), false).unwrap();
        assert_eq!(active_bm.len(), 1);
        assert_eq!(active_bm[0].sync_state, "local_only");

        assert!(store
            .soft_delete_bookmark("bm-1", "2026-12-24T10:05:00Z")
            .unwrap());
        assert!(store
            .list_bookmarks(Some("sample-ur-002"), false)
            .unwrap()
            .is_empty());
        assert_eq!(
            store
                .list_bookmarks(Some("sample-ur-002"), true)
                .unwrap()
                .len(),
            1
        );

        // Note + tombstone
        store
            .upsert_note(&NoteRecord {
                id: "n-1".into(),
                book_id: "sample-ur-002".into(),
                edition_id: "ed-1".into(),
                passage_id: Some("p-1".into()),
                pdf_page_no: None,
                body_markdown: "تحقیقی نوٹ".into(),
                conflict_of_id: None,
                updated_at: "2026-12-24T10:01:00Z".into(),
                deleted_at: None,
                sync_state: "local_only".into(),
            })
            .unwrap();
        assert_eq!(store.list_notes(Some("sample-ur-002"), false).unwrap().len(), 1);
        assert!(store.soft_delete_note("n-1", "2026-12-24T10:06:00Z").unwrap());
        assert!(store.list_notes(Some("sample-ur-002"), false).unwrap().is_empty());

        // Highlight validation
        let bad_hl = store.upsert_highlight(&HighlightRecord {
            id: "hl-bad".into(),
            book_id: "sample-ur-002".into(),
            edition_id: "ed-1".into(),
            anchor_type: "unicode".into(),
            passage_id: Some("p-1".into()),
            char_start: Some(10),
            char_end: Some(5),
            pdf_page_no: None,
            pdf_rects_norm_json: None,
            color: "#ffd54f".into(),
            updated_at: "2026-12-24T10:02:00Z".into(),
            deleted_at: None,
            sync_state: "local_only".into(),
        });
        assert!(matches!(bad_hl, Err(DesktopCoreError::Validation(_))));

        // Reading progress
        store
            .upsert_reading_progress(&ReadingProgressRecord {
                book_id: "sample-ur-002".into(),
                edition_id: "ed-1".into(),
                passage_id: Some("p-2".into()),
                pdf_page_no: Some(14),
                active_mode: "unicode".into(),
                scroll_ratio: 0.45,
                device_id: "desktop-dev-1".into(),
                updated_at: "2026-12-24T10:03:00Z".into(),
                deleted_at: None,
                sync_state: "local_only".into(),
            })
            .unwrap();
        let rp = store
            .get_reading_progress("sample-ur-002", "ed-1")
            .unwrap()
            .unwrap();
        assert_eq!(rp.passage_id.as_deref(), Some("p-2"));

        // Reading session autosave
        store
            .save_reading_session(&ReadingSessionRecord {
                id: "sess-1".into(),
                name: "خودکار محفوظ".into(),
                tabs_json: r#"[{"book_id":"sample-ur-002","edition_id":"ed-1"}]"#.into(),
                active_tab_idx: 0,
                is_autosave: true,
                updated_at: "2026-12-24T10:04:00Z".into(),
                deleted_at: None,
                sync_state: "local_only".into(),
            })
            .unwrap();
        let latest = store.get_latest_autosave_session().unwrap().unwrap();
        assert_eq!(latest.id, "sess-1");

        // Guest-local ignored books
        store
            .set_ignored_book("sample-ar-001", "ed-1", true, "2026-12-24T10:05:00Z")
            .unwrap();
        assert_eq!(store.list_ignored_books().unwrap().len(), 1);
        store
            .set_ignored_book("sample-ar-001", "ed-1", false, "2026-12-24T10:06:00Z")
            .unwrap();
        assert!(store.list_ignored_books().unwrap().is_empty());

        let _ = std::fs::remove_file(&path);
    }
}
