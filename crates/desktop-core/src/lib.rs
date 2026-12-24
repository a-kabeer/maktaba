pub mod error;
pub mod manifest;
pub mod migration;
pub mod search;
pub mod user_store;

use crate::error::DesktopCoreError;
use crate::manifest::{
    evaluate_amd02, verify_signed_manifest, Amd02AttestationInput, Amd02AttestationResult,
    VerifyManifestRequest, VerifyManifestResponse,
};
use crate::search::{
    evaluate_morphology, DesktopDictionaryRequest, DesktopSearchEngines, DesktopSearchRequest,
};
use crate::user_store::{
    BookmarkRecord, DbKind, HighlightRecord, IgnoredBookRecord, LocalUserStore, NoteRecord,
    ReadingProgressRecord, ReadingSessionRecord,
};
use std::path::Path;
use std::sync::Mutex;
use tantivy_index::dictionary::DictionaryHit;
use tantivy_index::morphology::MorphologyCandidate;
use tantivy_index::SearchResults;

/// Thread-safe Desktop backend state shared across Tauri 2 IPC commands.
#[derive(Default)]
pub struct DesktopBackend {
    search: Mutex<Option<DesktopSearchEngines>>,
    user_store: Mutex<Option<LocalUserStore>>,
}

impl DesktopBackend {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn verify_manifest(&self, req: &VerifyManifestRequest) -> VerifyManifestResponse {
        verify_signed_manifest(req)
    }

    pub fn evaluate_amd02(&self, input: &Amd02AttestationInput) -> Amd02AttestationResult {
        evaluate_amd02(input)
    }

    pub fn init_search_engines(
        &self,
        passage_dir: &Path,
        dict_dir: &Path,
    ) -> Result<(), DesktopCoreError> {
        let engines = DesktopSearchEngines::open_or_create(passage_dir, dict_dir)?;
        let mut guard = self
            .search
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        *guard = Some(engines);
        Ok(())
    }

    pub fn search_passages(
        &self,
        req: &DesktopSearchRequest,
    ) -> Result<SearchResults, DesktopCoreError> {
        let guard = self
            .search
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let engines = guard
            .as_ref()
            .ok_or(DesktopCoreError::SearchNotInitialized)?;
        engines.search_passages(req)
    }

    pub fn lookup_dictionary(
        &self,
        req: &DesktopDictionaryRequest,
    ) -> Result<Vec<DictionaryHit>, DesktopCoreError> {
        let guard = self
            .search
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let engines = guard
            .as_ref()
            .ok_or(DesktopCoreError::SearchNotInitialized)?;
        engines.lookup_dictionary(req)
    }

    pub fn evaluate_morphology(&self, word: &str) -> MorphologyCandidate {
        evaluate_morphology(word)
    }

    pub fn init_user_store(
        &self,
        db_path: &Path,
        db_kind: DbKind,
        owner_user_id: Option<String>,
    ) -> Result<(), DesktopCoreError> {
        let store = LocalUserStore::open(db_path, db_kind, owner_user_id)?;
        let mut guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        *guard = Some(store);
        Ok(())
    }

    pub fn upsert_bookmark(&self, record: &BookmarkRecord) -> Result<(), DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.upsert_bookmark(record)
    }

    pub fn list_bookmarks(
        &self,
        book_id: Option<&str>,
        include_deleted: bool,
    ) -> Result<Vec<BookmarkRecord>, DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.list_bookmarks(book_id, include_deleted)
    }

    pub fn soft_delete_bookmark(
        &self,
        id: &str,
        deleted_at: &str,
    ) -> Result<bool, DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.soft_delete_bookmark(id, deleted_at)
    }

    pub fn upsert_note(&self, record: &NoteRecord) -> Result<(), DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.upsert_note(record)
    }

    pub fn list_notes(
        &self,
        book_id: Option<&str>,
        include_deleted: bool,
    ) -> Result<Vec<NoteRecord>, DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.list_notes(book_id, include_deleted)
    }

    pub fn soft_delete_note(&self, id: &str, deleted_at: &str) -> Result<bool, DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.soft_delete_note(id, deleted_at)
    }

    pub fn upsert_highlight(&self, record: &HighlightRecord) -> Result<(), DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.upsert_highlight(record)
    }

    pub fn upsert_reading_progress(
        &self,
        record: &ReadingProgressRecord,
    ) -> Result<(), DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.upsert_reading_progress(record)
    }

    pub fn get_reading_progress(
        &self,
        book_id: &str,
        edition_id: &str,
    ) -> Result<Option<ReadingProgressRecord>, DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.get_reading_progress(book_id, edition_id)
    }

    pub fn save_reading_session(
        &self,
        record: &ReadingSessionRecord,
    ) -> Result<(), DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.save_reading_session(record)
    }

    pub fn get_latest_autosave_session(
        &self,
    ) -> Result<Option<ReadingSessionRecord>, DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.get_latest_autosave_session()
    }

    pub fn set_ignored_book(
        &self,
        book_id: &str,
        edition_id: &str,
        ignored: bool,
        timestamp: &str,
    ) -> Result<(), DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.set_ignored_book(book_id, edition_id, ignored, timestamp)
    }

    pub fn list_ignored_books(&self) -> Result<Vec<IgnoredBookRecord>, DesktopCoreError> {
        let guard = self
            .user_store
            .lock()
            .map_err(|_| DesktopCoreError::LockPoisoned)?;
        let store = guard
            .as_ref()
            .ok_or(DesktopCoreError::UserStoreNotInitialized)?;
        store.list_ignored_books()
    }
}
