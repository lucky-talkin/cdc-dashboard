#!/usr/bin/env bash
# Seed random customer rows into Postgres every few seconds.
# Changes flow: Postgres -> Debezium -> Kafka -> Spark -> ClickHouse.
#
# Each tick emits a mix of INSERT (mostly), UPDATE and occasional DELETE,
# so all CDC operations (c/u/d) are exercised.
#
# Usage:
#   ./scripts/seed_customers.sh                 # default: every 3s
#   INTERVAL=5 COUNT=1000 ./scripts/seed_customers.sh
#   ./scripts/seed_customers.sh --verify        # seed, then show ClickHouse rows
#
# Env overrides: POSTGRES_CONTAINER, POSTGRES_DB, POSTGRES_USER,
#                CLICKHOUSE_CONTAINER, INTERVAL, P_CHANGE, D_CHANGE
set -euo pipefail

PG_CONTAINER="${POSTGRES_CONTAINER:-cdc-postgres}"
PG_DB="${POSTGRES_DB:-inventory}"
PG_USER="${POSTGRES_USER:-cdc}"
CH_CONTAINER="${CLICKHOUSE_CONTAINER:-cdc-clickhouse}"
CH_DB="${CLICKHOUSE_DB:-cdc}"
CH_USER="${CLICKHOUSE_USER:-default}"
CH_PASSWORD="${CLICKHOUSE_PASSWORD:-clickhouse}"

INTERVAL="${INTERVAL:-3}"        # seconds between ticks
P_CHANGE="${P_CHANGE:-0.35}"     # chance of an UPDATE/DELETE event per tick
VERIFY=0
[[ "${1:-}" == "--verify" ]] && VERIFY=1

psql() { docker exec -i "$PG_CONTAINER" psql -U "$PG_USER" -d "$PG_DB" -v ON_ERROR_STOP=1 -q "$@"; }

chq() { docker exec -i "$CH_CONTAINER" clickhouse-client --user "$CH_USER" --password "$CH_PASSWORD" --database "$CH_DB" --query "$1"; }

echo "Seeding table public.customers in ${PG_CONTAINER} every ${INTERVAL}s (Ctrl-C to stop)"

tick=0
while true; do
  tick=$((tick + 1))
  stamp="$(date +%s)$((RANDOM % 1000))"
  domains=("gmail.com" "yahoo.com" "outlook.com" "acme.io" "example.org")
  domain="${domains[$((RANDOM % ${#domains[@]}))]}"
  first_names=("Ada" "Grace" "Katherine" "Alan" "Margaret" "Linus" "Tim" "Barbara" "Dennis" "Radia")
  last_names=("Lovelace" "Hopper" "Johnson" "Turing" "Hamilton" "Torvalds" "Berners-Lee" "Liskov" "Ritchie" "Perlman")
  first="${first_names[$((RANDOM % ${#first_names[@]}))]}"
  last="${last_names[$((RANDOM % ${#last_names[@]}))]}"
  name="${first} ${last} ${stamp}"
  email="user.${stamp}@${domain}"

  r=$(awk -v a="$P_CHANGE" -v r="$RANDOM" 'BEGIN { srand(r); print (rand() < a) ? 1 : 0 }')

  if [[ "$r" == "1" ]]; then
    # Update or delete a random existing row; fall back to insert if table is empty.
    if [[ $((RANDOM % 10)) -lt 2 ]]; then
      sql="DELETE FROM customers WHERE id = (SELECT id FROM customers ORDER BY random() LIMIT 1) RETURNING 1"
      kind="DELETE"
    else
      sql="UPDATE customers SET name = '${name}' WHERE id = (SELECT id FROM customers ORDER BY random() LIMIT 1) RETURNING 1"
      kind="UPDATE"
    fi
  else
    kind="INSERT"
    sql="INSERT INTO customers (name, email) VALUES ('${name}', '${email}') ON CONFLICT (email) DO NOTHING RETURNING 1"
  fi

  rows=$(psql -tAc "WITH w AS (${sql}) SELECT count(*) FROM w;")
  pg_total=$(psql -tAc "SELECT count(*) FROM customers;")
  echo "tick ${tick}: ${kind} (pg rows: ${pg_total})"

  if [[ "$VERIFY" == "1" && $((tick % 10)) -eq 0 ]]; then
    echo "  ClickHouse customers_spark:        $(chq "SELECT count() FROM customers_spark")"
    echo "  ClickHouse customer_cdc_events_spark: $(chq "SELECT count() FROM customer_cdc_events_spark")"
  fi

  sleep "$INTERVAL"
done