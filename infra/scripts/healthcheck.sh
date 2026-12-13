#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${1:-https://localhost}"
echo "Checking liveness: ${BASE_URL}/health/live"
curl -fsS "${BASE_URL}/health/live"
echo ""
echo "Checking readiness: ${BASE_URL}/health/ready"
curl -fsS "${BASE_URL}/health/ready"
echo ""
