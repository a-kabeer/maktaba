# Maktabatul Kabeer — Release-Readiness & Physical Device QA Sign-Off (`Blocker 3`)

Last updated: 2026-12-31 *(Reconciled via `MKB-88`, `MKB-87`, `MKB-85`, `MKB-89`, `MKB-86`, `MKB-90`, `MKB-91` & `MKB-96`)* | Package ID: `com.maktabatulkabeer.app` | SSOT: `docs/ADR-001_v1.3_unified.md`

This runbook consolidates the remaining **external / operational release gates** (`M-03`, `C-05`, `O-03`–`O-06`) that require physical hardware, authorized unencrypted corpus input, or live cloud credentials before promoting `v1.0` to production.

---

## 1. `M-03` — Physical Android Device QA (Zero Emulator)

> **Requirement:** Execute on a real physical Android (`arm64-v8a`) device — never mark `M-03` complete from emulator-only runs.

### Build & Install Commands
```powershell
cd E:\MaktabatulKabeer\apps\mobile
flutter build apk --release --target-platform android-arm64 --no-pub
adb devices
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

### Mandatory Verification Matrix
| # | Check | Pass Criteria | Result |
| :-: | :--- | :--- | :-: |
| 1 | Cold launch & RTL shell | App launches in Urdu (`ur`) RTL with 4 bottom tabs and zero technical jargon (`SQLite`, `Tantivy`, `SHA-256`, `Ed25519` never visible) | `[ ]` |
| 2 | Offline Nastaliq typography | `Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, and `Inter` render cleanly in Airplane Mode (zero network calls) | `[ ]` |
| 3 | FRB Tantivy native search | Exact search for `گھر` does **not** match `گر`; Broad mode still keeps `ہ` / `ھ` / `ة` distinct | `[ ]` |
| 4 | `pdfrx` scroll & RAM DPI cap | Smooth PDF scrolling; low-RAM (`<= 3 GB`) devices cap render DPI at `150`, higher-RAM (`> 3 GB`) at `300` | `[ ]` |
| 5 | Local annotations & auto-resume | Create bookmark, note, highlight, and scroll progress → force-close app → reopen → session and annotations restore cleanly | `[ ]` |
| 6 | Gate E 5 GB search & ABI budget | Run `§6.4.1` & `§6.4.5` harness: disk headroom (`alpha_idx = 0.75`), Tantivy latency (`< 10 ms` warm / `< 300 ms` 500-book), and `bundletool` `arm64-v8a` split (`< 30 MB` provisional) — all **`Proposed Engineering Target — Not Yet Benchmarked`** (`N >= 100`, CPU/SoC + thermal state, cache regimes separated) | `[ ]` |
| 7 | Reader Nastaliq/Naskh FPS, RAM & Virtualized Pagination (`MKB-87` / `MKB-89`) | Run `§6.4.2` harness with `<= 500`-word virtualized pagination and bounded text-span layout caching on 1,500-page Urdu Nastaliq (`Mehr Nastaliq Web` default) + 2,000-page Arabic Hadith (`Amiri`) on 3–4 GB RAM Android (API 24+ & 33+): `>= 55 FPS` sustained scroll, `< 180 MB` peak RAM (**`Proposed Engineering Target — Not Yet Benchmarked`**) | `[ ]` |
| 8 | Flaky-network download harness | Run `§6.4.3` fault-injection harness across 50 book packs with injected disconnects/resets: `>= 99.5%` verified completion (**`Proposed Engineering Target — Not Yet Benchmarked`**), zero corrupted commits, zero orphan `.part`/`.tmp` files | `[ ]` |
| 9 | P0 Accessibility & 200% RTL scaling | Pass `§7` TalkBack (Android) / VoiceOver (iOS) RTL focus & plain-Urdu semantic audit + 200% system font-scaling check with zero clipped Nastaliq ligatures or overlapping controls | `[ ]` |
| 10 | Split-API TLS & cleartext block (`MKB-85`) | Verify TLS 1.2+ on Android API 24–28 and TLS 1.3 preferred on API 29+/33+/35; confirm cleartext HTTP is blocked (`usesCleartextTraffic="false"`, `network_security_config.xml`; iOS ATS `NSAllowsArbitraryLoads = false`) | `[ ]` |
| 11 | Bundled Ed25519 across API 24/29/33/35 (`MKB-85`) | Verify manifest signature acceptance and fail-closed rejection (tampered payload, unknown `key_id`, `revoked_key_ids`, expired envelope, lower `manifest_version` rollback, repeated `manifest_version` with differing `payload_sha256` equivocation vs. identical-hash idempotent accept, and canonical/legacy alias mismatch on `object_key`/`url`, hashes, or `bytes`/`size_bytes`) via bundled `crates/crypto-jcs` (`ed25519-dalek` over FRB) on API 24, 29, 33, and 35 — zero platform JCA Ed25519 dependency | `[ ]` |

---

## 2. `C-05` — Authorized Real Urdu Corpus Ingest

> **Strict Legal & Security Rule:** `E:\جبرئیل\MaktabaJibreel.mdbx` uses legacy RC4 encryption. **Never** reverse-engineer or bypass encryption. Ingest only from an **authorized unencrypted export** on an offline workstation (zero network, zero production upload/storage credentials).

```powershell
cd E:\MaktabatulKabeer
cargo run --release -p maktaba-ingest -- ingest `
  --input "<path-to-authorized-unencrypted-export.json>" `
  --book-id "<book_id>" `
  --edition-id "<edition_id>" `
  --version 1 `
  --output "services\api\data" `
  --signing-key-file "<offline-vault>\prod-2026-01.private.hex" `
  --key-id "prod-2026-01"
```

### Sign-Off Checks
- `[ ]` Every packed `book.db` passes `PRAGMA quick_check == "ok"` and contains zero SQLite `FTS5` tables.
- `[ ]` Dual SHA-256 (`zst_sha256` and `db_sha256`) recorded in `manifests/catalog-v1.json` under edition-scoped key `books/{book_id}/{edition_id}/v{version}/book.db.zst`.
- `[ ]` `is_print_verified: true` set **only** when all AMD-02 provenance conditions (`edition_label`, `publisher_id`, `source_hash`, matching `book_id`/`edition_id`, signed manifest) are satisfied.
- `[ ]` Verify signed manifest before publishing:
  ```bash
  cargo run --release -p maktaba-ingest -- verify-manifest \
    --manifest services/api/data/manifests/catalog-v1.json \
    --signature services/api/data/manifests/catalog-v1.sig \
    --pubkey-file /secure-offline/prod-2026-01.public.json \
    --min-version 0
  ```

---

## 3. `O-03` & `O-04` — Current Production Infrastructure (`micro-1` + `micro-2`) vs. Target CDN

> **Architecture Separation (`MKB-88`):** `micro-1` + `micro-2` is the **current production infrastructure** (updated in PR #69); neither Oracle Cloud nor optional Cloudflare R2 is locked as permanent long-term architecture. Target long-term architecture remains provider-agnostic static CDN delivery + account-free local-first + `P2-6` client-side E2EE sync. **PG16 plaintext cloud sync remains disabled until `P2-6` E2EE verification.**

Production Compose, Caddyfile, preflight validator, and environment templates live in `infra/prod/`:
- `infra/prod/docker-compose.prod.yml`
- `infra/prod/Caddyfile`
- `infra/prod/.env.prod.example`
- `infra/prod/scripts/preflight_cutover.sh`
- `services/api/Dockerfile` (multi-stage build bundling Go `maktaba-api`, `sqlite3`, and Rust Tantivy `maktaba-search`)

### Provisioning Steps
1. **Current Primary & Standby (`O-03` — Oracle Cloud `micro-1` + `micro-2`):**
   - **`micro-1` (Primary API + PG16 + Caddy + Local Artifacts):** Open ports `80/tcp` and `443/tcp` (and `443/udp` for HTTP/3); keep PostgreSQL `5432` strictly internal to Docker network.
   - Copy `infra/prod/.env.prod.example` → `infra/prod/.env.prod` on `micro-1` and populate real secrets (`chmod 600 infra/prod/.env.prod`), including optional `MICRO2_BACKUP_TARGET` for encrypted `scp` backup replication to `micro-2`.
   - Validate environment, deploy, and run live cutover smoke checks:
     ```bash
     ./infra/prod/scripts/preflight_cutover.sh check-env infra/prod/.env.prod
     docker compose -f infra/prod/docker-compose.prod.yml --env-file infra/prod/.env.prod up -d --build
     ./infra/prod/scripts/preflight_cutover.sh smoke "https://<API_DOMAIN>" "https://<ARTIFACT_DOMAIN>/books/<book_id>/<edition_id>/v1/book.db.zst"
     ```
2. **Optional Object Storage / Future Static CDN (`O-04` — Optional / Deferred):**
   - Not required for current `micro-1` + `micro-2` operation. When enabling Cloudflare R2 or a target static CDN, preserve immutable key layout `books/{book_id}/{edition_id}/v{version}/{book.db.zst|book.pdf}`, `Cache-Control: public, max-age=31536000, immutable`, and HTTP `Range` + `If-Range` strong `ETag` (`206 Partial Content` / `412 Precondition Failed`).

---

## 4. `O-05` — Automated Encrypted PostgreSQL Backups & Off-DB DR Scrubber Drill

Use `infra/prod/scripts/backup_and_scrub.sh`:
```bash
# Daily cron (02:00 UTC)
set -a && source infra/prod/.env.prod && set +a
./infra/prod/scripts/backup_and_scrub.sh backup

# Monthly DR restore & off-DB HMAC scrubber verification
./infra/prod/scripts/backup_and_scrub.sh verify-restore \
  /srv/maktaba/backups/maktaba_pg16_<STAMP>.sql.age \
  /secure-offline/age-identity.txt \
  /srv/maktaba/index/tombstones.ndjson
```
- `[ ]` Confirm encrypted `.sql.age` + `.sha256` replication to `micro-2` (`MICRO2_BACKUP_TARGET` over `scp`) or optional external backup store.
- `[ ]` Confirm `verify-restore` restores all 20 canonical public tables and scrubs deleted-account HMACs from the off-DB NDJSON tombstone ledger (`TOMBSTONE_LEDGER_PATH`, e.g., `/srv/maktaba/index/tombstones.ndjson`) without resurrecting deleted users.

---

## 5. `O-06` — Production Ed25519 Signing Keys & Secret Rotation

- `[ ]` Generate offline production Ed25519 manifest signing keypair on an air-gapped machine (store `.private.hex` in offline hardware/vault backup — never on the API server):
  ```bash
  cargo run --release -p maktaba-ingest -- keygen \
    --key-id prod-2026-01 \
    --out-dir /secure-offline/keys
  ```
- `[ ]` Embed production public key (`prod-2026-01.public.json`) + `kid` in client trust bundles (`apps/mobile`, `apps/desktop`, `apps/web`).
- `[ ]` Generate distinct production `JWT_ED25519_PRIVATE_KEY_B64` (`JWT_KEY_ID`), `SERVER_OTP_PEPPER`, `BACKUP_TOMBSTONE_PEPPER`, and `REFRESH_TOMBSTONE_PEPPER` (minimum 256-bit CSPRNG).
- `[ ]` Verify key rollover (`key_id` / `kid` overlap window) and `SignatureEnvelope.revoked_key_ids` (`--revoked-key-id`) fail-closed rejection (unknown `key_id`, expired `expires_at_unix`, JCS `payload_sha256` mismatch, lower `manifest_version` rollback, repeated `manifest_version` with differing `payload_sha256`, and canonical-vs-legacy alias conflicts on `object_key`/`url`, SHA-256 hashes, and `bytes`/`size_bytes`) per `docs/05_ci_cd_and_release_signing.md` §2.3 before `O-07` store submission.
- `[ ]` Confirm production API/artifact reverse proxy serves TLS 1.2 minimum with TLS 1.3 preferred, rejects TLS 1.0/1.1, and serves offline-signed `CatalogManifestEnvelope` payloads verbatim without mutating canonical JSON fields.

---

## 6. Unified Benchmark Harness Specification (`MKB-87`)

> **Qualification & Anti-Fabrication Policy:** Every unmeasured numeric performance, memory, or binary-size threshold in this repository is explicitly labelled **`Proposed Engineering Target — Not Yet Benchmarked`**. Existing 2-book synthetic smoke timings (`< 3 ms` cold / `< 0.2 ms` warm on `sample-ar-001`, `sample-ur-002`) are CI smoke checks only and MUST NOT be cited as production corpus benchmarks. No measurement may be fabricated, interpolated from emulator runs, or published without a complete hardware/OS/thermal record (`§6.1`–`§6.2`).

### 6.1 Benchmark Hardware, OS & Thermal State Profiles

All benchmarks MUST execute on release builds (never debug builds) against the reference tiers below:

| Tier | Platform | Hardware / OS Profile | Storage & Network | Build / Runtime |
| :--- | :--- | :--- | :--- | :--- |
| **`Tier A1`** | **Android (Low-End Floor)** | Physical `arm64-v8a` device, **3–4 GB RAM**, budget/midrange ARM64 SoC (e.g., Snapdragon 6xx / Helio G-series class), **Android API 24+** (min supported) and **API 33+** (modern baseline) | eMMC 5.1 / UFS 2.x; Airplane Mode for offline tests | Signed release `.aab` / `bundletool` `arm64-v8a` split |
| **`Tier A2`** | **Android (Midrange Reference)** | Physical `arm64-v8a` device, **6–8 GB RAM**, midrange ARM64 SoC (e.g., Snapdragon 7xx / Dimensity class), **Android API 33+** | UFS 2.2 / 3.1; Airplane Mode for offline tests | Signed release `.aab` / `bundletool` `arm64-v8a` split |
| **`Tier D1`** | **Desktop (Workstation Floor)** | Physical x86_64 or arm64 host (Windows 10/11 / macOS 14+ / Linux), **8 GB RAM floor** (legacy mid-tier Intel Core i5 / 4-core class, no dedicated GPU) up to 16 GB reference | NVMe / SATA SSD; offline for local search/reader | Tauri 2 release build (`cargo build --release` + prod Vite) |
| **`Tier W1`** | **Web (Client + Server)** | Server: `micro-1` (or documented staging host with vCPU/RAM/SSD logged) running Go API + Rust Tantivy (`maktaba-search`) + Next.js 15 prod build; Client: Chromium/Firefox desktop + mobile-throttled profile (4x CPU slowdown, Fast 3G/4G) | Server SSD; separate server compute latency from network RTT | Next.js 15 (`next build && next start`) + Go/Rust `--release` |

**Mandatory Environment & Thermal State Record (Required for Every Benchmark Report):**
- **Hardware & Build:** Exact physical device model / host SKU, **CPU/SoC** (model & core cluster topology), **RAM** (total & free at test start), **OS version & API level** (plus browser engine/version for Web), **storage class**, and **Git commit SHA / release artifact hash**.
- **Thermal State Separation (Never Mix Regimes):**
  1. **Cool Baseline:** Device idle `>= 10 min` at ambient room temperature (`20–26 °C`); record Android `PowerManager.getCurrentThermalStatus()` (`NONE`/`LIGHT`) or host CPU package temperature (`°C`) and battery temp before starting.
  2. **Sustained Post-Load Throttling:** Measured immediately after a 15-minute continuous mixed reader/search load; record thermal status (`MODERATE`/`SEVERE` if triggered) and battery/CPU temperature (`°C`). Cool-baseline and post-load runs MUST be reported in separate rows.

### 6.2 Statistical Protocol & Cache-Regime Separation

- **Sample Size (`N`) & Warmup Policy (`W`):**
  - Require **`N >= 100` measured runs** per query class or microbenchmark scenario for statistically reliable **`p50` and `p95`** reporting. Never report `p95` from `N < 100`.
  - Discard explicit warmup iterations before measurement: **`W >= 10`** warmup runs for search and cryptographic benchmarks; **`W >= 3`** full scroll/load cycles for reader profiling.
- **Required Summary Statistics (Per Scenario & Cache Regime):**
  - `N` (measured runs), `W` (discarded warmup runs), **`p50`**, **`p95`**, **`min` / `max`** and/or **`IQR` (`p75 - p25`)**, and **peak memory** (peak RSS and Dart/JS/native heap delta in MB).
- **Strict Separation of Three Cache Regimes (Never Conflate):**
  1. **`warm-cache`:** Process stays resident; Tantivy `MmapDirectory` segments and SQLite pages are hot in OS page cache after `W >= 10` warmup queries.
  2. **`fresh-process` (App-Restart — Repeatable on Unrooted Android):** App/process is fully terminated (`adb shell am force-stop com.maktabatulkabeer.app` on Android, or process exit on Desktop) and relaunched before each measured run; OS page cache is **not** dropped. MUST be labelled `fresh-process` and NEVER reported as `cold-cache`.
  3. **`os-cold-cache` (Genuine OS Cold-Cache — Controlled / Rooted Host Only):** Process is terminated **and** OS page cache is explicitly flushed (`sync && echo 3 > /proc/sys/vm/drop_caches` on Linux/rooted Android test host, `purge` on macOS, or full device reboot) prior to each measured run. MUST be labelled `os-cold-cache` with the exact cache-drop mechanism recorded.

### 6.3 Exact Corpora & Workload Profiles

| Corpus ID | Composition & Exact Size | Primary Subsystems Tested |
| :--- | :--- | :--- |
| **`Corpus S1` (500-Book)** | 500 Unicode/hybrid Urdu & Arabic books (~1.2–1.5 GB uncompressed SQLite text; ~180k–250k passages) | Mid-scale Tantivy search (`Tier A1`/`A2`/`D1`), `alpha_idx` ratio |
| **`Corpus S2` (5 GB Gate E)** | Full **5.0 GB** uncompressed corpus (~1,500–2,000 books; ~750k–1M passages) | Gate E Tantivy search (`Tier A1`/`A2`/`D1`/`W1`), disk guard `RequiredFreeDiskBytes(S, K)`, `alpha_idx` ratio |
| **`Corpus R1` (Urdu Nastaliq)** | **1,500-page** Urdu Unicode book rendered in `Mehr Nastaliq Web` (and separately in explicit Naskh toggle once `MKB-96` clears `Amiri` or fallback) | Reader FPS & peak RAM (`Tier A1` API 24+ & 33+, `Tier D1`, `Tier W1`) |
| **`Corpus R2` (Arabic Hadith)** | **2,000-page** Arabic Hadith volume with dense diacritics (`اعراب`) and separated footnotes (`حواشی`) in `Amiri` | Reader FPS, footnote layout & peak RAM (`Tier A1` API 24+ & 33+, `Tier D1`, `Tier W1`) |
| **`Corpus R3` (Hybrid / PDF)** | 500-page `hybrid_pdf_unicode` / `pdf_only` book | `pdfrx` RAM-aware DPI cap (`<= 3 GB`: 150 DPI; `> 3 GB`: 300 DPI) on Mobile; `pdfjs-dist` on Desktop/Web |
| **`Corpus D1` (50-Pack Fault)** | **50 book packs** (mixed `1 MB`–`150 MB` `.db.zst` + companion `.pdf`, ~1.5–2.0 GB total) | Flaky-network resumable download fault harness (`Tier A1`/`A2`/`D1`) |
| **`Corpus C1` (Manifests)** | Canonical RFC 8785 JCS catalog manifests at **100 books** (~50 KB), **1,000 books** (~500 KB), and **5,000 books** (~2.5 MB) + 10 MB / 100 MB `.db.zst` artifacts | Bundled Ed25519 verify & dual SHA-256 streaming throughput (`Tier A1`/`D1`/`W1`) |

### 6.4 Subsystem Benchmark Specifications & Reconciled Targets

#### 6.4.1 Search Benchmark (`crates/tantivy-index` / FRB / Go-to-Rust Web API)
- **Query Workload Classes (`N >= 100` measured runs per class after `W >= 10` warmups):**
  1. `Q1` Single-term Urdu exact (`text_exact`; balanced high-frequency and rare terms, e.g., `نماز`, `تفسیر`).
  2. `Q2` Multi-term Urdu phrase & `ZWNJ` exact vs. broad (`text_exact` vs. `text_broad`, e.g., `خوب‌صورت`, `گھر` vs. `گر`, `قرآن و سنت` verifying no bare `و` boolean `AND`).
  3. `Q3` Arabic diacritic-sensitive (`text_exact`) vs. broad (`text_broad`), preserving `ہ` / `ھ` / `ة` distinction.
  4. `Q4` Faceted / scoped search (language, author, century, `AMD-02` `print_parity_status == 'VERIFIED'`).
  5. `Q5` Zero-hit and long-tail miss queries (verifies worst-case posting-list traversal).
- **Measurements & Targets (All `Proposed Engineering Target — Not Yet Benchmarked`):**
  - Local Tantivy `warm-cache` latency (`Corpus S2`, 5 GB Gate E): **`< 10 ms` p95** (`Proposed Engineering Target — Not Yet Benchmarked`).
  - Local Tantivy `fresh-process` / `Corpus S1` (500-book) latency: **`< 300 ms` p95** (`Proposed Engineering Target — Not Yet Benchmarked`).
  - Genuine `os-cold-cache` latency (`Corpus S1` & `S2` on controlled/rooted host): logged separately with `p50`/`p95`/`IQR` and peak RSS delta (`Proposed Engineering Target — Not Yet Benchmarked`).
  - Index disk expansion ratio: verify empirical `tantivy_index_bytes / raw_unicode_db_bytes` against provisional **`alpha_idx = 0.75`** in `RequiredFreeDiskBytes(S, K)` (`Proposed Engineering Target — Not Yet Benchmarked`).
  - Web `GET /api/v1/search` (`Tier W1`): log server-side Go→Rust Tantivy execution latency separately from end-to-end HTTP RTT (`Proposed Engineering Target — Not Yet Benchmarked`).

#### 6.4.2 Reader Benchmark (Nastaliq / Naskh, Arabic Hadith & PDF)
- **Procedure:** Execute on `Tier A1` (3–4 GB RAM Android, **API 24+ & API 33+**), `Tier D1`, and `Tier W1` against `Corpus R1` (1,500-page Urdu Nastaliq in mandatory default `Mehr Nastaliq Web`), `Corpus R2` (2,000-page Arabic Hadith in `Amiri`), and `Corpus R3` (500-page PDF), verifying `MKB-89` **Unicode-safe `<= 500`-word virtualized pagination** (no split grapheme clusters, combining marks, or `ZWNJ`/`ZWJ` sequences; preserved shaping, BiDi context, and exact source offsets) and **bounded text-span LRU cache eviction** (including OS `onTrimMemory` / `didHaveMemoryPressure` and `200%` font-scale invalidation). Run `W >= 3` warmup cycles followed by **60 s sustained continuous scroll** plus **`N >= 100` random TOC/page jumps** in both cool-baseline and sustained post-load thermal states. Capture frame build/raster latency (`p50`/`p95` ms), jank frame count (`> 16.67 ms`), sustained FPS, and peak RSS / Dart+native heap (`dumpsys meminfo` / DevTools / OS RSS).
- **Reconciled Targets (`Proposed Engineering Target — Not Yet Benchmarked`):**
  - **`>= 55 FPS`** sustained scroll and **`< 180 MB` peak RAM** on **3–4 GB RAM Android (`Tier A1`, API 24+ & 33+)** (`Proposed Engineering Target — Not Yet Benchmarked`).
  - Verify the authoritative `pdfrx` RAM-aware DPI rule (`docs/08_domain_workflows_and_state_machines.md` §3.2: `<= 3 GB RAM` capped at 150 DPI; `> 3 GB RAM` at 300 DPI, stepping down to 150 DPI on 4 GB `Tier A1` devices if 300 DPI breaches the `< 180 MB` peak RAM target).

#### 6.4.3 Flaky-Network Resumable Download Fault Harness
- **Procedure:** Against `Corpus D1` (50 book packs) over a fault-injecting proxy/shaper enforcing random mid-stream TCP resets (every 15–45 s), 5–10 s offline blackouts, bandwidth caps (`500 kbps`–`2 Mbps`), HTTP `206 Partial Content` resume, `If-Range` / `412 Precondition Failed` ETag mismatch, and user Pause/Resume/Cancel across `N >= 100` transfer attempts (`50 packs × >= 2 passes`).
- **Reconciled Targets (`Proposed Engineering Target — Not Yet Benchmarked`):**
  - **`>= 99.5%`** verified completion rate (dual SHA-256 + `PRAGMA quick_check == "ok"` + atomic directory rename) (`Proposed Engineering Target — Not Yet Benchmarked`).
  - **0** corrupted committed books and **0** orphan `.part` / `.tmp` files remaining in `staging/` after completion or cancellation.

#### 6.4.4 Cryptographic Verification Microbenchmark (`crates/crypto-jcs`)
- **Procedure:** Release build (`--release`) on `Tier A1` (via FRB), `Tier D1`, and `Tier W1`. Run `W >= 10` warmups followed by **`N >= 100` measured runs** per manifest size in `Corpus C1` (100 / 1,000 / 5,000 books), reporting **raw Ed25519 signature verify** separately from **RFC 8785 JCS canonicalization** (`p50`, `p95`, `min`/`max` or `IQR`, peak RSS delta). Also measure streaming dual SHA-256 throughput (MB/s) on 10 MB and 100 MB `.db.zst` + `book.db` files.
- **Reconciled Target (`Proposed Engineering Target — Not Yet Benchmarked`):** Bundled Ed25519 verification **`< 1 ms` p95** (`Proposed Engineering Target — Not Yet Benchmarked`).

#### 6.4.5 Per-ABI Binary-Size & Bundle-Budget Specification
- **Android Per-ABI Procedure (`bundletool`):**
  ```bash
  cd apps/mobile
  flutter build appbundle --release
  bundletool build-apks \
    --bundle=build/app/outputs/bundle/release/app-release.aab \
    --output=build/app/outputs/bundle/release/maktaba.apks \
    --ks=<keystore> --ks-key-alias=<alias>
  bundletool get-size total \
    --apks=build/app/outputs/bundle/release/maktaba.apks \
    --dimensions=ABI
  ```
- **Required Breakdown:** Report exact **download size** and **on-device install size** for **`arm64-v8a`** (primary supported Android target) — and for **`armeabi-v7a`** (unverified/provisional until Flutter, Rust/FRB, crypto, and native dependency release artifacts are verified) and `x86_64` only when packaged — itemized by Flutter engine, Rust FRB/Tantivy `.so`, `pdfrx`/PDFium `.so`, `sqlite3`, and the 4 direct-bundled SIL OFL 1.1 fonts (plus any `MKB-96` fallback font delta).
- **Reconciled Provisional Target (`Proposed Engineering Target — Not Yet Benchmarked`):** **`< 30 MB` provisional target** for the **`arm64-v8a` release ABI split** via `bundletool` (not a final commitment — reconciles earlier `< 25 MB` estimate in `docs/PACKAGE_MATRIX_AND_LICENSE_AUDIT.md` with `v5.0.1` `< 30 MB`).
- **Desktop & Web Bundle Sizes:** Record Tauri 2 release installer size (`Tier D1`) and Next.js 15 first-load gzipped JS size (`Tier W1`) on every release candidate (`Proposed Engineering Target — Not Yet Benchmarked`).

---

## 7. P0 Accessibility QA Criteria (TalkBack / VoiceOver & 200% RTL Font Scaling)

All `v1.0` release candidates MUST pass both accessibility gates below on physical hardware (`Tier A1` Android API 24+ & 33+, iOS device, and Desktop/Web where applicable):

### 7.1 Screen Reader Navigation (`TalkBack` on Android & `VoiceOver` on iOS)
- `[ ]` **RTL Focus Order:** Swipe navigation traverses strictly right-to-left, top-to-bottom across all 4 bottom tabs, Catalog cards/filters, Search input & result snippets, Reader toolbar, Footnote (`حواشی`) sheet, and `حوالہ` citation dialog.
- `[ ]` **Plain-Urdu Semantic Labels (Zero Jargon):** Every icon button, tab, toggle, and badge exposes a clear Urdu semantic label in Urdu (`ur`) locale — zero unlabelled icon buttons, zero English fallback leaks, and zero technical jargon (`SQLite`, `Tantivy`, `SHA-256`, `Ed25519`, `hybrid_pdf_unicode`).
- `[ ]` **Scholarly Content & Provenance Announcements:** Passage body text, `AMD-02` print-parity/provenance badges (`موافق للمطبوع` / `ترقيم رقمي` / Machine OCR banner), and separated footnote markers are announced in logical reading order with BiDi isolation preserved.
- `[ ]` **Zero Focus Traps:** Opening and dismissing bottom sheets, search filters, Harakat/theme controls, and citation dialogs returns focus cleanly to the triggering control.

### 7.2 200% System Font Scaling (`textScaleFactor = 2.0` / Dynamic Type Accessibility XXL)
- `[ ]` **Zero Clipping on `Mehr Nastaliq Web`:** At **200% OS font scale** in Urdu (`ur`, RTL) and Arabic (`ar`, RTL), line height scales proportionally so Nastaliq ascenders, descenders, and stacked ligatures are never clipped vertically or horizontally.
- `[ ]` **Zero Overlapping Controls & Intact Touch Targets:** Navigation bar labels, Book Cards, `AMD-02` badges, Reader headers, Footnote drawers, and Citation buttons reflow cleanly without text overlap, horizontal truncation of primary actions, or touch targets shrinking below `48×48 dp` (Android) / `44×44 pt` (iOS).
- `[ ]` **BiDi & Citation Integrity:** Mixed Urdu/Arabic/Latin/numeral `حوالہ` citations and volume/page indicators remain readable and properly isolated (`dir="auto"`) at 200% scale.

---

## 8. Pre-Submission Store Data Safety / App Privacy Audit & Rights Takedown Gate (`MKB-86`)

> **Release Blocker (`O-07`):** No Google Play (closed, open, or production track) or Apple App Store submission may proceed until every gate below passes against the **actual built release binary, transitive dependency tree, and active production hosting/CDN stack**. Do **not** pre-promise `"No data collected"` store labels prior to completing this audit (`docs/03_deployment_and_ops_runbook.md` §8.2–§8.5).

### 8.1 Four-Surface Privacy Audit Sign-Off
- `[ ]` **Surface 1 — CDN / Hosting Request & IP Logs:** Audited Caddy JSON access logs (`micro-1`/`micro-2`), Go `log/slog` logs, SMTP relay logs, and (if enabled) Cloudflare R2 / target static CDN edge logs; verified retention window, IP redaction/anonymization behavior, and exact alignment with Google Play Data Safety & Apple App Privacy declarations.
- `[ ]` **Surface 2 — Transitive Crash, Analytics & Third-Party SDK Tree:** Audited full transitive dependency graphs (`pubspec.lock`, Android `./gradlew :app:dependencies`, iOS `Podfile.lock`/SwiftPM, `Cargo.lock`, `package-lock.json`), verified zero hidden ad/tracking/analytics/crash SDKs, checked Google Play SDK Index status, verified Apple's conditional `PrivacyInfo.xcprivacy` and binary SDK signature requirements (Required Reason APIs, Apple's commonly used third-party SDK list, or declared tracking/data collection), and reconciled Xcode **Generate Privacy Report** against App Store Connect Privacy Nutrition Labels.
- `[ ]` **Surface 3 — Download, Catalog & Typo-Report HTTP Headers & Payloads:** Captured release-build network traffic across `GET /api/v1/catalog`, `GET /api/v1/catalog/manifest`, `GET /books/{objectKey}`, `GET /api/v1/search`, and any enabled typo-report/feedback endpoint; confirmed TLS 1.2+/1.3 encryption in transit (`MKB-85`), zero persistent device IDs, and zero unexpected Guest Mode telemetry.
- `[ ]` **Surface 4 — Optional Sync & Account Metadata (`MKB-88` / `P2-6`):** Confirmed Guest Mode operates 100% account-free with zero account/sync traffic; confirmed PG16 plaintext cloud sync remains disabled until `P2-6` client-side E2EE verification; verified that if optional accounts (Email OTP / `user_id` / `devices`) are enabled in the shipped build, every unencrypted account/auth field is accurately disclosed and off-DB HMAC tombstones (`TB-3`) are documented in the Privacy Policy.

### 8.2 Store Policy & Account Deletion Sign-Off
- `[ ]` **Public Privacy Policy URL:** Active, public, non-geofenced, non-editable HTML Privacy Policy URL (no PDF) published and linked in Play Console, App Store Connect, and inside the app UI.
- `[ ]` **Account Deletion Parity (When Optional Accounts Are Enabled):** Verified both in-app permanent account deletion (Guideline `5.1.1(v)` & Play User Data Policy) and external web deletion URL registered in Play Console Data Safety (functional without re-downloading the app), with no deceptive deactivation-only fallback.

### 8.3 Rights Attribution & 72-Hour Takedown Readiness Sign-Off
- `[ ]` **Public Copyright Attribution & Contact Channel:** Verified work/edition attribution in catalog/book screens and confirmed live rights-holder contact channel and public takedown notice page.
- `[ ]` **72-Hour Takedown Runbook Drill:** Verified end-to-end operational readiness for intake (`T+0h`), acknowledgement (`<= 24h`), temporary suspension (`RESTRICTED`, `policy_version + 1`, `is_hidden = 1`, manifest re-sign, public search removal, and `micro-1`/CDN/R2 purge within `<= 72h`), HTTP probe verification (`404`/`403`/`410`/`451` + catalog/manifest/search/Web absence), all five UTC purge/verification timestamps (`manifest_resigned_at_utc`, `micro1_removed_at_utc`, `mirror_deleted_at_utc`, `cdn_purge_requested_at_utc`, `public_block_verified_at_utc`), emergency edge-block fallback (Caddy / Cloudflare WAF URL-deny rule if purge lags or fails), distinction from final legal determination (`REVOKED` / reinstatement), external WORM audit export, user-annotation preservation, and honest offline-copy non-deletion boundary (`docs/03_deployment_and_ops_runbook.md` §8.5).

---

## 9. Account-Free Local SAF Backup/Restore & Local Data Reset QA Gate (`MKB-90`)

> **Pre-Release Verification (`docs/12_local_backup_restore_and_data_reset.md`, `F-120A`, `F-120B`):** Must pass on physical Android (`API 24+` and `API 33+`) and Desktop builds in **Airplane Mode / Guest Mode** before `v1.0` release.

- `[ ]` **Zero Storage Permissions & Android SAF Safety:** Verified zero `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, or `MANAGE_EXTERNAL_STORAGE` prompts on launch or during backup/restore; verified `ACTION_CREATE_DOCUMENT` creates unique timestamped backups (never silently overwriting existing files; honoring OS/provider suffixing on collision), checks `FLAG_SUPPORTS_WRITE` immediately before any optional existing-document write without promising atomic SAF replacement, handles provider write failures / missing `FLAG_SUPPORTS_DELETE` or `FLAG_SUPPORTS_RENAME` / cancellation cleanly, and uses read-only `ACTION_OPEN_DOCUMENT` (`openInputStream`) for restore.
- `[ ]` **Three Backup Format Contracts:** Verified `.json` (envelope, `backup_schema_version`, `table_counts`, `sha256_payload`, all 10 `004_user_data.sql` tables), `.md` (human-readable export + explicit rejection on full relational restore), and `.db` (self-contained single-file SQLite snapshot with `PRAGMA integrity_check; = ok` and zero `-wal`/`-shm` dependency) plus explicit unencrypted-export warning shown before write.
- `[ ]` **Staged Validation, Corrupt / Unsupported Rejection & Atomic Local Rollback:** Verified complete backup is staged via read-only `openInputStream` and validated before touching live `user_data_*.db`; verified fail-closed rejection of truncated, checksum-mismatched, FK-broken, `.md`, and newer unsupported `schema_version` files; verified injected mid-swap fault cleans partial `-wal`/`-shm` sidecars, rolls back cleanly from `user_data_*.db.pre_restore.bak`, and passes `PRAGMA quick_check;`.
- `[ ]` **JSON Merge Conflict Preservation:** Verified JSON Merge Mode skips identical rows idempotently and preserves conflicting `notes` / `research_workspaces` edits via `conflict_of_id` without silent overwrite.
- `[ ]` **4-Category Local Data Reset Isolation & Non-Deletion Boundary:** Verified each of the 4 controls (User-Created Data, Downloaded Books, Search Indexes & Caches, App Preferences) clears strictly its scoped target, passes post-reset verification, aborts cleanly on cancel, and leaves previously exported SAF backup files (and any remote cloud copies) completely untouched.

---

## 10. Private On-Device Document Import & Public-Catalog Isolation Firewall QA Gate (`MKB-91`)

> **Pre-Release Verification (`docs/13_private_on_device_document_import_and_isolation_firewall.md`, `F-128`, `ACT-32` — Currently Unverified / Not Implemented):** Zero-upload, zero-sync, and zero-public-indexing are mandatory requirements that remain **Unverified** until application implementation (`private_imports/`, `private_imports.db` / `005_private_imports.sql`) passes every evidence gate below on physical Android (`API 24+` and `API 33+`) and Desktop builds. **Per-format gate:** `PDF` and `TXT` may ship once implemented and verified below; **`EPUB` remains `Blocked / Not Available`** unless a candidate parser passes all 6 dependency-gate criteria.

- `[ ]` **Evidence 1 — Network Instrumentation (Zero-Upload Gate):** Archived packet/proxy capture (`mitmproxy` / Wireshark / Android Network Profiler) + Airplane Mode runs across import → open → read → in-document search → annotate → delete for `PDF` and `TXT` *(plus `EPUB` only if parser gate passes)*, including external-URL / PDF `/URI` active-content fixtures, proving **`0` outbound bytes** and zero DNS/TLS requests.
- `[ ]` **Evidence 2 — Database Inspection:** Before/after SQLite row counts and `priv_%` scans on `catalog.db`, `device/local_downloads.db`, and `users/user_data_*.db` proving **`0` private rows or `priv_*` IDs** enter any public/sync database and all private metadata/annotations reside solely in `private_imports/private_imports.db`.
- `[ ]` **Evidence 3 — Tantivy Isolation:** Canary-token test proving unique strings inside imported private documents return **`0` hits** in global public search (`تلاش`) and cause zero mutations to the public catalog Tantivy index directory.
- `[ ]` **Evidence 4 — Sync-Outbox Inspection:** Direct inspection of `users/user_data_*.db` (`sync_outbox`, `user_library_items`, `guest_migration_journal`) and captured sync push payloads proving **`0` sync records** reference private documents or private annotations.
- `[ ]` **Evidence 5 — Diagnostic-Log Inspection:** Automated scan of Android `logcat`, Desktop stdout/stderr/Tauri logs, and simulated error/crash logs across valid and failing imports proving **`0` occurrences** of private filenames, paths/URIs, extracted titles/authors, `sha256` hashes, or text/note content (generic error codes only).
- `[ ]` **Minimal Permissions & Atomic Staging:** Verified zero `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, or `MANAGE_EXTERNAL_STORAGE` prompts on launch or during import (`ACTION_OPEN_DOCUMENT` read-only `openInputStream` on Android); verified mid-import cancellation and forced-crash startup sweep leave zero orphaned files in `private_imports/staging/`.
- `[ ]` **Untrusted Input & Resource-Exhaustion Hardening:** Verified fail-closed rejection with plain-Urdu errors on spoofed magic-byte files, truncated/corrupt PDFs, oversized files, and *(if EPUB parser gate passes)* DRM-locked, ZIP-bomb, `../` path-traversal, and `<script>`/external-URL EPUB fixtures; verified `100 MB` PDF renders smoothly within `MKB-89` RAM-aware DPI caps (`150`/`300` DPI) without OOM on `3–4 GB RAM` `Tier A1` hardware.
- `[ ]` **UX Distinction & MKB-90 Reset/Backup Reconciliation:** Verified `ذاتی دستاویز — صرف اس آلے پر` badge is shown and `AMD-02` badges, Cloud Shelf, and public Deep Links are hidden; verified `MKB-90` SAF backups (`ACT-24A`) and Reset Controls 1, 2, and 4 leave `private_imports/` untouched, Reset Control 3 clears only `private_imports/cache/` and `private_imports/staging/`, and per-document deletion + dedicated Private Imports Reset clean up completely without touching public `books/` or `user_data_*.db`.
- `[ ]` **EPUB Parser & Dependency Gate (`Blocked / Not Available` Until Passed):** Verified all 6 acceptance criteria in `docs/13` §2.2 and recorded in `docs/PACKAGE_MATRIX_AND_LICENSE_AUDIT.md`: (1) permissive license + complete transitive dependency audit, (2) zero GPL/AGPL dependencies, (3) zero unapproved telemetry, (4) active security maintenance & CVE/vulnerability review, (5) memory/ZIP-bomb/resource-exhaustion protections, and (6) `< 30 MB` provisional `arm64-v8a` `bundletool` budget compliance. If no candidate passes, EPUB remains deferred and omitted from UI/MIME filters.

---

## 11. Explicit User-Controlled Urdu Naskh Performance Toggle QA Gate (`MKB-96`)

> **Pre-Release Verification (`ADR-001` §2, `docs/06` §5.1, `docs/07` `ACT-09`, `docs/11` §1–§2 — Specification-Only, Not Yet Implemented or Verified):** The opt-in Urdu Naskh performance toggle proposing `Amiri` remains **Proposed / Unverified** until application implementation passes every verification check below across **Android (`API 24–28` and `API 33+`)**, **Desktop (`Tauri 2`)**, and **Web (`Next.js 15`)**.

- `[ ]` **Mandatory Default & Zero Silent Fallback:** Cold-start and fresh-profile launches on low-RAM Android (`API 24–28`, `3–4 GB RAM`), modern Android (`API 33+`), Desktop, and Web render Urdu prose (`lang="ur"`) strictly in **`Mehr Nastaliq Web`** with the Naskh toggle `OFF` by default; verified zero silent or heuristic switching under memory pressure or low-API detection.
- `[ ]` **`Amiri` Urdu Glyph & `ZWNJ` Shaping Verification (Android, Desktop & Web):** Render a dedicated Urdu typography fixture in `Amiri` with the `ACT-09` toggle enabled and visually + programmatically verify zero tofu/missing glyphs, zero broken medial/final joins, and accurate diacritic/baseline shaping for every required Urdu character (`ٹ، ڈ، ڑ، ں، ے، ہ، ھ، ک، گ`), `ZWNJ` (`U+200C`) compounds (e.g., `خوب‌صورت`, `می‌شود`, `کم‌ازکم`), mixed Urdu/Arabic passages, and **200% scaling using platform-specific test methods — Android OS font scaling (`§7.2`), Desktop text scaling, and Web browser zoom / text scaling** (zero clipped ligatures or overlapping controls).
- `[ ]` **Reader-Scope Isolation & Persistence:** Enabling/disabling the `ACT-09` toggle persists across restarts (M/D local prefs; W `localStorage`), applies strictly to `lang="ur"` book prose, preserves Arabic prose (`Amiri`), and never leaks onto UI chrome (`Noto Sans Arabic` sans-serif UI font). Plain-language Urdu labels contain zero font-file or API jargon.
- `[ ]` **Fallback Decision & Binary-Size Budget Gate (`Noto Naskh Arabic`):** If `Amiri` fails Urdu glyph or `ZWNJ` shaping verification on any target platform, `Noto Naskh Arabic` (strictly distinct from bundled sans-serif `Noto Sans Arabic` UI font) may be evaluated as an unbundled fallback candidate only after measuring its exact `arm64-v8a` `bundletool` download/install delta against the `< 30 MB` provisional budget (`§6.4.5`) and passing the same Urdu glyph/`ZWNJ` shaping fixture above.
