#!/usr/bin/env bash
# Creates or converges the proxy's DigitalOcean side (SSH key, droplet,
# firewall) from droplet.json, then deploys the proxy onto it with deploy.sh.
# Idempotent: a second run changes nothing. plan.jq decides; this only reads
# the account and carries out what it returns.
#
#   ./droplet.sh --check      show what would change; exit 2 if anything would
#   ./droplet.sh              apply (key, firewall) and deploy
#   ./droplet.sh --yes        also create the droplet when missing (USD 4/mo)
#   --no-deploy               skip deploy.sh
#   --name NAME               use NAME instead of droplet.json's (a replacement
#                             built beside the live one; rename it after)
#
# Needs curl, jq, and a DigitalOcean token in the Keychain:
#   security add-generic-password -s unkernel-do -a token -w
# An existing droplet is never resized or rebuilt; differences are reported.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
check=0 yes=0 deploy=1 name_override=
while [ $# -gt 0 ]; do
	case $1 in
	--check) check=1 ;; --yes) yes=1 ;; --no-deploy) deploy=0 ;;
	--name) name_override=${2:?--name needs a value}; shift ;;
	*) echo "unknown option: $1" >&2; exit 64 ;;
	esac
	shift
done

key_file=${WISP_SSH_KEY:-$HOME/.ssh/id_ed25519}
token=$(security find-generic-password -s unkernel-do -a token -w 2>/dev/null) ||
	{ echo "no DigitalOcean token: security add-generic-password -s unkernel-do -a token -w" >&2; exit 1; }

# api METHOD PATH [JSON]: the response body; fails on HTTP errors. The token
# goes in through a file descriptor, never on a command line.
api() {
	local out code
	out=$(curl -sS -X "$1" "https://api.digitalocean.com/v2$2" \
		-H @<(printf 'Authorization: Bearer %s\n' "$token") -H 'Content-Type: application/json' \
		${3:+--data "$3"} -w '\n%{http_code}')
	code=${out##*$'\n'}; out=${out%$'\n'*}
	if [ "$code" -ge 300 ]; then echo "DigitalOcean $1 $2: HTTP $code $(jq -r '.message // empty' <<<"$out" 2>/dev/null)" >&2; return 1; fi
	printf '%s' "$out"
}

spec=$(jq --arg n "$name_override" 'if $n != "" then .droplet.name = $n else . end' "$here/droplet.json")
name=$(jq -r .droplet.name <<<"$spec") tag=$(jq -r '.droplet.tags[0]' <<<"$spec")
fingerprint=$(ssh-keygen -E md5 -lf "$key_file.pub" | awk '{print $2}' | sed 's/^MD5://')

gather() {
	jq -n --argjson spec "$spec" --arg fingerprint "$fingerprint" \
		--argjson keys "$(api GET '/account/keys?per_page=200' | jq .ssh_keys)" \
		--argjson droplets "$(api GET "/droplets?tag_name=$tag&per_page=200" | jq .droplets)" \
		--argjson firewalls "$(api GET '/firewalls?per_page=200' | jq .firewalls)" \
		'{spec: $spec, fingerprint: $fingerprint, keys: $keys, droplets: $droplets, firewalls: $firewalls}'
}
public_ip() { api GET "/droplets?tag_name=$tag&per_page=200" | jq -r --arg n "$name" '.droplets[] | select(.name == $n) | .networks.v4[]? | select(.type == "public") | .ip_address' | head -1; }

actions=$(gather | jq -c -f "$here/plan.jq")
changes=$(jq '[.[] | select(.op != "drift")] | length' <<<"$actions")

jq -r '.[] | if .op == "drift" then "drift   droplet \(.field): spec \(.want), droplet has \(.have) (not changed; resize or rebuild by hand)"
	elif .op == "create_droplet" then "create  droplet \(.body.name): \(.body.size) \(.body.image) in \(.body.region) (billable, USD 4/mo)"
	elif .op == "create_key" then "create  SSH key \(.name)"
	elif .op == "create_firewall" then "create  firewall \(.body.name)"
	elif .op == "update_firewall" then "update  firewall \(.body.name) to match droplet.json"
	else . end' <<<"$actions"
[ "$changes" = 0 ] && echo "DigitalOcean matches droplet.json"

if [ $check = 1 ]; then [ "$changes" = 0 ] && exit 0 || exit 2; fi

if jq -e 'any(.[]; .op == "create_droplet")' <<<"$actions" >/dev/null && [ $yes = 0 ]; then
	echo "the droplet is missing; rerun with --yes to create it (USD 4/mo)" >&2; exit 3
fi

created=0
while IFS= read -r a; do
	case $(jq -r .op <<<"$a") in
	create_key)
		api POST /account/keys "$(jq -n --arg n "$(jq -r .name <<<"$a")" --arg k "$(cat "$key_file.pub")" '{name: $n, public_key: $k}')" >/dev/null
		echo "created SSH key" ;;
	create_droplet)
		api POST /droplets "$(jq -c .body <<<"$a")" >/dev/null
		created=1; echo "created droplet $name; waiting for its address" ;;
	create_firewall)
		api POST /firewalls "$(jq -c .body <<<"$a")" >/dev/null; echo "created firewall" ;;
	update_firewall)
		api PUT "/firewalls/$(jq -r .id <<<"$a")" "$(jq -c .body <<<"$a")" >/dev/null; echo "updated firewall" ;;
	esac
done < <(jq -c '.[] | select(.op != "drift")' <<<"$actions")

ip=
for _ in $(seq 1 60); do ip=$(public_ip); [ -n "$ip" ] && break; sleep 5; done
[ -n "$ip" ] || { echo "no public address for $name yet" >&2; exit 1; }
echo "droplet $name at $ip"

dns=$(dig +short wisp.chuyeow.wtf @1.1.1.1 | tail -1)
[ "$dns" = "$ip" ] || echo "note: wisp.chuyeow.wtf points at ${dns:-nothing}, not $ip; update that DNS record before the proxy can get a certificate"

[ $deploy = 1 ] || exit 0
ssh_opts=(-i "$key_file" -o IdentitiesOnly=yes -o ConnectTimeout=5 -o BatchMode=yes)
[ $created = 0 ] || ssh-keygen -R "$ip" >/dev/null 2>&1 || true
for _ in $(seq 1 60); do
	ssh "${ssh_opts[@]}" -o StrictHostKeyChecking=accept-new "root@$ip" 'cloud-init status --wait >/dev/null 2>&1 || true' 2>/dev/null && break
	sleep 5
done
"$here/deploy.sh" "root@$ip"
