import { createApp } from "./app.js";
const app = createApp();
export async function handler(event) {
    const method = event?.requestContext?.http?.method || event?.httpMethod || "GET";
    const path = event?.rawPath || event?.path || "/";
    const headers = event?.headers || {};
    const ip = event?.requestContext?.http?.sourceIp || "unknown";
    const bodyText = event?.isBase64Encoded && event?.body
        ? Buffer.from(event.body, "base64").toString("utf8")
        : (event?.body || "");
    return app.handleRequest({ method, path, headers, bodyText, ip });
}
