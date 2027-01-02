use std::path::Path;

use tantivy_index::dictionary::DictionaryIndex;
use tantivy_index::morphology::evaluate_arabic_morphology;
use tantivy_index::normalizer::SearchMode;
use tantivy_index::{PassageSearchIndex, SearchQueryRequest};

use crate::{DICT_INDEX, PASSAGE_INDEX};

/// Stable passage-search data transfer object exposed to Dart.
#[derive(Debug, Clone)]
pub struct SearchHitDto {
    pub book_id: String,
    pub passage_id: String,
    pub body_display: String,
    pub score: f32,
}

/// Stable dictionary-search data transfer object exposed to Dart.
#[derive(Debug, Clone)]
pub struct DictionaryHitDto {
    pub entry_id: String,
    pub book_id: String,
    pub passage_id: String,
    pub headword_display: String,
    pub root_ar: Option<String>,
    pub score: f32,
}

/// Arabic morphology result exposed to Dart without leaking the search crate type.
#[derive(Debug, Clone)]
pub struct MorphologyCandidateDto {
    pub surface: String,
    pub stripped_stem: String,
}

/// Open the local Tantivy indexes once for the current process.
pub fn init_tantivy_engines(passage_dir: String, dict_dir: String) -> Result<(), String> {
    let passage_index = PassageSearchIndex::open_or_create(Path::new(&passage_dir))
        .map_err(|error| error.to_string())?;
    let dictionary_index =
        DictionaryIndex::open_or_create(Path::new(&dict_dir)).map_err(|error| error.to_string())?;

    let _ = PASSAGE_INDEX.set(passage_index);
    let _ = DICT_INDEX.set(dictionary_index);
    Ok(())
}

/// Search passages using the shared Urdu-first exact/broad Tantivy index.
pub fn search_passages(
    query: String,
    broad_mode: bool,
    book_ids_filter: Vec<String>,
    print_verified_only: bool,
    limit: u32,
) -> Result<Vec<SearchHitDto>, String> {
    let index = PASSAGE_INDEX
        .get()
        .ok_or_else(|| "PassageSearchIndex not initialized".to_string())?;
    let mode = if broad_mode {
        SearchMode::Broad
    } else {
        SearchMode::Exact
    };
    let hits = index
        .search(&SearchQueryRequest {
            query,
            mode,
            book_ids_filter,
            print_verified_only,
            limit: limit as usize,
            ..SearchQueryRequest::default()
        })
        .map_err(|error| error.to_string())?;

    Ok(hits
        .into_iter()
        .map(|hit| SearchHitDto {
            book_id: hit.book_id,
            passage_id: hit.passage_id,
            body_display: hit.body_display,
            score: hit.score,
        })
        .collect())
}

/// Look up dictionary headwords using the shared exact/broad normalization rules.
pub fn lookup_dictionary(
    headword: String,
    broad_mode: bool,
    limit: u32,
) -> Result<Vec<DictionaryHitDto>, String> {
    let index = DICT_INDEX
        .get()
        .ok_or_else(|| "DictionaryIndex not initialized".to_string())?;
    let mode = if broad_mode {
        SearchMode::Broad
    } else {
        SearchMode::Exact
    };
    let hits = index
        .lookup(&headword, mode, limit as usize)
        .map_err(|error| error.to_string())?;

    Ok(hits
        .into_iter()
        .map(|hit| DictionaryHitDto {
            entry_id: hit.entry_id,
            book_id: hit.book_id,
            passage_id: hit.passage_id,
            headword_display: hit.headword_display,
            root_ar: hit.root_ar,
            score: hit.score,
        })
        .collect())
}

/// Evaluate the separate Arabic morphology candidate without changing exact search.
pub fn evaluate_morphology(word: String) -> MorphologyCandidateDto {
    let candidate = evaluate_arabic_morphology(&word);
    MorphologyCandidateDto {
        surface: candidate.surface,
        stripped_stem: candidate.stripped_stem,
    }
}
