# Content Language Metadata & Typography Contract

This document defines the cross-platform contract for separating **UI chrome typography** from **book content typography**, and documents the additive path for mixed-script passages (`ur` / `ar` / `en`).

> **Phase 1 Scope:** Zero breaking changes to Go API, PostgreSQL DDL, or OpenAPI contracts. Existing `body_display` remains the primary rendered text field.

## 1. Current Source of Truth (Phase 1)

| Layer | Attribute / Field | Font Token |
|---|---|---|
| **UI Chrome** (tabs, buttons, labels, inputs, metadata badges) | `<html lang="ur" dir="rtl">` + `.reader-ui` / `.dv-dockview` / `.reader-meta` | `--font-ui` (`Noto Sans Arabic` [bundled sans-serif UI font], `Inter`, `sans-serif`) |
| **Urdu Book Content (Mandatory Default)** | `.reader-content[lang="ur"]` (from `bookData.data?.language ?? activeBook.language`) | `--font-urdu-body` (`Mehr Nastaliq Web` — mandatory default, **zero silent fallback**) |
| **Urdu Book Content — Explicit Naskh Performance Toggle (`ACT-09` — `MKB-96`, Spec Only / Not Yet Implemented)** | `.reader-content[lang="ur"][data-urdu-script="naskh"]` *(proposed reader-scoped opt-in attribute; default `OFF`)* | `--font-urdu-naskh-body` (`Amiri` — **Proposed / Unverified**, gated on Urdu glyph & `ZWNJ` shaping verification across Android, Desktop, and Web) |
| **Arabic Book Content** | `.reader-content[lang="ar"]` | `--font-arabic-body` (`Amiri`, `Noto Sans Arabic`, `serif`) |
| **English Book Content** | `.reader-content[lang="en"]` (`dir="ltr"`) | `Inter`, `sans-serif` |

Rules are strictly **reader-scoped** (`.reader-content[lang='...']` / `.reader-content [lang='...']`) so `<html lang="ur">` never leaks `Mehr Nastaliq Web` onto UI chrome.

## 2. Script-to-Font Binding, Plain-Text Rendering & Mixed-Script Limitation

- **Mandatory Urdu Default & Zero Silent Fallback (`MKB-96`):** Urdu book prose (`lang="ur"`) MUST default to **`Mehr Nastaliq Web`** across Mobile, Desktop, and Web with **zero silent fallback**. Clients MUST never automatically switch Urdu prose to Naskh based on RAM, Android API level (`API 24–28`), or rendering heuristics without explicit user opt-in.
- **Explicit User-Controlled Urdu Naskh Performance Toggle (`ACT-09` — Specification-Only, Not Yet Implemented):** When explicitly enabled by the user in `ACT-09` (Appearance/Font Controls) for low-RAM / Android `API 24–28` ergonomics or personal preference, reader-scoped `lang="ur"` book prose switches to **`Amiri`** *(Proposed / Unverified)* without affecting Arabic prose or UI chrome. Enabling this toggle in production is gated on Urdu glyph (`ٹ، ڈ، ڑ، ں، ے، ہ، ھ، ک، گ`) and `ZWNJ` (`U+200C`) shaping verification across Android (`API 24–28` & `33+`), Desktop, and Web (`docs/10_release_readiness_and_device_qa.md` §11).
- **Font Role Distinction & Unbundled Fallback Budget:** **`Noto Sans Arabic`** is the bundled sans-serif UI chrome font (`--font-ui`) and MUST NOT be conflated with **`Noto Naskh Arabic`**, which is **unbundled** and serves only as a Naskh serif fallback candidate if `Amiri` fails Urdu glyph/`ZWNJ` shaping verification. Adopting `Noto Naskh Arabic` requires measuring its binary-size impact against the `< 30 MB` provisional `arm64-v8a` budget.
- `apps/desktop/src/` renders `body_display` and footnotes strictly as **plain React text nodes** (zero `dangerouslySetInnerHTML`, zero `innerHTML`).
- Raw HTML tags such as `<span lang="ar">...</span>` inside `body_display` are **not parsed** and will display literally.
- Therefore, mixed-language styling inside a single paragraph requires structured metadata (Section 3), **not** raw HTML injection or destructive automatic script guessing.
- Bidirectional isolation for page references, volume numbers, authors, and footnote markers uses `<bdi>`.

## 3. Future Additive Schema (`content_json.segments`)

Both `passages` and `footnotes` in `BookPassagesResponseSchema` already expose an opaque `content_json` field. In a future additive phase, the ingest pipeline may populate optional `segments` without altering `body_display`:

```json
{
  "schema_version": 1,
  "type": "paragraph",
  "lang": "ur",
  "segments": [
    { "lang": "ur", "text": "اس حدیث کی وضاحت:" },
    { "lang": "ar", "text": "إِنَّمَا الْأَعْمَالُ بِالنِّيَّاتِ" }
  ]
}
```

### Cross-Platform Mapping Convention

| Platform | Font Selection Mechanism |
|---|---|
| **Desktop (Tauri 2 + React)** | Reader-scoped CSS `[lang='ur']` / `[lang='ar']` / `[lang='en']` on `<span lang={seg.lang}>` *(opt-in `data-urdu-script="naskh"` targets `ur` prose only — spec-only)* |
| **Web (Next.js 15)** | Identical reader-scoped CSS `[lang='...']` contract *(opt-in `data-urdu-script="naskh"` targets `ur` prose only — spec-only)* |
| **Mobile (Flutter)** | Explicit `segment.lang` → `TextStyle(fontFamily: ...)` mapping *(opt-in Naskh toggle targets `ur` prose only — spec-only)* |

## 4. Guardrails

- **Automatic language detection is advisory only:** Because Arabic and Urdu share most of the Arabic Unicode block (`U+0600–U+06FF`), script heuristics must never silently overwrite authoritative `book.language` or user-selected Note language metadata.
- **Content authenticity:** Synthetic dev/test fixtures must remain clearly labeled as synthetic and must never appear as attributed religious sources in production builds (AMD-02).
- **Local font loading:** Bundled `.ttf` binaries in `public/fonts/` use `font-display: block` + `<link rel="preload">` to eliminate Windows WebView2 FOUT startup flash.
