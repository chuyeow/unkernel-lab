#!/usr/bin/env bash
# Usage: deploy/wisp/deploy.sh root@HOST
# Copies this folder to the server, provisions it, then writes the secret path
# from the macOS Keychain (created on first run). The secret never touches
# stdout, argv on the server, or this repo.
set -euo pipefail
host=${1:?usage: deploy.sh root@HOST}
here=$(cd "$(dirname "$0")" && pwd)
svc=unkernel-wisp
key=${WISP_SSH_KEY:-$HOME/.ssh/id_ed25519}
ssh_opts=(-i "$key" -o IdentitiesOnly=yes)

if ! security find-generic-password -s "$svc" -a wisp >/dev/null 2>&1; then
	security add-generic-password -s "$svc" -a wisp -l "Wisp proxy secret path (wisp.chuyeow.wtf)" -w "$(openssl rand -hex 16)"
	echo "created Keychain item $svc"
fi

rsync -a --delete --exclude node_modules -e "ssh ${ssh_opts[*]}" "$here"/ "$host":/root/wisp-src/
ssh "${ssh_opts[@]}" "$host" 'bash /root/wisp-src/provision.sh'
security find-generic-password -s "$svc" -a wisp -w | sed 's/^/WISP_SECRET=/' |
	ssh "${ssh_opts[@]}" "$host" 'umask 077 && cat > /etc/caddy/wisp.env && systemctl restart caddy && echo "caddy $(systemctl is-active caddy)"'
