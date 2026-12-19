# AGENTS.md — Maktabatul Kabeer

> Permanent operating rules for all coding agents and contributors working in `E:\MaktabatulKabeer\`.
> **Active SSOT:** Only `docs/ADR-001_v1.3_unified.md` and root `docs/*.md` are authoritative. **`docs/stage2/` is ARCHIVED (legacy reference only — do not follow contradictory specs in it).**
> Package ID: `com.maktabatulkabeer.app` (permanent — do not change).

---

## 1. Non-Negotiable Project Rules

1. **Language Priority**
   - **Default & First Priority:** **Urdu (`ur`, RTL)** for both App UI and Book Corpus.
   - **Secondary / Future-Ready:** **Arabic (`ar`, RTL)** (keep architecture ready for future expansion).
   - **English (`en`):** Optional minimal UI-only strings (no English book corpus required).
   - Default library filters, default search priority (`ur-v1`), and default typography must be Urdu-first.

2. **Locked Typography (SIL OFL 1.1 — Zero External CDNs)**
   - **Urdu prose & UI:** `Mehr Nastaliq Web` ONLY — **NEVER use `Noto Nastaliq Urdu`**.
   - **Arabic reading / Quran / Hadith:** `Amiri`.
   - **Arabic UI / headers / badges:** `Noto Sans Arabic`.
   - **English / numerals:** `Inter`.
   - All font files must be self-hosted locally (no Google Fonts or third-party CDN links).

3. **Search Engine**
   - Use **Rust Tantivy** exclusively (`text_exact` default, `text_broad` opt-in).
   - Never destructively collapse distinct Urdu/Arabic letters (`ہ` U+06C1, `ھ` U+06BE, `ة` U+0629).
   - **Zero SQLite FTS5** in production schemas or queries.

4. **Print Verification (`AMD-02`)**
   - Never display `موافق للمطبوع` unless ALL provenance requirements are verified (`isPrintVerified`, signature, edition, publisher, source hash).
   - Display neutral digital-pagination badge (`ترقيم رقمي`) otherwise.

5. **User-Friendly UI Copy (Zero Jargon)**
   - Never expose internal/technical terms (`SQLite`, `Tantivy`, `Zstd`, `SHA-256`, `hybrid_pdf_unicode`, `API: ok`, `Ed25519`) in user-facing menus, titles, buttons, errors, or tooltips.
   - Use plain, clear Urdu/Arabic labels (e.g., `آن لائن` / `آف لائن`, `متن`, `PDF`, `متن + PDF`, `دوبارہ جانچیں`).

6. **Read-Only Source Boundary**
   - `E:\جبرئیل` is a **strictly read-only** backup source. Never write to, rename, delete, or modify anything inside it.

7. **Code Reusability & Clean Structure**
   - Do not duplicate shared React/UI/API logic across Desktop and Web.
   - Keep platform-specific Flutter code inside `apps/mobile/` and shared core search/crypto/ingest logic inside `crates/` and `tools/`.

---

## 2. Repository Layout

- `apps/mobile/` — Flutter mobile app (Riverpod, go_router, pdfrx, sqlite3)
- `apps/desktop/` — Tauri 2 + React/Vite desktop app (dockview-react, TanStack Table, TipTap, PDF.js)
- `apps/web/` — Next.js 15 web app (App Router, shared tokens)
- `services/api/` — Go `net/http` API (`:8082`) + PostgreSQL 16 Docker (`:5433 -> 5432`)
- `crates/` — Shared Rust workspace (`tantivy-index`, `crypto-jcs`, `native_bridge`)
- `tools/maktaba-ingest/` — Offline CLI book converter, Zstd packer, RFC 8785 + Ed25519 manifest signer
- `schemas/sqlite/` — Local SQLite schemas (catalog, book, downloads, user data — zero FTS5)
- `schemas/json/` — Canonical JSON Schemas (`catalog-v1`, `content_json`, `rule_json`, `sync_change_payload`, `tabs_json`)
- `config/` — `app_config.json` and single source of truth `theme_tokens.json`
- `docs/` — `ADR-001_v1.3_unified.md`, Frozen Functional SSOT (`docs/06`–`09`), `openapi.yaml`, package/license audit, governance & runbooks

---

## 3. Verification Discipline

Before claiming any change is complete:
- **Flutter (`apps/mobile`):** `flutter analyze --no-pub` and `flutter test --no-pub`
- **Desktop (`apps/desktop`):** `npm run build` (`tsc --noEmit && vite build`)
- **Web (`apps/web`):** `npm run build`
- **Go API (`services/api`):** `go vet ./...` and `go test ./...`
- **Rust (`crates/`, `tools/`):** `cargo test --workspace`

---

## 4. Security & Git Hygiene

- Never commit `.env` files, private keys, keystores, `.db`/`.pdf` corpus binaries, `node_modules/`, or build outputs.
- Keep `services/api/.env.example` updated when adding config variables.
