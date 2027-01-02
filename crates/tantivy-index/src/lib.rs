pub mod dictionary;
pub mod morphology;
pub mod normalizer;

use crate::normalizer::{normalize_query, tokenize_with_offsets, SearchMode};
use serde::{Deserialize, Serialize};
use std::path::Path;
use std::collections::HashSet;
use tantivy::collector::{Count, TopDocs};
use tantivy::directory::MmapDirectory;
use tantivy::query::{BooleanQuery, EmptyQuery, Occur, PhraseQuery, Query, TermQuery, TermSetQuery};
use tantivy::schema::{
    Field, IndexRecordOption, Schema, TextFieldIndexing, TextOptions, Value, FAST, INDEXED, STORED, STRING,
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
    #[serde(default)]
    pub book_title: String,
    #[serde(default)]
    pub author_name: String,
    #[serde(default)]
    pub footnote_id: Option<String>,
}

#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MatchMode { #[default] All, Any, Phrase }

#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SearchScope { #[default] Body, Title, Author, All }

#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TextScope { #[default] All, Main, Footnotes }

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct SearchQueryRequest {
    pub query: String,
    pub mode: SearchMode,
    pub book_ids_filter: Vec<String>,
    pub author_ids_filter: Vec<String>,
    pub category_ids_filter: Vec<String>,
    pub centuries_hijri_filter: Vec<i64>,
    pub print_verified_only: bool,
    pub limit: usize,
    pub offset: usize,
    pub include_total: bool,
    pub match_mode: MatchMode,
    pub scope: SearchScope,
    pub text_scope: TextScope,
    pub highlight: bool,
}
impl Default for SearchQueryRequest {
    fn default() -> Self {
        Self { query: String::new(), mode: SearchMode::Exact, book_ids_filter: vec![],
            author_ids_filter: vec![], category_ids_filter: vec![], centuries_hijri_filter: vec![],
            print_verified_only: false, limit: 20, offset: 0, include_total: true,
            match_mode: MatchMode::All, scope: SearchScope::Body, text_scope: TextScope::All,
            highlight: false }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HighlightRange { pub scalar_start: usize, pub scalar_end: usize }

/// Literal query groups; quotes preserve adjacent terms. Reject unclosed quotes.
fn query_groups(input: &str, mode: SearchMode, matching: MatchMode) -> Result<Vec<Vec<String>>, SearchError> {
    let terms = |s: &str| normalize_query(s, mode).split_whitespace().map(str::to_owned).collect::<Vec<_>>();
    if input.matches('"').count() % 2 != 0 {
        return Err(SearchError::IndexSchema("unclosed quotation mark".into()));
    }
    if matches!(matching, MatchMode::Phrase) {
        let group = terms(input);
        return Ok(if group.is_empty() { vec![] } else { vec![group] });
    }
    let mut groups = Vec::new();
    for (i, part) in input.split('"').enumerate() {
        let ts = terms(part);
        if i % 2 == 1 { if !ts.is_empty() { groups.push(ts); } }
        else { groups.extend(ts.into_iter().map(|t| vec![t])); }
    }
    Ok(groups)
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
    pub book_title: String,
    pub author_name: String,
    pub is_footnote: bool,
    pub footnote_id: Option<String>,
    pub highlights: Vec<HighlightRange>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchResults {
    pub total_hits: usize,
    pub total_counted: bool,
    pub offset: usize,
    pub has_more: bool,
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
    f_title: Field,
    f_author_name: Field,
    f_footnote_id: Field,
    f_title_exact: Field,
    f_title_broad: Field,
    f_author_exact: Field,
    f_author_broad: Field,
}

impl PassageSearchIndex {
    pub fn open_or_create(dir: &Path) -> Result<Self, SearchError> {
        std::fs::create_dir_all(dir).map_err(|e| SearchError::IndexSchema(e.to_string()))?;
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
        let _f_is_footnote = sb.add_u64_field("is_footnote", INDEXED | FAST | STORED);
        let _f_body_display = sb.add_text_field("body_display", STORED);
        // Already normalized text: split only at whitespace; keep Arabic combining marks/ZWNJ.
        let normalized_text = TextOptions::default().set_indexing_options(
            TextFieldIndexing::default().set_tokenizer("maktaba_v2_whitespace")
                .set_index_option(IndexRecordOption::WithFreqsAndPositions));
        let _f_text_exact = sb.add_text_field("text_exact", normalized_text.clone());
        let _f_text_broad = sb.add_text_field("text_broad", normalized_text.clone());
        sb.add_text_field("book_title", STORED);
        sb.add_text_field("author_name", STORED);
        sb.add_text_field("footnote_id", STORED);
        for name in ["title_exact", "title_broad", "author_exact", "author_broad"] {
            sb.add_text_field(name, normalized_text.clone());
        }
        let schema = sb.build();

        let mmap_dir = MmapDirectory::open(dir)?;
        let index = if create {
            Index::open_or_create(mmap_dir, schema.clone())?
        } else {
            Index::open(mmap_dir)?
        };
        // Resolve fields from the persisted index, not the builder. This prevents
        // silently addressing the wrong field IDs when an older index is present.
        let persisted_schema = index.schema();
        if persisted_schema != schema {
            return Err(SearchError::IndexSchema("v2 schema required; rebuild into a new output directory".into()));
        }
        index.tokenizers().register("maktaba_v2_whitespace", tantivy::tokenizer::WhitespaceTokenizer::default());
        let required = |name: &str| persisted_schema.get_field(name)
            .map_err(|_| SearchError::IndexSchema(format!("missing {name}; rebuild index")));
        let f_title = required("book_title")?;
        let f_author_name = required("author_name")?;
        let f_footnote_id = required("footnote_id")?;
        let f_title_exact = required("title_exact")?;
        let f_title_broad = required("title_broad")?;
        let f_author_exact = required("author_exact")?;
        let f_author_broad = required("author_broad")?;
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
            .reload_policy(if create {
                ReloadPolicy::OnCommitWithDelay
            } else {
                // Manual reload avoids acquiring a write lockfile on read-only (:ro) mounts.
                ReloadPolicy::Manual
            })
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
            f_text_broad, f_title, f_author_name, f_footnote_id,
            f_title_exact, f_title_broad, f_author_exact, f_author_broad,
        })
    }

    pub fn index_passages(&self, passages: &[PassageDoc]) -> Result<(), SearchError> {
        self.write_passages(None, passages)
    }

    /// Replace one edition atomically within the Tantivy commit; other editions stay intact.
    pub fn replace_edition(&self, book_id: &str, edition_id: &str, passages: &[PassageDoc]) -> Result<(), SearchError> {
        if passages.iter().any(|p| p.book_id != book_id || p.edition_id != edition_id) {
            return Err(SearchError::IndexSchema("replacement documents must belong to the target edition".into()));
        }
        self.write_passages(Some((book_id, edition_id)), passages)
    }

    fn write_passages(&self, replace: Option<(&str, &str)>, passages: &[PassageDoc]) -> Result<(), SearchError> {
        let mut writer = self.index.writer(24_000_000)?;
        if let Some((book_id, edition_id)) = replace {
            let query = BooleanQuery::new(vec![
                (Occur::Must, Box::new(TermQuery::new(Term::from_field_text(self.f_book_id, book_id), IndexRecordOption::Basic))),
                (Occur::Must, Box::new(TermQuery::new(Term::from_field_text(self.f_edition_id, edition_id), IndexRecordOption::Basic))),
            ]);
            writer.delete_query(Box::new(query))?;
        }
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
                self.f_title => p.book_title.as_str(),
                self.f_author_name => p.author_name.as_str(),
                self.f_footnote_id => p.footnote_id.as_deref().unwrap_or(""),
                self.f_title_exact => normalize_query(&p.book_title, SearchMode::Exact),
                self.f_title_broad => normalize_query(&p.book_title, SearchMode::Broad),
                self.f_author_exact => normalize_query(&p.author_name, SearchMode::Exact),
                self.f_author_broad => normalize_query(&p.author_name, SearchMode::Broad),
            ))?;
        }
        writer.commit()?;
        self.reader.reload()?;
        Ok(())
    }

    /// Compact small segments after a batch. Cap merge fan-in and document count;
    /// large segments are deliberately not forced into one huge segment.
    pub fn compact_segments(&self) -> Result<(usize, usize), SearchError> {
        let mut writer = self.index.writer::<tantivy::TantivyDocument>(24_000_000)?;
        writer.set_merge_policy(Box::new(tantivy::merge_policy::NoMergePolicy));
        let before = self.index.searchable_segment_metas()?.len();
        loop {
            let mut metas = self.index.searchable_segment_metas()?;
            if metas.len() <= 8 { break; }
            metas.sort_by_key(|m| m.max_doc());
            let mut docs = 0u64;
            let ids: Vec<_> = metas.iter().take(16).take_while(|m| {
                docs += u64::from(m.max_doc()); docs <= 500_000
            }).map(|m| m.id()).collect();
            if ids.len() < 2 { break; }
            writer.merge(&ids).wait()?;
            if self.index.searchable_segment_metas()?.len() >= metas.len() { break; }
        }
        writer.wait_merging_threads()?;
        self.reader.reload()?;
        Ok((before, self.index.searchable_segment_metas()?.len()))
    }

    pub fn search(&self, req: &SearchQueryRequest) -> Result<Vec<SearchHit>, SearchError> {
        Ok(self.search_with_total(req)?.hits)
    }

    pub fn search_with_total(
        &self,
        req: &SearchQueryRequest,
    ) -> Result<SearchResults, SearchError> {
        let searcher = self.reader.searcher();
        if req.limit > 100 || req.offset > 10_000 || req.query.chars().count() > 2048
            || req.book_ids_filter.len() > 10_000 || req.author_ids_filter.len() > 10_000
            || req.category_ids_filter.len() > 10_000 || req.centuries_hijri_filter.len() > 100 {
            return Err(SearchError::IndexSchema("search request exceeds limits".into()));
        }
        let (body, title, author) = match req.mode {
            SearchMode::Exact => (self.f_text_exact, self.f_title_exact, self.f_author_exact),
            SearchMode::Broad => (self.f_text_broad, self.f_title_broad, self.f_author_broad),
        };
        let fields = match req.scope {
            SearchScope::Body => vec![body], SearchScope::Title => vec![title],
            SearchScope::Author => vec![author], SearchScope::All => vec![body, title, author],
        };
        let groups = query_groups(&req.query, req.mode, req.match_mode)?;
        if groups.iter().map(Vec::len).sum::<usize>() > 64 {
            return Err(SearchError::IndexSchema("too many query terms (max 64)".into()));
        }
        let occur = if matches!(req.match_mode, MatchMode::Any) { Occur::Should } else { Occur::Must };
        let mut text_clauses = Vec::new();
        for group in &groups {
            let per_field = fields.iter().map(|&field| {
                let terms = group.iter().map(|term| Term::from_field_text(field, term)).collect::<Vec<_>>();
                let q: Box<dyn Query> = if terms.len() == 1 {
                    Box::new(TermQuery::new(terms[0].clone(), IndexRecordOption::WithFreqs))
                } else { Box::new(PhraseQuery::new(terms)) };
                (Occur::Should, q)
            }).collect();
            text_clauses.push((occur, Box::new(BooleanQuery::new(per_field)) as Box<dyn Query>));
        }
        let text_q: Box<dyn Query> = if text_clauses.is_empty() { Box::new(EmptyQuery) }
            else { Box::new(BooleanQuery::new(text_clauses)) };
        let mut clauses = vec![(Occur::Must, text_q)];
        for (field, ids) in [(self.f_book_id, &req.book_ids_filter),
            (self.f_author_id, &req.author_ids_filter), (self.f_category_id, &req.category_ids_filter)] {
            if !ids.is_empty() {
                let terms = ids.iter().map(|id| Term::from_field_text(field, id)).collect::<Vec<_>>();
                clauses.push((Occur::Must, Box::new(TermSetQuery::new(terms))));
            }
        }
        if !req.centuries_hijri_filter.is_empty() {
            let terms = req.centuries_hijri_filter.iter().map(|&n| Term::from_field_i64(self.f_century_hijri, n)).collect::<Vec<_>>();
            clauses.push((Occur::Must, Box::new(TermSetQuery::new(terms))));
        }
        if !matches!(req.text_scope, TextScope::All) {
            let flag = if matches!(req.text_scope, TextScope::Footnotes) { 1u64 } else { 0u64 };
            clauses.push((Occur::Must, Box::new(TermQuery::new(Term::from_field_u64(self.f_is_footnote, flag), IndexRecordOption::Basic))));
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
        let (total_hits, mut top_docs) = match (req.include_total, req.limit) {
            (true, 0) => (searcher.search(&final_q, &Count)?, Vec::new()),
            (false, 0) => (0, Vec::new()),
            (true, n) => searcher.search(&final_q, &(Count, TopDocs::with_limit(n + 1).and_offset(req.offset)))?,
            (false, n) => (0, searcher.search(&final_q, &TopDocs::with_limit(n + 1).and_offset(req.offset))?),
        };
        let has_more = if req.include_total { req.offset.saturating_add(req.limit) < total_hits }
            else { top_docs.len() > req.limit };
        top_docs.truncate(req.limit);
        let highlight_terms: HashSet<&str> = groups.iter().flatten().map(String::as_str).collect();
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
            let body_display = get_str(self.f_body_display);
            let highlights = if req.highlight && matches!(req.scope, SearchScope::Body | SearchScope::All) {
                tokenize_with_offsets(&body_display, req.mode).into_iter()
                    .filter(|t| highlight_terms.contains(t.term.as_str()))
                    .map(|t| HighlightRange { scalar_start: t.scalar_start, scalar_end: t.scalar_end }).collect()
            } else { Vec::new() };
            let footnote_id = get_str(self.f_footnote_id);
            hits.push(SearchHit {
                book_id: get_str(self.f_book_id),
                edition_id: get_str(self.f_edition_id),
                passage_id: get_str(self.f_passage_id),
                volume_no: get_optional_i64(self.f_volume_no),
                printed_page_no: get_optional_i64(self.f_printed_page_no),
                body_display, highlights,
                book_title: get_str(self.f_title), author_name: get_str(self.f_author_name),
                is_footnote: d.get_first(self.f_is_footnote).and_then(|v| v.as_u64()) == Some(1),
                footnote_id: (!footnote_id.is_empty()).then_some(footnote_id),
                is_print_verified,
                score,
            });
        }
        Ok(SearchResults { total_hits, total_counted: req.include_total, offset: req.offset, has_more, hits })
    }

    /// Runs Tantivy's official `garbage_collect_files()` to safely remove unreferenced
    /// segment/temp files without touching any active segment in `meta.json`.
    pub fn gc_stale_files(&self) -> Result<(usize, usize), SearchError> {
        let writer = self.index.writer::<tantivy::TantivyDocument>(15_000_000)?;
        let report = writer.garbage_collect_files().wait()?;
        Ok((report.deleted_files.len(), report.failed_to_delete_files.len()))
    }

    /// Scans every live document in the index using stored/fast fields and returns
    /// `(live_doc_count, opstamp, unique (book_id, edition_id) pairs)`.
    /// Used by `maktaba-ingest attest-index` to fail closed if any non-public edition exists.
    pub fn audit_indexed_editions(&self) -> Result<(usize, u64, HashSet<(String, String)>), SearchError> {
        let searcher = self.reader.searcher();
        let meta = self.index.load_metas()?;
        let opstamp = meta.opstamp;
        let mut live_docs: usize = 0;
        let mut editions: HashSet<(String, String)> = HashSet::new();

        for segment_reader in searcher.segment_readers() {
            let book_col = segment_reader.fast_fields().str("book_id")?;
            let edition_col = segment_reader.fast_fields().str("edition_id")?;
            let (Some(book_col), Some(edition_col)) = (book_col, edition_col) else {
                return Err(SearchError::IndexSchema("missing fast field book_id/edition_id".into()));
            };
            let mut book_buf = String::new();
            let mut ed_buf = String::new();
            let max_doc = segment_reader.max_doc();
            for doc_id in 0..max_doc {
                if segment_reader.is_deleted(doc_id) {
                    continue;
                }
                live_docs += 1;
                if let Some(ord) = book_col.term_ords(doc_id).next() {
                    if let Some(ed_ord) = edition_col.term_ords(doc_id).next() {
                        book_buf.clear();
                        ed_buf.clear();
                        book_col
                            .ord_to_str(ord, &mut book_buf)
                            .map_err(|e| SearchError::IndexSchema(e.to_string()))?;
                        edition_col
                            .ord_to_str(ed_ord, &mut ed_buf)
                            .map_err(|e| SearchError::IndexSchema(e.to_string()))?;
                        if !editions.contains(&(book_buf.clone(), ed_buf.clone())) {
                            editions.insert((book_buf.clone(), ed_buf.clone()));
                        }
                    }
                }
            }
        }
        Ok((live_docs, opstamp, editions))
    }
}

#[cfg(test)]
mod tests {
    use super::morphology::evaluate_arabic_morphology;
    use super::normalizer::{normalize_query, SearchMode};

    #[test]
    fn replacement_is_edition_scoped_and_idempotent() {
        use super::{PassageDoc, PassageSearchIndex, SearchQueryRequest};
        let dir = std::env::temp_dir().join(format!("maktaba-replace-{}-{}", std::process::id(),
            std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos()));
        let idx = PassageSearchIndex::open_or_create(&dir).unwrap();
        let make_doc = |edition: &str, id: &str| PassageDoc {
            book_id: "b1".into(), edition_id: edition.into(), passage_id: id.into(),
            volume_no: None, printed_page_no: None, author_id: "a1".into(), category_id: "c1".into(),
            century_hijri: 4, book_format: "unicode".into(), is_print_verified: false,
            is_footnote: false, body_display: "knowledge".into(),
            book_title: "Title".into(), author_name: "Author".into(), footnote_id: None,
        };
        idx.replace_edition("b1", "ed1", &[make_doc("ed1", "old")]).unwrap();
        idx.replace_edition("b1", "ed2", &[make_doc("ed2", "other")]).unwrap();
        for _ in 0..2 {
            idx.replace_edition("b1", "ed1", &[make_doc("ed1", "new")]).unwrap();
        }
        let result = idx.search_with_total(&SearchQueryRequest {
            query: "knowledge".into(), mode: SearchMode::Broad, book_ids_filter: vec![],
            print_verified_only: false, limit: 10,
                ..SearchQueryRequest::default()
        }).unwrap();
        assert_eq!(result.total_hits, 2);
        assert!(result.hits.iter().any(|h| h.passage_id == "new"));
        assert!(result.hits.iter().any(|h| h.passage_id == "other"));
        assert!(!result.hits.iter().any(|h| h.passage_id == "old"));
        drop(idx);
        let _ = std::fs::remove_dir_all(dir);
    }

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
