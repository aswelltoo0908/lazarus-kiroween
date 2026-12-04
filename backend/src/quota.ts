import type { DynamoDBDocumentClient } from "@aws-sdk/lib-dynamodb";
import crypto from "node:crypto";
import type { QuotaCheckInput, QuotaCheckResult, QuotaConfig, QuotaStore } from "./types.js";

const DEV_TOKEN_RE = /^dev_[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const JUDGE_CODE_RE = /^LAZARUS-JUDGE-[A-Z0-9-]{8,40}$/;

export function sha256Hex(value: string): string {
  return crypto.createHash("sha256").update(String(value)).digest("hex");
}

export function getTodayKey(now = new Date()): string {
  return now.toISOString().slice(0, 10);
}

export function getMinuteKey(now = new Date()): string {
  return now.toISOString().slice(0, 16);
}

export function secondsUntilNextUtcDay(now = new Date()): number {
  const next = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() + 1, 0, 0, 0);
  return Math.max(60, Math.ceil((next - now.getTime()) / 1000));
}

export function parseConfigFromEnv(env: Record<string, string | undefined> = process.env): QuotaConfig {
  const storageMode = env.STORAGE_MODE || "memory";
  // Only load env judge codes for local memory mode; dynamodb mode strictly requires pre-provisioned DB rows.
  const rawCodes = storageMode === "dynamodb" ? "" : (env.JUDGE_INVITE_CODES || "");
  const judgeCodes = new Set(
    rawCodes
      .split(",")
      .map((s) => s.trim())
      .filter((s) => JUDGE_CODE_RE.test(s))
  );
  return {
    storageMode,
    tableName: env.DYNAMODB_TABLE || "lazarus-quotas",
    awsRegion: env.AWS_REGION || "us-east-1",
    ipHashSalt: env.IP_HASH_SALT || "lazarus-default-salt",
    buildSha: env.BUILD_SHA || "local-omnibar-v6-merged",
    standardDailyLimit: Number(env.STANDARD_DAILY_LIMIT || 50),
    maxNewDevicesPerIpPerDay: Number(env.MAX_NEW_DEVICES_PER_IP_PER_DAY || 5),
    judgeDailyLimit: Number(env.JUDGE_DAILY_LIMIT || 1000),
    judgePerMinuteLimit: Number(env.JUDGE_PER_MINUTE_LIMIT || 30),
    globalDailyLimit: Number(env.GLOBAL_DAILY_LIMIT || 5000),
    ipPerMinuteLimit: Number(env.IP_PER_MINUTE_LIMIT || 10),
    ipDailyLimit: Number(env.IP_DAILY_LIMIT || 150),
    judgeCodes
  };
}

export type TokenAuthResult =
  | { ok: true; tokenHash: string; tier: "device" | "judge"; dailyLimit: number }
  | { ok: false; status: number; code: string; error: string };

export async function authenticateToken(
  authHeader: string | undefined,
  config: QuotaConfig,
  store: QuotaStore,
  signal?: AbortSignal
): Promise<TokenAuthResult> {
  if (!authHeader || typeof authHeader !== "string") {
    return { ok: false, status: 401, code: "unauthorized", error: "Please provide a valid token or invite code." };
  }
  const match = authHeader.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    return { ok: false, status: 401, code: "unauthorized", error: "Authorization header format is not valid." };
  }
  const token = match[1].trim();
  const tokenHash = sha256Hex(token);

  if (JUDGE_CODE_RE.test(token)) {
    const active = await store.isJudgeCodeActive(tokenHash, signal);
    if (active) {
      return { ok: true, tokenHash, tier: "judge", dailyLimit: config.judgeDailyLimit };
    }
    return { ok: false, status: 401, code: "unauthorized", error: "Invite code is not valid." };
  }
  if (DEV_TOKEN_RE.test(token)) {
    return { ok: true, tokenHash, tier: "device", dailyLimit: config.standardDailyLimit };
  }
  return { ok: false, status: 401, code: "unauthorized", error: "Invite code or device token is not valid." };
}

export class MemoryQuotaStore implements QuotaStore {
  private readonly config: QuotaConfig;
  private readonly counts = new Map<string, number>();
  private readonly registeredDevices = new Set<string>();
  private readonly judgeRecords = new Map<string, { revoked: boolean }>();

  constructor(config: QuotaConfig) {
    this.config = config;
    for (const code of config.judgeCodes) {
      this.judgeRecords.set(sha256Hex(code), { revoked: false });
    }
  }

  async isJudgeCodeActive(tokenHash: string): Promise<boolean> {
    const rec = this.judgeRecords.get(tokenHash);
    return Boolean(rec && !rec.revoked);
  }

  async revokeJudgeCode(tokenHash: string): Promise<void> {
    this.judgeRecords.set(tokenHash, { revoked: true });
  }

  async checkAndConsume({ tokenHash, tier, dailyLimit, ip, now = new Date() }: QuotaCheckInput): Promise<QuotaCheckResult> {
    const day = getTodayKey(now);
    const minute = getMinuteKey(now);
    const ipHash = sha256Hex(`${this.config.ipHashSalt}:${ip || "unknown"}`);

    const tokenDayKey = `TOKEN#${tokenHash}#${day}`;
    const tokenMinKey = `TOKENMIN#${tokenHash}#${minute}`;

    if (tier === "judge") {
      const tokenMinUsed = (this.counts.get(tokenMinKey) || 0) + 1;
      const tokenDayUsed = (this.counts.get(tokenDayKey) || 0) + 1;
      if (tokenMinUsed > this.config.judgePerMinuteLimit) {
        return { allowed: false, status: 429, code: "rate-limited", retryable: true, retryAfter: 60, error: "Too many requests right now. Please try again in a minute." };
      }
      if (tokenDayUsed > dailyLimit) {
        return { allowed: false, status: 429, code: "quota-exceeded", retryable: false, retryAfter: secondsUntilNextUtcDay(now), error: `You have used today's ${dailyLimit} checks. Please try again tomorrow.` };
      }
      this.counts.set(tokenDayKey, tokenDayUsed);
      this.counts.set(tokenMinKey, tokenMinUsed);
      return { allowed: true, remaining: Math.max(0, dailyLimit - tokenDayUsed), tier };
    }

    if (!this.registeredDevices.has(tokenHash)) {
      const newDevKey = `NEWDEV#${ipHash}#${day}`;
      const newDevCount = (this.counts.get(newDevKey) || 0) + 1;
      if (newDevCount > this.config.maxNewDevicesPerIpPerDay) {
        return {
          allowed: false,
          status: 429,
          code: "rate-limited",
          retryable: true,
          retryAfter: secondsUntilNextUtcDay(now),
          error: "Too many new devices registered from this network today. Please try again tomorrow."
        };
      }
      this.counts.set(newDevKey, newDevCount);
      this.registeredDevices.add(tokenHash);
    }

    const globalKey = `GLOBAL#${day}`;
    const ipMinKey = `IPMIN#${ipHash}#${minute}`;
    const ipDayKey = `IPDAY#${ipHash}#${day}`;

    const tokenDayUsed = (this.counts.get(tokenDayKey) || 0) + 1;
    const ipMinUsed = (this.counts.get(ipMinKey) || 0) + 1;
    const ipDayUsed = (this.counts.get(ipDayKey) || 0) + 1;
    const globalUsed = (this.counts.get(globalKey) || 0) + 1;

    if (ipMinUsed > this.config.ipPerMinuteLimit) {
      return { allowed: false, status: 429, code: "rate-limited", retryable: true, retryAfter: 60, error: "Too many requests from this network. Please wait a minute and try again." };
    }
    if (ipDayUsed > this.config.ipDailyLimit) {
      return { allowed: false, status: 429, code: "quota-exceeded", retryable: false, retryAfter: secondsUntilNextUtcDay(now), error: "Daily network limit reached. Please try again tomorrow." };
    }
    if (tokenDayUsed > dailyLimit) {
      return { allowed: false, status: 429, code: "quota-exceeded", retryable: false, retryAfter: secondsUntilNextUtcDay(now), error: `You have used today's ${dailyLimit} checks. Please try again tomorrow.` };
    }
    if (globalUsed > this.config.globalDailyLimit) {
      return { allowed: false, status: 429, code: "global-cap-reached", retryable: false, retryAfter: secondsUntilNextUtcDay(now), error: "The service is busy today. Please try again tomorrow." };
    }

    this.counts.set(tokenDayKey, tokenDayUsed);
    this.counts.set(ipMinKey, ipMinUsed);
    this.counts.set(ipDayKey, ipDayUsed);
    this.counts.set(globalKey, globalUsed);
    return { allowed: true, remaining: Math.max(0, dailyLimit - tokenDayUsed), tier };
  }
}

export class DynamoQuotaStore implements QuotaStore {
  private readonly config: QuotaConfig;
  private docClient: DynamoDBDocumentClient | null = null;

  constructor(config: QuotaConfig) {
    this.config = config;
  }

  private async getClient(): Promise<DynamoDBDocumentClient> {
    if (this.docClient) return this.docClient;
    const { DynamoDBClient } = await import("@aws-sdk/client-dynamodb");
    const { DynamoDBDocumentClient } = await import("@aws-sdk/lib-dynamodb");
    this.docClient = DynamoDBDocumentClient.from(new DynamoDBClient({ region: this.config.awsRegion }));
    return this.docClient;
  }

  // Strictly requires a pre-provisioned DynamoDB item; unknown or revoked codes always fail with 401.
  async isJudgeCodeActive(tokenHash: string, signal?: AbortSignal): Promise<boolean> {
    const { GetCommand } = await import("@aws-sdk/lib-dynamodb");
    const client = await this.getClient();
    const res = await client.send(
      new GetCommand({ TableName: this.config.tableName, Key: { pk: `JUDGE#${tokenHash}` } }), { abortSignal: signal }
    );
    const item = res.Item as Record<string, unknown> | undefined;
    return Boolean(item && item.tier === "judge" && item.revoked !== true);
  }

  async revokeJudgeCode(tokenHash: string): Promise<void> {
    const { PutCommand } = await import("@aws-sdk/lib-dynamodb");
    const client = await this.getClient();
    await client.send(
      new PutCommand({
        TableName: this.config.tableName,
        Item: { pk: `JUDGE#${tokenHash}`, tier: "judge", revoked: true, updatedAt: new Date().toISOString() }
      })
    );
  }

  private async incrementCounter(pk: string, ttlSeconds: number, signal?: AbortSignal): Promise<number> {
    const { UpdateCommand } = await import("@aws-sdk/lib-dynamodb");
    const client = await this.getClient();
    const ttl = Math.floor(Date.now() / 1000) + ttlSeconds;
    const res = await client.send(
      new UpdateCommand({
        TableName: this.config.tableName,
        Key: { pk },
        UpdateExpression: "ADD reqCount :inc SET expiresAt = if_not_exists(expiresAt, :ttl)",
        ExpressionAttributeValues: { ":inc": 1, ":ttl": ttl },
        ReturnValues: "UPDATED_NEW"
      }), { abortSignal: signal }
    );
    const attrs = res.Attributes as Record<string, unknown> | undefined;
    return Number(attrs?.reqCount || 1);
  }

  private async ensureDeviceRegistered(tokenHash: string, ipHash: string, day: string, signal?: AbortSignal): Promise<boolean> {
    const { GetCommand, PutCommand } = await import("@aws-sdk/lib-dynamodb");
    const client = await this.getClient();
    const pk = `DEVICE#${tokenHash}`;
    const existing = await client.send(new GetCommand({ TableName: this.config.tableName, Key: { pk } }), { abortSignal: signal });
    if (existing.Item) return true;

    const newDevCount = await this.incrementCounter(`NEWDEV#${ipHash}#${day}`, 60 * 60 * 48, signal);
    if (newDevCount > this.config.maxNewDevicesPerIpPerDay) return false;

    try {
      await client.send(
        new PutCommand({
          TableName: this.config.tableName,
          Item: { pk, tier: "device", createdAt: new Date().toISOString() },
          ConditionExpression: "attribute_not_exists(pk)"
        }), { abortSignal: signal }
      );
    } catch (error) {
      if (!(error instanceof Error && error.name === "ConditionalCheckFailedException")) throw error;
    }
    return true;
  }

  async checkAndConsume({ tokenHash, tier, dailyLimit, ip, signal, now = new Date() }: QuotaCheckInput): Promise<QuotaCheckResult> {
    const day = getTodayKey(now);
    const minute = getMinuteKey(now);
    const ipHash = sha256Hex(`${this.config.ipHashSalt}:${ip || "unknown"}`);

    if (tier === "judge") {
      const [tokenDayUsed, tokenMinUsed] = await Promise.all([
        this.incrementCounter(`TOKEN#${tokenHash}#${day}`, 60 * 60 * 48, signal),
        this.incrementCounter(`TOKENMIN#${tokenHash}#${minute}`, 180, signal)
      ]);
      if (tokenMinUsed > this.config.judgePerMinuteLimit) {
        return { allowed: false, status: 429, code: "rate-limited", retryable: true, retryAfter: 60, error: "Too many requests right now. Please try again in a minute." };
      }
      if (tokenDayUsed > dailyLimit) {
        return { allowed: false, status: 429, code: "quota-exceeded", retryable: false, retryAfter: secondsUntilNextUtcDay(now), error: `You have used today's ${dailyLimit} checks. Please try again tomorrow.` };
      }
      return { allowed: true, remaining: Math.max(0, dailyLimit - tokenDayUsed), tier };
    }

    const registered = await this.ensureDeviceRegistered(tokenHash, ipHash, day, signal);
    if (!registered) {
      return {
        allowed: false,
        status: 429,
        code: "rate-limited",
        retryable: true,
        retryAfter: secondsUntilNextUtcDay(now),
        error: "Too many new devices registered from this network today. Please try again tomorrow."
      };
    }

    const [tokenDayUsed, globalUsed, ipMinUsed, ipDayUsed] = await Promise.all([
      this.incrementCounter(`TOKEN#${tokenHash}#${day}`, 60 * 60 * 48, signal),
      this.incrementCounter(`GLOBAL#${day}`, 60 * 60 * 48, signal),
      this.incrementCounter(`IPMIN#${ipHash}#${minute}`, 180, signal),
      this.incrementCounter(`IPDAY#${ipHash}#${day}`, 60 * 60 * 48, signal)
    ]);

    if (ipMinUsed > this.config.ipPerMinuteLimit) {
      return { allowed: false, status: 429, code: "rate-limited", retryable: true, retryAfter: 60, error: "Too many requests from this network. Please wait a minute and try again." };
    }
    if (ipDayUsed > this.config.ipDailyLimit) {
      return { allowed: false, status: 429, code: "quota-exceeded", retryable: false, retryAfter: secondsUntilNextUtcDay(now), error: "Daily network limit reached. Please try again tomorrow." };
    }
    if (tokenDayUsed > dailyLimit) {
      return { allowed: false, status: 429, code: "quota-exceeded", retryable: false, retryAfter: secondsUntilNextUtcDay(now), error: `You have used today's ${dailyLimit} checks. Please try again tomorrow.` };
    }
    if (globalUsed > this.config.globalDailyLimit) {
      return { allowed: false, status: 429, code: "global-cap-reached", retryable: false, retryAfter: secondsUntilNextUtcDay(now), error: "The service is busy today. Please try again tomorrow." };
    }

    return { allowed: true, remaining: Math.max(0, dailyLimit - tokenDayUsed), tier };
  }
}

export function createQuotaStore(config: QuotaConfig): QuotaStore {
  return config.storageMode === "dynamodb" ? new DynamoQuotaStore(config) : new MemoryQuotaStore(config);
}
