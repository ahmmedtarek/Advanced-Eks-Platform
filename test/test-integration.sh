#!/usr/bin/env bash

set -euo pipefail

BASE_URL="${BASE_URL:-http://localhost:8080}"
ITEM_NAME="compose-integration-$$"
TMP_DIR="$(mktemp -d)"
POST_RESPONSE="${TMP_DIR}/post-response.json"
ITEMS_RESPONSE="${TMP_DIR}/items-response.json"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

pass() {
  printf 'PASS: %s\n' "$1"
}

printf 'Running integration tests against %s\n' "$BASE_URL"

# 1. Frontend serves its homepage.
curl -fsS "${BASE_URL}/" -o /dev/null
pass 'Frontend homepage responds successfully'

# 2. Nginx health endpoint.
curl -fsS "${BASE_URL}/healthz" -o /dev/null
pass 'Frontend /healthz responds successfully'

# 3. Backend health through the frontend proxy.
curl -fsS "${BASE_URL}/api/health" -o /dev/null
pass 'Backend /health responds successfully through Nginx'

# 4. Backend readiness also verifies PostgreSQL connectivity.
curl -fsS "${BASE_URL}/api/ready" -o /dev/null
pass 'Backend /ready confirms database connectivity'

# 5. Insert a uniquely named item and verify the expected HTTP status.
HTTP_STATUS="$(curl -sS \
  -o "$POST_RESPONSE" \
  -w '%{http_code}' \
  -X POST \
  -H 'Content-Type: application/json' \
  -d "{\"name\":\"${ITEM_NAME}\"}" \
  "${BASE_URL}/api/items")"

if [[ "$HTTP_STATUS" != "201" ]]; then
  printf 'FAIL: POST /api/items returned HTTP %s; expected 201. Response: ' "$HTTP_STATUS" >&2
  cat "$POST_RESPONSE" >&2
  printf '\n' >&2
  exit 1
fi
pass 'POST /api/items created the test item (HTTP 201)'

# 6. Read items back and verify the inserted item is present.
curl -fsS "${BASE_URL}/api/items" -o "$ITEMS_RESPONSE"

if ! grep -Fq "$ITEM_NAME" "$ITEMS_RESPONSE"; then
  printf 'FAIL: inserted item was not found in GET /api/items. Response: ' >&2
  cat "$ITEMS_RESPONSE" >&2
  printf '\n' >&2
  exit 1
fi
pass 'GET /api/items returned the newly inserted item'

printf '\nAll integration tests passed.\n'