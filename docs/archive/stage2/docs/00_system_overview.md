# `docs/00_system_overview.md` — System Overview, Threat Model & Tech Stack (Rev 1.3)

**Product Name:** Maktabatul Kabeer  
**Package ID / Bundle Identifier:** `com.maktabatulkabeer.app` (permanent, production-locked)  
**Domain Placeholder:** `maktabatulkabeer.example.org`  
**License:** Private & Proprietary  
**Architecture Baseline:** `ADR-001` Rev 1.3 (Rev 1.1 Hardening + Stage 1.5 `AMD-01`–`AMD-07` + Rev 1.3 Overrides)

---

## 1. Executive System Overview

**Maktabatul Kabeer** is an offline-first, cross-platform Islamic scholarly digital library unifying classical Arabic turath and South Asian Urdu / Dars-e-Nizami corpora (~50 GB target scale) across:
- **Mobile (`Android` / `iOS`):** Flutter 3.x + Riverpod + SQLite + PDFium + Rust Tantivy (`flutter_rust_bridge` v2)
- **Desktop (`Windows` / `macOS` / `Linux`):** Tauri 2 + React + SQLite + PDFium + native Rust Tantivy
- **Web (`Public SEO & Online Reader`):** Next.js + React + Rust Tantivy HTTP service (`axum`)
- **Backend & Sync:** Go 1.22+ (`net/http` + `pgx/v5`) + PostgreSQL 18.7 + Caddy (reverse proxy)
- **Shared Artifact Distribution:** Cloudflare R2 (immutable `.db.zst`, linearized `.pdf`, thumbnails, on-demand Nastaliq font packs, RFC 8785 + Ed25519 signed manifests)

### Core Structural Boundaries
1. **Shared Immutable Book Distribution (R2):** All books, companion PDFs, covers, and font packs are stored once globally. **User-specific copies of book files are never uploaded to the cloud.**
2. **Local Device Storage (SQLite + Local Tantivy + Filesystem):** Downloaded `book.db`, `book.pdf`, `catalog.db`, `local_downloads.db`, and Tantivy index segments live on the user's device. **Local book files are never deleted on sign-out or account switch.**
3. **Cloud Account & Personal Sync (Go + PostgreSQL 18.7):** Lightweight accounts, personal annotations (`bookmarks`, `notes`, `highlights`, `reading_progress`, `research_workspaces`, `workspace_items`), `search_scopes`, `reading_sessions`, `ignored_books`, explicit Cloud Shelf (`user_library_items`), and opt-in `device_download_history`.

---

## 2. Locked Technology Stack & Rev 1.3 Overrides

| Layer | Locked Choice | Rev 1.3 Hard Constraints |
| :--- | :--- | :--- |
| **Mobile Client** | Flutter 3.x + Riverpod + PDFium + `flutter_rust_bridge` v2 | Zero JVM `PdfBox`/`Apache Tika`/`BouncyCastle` bloat; RAM-capped PDFium DPI; on-demand Nastaliq font packs; WakeLock downloads. |
| **Desktop Client** | Tauri 2 + React + PDFium + native Rust | Multi-tab + split-pane (`v1.1`) workspace; native DOM RTL/Nastaliq selection; zero local Node.js runtime. |
| **Web Client** | Next.js + React + Tailwind | SSR/SEO public pages; universal deep-link landing (`/b/{book_id}/v/{vol}/p/{page}`); online search via Rust Tantivy HTTP. |
| **Search Engine** | **Rust Tantivy EXCLUSIVELY** (`islamic-text-norm` crate) | **SQLite FTS5 is strictly prohibited** for production search/dictionary indexing. Must pass Gate E (`<10 ms` p95 on mobile & desktop). |
| **Backend API** | Go 1.22+ (`net/http` `ServeMux` + `pgx/v5` + `sqlc`) | Stateless API; row-locked `user_sync_state` revision counter; server-side OAuth JWT & HMAC OTP verification. |
| **Cloud Database** | PostgreSQL 18.7 (ARM64 Docker) | Provisional Oracle A1 (`2 OCPU, 12 GB RAM, 200 GB disk`) assumptions gated by Phase 2 & 6 benchmarks. |
| **Distribution** | Cloudflare R2 + Zstandard (`.db.zst`) + RFC 8785 JCS + Ed25519 | Dual SHA-256 verification; anti-rollback `manifest_version`; zero client-side R2 credentials. |

---

## 3. High-Level Architecture Diagram

```mermaid
flowchart TB
  subgraph Clients["Client Applications (Offline-First, com.maktabatulkabeer.app)"]
    M["Mobile (Flutter + PDFium + Rust Tantivy FRB v2)"]
    D["Desktop (Tauri 2 + React + PDFium + Native Tantivy)"]
    W["Web (Next.js + React)"]
  end

  subgraph Server["Backend Envelope (Caddy + Go + PostgreSQL 18.7 + Rust Tantivy HTTP)"]
    C["Caddy (TLS 1.3, HTTP/2 & HTTP/3, Rate Limits)"]
    API["Go API (Auth, Per-User Revision Sync, Signed R2 URLs)"]
    PG["PostgreSQL 18.7"]
    SRCH["Rust Tantivy HTTP Service (mmap)"]
  end

  subgraph R2["Cloudflare R2 (Zero Per-User Book Uploads)"]
    DIST["Immutable .db.zst, .pdf, covers, font packs, JCS/Ed25519 manifests"]
    BKP["Isolated Backup Bucket (Encrypted pg_dump + deleted_user_ids)"]
  end

  M & D & W --> C
  C --> API
  C --> SRCH
  API --> PG
  PG -.-> BKP
  M & D & W -.-> DIST
```

---

## 4. Threat Model & Trust Boundaries

| Threat Vector | Mitigation Contract |
| :--- | :--- |
| **Account A → Account B Data Leakage** | Physical per-account SQLite files (`user_data_{user_id}.db`), mandatory singleton `db_identity` check on every DB open, `SessionContext` teardown before switch. |
| **Supply-Chain / Manifest Tampering or Rollback** | RFC 8785 (JCS) canonicalization + Ed25519 signature (`kid` trust bundle + `revoked_key_ids`) + `expires_at` freshness + monotonic `highest_verified_manifest_version` anti-rollback. |
| **Concurrent Sync Gaps / Duplicate Mutations** | Per-user `SELECT ... FOR UPDATE` on `user_sync_state`; `PRIMARY KEY (user_id, revision)` + `UNIQUE (user_id, change_id)` on `sync_changes`. |
| **OTP Brute-Force / Race Conditions** | Keyed `HMAC-SHA256(SERVER_OTP_PEPPER, ...)` storage; atomic `UPDATE ... WHERE consumed_at IS NULL RETURNING`; 5 attempts max, 60s resend cooldown. |
| **OAuth Token Confusion / Account Takeover** | Server-side JWKS validation (`RS256` only, `iss`, `aud`, `exp`, `nonce`); `(provider, sub)` identity; auto-link only when `email_verified = true` on both sides; no embedded WebViews. |
| **Deleted Account Resurrection on DR Restore** | 24h live purge SLA + 30-day rolling backup disclosure + non-PII `HMAC-SHA256` `deleted_user_ids` ledger scrubbed on every DR restore. |
| **Unverified Print Citation (`موافق للمطبوع`)** | Strict UI/schema guardrail (`AMD-02`): `is_print_verified` badge and print-verified citation claims are **never** rendered without valid cryptographic/editorial provenance metadata. |
| **Client-Side Legacy RC4 / Remote SQL Risks** | Legacy RC4 CryptoAPI encryption and remote SQL execution are completely eliminated from clients; all distributed `book.db` files are open immutable SQLite verified by SHA-256 + Ed25519. |

---

## 5. Non-Negotiable Architectural Invariants
1. **Guest-First & Offline-First:** Full reading, local Tantivy search, and local annotations work without login or network.
2. **Tantivy Exclusivity (Rev 1.3):** All full-text and dictionary headword searches use Rust Tantivy (`<10 ms` p95 target); SQLite FTS5 is prohibited.
3. **Immutable Scholarly Text:** `passages.body_display` and `content_json` are never destructively normalized; search normalization is derived with Unicode scalar offset mapping.
4. **Strict Separation of Shelf, Download History & Local Files:** Creating a bookmark/note never mutates Cloud Shelf (`user_library_items`).
5. **E2EE Notes Excluded in Phase 1:** Clearly documented scope boundary.
