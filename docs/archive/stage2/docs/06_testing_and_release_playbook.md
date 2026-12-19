# `docs/06_testing_and_release_playbook.md` — Testing, Benchmarks & Release Playbook (Rev 1.3)

**Scope:** Comprehensive verification strategy (`AT-01`–`AT-18`), Gate E `<10 ms` p95 Tantivy benchmarks, RTL/BiDi/ICU validation, concurrency/battery-drain testing, and production release checklist for `com.maktabatulkabeer.app`.

---

## 1. Test Pyramid & Acceptance Matrix (`AT-01`–`AT-18`)

| Category | Mandatory Automated Coverage |
| :--- | :--- |
| **Database & Migration (`T-003`, `T-023`)** | `catalog.db` & `book.db` `PRAGMA quick_check`, FK/CHECK constraint enforcement, `db_identity` mismatch panic test, `guest_migration_journal` crash-recovery & topological `id_remap` (`AT-02`, `AT-03`, `AT-04`). |
| **Sync & Concurrency (`T-021`, `AT-01`, `AT-10`, `AT-11`)** | Concurrent multi-device `POST /sync/push` + `GET /sync/pull` gapless revision ordering; clamped LWW `reading_progress`; non-destructive `notes` conflict copies; `410 RESYNC_REQUIRED` + `snapshot_revision` pinned pagination; `paused_by_privacy` (`AT-15`). |
| **Crypto, Auth & Manifests (`T-005`, `T-022`, `AT-08`, `AT-09`, `AT-13`, `AT-16`)** | 10-way concurrent OTP verification race test (1 succeeds, 9 fail `401`), 60s resend cooldown, invalid OAuth JWT rejection (`alg=none`, wrong `aud`, `email_verified=false`), RFC 8785 JCS + Ed25519 signature + revoked `kid` + anti-rollback `manifest_version`, DR `deleted_user_ids` scrubber. |
| **Tantivy Search & Gate E (`T-011`–`T-015`, `AT-05`)** | Exact vs Broad normalization (`ہ` `U+06C1` vs `ھ` `U+06BE` vs `ة` never collapsed in `text_exact`), scalar offset `<mark>` alignment on vocalized Arabic & Nastaliq, **`<10 ms` p95** dictionary & term search benchmark on mid-tier Android `arm64-v8a` & Desktop, zero SQLite FTS5 usage. |
| **UI, RTL/BiDi, ICU & Verification (`T-016`–`T-020`, `AT-12`, `AT-17`)** | Golden widget tests in `ar` (6 plural forms), `ur` (Nastaliq), `en`; `[0,1]` PDF & scalar Unicode highlight parity across Mobile/Desktop/Web; strict `is_print_verified` (`موافق للمطبوع`) suppression test when provenance metadata is absent. |
| **Resumable Downloads & Disk Guard (`T-009`, `AT-06`, `AT-07`)** | Chunked HTTP Range resume after network drop, Zstd + raw SHA-256 verification, concurrency-aware `RequiredFreeDiskBytes(S, K)` out-of-disk block test. |
| **Load & Battery Drain (`T-024`)** | 5 GB corpus indexing & query stress on Android `arm64-v8a` (≤ 3 GB RAM device), background download `WakeLock` battery profiling, and Oracle A1 ARM64 server load test. |

---

## 2. Production Release Checklist (`T-025`)
- [ ] Package ID locked to `com.maktabatulkabeer.app` across Android `build.gradle`, iOS `Info.plist`/Xcode, and Tauri `tauri.conf.json`.
- [ ] Private & Proprietary license headers and PDFium BSD-3-Clause/Apache-2.0 attribution notices bundled.
- [ ] Zero SQLite FTS5 tables or legacy RC4 code present in client builds (verified via CI static check).
- [ ] Gate E benchmark report signed off (`<10 ms` p95 dictionary & term search on target hardware).
- [ ] Offline publisher pipeline (`E:\جبرئیل` → `.db.zst` + `.pdf` + JCS/Ed25519 manifest) validated end-to-end against Cloudflare R2 staging bucket.
- [ ] All `AT-01`–`AT-18` acceptance tests green in CI; Android AAB & iOS IPA signed; Windows/macOS/Linux Tauri installers notarized/signed.
