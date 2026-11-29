// Pure policy: which origins may open a Wisp session, and the Wisp limits.
// No I/O here; server.mjs applies it.

export const DEFAULT_ORIGINS = [
	"https://box.chuyeow.wtf",
	"https://wasm-linux.vercel.app",
	"https://unkernel-lab-eight.vercel.app",
];

/** Origins from a comma-separated env value, or the defaults. */
export function parseOrigins(value) {
	const list = (value ?? "").split(",").map((s) => s.trim()).filter(Boolean);
	return list.length ? list : [...DEFAULT_ORIGINS];
}

/** True when the WebSocket handshake's Origin is one we serve. */
export function originAllowed(origin, allowed) {
	return typeof origin === "string" && allowed.includes(origin);
}

/** wisp-js server options: web ports only, no UDP, no private or direct-IP targets. */
export const WISP_OPTIONS = Object.freeze({
	port_whitelist: [80, 443],
	allow_udp_streams: false,
	allow_private_ips: false,
	allow_loopback_ips: false,
	allow_direct_ip: false,
	stream_limit_total: 32,
	stream_limit_per_host: 16,
	dns_method: "resolve",
	dns_servers: ["1.1.1.1", "1.0.0.1"],
	dns_result_order: "ipv4first",
});
