# Architecture & Folder Structure

## 1. Monorepo Layout
```text
maktaba/
├── AGENTS.md                 # Mandatory agent & contributor rules + 28-skill routing table
├── README.md                 # 1-page overview & quick start
├── CHANGELOG.md              # Release & milestone history
├── SECURITY.md               # Vulnerability reporting & zero-secret guardrails
├── LICENSE                   # Proprietary license terms
├── NOTICE                    # Third-party open-source & SIL OFL 1.1 font attributions
├── .env.example              # Root environment template (aligned with services/api/.env.example)
├── .dockerignore             # Docker build context exclusions
├── .gitignore                # Git exclusions (never commit .env, keys, or corpus binaries)
├── .gitattributes            # Cross-platform line-ending & binary asset rules
├── .editorconfig             # Consistent formatting across Go, Rust, Dart, TS, SQL & YAML
├── Cargo.toml                # Rust workspace manifest
├── .agent/
│   └── skills/               # 28 project-specific AI agent skills
├── .github/
│   ├── workflows/ci.yml      # 8-job automated CI pipeline
│   ├── PULL_REQUEST_TEMPLATE.md
│   └── dependabot.yml        # Automated dependency update checks
├── config/
│   ├── app_config.json       # App metadata & environment defaults
│   └── theme_tokens.json     # Single source of truth for Dart/TS/CSS themes
├── apps/
│   ├── mobile/               # Flutter (Riverpod, go_router, pdfrx, sqlite3, FRB) + README.md
│   ├── desktop/              # Tauri 2 + React/Vite (dockview, TanStack Table, TipTap, PDF.js) + README.md
│   └── web/                  # Next.js 15 (App Router) + README.md
├── services/
│   └── api/                  # Go net/http (:8082) + PostgreSQL 16 Docker (:5433) + README.md
├── crates/
│   ├── README.md             # Shared Rust workspace overview
│   ├── tantivy-index/        # Exclusive full-text & dictionary search (zero FTS5)
│   ├── crypto-jcs/           # RFC 8785 JCS canonicalization & Ed25519 signing
│   └── native_bridge/        # flutter_rust_bridge v2 bindings
├── tools/
│   ├── maktaba-ingest/       # Offline CLI converter, Zstd packer, manifest signer + README.md
│   └── gen_theme_tokens.ps1  # Generates Dart, TS, and CSS theme token files
├── schemas/
│   ├── postgres/             # Cloud PostgreSQL 16 LTS DDL (001_initial.sql)
│   ├── sqlite/               # Catalog, book, local downloads, user data (zero FTS5)
│   └── json/                 # Canonical JSON Schemas (catalog, content, rules, sync, tabs)
└── docs/
    ├── README.md             # Master documentation index
    ├── ADR-001_v1.3_unified.md
    ├── openapi.yaml          # OpenAPI 3.1 contract (25 paths)
    ├── 00..09_*.md           # Product copy, API, ingest, ops, arch, CI, Frozen Functional SSOT
    ├── PROGRESS_TRACKER.md   # Master milestone & verification tracker
    ├── FINAL_READINESS_AUDIT.md
    ├── PACKAGE_MATRIX_AND_LICENSE_AUDIT.md
    └── archive/              # Superseded historical records only (ADR v1.2, 2026-12-19 audit, stage2)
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

## 4. On-Device Local Storage Layout & Proposed Private Import Firewall (`MKB-91`)
> **Proposed Implementation Target — Not Yet Implemented or Verified:** The `private_imports/` directory tree, `private_imports.db`, and `005_private_imports.sql` below are **proposed implementation targets** specified by `MKB-91` (`docs/13_private_on_device_document_import_and_isolation_firewall.md`). This documentation specification does **not** implement or establish the filesystem/database firewall; all isolation and zero-upload invariants remain **unverified** until application implementation and physical QA (`docs/10` §10).

On Mobile (`apps/mobile`) and Desktop (`apps/desktop`), app-private storage MUST enforce a **hard filesystem and database firewall** once implemented between signed public catalog data and user-imported private documents:

```text
<app_private_data_dir>/
├── catalog/
│   └── catalog.db                  # Signed public catalog metadata (001_catalog.sql; must never contain private imports)
├── books/
│   └── {book_id}/{edition_id}/v{ver}/  # Signed public book.db & book.pdf (must never contain private imports)
├── device/
│   └── local_downloads.db          # Signed public download state (003_local_downloads.sql; must never track private imports)
├── users/
│   └── user_data_{guest|user_id}.db    # Public-catalog user annotations & optional sync_outbox (004_user_data.sql)
├── tantivy_index/                  # Public catalog Rust Tantivy index (must never index private imports)
├── staging/                        # Public download & SAF backup/restore staging (MKB-90)
└── private_imports/                # [PROPOSED TARGET] Hard firewall: local-only, 0 bytes uploaded, never synced or catalog-indexed
    ├── files/{doc_id}.{ext}        # [PROPOSED] Validated PDF / TXT copies (EPUB blocked until parser audit; priv_ UUID namespace)
    ├── private_imports.db          # [PROPOSED — 005_private_imports.sql] Local-only metadata & private annotations (zero sync_outbox coupling)
    ├── cache/{doc_id}/             # [PROPOSED] Disposable thumbnails / sanitized chunks (cleared by Reset Control 3)
    └── staging/{import_uuid}/      # [PROPOSED] Ephemeral import validation workspace (swept on commit/cancel/error/startup)
```

- **Mandatory Isolation Requirement (Unverified Until Implementation & QA):** Once implemented, nothing inside proposed `private_imports/` may ever be inserted into `catalog.db`, `local_downloads.db`, `user_data_*.db` (`sync_outbox` / `user_library_items` / `guest_migration_journal`), `tantivy_index/`, CDN/R2 storage, or Go API / PostgreSQL 16 endpoints.
- **Web (`apps/web`) Boundary:** Web has no local filesystem sandbox or client SQLite; private on-device document import is `Not Supported` on Web.
