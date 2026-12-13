#!/usr/bin/env bash
set -euo pipefail

# Manual reproducible deploy script for Ubuntu Server / Oracle Cloud Always Free VM.
REPO_DIR="${REPO_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
cd "$REPO_DIR"

if [ ! -f ".env" ]; then
  echo "ERROR: .env not found in $REPO_DIR. Copy .env.example and set production secrets first." >&2
  exit 1
fi

git pull --ff-only origin 2_backend
docker compose -f infra/docker-compose.yml build api
docker compose -f infra/docker-compose.yml up -d postgres valkey api caddy

echo "Waiting for API readiness..."
sleep 5
./infra/scripts/healthcheck.sh "http://127.0.0.1"
