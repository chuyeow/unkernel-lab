// Wisp server for the unkernel page. Listens on loopback only; Caddy in front
// terminates TLS and admits only the secret path. Here we also refuse any
// handshake whose Origin is not one of our pages.
import http from "node:http";
import { server as wisp, logging } from "@mercuryworkshop/wisp-js/server";
import { WISP_OPTIONS, originAllowed, parseOrigins } from "./policy.mjs";

const host = process.env.WISP_HOST ?? "127.0.0.1";
const port = Number(process.env.WISP_PORT ?? 5001);
const allowed = parseOrigins(process.env.WISP_ORIGINS);

logging.set_level(logging.WARN); // no per-connection logs: they would record destinations
Object.assign(wisp.options, WISP_OPTIONS);

const notFound = (res) => { res.writeHead(404, { "Content-Type": "text/plain" }); res.end("not found\n"); };

const srv = http.createServer((req, res) => notFound(res));
srv.on("upgrade", (req, socket, head) => {
	if (!originAllowed(req.headers.origin, allowed)) {
		socket.end("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
		return;
	}
	wisp.routeRequest(req, socket, head);
});
srv.listen(port, host, () => console.log(`wisp listening on ${host}:${port}; origins: ${allowed.join(", ")}`));
