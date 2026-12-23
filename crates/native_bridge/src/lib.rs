mod frb_generated; /* AUTO INJECTED BY flutter_rust_bridge. This line may not be accurate, and you can change it according to your needs. */
use flutter_rust_bridge as _;
use std::sync::OnceLock;
use tantivy_index::dictionary::DictionaryIndex;
use tantivy_index::PassageSearchIndex;

pub(crate) static PASSAGE_INDEX: OnceLock<PassageSearchIndex> = OnceLock::new();
pub(crate) static DICT_INDEX: OnceLock<DictionaryIndex> = OnceLock::new();

pub mod api;
