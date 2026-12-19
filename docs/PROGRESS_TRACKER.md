# Maktabatul Kabeer — Progress Tracker

Last updated: 2026-12-19 | Package ID: `com.maktabatulkabeer.app`

## Completed Milestones

| Phase / Track | Status | Notes |
| :--- | :---: | :--- |
| **Phase 1–5 (`T-001`–`T-025`)** | ✅ Done | Foundation, Zstd ingest, RFC 8785 + Ed25519 manifest, Tantivy search & dictionary, 4-theme UI engine, `AMD-02` guardrail, sync & hardened OTP/token auth |
| **Track A (Local Backend)** | ✅ Done | Docker PostgreSQL 16 (`:5433 -> 5432`), Go API (`:8082`), `/health`, `/api/v1/catalog`, `/api/v1/catalog/manifest`, `/books/...` |
| **Track B (Desktop & Web)** | ✅ Done | `apps/desktop` (Tauri 2 + React/Vite + Dockview + TanStack Table + TipTap + PDF.js worker) & `apps/web` (Next.js 15) — both build clean |
| **Track C (Mobile)** | ✅ Done | `apps/mobile` (Flutter 4-tab RTL shell, Riverpod, `go_router`, `pdfrx`, `sqlite3`, 18/18 tests passing) |
| **Option A & C (UX + Fonts)** | ✅ Done | Interactive catalog search, row click to Reader, `حوالہ` citation copy, all 4 SIL OFL 1.1 TTFs self-hosted locally |
| **Option 2 (Zero-Jargon UI)** | ✅ Done | Desktop `CatalogTable` & `App.tsx` technical terms replaced with plain Urdu copy (`c410064`) |
| **Governance Step 1 (Git)** | ✅ Done | Baseline commit `479a0c9` (249 files, clean `.gitignore`) |
| **Governance Step 2 (Core Docs)** | ✅ Done | `AGENTS.md` and `README.md` created |
| **Governance Steps 3–8 (Docs)** | ✅ Done | Progress tracker, copy guide, architecture/folders, API contract, ingestion & deployment runbooks |

## Remaining / Missing Items

1. **Real Corpus Ingest:** `E:\جبرئیل\MaktabaJibreel.mdbx` uses legacy RC4 CryptoAPI encryption — requires authorized unencrypted export/input before bulk real-book ingestion (never bypass).
2. **Shared React Packages (`packages/*`):** Extract shared UI/API/types between `apps/desktop` and `apps/web` only once both share identical screens.
3. **Production Deployment (Oracle A1):** Caddy TLS, Cloudflare R2 bucket, automated encrypted PostgreSQL backups, and secret rotation are documented in `03_deployment_and_ops_runbook.md` but not yet provisioned.
4. **Mobile Android Device QA:** Verify APK build, RTL Nastaliq rendering, and `pdfrx` PDF scrolling on a physical Android device.
5. **Production Key Management:** Replace development Ed25519 signing keys with offline HSM/vault-backed production keys before release.
