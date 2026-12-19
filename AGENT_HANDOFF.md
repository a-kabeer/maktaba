# AGENT_HANDOFF.md — Maktabatul Kabeer

> **Project Root:** `E:\MaktabatulKabeer\`  
> **Product Name:** Maktabatul Kabeer | **Package ID:** `com.maktabatulkabeer.app` | **License:** Private & Proprietary  
> **Domain Placeholder:** `maktabatulkabeer.example.org`  
> **Verified Git State:** Branch `master`, HEAD **`0c401d9`** (`clean` working tree prior to creating these two handoff files)  
> **Handoff Date:** `2026-12-19` (UTC+05:00)

---

## 1. Architecture & Technology Stack

| Layer | Technology | Key Notes |
| :--- | :--- | :--- |
| **Mobile (`apps/mobile`)** | Flutter 3.x + `flutter_riverpod` + `go_router` + `pdfrx` (PDFium) + `sqlite3` | 4-tab RTL Material 3 shell (`Library`, `Search`, `Reader`, `Notes / Settings`); universal deep link `/b/:bookId/v/:vol/p/:page`. |
| **Desktop (`apps/desktop`)** | Tauri 2 + React + Vite + `dockview-react` + `pdfjs-dist` (local worker) + `@tanstack/react-table` + `@tanstack/react-query` + `@tiptap/react` + `zod` + `lucide-react` | 3-pane side-by-side layout (`Library`, `Reader`, `Notes`), 4 themes (`Light`, `Sepia`, `Dark`, `AMOLED`). |
| **Web (`apps/web`)** | Next.js 15 + React + `@tanstack/react-query` + `zod` + `lucide-react` | Plain Urdu UI copy (`آن لائن`/`آف لائن`, `متن`/`PDF`/`متن + PDF`), consumes `theme_tokens.g.css`. |
| **Backend API (`services/api`)** | Go 1.22+ (`net/http` `ServeMux`) + `pgx/v5/pgxpool` | Local dev on **`:8082`** (avoids unrelated `SchoolOS.Local.Api` on `:8080`). |
| **Cloud DB** | PostgreSQL (`16-alpine` local Docker on **`5433->5432`**; prod baseline `18.7`) | Persistent volume `api_pgdata`, schema initialized from `migrations/0001_init.up.sql`. |
| **Search & Crypto (Rust Workspace)** | `crates/tantivy-index` (`tantivy 0.22`), `crates/crypto-jcs` (`ed25519-dalek`, `serde_json_canonicalizer`), `crates/native_bridge` (`flutter_rust_bridge 2.6`), `tools/maktaba-ingest` (`rusqlite`, `zstd`) | **Rust Tantivy EXCLUSIVELY** (**SQLite FTS5 prohibited**). |
| **CI** | `.github/workflows/ci.yml` | 5 jobs: `go-api`, `desktop`, `web`, `mobile`, `rust-workspace`. |

---

## 2. Confirmed ADRs, Hard Constraints & Superseded Decisions

### Confirmed (Active)
- **`ADR-001` Rev 1.3** (`docs/ADR-001_v1.3_unified.md` — committed in `5c89a1c`).
- **Tantivy Exclusivity:** Zero SQLite `FTS5` virtual tables in production/schemas.
- **Locked SIL OFL 1.1 Fonts (zero external CDNs, zero `Noto Nastaliq Urdu`):**
  - Urdu Prose & Notes: `Mehr Nastaliq Web` (`MehrNastaliqWeb.ttf`, `132,816` bytes)
  - Arabic Reading / Hadith: `Amiri` (`Amiri-Regular.ttf`, `431,116` bytes)
  - Arabic UI / Headers / Badges: `Noto Sans Arabic` (`NotoSansArabic-Regular.ttf`, `844,676` bytes)
  - English UI / Tabs: `Inter` (`Inter-Regular.ttf`, `876,576` bytes)
- **Strict `AMD-02` Print Verification Guardrail:** Never display `موافق للمطبوع` unless `isPrintVerified && manifestSignatureVerified && editionLabel && publisherId && sourceHash` (on Desktop/Web: `isPrintVerified && hasProvenance`).
- **Strict Script Nuance (`AMD-07`):** Keep `ہ` (`U+06C1`), `ھ` (`U+06BE`), and `ة` (`U+0629`) distinct in both `Exact` and `Broad` search modes.
- **Permissive Licensing Only:** Zero AGPL/GPL (`MuPDF` banned; PDFium/`pdfjs-dist` used), zero JVM mobile bloat (`PdfBox`/`Tika`/`BouncyCastle`), zero client-side RC4.
- **Read-Only Source Rule:** `E:\جبرئیل` must remain **strictly untouched**; zero encryption/RC4 bypass.

### Superseded Decisions
- Mobile `v1.0` SQLite FTS5 fallback (from `ADR-001` Rev 1.1/1.2) → **Superseded** in Rev 1.3 (Rust Tantivy exclusive).
- Unverified freeware `Jameel Noori Nastaleeq` / `Noto Nastaliq Urdu` → **Superseded** by SIL OFL 1.1 `Mehr Nastaliq Web`.
- Local Go API port `:8080` & Postgres host port `:5432` → **Shifted** locally to `:8082` and `:5433` due to host port conflicts.

---

## 3. Implementation Status

### Completed & Verified
- **Phases 1–5 (`T-001`–`T-025`)** scaffolded & tested locally (Flutter `18/18`, Go `7/7`, Rust `7/7` with `0` warnings).
- **Vertical Slice (`tools/maktaba-ingest`):** Release pipeline verified on 2 synthetic books (`sample-ar-001`, `sample-ur-002`) with Zstd compression (`34.99x` / `33.53x`), RFC 8785 + Ed25519 manifest, dual SHA-256, `PRAGMA quick_check`, Tantivy queries (`91–2,443 µs`), and separated footnotes.
- **Desktop (`apps/desktop`) & Web (`apps/web`):** Built cleanly with live API wiring (`/health`, `/api/v1/catalog`, `/api/v1/books/{id}/passages`), search bar, click-to-read, `حوالہ` citation button, 4 themes, all 4 local TTF fonts, and plain Urdu Web UI copy (`a2b7465`).
- **Governance, Docs & CI:** Commits `6d606eb`, `da7beaa`, plus Batches 1–4 (`5c89a1c`..`0c401d9`).

### Pending / Not Yet Done
- Full 5 GB real-corpus ingestion & mobile `arm64-v8a` Gate E Tantivy benchmark.
- Wiring Flutter `apps/mobile` directly to compiled `flutter_rust_bridge` v2 native `.so`/`.dylib` (currently uses `PreviewSearchEngineBridge` adapter).
- Live PostgreSQL `pgx/v5` + `sqlc` HTTP handlers for auth/sync endpoints (currently in-memory service packages + `/health`, `/books`, `/api/v1/catalog`, `/api/v1/books/{id}/passages`, `/api/v1/search`).
- Production secrets, Ed25519 hardware signing key, Cloudflare R2 bucket cutover, and Android/iOS/Tauri release signing.

---

## 4. Database, APIs, Auth & Security
- **Local SQLite (`schemas/sqlite/`):** `001_catalog.sql`, `002_book.sql`, `003_local_downloads.sql`, `004_user_data.sql` (`WAL`, `FK=ON`, `db_identity`, `guest_migration_journal`, zero FTS5).
- **Cloud PostgreSQL (`services/api/migrations/0001_init.up.sql`):** Per-user locked `user_sync_state`, `sync_changes` (`UNIQUE(user_id, change_id)`), `email_otp_challenges`, `refresh_tokens`, annotations, normalized `workspace_items`, `search_scopes`, `reading_sessions`, `ignored_books`.
- **Live Dev Endpoints (`http://localhost:8082`):** `GET /health`, `GET /books/{key...}`, `GET /api/v1/catalog`, `GET /api/v1/catalog/manifest`, `GET /api/v1/books/{book_id}/passages`, `GET /api/v1/search?q=...&mode=exact|broad`.
- **Auth & Security:** Keyed `HMAC-SHA256(SERVER_OTP_PEPPER)` OTP with atomic consumption & rate limits (`internal/auth/otp.go`); 256-bit opaque refresh tokens with `family_id` replay revocation (`internal/auth/tokens.go`); RFC 8785 + Ed25519 manifest verification & anti-rollback (`crates/crypto-jcs`, `internal/crypto/manifest.go`). Zero real secrets committed.

---

## 5. Known Bugs, Blockers & Test/Build Status
- **Real Corpus Pilot Blocker:** `E:\جبرئیل\MaktabaJibreel.mdbx` is legacy RC4 CryptoAPI encrypted (`5D-E4-49-FA-...`); requires an authorized unencrypted export for real-book ingestion.
- **Windows Developer Mode Blocker:** `flutter run -d windows` requires Developer Mode (`start ms-settings:developers`) for plugin symlinks.
- **Dev Server State:** Background Go API (`:8082`) and Desktop Vite (`:1420`) stopped after server restart and can be restarted anytime.
- **Last Verified Test/Build Results (in this session):**
  - `flutter analyze --no-pub`: **0 issues** | `flutter test --no-pub`: **18/18 passed**
  - `go test ./...`: **7/7 passed** (`auth`, `crypto`, `storage`, `sync`)
  - `cargo test --workspace`: **7/7 passed, 0 warnings**
  - `cargo bench -p tantivy-index` (1,000-doc synthetic warm desktop): `89.52 µs` dict / `96.21 µs` passage
  - `apps/desktop`: `tsc --noEmit && vite build` **exit 0**
  - `apps/web`: `npm run build` **exit 0** (`19.2 kB` / `128 kB` First Load JS)

---

## 6. Git State (Verified `2026-12-19`)
- **Branch:** `master`
- **HEAD:** `0c401d9 docs(ops,ci): complete Batch 4 (SMTP, backups, SQLite upgrade policy, CI compliance gates, Android 14+)`
- **Recent Commits:**
  ```text
  0c401d9 docs(ops,ci): complete Batch 4 (SMTP, backups, SQLite upgrade policy, CI compliance gates, Android 14+)
  9ef3b45 feat(search,docs): complete Batch 3 (Urdu ZWNJ/letter rules, حوالہ templates, sync-conflict UX copy)
  e644156 docs(schema): complete Batch 2 (OpenAPI 3.1, JSON schemas, SQLite/PG sync, corpus policy)
  5c89a1c docs: complete Batch 1 SSOT lock (ADR-001 v1.3, archive stage2, live test counts)
  da7beaa ci: add GitHub Actions workflow for API, Desktop, Web, Mobile, and Rust
  a2b7465 fix(web): apply plain Urdu UI copy matching desktop
  6d606eb docs: add governance, copy guide, architecture, API, and ops runbooks
  c410064 fix(desktop): replace technical UI labels with Urdu copy and widen catalog table
  479a0c9 chore: initial baseline commit for Maktabatul Kabeer
  ```
- **Uncommitted Changes:** Only the two newly created handoff files (`antigravity-history.md`, `AGENT_HANDOFF.md`), intentionally left uncommitted per instructions.

---

## 7. Prioritized Next Tasks
1. **Wire PostgreSQL-backed HTTP handlers** for Auth (OTP, refresh rotation) and Sync (`POST /api/v1/sync/push`, `GET /api/v1/sync/pull`, `410 RESYNC_REQUIRED`) in `services/api/`.
2. **Build & integrate `flutter_rust_bridge` v2 native library** into `apps/mobile` (`arm64-v8a` / `iOS`) and replace `PreviewSearchEngineBridge`.
3. **Run authorized unencrypted corpus pilot** through `tools/maktaba-ingest` and execute full 5 GB mobile Gate E benchmark.
4. **Enable Windows Developer Mode** (or attach Android device) to run live `apps/mobile` verification.
5. **Provision staging R2 bucket, Ed25519 manifest key, and CI verification** against GitHub Actions.
