#!/usr/bin/env bash
# Starts the full CDC dashboard stack: docker services + Cube.js + React app.
set -euo pipefail
cd "$(dirname "$0")"

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$1"; }

# 1. Docker services (Postgres, Kafka, ClickHouse, ...)
if command -v docker >/dev/null 2>&1; then
  log "Starting docker services"
  docker compose up -d
else
  echo "docker not found - skipping containers" >&2
fi

# 2. Cube.js runs as the "cdc-cube" docker compose service (port 4000),
#    so we do NOT start a local cube process here (it would fight for the port).

# Make sure CUBEJS_API_SECRET matches the token the dashboard uses
CUBE_SECRET="${CUBEJS_API_SECRET:-dev-secret-change-me}"
if grep -q '^REACT_APP_CUBEJS_TOKEN=' dashboard/.env 2>/dev/null; then
  sed -i '' "s|^REACT_APP_CUBEJS_TOKEN=.*|REACT_APP_CUBEJS_TOKEN=${CUBE_SECRET}|" dashboard/.env
else
  echo "REACT_APP_CUBEJS_TOKEN=${CUBE_SECRET}" >> dashboard/.env
fi

# 3. React dashboard (port 3000)
log "Installing dashboard deps (if needed)"
if [ ! -d dashboard/node_modules ]; then
  (cd dashboard && npm install)
fi

log "Starting dashboard on http://localhost:3000"
(cd dashboard && npm start) &
DASH_PID=$!

cleanup() {
  log "Stopping"
  kill "$DASH_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

log "Dashboard: http://localhost:3000  |  Cube.js: http://localhost:4000"
wait "$DASH_PID"
