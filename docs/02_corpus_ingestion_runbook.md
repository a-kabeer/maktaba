# Corpus Ingestion Runbook (`tools/maktaba-ingest`)

## 1. Mandatory Read-Only Boundary & Rights Policy
- `E:\جبرئیل` is **strictly read-only**. Never write to, rename, delete, or modify anything inside it.
- Note: `E:\جبرئیل\MaktabaJibreel.mdbx` uses legacy RC4 CryptoAPI encryption. Do **not** attempt to bypass encryption — ingest only authorized, unencrypted source exports.
- **Accepted Unencrypted Input Formats:** SQLite dump (`.sqlite`/`.db`), JSONL, authorized Shamela-compatible export, EPUB, or Markdown.
- **`rights_status` Enum Values:** `public_domain`, `authorized_partner`, `open_license`, `restricted_hidden`.
- **Takedown Rule (`is_hidden = 1`):** If a book's rights are revoked or disputed, set `rights_status = 'restricted_hidden'` and `is_hidden = 1` in `catalog.db`, re-sign the manifest, and remove the book from public search/catalog listings. Already-downloaded user notes remain untouched in `user_data.db`.

## 2. Pipeline Steps
1. **Parse & Normalize (`src/parser.rs`)**
   - Extract semantic markup (`qr`, `hd`, `urref`/`arref`/`enref`) into NFC `body_display` + `content_json`.
   - Separate footnotes into the `footnotes` table.
   - Preserve exact Urdu/Arabic letters (`ہ` U+06C1, `ھ` U+06BE, `ة` U+0629, `ے` U+06D2, `ں` U+06BA, `ۂ` U+06C2).
2. **Pack, Linearize & Compress (`src/packer.rs`)**
   - Build deterministic `book.db` (`PRAGMA page_size=4096`, `VACUUM`, `PRAGMA quick_check`).
   - Compress to `.db.zst` (Zstd level 19 with optional trained dictionary).
   - For PDF-bearing formats (`pdf_only`, `hybrid_pdf_unicode`, `pdf_with_toc_index`), linearize PDFs via `qpdf --linearize` for fast range/page streaming and compute `pdf_sha256` + `page_count`.
   - Compute dual SHA-256 digests (`db_sha256` raw and `zst_sha256` compressed).
   - Emit artifacts under canonical edition-scoped keys: `books/{book_id}/{edition_id}/v{version}/book.db.zst` (and `book.pdf` when applicable).
3. **Sign Manifest (`src/manifest.rs`)**
   - Generate `CatalogManifestPayload` with `db_artifact`, optional `pdf_artifact`, `source_hash`, and `is_print_verified`.
   - Canonicalize with **RFC 8785 JCS** and sign with **Ed25519** (`crates/crypto-jcs`).
   - **AMD-02 Rule:** Set `is_print_verified: true` only when full edition/publisher/source-hash provenance is verified (enforced by `CHECK` constraints in both `001_catalog.sql` and `002_book.sql`).
4. **Build Search Index (`crates/tantivy-index`)**
   - Index passages (`text_exact` default, `text_broad` opt-in) and dictionary headwords into Tantivy.
   - Store `book_id`, `edition_id`, passage ID, volume/page coordinates, display text, and fail-closed print-verification state with each passage document.
   - The Go API invokes the `maktaba-search` binary against this index; it does not scan per-book SQLite databases for search.
- The `maktaba-search` JSON response contains an exact `total_hits` count and a bounded top-hit array; all returned `is_print_verified` values are treated as untrusted by the Go HTTP API until signed-manifest provenance is verified.
   - **Zero SQLite FTS5** tables or triggers.

### Build the Go API Search Executable
```powershell
cd E:\MaktabatulKabeer
cargo build --release -p tantivy-index --bin maktaba-search
# Configure services/api/.env (never commit it):
# TANTIVY_SEARCH_BIN=<absolute path to target/release/maktaba-search.exe>
# TANTIVY_INDEX_DIR=<absolute path to the generated passages index>
```
When the persisted Tantivy schema changes, build a fresh index in a new directory
and switch `TANTIVY_INDEX_DIR` only after the new index passes search smoke tests.

## 3. Running Ingestion Commands
### Verified Synthetic Vertical Slice
```powershell
cd E:\MaktabatulKabeer
cargo run --release -p maktaba-ingest -- vertical-slice
```
Expected outputs under `services/api/data/`:
- `books/sample-ar-001/ed-1/v1/book.db.zst` & `books/sample-ur-002/ed-1/v1/book.db.zst`
- `manifests/catalog-v1.json` & `manifests/catalog-v1.sig`
- Verified `PRAGMA quick_check == "ok"`, Ed25519 signature check, and Tantivy sub-millisecond warm queries.

### Authorized Unencrypted Corpus Export (Offline Workstation Only)
```powershell
# Zero network access, zero Cloudflare R2 credentials on the ingestion workstation
cargo run --release -p maktaba-ingest -- ingest `
  --input "<path-to-authorized-export>" `
  --book-id "<book_id>" `
  --edition-id "<edition_id>" `
  --version 1 `
  --output "services/api/data"
```
