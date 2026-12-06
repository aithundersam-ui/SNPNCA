#!/bin/bash
# Replaces the server's database and uploaded files with a saved copy.
#   bash deploy/restore.sh /root/snpnca-data.tar.gz          (file made by mac/export-data.sh)
#   bash deploy/restore.sh DB.dump MEDIA.tar.gz              (files made by deploy/backup.sh)
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
if [ $# = 1 ]; then
  tar -xzf "$1" -C "$TMP"; DB="$TMP/db.dump"; MEDIA="$TMP/media.tar.gz"
elif [ $# = 2 ]; then DB="$1"; MEDIA="$2"
else echo "Usage: see the top of this file."; exit 1; fi
read -r -p "This REPLACES all data on this server. Type yes to continue: " ok </dev/tty
[ "$ok" = yes ] || exit 1
bash deploy/backup.sh   # safety copy of what is there now
docker compose stop web worker
docker compose exec -T db dropdb -U snpnca --if-exists snpnca
docker compose exec -T db createdb -U snpnca snpnca
docker compose exec -T db pg_restore -U snpnca -d snpnca --no-owner --no-privileges < "$DB"
docker compose run --rm -T --no-deps --entrypoint sh web -c 'rm -rf /data/media/* && tar -C /data/media -xzf -' < "$MEDIA"
docker compose up -d
echo "Restored. Accounts, passwords and content are now the same as in the copy."
