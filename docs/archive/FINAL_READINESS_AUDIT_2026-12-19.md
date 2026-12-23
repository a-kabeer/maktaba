> **SUPERSEDED (2026-12-21):** Archived historical snapshot. Active test baseline and milestone status are maintained in `docs/PROGRESS_TRACKER.md`.

# Maktabatul Kabeer — Final Readiness Audit (Reconciled 2026-12-19)

- **Active SSOT:** [ADR-001_v1.3_unified.md](ADR-001_v1.3_unified.md)
- **Archived:** `docs/stage2/` (legacy reference only)
- **Database Locked:** **PostgreSQL 16 LTS** (PG `18.7` references removed)
- **Desktop PDF Locked:** **PDF.js (`pdfjs-dist`)**
- **Fonts Locked:** Direct-bundled SIL OFL 1.1 (`Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, `Inter`; zero `Noto Nastaliq Urdu`, zero `Jameel Noori Nastaleeq`)
- **Search Locked:** Rust **Tantivy** (`crates/tantivy-index`, fields `text_exact` / `text_broad`; zero SQLite FTS5)

## 1. Live Verified Test Results (2026-12-19)

| Component | Command | Result | State |
| :--- | :--- | :--- | :---: |
| **Go API (`services/api`)** | `go test -count=1 ./...` | **4/4 packages PASS** (`auth`, `crypto`, `storage`, `sync`) | `Unit-Verified` |
| **Flutter Mobile (`apps/mobile`)** | `flutter test --no-pub -r compact` | **18/18 tests PASS** | `Unit-Verified` |
| **Rust Workspace (`crates/`, `tools/`)** | `cargo test --workspace --no-fail-fast` | **8/8 tests PASS** (`crypto-jcs`: 2, `maktaba-ingest`: 3, `tantivy-index`: 3) | `Unit-Verified` |
| **Desktop (`apps/desktop`)** | `npm run build` | PASS (prior verified build) | `Unit-Verified` |
| **Web (`apps/web`)** | `npm run build` | PASS (prior verified build) | `Unit-Verified` |

## 2. Not Yet Production-Verified (Pending Before Launch)

1. **Real Urdu Corpus Ingest:** `E:\جبرئیل\MaktabaJibreel.mdbx` uses legacy RC4 encryption — needs authorized unencrypted export (never bypass).
2. **5 GB Mobile Benchmark & Physical Android QA:** Not yet executed on a real Android device.
3. **Production Infra (Oracle A1 + Caddy TLS + Cloudflare R2):** Documented in `03_deployment_and_ops_runbook.md`, not yet provisioned.
4. **Production Ed25519 Signing Keys & Secret Rotation:** Dev keys only; offline vault/HSM keys required before release.
5. **Go API HTTP & Rust Tantivy Wiring (`TB-1` Implementation):** Wire `internal/auth`, `internal/sync`, `internal/account`, and Go-to-Rust Tantivy search integration to live PostgreSQL 16 against the completed `docs/openapi.yaml` contract.
6. **Gate 1 End-to-End Verification:** Implement and verify crash-safe Guest-to-Single-Account migration (`F-115`) before activating cloud sync or Cloud Shelf writes in `v1.0`.
