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
   - Preserve exact Urdu/Arabic letters (`ہ` U+06C1, `ھ` U+06BE, `ة` U+0629).
2. **Pack & Compress (`src/packer.rs`)**
   - Build deterministic `book.db` (`PRAGMA page_size=4096`, `VACUUM`, `PRAGMA quick_check`).
   - Compress to `.db.zst` (Zstd level 19 with optional trained dictionary).
   - Compute dual SHA-256 digests (`db_sha256` raw and `zst_sha256` compressed).
3. **Sign Manifest (`src/manifest.rs`)**
   - Generate `CatalogManifestPayload` with `db_artifact`, optional `pdf_artifact`, and `is_print_verified`.
   - Canonicalize with **RFC 8785 JCS** and sign with **Ed25519** (`crates/crypto-jcs`).
   - **AMD-02 Rule:** Set `is_print_verified: true` only when full edition/publisher/source-hash provenance is verified.
4. **Build Search Index (`crates/tantivy-index`)**
   - Index passages (`text_exact` default, `text_broad` opt-in) and dictionary headwords into Tantivy.
   - **Zero SQLite FTS5** tables or triggers.

## 3. Running the Verified Vertical Slice
```powershell
cd E:\MaktabatulKabeer
cargo run --release -p maktaba-ingest -- vertical-slice
```
Expected outputs under `services/api/data/`:
- `books/sample-ar-001/v1/book.db.zst` & `books/sample-ur-002/v1/book.db.zst`
- `manifests/catalog-v1.json` & `manifests/catalog-v1.sig`
- Verified `PRAGMA quick_check == "ok"`, Ed25519 signature check, and Tantivy sub-millisecond warm queries.
