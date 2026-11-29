#!/usr/bin/env bash
# Copies the page link with the Wisp proxy to the clipboard (never prints it).
# Usage: deploy/wisp/link.sh [page-origin]   default https://box.chuyeow.wtf
set -euo pipefail
page=${1:-https://box.chuyeow.wtf}
secret=$(security find-generic-password -s unkernel-wisp -a wisp -w)
printf '%s/?wisp=wss://wisp.chuyeow.wtf/%s/' "$page" "$secret" | pbcopy
echo "copied $page/?wisp=wss://wisp.chuyeow.wtf/<secret>/ to the clipboard"
