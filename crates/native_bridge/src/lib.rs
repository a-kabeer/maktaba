use flutter_rust_bridge as _;
use std::path::Path;
use std::sync::OnceLock;
use tantivy_index::dictionary::{DictionaryHit, DictionaryIndex};
use tantivy_index::morphology::{evaluate_arabic_morphology, MorphologyCandidate};
use tantivy_index::normalizer::SearchMode;
use tantivy_index::{PassageSearchIndex, SearchHit, SearchQueryRequest};

static PASSAGE_INDEX: OnceLock<PassageSearchIndex> = OnceLock::new();
static DICT_INDEX: OnceLock<DictionaryIndex> = OnceLock::new();

/// Initialize Rust Tantivy indexes via `flutter_rust_bridge` v2 (`T-013`).
pub fn init_tantivy_engines(passage_dir: String, dict_dir: String) -> Result<(), String> {
    let p_idx = PassageSearchIndex::open_or_create(Path::new(&passage_dir))
        .map_err(|e| e.to_string())?;
    let d_idx = DictionaryIndex::open_or_create(Path::new(&dict_dir))
        .map_err(|e| e.to_string())?;

    let _ = PASSAGE_INDEX.set(p_idx);
    let _ = DICT_INDEX.set(d_idx);
    Ok(())
}

pub fn search_passages(
    query: String,
    broad_mode: bool,
    book_ids_filter: Vec<String>,
    print_verified_only: bool,
    limit: u32,
) -> Result<Vec<SearchHit>, String> {
    let idx = PASSAGE_INDEX
        .get()
        .ok_or_else(|| "PassageSearchIndex not initialized".to_string())?;
    let mode = if broad_mode {
        SearchMode::Broad
    } else {
        SearchMode::Exact
    };
    idx.search(&SearchQueryRequest {
        query,
        mode,
        book_ids_filter,
        print_verified_only,
        limit: limit as usize,
    })
    .map_err(|e| e.to_string())
}

pub fn lookup_dictionary(
    headword: String,
    broad_mode: bool,
    limit: u32,
) -> Result<Vec<DictionaryHit>, String> {
    let idx = DICT_INDEX
        .get()
        .ok_or_else(|| "DictionaryIndex not initialized".to_string())?;
    let mode = if broad_mode {
        SearchMode::Broad
    } else {
        SearchMode::Exact
    };
    idx.lookup(&headword, mode, limit as usize)
        .map_err(|e| e.to_string())
}

/// Separate Arabic morphology evaluation hook (`T-011` / Rule 5).
pub fn evaluate_morphology(word: String) -> MorphologyCandidate {
    evaluate_arabic_morphology(&word)
}
