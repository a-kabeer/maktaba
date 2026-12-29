---
name: urdu-pdf-ocr
description: Extract, verify, and package scanned or legacy-InPage Urdu Nastaliq (and embedded Arabic Quran/Hadith) PDF books for Maktabatul Kabeer into offline, schema-locked hybrid_pdf_unicode JSONL + provenance.json while preserving exact Urdu orthography, footnotes, and scholarly accuracy.
---

# Offline Urdu Nastaliq PDF OCR & Verification (`urdu-pdf-ocr`)

Use this skill whenever auditing, converting, verifying, or packaging scanned or legacy-InPage Urdu/Arabic PDF books for **Maktabatul Kabeer** (`E:\MaktabatulKabeer\`, `com.maktabatulkabeer.app`).

> **Authoritative Contracts (M0 Frozen):**
> - Per-page JSONL: `schemas/json/ocr-page-jsonl.schema.json` (Draft 2020-12, `additionalProperties: false`)
> - Sidecar provenance: `schemas/json/ocr-provenance.schema.json`
> - Read-only audit & 7 locked decisions: `docs/ocr/audit-report.md`
> - Active architecture SSOT: `docs/ADR-001_v1.3_unified.md`, `docs/02_corpus_ingestion_runbook.md`, `docs/08_domain_workflows_and_state_machines.md`, `docs/11_content_language_metadata_contract.md`

---

## 1. Non-Negotiable Rules

1. **100% Offline Runtime (Zero Cloud OCR):**
   - **Never** use Google Vision, Gemini Vision API, paid inference endpoints, remote OCR calls, telemetry uploads, or runtime model fetches.
   - Internet is permitted only during an explicit, one-time, SHA-256-pinned provisioning step. Production inference MUST run with outbound network disabled.
   - Model selection requires completing the M1 licensing & accuracy gate (no UTRNet `CC BY-NC-SA 4.0` weights in production without written commercial permission; no engine winner by assumption — `arabic_PP-OCRv5_mobile_rec` is a negative control).
2. **Read-Only Source Boundaries & Git Hygiene:**
   - Never modify, rename, or delete original PDFs (including `E:\MaktabatulKabeer\TAREEQ_IL_ALLAH.pdf`).
   - All book PDFs, ground-truth renders, and private texts MUST remain git-ignored (`*.pdf`) and excluded from distributable ZIPs.
   - **`E:\جبرئیل` is strictly read-only.** Never bypass legacy RC4 CryptoAPI encryption on `MaktabaJibreel.mdbx`.
3. **Locked Proofreading Marker Grammar (Zero Guessing):**
   - Never invent, paraphrase, silently spell-correct, or auto-complete unclear words, Quranic ayat, Hadith text, or citations.
   - Use ONLY the four locked markers:
     - `⟦?word?⟧` — uncertain Urdu/general token
     - `⟦MISSING⟧` — illegible, damaged, or missing span
     - `⟦AR?visible_text?⟧` — uncertain Arabic/Quran/Hadith span (mandatory human verification)
     - `⟦FN?⟧` — uncertain or unaligned footnote reference/marker
   - Do **not** use legacy `[?word?]` brackets.
4. **Preserve Exact Urdu/Arabic Orthography (NFC Only):**
   - Keep `ہ` (`U+06C1`), `ھ` (`U+06BE`), `ة` (`U+0629`), `ے` (`U+06D2`), `ں` (`U+06BA`), `ۂ` (`U+06C2`), `ک` (`U+06A9`), `ی` (`U+06CC`), `ڑ` (`U+0691`), `ڈ` (`U+0688`), `ٹ` (`U+0679`), and paired Arabic forms (`ه` `U+0647`, `ك` `U+0643`, `ي` `U+064A`, `ى` `U+0649`) strictly distinct.
   - Preserve `ZWNJ` (`U+200C`) in compound words (e.g., `خوب‌صورت`) and all Arabic harakaat (`[\u064B-\u065F\u0670]`).
   - Normalize final output to Unicode **NFC**. Never apply blanket Arabic→Urdu find/replace.
5. **Offsets, Headings & Footnotes Contract:**
   - All offsets (`headings[]`, `footnotes[].anchor_scalar_*`, highlights) are **0-based half-open Unicode scalar offsets `[scalar_start, scalar_end)` over NFC `body_display`**, matching `crates/tantivy-index/src/normalizer.rs` and `docs/08`.
   - **Heading text STAYS inside `body_display`**; `headings[]` is **required** (use `[]` when a page has no headings) and holds span annotations referencing `body_display`.
   - **Separate footnotes (`حواشی`)** into `footnotes[]` with `marker_index` (`>= 1` matching canonical `(¬N)` in `body_display`), `original_anchor` (literal printed anchor or `null`), optional `anchor_scalar_start`/`anchor_scalar_end`, and NFC `body_display`.
6. **`AMD-02` Fail-Closed & Public Publishing Gate:**
   - Raw OCR output MUST ALWAYS set **`is_print_verified: false`**.
   - Internal **`--staging-review`** builds are allowed when `needs_review` items exist.
   - **Public catalog / R2 promotion is hard-blocked** whenever any sacred-text verification (`⟦AR?...?⟧` or flagged Quran/Hadith passage) remains unresolved.
7. **Zero SQLite FTS5 & Zero Forbidden Fonts:**
   - All search indexing goes exclusively through **Rust Tantivy** (`text_exact` / `text_broad`).
   - Locked fonts only (SIL OFL 1.1): `Mehr Nastaliq Web` (Urdu), `Amiri` (Arabic reading), `Noto Sans Arabic` (Arabic UI), `Inter` (English/numerals). **Never** `Noto Nastaliq Urdu` or `Jameel Noori Nastaleeq`.
   - **Zero schema changes** to `schemas/sqlite/001_catalog.sql` or `002_book.sql`; preserve non-numeric `printed_page_label` in `passages.content_json` + `provenance.json`.
8. **Three-Zone Promotion Boundary:**
   - Zone A (**Offline Ingestion Workstation**): no network, no R2 creds, no Ed25519 private key. Emits staged artifacts + `handoff-manifest.sha256`.
   - Zone B (**Controlled Offline Ed25519 Signer**): verifies `handoff-manifest.sha256` & publishing gate, signs RFC 8785 JCS manifest, emits `catalog-v1.json` + `.sig` + attestation.
   - Zone C (**Online R2 Promoter**): public key trust bundle only (**zero** private-key access), verifies digests + signature + anti-rollback, uploads immutable artifacts and promotes signed manifest last.

---

## 2. Offline Pipeline Workflow (Gated Milestones)

1. **Preflight (Language-Aware, Page-by-Page):**
   - Parameterize classifier by authoritative `language` (`ur` | `ar` | `en`) so valid English Unicode PDFs are never misclassified as legacy InPage gibberish due to low Arabic-script ratio.
   - Treat selectable PDF text as **untrusted** until verified (check Arabic/Latin script ratios, PUA, control chars, `U+FFFD`, font encodings, and `ToUnicode` CMaps).
   - Route `valid_unicode_text` directly `preflighted → validated` (skip OCR); route `legacy_or_garbled_text` and `image_only` to OCR; on `mixed_or_uncertain`, allow region-level merge **only** across provably clean non-overlapping bands — otherwise run full-page OCR and flag `needs_review`.
2. **Render & Conservative Preprocessing:**
   - Render PDF pages locally at **300 DPI** default (**400 DPI** controlled retry for degraded scans).
   - Mild deskew / orientation fix / grayscale normalization only — avoid aggressive binarization that erases Urdu *nuqtay* or *tashkeel*.
3. **Offline OCR Adapter Execution (Restartable & Lease-Fenced):**
   - Run through the engine-agnostic `OCRAdapter` interface (`tools/maktaba-ocr/`).
   - Track per-page state in the local SQLite job ledger (zero FTS5) with monotonic **`lease_generation`** fencing tokens verified on every CAS commit (rejecting stale writes from expired workers).
   - Never report confidence at finer granularity than the engine provides.
4. **QA & Schema Validation:**
   - Validate every page line-by-line against `schemas/json/ocr-page-jsonl.schema.json` (`body_display` not `text`, integer/null `printed_page_no` & `volume_no`, exact `uncertain_tokens` ↔ `ocr_uncertain_count` parity, NFC check, marker grammar check).
   - Store all run/model/route/classifier/gate/lease metadata exclusively in sidecar `provenance.json` (`schemas/json/ocr-provenance.schema.json`).
   - Store validated per-page JSON + `record_sha256` inside the local SQLite ledger row and materialize final JSONL deterministically from committed rows only (`pdf_page_no ASC`).
   - Run `fsync` + atomic rename before exposing completed JSONL.
5. **Packaging Bridge (`tools/maktaba-ingest`, M6):**
   - Populate `passages`, `footnotes`, and verified `page_mappings` for `hybrid_pdf_unicode` (preserve optional `printed_page_label` inside `passages.content_json`).
   - Linearize companion PDF via `qpdf --linearize`, pack `.db.zst` (dual SHA-256 + `PRAGMA quick_check`), index in Rust Tantivy, hand off through Zones A → B → C.

---

## 3. Frozen Per-Page JSONL Example

```json
{
  "schema_version": 1,
  "book_id": "tareeq-il-allah",
  "edition_id": "ed-sample-1",
  "version": 1,
  "language": "ur",
  "book_format": "hybrid_pdf_unicode",
  "pdf_page_no": 2,
  "volume_no": 1,
  "printed_page_no": 1,
  "printed_page_label": null,
  "body_display": "ابتدائی متن (¬1) اور ⟦AR?إِنَّمَا الْأَعْمَالُ?⟧ نیز ⟦?مشتبہ?⟧ لفظ۔",
  "headings": [
    {
      "level": 1,
      "scalar_start": 0,
      "scalar_end": 11,
      "text": "ابتدائی متن"
    }
  ],
  "footnotes": [
    {
      "marker_index": 1,
      "original_anchor": "۱",
      "anchor_scalar_start": 12,
      "anchor_scalar_end": 16,
      "body_display": "حوالہ برائے صفحہ ۱"
    }
  ],
  "uncertain_tokens": [
    "⟦AR?إِنَّمَا الْأَعْمَالُ?⟧",
    "⟦?مشتبہ?⟧"
  ],
  "ocr_uncertain_count": 2,
  "is_print_verified": false,
  "rights_status": "restricted_hidden"
}
```
*(Verify scalar offsets programmatically on NFC `body_display` in every test fixture; never store provenance fields inside JSONL.)*
