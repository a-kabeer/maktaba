# Optimized ingest — review build

## What changed

- Zstd default 6 instead of 19; explicit `--zstd-level 19` remains available. Release binary is the wrapper default.
- Streaming database compression, SHA-256 hashing and round-trip verification replace whole-file allocations. Zstd output is written to a sibling temporary file and renamed after completion.
- Full reference book schema is embedded (eight indexes, provenance fields, passage ID remap table); resolved parity metadata is written rather than invented.
- Cached prepared statements for repeated TOC/passage/footnote/dictionary inserts.
- Batch catalog writes retain SQLite FK enforcement and defer global validation to finalization. Taxonomy is written to canonical `catalog/catalog.db`.
- Tantivy passage replacement is scoped to `(book_id, edition_id)` and commits deletion/addition together. Dictionary index is still book-scoped, so latest ingested edition wins; this is unsuitable for independent simultaneous dictionary editions without an index schema migration.
- Search count and top hits use a combined collector (zero limit supported for count-only).
- Manifest/PDF/cover writes use same-directory temporary files and rename. Unsigned manifest writes remove stale signatures. Batch signing occurs only at finalization.
- Wrapper records pending book retries and a finalization marker, checks catalog/version/size metadata on resume, uses advisory process locking, detects duplicate IDs, and blocks finalization after failures. Python tests use a mock CLI, not the Rust executable.

## Run in a NEW staging output directory first

```powershell
cargo build --release -p maktaba-ingest
cargo test --workspace
cargo check --workspace --all-targets
python -m unittest discover -s tests -v
python .\tools\batch_ingest.py --input "C:\converter-output" --output "C:\maktaba-staging" --zstd-level 6
```

For Linux/macOS use `python3 tools/batch_ingest.py --input /path/to/input --output /path/to/staging --zstd-level 6`.

Before publishing, require exit code 0, zero pending retries, no `.ingest-state/needs-finalize` marker, and inspect `batch-ingest-report.json`; verify the final signed manifest and artifact hashes with your existing publication procedure. Keep the original production output intact. Use the same input and edition/version to retry interrupted jobs. Do not delete retry markers to bypass errors. A clean new build also avoids legacy duplicate documents, taxonomy metadata in the old root `catalog.db`, and old book schema artifacts. The legacy catalog file is not migrated automatically.

## Validation actually performed

- Python syntax compilation: PASS.
- Python unittest suite: 3 PASS (mock failure/retry, resume metadata checks, SQLite schema checks).
- Both SQLite schemas executed in Python SQLite with `PRAGMA quick_check`: PASS.
- Rust compiler/Cargo unavailable in this review environment: Rust build, Rust regression tests, full E2E ingestion, Windows-specific lock behavior, memory/throughput benchmarks NOT run. A Rust edition-replacement regression test is included for execution on your machine. No speedup is claimed without measurement.

## Remaining limitations / next phase

- This is a conservative single-writer optimization, not a fully parallel native Rust ingestion rewrite. Each book still launches a subprocess, opens a Tantivy writer, and updates the full manifest. Catalog schema initialization still occurs per call.
- Full JSON, PDF, and passage vectors are still buffered; only database compression/hashing is streamed. Dictionary replacement is book-scoped as noted above. Resume validates lengths and catalog metadata, not full hashes or input changes; use `--force` for changed input.
- No cross-store atomic transaction exists for SQLite, Tantivy, artifacts and manifest/signature together. Retry markers mitigate interrupted wrapper runs but are not a transactional publication system or power-loss durability guarantee. Direct Rust CLI writers do not participate in the wrapper lock. Never run multiple writers against the same output or publish an active staging directory. A killed parent can leave an already-started child running; ensure it has exited before retrying.
- A persistent writer, bounded parallel workers, a durable per-book manifest ledger, and real throughput/peak-RAM benchmarks are recommended for the next phase. Existing source rights checks and signing workflow are preserved; no keys are bundled.
