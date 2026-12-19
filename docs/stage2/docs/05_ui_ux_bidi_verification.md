# `docs/05_ui_ux_bidi_verification.md` — UI/UX, RTL/BiDi, Typography & Print Verification (Rev 1.3)

**Scope:** Flutter (Mobile) & Tauri/React (Desktop/Web) UI architecture, RTL/BiDi layout rules, Arabic/Urdu Nastaliq typography, ICU MessageFormat, `is_print_verified` (`موافق للمطبوع`) guardrail (`AMD-02`), and `passage_anchors` Hadith/Tafsir precision (`AMD-04`).

---

## 1. Adaptive Scholarly Ergonomics (`ui-ux-pro-max`)
- **Desktop (Tauri 2 + React):** Multi-tab workspace (`Ctrl+D` / `Ctrl+W`), dockable TOC (`toc_nodes`) and Search Preview pane (`v1.1`), keyboard-driven navigation, and `v1.1` split-pane (Matn↔Sharh, Arabic↔Urdu, Unicode↔PDF).
- **Mobile (Flutter 3.x):** Distraction-free reader, ≤5 bottom-navigation destinations, minimum `44×44 px` touch targets with ≥8 px spacing, Light / Sepia / Dark / AMOLED palettes with ≥4.5:1 text contrast.
- **Accessibility:** Semantic labels on all icon buttons, screen-reader announcements for page/volume transitions, and reduced-motion support.

---

## 2. RTL / BiDi, Typography & ICU Localization (`AMD-07`)
- **Logical Layout Only:** Use `EdgeInsetsDirectional` / `AlignmentDirectional` in Flutter and CSS logical properties (`margin-inline-start`, `text-align: start`) in React/Next.js. Never hardcode `left`/`right` for directional spacing.
- **BiDi Isolation:** Wrap mixed-script citations, book titles, and user notes in `dir="auto"` / Unicode FSI–PDI isolation so Latin/numeral spans never scramble Arabic/Urdu punctuation.
- **Per-Script Typography:**
  - Independent font family, size, line-height, and color settings for **Quran**, **Hadith**, **Urdu (Nastaliq)**, **Arabic (Naskh)**, and **English**.
  - Base mobile binary bundles compact Arabic Naskh (`Amiri` / Noto Naskh); 10+ MB Urdu Nastaliq (`Jameel Noori Nastaleeq` / `Noto Nastaliq Urdu`) is delivered via signed on-demand R2 font pack (`fonts/{pack_id}/v{ver}/font.tar.zst`) and cached offline permanently.
  - **Harakat Toggle:** Non-destructive display toggle stripping Arabic diacritics (`[\u064B-\u065F\u0670]`) at render time without mutating `body_display`.
- **ICU MessageFormat (`T-019`):** Externalize 100% of UI strings into ICU `.arb` / JSON bundles (`ar` 6 CLDR plural forms, `ur` 2 forms, `en` 2 forms). Never concatenate translated fragments.

---

## 3. Strict `is_print_verified` (`موافق للمطبوع`) UI Guardrail (`AMD-02`, `T-017`)
- The `موافق للمطبوع` ("Print-Verified") badge and *"Print-Verified Editions Only"* search filter **MUST NEVER** be displayed for a book unless:
  1. `catalog.db:books.is_print_verified == 1` AND `book.db:book_meta.is_print_verified == 1`, AND
  2. Valid editorial/provenance attestation metadata (`edition_label`, `publisher_id`, `source_hash`) is present in `book_meta` inside the Ed25519-verified manifest.
- Books with `is_print_verified == 0` display an explicit neutral badge (*"Digital Pagination"* / *"ترقيم رقمي"*) and omit print-verified claims from `حوالہ` Copy-with-Citation output.

---

## 4. Synchronized Reader, Footnotes & Hadith Precision (`AMD-04`, `T-018`, `T-020`)
- **Strict Matn vs. Footnote (`حواشی`) Separation:** Render `passages.body_display` with interactive `(¬1)`, `(¬2)` footnote pills that open an inline/bottom-sheet footnote drawer queried from `footnotes` in a single batch per page.
- **Unicode ↔ PDF Page Sync:** Switching between Unicode and PDFium uses `page_mappings(passage_id ↔ pdf_page_no)` so front-matter offsets never misalign pages.
- **Edition-Aware Hadith & Ayah Resolution:** `passage_anchors` (`ref_uri` e.g. `hadith:bukhari:1`, `quran:2:255`) resolves exact `passage_id` + `char_offset` anchors without duplicating book text.
- **Copy-with-Citation (`حوالہ`):** Formats selected text + `بطاقة الكتاب` (Book, Author, Volume, Printed Page, Publisher/Edition) with user-configurable Arabic-Indic (`١٢٣`) or Western (`123`) numerals.
- **Highlight Coordinates:** Render Unicode highlights using 0-based Unicode scalar offsets over NFC `body_display` (converting UTF-8 ↔ UTF-16 at the UI boundary) and PDF highlights using `[0.0, 1.0]` top-left upright rects.
