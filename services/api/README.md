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

- OpenAPI 3.1 contract (25 paths): [`../../docs/openapi.yaml`](../../docs/openapi.yaml)
- API operational overview: [`../../docs/01_api_contract.md`](../../docs/01_api_contract.md)
- Deployment, SMTP, backups & legacy PG upgrade bridge: [`../../docs/03_deployment_and_ops_runbook.md`](../../docs/03_deployment_and_ops_runbook.md)
- Canonical PostgreSQL 16 DDL: [`../../schemas/postgres/001_initial.sql`](../../schemas/postgres/001_initial.sql)
