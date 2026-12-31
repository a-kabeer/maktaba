# Corpus Ingestion Runbook (`tools/maktaba-ingest`)

## 1. Mandatory Read-Only Boundary & Rights Policy
- `E:\جبرئیل` is **strictly read-only**. Never write to, rename, delete, or modify anything inside it.
- Note: `E:\جبرئیل\MaktabaJibreel.mdbx` uses legacy RC4 CryptoAPI encryption. Do **not** attempt to bypass encryption — ingest only authorized, unencrypted source exports.
- **Accepted Unencrypted Input Formats:** SQLite dump (`.sqlite`/`.db`), JSONL, authorized Shamela-compatible export, EPUB, or Markdown.
- **Legacy `rights_status` Projection:** `public_domain`, `authorized_partner`, `open_license`, `restricted_hidden` are retained on `books`/`book_meta` strictly as downstream catalog projections derived from the authoritative **`MKB-84` Jurisdictional/Edition Rights Governance & Distribution Gate** (`Deliverable 1 v1.0.4`, `schemas/sqlite/001_catalog.sql`).
- **Works vs. Editions & Jurisdictional Rights Governance (`MKB-84`):**
  - **Separate `works` and `editions`:** Track `works.underlying_text_status` (`PUBLIC_DOMAIN_CLASSICAL`, `COPYRIGHTED_MODERN`, `UNKNOWN`) separately from modern edition rights (`rights_manifest.critical_edition_apparatus_cleared = 1` is mandatory before any edition with modern tahqiq, footnotes, or typesetting may be `CLEARED`).
  - **Strict `jurisdictions` Registry (`NO DELETE`):** Every territory evaluation validates against active `jurisdictions` (`territory_code != 'GLOBAL'`). An exact territorial `rights_manifest` row strictly overrides `GLOBAL` (`precedence_rank` 1 vs. 2); **invalid or unregistered territory codes fail closed (`DENY_INVALID_OR_UNSUPPORTED_TERRITORY`) with zero `GLOBAL` fallback**.
  - **Versioned `rights_manifest` & Append-Only `rights_audit_log`:** Physical `DELETE` is forbidden (`trg_rights_manifest_no_delete`). Identity (`rights_id`, `book_id`/`edition_id`, `territory_code`) is immutable (`trg_rights_manifest_identity_immutable`). Every `UPDATE` MUST increment `policy_version` by exactly `1` (`trg_rights_manifest_before_update_version`) and append full old/new JSON snapshots to `rights_audit_log` (no `UPDATE`/`DELETE`). Overdue reviews (`review_due_utc <= :as_of_utc`) honor `overdue_review_policy` (`BLOCK_DISTRIBUTION` fails closed with `DENY_REVIEW_OVERDUE`; `WARN_ONLY` sets `review_overdue_flag = 1`).
  - **Immutable `evidence_artifacts` & Append-Only `evidence_audit_log`:** Physical `DELETE` is forbidden. A **single combined `BEFORE UPDATE` trigger** (`trg_evidence_artifacts_validate_update`) enforces deterministic sequential validation: (1) immutable metadata (`evidence_ref`, `artifact_type`, `artifact_uri`, `artifact_sha256`, `recorded_by`, `recorded_at_utc`), (2) terminal `REVOKED` state (no further transitions; register a new `evidence_ref`), and (3) permitted transitions only (`PENDING -> VERIFIED`, `PENDING -> REVOKED`, `VERIFIED -> REVOKED`). Every insert/transition logs to append-only `evidence_audit_log`. Revoking rights evidence immediately denies distribution (`DENY_EVIDENCE_NOT_VERIFIED`); revoking `PARITY_AUDIT_LOG` evidence immediately suppresses trusted parity badges (`MKB-83`).
  - **Dedicated `content_artifacts` & Parameterized Fail-Closed `schemas/sqlite/queries/distribution_gate.sql`:** `content_artifacts` (`NO DELETE`, immutable identity/digest/`storage_ref`/`byte_size`) separates **Rights Eligibility (`is_rights_eligible`)** from **Artifact Readiness (`is_artifact_ready`: 64-hex `content_sha256` match, `byte_size > 0`, non-empty `storage_ref`, `verification_state = 'VERIFIED'`)**. Final distribution requires `is_distributable = (is_rights_eligible = 1 AND is_artifact_ready = 1)`.
- **Security Boundary Qualification (WORM External Evidence Storage):** SQLite `CHECK` constraints and triggers enforce **database-level application integrity only** (not cryptographic tamper-proofing against privileged host or filesystem access). Authoritative legal evidence documents and immutable compliance audit exports MUST be stored outside SQLite (WORM / immutable object storage + externally signed audit log exports).
- **Atomic Migrations & Synthetic Fixture Labeling:**
  - All schema migrations MUST be forward-only additive and execute inside an explicit atomic **`BEGIN IMMEDIATE`** transaction with `PRAGMA foreign_keys = ON` set beforehand, updating `PRAGMA user_version` and append-only `schema_migrations` atomically so `PRAGMA user_version == COALESCE((SELECT MAX(version) FROM schema_migrations), 0)` (never via `executescript()`).
  - Non-production test seeds/fixtures MUST be explicitly labeled **`SYNTHETIC TEST FIXTURE — NOT A LEGAL RIGHTS DETERMINATION`**.
- **Takedown Rule (`is_hidden = 1` & 72-Hour SLA — `MKB-86`):** Governed by `docs/03_deployment_and_ops_runbook.md` §8.5 (`<= 24h` acknowledgement; `<= 72h` evidence review and verifiable temporary distribution suspension). For credible disputed claims, execute **temporary suspension** by transitioning `rights_manifest.distribution_clearance` to `RESTRICTED` (`policy_version + 1`), projecting `rights_status = 'restricted_hidden'` and `is_hidden = 1` in `catalog.db`, re-signing `catalog-v1.json`, removing the edition from public catalog/search listings, removing/purging public objects from `micro-1` and active CDN/R2 mirrors with recorded UTC purge timestamps and HTTP `404`/`403`/`410`/`451` probe verification, and activating an emergency Caddy/WAF edge-block fallback if cache purge lags or fails. Distinguish temporary suspension (`RESTRICTED`) from **final legal determination** (`REVOKED` + terminal `evidence_artifacts` revocation, or documented reinstatement), export signed records to external WORM storage, keep already-downloaded user notes untouched in `user_data.db`, and never promise remote deletion of already-downloaded offline user copies.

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
3. **Build, Validate & Pack Authoritative Catalog DB (`src/catalog.rs`)**
   - Initialize or open `<output_dir>/catalog/catalog.db` strictly from `schemas/sqlite/001_catalog.sql` (`PRAGMA foreign_keys = ON`, zero FTS5).
   - Incrementally upsert `categories`, `authors`, optional `publishers`, `books`, and `book_authors` via `ON CONFLICT ... DO UPDATE` (never `INSERT OR REPLACE`) so previously ingested records are preserved and FK cascades are never triggered.
   - Populate localized names (`name_ar`/`name_ur`/`name_en`) and `source_hash` strictly from verified export fields; leave absent optional fields `NULL` rather than fabricating metadata.
   - Validate `PRAGMA foreign_key_check`, `PRAGMA quick_check`, and zero-FTS5 compliance; pack to `<output_dir>/catalog/catalog.db.zst` and verify dual SHA-256 round-trip integrity.
4. **Sign Manifest (`src/manifest.rs`)**
   - Generate `CatalogManifestPayload` pointing `catalog_db` to `catalog/catalog.db.zst` (with verified `sha256_zst`, `sha256_raw`, `compressed_bytes`, `uncompressed_bytes`), plus edition-scoped `books[]` entries (`db_artifact`, optional `pdf_artifact`, `is_print_verified`).
   - Canonicalize with **RFC 8785 JCS** and sign with **Ed25519** (`crates/crypto-jcs`).
   - **AMD-02 Rule:** Set `is_print_verified: true` and `print_parity_status = 'VERIFIED'` only when full edition, publisher, source-hash, and parity provenance (`print_parity_evidence_ref`, UTC `print_parity_verified_at_utc`, and `FULL_EDITION` coverage) are verified; otherwise fail closed to `is_print_verified = 0` and `print_parity_status = 'NOT_VERIFIED'` (enforced by `CHECK` constraints in `001_catalog.sql`).
5. **Build Search Index (`crates/tantivy-index`)**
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
cargo run --release -p maktaba-ingest -- vertical-slice --out-dir services/api/data
```
Expected outputs under `services/api/data/` (runtime `LOCAL_BOOKS_DIR`):
- `catalog/catalog.db` & `catalog/catalog.db.zst`
- `books/sample-ar-001/v1/book.db.zst` & `books/sample-ur-002/v1/book.db.zst`
- `manifests/catalog-v1.json` & `manifests/catalog-v1.sig`
- Verified `PRAGMA quick_check == "ok"`, `PRAGMA foreign_key_check` clean, Ed25519 signature check, and Tantivy sub-millisecond warm queries.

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

### Runtime Provisioning & Pre-Cutover Data Verification
The production API container mounts `${HOST_DATA_DIR:-/srv/maktaba/data}` read-only to `LOCAL_BOOKS_DIR=/srv/maktaba/data`. Provision the ingestion output directory so both `LOCAL_BOOKS_DIR/catalog/catalog.db` and `LOCAL_BOOKS_DIR/manifests/catalog-v1.json` are present, then verify before cutover:
```bash
./infra/prod/scripts/preflight_cutover.sh check-data /srv/maktaba/data
```
