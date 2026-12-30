# Maktabatul Kabeer — Release-Readiness & Physical Device QA Sign-Off (`Blocker 3`)

Last updated: 2026-12-30 *(Reconciled via `MKB-88`)* | Package ID: `com.maktabatulkabeer.app` | SSOT: `docs/ADR-001_v1.3_unified.md`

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
| 6 | Gate E 5 GB benchmark & ABI budget | Measure disk headroom (`RequiredFreeDiskBytes(S, K)`), Tantivy latency (`< 10 ms` / `< 300 ms` — **`Proposed Engineering Target — Not Yet Benchmarked`**), and `arm64-v8a` base split (`< 30 MB` **provisional target**) per `MKB-87` (`N >= 100` measured runs for `p50`/`p95`, CPU/SoC + thermal state logged, fresh-process tests separated from genuine OS cold-cache tests) | `[ ]` |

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
- `[ ]` Verify key rollover (`kid` overlap window) and revocation list (`--revoked-key-id`) fail-closed behavior before `O-07` store submission.
