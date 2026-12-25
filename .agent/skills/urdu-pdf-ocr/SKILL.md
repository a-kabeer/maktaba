---
name: urdu-pdf-ocr
description: Extract, verify, and package scanned Urdu Nastaliq (and embedded Arabic Quran/Hadith) PDF books for Maktabatul Kabeer into search-ready hybrid_pdf_unicode JSONL while preserving exact Urdu orthography, footnotes, and scholarly accuracy.
---

# Urdu Nastaliq PDF OCR & Verification (`urdu-pdf-ocr`)

Use this skill whenever converting scanned Urdu PDF books into searchable/structured text for **Maktabatul Kabeer** (`E:\MaktabatulKabeer\`).

## 1. Non-Negotiable Rules
1. **Read-Only Source:** Never modify, rename, or delete original PDF files (and never touch `E:\جبرئیل`).
2. **Zero Guessing on Religious Text:** Never invent, paraphrase, or auto-complete unclear words, Quranic verses, Hadith text, or author citations. Wrap any uncertain word/reading in `[?word?]`.
3. **Preserve Exact Urdu/Arabic Orthography (NFC):**
   - Keep `ہ` (`U+06C1`), `ھ` (`U+06BE`), `ة` (`U+0629`), `ے` (`U+06D2`), `ں` (`U+06BA`), `ۂ` (`U+06C2`) strictly distinct.
   - Preserve ZWNJ (`U+200C`) in compound words (e.g., `خوب‌صورت`).
   - Normalize final output to Unicode **NFC**.
4. **Separate Footnotes (`حواشی`):** Always extract footnotes separately from main body text (`matn`) with marker indices (`marker_index`).
5. **`AMD-02` Print-Verification Guardrail:** OCR output MUST always be tagged **`is_print_verified: false`** (`book_format: "hybrid_pdf_unicode"`) until human proofreading and edition/source-hash verification are completed.
6. **Search Engine Rule:** Feed verified OCR text into **Rust Tantivy** (`text_exact` / `text_broad`) only — **zero SQLite FTS5**.
7. **Typography Rule:** Preview/export only with locked SIL OFL 1.1 fonts (`Mehr Nastaliq Web` for Urdu, `Amiri` for Arabic reading). Zero `Noto Nastaliq Urdu`.

## 2. Recommended Workflow (Pilot First)
1. **Pilot Before Bulk:** Always run **5–10 representative pages** first (title page, dense Nastaliq prose, page with `حواشی`, page with Arabic Quran/Hadith quote) and review accuracy before processing an entire book.
2. **Render Pages:** Convert PDF pages to crisp grayscale/high-contrast PNGs at **`300 DPI`** (`pdf_page_no` starting at `1`).
3. **Multimodal Vision OCR:** Prefer Gemini Vision API (`gemini-api-cli` skill) over classic Tesseract for Nastaliq ligatures and *nuqtay*. Process page-by-page with strict JSON output.
4. **Rule-Based QA:**
   - Verify valid UTF-8 & NFC normalization.
   - Confirm every `pdf_page_no` is accounted for (no skipped/duplicated pages).
   - Count and review every `[?...?]` uncertain token.
   - Check Quran/Hadith lines with a human reviewer.
5. **Package for Maktabatul Kabeer:** Output JSONL records containing:
   - `book_id`, `edition_id`, `pdf_page_no`, `printed_page_no` (nullable), `volume_no` (nullable)
   - `body_display` (NFC main text)
   - `footnotes`: `[{ "marker_index": 1, "body_display": "..." }]`
   - `is_print_verified: false`
   - `ocr_uncertain_count`: integer count of `[?...?]` tokens
   - `rights_status`: one of `public_domain`, `authorized_partner`, `open_license`, `restricted_hidden`

## 3. Page OCR Prompt Template (Use With Vision Model)
```text
Transcribe this scanned Urdu Nastaliq book page verbatim into JSON.
Rules:
- Keep exact Urdu spelling; never confuse ہ/ھ, ے/ی, ں/ن, ۂ/ہ, or ة/ہ.
- Preserve ZWNJ (U+200C) in compounds where present.
- Preserve embedded Arabic Quran/Hadith text exactly as printed (do not translate or modernize).
- Separate footnotes (حواشی) from the main text.
- If any word or diacritic is unclear, wrap it as [?best_guess?]. Never guess missing text.
- Return ONLY valid JSON:
{
  "printed_page_no": null,
  "headings": [],
  "body_display": "",
  "footnotes": [{"marker_index": 1, "body_display": ""}],
  "uncertain_tokens": []
}
```
