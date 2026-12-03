import http from "node:http";
import { createApp } from "./app.js";
const port = Number(process.env.PORT || 3000);
const app = createApp();
const server = http.createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) {
        chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
    }
    const bodyText = Buffer.concat(chunks).toString("utf8");
    const ip = req.socket?.remoteAddress || "127.0.0.1";
    const headers = {};
    for (const [k, v] of Object.entries(req.headers)) {
        headers[k] = Array.isArray(v) ? v.join(", ") : v;
    }
    const out = await app.handleRequest({
        method: req.method || "GET",
        path: req.url || "/",
        headers,
        bodyText,
        ip
    });
    res.writeHead(out.statusCode, out.headers);
    res.end(out.body);
});
server.listen(port, () => {
    console.log(`Lazarus backend running locally at http://localhost:${port}`);
    console.log(`Open /demo in your browser: http://localhost:${port}/demo`);
});
