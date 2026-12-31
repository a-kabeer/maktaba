# `docs/07_navigation_and_menu_map.md` — Information Architecture, Menu Map & Implementation Traceability

- **Status:** Phase 1 Final Lock (Frozen Functional SSOT — Locked to `docs/06_product_requirements_and_release_scope.md`)
- **Product:** Maktabatul Kabeer (`com.maktabatulkabeer.app`)
- **Date:** 2026-12-19
- **Upstream PRD:** `docs/06_product_requirements_and_release_scope.md`
- **Copy Standard:** `docs/00_product_workflow_and_copy_guide.md` (strict zero technical jargon; Urdu-first RTL)

> **Traceability Rule:** Every action maps (many-to-many) to a concrete implementation target (`Backend endpoint`, `Local DB op`, `Tantivy search op`, `Native OS capability`, or `Navigation / UI-only`). **Existing verified assets are distinguished from planned or pending implementation targets** via the `Implementation Status` column (`Existing — Verified`, `Schema Ready`, `Planned — TB-X`, `Integration Pending`). Web **never** accesses native Mobile/Desktop SQLite databases or local Tantivy indexes directly.

---

## 1. Mobile Information Architecture (`apps/mobile` — Flutter 4-Tab RTL Shell)

### 1.1 Bottom Navigation Bar (4 Fixed Destinations — RTL Order)

| Tab # (RTL) | Urdu Label | Primary Purpose | Release |
| :---: | :--- | :--- | :---: |
| **1** | `کتب خانہ` | Browse catalog, filter/sort books, open Book Card (`بطاقة الكتاب`), manage downloads, toggle Installed / Cloud Shelf | `v1.0` *(Cloud Shelf: `v1.0 — Gated`)* |
| **2** | `تلاش` | Global local Tantivy search (`متنِ اصل` default / `وسیع تلاش` opt-in), filters, result jump | `v1.0` *(Scopes, Dictionary & Voice Search: `v1.1`)* |
| **3** | `محفوظات` | Bookmarks (`بک مارکس`), Notes (`نوٹس`), Highlights (`نشانات`), Reading History (`حالیہ مطالعہ`), Conflict Copies | `v1.0` *(Workspaces: `v1.1`)* |
| **4** | `ترتیبات` | Appearance/Themes/Numerals, Storage & Downloads, Account & Sync (`v1.0 — Gated`), Privacy, Devices, About | `v1.0` *(Account/Sync: `v1.0 — Gated`)* |

### 1.2 Screen, Drawer & Bottom-Sheet Tree (Mobile)

- **Tab 1: `کتب خانہ` (Library)**
  - **Top Bar:** Instant catalog search field (`کتاب یا مصنف تلاش کریں`), Filter sheet button (`فلٹر`), Online/Offline status pill (`آن لائن` / `آف لائن` — tap to refresh catalog `دوبارہ جانچیں`), Downloads queue icon (`ڈاؤن لوڈز`).
  - **Sub-Tabs / Chips:** `تمام کتابیں` (All Public Catalog), `محفوظ کتابیں` (Downloaded Public Catalog Books), `ذاتی دستاویزات` (Private On-Device Imports — `PDF / TXT` planned `v1.1`; `EPUB` **Blocked / Not Available** until parser audit passes — `MKB-91`, proposed isolated `private_imports/` target with `+ دستاویز درآمد کریں` action and `ذاتی دستاویز — صرف اس آلے پر` badge; zero `AMD-02` badge, zero Cloud Shelf, zero Deep Link), `زمرہ جات` (Category tree), `میری الماری` (Explicit Cloud Shelf — `v1.0 — Gated`, public catalog only, visible only when signed in AND `Gate 1` + `TB-1` + `TB-2` pass).
  - **Filter Bottom Sheet:** Language (`اردو` default, `عربی`), Category (`زمرہ`), Author (`مصنف`), Hijri Century (`صدی ہجری`), Format (`متن`, `PDF`, `متن + PDF`), Print-Verified Only (`صرف موافق للمطبوع` — strictly fail-closed `AMD-02`), Hide Ignored Books (`نظرانداز کتابیں چھپائیں`).
  - **Book Card Modal (`بطاقة الكتاب`):** Title, Author(s) & roles, Publisher, Edition label, Hijri year, Volume/Page count, Format badge (`متن` / `PDF` / `متن + PDF`), Print status badge (`موافق للمطبوع` ONLY if fail-closed `AMD-02` passes; otherwise `ترقيم رقمي`), Actions: `مطالعہ کریں` (Read), `ڈاؤن لوڈ کریں` / `روکیں` / `جاری رکھیں` / `منسوخ کریں` / `آلے سے ہٹائیں` (Download/Pause/Resume/Cancel/Delete local binary), `الماری میں شامل کریں` (`v1.0 — Gated` on `Gate 1` + `TB-1` + `TB-2`), `نظرانداز کریں` (Ignore).
  - **Downloads & Storage Screen:** Active progress bar, pause/resume/**cancel (`منسوخ کریں` — cleans `.part`/`.tmp` and staging row)**, free-disk warning, per-book delete (preserves user notes).
- **Tab 2: `تلاش` (Global Search)**
  - **Search Header:** Query input, Mode toggle (`متنِ اصل` = `text_exact` default / `وسیع تلاش` = `text_broad` opt-in), Filter sheet (`زمرہ`, `مصنف`, `صدی ہجری`, `صرف موافق للمطبوع`, `صرف متن` / `صرف حواشی`), **Voice Search microphone button (`آواز سے تلاش` — `v1.1`, hidden until enabled; handles OS mic permission prompt, mic-denied notice, and speech-service-unavailable fallback)**, Scopes selector (`مجال البحث` — `v1.1`), Dictionary tab (`لغت` — `v1.1`).
  - **Results View:** Grouped by book with match counts, `<mark>` highlighted snippets, tap result → opens **Reader (`مطالعہ`)** directly at matched `passage_id` + highlight offset.
- **Tab 3: `محفوظات` (Saved Annotations & History)**
  - **Segmented Views:** `حالیہ مطالعہ` (Automatic Last-Open Resume & Reading History), `بک مارکس` (Bookmarks), `نوٹس` (Notes — with conflict-copy badge & side-by-side compare sheet), `نشانات` (Highlights), `تحقیقات` (Research Workspaces — `v1.1`).
  - **Item Actions:** Jump to passage, Edit note, Delete (with undo), Copy with `حوالہ`.
- **Tab 4: `ترتیبات` (Settings & Account)**
  - **Reading & Display:** Theme (`روشن`, `سیپیا`, `تاریک`, `AMOLED`), Font size & line height (per script: Urdu/Arabic/Quran/Hadith), **Explicit Urdu Naskh Performance Toggle (`اردو خط: نستعلیق (معیاری)` default / `نسخ (ہلکا اور تیز)` opt-in — `ACT-09`, `MKB-96`, spec-only / not yet implemented, zero silent fallback)**, Harakat default toggle, Citation numerals (`123` Western default / `١٢٣` Arabic-Indic), App Language (`اردو`, `العربية`, `English`).
  - **Storage, Local Backup & Reset (`اسٹوریج اور بیک اپ` — `v1.0`, Offline & Guest-Accessible, `MKB-90`):** Downloaded books size, Ignored Books list (`نظرانداز کتابیں`), **Local Backup (`مقامی بیک اپ بنائیں` — JSON / Markdown / SQLite via Android SAF / iOS Files)**, **Local Restore (`بیک اپ بحال کریں` — validated `.json` / `.db` with atomic rollback)**, and **4-Category Local Data Reset Controls (`مقامی ڈیٹا صاف کریں`)** (1: User-Created Data, 2: Downloaded Books, 3: Search Indexes & Disposable Caches, 4: App Preferences).
  - **Account & Sync (`v1.0 — Gated`, governed by per-feature gates — see Section 5):**
    - Guest State: `اکاؤنٹ میں داخل ہوں` (Email OTP Sign-In — visible when `TB-1` + `TB-3` pass; if `Gate 1` is unresolved, signing in **never** silently migrates guest data or activates sync).
    - Signed-In State: Sync status + `ابھی ہم آہنگ کریں` (`Gate 1` + `TB-1` + `TB-2` + `TB-4`), Privacy Toggles (`TB-1` — pause & idempotent reactivation), `منسلک آلات` (Manage Devices — `TB-1`), `اپنا ڈیٹا حاصل کریں` (Export Data — `TB-1` + `TB-3`), `اکاؤنٹ سے باہر نکلیں` (Safe Sign-Out — `TB-1`), `اکاؤنٹ مستقل ختم کریں` (In-App Account Deletion — `TB-1` + `TB-3`).
    - `v1.1` Additions: Google/Apple Sign-In, Switch Account (`اکاؤنٹ تبدیل کریں`), Smart/Selective Restore (`کتب بحال کریں`).
- **Full-Screen Reader (`مطالعہ` — Format-Conditional Controls; see Section 5.2 Matrix)**
  - **Top Bar (auto-hide on tap):** Back, Book Title + fail-closed `AMD-02` badge (`موافق للمطبوع` or `ترقيم رقمي`) + Volume/Page indicator, Mode switch (`متن` ↔ `PDF` — shown **only** for `hybrid_pdf_unicode` with verified `page_mappings`), In-Book Search (`کتاب میں تلاش` — Unicode modes only), TOC Drawer (`فہرستِ مضامین` — shown when `toc_nodes` exist; always available for `pdf_with_toc_index`), Reader Settings Sheet (`ظاہری ترتیبات`).
  - **Main Canvas:** Unicode text with interactive `(¬1)` footnote pills OR `pdfrx` PDF canvas (RAM-capped DPI).
  - **Bottom Bar (auto-hide):** Page scrubber / Jump-to-page modal (`صفحہ پر جائیں`), Volume selector, Bookmark toggle (`بک مارک`), Page-Based Citation (`حوالہ` — available in all formats including `pdf_only`/`pdf_with_toc_index`), Footnotes Sheet trigger (`حواشی` — shown **only** when structured footnote data exists for the current book/page), **PDF Quote Studio trigger (`اقتباس تیار کریں` — `v1.1`, shown ONLY in compatible PDF-reading modes for page-range → PNG/PDF export)**, Reference Quick-Switch Sheet (`موازنہ شیٹ` — `v1.1`), Share Deep Link (`ربط شیئر کریں`).
  - **Unicode Text Selection Action Menu (Shown ONLY in Unicode Reading Modes):** `نقل کریں` (Plain Copy), `حوالہ` (Copy with Citation), `نشان لگائیں` (Unicode Highlight + color picker), `نوٹ لکھیں` (Add Note), `بک مارک` (Bookmark), `لغت` (`v1.1`), `تحقیق میں شامل کریں` (`v1.1`).
  - **PDF Reader / Page-Range Controls (Shown ONLY in PDF Reading Modes):** PDF `[0,1]` Highlight/Annotation tool, Page Bookmark, Page-Based `حوالہ` Citation, **`اقتباس تیار کریں` (Quote Studio — `v1.1`: select page range → render high-DPI PNG/PDF → save/share via Android `MediaStore` or iOS native Share/Save sheet)**.

---

## 2. Desktop Information Architecture (`apps/desktop` — Tauri 2 + React + `dockview-react`)

### 2.1 Top Menu Bar

| Menu (Urdu) | Menu Items | Release |
| :--- | :--- | :---: |
| **`فائل` (File)** | `کتب خانہ کھولیں`, `ذاتی دستاویز درآمد کریں` (Import Private Document: PDF/TXT planned `v1.1`; EPUB Blocked until parser audit — `MKB-91`, local-only), `محفوظ نشست کھولیں` (Open Session), `موجودہ نشست محفوظ کریں` (Save Session), `ڈاؤن لوڈ منیجر`, `مقامی بیک اپ بنائیں` (Local Backup: JSON/MD/SQLite), `بیک اپ بحال کریں` (Restore Backup), `مقامی ڈیٹا صاف کریں` (Local Data Reset), `باہر نکلیں` (Quit) | `v1.0` *(Private Import: `v1.1`)* |
| **`مطالعہ` (Read/View)** | `فہرستِ مضامین پین` (TOC Pane, if available), `حواشی پین` (Footnotes Pane, if structured data exists), `متن / PDF تبدیلی` (Hybrid w/ verified mappings only), `اعراب دکھائیں/چھپائیں` (Unicode modes only), `تھیم اور خط` (Theme & Fonts), `دوہرا مطالعہ پین` (Split-Pane — `v1.1`) | `v1.0` *(Split-Pane: `v1.1`)* |
| **`تلاش` (Search)** | `مکمل کتب خانے میں تلاش` (`Ctrl+K`), `موجودہ کتاب میں تلاش` (`Ctrl+F`, Unicode modes only), `متنِ اصل / وسیع تلاش`, `تلاش کے دائرے` (Saved Scopes — `v1.1`), `لغت` (Dictionary — `v1.1`) | `v1.0` *(Scopes/Dict: `v1.1`)* |
| **`نوٹس اور تحقیق` (Notes)** | `تمام نوٹس`, `بک مارکس اور نشانات`, `متنازعہ نسخے` (Conflict Copies), `تحقیقی منصوبے` (Research Workspaces & Exports — `v1.1`) | `v1.0` *(Workspaces: `v1.1`)* |
| **`اکاؤنٹ` (Account)** | `ای میل سے داخل ہوں` (`TB-1`+`TB-3`), `ابھی ہم آہنگ کریں` (`Gate 1`+`TB-1`+`TB-2`+`TB-4`), `میری الماری` (`Gate 1`+`TB-1`+`TB-2`), `رازداری کی ترتیبات` (`TB-1`), `منسلک آلات` (`TB-1`), `ڈیٹا ایکسپورٹ` (`TB-1`+`TB-3`), `اکاؤنٹ سے باہر نکلیں` (`TB-1`), `اکاؤنٹ ختم کریں` (`TB-1`+`TB-3`) | `v1.0 — Gated` *(OAuth & Switch Account: `v1.1`)* |
| **`مدد` (Help)** | `کی بورڈ شارٹ کٹس`, `کتاب کی تصدیق (موافق للمطبوع) کیا ہے؟`, `ورژن اور معلومات` | `v1.0` |

### 2.2 Dockable Panes (`dockview-react`) & Format-Conditional Reader Context Menu
- **Default Workspace Layout:** RTL dockable **Catalog / TOC Pane** (`کتب خانہ` / `فہرستِ مضامین`), Center **Multi-Tab Reader Pane** (`مطالعہ` — Unicode or `pdfjs-dist` worker), Collapsible **Footnotes (`حواشی`)**, **Search Results (`تلاش`)**, and **TipTap Notes (`نوٹس`)** panes.
- **Reader Right-Click / Context Menu (Format-Conditional):**
  - *Unicode Modes (`unicode`, `hybrid_pdf_unicode` Unicode):* `نقل کریں`, `حوالہ کے ساتھ نقل کریں` (`Ctrl+Shift+C`), `نشان لگائیں` (4 highlight colors), `نوٹ شامل کریں` (`Ctrl+Shift+N`), `بک مارک لگائیں` (`Ctrl+D`), `کتاب میں تلاش کریں`, `ربط نقل کریں` (Copy Deep Link), `لغت میں دیکھیں` (`v1.1`), `تحقیق میں شامل کریں` (`v1.1`).
  - *PDF Modes (`pdf_only`, `pdf_with_toc_index`, `hybrid_pdf_unicode` PDF):* `صفحہ کا حوالہ نقل کریں` (Page-based `حوالہ`), `PDF نشان لگائیں` (PDF `[0,1]` highlight), `نوٹ شامل کریں`, `بک مارک لگائیں` (`Ctrl+D`), `ربط نقل کریں` (Copy Deep Link). *(Dictionary lookup and Unicode text copy are hidden in PDF modes.)*

### 2.3 Desktop Keyboard Shortcuts (`v1.0`)
| Shortcut | Action |
| :--- | :--- |
| `Ctrl+K` | Open Global Search (`تلاش`) |
| `Ctrl+F` | Open In-Book Search (`کتاب میں تلاش` — Unicode modes only) |
| `Ctrl+D` | Toggle Bookmark on current passage/page |
| `Ctrl+Shift+C` | Copy selected text or current PDF page with `حوالہ` citation |
| `Ctrl+Shift+N` | Open/Create Note anchored to current selection/page |
| `Ctrl+S` | Save current multi-tab Reading Session (`الجلسات المحفوظة`) |
| `Ctrl+W` | Close active Reader tab |
| `Ctrl+G` | Jump to Volume / Page (`صفحہ پر جائیں`) |

---

## 3. Web Information Architecture (`apps/web` — Next.js 15 App Router)

| Route | Urdu Page Title | Capabilities & Boundaries | Release |
| :--- | :--- | :--- | :---: |
| `/` | `مکتبۃ الکبیر` | Urdu-first landing, featured catalog, instant search bar, app download links | `v1.0` |
| `/library` | `کتب خانہ` | Public catalog table/grid, category/author/century/format/`AMD-02` filters, Book Card (`بطاقة الكتاب`) | `v1.0` |
| `/b/{book_id}` | `{Book Title}` | Public SEO book landing page, fail-closed `AMD-02` badge, metadata, TOC preview, open reader, `ایپ میں کھولیں` deep-link banner | `v1.0` |
| `/b/{book_id}/v/{vol}/p/{page}` | `{Book Title} — ص {page}` | Universal Deep-Link & Online Reader (all 4 formats w/ conditional controls, footnotes, Harakat, 4 themes, `حوالہ` copy; signed-in server-persisted annotations; wide-viewport comparison drawer in `v1.1`) | `v1.0` |
| `/search` | `تلاش` | Public online search via Go `net/http` API (`GET /api/v1/search`) invoking Rust Tantivy (`text_exact` / `text_broad` + facets). **`v1.0 — Gated` is an infra-readiness gate (`TB-1`, `TB-5`), NOT an auth wall — Guests search freely once live.** | `v1.0 — Gated` |
| `/dictionary` | `لغت` | Standalone online dictionary lookup backed by Go API (`GET /api/v1/dictionary`) invoking Rust Tantivy | `v1.1` |
| `/account` | `میرا اکاؤنٹ` | Email OTP Sign-In (`HttpOnly` cookies), **Strictly Read-Only Cloud Shelf** (view only — no Add/Remove/Restore/Download), server-persisted Bookmarks, Notes, Ignore List, and Saved Sessions list | `v1.0 — Gated` |
| `/account/workspaces` | `تحقیقی منصوبے` | Signed-In **Read-Only** Research Workspaces view (inspect workspace items & jump to `/b/...`; no local file export) | `v1.1` |
| `/account/devices` | `منسلک آلات` | List active/revoked devices, revoke device (`401 DEVICE_REVOKED`) | `v1.0 — Gated` |
| `/account/privacy` | `رازداری اور ڈیٹا` | Privacy toggles, Request Data Export, In-App Account Deletion (re-auth required) | `v1.0 — Gated` |
| `/privacy` | `رازداری کی پالیسی` | Public static Privacy Policy page (required for Google Play & Apple App Store) | `v1.0` |

> **Web Explicit Non-Features:** No 50 GB local offline downloads, no private on-device document import or server file uploads (`MKB-91`), no local Tantivy indexing, no direct SQLite access, no Cloud Shelf Add/Remove/Restore actions, and no Guest-mode persistent browser annotations. Once `/search` is enabled, Guest users can read, search, and copy `حوالہ` freely without signing in.

---

## 4. Complete Action-to-Implementation Traceability Matrix (Many-to-Many)

**Implementation Status Legend:**
- `Existing — Verified`: Already implemented and unit/build-verified.
- `Schema Ready`: Required database/JSON schema exists; full UI/handler workflow incomplete.
- `Planned — TB-X`: Must be implemented and verified under the specified Track B gate.
- `Integration Pending`: Individual components exist, but end-to-end integration is not yet verified.

| Action ID | Menu / Screen Action (Urdu Label) | Platforms | Release | Target Type(s) | Concrete Implementation Target(s) | Implementation Status | Track B Gate |
| :--- | :--- | :---: | :---: | :--- | :--- | :---: | :---: |
| **`ACT-01`** | Browse & Filter Catalog (`کتب خانہ`, `فلٹر`) | M, D, W | `v1.0` | Local DB op; Backend endpoint | M/D: `001_catalog.sql` (`books`, `categories`, `authors`, `book_authors`, `publishers`); W: `GET /api/v1/catalog` | `Existing — Verified` *(prod R2: `Planned — TB-5`)* | `TB-5` *(prod only; local QA unblocked)* |
| **`ACT-02`** | Refresh Catalog Manifest (`دوبارہ جانچیں`) | M, D | `v1.0` | Backend endpoint; Local DB op | `GET /api/v1/catalog/manifest`, `crates/crypto-jcs` (RFC 8785 + Ed25519), atomic `catalog.db` swap | `Integration Pending` | `TB-2`, `TB-5` *(prod only)* |
| **`ACT-03`** | View Book Card & Fail-Closed `AMD-02` Badge (`بطاقة الكتاب`) | M, D, W | `v1.0` | Local DB op; Backend endpoint; Navigation / UI-only | M/D: `001_catalog.sql`, `002_book.sql` (`book_meta`), `print_verification.dart`; W: `GET /api/v1/catalog` | `Existing — Verified` *(DB `CHECK`: `Planned — TB-2`)* | `TB-2` |
| **`ACT-04`** | Download / Pause / Resume / **Cancel** Book (`ڈاؤن لوڈ کریں`, `منسوخ کریں`) | M, D | `v1.0` | Backend endpoint; Local DB op; Native OS capability | `GET /books/{objectKey}`, `003_local_downloads.sql` (`local_downloads`), `crates/crypto-jcs` (dual SHA-256), `PRAGMA quick_check`, **Cancel aborts transfer + deletes `.part`/`.tmp` + resets staging row**, Android `FOREGROUND_SERVICE_DATA_SYNC` / iOS `URLSession` | `Integration Pending` | `TB-4`, `TB-5` *(prod delivery only; local QA unblocked)* |
| **`ACT-05`** | Delete Local Book Binary (`آلے سے ہٹائیں`) | M, D | `v1.0` | Local DB op; Native OS capability; Tantivy search op | Delete `books/{id}/v{ver}/*`, update `003_local_downloads.sql`, remove `Term(book_id)` from `crates/tantivy-index` (never touches `004_user_data.sql`) | `Schema Ready` | `None` |
| **`ACT-06`** | Open Reader (`مطالعہ کریں`) & TOC Jump (`فہرستِ مضامین`) | M, D, W | `v1.0` | Local DB op; Backend endpoint; Navigation / UI-only | M/D: `002_book.sql` (`passages`, `toc_nodes`, `book_meta`), `pdfrx` (M), `pdfjs-dist` (D); W: Go API / SSR book route + `pdfjs-dist` | `Existing — Verified` *(W SSR book route: `Integration Pending`)* | `None` |
| **`ACT-07`** | Switch Unicode ↔ PDF (`متن` / `PDF`) | M, D, W | `v1.0` | Local DB op; Backend endpoint; Navigation / UI-only | `page_mappings` (`passage_id ↔ pdf_page_no`) — toggle shown **only** when verified mappings exist; preserves position | `Existing — Verified` (M); `Schema Ready` (D/W) | `None` |
| **`ACT-08`** | Open Footnotes Drawer (`حواشی`) | M, D, W | `v1.0` | Local DB op; Backend endpoint; Navigation / UI-only | M/D: `002_book.sql` (`footnotes` via `idx_footnotes_passage`); W: Go API passage response (shown only when structured footnotes exist) | `Existing — Verified` (M/D); `Integration Pending` (W) | `None` |
| **`ACT-09`** | Toggle Harakat, Theme, Fonts, **Explicit Urdu Naskh Performance Toggle (`MKB-96`)**, Numerals (`ظاہری ترتیبات`) | M, D, W | `v1.0` | Navigation / UI-only; Local DB op | Render-time diacritic strip (`[\u064B-\u065F\u0670]`, Unicode modes only), `config/theme_tokens.json`, 4 direct-bundled SIL OFL 1.1 fonts (`Mehr Nastaliq Web` mandatory Urdu default — **zero silent fallback**; explicit opt-in Urdu Naskh toggle proposing `Amiri` [*Proposed / Unverified*, gated on `ٹ، ڈ، ڑ، ں، ے، ہ، ھ، ک، گ` & `ZWNJ` shaping verification across M/D/W; bundled `Noto Sans Arabic` UI font distinct from unbundled `Noto Naskh Arabic` fallback candidate subject to `< 30 MB` `arm64-v8a` budget]); M/D local prefs / W `localStorage` | `Existing — Verified` *(Base themes/fonts)*; `Planned — Spec Only (Not Yet Implemented)` *(Urdu Naskh toggle — `MKB-96`)* | `None` *(Base)*; **`MKB-96` Shaping QA (`docs/10` §11)** *(Urdu Naskh toggle)* |
| **`ACT-10`** | Copy with Citation (`حوالہ` — Unicode Selection or PDF Page-Based) | M, D, W | `v1.0` | Local DB op; Native OS capability | `book_meta` (fail-closed `AMD-02`), `00_product_workflow_and_copy_guide.md` templates, OS / Browser Clipboard API | `Existing — Verified` | `None` |
| **`ACT-11`** | Local Full-Text Search (`تلاش`, `کتاب میں تلاش`) | M, D | `v1.0` | Tantivy search op; Local DB op | `crates/tantivy-index` (`text_exact` default, `text_broad` opt-in, `normalizer.rs`), `crates/native_bridge` (M), `002_book.sql` (`passages`) | `Existing — Verified` *(Mobile 5 GB Gate E: `Planned — TB-6`)* | **`TB-6` (Mobile store release only; Desktop: `None`)** |
| **`ACT-12`** | Online Web Search (`/search`) | W | `v1.0 — Gated` *(infra gate, Guest-accessible)* | Backend endpoint; Tantivy search op | **Go `net/http` (`GET /api/v1/search`) invoking Rust Tantivy (`crates/tantivy-index`) — Go-to-Rust integration to be implemented and verified under `TB-1`** (`text_exact` default, `text_broad` opt-in; zero Axum server) | `Planned — TB-1` | `TB-1`, `TB-5` |
| **`ACT-13`** | Create/Edit/Delete Bookmark, Note, Highlight, Progress | M, D, W | `v1.0` *(W: Signed-In)* | Local DB op (M/D); Backend endpoint (W & signed-in sync) | M/D: `004_user_data.sql` (`bookmarks`, `notes`, `highlights`, `reading_progress`, `sync_outbox`), TipTap (D); **W: Go API (`/api/v1/sync/push` & `/api/v1/sync/pull`) → PostgreSQL 16 (zero client SQLite)** | `Schema Ready` (M/D); `Planned — TB-1` (W) | `None` (M/D local); `TB-1`, `TB-2` (W & sync) |
| **`ACT-14`** | Reading Sessions (`محفوظ نشست`) | D (Full); M, W (Limited) | `v1.0` | Local DB op (M/D); Backend endpoint (W); Navigation / UI-only | D: `004_user_data.sql` (`reading_sessions`) + `dockview-react` multi-tab save/restore; **M (Limited): automatic last-open book/page resume**; **W (Limited): Signed-In server-persisted session list/restore via Go API (`/api/v1/sync/*`) → PG 16** | `Schema Ready` (M/D); `Planned — TB-1` (W) | `TB-1` (W), `TB-2` |
| **`ACT-15`** | Ignore / Unignore Book (`نظرانداز کریں`) | M, D, W | `v1.0` *(W: Signed-In)* | Local DB op (M/D); Backend endpoint (W & sync) | M/D: `004_user_data.sql` (`ignored_books`); **W (Signed-In only): persisted & synced via Go API (`/api/v1/sync/*`) → PostgreSQL 16** | `Schema Ready` (M/D); `Planned — TB-1` (W) | `None` (M/D local); **`TB-1`, `TB-2` (W & sync)** |
| **`ACT-16`** | Share / Open Universal Deep Link (`/b/{id}/v/{v}/p/{p}`) | M, D, W | `v1.0` | Navigation / UI-only; Native OS capability | Android App Links, iOS Universal Links, Tauri protocol, Next.js App Router, OS Share Sheet | `Integration Pending` | `None` |
| **`ACT-17`** | Email OTP Sign-In (`ای میل سے داخل ہوں`) | M, D, W | `v1.0 — Gated` | Backend endpoint; Native OS capability (M/D) | `POST /api/v1/auth/otp/request`, `POST /api/v1/auth/otp/verify`, `POST /api/v1/auth/token/refresh`; **M/D: OS Keystore/Keychain/DPAPI**; **W: browser `HttpOnly; Secure; SameSite=Lax` cookies** | `Integration Pending` *(Go `internal/auth` unit-verified; HTTP & SMTP `Planned — TB-1/TB-3`)* | `TB-1`, `TB-3` *(independent of Gate 1)* |
| **`ACT-18`** | Minimum Safe Guest-to-Single-Account Migration | M, D | `v1.0 — Gated` | Local DB op; Backend endpoint | `004_user_data.sql` (`guest_migration_journal`, `db_identity`), `POST /api/v1/sync/push` | `Integration Pending` | **`Gate 1`**, `TB-1`, `TB-4` |
| **`ACT-19`** | Delta Sync & Conflict Copy Compare (`ابھی ہم آہنگ کریں`, `متنازعہ نسخے`) | M, D, W | `v1.0 — Gated` | Backend endpoint; Local DB op (M/D); Navigation / UI-only | `POST /api/v1/sync/push`, `GET /api/v1/sync/pull`, `POST /api/v1/sync/snapshot/init`, `GET /api/v1/sync/snapshot/page`; M/D: `004_user_data.sql` (`conflict_of_id`, `sync_outbox`); **W: Go API + browser React Query state** | `Integration Pending` *(Go `internal/sync` unit-verified; HTTP & snapshot page `Planned — TB-1`)* | **`Gate 1`**, `TB-1`, `TB-2`, `TB-4` |
| **`ACT-20`** | Explicit Cloud Shelf (`میری الماری`) & On-Demand Restore | M, D (Full); **W (Read-Only)** | `v1.0 — Gated` | Local DB op (M/D); Backend endpoint | **M/D: View, Add, Remove (`user_library_items`, `sync_outbox`), On-Demand Restore (`ACT-04`)**; **W: Strictly Read-Only view on `/account` via Go API (no Add/Remove/Restore/Download)** | `Schema Ready` (M/D); `Planned — TB-1` (W/sync) | **`Gate 1`, `TB-1`, `TB-2`** |
| **`ACT-21`** | Safe Sign-Out (`اکاؤنٹ سے باہر نکلیں`) | M, D, W | `v1.0 — Gated` | Local DB op (M/D); Backend endpoint; Native OS capability (M/D) | **M/D: check local `sync_outbox`, call `POST /api/v1/auth/logout`, clear OS Keystore/Keychain, preserve `books/` & `catalog.db`**; **W: call `POST /api/v1/auth/logout`, clear `HttpOnly` session cookies & browser query cache** | `Planned — TB-1` | `TB-1` |
| **`ACT-22`** | Privacy Toggles (`رازداری کی ترتیبات` — Pause & Reactivate) | M, D, W | `v1.0 — Gated` | Local DB op (M/D); Backend endpoint | M/D: toggle `sync_outbox` (`paused_by_privacy` ↔ `pending` idempotently) + `PATCH /api/v1/account/preferences`; W: `PATCH /api/v1/account/preferences` | `Planned — TB-1` | `TB-1` |
| **`ACT-23`** | Manage & Revoke Devices (`منسلک آلات`) | M, D, W | `v1.0 — Gated` | Backend endpoint | `GET /api/v1/account/devices`, `POST /api/v1/account/devices/{deviceId}/revoke` | `Planned — TB-1` | `TB-1` |
| **`ACT-24`** | Cloud Account Export & In-App Account Deletion (`ڈیٹا ایکسپورٹ`, `اکاؤنٹ ختم کریں`) | M, D, W | `v1.0 — Gated` | Backend endpoint; Local DB op (M/D) | `POST /api/v1/account/export`, `DELETE /api/v1/account`, off-DB keyed HMAC `deleted_user_ids` ledger; M/D wipe local user DB (keep `books/`); W clears session cookies | `Planned — TB-1` | `TB-1`, `TB-3` |
| **`ACT-24A`** | Account-Free Local Backup & Restore (`مقامی بیک اپ بنائیں`, `بیک اپ بحال کریں` — `MKB-90`) | M, D | `v1.0` | Local DB op; Native OS capability (Android SAF / iOS Files / Desktop dialog) | `004_user_data.sql` (`users/user_data_*.db`), JSON/Markdown/SQLite exporters, staged validation + `PRAGMA integrity_check`/`foreign_key_check`, `.pre_restore.bak` atomic swap/rollback (`docs/12_local_backup_restore_and_data_reset.md`); zero storage permissions on launch | `Spec Locked — MKB-90` | `None` *(Offline & Guest-Accessible)* |
| **`ACT-24B`** | 4-Category Local Data Reset Controls (`مقامی ڈیٹا صاف کریں` — `MKB-90`) | M, D | `v1.0` | Local DB op; Local filesystem op | Independent scoped resets for (1) `user_data_*.db`, (2) `books/` + `local_downloads.db`, (3) Tantivy index + `staging/` + caches, (4) local UI prefs (`docs/12_local_backup_restore_and_data_reset.md` §4); never deletes cloud copies or exported SAF backups | `Spec Locked — MKB-90` | `None` *(Offline & Guest-Accessible)* |
| **`ACT-25`** | Google & Apple Sign-In | M, D, W | `v1.1` | Backend endpoint; Native OS capability | `POST /api/v1/auth/oauth/google`, `POST /api/v1/auth/oauth/apple`; M/D: Credential Manager / `ASWebAuthenticationSession` / PKCE; W: `HttpOnly` cookies | `Planned — TB-1` | `TB-1` (`v1.1` OAuth) |
| **`ACT-26`** | Multi-Account Switching & Smart/Selective Bulk Restore | M, D | `v1.1` | Local DB op; Backend endpoint | `004_user_data.sql` (`db_identity`), `003_local_downloads.sql` (`restore_sessions`), `device_download_history` | `Schema Ready` | `TB-1`, `TB-4` |
| **`ACT-27`** | Saved Search Scopes (`مجال البحث`) | M, D, W | `v1.1` | Local DB op (M/D); Backend endpoint (W); Tantivy search op | M/D: `004_user_data.sql` (`search_scopes`) + local Tantivy bitset filters; **W (Signed-In): stored in PG 16 via Go API (`/api/v1/sync/*`) & executed server-side via `GET /api/v1/search`** | `Schema Ready` (M/D); `Planned — TB-1` (W) | `TB-1` (W), `TB-2` |
| **`ACT-28`** | Research Workspaces (`تحقیقات`) & Exports | D (Full); M, W (Limited) | `v1.1` | Local DB op (M/D); Backend endpoint (W); Native OS capability (D) | D: `004_user_data.sql` + DOCX/MD/HTML/XML export; M: view/add items; **W (Signed-In Read-Only): `/account/workspaces` via Go API (view & jump only)** | `Schema Ready` (M/D); `Planned — TB-1` (W) | `TB-1` (W) |
| **`ACT-29`** | Dictionary / Lughat Lookup (`لغت`) | M, D, W | `v1.1` | Tantivy search op; Local DB op (M/D); Backend endpoint (W) | M/D: local `crates/tantivy-index` (`DictionaryIndex`) + `002_book.sql` (Unicode modes & Dictionary tab); **W: `/dictionary` route + reader word-tap sheet via Go API (`GET /api/v1/dictionary`) invoking Rust Tantivy** | `Existing — Verified` (engine); `Planned — TB-1` (W route) | `TB-1` (`v1.1` dict route) |
| **`ACT-30`** | Split-Pane Reader & Ayah/Hadith Anchor Jump | D (Full); M, W (Limited) | `v1.1` | Local DB op (M/D); Backend endpoint (W); Navigation / UI-only | `passage_anchors`; D: full `dockview-react` split-pane; **M (Limited): quick-switch reference bottom sheet (`موازنہ شیٹ`)**; **W (Limited): wide-viewport comparison drawer** | `Schema Ready` | `None` |
| **`ACT-31`** | Mobile Quote Studio (`اقتباس تیار کریں` — PDF Page-Range) & Voice Search (`آواز سے تلاش`) | M | `v1.1` | Native OS capability; Local DB op | **Quote Studio (PDF reading modes only):** `pdfrx`/PDFium page-range → high-DPI PNG/PDF → Android `MediaStore` or **iOS native Share/Save sheet (`UIActivityViewController` / Files / Photos)**; **Voice Search:** OS Speech API (permission prompt, mic-denied & unavailable-service fallback states) | `Planned — v1.1` | `None` |
| **`ACT-32`** | Private On-Device Document Import, Read & Delete (`ذاتی دستاویز درآمد کریں`, `ذاتی دستاویزات` — `MKB-91`) | M, D *(W: Not Supported)* | `v1.1` *(P1-6)* | Native OS capability (SAF/Files/Tauri dialog); Proposed local filesystem & isolated DB op | Read-only `ACTION_OPEN_DOCUMENT` (`openInputStream`, zero storage perms) / iOS `UIDocumentPickerViewController` / Tauri dialog → staged validation → **proposed targets** `private_imports/files/{doc_id}.{ext}` + `private_imports/private_imports.db` (`005_private_imports.sql`) (`docs/13_private_on_device_document_import_and_isolation_firewall.md`); mandatory zero-upload / zero-catalog / zero-Tantivy / zero-sync firewall (*unverified until impl & QA*); **PDF/TXT planned; EPUB Blocked / Not Available until 6-point parser audit passes** | `Spec Locked — Not Implemented (MKB-91)` | `None` *(Offline & Guest-Accessible; firewall QA & EPUB parser audit pending)* |

---

## 5. Menu Visibility & Format-Conditional Guardrails

### 5.1 Decoupled Gate, Offline & `AMD-02` Visibility Rules

| Condition | Exact UI / Menu Behavior |
| :--- | :--- |
| **Offline (Mobile & Desktop)** | `کتب خانہ`, `تلاش`, `محفوظات`, `مطالعہ`, **Local SAF Backup/Restore (`ACT-24A`)**, **Local Data Reset Controls (`ACT-24B`)**, and **Private On-Device Document Import (`ACT-32`, `v1.1`)** stay 100% active offline. Download buttons, `دوبارہ جانچیں`, Sign-In, Manage Devices, Cloud Export (`ACT-24`), and Delete Account show disabled state + plain Urdu offline notice. |
| **Guest Mode (Not Signed In)** | **Local SAF Backup/Restore (`ACT-24A`)** and **4-Category Local Data Reset Controls (`ACT-24B`)** remain fully visible and active with zero login wall. `میری الماری` (Cloud Shelf), Sync Now, Manage Devices, Privacy Toggles, Cloud Export (`ACT-24`), and Delete Account are hidden. On Web, `/search` remains accessible to Guests without sign-in once live. |
| **Email OTP Auth Gate (`TB-1` + `TB-3`)** | Controls visibility of `اکاؤنٹ میں داخل ہوں` (Sign-In) and Safe Sign-Out. Independent of `Gate 1` — **however, signing in while `Gate 1` is unresolved must NEVER silently migrate guest data or activate synchronization.** |
| **Migration & Sync Gate (`Gate 1` + `TB-1` + `TB-2` + `TB-4`)** | Controls visibility of Guest-to-Account Migration, `ابھی ہم آہنگ کریں` (Sync Now), and Cloud Shelf Write actions (`الماری میں شامل کریں` / `ہٹائیں`). Remains hidden/disabled if `Gate 1` is unresolved. |
| **Account Management Gates (`TB-1` / `TB-3`)** | Manage Devices & Privacy Toggles become available when `TB-1` passes (for signed-in users); Data Export & In-App Account Deletion become available when `TB-1` + `TB-3` pass. |
| **Fail-Closed `AMD-02` (`is_print_verified` or Provenance Invalid/Null/Missing)** | Book Card, Reader header, and public Web book pages **must** display `ترقيم رقمي` (never `موافق للمطبوع`); `حوالہ` omits `[موافق للمطبوع]`; book is excluded when `صرف موافق للمطبوع` filter is active. |

### 5.2 Format-Conditional Reader Capability Matrix (All 4 Book Formats)

| Reader Feature | `unicode` (`متن`) | `pdf_only` (`PDF`) | `hybrid_pdf_unicode` (`متن + PDF`) | `pdf_with_toc_index` (`PDF`) |
| :--- | :---: | :---: | :---: | :---: |
| **Harakat Toggle (`اعراب`)** | Yes | No | Unicode mode only | No |
| **Structured Footnotes (`حواشی`)** | If available | Only if structured data exists | If available | Only if structured data exists |
| **Unicode Text Selection & In-Book Search** | Yes | No | Unicode mode only | No |
| **PDF `[0,1]` Annotations & Page Navigation** | No | Yes | PDF mode only | Yes |
| **`حوالہ` Citation Copy** | Yes (selection) | Yes (page-based) | Yes (both modes) | Yes (page-based) |
| **Unicode ↔ PDF Mode Switch** | No | No | **Only when verified `page_mappings` exist** *(preserves position; never fabricated)* | No |
| **Dictionary Lookup (`لغت` — `v1.1`)** | Yes | No | Unicode mode only | No |
| **TOC Navigation (`فہرستِ مضامین`)** | If available | Only if available | If available | **Yes** (jumps to `pdf_page_no`) |
| **Mobile Quote Studio (`اقتباس تیار کریں` — `v1.1`)** | No | **Yes** (PDF page-range) | **PDF mode only** | **Yes** (PDF page-range) |

---

## 6. Deferred `v1.2` Scope Guardrail (Zero Early Leakage)

All `v1.2` capabilities defined in `docs/06` Feature 25 (**Arabic Root Morphology `البحث الصرفي`**, **Hadith Takhrij `التخريج`**, **Narrator Biographies `تراجم الرواة`**, **Reading Courses**, and **Citation-Grounded AI/MCP**) are explicitly **deferred out of `v1.0` and `v1.1`**. They have **zero menu items, routes, tabs, or disabled placeholder buttons** in `v1.0`/`v1.1` builds and must not leak into earlier navigation surfaces.
