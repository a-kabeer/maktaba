pub mod dictionary;
pub mod morphology;
pub mod normalizer;

use crate::normalizer::{normalize_query, SearchMode};
use serde::{Deserialize, Serialize};
use std::path::Path;
use tantivy::collector::TopDocs;
use tantivy::directory::MmapDirectory;
use tantivy::query::{BooleanQuery, Occur, Query, QueryParser, TermSetQuery};
use tantivy::schema::{Field, Schema, Value, FAST, INDEXED, STORED, STRING, TEXT};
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
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PassageDoc {
    pub book_id: String,
    pub edition_id: String,
    pub passage_id: String,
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
    pub passage_id: String,
    pub body_display: String,
    pub score: f32,
}

/// Exclusive Rust Tantivy passage search index (`MmapDirectory`, zero SQLite FTS5).
pub struct PassageSearchIndex {
    index: Index,
    reader: IndexReader,
    f_book_id: Field,
    f_edition_id: Field,
    f_passage_id: Field,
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
        let mut sb = Schema::builder();
        let f_book_id = sb.add_text_field("book_id", STRING | FAST | STORED);
        let f_edition_id = sb.add_text_field("edition_id", STRING | FAST);
        let f_passage_id = sb.add_text_field("passage_id", STRING | STORED);
        let f_author_id = sb.add_text_field("author_id", STRING | FAST);
        let f_category_id = sb.add_text_field("category_id", STRING | FAST);
        let f_century_hijri = sb.add_i64_field("century_hijri", INDEXED | FAST);
        let f_book_format = sb.add_text_field("book_format", STRING | FAST);
        let f_is_print_verified = sb.add_u64_field("is_print_verified", INDEXED | FAST);
        let f_is_footnote = sb.add_u64_field("is_footnote", INDEXED | FAST);
        let f_body_display = sb.add_text_field("body_display", STORED);
        let f_text_exact = sb.add_text_field("text_exact", TEXT);
        let f_text_broad = sb.add_text_field("text_broad", TEXT);
        let schema = sb.build();

        let mmap_dir = MmapDirectory::open(dir)?;
        let index = Index::open_or_create(mmap_dir, schema)?;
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

        let final_q = BooleanQuery::new(clauses);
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
            hits.push(SearchHit {
                book_id: get_str(self.f_book_id),
                passage_id: get_str(self.f_passage_id),
                body_display: get_str(self.f_body_display),
                score,
            });
        }
        Ok(hits)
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
