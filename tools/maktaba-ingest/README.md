# Offline Corpus Ingest CLI (`tools/maktaba-ingest`)

Offline Rust CLI that converts authorized, unencrypted source exports into deterministic `book.db` SQLite artifacts, compresses them with Zstandard (`.db.zst`), linearizes PDFs, signs RFC 8785 JCS + Ed25519 catalog manifests, and builds Tantivy search indexes.

## Rules

- Run offline with zero Cloudflare R2 credentials on the ingestion workstation.
- Never modify read-only source archives or attempt to bypass legacy encryption.
- Enforce `AMD-02` fail-closed print verification (`is_print_verified: true` only when full edition, publisher, and `source_hash` provenance checks pass).

## Quick Commands

Run from the repository root:

```bash
# Synthetic vertical slice (outputs under services/api/data/)
cargo run --release -p maktaba-ingest -- vertical-slice

# Unit tests
cargo test -p maktaba-ingest
```

## Authoritative References

- Full ingestion runbook: [`../../docs/02_corpus_ingestion_runbook.md`](../../docs/02_corpus_ingestion_runbook.md)
- Architecture Decision Record (Rev 1.3): [`../../docs/ADR-001_v1.3_unified.md`](../../docs/ADR-001_v1.3_unified.md)
