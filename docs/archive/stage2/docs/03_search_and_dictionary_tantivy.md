# `docs/03_search_and_dictionary_tantivy.md` — Rust Tantivy Search & Dictionary Specification (Rev 1.3)

**Scope:** Exclusive Rust Tantivy search & dictionary headword indexing architecture, `islamic-text-norm` crate (`ar-v1`, `ur-v1`, `en-v1`), `flutter_rust_bridge` v2 FFI bindings, and Gate E `<10 ms` p95 benchmark specification.

> **Rev 1.3 Hard Override:** **Rust Tantivy is used EXCLUSIVELY** across Mobile (Flutter FFI), Desktop (Tauri native), and Web (Rust HTTP `axum`). **SQLite FTS5 is strictly prohibited** for production search or dictionary indexing.

---

## 1. `islamic-text-norm` Crate & Analyzer Versioning (`AMD-07`)

Every Tantivy index stores `analyzer_version` metadata (`ar-v1`, `ur-v1`, `en-v1`, `mixed-ar-ur-v1`). Version mismatch on app upgrade triggers controlled background segment re-indexing.

### Dual-Profile Normalization Rules
| Profile | Tantivy Field | Transformation Rules | Scholarly Guarantee |
| :--- | :--- | :--- | :--- |
| **Exact / Orthographic** | `body_exact` | Unicode NFC + Tatweel (`U+0640`) strip only. Preserves all Alif/Hamza forms (`أ/إ/آ/ا`), Teh Marbuta (`ة`), Arabic vs. Urdu Yeh (`ي/ی/ے`), Urdu Gol Heh (`ہ` `U+06C1`) vs. Do-chashmi Heh (`ھ` `U+06BE`), and harakat when exact-diacritic mode is selected. | **Never** collapses `ہ`, `ھ`, `ة` in `body_exact`. |
| **Broad / Scholarly** | `body_broad` | NFC + strip harakat (`U+064B`–`U+065F`, `U+0670`) + strip tatweel + fold Alif/Hamza (`أ/إ/آ/ٱ → ا`), Teh Marbuta (`ة → ه`), Yeh (`ي/ى/ی → ي`), Kaf (`ك/ک → ك`), and Arabic Heh / Urdu Gol Heh (`ه/ہ → ه`). **Keeps Urdu `U+06BE (ھ)` distinct from `ه/ہ` by default** so aspirated Urdu words (`گھر` vs `گر`) never collide. | High-recall cross-corpus search across Arabic & Urdu without corrupting Urdu aspiration. |

### Display-Offset Mapping (`P1-6`)
- `passages.body_display` (NFC) is never overwritten.
- The tokenizer emits **0-based `[start, end)` Unicode scalar value (code point) offsets** back to `body_display` so `<mark>` snippets and reader highlights align identically on vocalized Arabic and Nastaliq ligatures across Dart (UTF-16), JS (UTF-16), and Rust (UTF-8).

---

## 2. Tantivy Index Schema & Facets

### 2.1 Primary Full-Text Index (`doc_type = 'passage'`)
- `doc_type` (`STRING | FAST`)
- `book_id` (`STRING | FAST | INDEXED`)
- `edition_id` (`STRING | FAST`)
- `passage_id` (`STRING | STORED`)
- `author_id` (`STRING | FAST`)
- `category_id` (`STRING | FAST`)
- `century_hijri` (`I64 | FAST`)
- `book_format` (`STRING | FAST`)
- `is_print_verified` (`U64 | FAST`)
- `is_footnote` (`U64 | FAST`) — enables Matn-only vs. Footnote-only search
- `body_exact` (`TEXT` with `islamic-exact` tokenizer, `WithFreqsAndPositions`)
- `body_broad` (`TEXT` with `islamic-broad` tokenizer, `WithFreqsAndPositions`)

### 2.2 Dictionary / Lughat Headword Index (`doc_type = 'dict_headword'`, `AMD-03`)
- Stored in a dedicated lightweight Tantivy index (`index/dict/`) for `<10 ms` p95 headword lookup:
  - `book_id` (`STRING | FAST`)
  - `entry_id` (`STRING | STORED`)
  - `passage_id` (`STRING | STORED`)
  - `headword_display` (`TEXT | STORED`)
  - `headword_exact` (`TEXT` with `islamic-exact`)
  - `headword_broad` (`TEXT` with `islamic-broad`)
  - `root_ar` (`STRING | FAST | STORED`)
- Supports exact match, prefix autocomplete (`EdgeNgram` or Tantivy prefix query), and broad fallback in a single sub-10ms query.

---

## 3. Query Capabilities & Scoped Bitset Filtering
- **Boolean & Proximity:** `AND` (`و`), `OR` (`أو`), `NOT` (`ليس`), exact phrase `"..."`, and `*` prefix/suffix wildcards.
- **Scopes (`search_scopes`):**
  - Static Book Set (`book_id IN (...)` via Tantivy bitset `TermSetQuery`).
  - Dynamic Rule (`category_id`, `author_id`, `century_hijri <= 8`, `is_print_verified = 1`, `book_format`) compiled to Tantivy fast-field range/term filters.
- **Incremental Indexing:** Installing a new `book.db` adds its passages to a new Tantivy segment without rebuilding existing segments; deleting/updating a book deletes `Term(book_id)` and commits.

---

## 4. Flutter-Rust FFI (`flutter_rust_bridge` v2) & Concurrency (`T-014`)
- **Mobile ABI Targets:** `aarch64-linux-android`, `armv7-linux-androideabi`, `aarch64-apple-ios`.
- **Memory Discipline on Mobile:**
  - Open `Index` with `MmapDirectory` (OS page-cache backed; do not load postings into Dart/Rust heap).
  - Cap `IndexWriter` heap budget during incremental book ingest on mobile (`15–32 MB` writer buffer) to stay well below OOM thresholds on 2–3 GB RAM phones.
  - Execute all queries on a dedicated Rust `tokio`/thread-pool worker via async `flutter_rust_bridge` futures so the Flutter UI thread (60/120 fps) never blocks.

---

## 5. Gate E Benchmark Specification (`T-015`)
Automated Rust Criterion + Mobile integration benchmark suite must validate:
1. **Dictionary Headword Lookup:** `< 10 ms` p95 across 500,000+ headword entries on mid-tier Android (`arm64-v8a`) and Desktop.
2. **Single-Term & Phrase Full-Text Search:** `< 10 ms` p95 for dictionary/indexed term queries and `< 50 ms` p95 for complex multi-book boolean/phrase queries on the Phase 2 5 GB representative corpus.
3. **Measured $\alpha_{\text{idx}}$ Overhead & Peak RSS:** Record exact `index_bytes / raw_text_bytes` ratio and peak RSS memory on Mobile & ARM64 server to lock `RequiredFreeDiskBytes(S, K)` and Oracle A1 budgets.
