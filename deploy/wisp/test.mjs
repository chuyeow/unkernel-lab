import { test } from "node:test";
import assert from "node:assert/strict";
import { DEFAULT_ORIGINS, WISP_OPTIONS, originAllowed, parseOrigins } from "./policy.mjs";

test("defaults when env is empty", () => {
	assert.deepEqual(parseOrigins(undefined), DEFAULT_ORIGINS);
	assert.deepEqual(parseOrigins(" , "), DEFAULT_ORIGINS);
});

test("env list is trimmed", () => {
	assert.deepEqual(parseOrigins(" http://127.0.0.1:18400 ,https://box.chuyeow.wtf"), ["http://127.0.0.1:18400", "https://box.chuyeow.wtf"]);
});

test("origin must match exactly", () => {
	const ok = parseOrigins(undefined);
	assert.equal(originAllowed("https://box.chuyeow.wtf", ok), true);
	assert.equal(originAllowed("https://box.chuyeow.wtf.evil.com", ok), false);
	assert.equal(originAllowed("http://box.chuyeow.wtf", ok), false);
	assert.equal(originAllowed(undefined, ok), false);
	assert.equal(originAllowed("null", ok), false);
});

test("limits: web ports only, nothing private or UDP", () => {
	assert.deepEqual(WISP_OPTIONS.port_whitelist, [80, 443]);
	assert.equal(WISP_OPTIONS.allow_udp_streams, false);
	assert.equal(WISP_OPTIONS.allow_private_ips, false);
	assert.equal(WISP_OPTIONS.allow_loopback_ips, false);
	assert.equal(WISP_OPTIONS.allow_direct_ip, false);
});
