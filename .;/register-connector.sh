#!/usr/bin/env bash
# Register the Debezium Postgres connector and wait until it is RUNNING.
set -euo pipefail

CONNECT_URL="${CONNECT_URL:-http://localhost:8083}"
CONNECTOR_NAME="${CONNECTOR_NAME:-inventory-connector}"
CONNECTOR_FILE="${CONNECTOR_FILE:-debezium/connector.json}"
TIMEOUT="${TIMEOUT:-120}"

if [[ ! -f "$CONNECTOR_FILE" ]]; then
  echo "Connector config not found: $CONNECTOR_FILE" >&2
  exit 1
fi

# POST is idempotent by name: a 409/500 "already exists" is fine, real errors are not.
status_code=$(curl --silent --output /dev/null --write-out '%{http_code}' \
  -X POST "$CONNECT_URL/connectors" \
  -H 'Content-Type: application/json' \
  --data "@$CONNECTOR_FILE" || true)

case "$status_code" in
  200|201|409) echo "Connector POST accepted (HTTP $status_code)." ;;
  *)
    echo "Connector registration failed (HTTP $status_code). Is Kafka Connect up?" >&2
    exit 1
    ;;
esac

# The connector needs a moment to appear; poll status instead of a single GET.
echo "Waiting for connector '$CONNECTOR_NAME' to reach RUNNING..."
deadline=$((SECONDS + TIMEOUT))
while true; do
  body=$(curl --silent "$CONNECT_URL/connectors/$CONNECTOR_NAME/status" 2>/dev/null || true)
  if printf '%s' "$body" | grep -q '"connector":{"state":"RUNNING"'; then
    echo "Connector is RUNNING."
    exit 0
  fi
  if (( SECONDS >= deadline )); then
    echo "Connector not RUNNING after ${TIMEOUT}s." >&2
    printf '%s\n' "$body" >&2
    exit 1
  fi
  sleep 3
done