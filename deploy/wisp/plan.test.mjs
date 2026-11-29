// Tests for plan.jq: given the spec and what DigitalOcean reports, which actions to take.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

const spec = JSON.parse(readFileSync(new URL("./droplet.json", import.meta.url)));
const FP = "04:c0:6e:3f:3f:57:69:50:4a:4e:e0:df:ea:d0:f9:c9";
const plan = (current) => JSON.parse(execFileSync("jq", ["-c", "-f", new URL("./plan.jq", import.meta.url).pathname],
	{ input: JSON.stringify({ spec, fingerprint: FP, keys: [], droplets: [], firewalls: [], ...current }) }));
const ops = (actions) => actions.map((a) => a.op);

const key = { id: 61238826, name: "chuyeow id_ed25519 (personal)", fingerprint: FP };
const droplet = { id: 624489196, name: "wisp-sgp1", region: { slug: "sgp1" }, size_slug: "s-1vcpu-512mb-10gb",
	image: { slug: "ubuntu-26-04-x64" }, tags: ["unkernel-lab"], status: "active",
	networks: { v4: [{ type: "private", ip_address: "10.130.0.2" }, { type: "public", ip_address: "206.189.42.163" }] } };
// The firewall as DigitalOcean returned it on 2026-11-29: SSH and outbound TCP were IPv4 only.
const liveFirewall = { id: "6efa4658-b6d1-4bf4-b680-b37208c084d8", name: "wisp-web-ssh", tags: ["unkernel-lab"],
	inbound_rules: [
		{ protocol: "tcp", ports: "22", sources: { addresses: ["0.0.0.0/0"] } },
		{ protocol: "tcp", ports: "80", sources: { addresses: ["0.0.0.0/0", "::/0"] } },
		{ protocol: "tcp", ports: "443", sources: { addresses: ["0.0.0.0/0", "::/0"] } }],
	outbound_rules: [
		{ protocol: "tcp", ports: "0", destinations: { addresses: ["0.0.0.0/0"] } },
		{ protocol: "udp", ports: "0", destinations: { addresses: ["0.0.0.0/0", "::/0"] } },
		{ protocol: "icmp", ports: "0", destinations: { addresses: ["0.0.0.0/0", "::/0"] } }] };
const convergedFirewall = { ...liveFirewall, inbound_rules: spec.firewall.inbound_rules, outbound_rules: [...spec.firewall.outbound_rules].reverse() };

test("empty account: create key, droplet and firewall", () => {
	const a = plan({});
	assert.deepEqual(ops(a), ["create_key", "create_droplet", "create_firewall"]);
	const d = a.find((x) => x.op === "create_droplet").body;
	assert.deepEqual(d, { name: "wisp-sgp1", region: "sgp1", size: "s-1vcpu-512mb-10gb", image: "ubuntu-26-04-x64",
		tags: ["unkernel-lab"], monitoring: true, backups: false, ssh_keys: [FP] });
	assert.equal(a.find((x) => x.op === "create_droplet").billable, true);
});

test("today's account: only the firewall's IPv6 rules differ", () => {
	const a = plan({ keys: [key], droplets: [droplet], firewalls: [liveFirewall] });
	assert.deepEqual(ops(a), ["update_firewall"]);
	assert.equal(a[0].id, liveFirewall.id);
	assert.deepEqual(a[0].body.inbound_rules, spec.firewall.inbound_rules);
});

test("converged: nothing to do, rule order and extra fields ignored", () => {
	const fw = { ...convergedFirewall, inbound_rules: convergedFirewall.inbound_rules.map((r) => ({ ...r, sources: { ...r.sources, tags: null, droplet_ids: null } })) };
	assert.deepEqual(plan({ keys: [key], droplets: [droplet], firewalls: [fw] }), []);
});

test("a key with another name but our fingerprint counts as present", () => {
	assert.deepEqual(ops(plan({ keys: [{ ...key, name: "old name" }], droplets: [droplet], firewalls: [convergedFirewall] })), []);
});

test("droplet that differs from the spec is reported, never changed", () => {
	const a = plan({ keys: [key], droplets: [{ ...droplet, size_slug: "s-1vcpu-1gb", image: { slug: "ubuntu-24-04-x64" } }], firewalls: [convergedFirewall] });
	assert.deepEqual(a, [
		{ op: "drift", field: "size", want: "s-1vcpu-512mb-10gb", have: "s-1vcpu-1gb" },
		{ op: "drift", field: "image", want: "ubuntu-26-04-x64", have: "ubuntu-24-04-x64" }]);
});

test("firewall tags differ: update", () => {
	assert.deepEqual(ops(plan({ keys: [key], droplets: [droplet], firewalls: [{ ...convergedFirewall, tags: [] }] })), ["update_firewall"]);
});

test("image slug gone (DigitalOcean moved it to a newer build): not drift", () => {
	assert.deepEqual(plan({ keys: [key], droplets: [{ ...droplet, image: { slug: null, distribution: "Ubuntu" } }], firewalls: [convergedFirewall] }), []);
});
