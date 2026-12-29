# Maktabatul Kabeer — M1 10-Page Nastaliq Go/No-Go Smoke Test Report

- **Date:** 2026-12-26
- **Verdict:** **`NO-GO` — Tier 1 Fails Mandatory `Nastaliq exact Unicode CER <= 5%` Hard Gate**
- **Authorization Scope:** M1 ONLY. **STOPPED immediately at the failed M1 gate** — zero M2/M3/M4/M5/M6 bulk pipeline implementation started.
- **License Manifest:** [model-and-data-licenses.md](./model-and-data-licenses.md) / [model-and-data-licenses.json](./model-and-data-licenses.json)
- **Host Profile:** Windows x86_64, `4` logical CPUs, `7.87 GB` RAM, `109 GB` free on `E:` (CPU-only baseline tested with `OMP_THREAD_LIMIT=1`).
- **Offline Execution:** Verified — Tesseract ran locally with `--tessdata-dir E:\MaktabatulKabeer\build\ocr-m1-smoke\tessdata` and proxy environment variables cleared; zero runtime model fetches.
- **Source Integrity:** `E:\MaktabatulKabeer\TAREEQ_IL_ALLAH.pdf` untouched (`SHA-256: 7541b73e1365abaca1168738ea2f9e19e3b215e99f94dd29aecf62ccf94b378e`), git-ignored; `E:\جبرئیل` never accessed.

> [!CAUTION]
> **Draft Ground Truth Status (`draft_pending_human_signoff`):**
> The 10 `TAREEQ_IL_ALLAH.pdf` ground-truth transcripts in git-ignored `build/ocr-m1-smoke/gt_draft/` were transcribed visually from 300 DPI PNG renders by the agent **without copying OCR output**, and are **awaiting your human sign-off** before treating exact decimals as finalized M1 records.
> However, the **`NO-GO`** conclusion is already mathematically unambiguous: even on the three cleanest pure-Nastaliq prose pages (`p05`, `p16`, `p18` — zero tables, zero Arabic ayat), the best Tier 1 candidate (`tesseract 5.5.6 + urd_naw`) hits **`8.23%–9.82%` CER and `38.13%–40.99%` WER**, plus **`13.33%` CER** on the exact synthetic Urdu fixture (`urdu_distinct_letters`) and **`42.62%` CER** on the exact Arabic paired-forms fixture (`arabic_paired_forms`).

---

## 1. Benchmark Setup

### 1.1 Selected 10 Representative Pages (`TAREEQ_IL_ALLAH.pdf`, 300 DPI Grayscale)

All 10 pages come strictly from **`pdf_page_no` 2–30** (all verified `legacy_or_garbled_text` in [audit-report.md](./audit-report.md)), rendered at **`300 DPI` grayscale** (`1300×2255 px`) into git-ignored `build/ocr-m1-smoke/pages/`:

| PDF Page | Printed Page | Category | Layout Class |
| :---: | :---: | :--- | :--- |
| `p02` | `۳` | `ur_nastaliq` | Metadata / publication details table |
| `p03` | `۴` | `ur_nastaliq` | Table of contents (`فہرست`, ruled 2-column grid) |
| `p04` | `۵` | `mixed_ur_ar` | Title + Bismillah + Arabic khutbah + Surah al-Muzzammil (73:8–10) |
| `p05` | `۶` | `ur_nastaliq` | Dense Nastaliq prose + section heading + poetry couplet |
| `p10` | `۱۱` | `mixed_ur_ar` | Section heading + vocalized Hadith + citation + poetry |
| `p11` | `۱۲` | `mixed_ur_ar` | Vocalized Hadith + heading + dense prose |
| `p13` | `۱۴` | `mixed_ur_ar` | Poetry + Hadith + citation + embedded English `(Push)` |
| `p16` | `۱۷` | `ur_nastaliq` | Section heading + dense Nastaliq prose |
| `p18` | `۱۹` | `ur_nastaliq` | Dual section headings + dense Nastaliq prose |
| `p30` | `۳۱` | `mixed_ur_ar` | Closing dua + Arabic salawat + boxed poetry + attribution |

### 1.2 Candidates Executed & Provisioning Blockers

| Candidate | Status | Notes |
| :--- | :--- | :--- |
| **Tesseract `5.5.6` + `urd_naw`** (`--psm 6` & `--psm 3`) | **Executed** | Pinned commit `1b7ada6f9ed0e165f06b3212500e1433fdf4dfc7` (`Apache-2.0`). |
| **Tesseract `5.5.6` + `urd`** (`tessdata_best`, `--psm 6`) | **Executed** | Pinned commit `e12c65a915945e4c28e237a9b52bc4a8f39a0cec` (`Apache-2.0`, Urdu baseline). |
| **Tesseract `5.5.6` + `ara`** (`tessdata_best`, `--psm 6`) | **Executed** | Same commit (`Apache-2.0`, Arabic baseline / Urdu negative control). |
| **PaddleOCR PP-OCRv5 / `arabic_PP-OCRv5_mobile_rec`** | **Blocked on Host** | Isolated venv install (`paddlepaddle==3.3.1`, `paddleocr==3.8.0`) failed resolving `aiohttp>=3.8.0` via PyPI (transient network/mirror failure). Kept in manifest as `research_only` negative control (Issue #18532). |

---

## 2. Exact Unicode CER / WER Results (`TAREEQ_IL_ALLAH.pdf`, 10 Pages, `11,696` Draft GT Scalars)

Metric rules: **NFC normalization + whitespace-run collapse ONLY; zero letter folding, zero diacritic stripping.** All percentiles computed over per-page scores.

| Run | Subset | Pages | GT Chars | CER `p50` | CER `p90` | CER `max` | CER `mean` | WER `p50` | Latency `p50` / `max` | Peak RSS `max` | Gate (`<= 5%`) |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`tesseract_urd_naw_psm3`** | Overall | 10 | 11,696 | **13.55%** | **33.59%** | **43.63%** | **19.00%** | — | `1.77s` / `2.45s` | `42.5 MB` | **FAIL** |
| | `ur_nastaliq` | 5 | 5,560 | **9.82%** | **38.77%** | **43.63%** | **20.54%** | `40.99%` | — | — | **FAIL** |
| | `mixed_ur_ar` | 5 | 6,136 | **14.72%** | **25.65%** | **32.48%** | **17.46%** | `47.62%` | — | — | **FAIL** |
| **`tesseract_urd_naw_psm6`** | Overall | 10 | 11,696 | 15.25% | 42.28% | 80.55% | 22.86% | — | `1.71s` / `2.95s` | `42.8 MB` | **FAIL** |
| | `ur_nastaliq` | 5 | 5,560 | 9.82% | 56.85% | 80.55% | 25.88% | `40.99%` | — | — | **FAIL** |
| | `mixed_ur_ar` | 5 | 6,136 | 15.78% | 29.64% | 38.03% | 19.84% | `50.00%` | — | — | **FAIL** |
| **`tesseract_urd_psm6`** | Overall | 10 | 11,696 | 35.17% | 55.28% | 91.69% | 42.25% | — | `1.69s` / `2.72s` | `36.8 MB` | **FAIL** |
| | `ur_nastaliq` | 5 | 5,560 | 31.89% | 70.23% | 91.69% | 44.45% | `82.06%` | — | — | **FAIL** |
| | `mixed_ur_ar` | 5 | 6,136 | 36.96% | 49.37% | 51.23% | 40.05% | `87.62%` | — | — | **FAIL** |
| **`tesseract_ara_psm6`** | Overall | 10 | 11,696 | 55.58% | 64.77% | 91.37% | 59.06% | — | `3.68s` / `6.61s` | `44.9 MB` | **FAIL** |
| | `ur_nastaliq` | 5 | 5,560 | 58.90% | 79.55% | 91.37% | 63.54% | `96.47%` | — | — | **FAIL** |
| | `mixed_ur_ar` | 5 | 6,136 | 53.50% | 57.83% | 58.15% | 54.57% | `97.44%` | — | — | **FAIL** |

### Per-Page Breakdown (`tesseract_urd_naw_psm3` vs `tesseract_urd_naw_psm6`)

| Page | Category | GT Chars | `urd_naw --psm 3` CER | `urd_naw --psm 3` WER | `urd_naw --psm 6` CER | Note |
| :---: | :--- | :---: | :---: | :---: | :---: | :--- |
| `p02` | `ur_nastaliq` | 573 | 43.63% | 82.69% | 21.29% | 2-column key-value layout scramble |
| `p03` | `ur_nastaliq` | 915 | 31.48% | 70.09% | 80.55% | `--psm 6` dropped 17/24 TOC rows; `--psm 3` recovered 685 chars |
| `p04` | `mixed_ur_ar` | 1,099 | 32.48% | 62.81% | 38.03% | Dropped Bismillah + opening khutbah line; Quran 73:8–10 mangled |
| `p05` | `ur_nastaliq` | 1,325 | **8.23%** | **38.13%** | **8.23%** | Cleanest pure Nastaliq prose page — still > 5% gate |
| `p10` | `mixed_ur_ar` | 1,324 | 12.31% | 47.62% | 13.60% | Missed first Hadith line in `--psm 6`; corrupted Hadith harakaat |
| `p11` | `mixed_ur_ar` | 1,461 | 14.72% | 44.89% | 14.72% | Vocalized Hadith + dense prose |
| `p13` | `mixed_ur_ar` | 1,331 | 15.40% | 49.32% | 15.78% | Hadith corrupted; `(Push)` became `)۱۱ا(` |
| `p16` | `ur_nastaliq` | 1,477 | 9.82% | 39.71% | 9.82% | Pure dense prose — still > 5% gate |
| `p18` | `ur_nastaliq` | 1,270 | 9.53% | 40.99% | 9.53% | Pure dense prose + headings — still > 5% gate |
| `p30` | `mixed_ur_ar` | 921 | 12.38% | 46.67% | 17.05% | Arabic dua + boxed poetry |

---

## 3. Issue #18532 Urdu/Arabic Code-Point Regression Suite (100% Exact Ground Truth)

Rendered locally with bundled SIL OFL 1.1 fonts (`MehrNastaliqWeb.ttf` for Urdu, `Amiri-Regular.ttf` for Arabic) via PyMuPDF Story (HarfBuzz RTL shaping) at 200 DPI grayscale; executed with `--psm 7` (single-line mode). Zero forbidden fonts.

| Fixture | Ground Truth (Exact NFC) | `urd_naw` CER / Missing | `urd` CER / Missing | `ara` CER / Missing |
| :--- | :--- | :--- | :--- | :--- |
| `issue_18532_canonical` | `وہ ڈاکٹر بننا چاہتی ہے۔` | **0.00%** / `0` (`وہ ڈاکٹر بننا چاہتی ہے۔`) | 26.09% / `2` (`وہ ڈاکٹر بن پا :یی ہے۔`) | 65.22% / `10` (`وه ل با جا سه -`) |
| `urdu_distinct_letters` | `گھر میں ہفتہ اور پڑھائی کے لیے ٹھنڈا پانی ہے۔` | **13.33%** / `1` (`...پڑھاتی کے کے ٹمنڑا...`) | 26.67% / `2` (`گر مس ہف...`) | 64.44% / `9` (`ار كل مشر...`) |
| `urdu_hamza_zwnj` | `خوب‌صورت سایۂ عرش اور قرآن و سنت کا علم۔` | **7.50%** / `2` (**dropped `U+200C` ZWNJ**, **`ۂ` → `ز`**) | 17.50% / `2` (`...سای حرش...`) | 37.50% / `3` (`ب صورت ماي...`) |
| `arabic_paired_forms` | `إِنَّمَا الْأَعْمَالُ بِالنِّيَّاتِ كتاب وسنة وصلاة على النبى` | **42.62%** / `7` (**`ة`→`ۃ`, `ك`→`ت`, `ي`/`ى`→`ی`, stripped harakaat**) | 39.34% / `6` | **22.95%** / `2` (still missed `ت`/`ي` & harakaat) |

**Key Regression Finding:** `urd_naw` passes the single short Issue #18532 phrase (`0.00%`), **but** drops `ZWNJ` (`U+200C`), corrupts `ۂ` (`U+06C2` → `ز`), loses *nuqtay* on `ٹھنڈا` / `پڑھائی` / `ہفتہ`, and fails badly on Arabic (`ة`→`ۃ`, `ك`→`ت`, `ي`/`ى`→`ی`, harakaat loss — `42.62%` CER). `ara` folds Urdu `ہ` (`U+06C1`) → Arabic `ه` (`U+0647`) and cannot read Nastaliq (`64–65%` CER).

---

## 4. Verbatim Failure Samples (`TAREEQ_IL_ALLAH.pdf`)

1. **`p04` (`urd_naw --psm 3`) — Sacred Text (Quran 73:8–10) & Missing Line:**
   - **Expected:** `اَلْحَمْدُ لِلّٰهِ وَ كَفٰى...` followed by `فَاَعُوْذُ... وَ اذْكُرِ اسْمَ رَبِّكَ وَ تَبَتَّلْ اِلَيْهِ تَبْتِيْلًا... وَ اهْجُرْهُمْ هَجْرًا جَمِيْلًا`
   - **Actual:** *(Opening khutbah line dropped completely)*; `اَعُودباللہ... وادْکُرسم ریَک وَتبثلّ الیہ تییلان... وامُجرُمْ مَجرا جمیّلان`
2. **`p05` (`urd_naw --psm 3`) — Nastaliq Ligatures & Proper Nouns:**
   - **Expected:** `رحمۃ اللہ علیہ` / `شاہ عبدالغنی` / `مولانا یحییٰ` / `گھر کے صحن میں ٹہل ٹہل کر روتے` / `پہلے زمانہ`
   - **Actual:** `رحمۃ اللد علیہ` / `شاہ عبداتی` / `مولانای` / `گھر کے من میں ہل نہل کرروتے` / `پیلے زمانہ`
3. **`p13` (`urd_naw --psm 3`) — Hadith & Mixed English:**
   - **Expected:** `لَعَنَ اللّٰهُ النَّاظِرَ وَ الْمَنْظُوْرَ إِلَيْهِ` and `پش (Push) کرے گا`
   - **Actual:** `والعن اللہ الّا ظرالْمنُورالیہ` and `پیش )۱۱ا( کرے گا`
4. **`p10` (`urd_naw --psm 6`) — Footnote/Citation & Hadith:**
   - **Expected:** `شَابٌّ نَشَأَ فِيْ عِبَادَةِ رَبِّهِ` / `ابن حجر عسقلانی` / `بدر الدین عینی`
   - **Actual:** *(First Hadith line dropped completely under `--psm 6`)* / `این جر عسقلانی` / `بدرالدین ئینی`

---

## 5. Gate Verdict & Next Options (NO-GO — Zero Threshold Weakening)

**Verdict: `NO-GO` for Tier 1 Tesseract (`urd_naw` / `urd` / `ara`).**
Even if human proofreading shifts exact decimals by ±1%, `urd_naw` fails the locked **`<= 5%` exact Unicode Nastaliq CER** gate across **every single page tested** (best page `p05` = `8.23%`, overall `p50` = `13.55%`, `mixed_ur_ar p50` = `14.72%`, WER `p50` = `40.99%`).

### Recommended Legally Cleared Paths (Decision Required Before M2)

1. **Tier 2 — Offline Local Open-Weights OCR / Compact VLM Evaluation (Recommended Next Experiment):**
   - Evaluate **permissively licensed (`Apache-2.0` / `MIT`)** open-weights multimodal/document OCR models running **100% offline** (e.g., `Qwen2.5-VL` / `Qwen3-VL` Apache-2.0 family, `LightOnOCR` / `OlmOCR` / `Chandra` / `DeepSeek-OCR` — verify exact license card & commit before downloading!).
   - **Hardware reality note:** This local Windows laptop has **`7.87 GB` RAM, `4` logical CPUs, no dedicated GPU** — viable for tiny CPU quantized tests only (`~2–4B` quantized may run slowly at 10–60s/page). For **500+ books** at acceptable throughput, recommend either a dedicated offline workstation GPU (16–24 GB VRAM) or a rented temporary offline-sandboxed GPU batch host (zero R2/signing keys, verified SHA-256 handoff back to Zone A).
2. **Tier 3 — Fine-Tuned Recognition Model (Conditional Custom Track):**
   - Only after completing **Addendum #4** (pre-training source Unicode audit for zero silent folding) and clearing font/text rights (e.g., synthetic training rendered with **SIL OFL 1.1 `Mehr Nastaliq Web` + `Amiri`** instead of `Jameel Noori Nastaleeq`!).
   - Note: `PuristanLabs1/urdu-ocr-1M` cannot enter commercial training until C4/MC4 text & `Jameel Noori` font rights are resolved.
3. **Human GT Sign-Off Prerequisite:**
   - Please review/edit the 10 draft transcripts in `build/ocr-m1-smoke/gt_draft/p{02,03,04,05,10,11,13,16,18,30}.txt` so any Tier 2 benchmark runs against **human-signed-off** ground truth.
4. **Optional Companion Check:**
   - Once PyPI mirror stabilizes, optionally run `arabic_PP-OCRv5_mobile_rec` in `build/ocr-m1-smoke/venv-paddle/` strictly to log the Issue #18532 negative-control baseline side-by-side. (It is NOT expected to pass.)

**STOP — Awaiting your Go/No-Go decision and direction on Tier 2 / Tier 3 + human sign-off on the 10 draft GT files. No M2–M6 pipeline code has been written.**
