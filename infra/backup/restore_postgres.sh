#!/usr/bin/env bash
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "Usage: $0 <backup.sql.gz>" >&2
  exit 1
fi

BACKUP_FILE="$1"
gunzip -c "$BACKUP_FILE" | docker compose -f infra/docker-compose.yml exec -T postgres \
  psql -U "${POSTGRES_USER:-netra}" -d "${POSTGRES_DB:-netra}"

echo "Restore completed from ${BACKUP_FILE}"
