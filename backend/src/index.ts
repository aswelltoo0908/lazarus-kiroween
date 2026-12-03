import { createApp } from "./app.js";
import type { HttpResponse } from "./types.js";

const app = createApp();

export interface LambdaFunctionUrlEvent {
  requestContext?: { http?: { method?: string; sourceIp?: string } };
  httpMethod?: string;
  rawPath?: string;
  path?: string;
  headers?: Record<string, string | undefined>;
  body?: string | null;
  isBase64Encoded?: boolean;
}

export async function handler(event: LambdaFunctionUrlEvent): Promise<HttpResponse> {
  const method = event?.requestContext?.http?.method || event?.httpMethod || "GET";
  const path = event?.rawPath || event?.path || "/";
  const headers = event?.headers || {};
  const ip = event?.requestContext?.http?.sourceIp || "unknown";
  const bodyText =
    event?.isBase64Encoded && event?.body
      ? Buffer.from(event.body, "base64").toString("utf8")
      : (event?.body || "");

  return app.handleRequest({ method, path, headers, bodyText, ip });
}
