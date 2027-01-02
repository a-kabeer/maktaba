# Maktaba Search v2 — source review release

Based on `maktaba-ingest-optimized.zip`. This is a source package, not a compiled or benchmarked release. Python tests passed (3); Rust compiler unavailable in the review environment. The new Rust regression tests must be run before deployment. Existing rights checks are unchanged.

## Migration (mandatory)

The passage index schema and tokenizer changed. Back up your old output and ingest authorized source exports into a **new empty output directory**. Do not copy the old Tantivy index, manifests or batch state into that directory. The v2 reader rejects an incompatible index and direct ingestion checks the schema before writing book/catalog artifacts. Do not delete your existing production output until the new build and application integration pass tests. The prior private staging ZIP has no Tantivy index and restricted exports are still excluded by the standard ingestion tool.

From the extracted workspace root:

```powershell
cargo check --workspace --all-targets
cargo test --workspace
cargo build --release -p maktaba-ingest -p tantivy-index
python -m unittest discover -s tests -v
python .\tools\batch_ingest.py --input "D:\authorized-exports" --output "D:\maktaba-v2-output" --zstd-level 6
```

Existing package input options and signing rules still apply. The batch finalizer compacts passage segments before publishing its catalog. Manual maintenance, with no simultaneous ingestion:

```powershell
.\target\release\maktaba-search.exe --index-dir "D:\maktaba-v2-output\tantivy_index\passages" --compact
```

The command prints `segments_before` and `segments_after`. Compaction selects the smallest segments, merges at most 16 at a time and caps the combined document count at 500,000. It targets eight segments or fewer only where the caps permit; this is not a guaranteed segment count or optimal threshold. Large segments remain separate. The default writer lifecycle is retained for individual ingests; explicit compaction is run at finalization. Allow temporary disk space for old and merged segments. Index updates/merging can reorder results, so restart pagination after index changes.

## Search CLI JSON protocol

```json
{"query":"كتاب العلم","mode":"broad","match_mode":"all","scope":"body","text_scope":"all","limit":20,"offset":0,"include_total":false,"highlight":true,"author_ids_filter":[],"category_ids_filter":[],"centuries_hijri_filter":[],"book_ids_filter":[],"print_verified_only":false}
```

Pass UTF-8 JSON to stdin of `maktaba-search --index-dir <output>/tantivy_index/passages`. The existing `--dictionary` CLI mode remains available for the separate dictionary index. Example (PowerShell 7):

```powershell
'{"query":"كتاب العلم","mode":"broad","match_mode":"phrase","limit":20,"offset":0,"include_total":false}' | .\target\release\maktaba-search.exe --index-dir "D:\maktaba-v2-output\tantivy_index\passages"
```

- `mode`: `exact` keeps Arabic diacritics and ZWNJ (tatweel removed); `broad` folds selected letter variants and removes the original defined diacritics and ZWNJ. Both lowercase cased characters. Normalized whitespace tokenizer preserves token boundaries and combining marks instead of the default simple tokenizer. Existing broad-mode scope of diacritic removal is unchanged; Quranic annotation handling needs corpus validation.
- `match_mode`: `all` (default, AND), `any` (OR), `phrase` (ordered adjacent normalized tokens). Straight double quotes in `all` or `any` group literal phrases. Unclosed quotes return an error. No raw Lucene field syntax or wildcard expressions. Empty normalized queries return no hits.
- `scope`: `body` (default), `title`, `author`, `all`. Title/author metadata are indexed on passage and footnote documents; this is **not** a deduplicated catalog title/author search. Books without indexed passages cannot be discovered via this passage index. Author names are available source names joined by spaces. `all` allows AND terms to match different fields; each phrase must match in one field.
- `text_scope`: `all` (default; main and footnotes), `main`, `footnotes`. A footnote hit has `is_footnote: true`, the parent `passage_id` and a distinct `footnote_id`. `body_display` is the footnote body for such a hit. Update clients that assume passage IDs are unique per result.
- Book/author/category/century filters are OR within each list and AND across filter types. An empty list means no restriction. `print_verified_only` remains supported.
- `limit`: 0–100 (0 is count-only when `include_total` is true); `offset`: 0–10,000. Default 20 and 0. Offset pagination is intended for an unchanged index; deep pagination remains expensive.
- `include_total`: defaults to true for existing clients. False skips Count and returns `total_counted: false`, `total_hits: 0` (a sentinel, not a real count); `has_more` uses one extra fetched hit. With limit 0 and no count, no search is performed.
- `highlight`: false by default. True returns normalized matching **term** ranges for body searches, using zero-based half-open NFC Unicode scalar offsets, not byte or UTF-16 offsets. These are term highlights, not guaranteed phrase-span matches; metadata-only highlighting is not implemented. Render as text, not raw HTML.
- Limits: 1 MiB input, 2,048 query scalar values, 64 normalized terms, 100 hits and offset 10,000.

## Validation / performance

New Rust integration tests in `crates/tantivy-index/tests/search_v2.rs` exercise AND, OR, quoted and explicit phrase search, diacritics, ZWNJ, filters, footnote references, metadata, highlights, pagination, and compaction. The ingest regression test checks a real parsed footnote reaches the search index. These tests have not been executed here. Python tests cover existing batch/resume/schema behavior and do not validate Rust search behavior.

Use `cargo bench -p tantivy-index --bench search_latency` for the existing synthetic benchmark. Measure cold and warm CLI latency, segment counts, index size, p50/p95/p99, count-on/off, common Arabic words, AND/phrase and filters on your real 5,000+ book dataset before setting latency guarantees. Go/API/app integration was not supplied. Reindex authorized books to populate v2 fields. PDF-only books require actual source text extraction/OCR; no missing text is invented. Private restricted exports remain outside the production ingestion path.

Persistent search service, root/fuzzy/proximity search, autocomplete, caching, query cancellation, metadata-only catalog search, multi-book writer batching and OCR remain out of scope for this revision. No new dependency added; Cargo.lock unchanged. New Rust fields require downstream Rust struct literals to use `..SearchQueryRequest::default()` or provide all fields; existing basic JSON requests remain accepted but multiword matching defaults to AND and footnotes are included by default.
