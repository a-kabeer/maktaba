# Maktabatul Kabeer — Final Readiness Audit (Reconciled 2026-12-30 via `MKB-88`)

- **Active SSOT:** [ADR-001_v1.3_unified.md](ADR-001_v1.3_unified.md) | **Milestone Tracker:** [PROGRESS_TRACKER.md](PROGRESS_TRACKER.md)
- **Archived:** `docs/archive/` (superseded `ADR-001 v1.2`, `stage2/`, and `2026-12-19` audit snapshot)
- **Database & Sync Gate:** **PostgreSQL 16 LTS** — **plaintext cloud sync remains disabled in production until `P2-6` client-side E2EE verification** (`MKB-88`)
- **Desktop PDF Locked:** **PDF.js (`pdfjs-dist`)**
- **Fonts Locked:** Direct-bundled SIL OFL 1.1 (`Mehr Nastaliq Web` mandatory Urdu default with zero silent fallback; explicit user-controlled Urdu Naskh toggle proposing `Amiri` gated on `MKB-96` Urdu glyph/`ZWNJ` verification; `Noto Sans Arabic` UI sans-serif distinct from unbundled `Noto Naskh Arabic`; `Inter`; zero `Noto Nastaliq Urdu`, zero `Jameel Noori Nastaleeq`)
- **Search Locked:** Rust **Tantivy** (`crates/tantivy-index`, fields `text_exact` / `text_broad`; zero SQLite FTS5 — explicitly supersedes `v5.0.1` `SQLITE_ENABLE_FTS5`)
- **Infra Separation:** Current production topology is Oracle Cloud `micro-1` + `micro-2` (PR #69, optional R2), explicitly separated from target long-term static CDN / account-free / `P2-6` E2EE architecture.

## 1. Historical Baseline Test & Build Results (2026-12-23; see `PROGRESS_TRACKER.md` for PRs #2–#74)

| Component | Command | Result | State |
| :--- | :--- | :--- | :---: |
| **GitHub Actions CI (Remote)** | `.github/workflows/ci.yml` (PR #1 `1b81e23`, run `51397328603`) | **8/8 jobs PASS** (`api-contract`, `go-api`, `desktop`, `web`, `mobile`, `rust-workspace`, `postgres-schema`, `compliance-gates`) | `Unit-Verified` |
| **Go API (`services/api`)** | `go test -count=1 ./...` + `go vet ./...` | **6/6 packages PASS** (`cmd/api`, `auth`, `config`, `crypto`, `storage`, `sync`); `go vet` PASS | `Unit-Verified` |
| **Flutter Mobile (`apps/mobile`)** | `flutter analyze --no-pub` + `flutter test --no-pub -r compact` | **0 issues; 40/40 tests PASS** (Wave 1 `F-101`–`F-105`, FRB 2.13.0 bridge, Phase 6 `M-06`/`M-07`) | `Unit-Verified` |
| **Android `arm64-v8a` Debug APK** | `flutter build apk --debug --target-platform android-arm64 --no-pub` | **PASS** (`app-debug.apk`, `100.87 MB`, bundles `lib/arm64-v8a/libnative_bridge.so` `4.91 MB`, `libpdfium.so`, `libpdfrx.so`, 4 SIL OFL fonts) | `Scaffolded` *(device QA pending)* |
| **Rust Workspace (`crates/`, `tools/`)** | `cargo test --workspace --no-fail-fast` | **8/8 tests PASS** (`crypto-jcs`: 2, `maktaba-ingest`: 3, `tantivy-index`: 3) | `Unit-Verified` |
| **Desktop (`apps/desktop`)** | `npm run build` | PASS (verified `2026-12-22` & PR #1 CI) | `Unit-Verified` |
| **Web (`apps/web`)** | `npm run build` | PASS (verified `2026-12-22` & PR #1 CI) | `Unit-Verified` |

## 2. Not Yet Production-Verified (Reconciled 2026-12-30, Through PR #74)

1. **Physical Android Device QA & `MKB-87` Benchmarks (`M-03`, `MKB-30`):** `M-02` zero-jargon Urdu copy (PR #2) and cloud APK build workflow (PR #70) are merged, but physical `arm64-v8a` device QA, `< 30 MB` provisional base ABI measurement (`bundletool`), and 5 GB Gate E benchmarks (`< 10 ms` / `< 300 ms` — **`Proposed Engineering Target — Not Yet Benchmarked`**, requiring `N >= 100` runs for `p50`/`p95`, CPU/SoC + thermal state, and fresh-process vs. genuine OS cold-cache separation) remain pending.
2. **Real Urdu Corpus Ingest (`C-05`):** `E:\جبرئیل\MaktabaJibreel.mdbx` uses legacy RC4 encryption — needs authorized unencrypted export (never bypass).
3. **PG16 Plaintext Sync Gate (`P2-6` E2EE, `MKB-88`):** Go API HTTP/PG16 `pgstore` wiring (PR #24/#29), Gate 1 Guest migration (PR #30), SMTP OTP (PR #56), and durable NDJSON HMAC tombstones (PR #58/#68) are `Unit-Verified` in CI; however, **PG16 plaintext cloud sync remains disabled in production until `P2-6` client-side E2EE verification** is complete.
4. **`Amiri` Urdu Glyph & `ZWNJ` Verification (`MKB-96`):** Must be verified on Android/Desktop/Web before locking `Amiri` for the explicit user-controlled Urdu Naskh performance toggle.
5. **Production Cutover & Offline Signing (`O-03`, `O-05`, `O-06`, `O-07`):** Current production topology (`micro-1` + `micro-2`, PR #69; optional R2) and GHCR deploy workflow (PR #47) are in place; live `micro-2` DR scrubber drill, offline production Ed25519 manifest keys (`O-06`), and final store submission (`O-07`) remain pending.
