#!/usr/bin/env bash
# Runs on the server as root, from a directory holding this folder's files.
# Idempotent. Does not touch the secret: deploy.sh writes /etc/caddy/wisp.env.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
here=$(cd "$(dirname "$0")" && pwd)

apt-get update -q
apt="apt-get install -y -q --no-install-recommends"
$apt curl gnupg debian-keyring debian-archive-keyring apt-transport-https ufw

# Caddy from its official repository.
if ! command -v caddy >/dev/null; then
	curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/gpg.key | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
	curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt > /etc/apt/sources.list.d/caddy-stable.list
	apt-get update -q
	$apt caddy
fi

# Node.js from Ubuntu's archive. --no-install-recommends matters: npm's
# recommends pull in a desktop's worth of packages (alacritty, X11, fonts).
command -v node >/dev/null || $apt nodejs npm

# Firewall: SSH and web only.
ufw allow OpenSSH >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw --force enable >/dev/null

# Wisp server.
install -d /opt/wisp
install -m 644 "$here"/package.json "$here"/package-lock.json "$here"/policy.mjs "$here"/server.mjs /opt/wisp/
(cd /opt/wisp && npm ci --omit=dev --no-audit --no-fund --ignore-scripts)
install -m 644 "$here"/wisp.service /etc/systemd/system/wisp.service

# Caddy: config plus the drop-in that loads the secret.
install -m 644 "$here"/Caddyfile /etc/caddy/Caddyfile
install -d /etc/systemd/system/caddy.service.d
install -m 644 "$here"/caddy-secret.conf /etc/systemd/system/caddy.service.d/secret.conf

systemctl daemon-reload
systemctl enable --now wisp
if [ -s /etc/caddy/wisp.env ]; then systemctl restart caddy; else echo "no /etc/caddy/wisp.env yet: caddy not restarted"; fi
echo "node $(node --version), $(caddy version | cut -d' ' -f1), wisp $(systemctl is-active wisp), caddy $(systemctl is-active caddy)"
