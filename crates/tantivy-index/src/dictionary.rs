use crate::normalizer::{normalize_query, SearchMode};
use serde::{Deserialize, Serialize};
use std::path::Path;
use tantivy::collector::TopDocs;
use tantivy::directory::MmapDirectory;
use tantivy::query::QueryParser;
use tantivy::schema::{Field, Schema, Value, STORED, STRING, TEXT};
use tantivy::{doc, Index, IndexReader, ReloadPolicy, Term};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum DictError {
    #[error("tantivy error: {0}")]
    Tantivy(#[from] tantivy::TantivyError),
    #[error("query parse error: {0}")]
    QueryParse(#[from] tantivy::query::QueryParserError),
    #[error("directory error: {0}")]
    OpenDirectory(#[from] tantivy::directory::error::OpenDirectoryError),
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DictionaryEntryDoc {
    pub entry_id: String,
    pub book_id: String,
    pub passage_id: String,
    pub headword_display: String,
    pub root_ar: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DictionaryHit {
    pub entry_id: String,
    pub book_id: String,
    pub passage_id: String,
    pub headword_display: String,
    pub root_ar: Option<String>,
    pub score: f32,
}

/// Dedicated Tantivy dictionary headword index (`index/dict/`) optimized for `<10 ms` p95 lookup.
pub struct DictionaryIndex {
    index: Index,
    reader: IndexReader,
    f_entry_id: Field,
    f_book_id: Field,
    f_passage_id: Field,
    f_headword_display: Field,
    f_headword_exact: Field,
    f_headword_broad: Field,
    f_root_ar: Field,
}

impl DictionaryIndex {
    pub fn open_or_create(dir: &Path) -> Result<Self, DictError> {
        std::fs::create_dir_all(dir).ok();
        let mut sb = Schema::builder();
        let f_entry_id = sb.add_text_field("entry_id", STRING | STORED);
        let f_book_id = sb.add_text_field("book_id", STRING | STORED);
        let f_passage_id = sb.add_text_field("passage_id", STRING | STORED);
        let f_headword_display = sb.add_text_field("headword_display", STORED);
        let f_headword_exact = sb.add_text_field("headword_exact", TEXT);
        let f_headword_broad = sb.add_text_field("headword_broad", TEXT);
        let f_root_ar = sb.add_text_field("root_ar", STRING | STORED);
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
            f_entry_id,
            f_book_id,
            f_passage_id,
            f_headword_display,
            f_headword_exact,
            f_headword_broad,
            f_root_ar,
        })
    }

    pub fn index_entries(&self, entries: &[DictionaryEntryDoc]) -> Result<(), DictError> {
        self.write_entries(None, entries)
    }

    /// Dictionary schema is book-scoped (not edition-scoped); newest ingested edition wins.
    pub fn replace_book(&self, book_id: &str, entries: &[DictionaryEntryDoc]) -> Result<(), DictError> {
        self.write_entries(Some(book_id), entries)
    }

    fn write_entries(&self, replace: Option<&str>, entries: &[DictionaryEntryDoc]) -> Result<(), DictError> {
        let mut writer = self.index.writer(15_000_000)?;
        if let Some(book_id) = replace {
            writer.delete_term(Term::from_field_text(self.f_book_id, book_id));
        }
        for e in entries {
            let exact = normalize_query(&e.headword_display, SearchMode::Exact);
            let broad = normalize_query(&e.headword_display, SearchMode::Broad);
            let mut d = doc!(
                self.f_entry_id => e.entry_id.as_str(),
                self.f_book_id => e.book_id.as_str(),
                self.f_passage_id => e.passage_id.as_str(),
                self.f_headword_display => e.headword_display.as_str(),
                self.f_headword_exact => exact,
                self.f_headword_broad => broad,
            );
            if let Some(root) = &e.root_ar {
                d.add_text(self.f_root_ar, root.as_str());
            }
            writer.add_document(d)?;
        }
        writer.commit()?;
        self.reader.reload()?;
        Ok(())
    }

    pub fn lookup(
        &self,
        headword: &str,
        mode: SearchMode,
        limit: usize,
    ) -> Result<Vec<DictionaryHit>, DictError> {
        let searcher = self.reader.searcher();
        let target_field = match mode {
            SearchMode::Exact => self.f_headword_exact,
            SearchMode::Broad => self.f_headword_broad,
        };
        let normalized = normalize_query(headword, mode);
        let qp = QueryParser::for_index(&self.index, vec![target_field]);
        let query = qp.parse_query(&normalized)?;
        let top_docs = searcher.search(&query, &TopDocs::with_limit(limit))?;

        let mut hits = Vec::with_capacity(top_docs.len());
        for (score, addr) in top_docs {
            let retrieved: tantivy::TantivyDocument = searcher.doc(addr)?;
            let get_str = |f: Field| -> String {
                retrieved
                    .get_first(f)
                    .and_then(|v| v.as_str())
                    .unwrap_or_default()
                    .to_string()
            };
            let root = retrieved
                .get_first(self.f_root_ar)
                .and_then(|v| v.as_str())
                .map(|s| s.to_string());
            hits.push(DictionaryHit {
                entry_id: get_str(self.f_entry_id),
                book_id: get_str(self.f_book_id),
                passage_id: get_str(self.f_passage_id),
                headword_display: get_str(self.f_headword_display),
                root_ar: root,
                score,
            });
        }
        Ok(hits)
    }
}
