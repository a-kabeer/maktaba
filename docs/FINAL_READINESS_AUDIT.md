# Maktabatul Kabeer — Final Readiness Audit (Reconciled 2026-12-23)

- **Active SSOT:** [ADR-001_v1.3_unified.md](ADR-001_v1.3_unified.md) | **Milestone Tracker:** [PROGRESS_TRACKER.md](PROGRESS_TRACKER.md)
- **Archived:** `docs/archive/` (superseded `ADR-001 v1.2`, `stage2/`, and `2026-12-19` audit snapshot)
- **Database Locked:** **PostgreSQL 16 LTS**
- **Desktop PDF Locked:** **PDF.js (`pdfjs-dist`)**
- **Fonts Locked:** Direct-bundled SIL OFL 1.1 (`Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, `Inter`; zero `Noto Nastaliq Urdu`, zero `Jameel Noori Nastaleeq`)
- **Search Locked:** Rust **Tantivy** (`crates/tantivy-index`, fields `text_exact` / `text_broad`; zero SQLite FTS5)

## 1. Live Verified Test & Build Results (2026-12-23)

| Component | Command | Result | State |
| :--- | :--- | :--- | :---: |
| **GitHub Actions CI (Remote)** | `.github/workflows/ci.yml` (PR #1 `1b81e23`, run `51397328603`) | **8/8 jobs PASS** (`api-contract`, `go-api`, `desktop`, `web`, `mobile`, `rust-workspace`, `postgres-schema`, `compliance-gates`) | `Unit-Verified` |
| **Go API (`services/api`)** | `go test -count=1 ./...` + `go vet ./...` | **6/6 packages PASS** (`cmd/api`, `auth`, `config`, `crypto`, `storage`, `sync`); `go vet` PASS | `Unit-Verified` |
| **Flutter Mobile (`apps/mobile`)** | `flutter analyze --no-pub` + `flutter test --no-pub -r compact` | **0 issues; 40/40 tests PASS** (Wave 1 `F-101`–`F-105`, FRB 2.13.0 bridge, Phase 6 `M-06`/`M-07`) | `Unit-Verified` |
| **Android `arm64-v8a` Debug APK** | `flutter build apk --debug --target-platform android-arm64 --no-pub` | **PASS** (`app-debug.apk`, `100.87 MB`, bundles `lib/arm64-v8a/libnative_bridge.so` `4.91 MB`, `libpdfium.so`, `libpdfrx.so`, 4 SIL OFL fonts) | `Scaffolded` *(device QA pending)* |
| **Rust Workspace (`crates/`, `tools/`)** | `cargo test --workspace --no-fail-fast` | **8/8 tests PASS** (`crypto-jcs`: 2, `maktaba-ingest`: 3, `tantivy-index`: 3) | `Unit-Verified` |
| **Desktop (`apps/desktop`)** | `npm run build` | PASS (verified `2026-12-22` & PR #1 CI) | `Unit-Verified` |
| **Web (`apps/web`)** | `npm run build` | PASS (verified `2026-12-22` & PR #1 CI) | `Unit-Verified` |

## 2. Not Yet Production-Verified (Pending Before Launch)

1. **Mobile Wave 1 & Device QA (`M-02`, `M-03`, `M-06`/`M-07` UI wiring):** `M-06` local annotation persistence and `M-07` reading-session persistence are `Unit-Verified` in the 40/40 Flutter suite; Reader/lifecycle UI wiring, remaining screen Urdu copy pass (`M-02`), and physical Android device QA + 5 GB Gate E benchmark (`M-03`) remain pending.
2. **Real Urdu Corpus Ingest (`C-05`):** `E:\جبرئیل\MaktabaJibreel.mdbx` uses legacy RC4 encryption — needs authorized unencrypted export (never bypass).
3. **Go API HTTP Wiring (`TB-1`):** Wire `internal/auth`, `internal/sync`, and `internal/account` handlers to live PostgreSQL 16 against `docs/openapi.yaml` (catalog, manifest, book detail, passages, and Go→Rust `maktaba-search` are already live-smoke-verified).
4. **Gate 1 End-to-End Verification (`F-115`):** Implement and verify crash-safe Guest-to-Single-Account migration before activating cloud sync or Cloud Shelf writes in `v1.0`.
5. **Production Infra & Signing (`O-03`–`O-07`):** Remote 8-job CI (`O-01`, `O-02`) is green on `main`; provisioning Oracle A1 + Caddy TLS + Cloudflare R2, configuring off-DB HMAC DR scrubber + SMTP (`TB-3`), and generating offline production Ed25519 signing keys remain pending.
