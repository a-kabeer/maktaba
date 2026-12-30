# CI/CD & Release Signing Guide

## 1. Automated CI Workflow (`.github/workflows/ci.yml`)
Every push/PR to `main`/`master` runs **8 read-only jobs** with **zero secrets** and zero dependency on `E:\جبرئیل` (all 8 jobs verified green on PR #1 `1b81e23`):

1. **`api-contract` (`API / OpenAPI Contract Conformance`):** Verifies implemented Go API book/search routes and `runTantivySearch` match `docs/openapi.yaml`.
2. **`go-api` (`Go API`):** `go vet ./... && go test ./...` (`services/api`).
3. **`desktop` (`Desktop`):** `npm ci && npm run build` (`apps/desktop`).
4. **`web` (`Web`):** `npm ci && npm run build` (`apps/web`).
5. **`mobile` (`Mobile`):** `flutter pub get && flutter analyze --no-pub && flutter test --no-pub` (`apps/mobile`).
6. **`rust-workspace` (`Rust Workspace`):** `cargo test --workspace`.
7. **`postgres-schema` (`PostgreSQL DDL Conformance`):** Verifies `schemas/postgres/001_initial.sql` byte-matches `services/api/migrations/0001_init.up.sql`, applies the migration to live PostgreSQL 16, and asserts composite `cursor_key` columns, `account_exports`, and off-database `deleted_user_ids` ledger enforcement.
8. **`compliance-gates` (`Compliance Guardrails`):** Automated static guardrails:
   - Fail if `USING fts5` appears in `schemas/` or active code.
   - Fail if any `.env` file (other than `.env.example`) is tracked in Git.
   - Fail if forbidden font names (`Noto Nastaliq Urdu`, `Jameel Noori`) appear in `config/` or active app source/config.

## 2. Release Signing Checklist
- **Android (`com.maktabatulkabeer.app`):** Sign release `.aab` with upload keystore stored outside Git (GitHub Secrets / offline vault). Verify with `apksigner` / `jarsigner`. *(Cloud Android APK build workflow added in PR #70; `< 30 MB` `arm64-v8a` base split via `bundletool` is a provisional target governed by `MKB-87`.)*
- **Desktop (Tauri 2):** Code-sign installers on release branch with platform certificates stored outside Git.
- **Catalog Manifest:** Sign `catalog-v{N}.json` using offline Ed25519 production key (`kid` rollover supported); verify signature before publishing to the active artifact host (current `micro-1` local storage, optional Cloudflare R2, or target static CDN).
