use crate::error::DesktopCoreError;
use crate::user_store::{DbKind, LocalUserStore};
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};

/// Operating mode for Desktop account isolation (`Gate 1` / `F-115`).
///
/// In `AuthenticatedLocalOnly`, the signed-in user works inside their own
/// isolated `user_data_<user_id>.db` without merging or mutating `user_data_guest.db`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AccountMode {
    Guest,
    AuthenticatedLocalOnly,
    AuthenticatedSynced,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum GuestMigrationState {
    Initiated,
    Staged,
    Pushing,
    Verified,
    Finalized,
}

impl GuestMigrationState {
    pub fn as_str(self) -> &'static str {
        match self {
            GuestMigrationState::Initiated => "initiated",
            GuestMigrationState::Staged => "staged",
            GuestMigrationState::Pushing => "pushing",
            GuestMigrationState::Verified => "verified",
            GuestMigrationState::Finalized => "finalized",
        }
    }

    pub fn from_str(raw: &str) -> Result<Self, DesktopCoreError> {
        match raw {
            "initiated" => Ok(GuestMigrationState::Initiated),
            "staged" => Ok(GuestMigrationState::Staged),
            "pushing" => Ok(GuestMigrationState::Pushing),
            "verified" => Ok(GuestMigrationState::Verified),
            "finalized" => Ok(GuestMigrationState::Finalized),
            other => Err(DesktopCoreError::Validation(format!(
                "invalid guest migration state: {other}"
            ))),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MigrationRowStatus {
    Staged,
    Pushed,
    Acked,
    Failed,
}

impl MigrationRowStatus {
    pub fn as_str(self) -> &'static str {
        match self {
            MigrationRowStatus::Staged => "staged",
            MigrationRowStatus::Pushed => "pushed",
            MigrationRowStatus::Acked => "acked",
            MigrationRowStatus::Failed => "failed",
        }
    }

    pub fn from_str(raw: &str) -> Result<Self, DesktopCoreError> {
        match raw {
            "staged" => Ok(MigrationRowStatus::Staged),
            "pushed" => Ok(MigrationRowStatus::Pushed),
            "acked" => Ok(MigrationRowStatus::Acked),
            "failed" => Ok(MigrationRowStatus::Failed),
            other => Err(DesktopCoreError::Validation(format!(
                "invalid migration row status: {other}"
            ))),
        }
    }
}

/// Resolves strictly isolated per-account SQLite paths for Desktop.
#[derive(Debug, Clone)]
pub struct AccountDatabasePaths {
    users_dir: PathBuf,
}

impl AccountDatabasePaths {
    pub fn new(users_dir: impl Into<PathBuf>) -> Self {
        Self {
            users_dir: users_dir.into(),
        }
    }

    pub fn guest_db_path(&self) -> PathBuf {
        self.users_dir.join("user_data_guest.db")
    }

    pub fn journal_db_path(&self) -> PathBuf {
        self.users_dir.join("guest_migration_journal.db")
    }

    pub fn user_db_path(&self, user_id: &str) -> Result<PathBuf, DesktopCoreError> {
        let trimmed = user_id.trim();
        if trimmed.is_empty() {
            return Err(DesktopCoreError::Validation(
                "user_id must not be empty".into(),
            ));
        }
        let sanitized: String = trimmed
            .chars()
            .map(|c| {
                if c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-') {
                    c
                } else {
                    '_'
                }
            })
            .collect();
        if sanitized.is_empty() || sanitized == "." || sanitized == ".." {
            return Err(DesktopCoreError::Validation(
                "user_id contains no valid filename characters".into(),
            ));
        }
        Ok(self.users_dir.join(format!("user_data_{sanitized}.db")))
    }

    pub fn open_for_mode(
        &self,
        mode: AccountMode,
        owner_user_id: Option<&str>,
    ) -> Result<LocalUserStore, DesktopCoreError> {
        match mode {
            AccountMode::Guest => LocalUserStore::open(&self.guest_db_path(), DbKind::Guest, None),
            AccountMode::AuthenticatedLocalOnly | AccountMode::AuthenticatedSynced => {
                let uid = owner_user_id.ok_or_else(|| {
                    DesktopCoreError::Validation(
                        "authenticated mode requires a non-empty owner_user_id".into(),
                    )
                })?;
                let path = self.user_db_path(uid)?;
                LocalUserStore::open(&path, DbKind::User, Some(uid.to_string()))
            }
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct GuestEntityRecord {
    pub entity_type: String,
    pub id: String,
    pub owner_user_id: Option<String>,
    pub parent_workspace_id: Option<String>,
    pub ref_entity_id: Option<String>,
    pub ref_item_type: Option<String>,
    pub conflict_of_id: Option<String>,
    pub payload_json: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PersistedMigrationRun {
    pub migration_id: String,
    pub target_user_id: String,
    pub state: GuestMigrationState,
    pub created_at: String,
    pub updated_at: String,
    pub finalized_at: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct JournalRow {
    pub migration_id: String,
    pub target_user_id: String,
    pub source_entity_type: String,
    pub source_entity_id: String,
    pub target_entity_id: String,
    pub change_id: String,
    pub remapped_parent_workspace_id: Option<String>,
    pub remapped_ref_entity_id: Option<String>,
    pub remapped_conflict_of_id: Option<String>,
    pub payload_json: String,
    pub status: MigrationRowStatus,
    pub server_revision: Option<i64>,
    pub updated_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SyncPushBatchItem {
    pub change_id: String,
    pub entity_type: String,
    pub entity_id: String,
    pub payload_json: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SyncPushBatchResponse {
    pub accepted_change_ids: Vec<String>,
    pub current_revision: i64,
}

pub trait MigrationSyncTransport {
    fn push(&mut self, batch: &[SyncPushBatchItem]) -> Result<SyncPushBatchResponse, String>;
}

const JOURNAL_SCHEMA_SQL: &str = r#"
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;

CREATE TABLE IF NOT EXISTS guest_migration_runs (
  migration_id   TEXT PRIMARY KEY,
  target_user_id TEXT NOT NULL,
  state          TEXT NOT NULL CHECK (state IN ('initiated','staged','pushing','verified','finalized')),
  created_at     TEXT NOT NULL,
  updated_at     TEXT NOT NULL,
  finalized_at   TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_gmr_user_state
  ON guest_migration_runs(target_user_id, state);

CREATE TABLE IF NOT EXISTS guest_migration_journal (
  migration_id                 TEXT NOT NULL,
  target_user_id               TEXT NOT NULL,
  source_entity_type           TEXT NOT NULL,
  source_entity_id             TEXT NOT NULL,
  target_entity_id             TEXT NOT NULL,
  change_id                    TEXT NOT NULL UNIQUE,
  remapped_parent_workspace_id TEXT NULL,
  remapped_ref_entity_id       TEXT NULL,
  remapped_conflict_of_id      TEXT NULL,
  payload_json                 TEXT NOT NULL,
  status                       TEXT NOT NULL CHECK (status IN ('staged','pushed','acked','failed')),
  server_revision              INTEGER NULL,
  updated_at                   TEXT NOT NULL,
  PRIMARY KEY (migration_id, source_entity_type, source_entity_id),
  FOREIGN KEY (migration_id) REFERENCES guest_migration_runs(migration_id)
);
CREATE INDEX IF NOT EXISTS idx_gmj_migration_status
  ON guest_migration_journal(migration_id, status);
"#;

/// Durable SQLite journal for crash-safe Desktop guest-to-account migration (`F-115`).
pub struct GuestMigrationJournalStore {
    conn: Connection,
}

impl GuestMigrationJournalStore {
    pub fn open(path: &Path) -> Result<Self, DesktopCoreError> {
        if let Some(parent) = path.parent() {
            if !parent.as_os_str().is_empty() {
                let _ = std::fs::create_dir_all(parent);
            }
        }
        let conn = Connection::open(path)?;
        conn.execute_batch(JOURNAL_SCHEMA_SQL)?;
        Ok(Self { conn })
    }

    pub fn open_in_memory() -> Result<Self, DesktopCoreError> {
        let conn = Connection::open_in_memory()?;
        conn.execute_batch(JOURNAL_SCHEMA_SQL)?;
        Ok(Self { conn })
    }

    pub fn get_active_run(
        &self,
        target_user_id: &str,
    ) -> Result<Option<PersistedMigrationRun>, DesktopCoreError> {
        let row = self
            .conn
            .query_row(
                "SELECT migration_id, target_user_id, state, created_at, updated_at, finalized_at
                 FROM guest_migration_runs
                 WHERE target_user_id = ?1 AND state != 'finalized'
                 ORDER BY created_at DESC
                 LIMIT 1",
                params![target_user_id],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, String>(4)?,
                        r.get::<_, Option<String>>(5)?,
                    ))
                },
            )
            .optional()?;

        match row {
            Some((migration_id, target_user_id, state_str, created_at, updated_at, finalized_at)) => {
                Ok(Some(PersistedMigrationRun {
                    migration_id,
                    target_user_id,
                    state: GuestMigrationState::from_str(&state_str)?,
                    created_at,
                    updated_at,
                    finalized_at,
                }))
            }
            None => Ok(None),
        }
    }

    pub fn create_run(
        &self,
        migration_id: &str,
        target_user_id: &str,
        state: GuestMigrationState,
        now_iso: &str,
    ) -> Result<(), DesktopCoreError> {
        self.conn.execute(
            "INSERT INTO guest_migration_runs (migration_id, target_user_id, state, created_at, updated_at, finalized_at)
             VALUES (?1, ?2, ?3, ?4, ?4, NULL)",
            params![migration_id, target_user_id, state.as_str(), now_iso],
        )?;
        Ok(())
    }

    pub fn update_run_state(
        &self,
        migration_id: &str,
        state: GuestMigrationState,
        now_iso: &str,
        finalized_at: Option<&str>,
    ) -> Result<(), DesktopCoreError> {
        self.conn.execute(
            "UPDATE guest_migration_runs
             SET state = ?1, updated_at = ?2, finalized_at = COALESCE(?3, finalized_at)
             WHERE migration_id = ?4",
            params![state.as_str(), now_iso, finalized_at, migration_id],
        )?;
        Ok(())
    }

    pub fn insert_journal_rows(&mut self, rows: &[JournalRow]) -> Result<(), DesktopCoreError> {
        if rows.is_empty() {
            return Ok(());
        }
        let tx = self.conn.transaction()?;
        for row in rows {
            tx.execute(
                "INSERT INTO guest_migration_journal (
                    migration_id, target_user_id, source_entity_type, source_entity_id,
                    target_entity_id, change_id, remapped_parent_workspace_id,
                    remapped_ref_entity_id, remapped_conflict_of_id, payload_json,
                    status, server_revision, updated_at
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)",
                params![
                    row.migration_id,
                    row.target_user_id,
                    row.source_entity_type,
                    row.source_entity_id,
                    row.target_entity_id,
                    row.change_id,
                    row.remapped_parent_workspace_id,
                    row.remapped_ref_entity_id,
                    row.remapped_conflict_of_id,
                    row.payload_json,
                    row.status.as_str(),
                    row.server_revision,
                    row.updated_at,
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn list_journal_rows(&self, migration_id: &str) -> Result<Vec<JournalRow>, DesktopCoreError> {
        let mut stmt = self.conn.prepare(
            "SELECT migration_id, target_user_id, source_entity_type, source_entity_id,
                    target_entity_id, change_id, remapped_parent_workspace_id,
                    remapped_ref_entity_id, remapped_conflict_of_id, payload_json,
                    status, server_revision, updated_at
             FROM guest_migration_journal
             WHERE migration_id = ?1
             ORDER BY rowid ASC",
        )?;
        let raw_rows = stmt
            .query_map(params![migration_id], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, String>(5)?,
                    r.get::<_, Option<String>>(6)?,
                    r.get::<_, Option<String>>(7)?,
                    r.get::<_, Option<String>>(8)?,
                    r.get::<_, String>(9)?,
                    r.get::<_, String>(10)?,
                    r.get::<_, Option<i64>>(11)?,
                    r.get::<_, String>(12)?,
                ))
            })?
            .collect::<Result<Vec<_>, _>>()?;

        let mut out = Vec::with_capacity(raw_rows.len());
        for r in raw_rows {
            out.push(JournalRow {
                migration_id: r.0,
                target_user_id: r.1,
                source_entity_type: r.2,
                source_entity_id: r.3,
                target_entity_id: r.4,
                change_id: r.5,
                remapped_parent_workspace_id: r.6,
                remapped_ref_entity_id: r.7,
                remapped_conflict_of_id: r.8,
                payload_json: r.9,
                status: MigrationRowStatus::from_str(&r.10)?,
                server_revision: r.11,
                updated_at: r.12,
            });
        }
        Ok(out)
    }

    pub fn mark_rows_pushed(
        &mut self,
        migration_id: &str,
        change_ids: &[String],
        now_iso: &str,
    ) -> Result<(), DesktopCoreError> {
        let tx = self.conn.transaction()?;
        for cid in change_ids {
            tx.execute(
                "UPDATE guest_migration_journal
                 SET status = 'pushed', updated_at = ?1
                 WHERE migration_id = ?2 AND change_id = ?3 AND status != 'acked'",
                params![now_iso, migration_id, cid],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn mark_row_acked(
        &self,
        migration_id: &str,
        change_id: &str,
        server_revision: i64,
        now_iso: &str,
    ) -> Result<(), DesktopCoreError> {
        self.conn.execute(
            "UPDATE guest_migration_journal
             SET status = 'acked', server_revision = ?1, updated_at = ?2
             WHERE migration_id = ?3 AND change_id = ?4",
            params![server_revision, now_iso, migration_id, change_id],
        )?;
        Ok(())
    }

    pub fn mark_row_failed(
        &self,
        migration_id: &str,
        change_id: &str,
        now_iso: &str,
    ) -> Result<(), DesktopCoreError> {
        self.conn.execute(
            "UPDATE guest_migration_journal
             SET status = 'failed', updated_at = ?1
             WHERE migration_id = ?2 AND change_id = ?3 AND status != 'acked'",
            params![now_iso, migration_id, change_id],
        )?;
        Ok(())
    }
}

/// Topological staging (`P0-3`, `P0-4`):
/// 1. Enforces strict guest-only gate (`owner_user_id.is_none()`).
/// 2. Remaps colliding parent UUIDs first, then rewrites `conflict_of_id` and child `workspace_items` FKs.
pub fn stage_guest_records<F>(
    migration_id: &str,
    target_user_id: &str,
    guest_records: &[GuestEntityRecord],
    existing_target_ids: &HashSet<String>,
    now_iso: &str,
    mut next_uuid: F,
) -> Result<Vec<JournalRow>, DesktopCoreError>
where
    F: FnMut() -> String,
{
    for rec in guest_records {
        if let Some(owner) = &rec.owner_user_id {
            return Err(DesktopCoreError::Validation(format!(
                "strict guest gate violation: {}:{} has non-null owner_user_id={owner}",
                rec.entity_type, rec.id
            )));
        }
    }

    let mut id_map: HashMap<String, String> = HashMap::new();
    let parents: Vec<&GuestEntityRecord> = guest_records
        .iter()
        .filter(|r| r.entity_type != "workspace_items")
        .collect();
    let children: Vec<&GuestEntityRecord> = guest_records
        .iter()
        .filter(|r| r.entity_type == "workspace_items")
        .collect();

    for p in &parents {
        let key = format!("{}:{}", p.entity_type, p.id);
        id_map.entry(key).or_insert_with(|| {
            if existing_target_ids.contains(&p.id) {
                next_uuid()
            } else {
                p.id.clone()
            }
        });
    }

    let mut rows = Vec::with_capacity(guest_records.len());

    for p in parents {
        let target_id = id_map
            .get(&format!("{}:{}", p.entity_type, p.id))
            .cloned()
            .unwrap_or_else(|| p.id.clone());
        let remapped_conflict = p.conflict_of_id.as_ref().map(|cid| {
            id_map
                .get(&format!("{}:{}", p.entity_type, cid))
                .cloned()
                .unwrap_or_else(|| cid.clone())
        });

        rows.push(JournalRow {
            migration_id: migration_id.to_string(),
            target_user_id: target_user_id.to_string(),
            source_entity_type: p.entity_type.clone(),
            source_entity_id: p.id.clone(),
            target_entity_id: target_id,
            change_id: next_uuid(),
            remapped_parent_workspace_id: None,
            remapped_ref_entity_id: None,
            remapped_conflict_of_id: remapped_conflict,
            payload_json: p.payload_json.clone(),
            status: MigrationRowStatus::Staged,
            server_revision: None,
            updated_at: now_iso.to_string(),
        });
    }

    for c in children {
        let target_id = if existing_target_ids.contains(&c.id) {
            next_uuid()
        } else {
            c.id.clone()
        };
        let remapped_ws = c.parent_workspace_id.as_ref().map(|ws| {
            id_map
                .get(&format!("research_workspaces:{ws}"))
                .cloned()
                .unwrap_or_else(|| ws.clone())
        });
        let remapped_ref = match (&c.ref_entity_id, &c.ref_item_type) {
            (Some(ref_id), Some(ref_type)) => Some(
                id_map
                    .get(&format!("{ref_type}:{ref_id}"))
                    .cloned()
                    .unwrap_or_else(|| ref_id.clone()),
            ),
            (Some(ref_id), None) => Some(ref_id.clone()),
            _ => None,
        };

        rows.push(JournalRow {
            migration_id: migration_id.to_string(),
            target_user_id: target_user_id.to_string(),
            source_entity_type: c.entity_type.clone(),
            source_entity_id: c.id.clone(),
            target_entity_id: target_id,
            change_id: next_uuid(),
            remapped_parent_workspace_id: remapped_ws,
            remapped_ref_entity_id: remapped_ref,
            remapped_conflict_of_id: None,
            payload_json: c.payload_json.clone(),
            status: MigrationRowStatus::Staged,
            server_revision: None,
            updated_at: now_iso.to_string(),
        });
    }

    Ok(rows)
}

/// Returns true only when 100% of journal rows are acknowledged with a server revision (`P0-3`).
pub fn can_finalize_cleanup(rows: &[JournalRow]) -> bool {
    rows.iter()
        .all(|r| r.status == MigrationRowStatus::Acked && r.server_revision.is_some())
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct GuestMigrationExecutionResult {
    pub migration_id: String,
    pub state: GuestMigrationState,
    pub total_rows: usize,
    pub acked_rows: usize,
    pub failed_rows: usize,
    pub resumed_from_existing_run: bool,
    pub guest_db_finalized: bool,
}

/// Executes or resumes a crash-safe Guest-to-Single-Account migration run.
pub fn execute_guest_migration<T, F>(
    journal: &mut GuestMigrationJournalStore,
    transport: &mut T,
    target_user_id: &str,
    guest_records: &[GuestEntityRecord],
    existing_target_ids: &HashSet<String>,
    batch_size: usize,
    now_iso: &str,
    mut next_uuid: F,
) -> Result<GuestMigrationExecutionResult, DesktopCoreError>
where
    T: MigrationSyncTransport,
    F: FnMut() -> String,
{
    let active_run = journal.get_active_run(target_user_id)?;
    let resumed = active_run.is_some();
    let migration_id = match active_run {
        Some(run) => run.migration_id,
        None => {
            let id = next_uuid();
            journal.create_run(&id, target_user_id, GuestMigrationState::Initiated, now_iso)?;
            let staged = stage_guest_records(
                &id,
                target_user_id,
                guest_records,
                existing_target_ids,
                now_iso,
                next_uuid,
            )?;
            journal.insert_journal_rows(&staged)?;
            journal.update_run_state(&id, GuestMigrationState::Staged, now_iso, None)?;
            id
        }
    };

    journal.update_run_state(&migration_id, GuestMigrationState::Pushing, now_iso, None)?;

    let all_rows = journal.list_journal_rows(&migration_id)?;
    let pending: Vec<JournalRow> = all_rows
        .into_iter()
        .filter(|r| r.status != MigrationRowStatus::Acked)
        .collect();

    let chunk_size = batch_size.max(1);
    for chunk in pending.chunks(chunk_size) {
        let change_ids: Vec<String> = chunk.iter().map(|r| r.change_id.clone()).collect();
        journal.mark_rows_pushed(&migration_id, &change_ids, now_iso)?;

        let batch: Vec<SyncPushBatchItem> = chunk
            .iter()
            .map(|r| SyncPushBatchItem {
                change_id: r.change_id.clone(),
                entity_type: r.source_entity_type.clone(),
                entity_id: r.target_entity_id.clone(),
                payload_json: r.payload_json.clone(),
            })
            .collect();

        let response = transport
            .push(&batch)
            .map_err(|e| DesktopCoreError::Validation(format!("sync push failed: {e}")))?;

        let acked: HashSet<String> = response.accepted_change_ids.into_iter().collect();
        for row in chunk {
            if acked.contains(&row.change_id) {
                journal.mark_row_acked(
                    &migration_id,
                    &row.change_id,
                    response.current_revision,
                    now_iso,
                )?;
            } else {
                journal.mark_row_failed(&migration_id, &row.change_id, now_iso)?;
            }
        }
    }

    let final_rows = journal.list_journal_rows(&migration_id)?;
    let acked_rows = final_rows
        .iter()
        .filter(|r| r.status == MigrationRowStatus::Acked)
        .count();
    let failed_rows = final_rows
        .iter()
        .filter(|r| r.status == MigrationRowStatus::Failed)
        .count();

    if !can_finalize_cleanup(&final_rows) {
        return Ok(GuestMigrationExecutionResult {
            migration_id,
            state: GuestMigrationState::Pushing,
            total_rows: final_rows.len(),
            acked_rows,
            failed_rows,
            resumed_from_existing_run: resumed,
            guest_db_finalized: false,
        });
    }

    journal.update_run_state(&migration_id, GuestMigrationState::Verified, now_iso, None)?;
    journal.update_run_state(
        &migration_id,
        GuestMigrationState::Finalized,
        now_iso,
        Some(now_iso),
    )?;

    Ok(GuestMigrationExecutionResult {
        migration_id,
        state: GuestMigrationState::Finalized,
        total_rows: final_rows.len(),
        acked_rows,
        failed_rows,
        resumed_from_existing_run: resumed,
        guest_db_finalized: true,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::user_store::BookmarkRecord;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn unique_temp_dir(label: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("maktaba_gate1_{label}_{nanos}"))
    }

    struct MockTransport {
        crash_on_call: Option<usize>,
        reject_ids: HashSet<String>,
        calls: usize,
        rev: i64,
        ledger: HashMap<String, SyncPushBatchItem>,
    }

    impl MockTransport {
        fn new() -> Self {
            Self {
                crash_on_call: None,
                reject_ids: HashSet::new(),
                calls: 0,
                rev: 10,
                ledger: HashMap::new(),
            }
        }
    }

    impl MigrationSyncTransport for MockTransport {
        fn push(&mut self, batch: &[SyncPushBatchItem]) -> Result<SyncPushBatchResponse, String> {
            self.calls += 1;
            if self.crash_on_call == Some(self.calls) {
                return Err("simulated mid-push crash".into());
            }
            let mut accepted = Vec::new();
            for item in batch {
                if !self.reject_ids.contains(&item.change_id) {
                    self.ledger
                        .entry(item.change_id.clone())
                        .or_insert_with(|| item.clone());
                    accepted.push(item.change_id.clone());
                }
            }
            self.rev += 1;
            Ok(SyncPushBatchResponse {
                accepted_change_ids: accepted,
                current_revision: self.rev,
            })
        }
    }

    #[test]
    fn enforces_authenticated_local_only_isolation_without_touching_guest_db() {
        let dir = unique_temp_dir("isolation");
        let paths = AccountDatabasePaths::new(&dir);

        let guest = paths.open_for_mode(AccountMode::Guest, None).unwrap();
        guest
            .upsert_bookmark(&BookmarkRecord {
                id: "bm-guest".into(),
                book_id: "sample-ur-002".into(),
                edition_id: "ed-1".into(),
                passage_id: Some("p-1".into()),
                pdf_page_no: None,
                label: Some("مہمان".into()),
                updated_at: "2026-12-24T10:00:00Z".into(),
                deleted_at: None,
                sync_state: "local_only".into(),
            })
            .unwrap();
        drop(guest);

        let user_local = paths
            .open_for_mode(AccountMode::AuthenticatedLocalOnly, Some("user-1"))
            .unwrap();
        assert!(user_local.list_bookmarks(None, false).unwrap().is_empty());
        drop(user_local);

        // Opening guest DB as user fails closed.
        let mismatch = LocalUserStore::open(
            &paths.guest_db_path(),
            DbKind::User,
            Some("user-1".into()),
        );
        assert!(matches!(
            mismatch,
            Err(DesktopCoreError::DbIdentityMismatch { .. })
        ));

        // Guest DB remains completely intact.
        let guest_again = paths.open_for_mode(AccountMode::Guest, None).unwrap();
        assert_eq!(guest_again.list_bookmarks(None, false).unwrap().len(), 1);
        drop(guest_again);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn resumes_after_mid_push_crash_reusing_exact_change_ids() {
        let dir = unique_temp_dir("crash_resume");
        let journal_path = dir.join("guest_migration_journal.db");
        let mut journal = GuestMigrationJournalStore::open(&journal_path).unwrap();

        let records = vec![
            GuestEntityRecord {
                entity_type: "bookmarks".into(),
                id: "bm-1".into(),
                owner_user_id: None,
                parent_workspace_id: None,
                ref_entity_id: None,
                ref_item_type: None,
                conflict_of_id: None,
                payload_json: r#"{"id":"bm-1"}"#.into(),
            },
            GuestEntityRecord {
                entity_type: "notes".into(),
                id: "note-1".into(),
                owner_user_id: None,
                parent_workspace_id: None,
                ref_entity_id: None,
                ref_item_type: None,
                conflict_of_id: None,
                payload_json: r#"{"id":"note-1"}"#.into(),
            },
        ];

        let mut seq = 0usize;
        let mut next_id = || {
            seq += 1;
            format!("uuid-{seq}")
        };

        let mut transport = MockTransport::new();
        transport.crash_on_call = Some(2);

        let err = execute_guest_migration(
            &mut journal,
            &mut transport,
            "user-42",
            &records,
            &HashSet::new(),
            1,
            "2026-12-24T12:00:00Z",
            &mut next_id,
        );
        assert!(err.is_err());

        let active = journal.get_active_run("user-42").unwrap().unwrap();
        assert_eq!(active.state, GuestMigrationState::Pushing);
        let mid_rows = journal.list_journal_rows(&active.migration_id).unwrap();
        let original_change_ids: Vec<String> =
            mid_rows.iter().map(|r| r.change_id.clone()).collect();
        drop(journal);

        // Reopen journal after simulated restart and resume.
        let mut reopened = GuestMigrationJournalStore::open(&journal_path).unwrap();
        transport.crash_on_call = None;

        let res = execute_guest_migration(
            &mut reopened,
            &mut transport,
            "user-42",
            &records,
            &HashSet::new(),
            1,
            "2026-12-24T12:01:00Z",
            &mut next_id,
        )
        .unwrap();

        assert!(res.resumed_from_existing_run);
        assert_eq!(res.state, GuestMigrationState::Finalized);
        assert!(res.guest_db_finalized);
        assert_eq!(res.acked_rows, 2);
        assert_eq!(transport.ledger.len(), 2);

        let final_rows = reopened.list_journal_rows(&res.migration_id).unwrap();
        let final_change_ids: Vec<String> =
            final_rows.iter().map(|r| r.change_id.clone()).collect();
        assert_eq!(final_change_ids, original_change_ids);

        drop(reopened);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn remaps_colliding_uuids_topologically_and_rejects_non_guest_rows() {
        let mut existing = HashSet::new();
        existing.insert("ws-1".to_string());
        existing.insert("note-1".to_string());

        let records = vec![
            GuestEntityRecord {
                entity_type: "research_workspaces".into(),
                id: "ws-1".into(),
                owner_user_id: None,
                parent_workspace_id: None,
                ref_entity_id: None,
                ref_item_type: None,
                conflict_of_id: None,
                payload_json: "{}".into(),
            },
            GuestEntityRecord {
                entity_type: "notes".into(),
                id: "note-1".into(),
                owner_user_id: None,
                parent_workspace_id: None,
                ref_entity_id: None,
                ref_item_type: None,
                conflict_of_id: None,
                payload_json: "{}".into(),
            },
            GuestEntityRecord {
                entity_type: "workspace_items".into(),
                id: "wi-1".into(),
                owner_user_id: None,
                parent_workspace_id: Some("ws-1".into()),
                ref_entity_id: Some("note-1".into()),
                ref_item_type: Some("notes".into()),
                conflict_of_id: None,
                payload_json: "{}".into(),
            },
        ];

        let mut seq = 0usize;
        let staged = stage_guest_records(
            "mig-1",
            "user-9",
            &records,
            &existing,
            "2026-12-24T12:00:00Z",
            || {
                seq += 1;
                format!("new-{seq}")
            },
        )
        .unwrap();

        let ws_row = staged
            .iter()
            .find(|r| r.source_entity_type == "research_workspaces")
            .unwrap();
        let note_row = staged
            .iter()
            .find(|r| r.source_entity_type == "notes")
            .unwrap();
        let child_row = staged
            .iter()
            .find(|r| r.source_entity_type == "workspace_items")
            .unwrap();

        assert_ne!(ws_row.target_entity_id, "ws-1");
        assert_ne!(note_row.target_entity_id, "note-1");
        assert_eq!(
            child_row.remapped_parent_workspace_id.as_deref(),
            Some(ws_row.target_entity_id.as_str())
        );
        assert_eq!(
            child_row.remapped_ref_entity_id.as_deref(),
            Some(note_row.target_entity_id.as_str())
        );

        // Strict guest gate rejects non-null owner_user_id.
        let tainted = vec![GuestEntityRecord {
            entity_type: "bookmarks".into(),
            id: "bm-bad".into(),
            owner_user_id: Some("other-user".into()),
            parent_workspace_id: None,
            ref_entity_id: None,
            ref_item_type: None,
            conflict_of_id: None,
            payload_json: "{}".into(),
        }];
        let err = stage_guest_records(
            "mig-2",
            "user-9",
            &tainted,
            &HashSet::new(),
            "2026-12-24T12:00:00Z",
            || "x".into(),
        );
        assert!(matches!(err, Err(DesktopCoreError::Validation(_))));
    }

    #[test]
    fn refuses_finalization_when_any_row_fails_server_ack() {
        let mut journal = GuestMigrationJournalStore::open_in_memory().unwrap();
        let records = vec![GuestEntityRecord {
            entity_type: "bookmarks".into(),
            id: "bm-1".into(),
            owner_user_id: None,
            parent_workspace_id: None,
            ref_entity_id: None,
            ref_item_type: None,
            conflict_of_id: None,
            payload_json: "{}".into(),
        }];

        let mut seq = 0usize;
        let mut transport = MockTransport::new();
        transport.reject_ids.insert("id-2".into());

        let res = execute_guest_migration(
            &mut journal,
            &mut transport,
            "user-5",
            &records,
            &HashSet::new(),
            10,
            "2026-12-24T12:00:00Z",
            || {
                seq += 1;
                format!("id-{seq}")
            },
        )
        .unwrap();

        assert!(!res.guest_db_finalized);
        assert_eq!(res.state, GuestMigrationState::Pushing);
        assert_eq!(res.failed_rows, 1);
    }
}
