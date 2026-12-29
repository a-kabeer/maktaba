#!/usr/bin/env bash
# Automated Encrypted PostgreSQL 16 Backup & DR Scrubber Verification (`O-05`)
# Requires: docker, age, sha256sum (optional: awscli configured for Cloudflare R2)
#
# Usage:
#   ./infra/prod/scripts/backup_and_scrub.sh backup
#   ./infra/prod/scripts/backup_and_scrub.sh verify-restore <encrypted-backup.sql.age> <age-identity-file> <tombstone-hmac-list.txt>

set -euo pipefail

MODE="${1:-}"
PG_CONTAINER="${PG_CONTAINER:-maktabatul_kabeer_pg16_prod}"
PG_USER="${POSTGRES_USER:-maktaba}"
PG_DB="${POSTGRES_DB:-maktaba}"
BACKUP_DIR="${BACKUP_DIR:-/srv/maktaba/backups}"

if [[ -z "$MODE" ]]; then
  echo "Usage: $0 {backup|verify-restore <file.sql.age> <age-key> <hmac-ledger.txt>}" >&2
  exit 1
fi

case "$MODE" in
  backup)
    : "${BACKUP_AGE_PUBLIC_KEY:?BACKUP_AGE_PUBLIC_KEY must be set}"
    mkdir -p "$BACKUP_DIR"
    STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
    OUT_FILE="${BACKUP_DIR}/maktaba_pg16_${STAMP}.sql.age"
    SHA_FILE="${OUT_FILE}.sha256"

    docker exec "$PG_CONTAINER" pg_dump --encoding=UTF8 --no-owner --no-acl -U "$PG_USER" -d "$PG_DB" \
      | age -r "$BACKUP_AGE_PUBLIC_KEY" -o "$OUT_FILE"

    if [[ ! -s "$OUT_FILE" ]]; then
      echo "ERROR: encrypted backup file is empty: $OUT_FILE" >&2
      rm -f "$OUT_FILE"
      exit 1
    fi

    sha256sum "$OUT_FILE" > "$SHA_FILE"
    echo "OK: created encrypted backup $OUT_FILE"

    if [[ -n "${BACKUP_R2_BUCKET:-}" && -n "${R2_ENDPOINT:-}" ]] && command -v aws >/dev/null 2>&1; then
      aws s3 cp "$OUT_FILE" "s3://${BACKUP_R2_BUCKET}/postgres/$(basename "$OUT_FILE")" --endpoint-url "$R2_ENDPOINT"
      aws s3 cp "$SHA_FILE" "s3://${BACKUP_R2_BUCKET}/postgres/$(basename "$SHA_FILE")" --endpoint-url "$R2_ENDPOINT"
      echo "OK: uploaded backup to R2 bucket ${BACKUP_R2_BUCKET}"
    fi
    ;;

  verify-restore)
    ENC_FILE="${2:?encrypted backup path required}"
    AGE_KEY="${3:?age identity key path required}"
    TOMBSTONE_LEDGER="${4:?off-db HMAC tombstone ledger path required}"
    : "${BACKUP_TOMBSTONE_PEPPER:?BACKUP_TOMBSTONE_PEPPER must be set}"

    DR_CONTAINER="maktaba_pg16_dr_verify_$$"
    cleanup() {
      docker rm -f "$DR_CONTAINER" >/dev/null 2>&1 || true
    }
    trap cleanup EXIT

    docker run -d --name "$DR_CONTAINER" \
      -e POSTGRES_USER=dr_verify \
      -e POSTGRES_PASSWORD=dr_verify_pass \
      -e POSTGRES_DB=dr_verify \
      postgres:16-alpine >/dev/null

    for _ in $(seq 1 30); do
      if docker exec "$DR_CONTAINER" pg_isready -U dr_verify -d dr_verify >/dev/null 2>&1; then
        break
      fi
      sleep 1
    done

    age -d -i "$AGE_KEY" "$ENC_FILE" \
      | docker exec -i "$DR_CONTAINER" psql -v ON_ERROR_STOP=1 -U dr_verify -d dr_verify >/dev/null

    # Scrub any user whose HMAC-SHA256(BACKUP_TOMBSTONE_PEPPER, "deleted_user:" || user_id)
    # appears in the off-DB ledger (supports both NDJSON tombstones.ndjson and raw hex lines).
    SCRUBBED=0
    if [[ -s "$TOMBSTONE_LEDGER" ]]; then
      while IFS= read -r raw_line; do
        [[ -z "$raw_line" ]] && continue
        if [[ "$raw_line" == \{* ]]; then
          hmac_hex="$(printf '%s' "$raw_line" | sed -n 's/.*"user_hmac":"\([0-9a-fA-F]*\)".*/\1/p')"
        else
          hmac_hex="$raw_line"
        fi
        [[ -z "$hmac_hex" ]] && continue
        docker exec -i "$DR_CONTAINER" psql -v ON_ERROR_STOP=1 -U dr_verify -d dr_verify \
          -v pepper="$BACKUP_TOMBSTONE_PEPPER" -v target_hmac="$hmac_hex" >/dev/null <<'SQL'
DELETE FROM users
WHERE encode(hmac('deleted_user:' || id::text, :'pepper', 'sha256'), 'hex') = :'target_hmac';
SQL
        SCRUBBED=$((SCRUBBED + 1))
      done < "$TOMBSTONE_LEDGER"
    fi

    TABLE_COUNT="$(docker exec "$DR_CONTAINER" psql -tAc "SELECT count(*) FROM information_schema.tables WHERE table_schema='public'" -U dr_verify -d dr_verify)"
    echo "OK: DR restore verified (${TABLE_COUNT} public tables; ${SCRUBBED} off-DB deletion tombstones scrubbed)"
    ;;

  *)
    echo "Unknown mode: $MODE" >&2
    exit 1
    ;;
esac
