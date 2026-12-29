# Maktabatul Kabeer — M0 Read-Only Audit Report & Frozen Contract Decisions

- **Milestone:** M0 (Read-Only Audit + Baseline Verification + Contract Freeze)
- **Date:** 2026-12-26
- **Workspace Root:** `E:\MaktabatulKabeer`
- **Package ID:** `com.maktabatulkabeer.app` (permanent)
- **Authorization Scope:** M0 ONLY — no M1 OCR execution and no pipeline/`maktaba-ingest` implementation code written.
- **Status:** M0 & M0.5 Approved & Frozen (Option A M1B floor locked: `40 pages / 28,000 GT chars / >= 5 books`). M1 authorized.

> [!IMPORTANT]
> **Source Specification Note (`v1.2` File Missing on Disk):**
> `maktabatul-kabeer-ocr-implementation-master-task-v1.2.md` was **not found** inside `E:\MaktabatulKabeer`, `C:\Users\Abdul Kabeer\Downloads`, `Desktop`, `Documents`, `OneDrive`, or the session `.user_uploaded/` directory. The latest Master Task file present locally is `C:\Users\Abdul Kabeer\Downloads\maktabatul-kabeer-offline-ocr-master-task-v1-1.md` (Version 1.1, 36,904 bytes).
> This M0 audit and contract freeze reconciles **v1.1 Section 1** together with **all 7 explicit v1.2 contract decisions** provided in the user authorization prompt. If the standalone `v1.2` file contains any additional clauses outside those 7 decisions, please attach or place it in `E:\MaktabatulKabeer` during M0 review before M1 begins.

---

## 1. Repository Baseline & Worktree State

- **Branch:** `main`
- **HEAD Commit:** `61abd174e309b630d36d181c8481876586181c9b`
  - `61abd17 chore(skills): add urdu-pdf-ocr project skill and wire into AGENTS.md`
  - `5c32ce4 fix(mobile): enforce RTL typography rules, root Directionality & autosave localization`
  - `6c05815 Merge pull request #47 from a-kabeer/ops/deploy-api-ghcr`
- **Pre-Existing Uncommitted Worktree Changes (Preserved Untouched):**
  - Modified (9 files, 37 insertions / 1 deletion): `Cargo.lock`, `apps/mobile/lib/main.dart`, `apps/mobile/linux/flutter/generated_plugin_registrant.cc`, `apps/mobile/linux/flutter/generated_plugins.cmake`, `apps/mobile/macos/Flutter/GeneratedPluginRegistrant.swift`, `apps/mobile/pubspec.lock`, `apps/mobile/pubspec.yaml`, `apps/mobile/windows/flutter/generated_plugin_registrant.cc`, `apps/mobile/windows/flutter/generated_plugins.cmake`.
  - Untracked: `apps/desktop/src-tauri/Cargo.lock`, `apps/desktop/src-tauri/gen/`, `data/`, `docs/11_content_language_metadata_contract.md.local.bak`.
- **Read-Only External Boundary:** `E:\جبرئیل` was **never** accessed, modified, or inspected.
- **Zero Forbidden Artifacts:** Zero changes made to `schemas/sqlite/001_catalog.sql`, `schemas/sqlite/002_book.sql`, `schemas/postgres/001_initial.sql`, `tools/maktaba-ingest/`, `crates/`, or `services/api/`.

### Host CLI & Library Availability (Audit Snapshot)

| Tool / Library | Status | Location / Version |
| :--- | :--- | :--- |
| `python` | Present | `C:\Users\Abdul Kabeer\AppData\Local\Programs\Python\Python312\python.exe` |
| `pymupdf` (`fitz`) | Present | `2.3` |
| `cargo` | Present | `C:\Users\Abdul Kabeer\.cargo\bin\cargo.exe` |
| `go` | Present | `C:\Program Files\Go\bin\go.exe` |
| `tesseract` | **Missing** | Required prior to M1 Tesseract `urd_naw` benchmark |
| `qpdf` | **Missing** | Required prior to M6 companion PDF linearization |
| `pdffonts` / `pdfinfo` | **Missing** | Optional (PyMuPDF covers font/CMap/metadata audit) |
| Python `jsonschema` | **Missing** | Required for automated JSON Schema Draft 2020-12 CI validation in M4/M5 |

---

## 2. Authoritative SSOT & Code Audit Findings

### 2.1 Files Audited (Read-Only)

| Path | Key Verified Facts |
| :--- | :--- |
| `AGENTS.md` | Urdu-first (`ur`, RTL); locked SIL OFL 1.1 fonts (`Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, `Inter`); zero `Noto Nastaliq Urdu`; zero FTS5; `AMD-02` fail-closed; zero jargon UI; `E:\جبرئیل` read-only. |
| `docs/ADR-001_v1.3_unified.md` | Active SSOT (supersedes `docs/archive/ADR-001_v1.2_unified.md`). Locks Rust Tantivy (`text_exact`/`text_broad`), RFC 8785 JCS + Ed25519, Zstd level 19, `books/{book_id}/{edition_id}/v{ver}/...`. |
| `docs/02_corpus_ingestion_runbook.md` | Offline workstation first (zero R2 credentials); `rights_status` enum; `qpdf --linearize` documented; `maktaba-search` returns untrusted `is_print_verified` until signed manifest verified. |
| `docs/05_ci_cd_and_release_signing.md` | 8 CI jobs incl. compliance gates (no `USING fts5`, no tracked `.env`, no `Noto Nastaliq Urdu`/`Jameel Noori`). |
| `docs/08_domain_workflows_and_state_machines.md` | Line 277 locks 0-based `[char_start, char_end)` Unicode scalar offsets over NFC `body_display`. Lines 156, 223–225 lock structured footnotes, `text_exact`/`text_broad`, `ZWNJ`, and bare `و` rule. |
| `docs/11_content_language_metadata_contract.md` | Lines 25–39 define additive `content_json.segments`; Line 51 enforces that automatic language detection is advisory only and never overwrites authoritative `book.language`. |
| `schemas/sqlite/001_catalog.sql` | Zero FTS5. Enforces `book_format` (`unicode`, `pdf_only`, `hybrid_pdf_unicode`, `pdf_with_toc_index`), `rights_status` (`public_domain`, `authorized_partner`, `open_license`, `restricted_hidden`), and `AMD-02` `CHECK` constraint (lines 71–80). `printed_page_label` does NOT exist as a column. |
| `schemas/sqlite/002_book.sql` | Zero FTS5. `passages.printed_page_no` (line 45) and `page_mappings.printed_page_no` (line 67) are `INTEGER NULL`. `passage_id_remap` enforces immutable `passage_id` stability policy (lines 100–104). |
| `schemas/json/catalog-v1.schema.json` | Defines `language` (`ur`, `ar`, `en`), `book_format`, `rights_status`, `db_artifact`, `pdf_artifact`. |
| `schemas/json/content_json.schema.json` | Defines `PassageContentJson` as `{"blocks": [{"kind": ..., "text": ..., "ref_uri"?: ..., "footnote_markers"?: [{"marker_index": >=1, "char_offset": >=0}]}]}`. |
| `crates/tantivy-index/src/normalizer.rs` | Lines 13–15 & 48–56 tokenize NFC `body_display` with 0-based half-open `[scalar_start, scalar_end)` Unicode scalar offsets; lines 31–40 & 78–91 preserve `ہ` (`U+06C1`), `ھ` (`U+06BE`), `ة` (`U+0629`), `ے` (`U+06D2`), `ں` (`U+06BA`), `ۂ` (`U+06C2`), preserve `ZWNJ` (`U+200C`) in `Exact`, drop `ZWNJ` in `Broad`, treat bare `و` as a normal token. |
| `crates/tantivy-index/src/lib.rs` | Uses `MmapDirectory`, persists `text_exact`, `text_broad`, `body_display`, `volume_no`, `printed_page_no`, `is_print_verified`, `is_footnote`. |
| `tools/maktaba-ingest/src/main.rs` | Subcommands: `inspect`, `vertical-slice`, `ingest`, `keygen`, `verify-manifest`. |
| `tools/maktaba-ingest/src/ingest.rs` | `validate_identifier()` (lines 146–159): ASCII `[A-Za-z0-9_-]{1,128}`. `resolve_amd02_print_verified()` (lines 170–181). |
| `tools/maktaba-ingest/src/parser.rs` | `parse_content_markup()` (lines 57–135): emits canonical `(¬N)` footnote marker in `body_display` (lines 89–90) and serializes `Vec<SemanticSpan>` JSON array for `content_json` (line 129). |
| `tools/maktaba-ingest/src/packer.rs` | `pack_book_db()` (lines 26–66): `page_size=4096`, `journal_mode=DELETE`, `VACUUM`, `PRAGMA quick_check == "ok"`, Zstd compression, dual SHA-256. |
| `tools/maktaba-ingest/src/manifest.rs` | Defines `DbArtifactEntry`, `PdfArtifactEntry`, `BookManifestEntry`, `CatalogManifestPayload`, `build_and_sign_manifest()`. |

### 2.2 Confirmed Current Gaps in `tools/maktaba-ingest/` (Deferred to M6)

1. **No OCR JSONL input adapter:** `AuthorizedBookExport` (`ingest.rs:19–52`) accepts single-file JSON with `raw_markup` (`ExportPassage`, line 79), not validated `ocr-page-jsonl` records.
2. **`page_mappings` never populated:** `create_canonical_book_schema()` creates `page_mappings` (`ingest.rs:247–257`), but `ingest_authorized_export()` performs zero inserts into `page_mappings`.
3. **Companion PDF packaging not wired:** `BookManifestEntry.pdf_artifact` is hardcoded to `None` (`ingest.rs:605`); `qpdf --linearize` is documented in `docs/02_corpus_ingestion_runbook.md:18` but not yet invoked in `ingest.rs`.
4. **`content_json` shape divergence (Reconciliation Decision):**
   - `parser.rs:129` currently emits a JSON array (`Vec<SemanticSpan>`) for the legacy `raw_markup` path.
   - `schemas/json/content_json.schema.json` defines an object (`{"blocks": [...]}`).
   - Consumers treat `content_json` opaquely: `apps/desktop/src/lib/api.ts:215,224` (`z.unknown()`), `apps/web/src/lib/api.ts:125,135` (`z.unknown()`), and `services/api/cmd/api/main.go:205,215` (`decodeJSONArrayJSONField`).
   - **Decision:** Leave existing `parser.rs` `Vec<SemanticSpan>` output untouched so no existing Rust/Go/Desktop/Web tests break. The new **M6 OCR JSONL bridge** will emit the object form `{"blocks": [...]}` matching `schemas/json/content_json.schema.json` (plus optional additive `segments` per `docs/11` and optional additive `printed_page_label` per Contract Decision #2 below).
5. **Minor note on `ingest.rs`:** 2 existing `dead_code` warnings (`db_path`, `dictionary_entries_indexed`, `public_key_hex`) left untouched during M0.

---

## 3. Read-Only Reference PDF Audit: `E:\MaktabatulKabeer\TAREEQ_IL_ALLAH.pdf`

Inspected read-only via PowerShell `Get-FileHash` and Python `pymupdf 2.3` (`C:\Users\Abdul Kabeer\.gemini\antigravity\brain\0a5a5f84-a425-4d49-bc61-6944aeeaad30\scratch\inspect_pdf.py`). The file was **never modified, copied, or committed**.

| Property | Measured Value |
| :--- | :--- |
| **Path** | `E:\MaktabatulKabeer\TAREEQ_IL_ALLAH.pdf` |
| **Git Ignore Status** | Ignored (`.gitignore:26:*.pdf TAREEQ_IL_ALLAH.pdf`) |
| **Byte Size** | `635,336` bytes |
| **SHA-256** | `7541b73e1365abaca1168738ea2f9e19e3b215e99f94dd29aecf62ccf94b378e` |
| **Page Count** | `30` pages |
| **Encrypted** | `False` |
| **Linearized (`/Linearized` in first 1 KB)** | `False` (requires `qpdf --linearize` in M6) |
| **PDF Format / Dates** | `PDF 1.6`, created `D:20090924145827Z`, modified `D:14380310012059+05'00'` |
| **Metadata Title** | `C:\Users\admin\Desktop\New_Mawaiz\Tareeq-Ila-Allah.inp` (legacy **InPage `.inp`** source) |
| **Creator / Producer** | `PScript5.dll Version 5.2` / `ORPALIS PDF Reducer 2.0.4 Professional` |
| **Unique Font XRefs** | `92` (`91` TrueType `TT...t00` subsets + `1` Type1 `QORIQD+Helvetica`) |
| **Font Encoding** | `WinAnsiEncoding` on all 92 unique fonts |
| **Fonts with `/ToUnicode`** | **`1 / 92`** (`xref=135`, `NXBBUP+TTFE159290t00`, `/ToUnicode 138 0 R`) |
| **Fonts without `/ToUnicode`** | **`91 / 92`** |
| **Only `/ToUnicode` CMap Contents** | Maps `<0a>→U+F027`, `<0c>→U+F025`, `<12>→U+F026`, `<13>→U+F028` (**100% Private Use Area!**) |
| **Pages with Arabic Unicode (`U+0600–U+06FF` / Supp / Ext / Pres Forms)** | **`0 / 30`** |
| **Pages with Zero Selectable Text** | **`1 / 30`** (Page 1 only) |
| **Pages with Non-Arabic Garbled Text** | **`29 / 30`** (Pages 2–30) |
| **Total PUA Chars (`U+E000–U+F8FF`) / `U+FFFD`** | `72` PUA / `0` `U+FFFD` |
| **Images on Page 1** | `1` raster cover image (`504×787 DeviceRGB FlateDecode`, `394.43×615.91 pt`, 0 fonts) |
| **Images on Pages 2–30** | `0` images (vector glyph outlines drawn via legacy InPage subset fonts, `312×541 pt`) |

### Page-by-Page Text Layer Classification Preview (`TAREEQ_IL_ALLAH.pdf`)

- **Page 1 (`p01`):** `len=0, nonsp=0, imgs=1, ar=0, lat=0` → **`image_only`** (cover image scan).
- **Pages 2–30 (`p02`–`p30`):** Every single page has `ar=0`, `imgs=0`, `len=496..1221`, `nonsp=312..778`, `lat=93..272`, `sym=191..545`, `ctrl=5..32`, `fffd=0`, and extracts legacy InPage WinAnsi gibberish (e.g., `p02`: `'\xfc \xa2 zg~ , \xfb \xa7 & Z\xe0Z v *\xc4z \xf7 : \u2122 r # \xb7 Z ...'`; `p05`: `'m \x0f\xdb\xe2c* \u2122 D \xb8 ...'`). → **All 29 pages (2–30) MUST classify as `legacy_or_garbled_text` and route to OCR.**
- **Critical M2 Takeaway:** Checking `len(text) > 0` or `U+FFFD == 0` alone would **catastrophically fail** on `TAREEQ_IL_ALLAH.pdf` (0 `U+FFFD` chars, ~600+ non-space chars/page). Multi-signal checking (Arabic script ratio = `0.0`, `91/92` missing `/ToUnicode`, remaining `1/92` maps to PUA, elevated control-char count `5–32`/page, high symbol density) cleanly catches every legacy page.

---

## 4. Baseline Verification Outputs (Untouched)

### 4.1 Rust Workspace: `cargo test --workspace`

- **Command:** `cargo test --workspace`
- **Exit Code:** `0` (`3m 45s`)
- **Summary:** **21 passed, 0 failed, 0 ignored** (2 pre-existing `dead_code` warnings in `tools/maktaba-ingest/src/ingest.rs:111,117,135`).
- **Exact Test Output:**

```text
warning: fields `db_path` and `dictionary_entries_indexed` are never read
   --> tools\maktaba-ingest\src\ingest.rs:111:9
warning: field `public_key_hex` is never read
   --> tools\maktaba-ingest\src\ingest.rs:135:9
warning: `maktaba-ingest` (bin "maktaba-ingest" test) generated 2 warnings

crypto-jcs (src/lib.rs):        2 passed; 0 failed; 0 ignored; 0.01s
desktop-core (src/lib.rs):      9 passed; 0 failed; 0 ignored; 0.22s
maktaba-ingest (src/main.rs):   7 passed; 0 failed; 0 ignored; 0.34s
native_bridge (src/lib.rs):     0 passed; 0 failed; 0 ignored; 0.00s
tantivy-index (src/lib.rs):     3 passed; 0 failed; 0 ignored; 0.00s
tantivy-index (maktaba-search): 0 passed; 0 failed; 0 ignored; 0.00s
Doc-tests (all 4 crates):       0 passed; 0 failed; 0 ignored; 0.00s
```

*(Individual test highlights verified `ok`: `crypto_jcs::tests::jcs_is_key_order_invariant_and_verifies_ed25519`, `desktop_core::manifest::tests::amd02_enforces_all_six_conditions`, `desktop_core::search::tests::initializes_and_searches_urdu_passages_preserving_distinct_letters`, `maktaba_ingest::ingest::tests::step4_c05_ingest_builds_verified_db_zst_tantivy_and_signed_manifest`, `maktaba_ingest::ingest::tests::step4_o06_verify_manifest_enforces_anti_rollback_and_revocation`, `tantivy_index::normalizer::tests::urdu_distinct_letters_and_zwnj_rules`.)*

### 4.2 Go API: `go vet ./...` & `go test -v ./...` (`services/api`)

- **Command:** `go vet ./...` → **`GO_VET_EXIT=0`**
- **Command:** `go test -v ./...` → **`GO_TEST_EXIT=0`** (`41s`)
- **Summary:** **24 passed, 0 failed, 2 skipped** (live PostgreSQL 16 integration tests skipped because `TEST_DATABASE_URL` is unset).
- **Package Results:**

```text
ok  maktabatulkabeer.example.org/api/cmd/api            0.370s  (13 PASS, 1 SKIP: TestHTTPPostgreSQL16EndToEndFlow)
ok  maktabatulkabeer.example.org/api/internal/auth      1.614s  (2 PASS)
ok  maktabatulkabeer.example.org/api/internal/config    1.533s  (3 PASS)
ok  maktabatulkabeer.example.org/api/internal/crypto    1.479s  (1 PASS)
ok  maktabatulkabeer.example.org/api/internal/pgstore   0.407s  (0 PASS, 1 SKIP: TestPGStoreAuthSyncSnapshotPreferencesExportAndDelete)
ok  maktabatulkabeer.example.org/api/internal/storage   1.304s  (2 PASS)
ok  maktabatulkabeer.example.org/api/internal/sync      1.184s  (3 PASS)
```

---

## 5. Locked v1.2 Contract Decisions (7 Mandatory Freezes)

All 7 decisions below are frozen in both this report and the M0 JSON Schemas (`schemas/json/ocr-page-jsonl.schema.json`, `schemas/json/ocr-provenance.schema.json`).

### Decision 1 — Three-Zone Promotion Boundary

Artifact promotion MUST cross three strictly isolated trust zones with explicit SHA-256 verification at every handoff:

| Zone | Host Profile | Allowed Secrets / Network | Inputs → Outputs | Mandatory Verification |
| :--- | :--- | :--- | :--- | :--- |
| **(a) Offline Ingestion Workstation** | `offline_ingestion_workstation` | **Zero** outbound network at runtime; **zero** R2 credentials; **zero** Ed25519 private key. | Read-only PDFs + pinned offline models → `book.db.zst`, optional linearized `book.pdf`, `ocr.jsonl`, `provenance.json`, `tantivy_index/`, unsigned draft `catalog-v1.json`, and **`handoff-manifest.sha256`** (SHA-256 of every file in the bundle). | Line-by-line schema validation, `PRAGMA quick_check == "ok"`, dual `db_sha256`/`zst_sha256` round-trip, offline network-block assertion (`network_egress_disabled: true`). |
| **(b) Controlled Offline Ed25519 Signer** | `controlled_offline_ed25519_signer` | Holds Ed25519 private key (`{key_id}.private.hex`, never leaves Zone B); **zero** R2 upload credentials; air-gapped or hardware-isolated. | Zone A bundle + `handoff-manifest.sha256` → signed **`catalog-v1.json`**, **`catalog-v1.sig`**, and **`signer-attestation.json`** (records `key_id`, `manifest_version`, `manifest_sha256`, `signature_sha256`, `verified_handoff_manifest_sha256`, `signed_at_utc`). | Recompute SHA-256 of every file vs `handoff-manifest.sha256`; enforce Decision #3 public publishing gate (unless signing explicitly with non-public staging key for `staging_review`); verify monotonic `manifest_version`; sign via RFC 8785 JCS + Ed25519; self-verify via `maktaba-ingest verify-manifest`. |
| **(c) Online R2 Promoter** | `online_r2_promoter` | Scoped Cloudflare R2 upload credentials + **public-key trust bundle ONLY** (**zero** Ed25519 private-key access). | Verified Zone A artifacts + Zone B signed `catalog-v1.json`/`.sig` + `signer-attestation.json` → immutable R2 objects `books/{book_id}/{edition_id}/v{ver}/...` followed by atomic manifest promotion last. | Recompute every artifact SHA-256 vs `handoff-manifest.sha256`; confirm `verified_manifest_sha256` & `verified_signature_sha256` match Zone B attestation; run `maktaba-ingest verify-manifest` against public trust bundle + anti-rollback `min_version` + revocation list; reject any `promotion_channel == "staging_review"` bundle from public buckets/prefixes. |

Encoded in `schemas/json/ocr-provenance.schema.json` under `$defs.zoneHandoff` (with `has_private_key: { "const": false }` enforced on both Zone A and Zone C, and `has_r2_credentials: { "const": false }` enforced on Zone A).

### Decision 2 — `printed_page_label` SQLite Preservation (Zero SQL DDL Changes)

- **ZERO changes** to `schemas/sqlite/001_catalog.sql` or `schemas/sqlite/002_book.sql`.
- `ocr-page-jsonl.schema.json` keeps `printed_page_no` strictly `integer >= 1 | null` (never a string) and adds optional `printed_page_label: string | null` (`minLength: 1`, NFC, e.g., `"iv"`, `"أ"`, `"مقدمہ ۱"`, `"12-a"`).
- **M6 Bridge Mapping:**
  1. `passages.printed_page_no` and `page_mappings.printed_page_no` store the integer `printed_page_no` (or `NULL` for non-numeric/unnumbered pages).
  2. When `printed_page_label` is non-null, store it as an optional additive top-level key `"printed_page_label": "<NFC string>"` inside **`passages.content_json`** (alongside `"blocks": [...]`, preserving compatibility because `apps/desktop`, `apps/web`, and `services/api` treat `content_json` as opaque JSON).
  3. Mirror `printed_page_label` inside **`provenance.json`** per-page entries (`pages[].printed_page_label`).
  4. Citation (`حوالہ`) rendering order when reading: prefer `content_json.printed_page_label`, else `printed_page_no`, else `pdf_page_no`.

### Decision 3 — Public Publishing Gate for `needs_review`

- **Internal Staging Builds (`--staging-review`):** Allowed when pages have `review_status == "needs_review"` or unresolved `⟦AR?...?⟧` markers. Tagged with `promotion_channel: "staging_review"` and `publishing_gate.staging_review_allowed: true`. **Never** eligible for public R2 buckets or public catalog manifests.
- **Public Catalog / R2 Promotion (Hard-Block):** Enforced at **both** Zone B (signing) and Zone C (R2 promotion) AND structurally enforced in `ocr-provenance.schema.json` via JSON Schema `if/then`:
  - When `promotion_channel` is `"public_candidate"` or `"public"`, the following MUST hold or promotion fails closed:
    - `publishing_gate.public_promotion_blocked == false`
    - `publishing_gate.unresolved_sacred_text_count == 0` (zero unresolved `⟦AR?...?⟧` markers AND zero flagged Quran/Hadith passages with `sacred_text_review_status != "approved"`)
    - `publishing_gate.unresolved_sacred_text_pages == []`
- `is_print_verified` MUST remain **`false`** (`0`) for all raw OCR outputs even after the publishing gate passes (`AMD-02` fail-closed).

### Decision 4 — Headings & Footnote Offset Contract

- **Canonical Offset Unit:** **0-based half-open Unicode scalar offsets `[scalar_start, scalar_end)` over NFC-normalized `body_display`** — matching `crates/tantivy-index/src/normalizer.rs:13–15,48–56` and `docs/08_domain_workflows_and_state_machines.md:277`. Never UTF-8 byte offsets or UTF-16 code-unit offsets.
- **Headings Rule:** Heading text **STAYS inside `body_display`** (never stripped from body text, so Tantivy indexing, search highlights, and plain-text rendering remain intact). Optional `headings[]` in `ocr-page-jsonl.schema.json` stores structural span annotations (`level` 1–6, `scalar_start`, `scalar_end`, `text` matching NFC `body_display[scalar_start..scalar_end]` in Unicode scalars).
- **Footnote Mapping Rule:** `footnotes[]` in `ocr-page-jsonl.schema.json` freezes:
  - `marker_index` (`integer >= 1`) → maps 1:1 to canonical `(¬N)` inserted in `body_display` (matching `tools/maktaba-ingest/src/parser.rs:89–90`, e.g., `marker_index: 1` ↔ `"(¬1)"`).
  - `original_anchor` (`string | null`) → literal printed anchor before canonicalization (e.g., `"۱"`, `"(1)"`, `"*"`, `"حاشیہ ۳"`), or `null` if unrecovered / paired with `⟦FN?⟧`.
  - `anchor_scalar_start` / `anchor_scalar_end` (`integer | null`, optional) → 0-based half-open Unicode scalar range of the canonical `(¬N)` marker inside NFC `body_display` (or `null` when unaligned / `⟦FN?⟧`).
  - `body_display` (`string`, NFC footnote text; never `text`).

### Decision 5 — M1B Minimum Sample Floors & Distribution Metrics *(Locked — Option A)*

Distinct from the M1A early 10-page Go/No-Go smoke test, full **M1B qualification** enforces **Option A** minimum sample floors across **at least 5 distinct books/editions** (encoded in `ocr-provenance.schema.json` `$defs.m1bBenchmarkSummary`):

| Script Category | Key | Min Pages | Min GT Unicode Scalar Chars | Representative Coverage |
| :--- | :--- | :---: | :---: | :--- |
| **Urdu Nastaliq** | `ur_nastaliq` | **15** | **10,000** | Clean print, aged/low-contrast scans, dense lines, poetry/headings, footnotes, legacy InPage pages |
| **Arabic Naskh** | `ar_naskh` | **10** | **8,000** | Vocalized Quran/Hadith (with harakaat/tashkeel) and unvocalized classical prose |
| **Mixed Urdu/Arabic** | `mixed_ur_ar` | **15** | **10,000** | Urdu Nastaliq prose embedding Arabic Quran/Hadith quotes + footnotes + running headers |
| **Total M1B Floor** | — | **40** | **28,000** | ≥ 5 distinct books/editions (no single-book overfitting) |

- **Required Metrics (Per-Page Distribution, NOT Aggregate Only):**
  - Exact Unicode **CER** and **WER** (NFC, zero letter folding) MUST report **`p50`, `p90`, `max`, and `mean`** (plus optional `min`) computed over per-page scores, alongside `page_count` and `gt_char_count`.
  - Gate thresholds are evaluated on exact Unicode CER distributions; aggregate-only corpus CER is insufficient because it can mask catastrophic outlier pages.

### Decision 6 — Worker Lease Fencing & Direct `valid_unicode_text` Transition

- **Monotonic Lease Fencing (`lease_generation`):**
  - Every page row in the M4 local SQLite job ledger (zero FTS5) maintains `lease_owner`, `lease_expires_at`, and a strictly monotonic integer **`lease_generation`** (starts at `1`, incremented atomically on every new claim or post-expiry reclaim).
  - Every worker commit of OCR results or state transition executes a single atomic Compare-And-Swap (CAS) SQLite statement checking:
    ```sql
    WHERE page_key = ?
      AND lease_owner = ?
      AND lease_generation = ?
      AND lease_expires_at > ?
    ```
  - If `changes() == 0`, the write MUST fail closed as **`lease_stale_rejected`**, discarding the expired worker's staged output so it can never clobber a newer worker's committed page. Recorded in `ocr-provenance.schema.json` (`pages[].lease_generation` and `errors[].classification: "lease_stale_rejected"`).
- **Locked Per-Page State Machine (Direct Fast-Path for `valid_unicode_text`):**
  - `pending` → `preflighted`
  - **Direct fast-path:** `preflighted` → **`validated`** (for `valid_unicode_text` pages only; bypasses `ocr_running` and `ocr_complete`, `dpi: null`)
  - **OCR path:** `preflighted` → `ocr_running` → `ocr_complete` → `validated` | `needs_review` | `failed`
  - **Retry path:** `failed` (retryable) → `ocr_running` (with incremented `lease_generation` and `attempt`).

### Decision 7 — Language-Aware M2 Preflight

- The M2 page classifier MUST be explicitly parameterized by authoritative **`language`** (`"ur" | "ar" | "en"`), sourced from catalog/book metadata (never silently overwritten by heuristics, matching `docs/11_content_language_metadata_contract.md` §4).
- **Profiles** (enforced structurally via `allOf`/`if`/`then` in `ocr-provenance.schema.json` `$defs.classifierSignals`):
  - **`urdu_arabic_v1`** (`language ∈ {"ur", "ar"}`): Evaluates Arabic/Urdu Unicode block ratio (`U+0600–U+06FF`, Supplement `U+0750–U+077F`, Extended-A/B `U+0870–U+08FF`), flags Presentation Forms/PUA/WinAnsi gibberish, missing `/ToUnicode` CMaps, control chars, `U+FFFD`, and legacy font hints (e.g., `InPage`, `Noori`, `TT...t00`). Low Arabic-script ratio combined with non-zero WinAnsi/control/PUA or missing `/ToUnicode` routes to `legacy_or_garbled_text`.
  - **`english_latin_v1`** (`language == "en"`): Evaluates Latin script ratio (`A–Z`, `a–z`, Latin-1/Extended), standard Unicode encoding, `/ToUnicode` integrity, PUA/control/`U+FFFD` density, and image coverage. **NEVER** penalizes low Arabic-script ratio, ensuring valid English Unicode PDFs classify as `valid_unicode_text` instead of legacy InPage gibberish.

---

## 5B. M0.5 Reconciled v1.2 Addendum Clauses (#4, #5, #6, #7)

Applied during M0.5 patch after review identified four v1.2 addendum clauses absent from the initial v1.1 + 7-decision freeze:

1. **Addendum #4 — Pre-Training Source Unicode Audit:**
   - Before any Tier 3 model training or fine-tuning, run an automated Unicode integrity audit on the source corpus to detect silent character folding or lossy normalization (`ہ`/`ه`, `ھ`, `ک`/`ك`, `ی`/`ي`, `ے`, `ں`, `ۂ`, `ة`, `ZWNJ` `U+200C`, and Arabic harakaat). Any corpus showing destructive cross-script folding is blocked from training until remediated.
2. **Addendum #5 — Transactional Ledger → Deterministic JSONL Generation:**
   - During M4, each validated per-page JSON record **and** its `record_sha256` MUST be stored directly inside the local SQLite job ledger row as part of the `lease_generation`-fenced CAS commit.
   - Final book JSONL output MUST be materialized **deterministically and exclusively from committed ledger rows** (ordered by `pdf_page_no ASC`), validated line-by-line against `schemas/json/ocr-page-jsonl.schema.json`, `fsync`ed, and atomically renamed. Never stream partial/uncommitted worker output directly into the final JSONL file.
3. **Addendum #6 — Mixed-Page Non-Overlapping Band Rule:**
   - On `mixed_or_uncertain` pages, region-level merging of native Unicode text with OCR output is permitted **ONLY** when vertical/horizontal region bands are provably clean and **strictly non-overlapping** (verified bounding-box separation).
   - Any overlapping, interleaved, or geometrically ambiguous mixed page MUST fall back to **full-page OCR** and be flagged **`needs_review`**.
4. **Addendum #7 — Rights-Aware Promotion Metadata (`$defs.rightsAuthorization`):**
   - `ocr-provenance.schema.json` now requires `rights_authorization` separating offline digitization permission (`digitization_basis`: `public_domain | written_permission | open_license | internal_research_only | unverified`) from distribution permission (`distribution_authorization`: `public_distribution_allowed | internal_staging_only | prohibited`) and an explicit `permitted_destinations` allow-list (`offline_workstation_only`, `staging_review`, `public_catalog`, `public_r2`).
   - Top-level JSON Schema `if/then` structurally blocks `promotion_channel ∈ {"public_candidate", "public"}` unless `distribution_authorization == "public_distribution_allowed"` **and** `publishing_gate.public_promotion_blocked == false` with zero unresolved sacred-text items.

### M0.5 Schema Tightenings Applied

- `schemas/json/ocr-page-jsonl.schema.json`: `headings` moved into `required` (emit `[]` when a page has no headings, eliminating missing-vs-empty ambiguity).
- `schemas/json/ocr-provenance.schema.json`: `network_egress_disabled` and `rights_authorization` moved into `required`; added `pageProvenance` `if/then` forbidding `sacred_text_flagged: true` with `sacred_text_review_status: "not_applicable"`; tightened public promotion `if/then` to require `rights_authorization.distribution_authorization == "public_distribution_allowed"`.

---

## 6. Locked Proofreading Marker Grammar

| Marker | Meaning | Review Requirement |
| :--- | :--- | :--- |
| `⟦?word?⟧` | Uncertain Urdu/general token | Listed verbatim in `uncertain_tokens`; increments `ocr_uncertain_count`. |
| `⟦MISSING⟧` | Illegible, damaged, or missing span | Listed verbatim in `uncertain_tokens`; increments `ocr_uncertain_count`. |
| `⟦AR?visible_text?⟧` | Uncertain Arabic / Quran / Hadith span | Mandatory human verification; **hard-blocks public promotion** until resolved (Decision #3). |
| `⟦FN?⟧` | Uncertain or unaligned footnote reference/marker | Listed verbatim in `uncertain_tokens`; `original_anchor` / `anchor_scalar_*` may be `null`. |

Legacy `[?word?]` brackets and any cloud API instructions (e.g., Gemini Vision API) have been removed from `.agent/skills/urdu-pdf-ocr/SKILL.md`.

---

## 7. M0 Deliverables & Verification Checklist

| # | Deliverable | Status | Verification |
| :--- | :--- | :--- | :--- |
| 1 | `docs/ocr/audit-report.md` | Done | This document |
| 2 | `schemas/json/ocr-page-jsonl.schema.json` | Done | Valid Draft 2020-12 JSON, `additionalProperties: false`, marker regex + scalar offset checks passed (`validate_m0_schemas.py`) |
| 3 | `schemas/json/ocr-provenance.schema.json` | Done | Valid Draft 2020-12 JSON, `additionalProperties: false`, `if/then` public gate & language-aware profile + M1B floors verified |
| 4 | `.agent/skills/urdu-pdf-ocr/SKILL.md` | Done | Reconciled to 100% offline-only + `⟦...⟧` markers + all 7 M0 decisions |

**STOP — M0 Complete.** No M1 OCR execution or pipeline/ingest implementation code has been started. Waiting for user approval before beginning M1 (and optional provision of the standalone `v1.2` file if any extra clauses exist outside the 7 decisions above).
