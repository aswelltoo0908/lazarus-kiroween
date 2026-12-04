import { nextContext, readTurn, TEXT_TURN_SYSTEM, VISION_TURN_SYSTEM, turnPrompt, validateTurn } from "./turn.js";
import crypto from "node:crypto";
import {
  MAX_BODY_BYTES,
  MAX_HISTORY_TURNS,
  VALID_TONES,
  VALID_WRITE_OPS,
  decodeAndValidateJpegBase64,
  detectPromptInjection,
  isValidClientNow,
  isValidTimeZone,
  safeAskFallback,
  safeExplainImageFallback,
  validateAskPayload,
  validateExplainImagePayload,
  validateWritePayload,
  type ValidationResult
} from "./schema.js";
import { buildAskPrompts, buildExplainImagePrompts, buildWritePrompts } from "./prompts.js";
import { authenticateToken, createQuotaStore, parseConfigFromEnv } from "./quota.js";
import { createProvider } from "./provider.js";
import { renderDemoHtml } from "./demo-page.js";
import {
  UpstreamTimeoutError,
  UpstreamUnavailableError,
  type HttpRequest,
  type HttpResponse,
  type ModelProvider,
  type ProviderResult,
  type QuotaConfig,
  type QuotaStore
} from "./types.js";

const REQUEST_TIMEOUT_MS = 28_000;

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS"
};

function makeRequestId(): string {
  return `req_${crypto.randomBytes(6).toString("hex")}`;
}

function jsonResponse(statusCode: number, body: unknown, extraHeaders: Record<string, string> = {}): HttpResponse {
  return {
    statusCode,
    headers: { "Content-Type": "application/json; charset=utf-8", ...CORS_HEADERS, ...extraHeaders },
    body: JSON.stringify(body)
  };
}

function errorResponse(
  statusCode: number,
  requestId: string,
  code: string,
  message: string,
  retryable = false,
  extraHeaders: Record<string, string> = {}
): HttpResponse {
  return jsonResponse(statusCode, { requestId, error: { code, message, retryable } }, extraHeaders);
}

function htmlResponse(statusCode: number, html: string): HttpResponse {
  return {
    statusCode,
    headers: { "Content-Type": "text/html; charset=utf-8", ...CORS_HEADERS },
    body: html
  };
}

function logMetadata(logger: (line: string) => void, meta: Record<string, unknown>): void {
  logger(JSON.stringify(meta));
}

type RetryOutcome<T> =
  | { ok: true; value: T; retried: boolean; fallbackUsed: boolean }
  | { ok: false; status: number; code: string; message: string; retryable: boolean };

async function runWithRetry<T>(
  signal: AbortSignal,
  callFn: (attempt: number, lastError: string | null) => Promise<ProviderResult>,
  validateFn: (rawText: string) => ValidationResult<T>,
  fallbackFn: (() => T) | null,
  onUpstreamStatus: (healthy: boolean) => void
): Promise<RetryOutcome<T>> {
  let lastError: string | null = null;
  for (let attempt = 1; attempt <= 2; attempt++) {
    let res: ProviderResult;
    try {
      signal.throwIfAborted();
      res = await callFn(attempt, lastError);
      signal.throwIfAborted();
      onUpstreamStatus(true);
    } catch (err: unknown) {
      onUpstreamStatus(false);
      if (signal.aborted || err instanceof UpstreamTimeoutError) {
        return { ok: false, status: 504, code: "timeout", message: "The request timed out. Please try again.", retryable: true };
      }
      if (err instanceof UpstreamUnavailableError) {
        return { ok: false, status: 503, code: "upstream-unavailable", message: err.message, retryable: err.retryable };
      }
      return {
        ok: false,
        status: 503,
        code: "upstream-unavailable",
        message: "The AI service is temporarily unavailable. Please try again.",
        retryable: true
      };
    }

    const checked = validateFn(res.rawText);
    if (checked.ok) {
      return { ok: true, value: checked.value, retried: attempt > 1, fallbackUsed: false };
    }
    lastError = checked.error;
  }

  if (!fallbackFn) {
    return {
      ok: false,
      status: 502,
      code: "generation-failed",
      message: "Could not rewrite that text right now. Please try again.",
      retryable: true
    };
  }
  return { ok: true, value: fallbackFn(), retried: true, fallbackUsed: true };
}

export interface CreateAppOptions {
  provider?: ModelProvider;
  quotaStore?: QuotaStore;
  config?: QuotaConfig;
  logger?: (line: string) => void;
}

export function createApp(options: CreateAppOptions = {}): { handleRequest: (req: HttpRequest) => Promise<HttpResponse> } {
  const cfg = options.config || parseConfigFromEnv(process.env);
  const prov = options.provider || createProvider(process.env);
  const store = options.quotaStore || createQuotaStore(cfg);
  const logger = options.logger || console.log;
  const source: "live" | "fixture" = prov.source;

  let upstreamDegradedUntil = 0;

  function markUpstreamStatus(healthy: boolean): void {
    upstreamDegradedUntil = healthy ? 0 : Date.now() + 60_000;
  }

  async function isHealthyNow(signal: AbortSignal): Promise<boolean> {
    if (typeof prov.isAvailable === "function") {
      try {
        const ok = await prov.isAvailable(signal);
        if (!ok) return false;
      } catch {
        return false;
      }
    }
    return Date.now() >= upstreamDegradedUntil;
  }

  async function handleRequest(req: HttpRequest): Promise<HttpResponse> {
    const requestId = makeRequestId();
    const startMs = Date.now();
    const controller = new AbortController();
    const timeoutResponse = () => errorResponse(504, requestId, "timeout", "The request timed out. Please try again.", true);
    let timer: ReturnType<typeof setTimeout> | undefined;
    const timeout = new Promise<HttpResponse>((resolve) => {
      timer = setTimeout(() => {
        controller.abort(new UpstreamTimeoutError());
        resolve(timeoutResponse());
      }, REQUEST_TIMEOUT_MS);
    });
    try {
      const result = await Promise.race([dispatch(req, requestId, startMs, controller.signal), timeout]);
      return Date.now() - startMs >= REQUEST_TIMEOUT_MS ? timeoutResponse() : result;
    } finally {
      clearTimeout(timer);
    }
  }

  async function dispatch(req: HttpRequest, requestId: string, startMs: number, signal: AbortSignal): Promise<HttpResponse> {
    const normalizedMethod = String(req.method || "GET").toUpperCase();
    const normalizedPath = String(req.path || "/").split("?")[0];
    const headers = req.headers || {};
    const bodyText = req.bodyText || "";
    const ip = req.ip || "unknown";

    if (normalizedMethod === "OPTIONS") {
      return { statusCode: 204, headers: CORS_HEADERS, body: "" };
    }

    if (normalizedMethod === "GET" && (normalizedPath === "/v1/health" || normalizedPath === "/")) {
      const healthy = await isHealthyNow(signal);
      const status = healthy ? "ok" : "degraded";
      logMetadata(logger, { requestId, endpoint: "/v1/health", status: 200, health: status, latencyMs: Date.now() - startMs });
      return jsonResponse(200, {
        requestId,
        status,
        apiVersion: "v1",
        build: cfg.buildSha,
        time: new Date().toISOString()
      });
    }

    if (normalizedMethod === "GET" && normalizedPath === "/demo") {
      logMetadata(logger, { requestId, endpoint: "/demo", status: 200, latencyMs: Date.now() - startMs });
      return htmlResponse(200, renderDemoHtml());
    }

    if (normalizedMethod !== "POST" || !["/v1/ask", "/v1/explain-image", "/v1/write", "/v1/turn"].includes(normalizedPath)) {
      return errorResponse(404, requestId, "invalid-request", "That endpoint does not exist.", false);
    }

    if (Buffer.byteLength(bodyText, "utf8") > MAX_BODY_BYTES) {
      return errorResponse(413, requestId, "payload-too-large", "Request is too large. Please try a smaller photo.", false);
    }

    const authHeader = headers.authorization || headers.Authorization;
    const tokenInfo = await authenticateToken(authHeader, cfg, store, signal);
    signal.throwIfAborted();
    if (!tokenInfo.ok) {
      logMetadata(logger, { requestId, endpoint: normalizedPath, status: tokenInfo.status, errorCode: tokenInfo.code, latencyMs: Date.now() - startMs });
      return errorResponse(tokenInfo.status, requestId, tokenInfo.code, tokenInfo.error, false);
    }

    const quotaRes = await store.checkAndConsume({
      tokenHash: tokenInfo.tokenHash,
      tier: tokenInfo.tier,
      dailyLimit: tokenInfo.dailyLimit,
      ip, signal
    });
    signal.throwIfAborted();
    if (!quotaRes.allowed) {
      logMetadata(logger, { requestId, endpoint: normalizedPath, status: quotaRes.status || 429, tokenTier: tokenInfo.tier, errorCode: quotaRes.code, latencyMs: Date.now() - startMs });
      return errorResponse(
        quotaRes.status || 429,
        requestId,
        quotaRes.code || "rate-limited",
        quotaRes.error || "Rate limit exceeded.",
        Boolean(quotaRes.retryable),
        { "Retry-After": String(quotaRes.retryAfter || 60) }
      );
    }

    // If provider probe reports unavailable, fail fast with 503 per contract §6.1
    if (typeof prov.isAvailable === "function") {
      let available = false;
      let failure = new UpstreamUnavailableError();
      try {
        available = await prov.isAvailable(signal);
      } catch (err) {
        if (err instanceof UpstreamUnavailableError) failure = err;
      }
      signal.throwIfAborted();
      if (!available) {
        markUpstreamStatus(false);
        logMetadata(logger, { requestId, endpoint: normalizedPath, status: 503, tokenTier: tokenInfo.tier, errorCode: "upstream-unavailable", latencyMs: Date.now() - startMs });
        return errorResponse(503, requestId, failure.code, failure.message, normalizedPath === "/v1/turn" ? failure.retryable : true);
      }
    }

    let body: Record<string, unknown>;
    try {
      const parsed: unknown = JSON.parse(bodyText || "{}");
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        return errorResponse(400, requestId, "invalid-request", "Request body must be a JSON object.", false);
      }
      body = parsed as Record<string, unknown>;
    } catch {
      return errorResponse(400, requestId, "invalid-request", "Request body must be valid JSON.", false);
    }

    if (body.locale !== "en-US") {
      return errorResponse(400, requestId, "unsupported-locale", "Only en-US is supported right now.", false);
    }

    if (normalizedPath === "/v1/turn") {
      const checked = readTurn(body);
      if (!checked.ok) return errorResponse(400, requestId, "invalid-request", checked.error);
      const input = checked.value;
      const image = input.imageBase64 ? decodeAndValidateJpegBase64(input.imageBase64) : null;
      if (image && !image.ok) return errorResponse(image.status, requestId, image.code, image.error);
      const prompt = turnPrompt(input);
      const context = { signal, task: "turn" as const, turn: input, question: input.text, clientNow: input.clientNow, timeZone: input.timeZone };
      const outcome = await runWithRetry(signal, (_attempt, error) => {
        const request = error ? prompt + "\nReturn the specified JSON. Validation error: " + error : prompt;
        return image ? prov.completeVision(VISION_TURN_SYSTEM, request, image.bytes, context) :
          prov.completeText(TEXT_TURN_SYSTEM, request, context);
      }, raw => validateTurn(raw, Boolean(image), source === "live" && detectPromptInjection(input.text), input.timeZone, input), null, markUpstreamStatus);
      if (!outcome.ok) {
        logMetadata(logger, { requestId, endpoint: normalizedPath, status: outcome.status, errorCode: outcome.code, latencyMs: Date.now() - startMs });
        return errorResponse(outcome.status, requestId, outcome.code, outcome.code === "generation-failed" ?
          "Could not complete this request. Please try again." : outcome.message, outcome.retryable);
      }
      const { kind, reply } = outcome.value.turn;
      logMetadata(logger, { requestId, endpoint: normalizedPath, status: 200, retried: outcome.retried, latencyMs: Date.now() - startMs });
      return jsonResponse(200, { requestId, source, kind, reply, context: nextContext(input, outcome.value) });
    }

    if (normalizedPath === "/v1/ask") {
      if (typeof body.text !== "string" || body.text.trim().length < 1 || body.text.length > 1000) {
        return errorResponse(400, requestId, "invalid-request", "Please enter a question between 1 and 1,000 characters.", false);
      }
      if (!isValidClientNow(body.clientNow) || !isValidTimeZone(body.timeZone)) {
        return errorResponse(400, requestId, "invalid-request", "Please include a valid clientNow with timezone offset and an IANA timeZone.", false);
      }
      const rawHistory = Array.isArray(body.history) ? body.history : [];
      const history = rawHistory.slice(-MAX_HISTORY_TURNS).map((h) => {
        const rec = (h && typeof h === "object" ? h : {}) as Record<string, unknown>;
        return {
          role: rec.role === "assistant" ? "assistant" : "user",
          text: String(rec.text || "").slice(0, 1000)
        };
      });

      const { systemPrompt, userPrompt } = buildAskPrompts({
        text: body.text,
        locale: body.locale,
        history,
        clientNow: body.clientNow,
        timeZone: body.timeZone
      });

      const outcome = await runWithRetry(
        signal,
        (attempt, err) =>
          prov.completeText(
            systemPrompt,
            attempt === 1 ? userPrompt : `${userPrompt}\nPrevious output failed validation (${err}). Return ONLY valid JSON.`,
            { signal, task: "ask", text: body.text as string, clientNow: body.clientNow as string, timeZone: body.timeZone as string, locale: "en-US" }
          ),
        validateAskPayload,
        safeAskFallback,
        markUpstreamStatus
      );

      if (!outcome.ok) {
        logMetadata(logger, { requestId, endpoint: "/v1/ask", status: outcome.status, tokenTier: tokenInfo.tier, errorCode: outcome.code, latencyMs: Date.now() - startMs });
        return errorResponse(outcome.status, requestId, outcome.code, outcome.message, outcome.status === 503 || outcome.retryable);
      }

      logMetadata(logger, { requestId, endpoint: "/v1/ask", status: 200, tokenTier: tokenInfo.tier, retried: outcome.retried, fallback: outcome.fallbackUsed, latencyMs: Date.now() - startMs });
      return jsonResponse(200, { requestId, source, ...outcome.value });
    }

    if (normalizedPath === "/v1/explain-image") {
      if (!isValidClientNow(body.clientNow) || !isValidTimeZone(body.timeZone)) {
        return errorResponse(400, requestId, "invalid-request", "Please include a valid clientNow with timezone offset and an IANA timeZone.", false);
      }
      if (body.question !== null && body.question !== undefined && (typeof body.question !== "string" || body.question.length > 300)) {
        return errorResponse(400, requestId, "invalid-request", "Question must be 300 characters or fewer.", false);
      }
      const imgCheck = decodeAndValidateJpegBase64(body.imageBase64);
      if (!imgCheck.ok) {
        return errorResponse(imgCheck.status, requestId, imgCheck.code, imgCheck.error, false);
      }

      const question = typeof body.question === "string" ? body.question : null;
      const forceHighInjection = source === "live" && detectPromptInjection(question || "");
      const { systemPrompt, userPrompt } = buildExplainImagePrompts({
        question,
        locale: body.locale,
        clientNow: body.clientNow,
        timeZone: body.timeZone
      });

      const outcome = await runWithRetry(
        signal,
        (attempt, err) =>
          prov.completeVision(
            systemPrompt,
            attempt === 1 ? userPrompt : `${userPrompt}\nPrevious output failed validation (${err}). Return ONLY valid JSON.`,
            imgCheck.bytes,
            { signal, task: "explain-image", question, clientNow: body.clientNow as string, timeZone: body.timeZone as string, locale: "en-US" }
          ),
        (rawText) => validateExplainImagePayload(rawText, forceHighInjection),
        safeExplainImageFallback,
        markUpstreamStatus
      );

      if (!outcome.ok) {
        logMetadata(logger, { requestId, endpoint: "/v1/explain-image", status: outcome.status, tokenTier: tokenInfo.tier, errorCode: outcome.code, latencyMs: Date.now() - startMs });
        return errorResponse(outcome.status, requestId, outcome.code, outcome.message, outcome.status === 503 || outcome.retryable);
      }

      logMetadata(logger, { requestId, endpoint: "/v1/explain-image", status: 200, tokenTier: tokenInfo.tier, retried: outcome.retried, fallback: outcome.fallbackUsed, latencyMs: Date.now() - startMs });
      return jsonResponse(200, { requestId, source, ...outcome.value });
    }

    // /v1/write
    if (typeof body.text !== "string" || body.text.trim().length < 1 || body.text.length > 4000) {
      return errorResponse(400, requestId, "invalid-request", "Please enter text between 1 and 4,000 characters.", false);
    }
    if (typeof body.op !== "string" || !VALID_WRITE_OPS.has(body.op)) {
      return errorResponse(400, requestId, "invalid-request", "Operation must be rewrite, summarize, translate, or tone.", false);
    }
    if (body.op === "tone" && (typeof body.tone !== "string" || !VALID_TONES.has(body.tone))) {
      return errorResponse(400, requestId, "invalid-request", "Please choose polite, formal, friendly, or concise tone.", false);
    }

    const tone = typeof body.tone === "string" ? body.tone : "polite";
    const target = typeof body.target === "string" ? body.target : "en-US";
    const { systemPrompt, userPrompt } = buildWritePrompts({
      text: body.text,
      op: body.op,
      tone,
      target,
      locale: body.locale
    });

    const outcome = await runWithRetry(
      signal,
      (attempt, err) =>
        prov.completeText(
          systemPrompt,
          attempt === 1 ? userPrompt : `${userPrompt}\nPrevious output failed validation (${err}). Return ONLY valid JSON.`,
          { signal, task: "write", text: body.text as string, op: body.op as string, tone, target }
        ),
      validateWritePayload,
      null,
      markUpstreamStatus
    );

    if (!outcome.ok) {
      logMetadata(logger, { requestId, endpoint: "/v1/write", status: outcome.status, tokenTier: tokenInfo.tier, errorCode: outcome.code, latencyMs: Date.now() - startMs });
      return errorResponse(outcome.status, requestId, outcome.code, outcome.message, outcome.status === 503 || outcome.retryable);
    }

    logMetadata(logger, { requestId, endpoint: "/v1/write", status: 200, tokenTier: tokenInfo.tier, retried: outcome.retried, latencyMs: Date.now() - startMs });
    return jsonResponse(200, { requestId, source, ...outcome.value });
  }

  return { handleRequest };
}
