# Changelog

All notable changes to **Maktabatul Kabeer** (`com.maktabatulkabeer.app`) are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and milestones align with [`docs/PROGRESS_TRACKER.md`](docs/PROGRESS_TRACKER.md).

## [Unreleased]

### Added
- Root repository hygiene files: `.gitattributes`, `.editorconfig`, `CHANGELOG.md`, `NOTICE`, and `SECURITY.md`.
- GitHub collaboration and dependency hygiene: `.github/PULL_REQUEST_TEMPLATE.md` and `.github/dependabot.yml`.
- Master documentation index at `docs/README.md` and thin component onboarding READMEs for `services/api`, `apps/desktop`, `apps/web`, `crates`, and `tools/maktaba-ingest`.

### Fixed
- Reconciled root `.env.example` with `services/api/.env.example` and `docs/03_deployment_and_ops_runbook.md` (API port `:8082`, PostgreSQL 16 LTS on `:5433`, `local_fs` storage, `CORS_ALLOWED_ORIGINS`, `TANTIVY_SEARCH_BIN`, `TANTIVY_INDEX_DIR`, `SQLITE3_BIN`, and `SMTP_*`).
- Updated `docs/05_ci_cd_and_release_signing.md` to match all 8 jobs in `.github/workflows/ci.yml`.
- Synchronized `docs/FINAL_READINESS_AUDIT.md`, `docs/04_architecture_and_folder_structure.md`, and root `README.md` with the post-PR #1 (`1b81e23`) verified baseline.

## [0.1.0-alpha] - 2026-12-23

### Added
- **PR #1 (`1b81e23`):** All 8 GitHub Actions CI jobs (`api-contract`, `go-api`, `desktop`, `web`, `mobile`, `rust-workspace`, `postgres-schema`, `compliance-gates`) verified green on remote.
- **Mobile (`apps/mobile`):** Generated `flutter_rust_bridge` 2.13.0 bindings (`crates/native_bridge`), Phase 6 local annotation persistence (`M-06`) and reading-session auto-resume (`M-07`), 40/40 Flutter tests passing, and verified `arm64-v8a` Debug APK bundling `libnative_bridge.so`, `libpdfium.so`, `libpdfrx.so`, and all 4 SIL OFL 1.1 fonts.
- **Backend (`services/api`):** Go `/api/v1/search` wired to Rust `maktaba-search` binary, edition-scoped book detail and passage endpoints using read-only `sqlite3` CLI, CORS hardening, and archive-first PostgreSQL 16 upgrade bridge (`0002_preserve_legacy_schema`).
- **Track B Spec & Audit Closure (`F-10`, `F-11`):** 25-path `docs/openapi.yaml`, canonical `schemas/postgres/001_initial.sql`, `schemas/sqlite/001`–`004`, JSON schemas, and `docs/ADR-001_v1.3_unified.md`.

### Baseline - 2026-12-19
- Initial repository baseline (`479a0c9`), core architecture & ops runbooks (`6d606eb`), frozen functional SSOT (`docs/06`–`09`), and 28-skill `.agent/skills/` routing table (`9f51a46`).
