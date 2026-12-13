#!/usr/bin/env bash
set -euo pipefail

BACKUP_DIR="${BACKUP_DIR:-/var/backups/netra-siaga}"
mkdir -p "$BACKUP_DIR"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT_FILE="${BACKUP_DIR}/netra_${STAMP}.sql.gz"

docker compose -f infra/docker-compose.yml exec -T postgres \
  pg_dump -U "${POSTGRES_USER:-netra}" -d "${POSTGRES_DB:-netra}" | gzip > "$OUT_FILE"

chmod 600 "$OUT_FILE"
echo "Backup written to ${OUT_FILE}"
