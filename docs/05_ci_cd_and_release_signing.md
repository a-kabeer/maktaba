# CI/CD & Release Signing Guide

## 1. Automated CI Workflow (`.github/workflows/ci.yml`)
Every push/PR to `main`/`master` runs 6 read-only jobs with **zero secrets** and zero dependency on `E:\جبرئیل`:
1. **`go-api`:** `go vet ./... && go test ./...` (`services/api`)
2. **`desktop`:** `npm ci && npm run build` (`apps/desktop`)
3. **`web`:** `npm ci && npm run build` (`apps/web`)
4. **`mobile`:** `flutter pub get && flutter analyze --no-pub && flutter test --no-pub` (`apps/mobile`)
5. **`rust-workspace`:** `cargo test --workspace`
6. **`compliance-gates`:** Automated static guardrails:
   - Fail if `USING fts5` appears in `schemas/` or active code.
   - Fail if any `.env` file (other than `.env.example`) is tracked in Git.
   - Check that forbidden font names are not configured in active app source/config.

## 2. Release Signing Checklist
- **Android (`com.maktabatulkabeer.app`):** Sign release `.aab` with upload keystore stored outside Git (GitHub Secrets / offline vault). Verify with `apksigner` / `jarsigner`.
- **Desktop (Tauri 2):** Code-sign installers on release branch with platform certificates stored outside Git.
- **Catalog Manifest:** Sign `catalog-v{N}.json` using offline Ed25519 production key (`kid` rollover supported); verify signature before uploading to Cloudflare R2.
