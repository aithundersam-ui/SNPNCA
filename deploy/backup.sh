#!/bin/bash
# Saves the database and the uploaded files to /root/snpnca-backups, keeping the last 14 days.
set -euo pipefail
cd "$(dirname "$0")/.."
DEST=/root/snpnca-backups
STAMP=$(date +%Y-%m-%d_%H%M)
mkdir -p "$DEST" && chmod 700 "$DEST"
docker compose exec -T db pg_dump -U snpnca -Fc snpnca > "$DEST/db_$STAMP.dump"
docker compose exec -T web tar -C /data/media -czf - . > "$DEST/media_$STAMP.tar.gz"
find "$DEST" -type f -mtime +14 -delete
echo "$(date) backup ok: $DEST/*_$STAMP.*"
