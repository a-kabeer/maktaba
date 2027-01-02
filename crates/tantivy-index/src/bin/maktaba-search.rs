use std::io::{self, Read};
use std::path::PathBuf;
use tantivy_index::dictionary::DictionaryIndex;
use tantivy_index::{PassageSearchIndex, SearchQueryRequest};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args_os().skip(1);
    let mut index_dir: Option<PathBuf> = None;
    let mut dictionary_mode = false;
    let mut compact = false;
    while let Some(arg) = args.next() {
        if arg == "--index-dir" {
            index_dir = Some(PathBuf::from(args.next().ok_or("--index-dir requires a directory")?));
        } else if arg == "--dictionary" { dictionary_mode = true; }
        else if arg == "--compact" { compact = true; }
        else { return Err(format!("unknown argument: {}", arg.to_string_lossy()).into()); }
    }
    let index_dir = index_dir.or_else(|| std::env::var_os("TANTIVY_INDEX_DIR").map(PathBuf::from))
        .ok_or("set TANTIVY_INDEX_DIR or pass --index-dir")?;
    if compact {
        if dictionary_mode { return Err("--compact is for passage indexes only".into()); }
        let index = PassageSearchIndex::open_existing(&index_dir)?;
        let (before, after) = index.compact_segments()?;
        serde_json::to_writer(io::stdout().lock(), &serde_json::json!({"segments_before": before, "segments_after": after}))?;
        return Ok(());
    }
    let mut input = String::new();
    io::stdin().take(1_048_577).read_to_string(&mut input)?;
    if input.len() > 1_048_576 { return Err("request too large".into()); }
    let request: SearchQueryRequest = serde_json::from_str(&input)?;
    if dictionary_mode {
        if !index_dir.join("meta.json").exists() {
            return Err(format!("dictionary index missing at {}", index_dir.display()).into());
        }
        let dict_index = DictionaryIndex::open_or_create(&index_dir)?;
        let hits = dict_index.lookup(&request.query, request.mode, request.limit.clamp(1, 50))?;
        serde_json::to_writer(io::stdout().lock(), &hits)?;
    } else {
        let index = PassageSearchIndex::open_existing(&index_dir)?;
        let results = index.search_with_total(&request)?;
        serde_json::to_writer(io::stdout().lock(), &results)?;
    }
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("maktaba-search: {error}");
        std::process::exit(1);
    }
}
