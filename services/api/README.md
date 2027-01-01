# Maktabatul Kabeer — Go API (`services/api`)

Go `net/http` backend API (`:8082`) backed by PostgreSQL 16 LTS (`:5433 -> 5432`), Rust Tantivy (`maktaba-search`), and read-only `sqlite3` CLI access to immutable versioned book artifacts.

## Local Setup

```bash
cp .env.example .env   # configure POSTGRES_PASSWORD, TANTIVY_SEARCH_BIN, TANTIVY_INDEX_DIR
docker compose up -d   # starts PostgreSQL 16 LTS on host port 5433
go run ./cmd/api       # starts API on http://localhost:8082
```

## Verification

```bash
go vet ./... && go test -count=1 ./...
```

## Authoritative References

- OpenAPI 3.1 contract (26 paths): [`../../docs/openapi.yaml`](../../docs/openapi.yaml)
- API operational overview: [`../../docs/01_api_contract.md`](../../docs/01_api_contract.md)
- Deployment, SMTP, backups & legacy PG upgrade bridge: [`../../docs/03_deployment_and_ops_runbook.md`](../../docs/03_deployment_and_ops_runbook.md)
- Canonical PostgreSQL 16 DDL: [`../../schemas/postgres/001_initial.sql`](../../schemas/postgres/001_initial.sql)

## Catalog Metadata & Deployment Notes (`MKB-101`)

- `GET /api/v1/catalog/books` enriches `manifests/catalog-v1.json` entries from `LOCAL_BOOKS_DIR/catalog/catalog.db` in a single read-only SQLite batch query after verifying the manifest `catalog_db` descriptor (`catalog/catalog.db.zst`) and raw `catalog/catalog.db` SHA-256 digest.
- **Re-ingestion prerequisite for existing volumes:** Data volumes provisioned before `MKB-102` do not contain `catalog/catalog.db` or a matching `catalog_db.sha256_raw` manifest entry. The endpoint stays backward-compatible (returning `null` for `author_name`/`category_name`), but existing volumes must be re-ingested with post-`MKB-102` `maktaba-ingest` and validated with `./infra/prod/scripts/preflight_cutover.sh check-data <LOCAL_BOOKS_DIR>` before catalog author/category metadata becomes available.
- **AMD-02 fail-closed boundary:** Until `services/api` has an independent server-side Ed25519 manifest trust bundle and `tools/maktaba-ingest` populates verifiable `PARITY_AUDIT_LOG` rows in `evidence_artifacts`, `GET /api/v1/catalog/books` keeps `is_print_verified: false` and fails closed to `print_parity_status: "NOT_VERIFIED"`.
