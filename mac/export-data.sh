#!/bin/bash
# Packs the Mac preview's database and uploaded files into ~/Desktop/snpnca-data.tar.gz,
# to load on the online server with deploy/restore.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
BREW_PREFIX="$( (brew --prefix || ls -d /opt/homebrew /usr/local 2>/dev/null) 2>/dev/null | head -1)"
export PATH="$BREW_PREFIX/opt/postgresql@16/bin:$PATH"
set -a; . ./.env; set +a
pg_ctl -D .localdev/pgdata status >/dev/null 2>&1 || pg_ctl -D .localdev/pgdata -l .localdev/postgres.log -o "-p 5433 -c listen_addresses=127.0.0.1 -c unix_socket_directories=/tmp" -w start
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
pg_dump "$DATABASE_URL" -Fc --no-owner > "$TMP/db.dump"
mkdir -p private_media && COPYFILE_DISABLE=1 tar -C private_media -czf "$TMP/media.tar.gz" .
COPYFILE_DISABLE=1 tar -C "$TMP" -czf ~/Desktop/snpnca-data.tar.gz db.dump media.tar.gz
echo "Saved ~/Desktop/snpnca-data.tar.gz"
