use std::io::{self, BufRead, Read, Write};
use std::path::PathBuf;
use tantivy_index::dictionary::DictionaryIndex;
use tantivy_index::{PassageSearchIndex, SearchQueryRequest};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args_os().skip(1);
    let mut index_dir: Option<PathBuf> = None;
    let mut dictionary_mode = false;
    let mut compact = false;
    let mut gc = false;
    let mut serve = false;
    while let Some(arg) = args.next() {
        if arg == "--index-dir" {
            index_dir = Some(PathBuf::from(args.next().ok_or("--index-dir requires a directory")?));
        } else if arg == "--dictionary" { dictionary_mode = true; }
        else if arg == "--compact" { compact = true; }
        else if arg == "--gc" { gc = true; }
        else if arg == "--serve" { serve = true; }
        else { return Err(format!("unknown argument: {}", arg.to_string_lossy()).into()); }
    }
    let index_dir = index_dir.or_else(|| std::env::var_os("TANTIVY_INDEX_DIR").map(PathBuf::from))
        .ok_or("set TANTIVY_INDEX_DIR or pass --index-dir")?;
    if gc {
        if dictionary_mode || serve || compact { return Err("--gc is for standalone passage indexes only".into()); }
        let count_files = |d: &std::path::Path| -> usize {
            std::fs::read_dir(d)
                .map(|it| it.flatten().filter(|e| e.file_type().map(|t| t.is_file()).unwrap_or(false)).count())
                .unwrap_or(0)
        };
        let before = count_files(&index_dir);
        let index = PassageSearchIndex::open_existing(&index_dir)?;
        let (deleted, failed) = index.gc_stale_files()?;
        let after = count_files(&index_dir);
        serde_json::to_writer(
            io::stdout().lock(),
            &serde_json::json!({"files_before": before, "files_after": after, "deleted": deleted, "failed": failed}),
        )?;
        return Ok(());
    }
    if compact {
        if dictionary_mode || serve { return Err("--compact is for standalone passage indexes only".into()); }
        let index = PassageSearchIndex::open_existing(&index_dir)?;
        let (before, after) = index.compact_segments()?;
        serde_json::to_writer(io::stdout().lock(), &serde_json::json!({"segments_before": before, "segments_after": after}))?;
        return Ok(());
    }
    if serve {
        if dictionary_mode {
            if !index_dir.join("meta.json").exists() {
                return Err(format!("dictionary index missing at {}", index_dir.display()).into());
            }
            let dict_index = DictionaryIndex::open_or_create(&index_dir)?;
            let stdin = io::stdin();
            let mut stdout = io::stdout();
            for line in stdin.lock().lines() {
                let line = line?;
                if line.trim().is_empty() { continue; }
                if line.len() > 1_048_576 {
                    serde_json::to_writer(&mut stdout, &serde_json::json!({"error": "request too large"}))?;
                    stdout.write_all(b"\n")?;
                    stdout.flush()?;
                    continue;
                }
                let resp = match serde_json::from_str::<SearchQueryRequest>(&line) {
                    Ok(request) => match dict_index.lookup(&request.query, request.mode, request.limit.clamp(1, 50)) {
                        Ok(hits) => serde_json::json!({"ok": true, "result": hits}),
                        Err(err) => serde_json::json!({"ok": false, "error": err.to_string()}),
                    },
                    Err(err) => serde_json::json!({"ok": false, "error": err.to_string()}),
                };
                serde_json::to_writer(&mut stdout, &resp)?;
                stdout.write_all(b"\n")?;
                stdout.flush()?;
            }
        } else {
            let index = PassageSearchIndex::open_existing(&index_dir)?;
            let stdin = io::stdin();
            let mut stdout = io::stdout();
            for line in stdin.lock().lines() {
                let line = line?;
                if line.trim().is_empty() { continue; }
                if line.len() > 1_048_576 {
                    serde_json::to_writer(&mut stdout, &serde_json::json!({"ok": false, "error": "request too large"}))?;
                    stdout.write_all(b"\n")?;
                    stdout.flush()?;
                    continue;
                }
                let resp = match serde_json::from_str::<SearchQueryRequest>(&line) {
                    Ok(request) => match index.search_with_total(&request) {
                        Ok(results) => serde_json::json!({"ok": true, "result": results}),
                        Err(err) => serde_json::json!({"ok": false, "error": err.to_string()}),
                    },
                    Err(err) => serde_json::json!({"ok": false, "error": err.to_string()}),
                };
                serde_json::to_writer(&mut stdout, &resp)?;
                stdout.write_all(b"\n")?;
                stdout.flush()?;
            }
        }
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
