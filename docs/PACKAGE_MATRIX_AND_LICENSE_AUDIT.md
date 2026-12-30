# Package Matrix, License, Privacy & Bundle-Size Audit (`com.maktabatulkabeer.app`)

**Status:** Finalized & Locked for Phase 4 UI/UX Implementation (Phase 3 Finalization Complete; Reconciled 2026-12-30 via `MKB-88`, `MKB-87`, `MKB-85` & `MKB-86`)  
**License:** Private & Proprietary (Permissive third-party dependencies only; zero GPL/AGPL; SIL OFL 1.1 fonts only)

---

## 1. Complete Cross-Platform Package Matrix (with Section 10 Columns)

| Platform / Layer | Package / Crate / Module | Version | License | Privacy / Telemetry | External CDN | Transitive Deps | Bundle-Size Impact |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Mobile (Flutter)** | `flutter_riverpod` | `^2.6.x` | MIT | Zero telemetry | None | `riverpod`, `state_notifier` | ~120 KB Dart |
| **Mobile (Flutter)** | `sqlite3` / `drift` | `^2.x` | MIT | Local-only (`WAL`/`immutable=1`) | None | `sqlite3_flutter_libs` | ~1.2 MB native/ABI |
| **Mobile (Flutter)** | `pdfrx` (PDFium) | `^1.x` | MIT + BSD-3 / Apache-2.0 | Zero telemetry | None | `pdfium` native | ~4.5 MB native/ABI |
| **Mobile (Flutter)** | `flutter_rust_bridge` | `2.13.0` | MIT | Zero telemetry | None | `ffi`, `meta` | ~80 KB Dart |
| **All Platforms (Fonts)** | `Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, `Inter` | Latest | **SIL OFL 1.1** | Offline local / self-hosted | **None** (zero external CDNs) | None | All 4 fonts **direct-bundled** (~2.2 MB total; **zero** `Noto Nastaliq Urdu`, **zero** `Jameel Noori Nastaleeq`) |
| **Desktop (Tauri 2)** | `tauri` + `tauri-plugin-shell` / `fs` | `2.x` | MIT / Apache-2.0 | Zero telemetry | None | `wry`, `tao` (OS WebView) | ~6–9 MB binary |
| **Desktop & Web UI** | `dockview-react` | `^2.x` | MIT | Zero telemetry | None | Minimal DOM layout | ~45 KB gzipped |
| **Desktop & Web PDF** | `pdfjs-dist` | `^4.x` | Apache-2.0 | Zero telemetry | None (self-hosted worker) | None | ~520 KB gzipped (lazy chunk) |
| **Desktop & Web Tables** | `@tanstack/react-table` | `^8.x` | MIT | Zero telemetry | None | Headless core | ~18 KB gzipped |
| **Desktop & Web Editor** | `@tiptap/react` (`Tiptap`) | `^2.x` | MIT | Zero telemetry | None | `prosemirror-*` | ~85 KB gzipped (lazy chunk) |
| **Desktop & Web State** | `@tanstack/react-query` (`TanStack Query`) | `^5.x` | MIT | Zero telemetry | None | None | ~16 KB gzipped |
| **Desktop & Web Validation** | `zod` | `^3.x` | MIT | Zero telemetry | None | None | ~14 KB gzipped |
| **Desktop & Web Icons** | `lucide-react` | `^0.4x` | ISC | Zero telemetry | None | Tree-shaken SVG | ~8–15 KB gzipped |
| **Desktop & Web i18n** | `@formatjs/intl` (ICU MessageFormat) | `^3.x` | MIT | Zero telemetry | None | `@formatjs/icu-messageformat-parser` | ~45 KB gzipped |
| **Web (Next.js)** | `next` (`Next.js`), `react`, `tailwindcss` | `15.x` / `19.x` / `4.x` | MIT | Zero analytics/cookies by default | None | Standard Next.js SSR | SSR server + ~180 KB client JS |
| **Rust Search Core** | `tantivy` (`crates/tantivy-index`) | `0.22` | MIT | Local `MmapDirectory` | None | `tantivy-*`, `memmap2`, `lz4_flex` | ~2.8 MB native/ABI |
| **Rust Crypto / JCS** | `ed25519-dalek`, `serde_json_canonicalizer`, `sha2` | `2.1` / `0.3` / `0.10` | MIT / Apache-2.0 | Offline crypto; mandatory bundled Ed25519 for Android API 24–32 (JCA Ed25519 is API 33+ only) | None | `curve25519-dalek`, `digest` | ~350 KB native |
| **Rust Ingest CLI** | `rusqlite` (`bundled`), `zstd`, `clap` | `0.32` / `0.13` / `4.5` | MIT | Offline publisher workstation only | None | `libsqlite3-sys`, `zstd-sys` | Publisher CLI only (not in client) |
| **Go Backend API** | `pgx/v5`, `google/uuid`, `net/http` | Go `1.22+` / `5.7.1` | MIT / Apache-2.0 / BSD | Zero third-party SaaS telemetry | None | `pgpassfile`, `pgservicefile` | ~14 MB static binary |

> **Bundle-Size Qualification (`MKB-87`):** All per-package `Bundle-Size Impact` figures in Section 1 are pre-measurement architectural estimates (**`Proposed Engineering Target — Not Yet Benchmarked`**) until verified via `bundletool` and release-build size audits in Section 3 and `docs/10_release_readiness_and_device_qa.md` §6.4.5.
>
> **Privacy / Telemetry Qualification (`MKB-86`):** `Zero telemetry` and `Local-only` entries in Section 1 document Maktaba's intended direct-package selection only and **do not** authorize pre-promising `"No data collected"` store labels. Prior to any `O-07` Google Play or Apple App Store submission, the built release binary, full transitive dependency tree, conditional Apple `PrivacyInfo.xcprivacy` / binary SDK signature checks (required for Required Reason APIs, Apple's commonly used third-party SDK list, or declared tracking/data collection) + Xcode **Generate Privacy Report**, Google Play SDK Index checks, and active hosting/CDN logging stack MUST pass the 4-surface audit in `docs/03_deployment_and_ops_runbook.md` §8.2–§8.3 and `docs/10_release_readiness_and_device_qa.md` §8.

---

## 2. Explicit Prohibitions & Section 10 Guardrails
- **Font Licensing Lock (SIL OFL 1.1 Only):**
  - Urdu UI/Reading (Mandatory Default): **`Mehr Nastaliq Web`** (SIL OFL 1.1, **direct-bundled**; zero silent fallback)
  - Urdu Naskh Performance Toggle (Explicit User-Controlled Opt-In): **`Amiri`** (SIL OFL 1.1) *(proposed, subject to `MKB-96` Urdu glyph & `ZWNJ` shaping verification; unbundled `Noto Naskh Arabic` is the fallback candidate if verification fails, with binary-size impact evaluated against the `< 30 MB` provisional budget)*
  - Arabic Book Reading: **`Amiri`** (SIL OFL 1.1)
  - Arabic UI: **`Noto Sans Arabic`** (SIL OFL 1.1 — distinct sans-serif UI font; do not conflate with `Noto Naskh Arabic`)
  - English UI/Reading: **`Inter`** (SIL OFL 1.1)
  - **Zero** `Noto Nastaliq Urdu` and **zero** `Jameel Noori Nastaleeq` / unverified freeware fonts.
- **Zero External Font/JS CDNs:** All fonts, PDF.js workers, and assets are bundled locally or served from the active first-party artifact host (current `micro-1`, optional Cloudflare R2, or target static CDN) with SHA-256 + Ed25519 verification.
- **Zero AGPL / GPL:** `MuPDF` (AGPL) is strictly excluded; **PDFium** (Mobile) and **`pdfjs-dist`** (Apache-2.0, Web/Desktop fallback) are used.
- **Zero JVM Mobile Bloat & Zero SQLite FTS5:** `PdfBox-Android`, `Apache Tika`, `BouncyCastle` PQC, and SQLite `FTS5` are strictly prohibited (`ADR-001` Tantivy-only supersedes `v5.0.1` `SQLITE_ENABLE_FTS5`).
- **Bundled Ed25519 Cross-API Lock (`MKB-85`):** Android platform JCA Ed25519 is API 33+ only; Android API 24–32 (and unified API 24–35 verification) MUST use bundled `crates/crypto-jcs` (`ed25519-dalek` via `flutter_rust_bridge`) without introducing JVM crypto libraries (`BouncyCastle` PQC remains prohibited). See `docs/05_ci_cd_and_release_signing.md` §2.2.
- **No Pre-Promised `"No data collected"` Store Labels & Conditional Privacy Manifest / Transitive SDK Gate (`MKB-86`):** Store Data Safety (Google Play) and App Privacy Nutrition Labels (Apple App Store) MUST NOT be pre-promised prior to evidence-based verification of the built release binary, full transitive dependency tree (`pubspec.lock`, Gradle `:app:dependencies`, CocoaPods/SwiftPM, `Cargo.lock`, `package-lock.json`), Google Play SDK Index, active CDN/hosting request logs, and Apple's **conditional** `PrivacyInfo.xcprivacy` + binary SDK signature requirements (mandatory when accessing Required Reason APIs on iOS/iPadOS/tvOS/visionOS/watchOS, integrating any SDK on Apple's commonly used third-party SDK list, or declaring tracking/collected data; cross-checked via Xcode **Generate Privacy Report** — see `docs/03_deployment_and_ops_runbook.md` §8.2–§8.3 & `docs/10_release_readiness_and_device_qa.md` §8).
- **Base Mobile ABI Target (Provisional — `MKB-88` / `MKB-87`):** **`< 30 MB` per `arm64-v8a` release ABI split** via `bundletool` *(provisional target, not a final commitment — `Proposed Engineering Target — Not Yet Benchmarked`, reconciling earlier `< 25 MB` estimate with `v5.0.1` `< 30 MB`; measurement protocol in §3 below and `docs/10_release_readiness_and_device_qa.md` §6.4.5)*.
---

## 3. Per-ABI Binary-Size & Bundle-Budget Measurement Protocol (`MKB-87`)

All binary-size budgets below are **`Proposed Engineering Target — Not Yet Benchmarked`** until measured from signed release artifacts on the canonical hardware/OS tiers defined in `docs/10_release_readiness_and_device_qa.md` §6.1:

| Platform / Artifact | Target Budget | Reconciliation & Measurement Method |
| :--- | :--- | :--- |
| **Android `arm64-v8a` Base Split** | **`< 30 MB` (Provisional)** — `Proposed Engineering Target — Not Yet Benchmarked` | Reconciles earlier `< 25 MB` estimate with `v5.0.1` `< 30 MB` (provisional, not a final commitment). Measured via `flutter build appbundle --release` → `bundletool build-apks` → `bundletool get-size total --dimensions=ABI` (report both **download** and **on-device install** size). |
| **Android `armeabi-v7a` / `x86_64` Splits** | Logged per release — `Proposed Engineering Target — Not Yet Benchmarked` | Extracted from the same `.aab` via `bundletool get-size total --dimensions=ABI` with itemized component deltas (Flutter engine, Rust FRB/Tantivy `.so`, `pdfrx`/PDFium `.so`, `sqlite3`, 4 SIL OFL 1.1 fonts). |
| **Desktop (`apps/desktop`, Tauri 2)** | Logged per release — `Proposed Engineering Target — Not Yet Benchmarked` | Release installer size (`cargo build --release` + prod Vite) logged per OS (`Windows`, `macOS`, `Linux`). |
| **Web (`apps/web`, Next.js 15)** | Logged per release — `Proposed Engineering Target — Not Yet Benchmarked` | Production `next build` first-load gzipped client JS and lazy-loaded `pdfjs-dist` / TipTap chunk sizes. |

- **Font-Fallback Size Gate (`MKB-96`):** `Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, and `Inter` are already direct-bundled (~2.2 MB estimated). If `Amiri` fails Urdu glyph/`ZWNJ` shaping verification in `MKB-96` and `Noto Naskh Arabic` is added for the explicit user-controlled Urdu Naskh toggle, its compressed and uncompressed delta MUST be measured via `bundletool` against the `< 30 MB` provisional `arm64-v8a` budget before merging.
