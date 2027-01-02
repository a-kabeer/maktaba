use crate::error::DesktopCoreError;
use serde::{Deserialize, Serialize};
use std::path::Path;
use tantivy_index::dictionary::{DictionaryHit, DictionaryIndex};
use tantivy_index::morphology::{evaluate_arabic_morphology, MorphologyCandidate};
use tantivy_index::normalizer::SearchMode;
use tantivy_index::{PassageDoc, PassageSearchIndex, SearchQueryRequest, SearchResults};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DesktopSearchRequest {
    pub query: String,
    #[serde(default)]
    pub broad_mode: bool,
    #[serde(default)]
    pub book_ids_filter: Vec<String>,
    #[serde(default)]
    pub print_verified_only: bool,
    #[serde(default = "default_limit")]
    pub limit: usize,
}

fn default_limit() -> usize {
    20
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DesktopDictionaryRequest {
    pub headword: String,
    #[serde(default)]
    pub broad_mode: bool,
    #[serde(default = "default_limit")]
    pub limit: usize,
}

pub struct DesktopSearchEngines {
    passages: PassageSearchIndex,
    dictionary: DictionaryIndex,
}

impl DesktopSearchEngines {
    pub fn open_or_create(passage_dir: &Path, dict_dir: &Path) -> Result<Self, DesktopCoreError> {
        let passages = PassageSearchIndex::open_or_create(passage_dir)
            .map_err(|e| DesktopCoreError::Search(e.to_string()))?;
        let dictionary = DictionaryIndex::open_or_create(dict_dir)
            .map_err(|e| DesktopCoreError::Search(e.to_string()))?;
        Ok(Self {
            passages,
            dictionary,
        })
    }

    pub fn index_passages(&self, docs: &[PassageDoc]) -> Result<(), DesktopCoreError> {
        self.passages
            .index_passages(docs)
            .map_err(|e| DesktopCoreError::Search(e.to_string()))?;
        Ok(())
    }

    pub fn search_passages(
        &self,
        req: &DesktopSearchRequest,
    ) -> Result<SearchResults, DesktopCoreError> {
        let mode = if req.broad_mode {
            SearchMode::Broad
        } else {
            SearchMode::Exact
        };
        let results = self
            .passages
            .search_with_total(&SearchQueryRequest {
                query: req.query.clone(),
                mode,
                book_ids_filter: req.book_ids_filter.clone(),
                print_verified_only: req.print_verified_only,
                limit: req.limit.clamp(1, 100),
                ..SearchQueryRequest::default()
            })
            .map_err(|e| DesktopCoreError::Search(e.to_string()))?;
        Ok(results)
    }

    pub fn lookup_dictionary(
        &self,
        req: &DesktopDictionaryRequest,
    ) -> Result<Vec<DictionaryHit>, DesktopCoreError> {
        let mode = if req.broad_mode {
            SearchMode::Broad
        } else {
            SearchMode::Exact
        };
        let hits = self
            .dictionary
            .lookup(&req.headword, mode, req.limit.clamp(1, 100))
            .map_err(|e| DesktopCoreError::Search(e.to_string()))?;
        Ok(hits)
    }
}

pub fn evaluate_morphology(word: &str) -> MorphologyCandidate {
    evaluate_arabic_morphology(word)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn unique_temp_dir(label: &str) -> std::path::PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("maktaba_desktop_search_{label}_{nanos}"))
    }

    #[test]
    fn initializes_and_searches_urdu_passages_preserving_distinct_letters() {
        let root = unique_temp_dir("urdu");
        let p_dir = root.join("passages");
        let d_dir = root.join("dict");

        let engines = DesktopSearchEngines::open_or_create(&p_dir, &d_dir).unwrap();
        engines
            .index_passages(&[
                PassageDoc {
                    book_id: "sample-ur-002".into(),
                    edition_id: "ed-1".into(),
                    passage_id: "p-1".into(),
                    footnote_id: None,
                    book_title: String::new(),
                    author_name: String::new(),
                    volume_no: Some(1),
                    printed_page_no: Some(12),
                    author_id: "auth-1".into(),
                    category_id: "cat-1".into(),
                    century_hijri: 14,
                    book_format: "unicode".into(),
                    is_print_verified: true,
                    is_footnote: false,
                    body_display: "گھر میں علم کی روشنی ہے۔".into(),
                },
                PassageDoc {
                    book_id: "sample-ur-002".into(),
                    edition_id: "ed-1".into(),
                    passage_id: "p-2".into(),
                    footnote_id: None,
                    book_title: String::new(),
                    author_name: String::new(),
                    volume_no: Some(1),
                    printed_page_no: Some(13),
                    author_id: "auth-1".into(),
                    category_id: "cat-1".into(),
                    century_hijri: 14,
                    book_format: "unicode".into(),
                    is_print_verified: false,
                    is_footnote: false,
                    body_display: "گر علم حاصل ہو تو عمل آسان ہوتا ہے۔".into(),
                },
            ])
            .unwrap();

        let exact = engines
            .search_passages(&DesktopSearchRequest {
                query: "گھر".into(),
                broad_mode: false,
                book_ids_filter: vec![],
                print_verified_only: false,
                limit: 10,
            })
            .unwrap();
        assert_eq!(exact.total_hits, 1);
        assert_eq!(exact.hits[0].passage_id, "p-1");

        // Broad mode still keeps ہ/ھ distinct so گر does not fold into گھر.
        let broad_gar = engines
            .search_passages(&DesktopSearchRequest {
                query: "گر".into(),
                broad_mode: true,
                book_ids_filter: vec![],
                print_verified_only: false,
                limit: 10,
            })
            .unwrap();
        assert_eq!(broad_gar.total_hits, 1);
        assert_eq!(broad_gar.hits[0].passage_id, "p-2");

        // print_verified_only filters out unverified passages.
        let verified_only = engines
            .search_passages(&DesktopSearchRequest {
                query: "علم".into(),
                broad_mode: false,
                book_ids_filter: vec![],
                print_verified_only: true,
                limit: 10,
            })
            .unwrap();
        assert_eq!(verified_only.total_hits, 1);
        assert_eq!(verified_only.hits[0].passage_id, "p-1");

        let _ = std::fs::remove_dir_all(&root);
    }
}
