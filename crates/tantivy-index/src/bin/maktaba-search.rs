use serde::Deserialize;
use std::io::{self, Read};
use std::path::PathBuf;
use tantivy_index::dictionary::DictionaryIndex;
use tantivy_index::normalizer::SearchMode;
use tantivy_index::{PassageSearchIndex, SearchQueryRequest};

#[derive(Deserialize)]
struct SearchInput {
    query: String,
    #[serde(default = "default_mode")]
    mode: String,
    #[serde(default)]
    book_ids_filter: Vec<String>,
    #[serde(default)]
    print_verified_only: bool,
    #[serde(default = "default_limit")]
    limit: usize,
}

fn default_mode() -> String {
    "exact".to_owned()
}

fn default_limit() -> usize {
    20
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args_os().skip(1);
    let mut index_dir: Option<PathBuf> = None;
    let mut dictionary_mode = false;
    while let Some(arg) = args.next() {
        if arg == "--index-dir" {
            index_dir = args.next().map(PathBuf::from);
            if index_dir.is_none() {
                return Err("--index-dir requires a directory".into());
            }
        } else if arg == "--dictionary" {
            dictionary_mode = true;
        } else {
            return Err(format!("unknown argument: {}", arg.to_string_lossy()).into());
        }
    }
    let index_dir = index_dir
        .or_else(|| std::env::var_os("TANTIVY_INDEX_DIR").map(PathBuf::from))
        .ok_or("set TANTIVY_INDEX_DIR or pass --index-dir")?;

    let mut input = String::new();
    io::stdin().read_to_string(&mut input)?;
    let request: SearchInput = serde_json::from_str(&input)?;
    let mode = match request.mode.to_ascii_lowercase().as_str() {
        "exact" => SearchMode::Exact,
        "broad" => SearchMode::Broad,
        other => return Err(format!("unsupported search mode: {other}").into()),
    };
    if dictionary_mode {
        if !index_dir.join("meta.json").exists() {
            return Err(format!("dictionary index missing at {}", index_dir.display()).into());
        }
        let dict_index = DictionaryIndex::open_or_create(&index_dir)?;
        let hits = dict_index.lookup(&request.query, mode, request.limit.clamp(1, 50))?;
        serde_json::to_writer(io::stdout().lock(), &hits)?;
        return Ok(());
    }
    let index = PassageSearchIndex::open_existing(&index_dir)?;
    let results = index.search_with_total(&SearchQueryRequest {
        query: request.query,
        mode,
        book_ids_filter: request.book_ids_filter,
        print_verified_only: request.print_verified_only,
        limit: request.limit.clamp(1, 100),
    })?;
    serde_json::to_writer(io::stdout().lock(), &results)?;
    Ok(())
}

fn main() {
    if let Err(error) = run() {
        eprintln!("maktaba-search: {error}");
        std::process::exit(1);
    }
}
