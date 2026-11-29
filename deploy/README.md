# unkernel-lab

A fork of [pithings/unkernel](https://github.com/pithings/unkernel) for running
its web page on my own hosting, plus a Wisp proxy so the guest can reach the
internet.

## Branches

- `main` – an exact copy of upstream. Never commit here; sync it with GitHub's
  **Sync fork** button or `git push origin upstream/main:main`.
- `lab` (default) – `main` plus this `deploy/` folder only. Upstream never
  touches `deploy/`, so merging upstream stays conflict-free:

```sh
git fetch upstream
git switch lab && git merge upstream/main
git push origin lab upstream/main:main
```

## The page

Live at https://box.chuyeow.wtf and https://wasm-linux.vercel.app (Vercel
project `unkernel-lab`, personal scope, not git-connected). The build takes the
kernel and distro images from the newest upstream release on
mirror.unkernel.dev, so only about 6 MB is uploaded:

```sh
cd web && pnpm install
NITRO_PRESET=vercel KW_LOCAL=0 pnpm build
npx vercel deploy --prebuilt --prod --scope chuyeow
```

## The Wisp proxy (`deploy/wisp/`)

Browsers can't open TCP sockets, so the guest's connections travel over a
WebSocket to a [Wisp](https://github.com/MercuryWorkshop/wisp-protocol) server
that opens them. Upstream's server only accepts its own page, hence ours:

- `server.mjs` – [wisp-js](https://github.com/MercuryWorkshop/wisp-js) on
  127.0.0.1:5001. Refuses any handshake whose Origin isn't one of our pages.
- `policy.mjs` – the rules: ports 80 and 443 only, no UDP, no private,
  loopback or bare-IP targets, 32 streams per session. `npm test` checks them.
- `Caddyfile` – TLS for `wisp.chuyeow.wtf`; only `/<secret>/` reaches the
  proxy, everything else is 404, no access log.
- `wisp.service`, `caddy-secret.conf` – systemd unit (sandboxed, dynamic
  user) and the drop-in that hands Caddy the secret.
- `provision.sh` – installs Caddy, Node.js and ufw on Ubuntu; idempotent.
- `droplet.json`, `plan.jq`, `droplet.sh` – the DigitalOcean side as code:
  SSH key, droplet (image, size, region) and cloud firewall. `plan.jq` is a
  pure planner (`npm test` covers it); `droplet.sh` reads the account,
  applies the plan and runs `deploy.sh`. An existing droplet is never
  resized or rebuilt, only reported.
- `deploy.sh root@HOST` – copies, provisions, writes the secret from the
  macOS Keychain (item `unkernel-wisp`, created on first run).
- `link.sh` – copies the page link with `?wisp=…` to the clipboard. A URL
  setting lasts one load; to keep it, open Settings and Reboot (the page saves
  its settings on Reboot).

The secret is in neither this repo nor the page. Without it the proxy answers
404, and with it a session is still limited to the rules above.

### Recreating the server

```sh
security add-generic-password -s unkernel-do -a token -w   # once; prompts for the token
cd deploy/wisp
./droplet.sh --check    # what would change; exit 2 if anything
./droplet.sh --yes      # create what's missing (the droplet is USD 4/mo), then deploy
```

A new droplet gets a new IP, so point `wisp.chuyeow.wtf` at it; the script
warns when the record and the droplet disagree. DNS and the page's domains
are deliberately not scripted.
