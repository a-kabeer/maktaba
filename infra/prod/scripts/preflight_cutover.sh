#!/usr/bin/env bash
# Production Cutover Preflight & Live Smoke Validator (`O-03`, `O-04`, `O-05`, `O-06`)
# Usage:
#   ./infra/prod/scripts/preflight_cutover.sh check-env infra/prod/.env.prod
#   ./infra/prod/scripts/preflight_cutover.sh check-data /srv/maktaba/data
#   ./infra/prod/scripts/preflight_cutover.sh smoke https://api.yourdomain.tld [https://cdn.yourdomain.tld/books/.../book.db.zst]

set -euo pipefail

MODE="${1:-}"

if [[ -z "$MODE" ]]; then
  echo "Usage: $0 {check-env <env-file>|check-data <local-books-dir>|smoke <api-base-url> [r2-sample-artifact-url]}" >&2
  exit 1
fi

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

case "$MODE" in
  check-env)
    ENV_FILE="${2:?path to .env.prod is required}"
    [[ -f "$ENV_FILE" ]] || fail "Env file not found: $ENV_FILE"

    # Reject placeholder templates before starting containers.
    if grep -Eq 'REPLACE_WITH_|REPLACE_ACCOUNT_ID|REPLACE_SMTP_|age1replacewithyourpublickey|example\.org' "$ENV_FILE"; then
      fail "$ENV_FILE still contains template placeholders or example.org domains"
    fi

    # Load env safely in subshell-checked scope.
    set -a
    # shellcheck disable=SC1090
    source "$ENV_FILE"
    set +a

    [[ "${APP_ENV:-}" == "production" ]] || fail "APP_ENV must be 'production' (got '${APP_ENV:-}')"
    [[ -n "${API_DOMAIN:-}" ]] || fail "API_DOMAIN is required"
    [[ -n "${CORS_ALLOWED_ORIGINS:-}" ]] || fail "CORS_ALLOWED_ORIGINS is required"
    if [[ ",${CORS_ALLOWED_ORIGINS}," == *",*,"* || "${CORS_ALLOWED_ORIGINS}" == "*" ]]; then
      fail "CORS_ALLOWED_ORIGINS must list exact production origins (wildcard '*' is forbidden)"
    fi

    for var in \
      POSTGRES_PASSWORD \
      SERVER_OTP_PEPPER \
      JWT_KEY_ID \
      JWT_ED25519_PRIVATE_KEY_B64 \
      BACKUP_TOMBSTONE_PEPPER \
      REFRESH_TOMBSTONE_PEPPER \
      BACKUP_AGE_PUBLIC_KEY; do
      val="${!var:-}"
      [[ -n "$val" ]] || fail "Required secret $var is empty"
    done

    for pepper in SERVER_OTP_PEPPER BACKUP_TOMBSTONE_PEPPER REFRESH_TOMBSTONE_PEPPER; do
      val="${!pepper:-}"
      (( ${#val} >= 32 )) || fail "$pepper must be at least 32 characters (64 hex chars recommended)"
    done

    if [[ "${BACKUP_AGE_PUBLIC_KEY:-}" != age1* ]]; then
      fail "BACKUP_AGE_PUBLIC_KEY must start with 'age1'"
    fi

    echo "OK: production env preflight passed for ${API_DOMAIN}"
    ;;

  check-data)
    DATA_DIR="${2:?path to LOCAL_BOOKS_DIR is required (e.g. /srv/maktaba/data)}"
    [[ -d "$DATA_DIR" ]] || fail "Data directory not found: $DATA_DIR"

    for rel in \
      "catalog/catalog.db" \
      "catalog/catalog.db.zst" \
      "manifests/catalog-v1.json" \
      "manifests/catalog-v1.sig"; do
      [[ -s "${DATA_DIR}/${rel}" ]] || fail "Required provisioned artifact missing or empty: ${DATA_DIR}/${rel}"
    done

    if command -v sqlite3 >/dev/null 2>&1; then
      QC="$(sqlite3 "${DATA_DIR}/catalog/catalog.db" "PRAGMA quick_check;")"
      [[ "$QC" == "ok" ]] || fail "catalog.db PRAGMA quick_check failed: $QC"
      FK="$(sqlite3 "${DATA_DIR}/catalog/catalog.db" "PRAGMA foreign_keys = ON; PRAGMA foreign_key_check;")"
      [[ -z "$FK" ]] || fail "catalog.db PRAGMA foreign_key_check failed: $FK"
    fi

    echo "OK: runtime data directory verified (${DATA_DIR}/catalog/catalog.db + signed manifest present)"
    ;;

  smoke)
    API_BASE="${2:?API base URL is required (e.g. https://api.yourdomain.tld)}"
    API_BASE="${API_BASE%/}"
    R2_SAMPLE_URL="${3:-}"

    command -v curl >/dev/null 2>&1 || fail "curl is required for smoke checks"

    # 1. Health check
    HEALTH_BODY="$(curl -fsS --max-time 10 "${API_BASE}/health")"
    echo "$HEALTH_BODY" | grep -q '"status":"ok"' || fail "/health did not return status=ok: $HEALTH_BODY"
    echo "$HEALTH_BODY" | grep -q '"database":"connected"' || fail "/health did not return database=connected: $HEALTH_BODY"
    echo "OK: GET /health -> ok (database connected)"

    # 2. Signed manifest endpoint
    MANIFEST_BODY="$(curl -fsS --max-time 10 "${API_BASE}/api/v1/catalog/manifest")"
    echo "$MANIFEST_BODY" | grep -q '"manifest"' || fail "/api/v1/catalog/manifest missing manifest field"
    echo "$MANIFEST_BODY" | grep -q '"signature"' || fail "/api/v1/catalog/manifest missing signature field"
    echo "OK: GET /api/v1/catalog/manifest -> signed envelope returned"

    # 3. Online Tantivy search endpoint (verifies bundled maktaba-search + index)
    SEARCH_BODY="$(curl -fsS --max-time 10 --get --data-urlencode "q=علم" --data-urlencode "mode=exact" --data-urlencode "limit=5" "${API_BASE}/api/v1/search")"
    echo "$SEARCH_BODY" | grep -q '"hits"' || fail "/api/v1/search response missing hits field: $SEARCH_BODY"
    echo "OK: GET /api/v1/search -> Tantivy search responsive"

    # 4. Optional Cloudflare R2 Range + strong ETag verification (`O-04`)
    if [[ -n "$R2_SAMPLE_URL" ]]; then
      HEADERS="$(curl -sSI -H 'Range: bytes=0-63' --max-time 10 "$R2_SAMPLE_URL")"
      echo "$HEADERS" | head -n 1 | grep -Eq ' 206 ' || fail "R2 artifact did not return HTTP 206 Partial Content for Range request"
      echo "$HEADERS" | grep -iq '^etag:' || fail "R2 artifact response missing ETag header"
      echo "$HEADERS" | grep -iq 'immutable' || fail "R2 artifact Cache-Control missing immutable directive"
      echo "OK: R2 artifact verified (HTTP 206 + ETag + immutable Cache-Control)"
    fi

    echo "ALL PRODUCTION CUTOVER SMOKE CHECKS PASSED."
    ;;

  *)
    fail "Unknown mode: $MODE (expected check-env, check-data, or smoke)"
    ;;
esac
