#!/usr/bin/env bash
# The Cube summary tables (cdc.customer_analytics / cdc.customer_daily_activity)
# are REFRESHABLE materialized views that ClickHouse rebuilds automatically
# every 60 seconds — no manual refresh needed. This script just reports
# refresh health and forces an immediate refresh if you don't want to wait.
set -euo pipefail

CH_CONTAINER="${CLICKHOUSE_CONTAINER:-cdc-clickhouse}"
CH_DB="${CLICKHOUSE_DB:-cdc}"
CH_USER="${CLICKHOUSE_USER:-default}"
CH_PASSWORD="${CLICKHOUSE_PASSWORD:-clickhouse}"

chq() { docker exec -i "$CH_CONTAINER" clickhouse-client --user "$CH_USER" --password "$CH_PASSWORD" --database "$CH_DB" --query "$1"; }

if [[ "${1:-}" == "--force" ]]; then
  echo "Forcing immediate refresh..."
  chq "SYSTEM REFRESH VIEW ${CH_DB}.customer_analytics_refresh"
  chq "SYSTEM REFRESH VIEW ${CH_DB}.customer_daily_activity_refresh"
fi

echo "analytics rows: $(chq "SELECT count() FROM ${CH_DB}.customer_analytics")"
echo "daily rows:     $(chq "SELECT count() FROM ${CH_DB}.customer_daily_activity")"
echo "refresh status:"
chq "SELECT view, status, last_refresh_result, last_success_time, next_refresh_time FROM system.view_refreshes WHERE database = '${CH_DB}'" --format=PrettyCompact