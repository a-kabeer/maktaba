# Shared Rust Workspace (`crates/`)

Shared Rust crates powering search, cryptographic signing, and Flutter FFI across Maktabatul Kabeer.

## Crates

- `tantivy-index/` — Exclusive full-text passage search (`text_exact` default, `text_broad` opt-in) and dictionary lookup (`maktaba-search` binary). Zero SQLite FTS5.
- `crypto-jcs/` — RFC 8785 JSON Canonicalization Scheme (JCS) and Ed25519 manifest signing/verification.
- `native_bridge/` — `flutter_rust_bridge` v2.13.0 bindings exposing the shared Rust core to `apps/mobile`.

## Verification

Run from the repository root:

```bash
cargo test --workspace
cargo build --release -p tantivy-index --bin maktaba-search
```

## Authoritative References

- Architecture Decision Record (Rev 1.3): [`../docs/ADR-001_v1.3_unified.md`](../docs/ADR-001_v1.3_unified.md)
- Corpus ingestion & Tantivy index build: [`../docs/02_corpus_ingestion_runbook.md`](../docs/02_corpus_ingestion_runbook.md)
- Master documentation index: [`../docs/README.md`](../docs/README.md)
