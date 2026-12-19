# Product Workflow & Plain-Language Copy Guide

## 1. Language Priority
1. **Default & First Priority:** **Urdu (`ur`, RTL)** for both App UI and Book Corpus.
2. **Secondary / Future-Ready:** **Arabic (`ar`, RTL)** (ready for future expansion).
3. **Optional Minimal UI:** **English (`en`)** UI-only strings where helpful.

## 2. Locked Typography (Self-Hosted SIL OFL 1.1)
| Role | Font Family | Rule |
| :--- | :--- | :--- |
| Urdu prose & UI | `Mehr Nastaliq Web` | ONLY allowed Nastaliq font (zero `Noto Nastaliq Urdu`) |
| Arabic reading / Quran / Hadith | `Amiri` | High legibility with diacritics |
| Arabic UI / headers / badges | `Noto Sans Arabic` | Crisp, compact UI labels |
| English / numerals | `Inter` | Clean sans-serif |

## 3. Core User Workflows
1. **Browse Library (`کتب خانہ`):** Default Urdu-first book list with instant search by title, author, or language.
2. **Read (`مطالعہ`):** Open any book directly in Reader with separated footnotes (`حواشی`), optional diacritic toggle, and 4 reading themes (`Light`, `Sepia`, `Dark`, `AMOLED`).
3. **Copy Citation (`حوالہ`):** Copies passage text with title, author, volume, and page. Adds `[موافق للمطبوع]` **only** when `AMD-02` verification passes.
4. **Take Notes (`نوٹس`):** Local-first RTL rich-text notes kept strictly separate from book content.

## 4. Plain-Language Copy Dictionary (Zero Jargon)
| Avoid (Internal / Technical) | Use (User-Friendly) |
| :--- | :--- |
| `API: ok / database` | `آن لائن` |
| `API: offline` | `آف لائن` |
| `Refresh API status` | `دوبارہ جانچیں` |
| `unicode` | `متن` |
| `pdf_only` | `PDF` |
| `hybrid_pdf_unicode` | `متن + PDF` |
| `Format` | `قسم` |
| `SQLite`, `Tantivy`, `Zstd`, `SHA-256`, `Ed25519` | *Never show in UI* |
| `Loading catalog…` | `فہرست لوڈ ہو رہی ہے…` |
| `Failed to load catalog from API.` | `فہرست لوڈ نہ ہو سکی۔` |
| `No matching books.` | `کوئی کتاب نہیں ملی۔` |
| Unverified print status | `ترقيم رقمي` |
| Verified print status (`AMD-02`) | `موافق للمطبوع` |
