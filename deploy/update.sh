#!/bin/bash
# Gets the latest code from GitHub and restarts the site. Your data and .env are kept.
set -euo pipefail
cd "$(dirname "$0")/.."
bash deploy/backup.sh
git pull --ff-only
docker compose up -d --build
docker image prune -f >/dev/null
echo "Updated."
