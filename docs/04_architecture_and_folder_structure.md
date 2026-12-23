# Architecture & Folder Structure

## 1. Monorepo Layout
```text
E:\MaktabatulKabeer\
├── AGENTS.md                 # Mandatory agent & contributor rules
├── README.md                 # 1-page overview & quick start
├── config/
│   ├── app_config.json       # App metadata & environment defaults
│   └── theme_tokens.json     # Single source of truth for Dart/TS/CSS themes
├── apps/
│   ├── mobile/               # Flutter (Riverpod, go_router, pdfrx, sqlite3)
│   ├── desktop/              # Tauri 2 + React/Vite (dockview, TanStack Table, TipTap, PDF.js)
│   └── web/                  # Next.js 15 (App Router)
├── services/
│   └── api/                  # Go net/http (:8082) + PostgreSQL 16 Docker (:5433)
├── crates/
│   ├── tantivy-index/        # Exclusive full-text & dictionary search (zero FTS5)
│   ├── crypto-jcs/           # RFC 8785 JCS canonicalization & Ed25519 signing
│   └── native_bridge/        # flutter_rust_bridge v2 bindings
├── tools/
│   ├── maktaba-ingest/       # Offline CLI converter, Zstd packer, manifest signer
│   └── gen_theme_tokens.ps1  # Generates Dart, TS, and CSS theme token files
├── schemas/
│   ├── postgres/             # Cloud PostgreSQL 16 LTS DDL (001_initial.sql)
│   ├── sqlite/               # Catalog, book, local downloads, user data (zero FTS5)
│   └── json/                 # Canonical JSON Schemas (catalog, content, rules, sync, tabs)
└── docs/                     # ADR-001 v1.3, Frozen Functional SSOT (06–09), OpenAPI 3.1, audits & runbooks
```

## 2. Core Architectural Principles
1. **Offline-First & Account-Optional:** Reading and local search work with zero internet or account.
2. **Data Separation:** Immutable book databases (`book.db`) are strictly separate from user notes, bookmarks, and history (`user_data.db`).
3. **Single Search Engine:** Rust Tantivy powers both full-text passage search (`text_exact` default, `text_broad` opt-in) and dictionary lookup. SQLite handles relational metadata only — **zero FTS5**.
4. **Single Theme Source:** `config/theme_tokens.json` generates Dart, TypeScript, and CSS token files via `tools/gen_theme_tokens.ps1`.
5. **Reusability Policy:** Avoid premature abstraction; extract `packages/ui`, `packages/api-client`, and `packages/contracts` once Desktop and Web share duplicated multi-screen logic.

## 3. Flutter Mobile Feature Layout (`apps/mobile/lib/`)
- `app/` — `app_router.dart` (`go_router`), `app_providers.dart` (Riverpod)
- `core/` — theme engine, print verification (`AMD-02`), passage anchors (`AMD-04`), resumable installer, local SQLite user DB, secure token store, sync client
- `features/` — `reader/` (`pdfrx` PDF pane, Unicode/PDF page sync, separated `حواشی`)
