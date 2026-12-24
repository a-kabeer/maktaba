use desktop_core::manifest::{
    Amd02AttestationInput, Amd02AttestationResult, VerifyManifestRequest, VerifyManifestResponse,
};
use desktop_core::search::{DesktopDictionaryRequest, DesktopSearchRequest};
use desktop_core::user_store::{
    BookmarkRecord, DbKind, HighlightRecord, IgnoredBookRecord, NoteRecord, ReadingProgressRecord,
    ReadingSessionRecord,
};
use desktop_core::DesktopBackend;
use std::path::Path;
use tantivy_index::dictionary::DictionaryHit;
use tantivy_index::morphology::MorphologyCandidate;
use tantivy_index::SearchResults;
use tauri::State;

#[tauri::command]
fn verify_signed_manifest(
    backend: State<'_, DesktopBackend>,
    request: VerifyManifestRequest,
) -> VerifyManifestResponse {
    backend.verify_manifest(&request)
}

#[tauri::command]
fn evaluate_amd02(
    backend: State<'_, DesktopBackend>,
    input: Amd02AttestationInput,
) -> Amd02AttestationResult {
    backend.evaluate_amd02(&input)
}

#[tauri::command]
fn init_search_engines(
    backend: State<'_, DesktopBackend>,
    passage_dir: String,
    dict_dir: String,
) -> Result<(), String> {
    backend
        .init_search_engines(Path::new(&passage_dir), Path::new(&dict_dir))
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn search_passages(
    backend: State<'_, DesktopBackend>,
    request: DesktopSearchRequest,
) -> Result<SearchResults, String> {
    backend.search_passages(&request).map_err(|e| e.to_string())
}

#[tauri::command]
fn lookup_dictionary(
    backend: State<'_, DesktopBackend>,
    request: DesktopDictionaryRequest,
) -> Result<Vec<DictionaryHit>, String> {
    backend
        .lookup_dictionary(&request)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn evaluate_morphology(
    backend: State<'_, DesktopBackend>,
    word: String,
) -> MorphologyCandidate {
    backend.evaluate_morphology(&word)
}

#[tauri::command]
fn init_user_store(
    backend: State<'_, DesktopBackend>,
    db_path: String,
    db_kind: DbKind,
    owner_user_id: Option<String>,
) -> Result<(), String> {
    backend
        .init_user_store(Path::new(&db_path), db_kind, owner_user_id)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn upsert_bookmark(
    backend: State<'_, DesktopBackend>,
    record: BookmarkRecord,
) -> Result<(), String> {
    backend.upsert_bookmark(&record).map_err(|e| e.to_string())
}

#[tauri::command]
fn list_bookmarks(
    backend: State<'_, DesktopBackend>,
    book_id: Option<String>,
    include_deleted: bool,
) -> Result<Vec<BookmarkRecord>, String> {
    backend
        .list_bookmarks(book_id.as_deref(), include_deleted)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn soft_delete_bookmark(
    backend: State<'_, DesktopBackend>,
    id: String,
    deleted_at: String,
) -> Result<bool, String> {
    backend
        .soft_delete_bookmark(&id, &deleted_at)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn upsert_note(backend: State<'_, DesktopBackend>, record: NoteRecord) -> Result<(), String> {
    backend.upsert_note(&record).map_err(|e| e.to_string())
}

#[tauri::command]
fn list_notes(
    backend: State<'_, DesktopBackend>,
    book_id: Option<String>,
    include_deleted: bool,
) -> Result<Vec<NoteRecord>, String> {
    backend
        .list_notes(book_id.as_deref(), include_deleted)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn soft_delete_note(
    backend: State<'_, DesktopBackend>,
    id: String,
    deleted_at: String,
) -> Result<bool, String> {
    backend
        .soft_delete_note(&id, &deleted_at)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn upsert_highlight(
    backend: State<'_, DesktopBackend>,
    record: HighlightRecord,
) -> Result<(), String> {
    backend.upsert_highlight(&record).map_err(|e| e.to_string())
}

#[tauri::command]
fn upsert_reading_progress(
    backend: State<'_, DesktopBackend>,
    record: ReadingProgressRecord,
) -> Result<(), String> {
    backend
        .upsert_reading_progress(&record)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn get_reading_progress(
    backend: State<'_, DesktopBackend>,
    book_id: String,
    edition_id: String,
) -> Result<Option<ReadingProgressRecord>, String> {
    backend
        .get_reading_progress(&book_id, &edition_id)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn save_reading_session(
    backend: State<'_, DesktopBackend>,
    record: ReadingSessionRecord,
) -> Result<(), String> {
    backend
        .save_reading_session(&record)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn get_latest_autosave_session(
    backend: State<'_, DesktopBackend>,
) -> Result<Option<ReadingSessionRecord>, String> {
    backend
        .get_latest_autosave_session()
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn set_ignored_book(
    backend: State<'_, DesktopBackend>,
    book_id: String,
    edition_id: String,
    ignored: bool,
    timestamp: String,
) -> Result<(), String> {
    backend
        .set_ignored_book(&book_id, &edition_id, ignored, &timestamp)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn list_ignored_books(
    backend: State<'_, DesktopBackend>,
) -> Result<Vec<IgnoredBookRecord>, String> {
    backend.list_ignored_books().map_err(|e| e.to_string())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .manage(DesktopBackend::new())
        .invoke_handler(tauri::generate_handler![
            verify_signed_manifest,
            evaluate_amd02,
            init_search_engines,
            search_passages,
            lookup_dictionary,
            evaluate_morphology,
            init_user_store,
            upsert_bookmark,
            list_bookmarks,
            soft_delete_bookmark,
            upsert_note,
            list_notes,
            soft_delete_note,
            upsert_highlight,
            upsert_reading_progress,
            get_reading_progress,
            save_reading_session,
            get_latest_autosave_session,
            set_ignored_book,
            list_ignored_books,
        ])
        .run(tauri::generate_context!())
        .expect("error while running Maktabatul Kabeer Desktop");
}
