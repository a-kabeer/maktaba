# `FINAL_READINESS_AUDIT.md` — Maktabatul Kabeer (`com.maktabatulkabeer.app`)

**Date:** 2026-12-19  
**Architecture Baseline:** `ADR-001` Rev 1.3  
**Package ID / Bundle Identifier:** `com.maktabatulkabeer.app` (locked)  
**Domain Placeholder:** `maktabatulkabeer.example.org`  
**License:** Private & Proprietary (permissive third-party dependencies only; SIL OFL 1.1 fonts only)  
**Status:** Phases 1–5 (`T-001` through `T-025`) Scaffolded & Verified Locally — **Not Yet Deployed to Production**

---

## 1. Exact Completion Metrics (`T-001`–`T-025`)

| Phase | Tasks | Key Artifacts Verified | Status |
| :--- | :--- | :--- | :--- |
| **Phase 1: Foundation & Identity** | `T-001`–`T-005` | Monorepo (`apps/`, `crates/`, `services/api/`, `tools/`, `schemas/`, `config/`), locked `com.maktabatulkabeer.app`, `.env.example`, SQLite DDL (`001`–`004`), PostgreSQL 18.7 migrations (`0001_init`), `crypto-jcs` (RFC 8785 + Ed25519 + `db_identity`). | Complete |
| **Phase 2: Corpus Pipeline** | `T-006`–`T-010` | `tools/maktaba-ingest` (`parser.rs`, `packer.rs` w/ `train_zstd_dictionary`, `manifest.rs`), `resumable_installer.dart` (`computeRequiredFreeDiskBytes` + atomic install), `guest_migration_journal.dart` (topological FK remap). | Complete |
| **Phase 3: Rust Tantivy Search** | `T-011`–`T-015` | `crates/tantivy-index` (`PassageSearchIndex`, `DictionaryIndex`, `normalizer.rs`, `morphology.rs`, `search_latency.rs` bench), `crates/native_bridge` (`flutter_rust_bridge` v2), `search_controller.dart`. | Complete |
| **Phase 4: UI/UX, BiDi & Verification** | `T-016`–`T-020` | `theme_tokens.json` + auto-generator (Dart/TS/CSS), `app_theme.dart` (4 palettes + OFL 1.1 stack), `print_verification.dart` (`AMD-02`), `passage_anchors.dart` (`AMD-04`), `app_localizations.dart` (6 Arabic CLDR forms + numeral toggle), `reader_view.dart` (`page_mappings` sync + separated `حواشی`). | Complete |
| **Phase 5: Security, Sync & QA** | `T-021`–`T-025` | Go `internal/sync/service.go` (gapless per-user revision, idempotent `change_id`, `REVISION_MISMATCH`, `410 RESYNC_REQUIRED`, device revocation), Go `internal/auth/otp.go` (HMAC-SHA256 + atomic single-use + rate limits), Go `internal/auth/tokens.go` (SHA-256 refresh tokens + `family_id` replay revocation), Flutter `secure_token_store.dart` & `sync_client.dart`, zero Rust warnings, this audit report. | Complete |

---

## 2. Observed Test & Static Compliance Counts (Zero Fabricated Numbers)

| Suite / Check | Result | Exact Count / Output |
| :--- | :--- | :--- |
| **Flutter Static Analysis (`flutter analyze`)** | **PASS** | `No issues found!` |
| **Flutter Tests (`flutter test`)** | **PASS** | **15/15 passed** (`phase1_foundation_test`, `phase2_pipeline_test`, `phase3_search_test`, `phase4_ui_bidi_test`, `phase5_sync_auth_test`, `widget_test`) |
| **Go Backend (`go vet ./...` & `go test -v ./...`)** | **PASS** | **6/6 passed** (`internal/auth`: 2, `internal/crypto`: 1, `internal/sync`: 3; `internal/config`: no test files) |
| **Rust Workspace (`cargo test --workspace`)** | **PASS** | **7/7 passed** (`crypto-jcs`: 2, `maktaba-ingest`: 3 incl. `train_zstd_dictionary`, `tantivy-index`: 2, `native_bridge`: 0; zero warnings after `T-024`) |
| **Gate E Synthetic Warm Bench (`cargo bench -p tantivy-index`)** | **PASS (Synthetic)** | 1,000-doc warm desktop: `dictionary_lookup` = **89.52 µs** (`[76.59 µs, 105.81 µs]`); `passage_search` = **96.21 µs** (`[94.97 µs, 97.57 µs]`). **Full 5 GB mobile `arm64-v8a` benchmark still pending.** |
| **SQLite FTS5 Prohibition** | **PASS** | `COMPLIANCE_CHECKS_CLEAN` (zero `USING fts5` or `VIRTUAL TABLE` DDL in `schemas/sqlite/*.sql`) |
| **Locked SIL OFL 1.1 Fonts** | **PASS** | `COMPLIANCE_CHECKS_CLEAN` (`Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, `Inter`; **zero** `Noto Nastaliq Urdu` in `config/` & generated Dart/TS/CSS) |
| **AGPL / GPL / Legacy RC4 Exclusion** | **PASS** | Zero `MuPDF`, zero JVM `PdfBox`/`Apache Tika`/`BouncyCastle`, zero client-side RC4 |
| **Workspace Isolation** | **PASS** | `E:\جبرئیل` and `rea-main` remained strictly untouched |

---

## 3. Production Credentials & Secrets Policy
- **Zero production credentials, OAuth secrets, `SERVER_OTP_PEPPER`, `BACKUP_TOMBSTONE_PEPPER`, Ed25519 signing keys, R2 keys, or app-store keystores were generated or committed.**
- All environments use placeholders in `.env.example` (`maktabatulkabeer.example.org`). Real secrets must be provisioned out-of-band in the deployment secret manager before launch.

---

## 4. Remaining Production Deployment Roadmap (Post-Phase 5)
1. **Live PostgreSQL 18.7 & Go HTTP Server Wiring:** Bind `internal/sync`, `internal/auth`, and `internal/crypto` to `pgx/v5` + `sqlc` queries against a live ARM64 PostgreSQL 18.7 container (Docker Compose + Caddy TLS). Execute DR restore drill including `deleted_user_ids` scrubbing.
2. **Full 5 GB Corpus Ingestion & Mobile `arm64-v8a` Gate E Benchmark:** Run `tools/maktaba-ingest` offline over the authorized `E:\جبرئیل` corpus (read-only), verify Zstd ratio & Ed25519 signed R2 manifests, and re-measure Tantivy `<10 ms` p95 latency, $\alpha_{\text{idx}}$, and peak RSS on real mid-tier Android (`≤ 3 GB RAM`) and iOS hardware.
3. **Desktop (Tauri 2 + React) & Web (Next.js) Client Builds:** Wire `dockview-react`, `pdfjs-dist`, `@tanstack/react-table`, `Tiptap`, `TanStack Query`, `Zod`, `Lucide React`, and generated `theme_tokens.g.ts` / `theme_tokens.g.css`; complete macOS WKWebView Nastaliq rendering spike (`UD-5`).
4. **Release Signing & Store Submission:** Provision offline hardware/air-gapped Ed25519 manifest key, Android release keystore (`com.maktabatulkabeer.app`), Apple Developer distribution certs, and Tauri code-signing/notarization certificates.
