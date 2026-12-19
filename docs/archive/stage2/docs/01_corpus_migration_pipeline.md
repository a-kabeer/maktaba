# `docs/01_corpus_migration_pipeline.md` — Offline Publisher Corpus Migration Pipeline (Rev 1.3)

**Scope:** Authorized offline publisher CLI pipeline converting the original Maktaba Jibreel 50 GB corpus (`E:\جبرئیل`) and open/authorized Arabic-Urdu sources into immutable Zstandard-compressed SQLite `book.db.zst` packages, linearized companion PDFs, thumbnails, and RFC 8785 + Ed25519 signed Cloudflare R2 manifests.

> **Critical Boundary:** Client applications (`com.maktabatulkabeer.app`) contain **zero** legacy RC4/CryptoAPI dependencies. All legacy `.mdbx` / `.mjbx` reading occurs strictly inside the **authorized offline publisher migration CLI** on the publisher's build workstation, never in client apps and never during read-only audits.

---

## 1. Pipeline Overview

```mermaid
flowchart LR
  SRC["Authorized Publisher Source\nE:\\جبرئیل (Master + Books/*.mjbx + PDF/*.pdf + Thumbnails/*.jpg)"]
  CLI["Offline Publisher CLI (maktaba-ingest)\n1. Extract & Validate\n2. Normalize NFC + Semantic JSON\n3. Separate Footnotes & Anchors"]
  DB["Immutable book.db (SQLite)\nPRAGMA quick_check + sha256_raw"]
  ZST["Zstd Compressor (level 19)\nbook.db.zst + sha256_zst"]
  PDF["Linearized PDF (qpdf) + WebP Cover"]
  MAN["RFC 8785 JCS + Ed25519 Signer\ncatalog-v{N}.json + .sig"]
  R2["Cloudflare R2 Upload"]

  SRC --> CLI --> DB --> ZST --> MAN --> R2
  CLI --> PDF --> MAN
```

---

## 2. Source-to-Target Mapping (`E:\جبرئیل` → `catalog.db` & `book.db`)

### 2.1 Master Catalog Mapping (`MaktabaJibreel.mdbx` → `catalog.db`)
| Legacy Source Table / Field | Target `catalog.db` Table / Column | Transformation & Validation Rule |
| :--- | :--- | :--- |
| `Category` (`MJCN`, `P_MJCN`, `Name`, `SortKey`) | `categories` (`category_id`, `parent_id`, `name_ur/ar/en`, `sort_order`) | Deterministic ID mapping `cat_{MJCN}`; preserve tree integrity (acyclic parent check). |
| `Author` (`MJAN`, `Name`, `Biography`) | `authors` + `book_authors` (`role='author'`) | Extract Hijri death year (`death_hijri`) & `century_hijri` where present in bio/editorial metadata; store NFC JSON biography. |
| `Publisher` (`MJPN`, `Name`, `Introduction`) | `publishers` | Map `pub_{MJPN}` with NFC-normalized text. |
| `Book` (`MJBN`, `MJBT`, `IsDictionary`, `PDF`, `Language`, `PageCount`, `Version`) | `books` (`book_id`, `edition_id`, `book_format`, `has_companion_pdf`, `is_dictionary`, `is_print_verified`) | Map 6 `BookTypes` (`UNICODE`, `PDF`, `PDF_UNICODE`, `PDF_INDEX`, `PDF_MATAN`, `PDF_MATAN_INDEX`) → canonical `book_format` enum. Set `is_print_verified = 1` **only** when editorial/print-verification metadata is explicitly attested (`AMD-02`). |
| `DictionaryIndex` (`MJBN`, `PageNo`, `Title`) | Per-book `dictionary_entries` (`is_dictionary = 1`) | Moved out of master catalog into each dictionary's `book.db` for Tantivy headword indexing (`AMD-03`). |

### 2.2 Per-Book Content Mapping (`Books\{MJBN}.mjbx` → `books/{book_id}/v{ver}/book.db`)
| Legacy Table | Target `book.db` Table | Transformation Rule |
| :--- | :--- | :--- |
| `Information` | `book_meta` | Single-row (`singleton_id = 1`) with `source_library = 'maktaba_jibreel'`, `source_record_id = '{MJBN}'`, `rights_status`, `source_hash` (SHA-256 of source input). |
| `Title` (`TitleID`, `ParentID`, `PageNo`, `Title`) | `toc_nodes` | Map `TitleID > 1` to `node_id`, `parent_id`, `start_passage_id`, `pdf_page_no`, `sort_order`. |
| `content` (`PageNo`, `ContentF`, `ContentP`) | `passages` + `footnotes` + `page_mappings` | Parse `ContentF` semantic tags (`qr`, `hd`, `urh1..3`, `arh1..3`, `enh1..3`, `urverse`, `arverse`, `enverse`, `urref`, `arref`, `enref`) into structured `content_json` + NFC `body_display`. Extract `ref` spans into separated `footnotes` table with `marker_index`. Populate `page_mappings` linking `passage_id` ↔ `pdf_page_no` (when companion PDF exists). |
| Hadith / Ayah Anchors (editorial pass) | `passage_anchors` | Emit canonical `ref_uri` (e.g., `quran:2:255`, `hadith:bukhari:1`) with `char_offset` (`AMD-04`). Empty/omitted if unannotated. |

---

## 3. Packaging, Compression & Manifest Signing (`T-007`, `T-008`)

1. **Deterministic SQLite Build:**
   - Construct `book.db` with `PRAGMA page_size = 4096; PRAGMA journal_mode = DELETE;`, populate all tables and indexes, run `VACUUM;`, and verify `PRAGMA quick_check;` == `ok`.
   - Compute `db_sha256` (raw uncompressed SQLite SHA-256).
2. **Zstandard Compression:**
   - Compress `book.db` → `book.db.zst` (Zstd level 19, deterministic frame with content size header).
   - Compute `zst_sha256` and `compressed_size_bytes`.
3. **Companion PDF & Thumbnail Processing:**
   - Linearize `PDF\{MJBN}.pdf` (e.g., via `qpdf --linearize`) → `book.pdf` (for fast byte-range streaming & PDFium rendering); compute `pdf_sha256` and `page_count`.
   - Convert `Thumbnails\{MJBN}.jpg` → `cover.webp` (max 400px height).
4. **Manifest Canonicalization & Signing (RFC 8785 + Ed25519):**
   - Generate `catalog-v{manifest_version}.json` containing `catalog_db` artifact metadata and per-book `db_artifact` + optional `pdf_artifact` + `font_packs` metadata.
   - Canonicalize JSON strictly per **RFC 8785 (JCS)**.
   - Sign payload SHA-256 with offline hardware/air-gapped **Ed25519** publisher private key (`kid`), emitting `catalog-v{manifest_version}.sig`:
     ```json
     {
       "key_id": "pub-2026-01",
       "algorithm": "Ed25519",
       "manifest_version": 42,
       "published_at": "2026-12-18T00:00:00Z",
       "expires_at": "2027-01-17T00:00:00Z",
       "payload_sha256": "<hex>",
       "signature_b64": "<base64>"
     }
     ```
5. **R2 Upload Layout:**
   - `manifests/catalog-v{manifest_version}.json` & `.sig`
   - `catalog/v{manifest_version}/catalog.db.zst`
   - `books/{book_id}/v{version}/book.db.zst`
   - `books/{book_id}/v{version}/book.pdf` (if applicable)
   - `thumbnails/{book_id}/cover.webp`
   - `fonts/{pack_id}/v{version}/font.tar.zst`

---

## 4. Client-Side Atomic Installation (`T-009`)
1. Download `.db.zst` via resumable HTTP `Range` requests to `staging/{book_id}_v{version}.db.zst.part` (with Android `WakeLock` / `WorkManager`).
2. Verify `zst_sha256`.
3. Stream-decompress to `staging/{book_id}_v{version}.db.tmp` while computing `db_sha256`.
4. Verify `db_sha256` and execute `PRAGMA quick_check;`.
5. Atomic `rename()` to `books/{book_id}/v{version}/book.db`.
6. Record `status = 'installed'` in `local_downloads.db`, delete `.part`, trigger incremental Rust Tantivy indexing, and mark any superseded `v{old}` as `pending_gc`.
