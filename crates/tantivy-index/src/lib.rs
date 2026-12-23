pub mod dictionary;
pub mod morphology;
pub mod normalizer;

use crate::normalizer::{normalize_query, SearchMode};
use serde::{Deserialize, Serialize};
use std::path::Path;
use tantivy::collector::{Count, TopDocs};
use tantivy::directory::MmapDirectory;
use tantivy::query::{BooleanQuery, Occur, Query, QueryParser, TermQuery, TermSetQuery};
use tantivy::schema::{
    Field, IndexRecordOption, Schema, Value, FAST, INDEXED, STORED, STRING, TEXT,
};
use tantivy::{doc, Index, IndexReader, ReloadPolicy, Term};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum SearchError {
    #[error("tantivy error: {0}")]
    Tantivy(#[from] tantivy::TantivyError),
    #[error("query parse error: {0}")]
    QueryParse(#[from] tantivy::query::QueryParserError),
    #[error("directory error: {0}")]
    OpenDirectory(#[from] tantivy::directory::error::OpenDirectoryError),
    #[error("incompatible Tantivy index schema: {0}")]
    IndexSchema(String),
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PassageDoc {
    pub book_id: String,
    pub edition_id: String,
    pub passage_id: String,
    pub volume_no: Option<i64>,
    pub printed_page_no: Option<i64>,
    pub author_id: String,
    pub category_id: String,
    pub century_hijri: i64,
    pub book_format: String,
    pub is_print_verified: bool,
    pub is_footnote: bool,
    pub body_display: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchQueryRequest {
    pub query: String,
    pub mode: SearchMode,
    pub book_ids_filter: Vec<String>,
    pub print_verified_only: bool,
    pub limit: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchHit {
    pub book_id: String,
    pub edition_id: String,
    pub passage_id: String,
    pub volume_no: Option<i64>,
    pub printed_page_no: Option<i64>,
    pub body_display: String,
    pub is_print_verified: bool,
    pub score: f32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchResults {
    pub total_hits: usize,
    pub hits: Vec<SearchHit>,
}

/// Exclusive Rust Tantivy passage search index (`MmapDirectory`, zero SQLite FTS5).
pub struct PassageSearchIndex {
    index: Index,
    reader: IndexReader,
    f_book_id: Field,
    f_edition_id: Field,
    f_passage_id: Field,
    f_volume_no: Field,
    f_printed_page_no: Field,
    f_author_id: Field,
    f_category_id: Field,
    f_century_hijri: Field,
    f_book_format: Field,
    f_is_print_verified: Field,
    f_is_footnote: Field,
    f_body_display: Field,
    f_text_exact: Field,
    f_text_broad: Field,
}

impl PassageSearchIndex {
    pub fn open_or_create(dir: &Path) -> Result<Self, SearchError> {
        std::fs::create_dir_all(dir).ok();
        Self::open_internal(dir, true)
    }

    /// Open a previously built index without silently creating an empty one.
    pub fn open_existing(dir: &Path) -> Result<Self, SearchError> {
        Self::open_internal(dir, false)
    }

    fn open_internal(dir: &Path, create: bool) -> Result<Self, SearchError> {
        let mut sb = Schema::builder();
        let _f_book_id = sb.add_text_field("book_id", STRING | FAST | STORED);
        let _f_edition_id = sb.add_text_field("edition_id", STRING | FAST | STORED);
        let _f_passage_id = sb.add_text_field("passage_id", STRING | STORED);
        let _f_author_id = sb.add_text_field("author_id", STRING | FAST);
        let _f_category_id = sb.add_text_field("category_id", STRING | FAST);
        let _f_century_hijri = sb.add_i64_field("century_hijri", INDEXED | FAST);
        let _f_book_format = sb.add_text_field("book_format", STRING | FAST);
        let _f_volume_no = sb.add_i64_field("volume_no", FAST | STORED);
        let _f_printed_page_no = sb.add_i64_field("printed_page_no", FAST | STORED);
        let _f_is_print_verified = sb.add_u64_field("is_print_verified", INDEXED | FAST | STORED);
        let _f_is_footnote = sb.add_u64_field("is_footnote", INDEXED | FAST);
        let _f_body_display = sb.add_text_field("body_display", STORED);
        let _f_text_exact = sb.add_text_field("text_exact", TEXT);
        let _f_text_broad = sb.add_text_field("text_broad", TEXT);
        let schema = sb.build();

        let mmap_dir = MmapDirectory::open(dir)?;
        let index = if create {
            Index::open_or_create(mmap_dir, schema)?
        } else {
            Index::open(mmap_dir)?
        };
        // Resolve fields from the persisted index, not the builder. This prevents
        // silently addressing the wrong field IDs when an older index is present.
        let persisted_schema = index.schema();
        let f_book_id = persisted_schema
            .get_field("book_id")
            .map_err(|_| SearchError::IndexSchema("missing book_id".into()))?;
        let f_edition_id = persisted_schema
            .get_field("edition_id")
            .map_err(|_| SearchError::IndexSchema("missing edition_id".into()))?;
        let f_passage_id = persisted_schema
            .get_field("passage_id")
            .map_err(|_| SearchError::IndexSchema("missing passage_id".into()))?;
        let f_volume_no = persisted_schema
            .get_field("volume_no")
            .map_err(|_| SearchError::IndexSchema("missing volume_no; rebuild the index".into()))?;
        let f_printed_page_no = persisted_schema.get_field("printed_page_no").map_err(|_| {
            SearchError::IndexSchema("missing printed_page_no; rebuild the index".into())
        })?;
        let f_author_id = persisted_schema
            .get_field("author_id")
            .map_err(|_| SearchError::IndexSchema("missing author_id".into()))?;
        let f_category_id = persisted_schema
            .get_field("category_id")
            .map_err(|_| SearchError::IndexSchema("missing category_id".into()))?;
        let f_century_hijri = persisted_schema
            .get_field("century_hijri")
            .map_err(|_| SearchError::IndexSchema("missing century_hijri".into()))?;
        let f_book_format = persisted_schema
            .get_field("book_format")
            .map_err(|_| SearchError::IndexSchema("missing book_format".into()))?;
        let f_is_print_verified = persisted_schema
            .get_field("is_print_verified")
            .map_err(|_| SearchError::IndexSchema("missing is_print_verified".into()))?;
        let f_is_footnote = persisted_schema
            .get_field("is_footnote")
            .map_err(|_| SearchError::IndexSchema("missing is_footnote".into()))?;
        let f_body_display = persisted_schema
            .get_field("body_display")
            .map_err(|_| SearchError::IndexSchema("missing body_display".into()))?;
        let f_text_exact = persisted_schema
            .get_field("text_exact")
            .map_err(|_| SearchError::IndexSchema("missing text_exact".into()))?;
        let f_text_broad = persisted_schema
            .get_field("text_broad")
            .map_err(|_| SearchError::IndexSchema("missing text_broad".into()))?;
        let reader = index
            .reader_builder()
            .reload_policy(ReloadPolicy::OnCommitWithDelay)
            .try_into()?;

        Ok(Self {
            index,
            reader,
            f_book_id,
            f_edition_id,
            f_passage_id,
            f_volume_no,
            f_printed_page_no,
            f_author_id,
            f_category_id,
            f_century_hijri,
            f_book_format,
            f_is_print_verified,
            f_is_footnote,
            f_body_display,
            f_text_exact,
            f_text_broad,
        })
    }

    pub fn index_passages(&self, passages: &[PassageDoc]) -> Result<(), SearchError> {
        let mut writer = self.index.writer(24_000_000)?;
        for p in passages {
            let exact = normalize_query(&p.body_display, SearchMode::Exact);
            let broad = normalize_query(&p.body_display, SearchMode::Broad);
            writer.add_document(doc!(
                self.f_book_id => p.book_id.as_str(),
                self.f_edition_id => p.edition_id.as_str(),
                self.f_passage_id => p.passage_id.as_str(),
                self.f_volume_no => p.volume_no.unwrap_or(-1),
                self.f_printed_page_no => p.printed_page_no.unwrap_or(-1),
                self.f_author_id => p.author_id.as_str(),
                self.f_category_id => p.category_id.as_str(),
                self.f_century_hijri => p.century_hijri,
                self.f_book_format => p.book_format.as_str(),
                self.f_is_print_verified => if p.is_print_verified { 1u64 } else { 0u64 },
                self.f_is_footnote => if p.is_footnote { 1u64 } else { 0u64 },
                self.f_body_display => p.body_display.as_str(),
                self.f_text_exact => exact,
                self.f_text_broad => broad,
            ))?;
        }
        writer.commit()?;
        self.reader.reload()?;
        Ok(())
    }

    pub fn search(&self, req: &SearchQueryRequest) -> Result<Vec<SearchHit>, SearchError> {
        Ok(self.search_with_total(req)?.hits)
    }

    pub fn search_with_total(
        &self,
        req: &SearchQueryRequest,
    ) -> Result<SearchResults, SearchError> {
        let searcher = self.reader.searcher();
        let target_field = match req.mode {
            SearchMode::Exact => self.f_text_exact,
            SearchMode::Broad => self.f_text_broad,
        };
        let normalized = normalize_query(&req.query, req.mode);
        let qp = QueryParser::for_index(&self.index, vec![target_field]);
        let text_q = qp.parse_query(&normalized)?;

        let mut clauses: Vec<(Occur, Box<dyn Query>)> = vec![(Occur::Must, text_q)];
        if !req.book_ids_filter.is_empty() {
            let terms: Vec<Term> = req
                .book_ids_filter
                .iter()
                .map(|id| Term::from_field_text(self.f_book_id, id))
                .collect();
            clauses.push((Occur::Must, Box::new(TermSetQuery::new(terms))));
        }
        if req.print_verified_only {
            clauses.push((
                Occur::Must,
                Box::new(TermQuery::new(
                    Term::from_field_u64(self.f_is_print_verified, 1),
                    IndexRecordOption::Basic,
                )),
            ));
        }

        let final_q = BooleanQuery::new(clauses);
        let total_hits = searcher.search(&final_q, &Count)?;
        let top_docs = searcher.search(&final_q, &TopDocs::with_limit(req.limit))?;
        let mut hits = Vec::with_capacity(top_docs.len());
        for (score, addr) in top_docs {
            let d: tantivy::TantivyDocument = searcher.doc(addr)?;
            let get_str = |f: Field| -> String {
                d.get_first(f)
                    .and_then(|v| v.as_str())
                    .unwrap_or_default()
                    .to_string()
            };
            let get_optional_i64 = |f: Field| -> Option<i64> {
                d.get_first(f)
                    .and_then(|v| v.as_i64())
                    .filter(|value| *value >= 0)
            };
            let is_print_verified = d
                .get_first(self.f_is_print_verified)
                .and_then(|v| v.as_u64())
                .unwrap_or_default()
                == 1;
            hits.push(SearchHit {
                book_id: get_str(self.f_book_id),
                edition_id: get_str(self.f_edition_id),
                passage_id: get_str(self.f_passage_id),
                volume_no: get_optional_i64(self.f_volume_no),
                printed_page_no: get_optional_i64(self.f_printed_page_no),
                body_display: get_str(self.f_body_display),
                is_print_verified,
                score,
            });
        }
        Ok(SearchResults { total_hits, hits })
    }
}

#[cfg(test)]
mod tests {
    use super::morphology::evaluate_arabic_morphology;
    use super::normalizer::{normalize_query, SearchMode};

    #[test]
    fn exact_and_broad_preserve_heh_dochashmi_and_teh_marbuta() {
        let s = "گھر ہفتہ سنة";
        let exact = normalize_query(s, SearchMode::Exact);
        let broad = normalize_query(s, SearchMode::Broad);
        assert!(exact.contains('ھ') && exact.contains('ہ') && exact.contains('ة'));
        assert!(broad.contains('ھ') && broad.contains('ہ') && broad.contains('ة'));
        assert_ne!(
            normalize_query("گر", SearchMode::Broad),
            normalize_query("گھر", SearchMode::Broad)
        );
    }

    #[test]
    fn morphology_evaluates_separately() {
        let res = evaluate_arabic_morphology("والكتاب");
        assert_eq!(res.stripped_stem, "كتاب");
    }
}
