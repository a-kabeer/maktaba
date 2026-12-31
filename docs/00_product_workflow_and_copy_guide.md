# Product Workflow & Plain-Language Copy Guide

## 1. Language Priority
1. **Default & First Priority:** **Urdu (`ur`, RTL)** for both App UI and Book Corpus.
2. **Secondary / Future-Ready:** **Arabic (`ar`, RTL)** (ready for future expansion).
3. **Optional Minimal UI:** **English (`en`)** UI-only strings where helpful.

## 2. Locked Typography (Self-Hosted SIL OFL 1.1)
| Role | Font Family | Rule |
| :--- | :--- | :--- |
| Urdu prose (Mandatory Default) | `Mehr Nastaliq Web` | Mandatory Urdu default; ONLY allowed Nastaliq font (zero `Noto Nastaliq Urdu`, zero `Jameel Noori Nastaleeq`, **zero silent fallback**) |
| Urdu Naskh performance toggle (Explicit Opt-In, `ACT-09` — `MKB-96`) | `Amiri` *(Proposed / Unverified — Spec Only, Not Yet Implemented)* | Explicit user-controlled toggle only (default `OFF`; never silently enabled by RAM, API level, or heuristics); gated on Urdu glyph (`ٹ، ڈ، ڑ، ں، ے، ہ، ھ، ک، گ`) & `ZWNJ` shaping verification across Android (API 24–28 & 33+), Desktop, and Web |
| Arabic reading / Quran / Hadith | `Amiri` | High legibility with diacritics |
| Arabic / Urdu UI chrome, headers & badges | `Noto Sans Arabic` | Bundled crisp sans-serif UI font (strictly distinct from unbundled `Noto Naskh Arabic`) |
| English / numerals | `Inter` | Clean sans-serif |

> **Fallback & Budget Boundary (`MKB-96` — Specification-Only, Not Yet Implemented):** **`Noto Naskh Arabic`** is **unbundled** and serves only as a Naskh serif fallback candidate if `Amiri` fails Urdu glyph/`ZWNJ` shaping verification; adopting it requires measuring its binary-size impact against the `< 30 MB` provisional `arm64-v8a` budget. Plain-language UI labels for the opt-in toggle MUST avoid font/API jargon (e.g., `اردو خط: نستعلیق (معیاری)` vs. `نسخ (ہلکا اور تیز)`).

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
| `pdf_with_toc_index` | `PDF` *(with navigable `فہرستِ مضامین`)* |
| `hybrid_pdf_unicode` | `متن + PDF` |
| `Format` | `قسم` |
| `SQLite`, `Tantivy`, `Zstd`, `SHA-256`, `Ed25519` | *Never show in UI* |
| `Loading catalog…` | `فہرست لوڈ ہو رہی ہے…` |
| `Failed to load catalog from API.` | `فہرست لوڈ نہ ہو سکی۔` |
| `No matching books.` | `کوئی کتاب نہیں ملی۔` |
| Unverified print status | `ترقيم رقمي` |
| Verified print status (`AMD-02`) | `موافق للمطبوع` |

## 5. Exact Citation (`حوالہ`) Templates
- **Urdu — Single Volume (Digital):**
  `{excerpt} — {title} ({author})، ص {page}`
- **Urdu — Multi-Volume (`AMD-02` Verified):**
  `{excerpt} — {title} ({author})، ج {vol}، ص {page} [موافق للمطبوع]`
- **Arabic — Single / Multi-Volume:**
  `{excerpt} — {title} ({author})، ج {vol}، ص {page}` *(append `[موافق للمطبوع]` only if `AMD-02` verified)*
- **Numerals:** Respect user setting — **Western** (`123`) by default for Urdu UI, optional **Arabic-Indic** (`١٢٣`).

## 6. Sync Conflict, Safe Sign-Out & Offline UX Copy
| Scenario | User-Friendly Urdu Copy |
| :--- | :--- |
| **Sync Conflict (`conflict_of_id`)** | `اس نوٹ کا ایک اور نسخہ محفوظ ہو گیا ہے تاکہ آپ کی کوئی تحریر ضائع نہ ہو۔ براہِ کرم دونوں نسخوں کا موازنہ کر لیں۔` |
| **Safe Sign-Out (Unsynced Notes)** | `آپ کے کچھ نوٹس ابھی محفوظ نہیں ہوئے۔ باہر نکلنے سے پہلے محفوظ کرنے کا انتظار کریں۔` |
| **Safe Sign-Out (Clean)** | `کیا آپ اکاؤنٹ سے باہر نکلنا چاہتے ہیں؟ آپ کی ڈاؤن لوڈ شدہ کتابیں اس آلے پر محفوظ رہیں گی۔` |
| **Offline Mode** | `آپ ابھی آف لائن ہیں۔ محفوظ کتابوں کا مطالعہ اور تلاش جاری رکھ سکتے ہیں۔` |
| **Download Failed** | `کتاب ڈاؤن لوڈ نہیں ہو سکی۔ انٹرنیٹ چیک کر کے دوبارہ کوشش کریں۔` |
