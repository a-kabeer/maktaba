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

### 2.1 Transport Security Policy (Android API 24+ & iOS)
- **TLS Floor & Preference:** All production API and artifact traffic MUST enforce **TLS 1.2 minimum**, with **TLS 1.3 preferred** wherever the OS/runtime supports it (Android API 29+, modern Desktop, and modern Web browsers). TLS 1.0, TLS 1.1, and weak/export cipher suites are prohibited at the reverse proxy/CDN and client transport layers.
- **No Cleartext Traffic:** Production Android builds MUST set `android:usesCleartextTraffic="false"` in `AndroidManifest.xml` and enforce `<base-config cleartextTrafficPermitted="false">` via `network_security_config.xml` (localhost cleartext allowed only in debug builds). Production iOS builds MUST enforce App Transport Security (`NSAllowsArbitraryLoads = false`).
- **Split-API Verification Requirement:** Because Android API 24–28 negotiates TLS 1.2 by default while Android API 29+ enables TLS 1.3 by default, release QA (`docs/10_release_readiness_and_device_qa.md` §1) MUST verify TLS handshakes and cleartext rejection separately on an **API 24–28** device/profile and an **API 29+/33+/35** device/profile. No transport security guarantee is claimed until verified against live production endpoints.

### 2.2 Bundled Ed25519 Verification (Android API 24–32 Compatibility)
- **Platform Limitation:** Android platform JCA Ed25519 (`Signature.getInstance("Ed25519")`) is available only on **Android API 33+**. Relying on platform JCA would fail on Android API 24–32 (`minSdk = 24`).
- **Mandatory Bundled Verifier:** All Android builds (API 24–32 and API 33+ alike, for a single deterministic verification path) MUST verify manifest signatures using the vetted bundled Rust verifier (`crates/crypto-jcs` backed by `ed25519-dalek` + `serde_json_canonicalizer` + `sha2`, invoked via `flutter_rust_bridge`) — never platform JCA Ed25519 and never `BouncyCastle` PQC.
- **Cross-API Test Matrix:** Release verification MUST confirm identical RFC 8785 JCS canonicalization and Ed25519 signature acceptance/rejection across **Android API 24, 29, 33, and 35** (plus Desktop and Web builds) using the same test vectors (valid signature, tampered payload, wrong `key_id`, revoked `key_id`, expired envelope, lower `manifest_version` rollback, repeated `manifest_version` with identical `payload_sha256` idempotent accept, repeated `manifest_version` with differing `payload_sha256` equivocation reject, and canonical-vs-legacy alias mismatch reject for `object_key`/`url`, hash pairs, and `bytes`/`size_bytes`).

### 2.3 Key IDs (`key_id` / `kid`), Revocation & Fail-Closed Signature Behavior
- **Embedded Trust Bundle:** Client releases embed an immutable trust bundle mapping trusted `key_id` values (e.g., `prod-2026-01`, referred to as `kid` in signing workflows) to 32-byte Ed25519 public keys. Private signing keys remain strictly offline in an air-gapped vault and are never deployed to the API server.
- **Key Rollover Overlap Window:** Before retiring an active signing key, publish a client release whose trust bundle contains **both** the outgoing and incoming `key_id` public keys. Switch manifest signing to the new `key_id` only after overlap coverage is active; retire the old key in a subsequent release or revoke it immediately via `revoked_key_ids` if compromised.
- **Revoked Keys (`revoked_key_ids`):** `SignatureEnvelope.revoked_key_ids` (and any locally pinned emergency revocation list) enumerates `key_id` values that MUST be rejected. A manifest signed by any `key_id` present in `revoked_key_ids` MUST fail verification even if the cryptographic signature over the bytes is mathematically valid.
- **Fail-Closed Rejection Matrix:** Clients MUST reject a manifest atomically and retain the last known-good verified local manifest whenever **any** of the following checks fails:
  1. Missing, empty, or malformed `signature` envelope or `signature_b64`.
  2. `algorithm != "Ed25519"`.
  3. Unknown `key_id` (not in embedded trust bundle) or `key_id` listed in `revoked_key_ids` / local revocation list.
  4. `payload_sha256` does not match `SHA-256(JCS(manifest))` (RFC 8785 canonical JSON).
  5. Bundled Ed25519 signature verification returns invalid over the canonical payload/envelope signing input.
  6. Envelope timestamp invalid (`expires_at_unix <= published_at_unix` or current verified wall-clock time `> expires_at_unix`).
  7. Anti-rollback or equivocation failure: `signature.manifest_version != manifest.manifest_version`, `manifest_version < min_version`, `manifest_version < last_accepted_manifest_version`, or a **repeated `manifest_version` (`manifest_version == last_accepted_manifest_version`) whose `payload_sha256` differs from `last_accepted_payload_sha256`**. A repeated `manifest_version` is accepted as an idempotent refresh **only** when `payload_sha256 == last_accepted_payload_sha256` and all signature/key/expiry checks pass.
  8. Canonical-vs-legacy alias conflict: when both a canonical `catalog-v1` field and its legacy OpenAPI alias are present on the same artifact (`DbArtifact`: `object_key` vs. `url`, `zst_sha256` vs. `sha256_zst`, `db_sha256` vs. `sha256_raw`; `PdfArtifact`: `object_key` vs. `url`, `pdf_sha256` vs. `sha256_raw`, `bytes` vs. `size_bytes`), their values MUST match (exact lowercase-hex equality for SHA-256 hashes, exact integer equality for byte sizes, and exact canonical object-key equivalence for `object_key` vs. `url` after stripping the configured artifact base URL/leading `/`); any mismatch MUST reject the manifest fail-closed.
- **User-Facing Error Isolation:** On any verification failure, block artifact downloads referencing the rejected manifest, keep the existing verified local catalog intact, log structured diagnostics locally, and display a plain-Urdu error to the user without exposing cryptographic jargon (`Ed25519`, `SHA-256`, `JCS`).
