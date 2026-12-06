#!/bin/bash
# One-time setup of the SNPNCA site on a fresh Ubuntu 24.04 server. Run as root:
#   git clone https://github.com/aithundersam-ui/snpnca.git /opt/snpnca && bash /opt/snpnca/deploy/install.sh
# Safe to run again: it keeps an existing .env and your data.
set -euo pipefail
cd "$(dirname "$0")/.."
APP_DIR="$(pwd)"

[ "$(id -u)" = 0 ] || { echo "Please run as root (or with sudo)."; exit 1; }

echo "==> Installing system updates, Docker and the firewall"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get upgrade -yq
apt-get install -yq git curl ufw unattended-upgrades
command -v docker >/dev/null || curl -fsSL https://get.docker.com | sh

# 2 GB of swap so the translator can't run the server out of memory.
if ! swapon --show | grep -q .; then
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

ufw allow OpenSSH >/dev/null && ufw allow 80/tcp >/dev/null && ufw allow 443/tcp >/dev/null && ufw --force enable >/dev/null

if [ ! -f .env ]; then
  echo
  echo "==> A few questions (press Enter to keep the value in [brackets])"
  ask() { local v; read -r -p "$1 [$2]: " v </dev/tty; echo "${v:-$2}"; }
  DOMAIN=$(ask "Domain name" "snpnca.com")
  DOMAIN=$(echo "$DOMAIN" | tr 'A-Z' 'a-z' | sed 's#^https\?://##; s#/.*##; s#^www\.##')
  ADMIN_EMAIL=$(ask "Master Admin email (your login)" "")
  ADMIN_NAME=$(ask "Master Admin full name" "Master Admin")
  SMTP_USER=$(ask "Brevo SMTP login (looks like xxxx@smtp-brevo.com)" "")
  read -r -s -p "Brevo SMTP key (hidden while typing): " SMTP_KEY </dev/tty; echo
  FROM=$(ask "Emails are sent from" "SNPNCA <no-reply@$DOMAIN>")
  read -r -s -p "Claude API key, optional for the Q&A (hidden, Enter to skip): " CLAUDE_KEY </dev/tty; echo
  SECRET=$(openssl rand -base64 48 | tr -d '\n/+=')
  DBPASS=$(openssl rand -hex 24)
  umask 077
  cat > .env <<ENV
SITE_DOMAIN=$DOMAIN
SITE_URL=https://$DOMAIN
DJANGO_SECRET_KEY=$SECRET
DJANGO_ALLOWED_HOSTS=$DOMAIN,www.$DOMAIN
DJANGO_CSRF_TRUSTED_ORIGINS=https://$DOMAIN,https://www.$DOMAIN
DJANGO_DEBUG=false
POSTGRES_PASSWORD=$DBPASS
MASTER_ADMIN_EMAIL=$ADMIN_EMAIL
MASTER_ADMIN_NAME=$ADMIN_NAME
MASTER_ADMIN_PASSWORD=
EMAIL_HOST=smtp-relay.brevo.com
EMAIL_PORT=587
EMAIL_HOST_USER=$SMTP_USER
EMAIL_HOST_PASSWORD=$SMTP_KEY
EMAIL_USE_TLS=true
DEFAULT_FROM_EMAIL=$FROM
CONTACT_NOTIFY_EMAIL=
ANTHROPIC_API_KEY=$CLAUDE_KEY
CLAUDE_MODEL=claude-opus-5-5
QA_RATE_LIMIT=20
TRANSLATION_ENGINE=argos
MAX_PDF_MB=25
MAX_IMAGE_MB=5
OCR_LANGUAGES=fra+eng+ara
LOGIN_MAX_FAILURES=5
LOGIN_LOCKOUT_SECONDS=900
ENV
  umask 022
  echo "Saved your settings in $APP_DIR/.env (only root can read it)."
fi

echo
echo "==> Building and starting the site (the first time takes 10-15 minutes)"
docker compose up -d --build

# Nightly backup at 03:15 server time, last 14 days kept in /root/snpnca-backups.
echo "15 3 * * * root bash $APP_DIR/deploy/backup.sh >> /var/log/snpnca-backup.log 2>&1" > /etc/cron.d/snpnca-backup

echo
echo "==> Waiting for the site to answer"
for i in $(seq 1 60); do
  docker compose exec -T web python -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:8000/healthz')" >/dev/null 2>&1 && break
  sleep 5
done
DOMAIN=$(grep '^SITE_DOMAIN=' .env | cut -d= -f2)
LINK=$(docker compose logs web 2>/dev/null | grep -o 'SET-PASSWORD LINK: .*' | tail -1 | cut -d' ' -f3)
echo
echo "Done. The site is at https://$DOMAIN/"
if [ -n "$LINK" ]; then
  echo "The welcome email could not be sent, so open this link to choose your Master Admin password:"
  echo "  $LINK"
else
  echo "Check your inbox for the email to choose your Master Admin password."
fi
