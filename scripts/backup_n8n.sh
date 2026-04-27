#!/usr/bin/env bash
# Nightly Postgres dump of the n8n database to /var/backups, then upload
# to S3-compatible storage via rclone. Runs from cron at 02:30.

set -euo pipefail

STAMP=$(date -u +%Y%m%dT%H%M%SZ)
DEST="/var/backups/n8n-$STAMP.sql.gz"

cd "$HOME/aiops-vps-kit/compose"
docker compose exec -T postgres \
  pg_dump -U n8n -d n8n --no-owner --no-privileges \
  | gzip -9 > "$DEST"

echo "[$STAMP] dump written: $DEST ($(du -h "$DEST" | cut -f1))"

if command -v rclone >/dev/null 2>&1 && [ -n "${BACKUP_REMOTE:-}" ]; then
  rclone copy "$DEST" "$BACKUP_REMOTE/$(hostname)/" --quiet
  echo "[$STAMP] uploaded to $BACKUP_REMOTE/$(hostname)/"
fi

# Retain 14 days locally
find /var/backups -name 'n8n-*.sql.gz' -mtime +14 -delete
