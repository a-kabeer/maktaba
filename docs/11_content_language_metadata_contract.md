# Content Language Metadata & Typography Contract

This document defines the cross-platform contract for separating **UI chrome typography** from **book content typography**, and documents the additive path for mixed-script passages (`ur` / `ar` / `en`).

> **Phase 1 Scope:** Zero breaking changes to Go API, PostgreSQL DDL, or OpenAPI contracts. Existing `body_display` remains the primary rendered text field.

## 1. Current Source of Truth (Phase 1)

| Layer | Attribute / Field | Font Token |
|---|---|---|
| **UI Chrome** (tabs, buttons, labels, inputs, metadata badges) | `<html lang="ur" dir="rtl">` + `.reader-ui` / `.dv-dockview` / `.reader-meta` | `--font-ui` (`Noto Sans Arabic`, `Inter`, `sans-serif`) |
| **Urdu Book Content** | `.reader-content[lang="ur"]` (from `bookData.data?.language ?? activeBook.language`) | `--font-urdu-body` (`Mehr Nastaliq Web`, `Noto Sans Arabic`, `serif`) |
| **Arabic Book Content** | `.reader-content[lang="ar"]` | `--font-arabic-body` (`Amiri`, `Noto Sans Arabic`, `serif`) |
| **English Book Content** | `.reader-content[lang="en"]` (`dir="ltr"`) | `Inter`, `sans-serif` |

Rules are strictly **reader-scoped** (`.reader-content[lang='...']` / `.reader-content [lang='...']`) so `<html lang="ur">` never leaks `Mehr Nastaliq Web` onto UI chrome.

## 2. Plain-Text Rendering & Mixed-Script Limitation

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
| **Desktop (Tauri 2 + React)** | Reader-scoped CSS `[lang='ur']` / `[lang='ar']` / `[lang='en']` on `<span lang={seg.lang}>` |
| **Web (Next.js 15)** | Identical reader-scoped CSS `[lang='...']` contract |
| **Mobile (Flutter)** | Explicit `segment.lang` → `TextStyle(fontFamily: ...)` mapping |

## 4. Guardrails

- **Automatic language detection is advisory only:** Because Arabic and Urdu share most of the Arabic Unicode block (`U+0600–U+06FF`), script heuristics must never silently overwrite authoritative `book.language` or user-selected Note language metadata.
- **Content authenticity:** Synthetic dev/test fixtures must remain clearly labeled as synthetic and must never appear as attributed religious sources in production builds (AMD-02).
- **Local font loading:** Bundled `.ttf` binaries in `public/fonts/` use `font-display: block` + `<link rel="preload">` to eliminate Windows WebView2 FOUT startup flash.
