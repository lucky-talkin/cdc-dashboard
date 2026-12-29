#!/usr/bin/env bash
# One-shot startup: env file, Docker stack, health checks, connector,
# and optionally the Spark consumer.
#
# Usage:
#   scripts/startup.sh              # core stack + Debezium connector
#   scripts/startup.sh --with-spark # also start the Spark CDC consumer
set -euo pipefail

cd "$(dirname "$0")/.."

WITH_SPARK=0
[[ "${1:-}" == "--with-spark" ]] && WITH_SPARK=1

# 1. Environment file
if [[ ! -f .env ]]; then
  cp .env.example .env
  echo "Created .env from .env.example (local demo credentials only)."
fi

# 2. Bring up the stack
docker compose up -d

# 3. Wait for core services to be healthy
wait_healthy() {
  local service=$1 timeout=${2:-180} waited=0
  echo -n "Waiting for $service to be healthy..."
  while true; do
    state=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$(docker compose ps -q "$service")" 2>/dev/null || echo missing)
    if [[ "$state" == "healthy" || "$state" == "none" ]]; then
      echo " ${state}."
      return 0
    fi
    if (( waited >= timeout )); then
      echo " TIMEOUT after ${timeout}s." >&2
      docker compose logs --tail 30 "$service" >&2
      return 1
    fi
    sleep 3; waited=$((waited + 3))
    echo -n "."
  done
}

wait_healthy postgres
wait_healthy kafka
wait_healthy clickhouse
wait_healthy connect

# 4. Register the Debezium connector (idempotent; polls until RUNNING)
bash scripts/register-connector.sh

# 5. Optional Spark consumer
if (( WITH_SPARK )); then
  docker compose --profile spark up -d spark
  echo "Spark consumer starting (profile 'spark')."
fi

cat <<'EOF'

Stack is up. Next steps:
  - Seed data:            docker compose exec postgres psql -U cdc -d inventory
  - Smoke test:           scripts/smoke-test.sh
  - Debezium status:      curl -s localhost:8083/connectors/inventory-connector/status
  - ClickHouse console:   docker compose exec clickhouse clickhouse-client --password
  - Stop everything:      docker compose down
EOF