import type { TurnInput } from "./turn.js";

export type ActionType = "reminder" | "event";
export type RecurrenceType = "daily" | "weekly" | "none" | null;
export type Weekday = "mon" | "tue" | "wed" | "thu" | "fri" | "sat" | "sun";

export interface LazarusAction {
  type: ActionType;
  title: string;
  start: string | null;
  recurrence: RecurrenceType;
  times: string[] | null;
  days: Weekday[] | null;
}

export interface ClarificationOption {
  label: string;
  start: string;
}

export interface NeedsClarification {
  field: "start";
  reason: "ambiguous-ampm";
  options: ClarificationOption[];
}

export type ImageKind =
  | "medicine"
  | "bill"
  | "flyer"
  | "sign"
  | "menu"
  | "manual"
  | "message"
  | "other"
  | "unclear";

export type RiskLevel = "high" | "medium" | "low" | "unknown";
export type RiskCategory =
  | "delivery"
  | "toll"
  | "bank"
  | "payment-app"
  | "irs"
  | "job"
  | "crypto"
  | "romance"
  | "medicare"
  | "other";

export interface RiskAssessment {
  level: RiskLevel;
  category: RiskCategory;
  advice: string;
}

export interface AskPayload {
  sentences: string[];
  action: LazarusAction | null;
  needsClarification: NeedsClarification | null;
}

export interface ExplainImagePayload {
  kind: ImageKind;
  title: string;
  keyPoints: string[];
  sentences: string[];
  action: LazarusAction | null;
  needsClarification: NeedsClarification | null;
  risk: RiskAssessment | null;
}

export interface WritePayload {
  result: string;
}

export interface ProviderUsage {
  inputTokens?: number;
  outputTokens?: number;
}

export interface ProviderResult {
  rawText: string;
  usage?: ProviderUsage;
}

export interface ProviderContext {
  signal?: AbortSignal;
  task?: "ask" | "explain-image" | "write" | "turn";
  turn?: TurnInput;
  text?: string;
  question?: string | null;
  clientNow?: string;
  timeZone?: string;
  locale?: string;
  op?: string;
  tone?: string;
  target?: string;
}

export interface ModelProvider {
  name: string;
  source: "live" | "fixture";
  modelId: string;
  isAvailable?: (signal?: AbortSignal) => Promise<boolean>;
  completeText(systemPrompt: string, userPrompt: string, context?: ProviderContext): Promise<ProviderResult>;
  completeVision(systemPrompt: string, userPrompt: string, imageBytes: Uint8Array, context?: ProviderContext): Promise<ProviderResult>;
}

export interface QuotaConfig {
  storageMode: string;
  tableName: string;
  awsRegion: string;
  ipHashSalt: string;
  buildSha: string;
  standardDailyLimit: number;
  maxNewDevicesPerIpPerDay: number;
  judgeDailyLimit: number;
  judgePerMinuteLimit: number;
  globalDailyLimit: number;
  ipPerMinuteLimit: number;
  ipDailyLimit: number;
  judgeCodes: Set<string>;
}

export interface QuotaCheckInput {
  signal?: AbortSignal;
  tokenHash: string;
  tier: "device" | "judge";
  dailyLimit: number;
  ip: string;
  now?: Date;
}

export interface QuotaCheckResult {
  allowed: boolean;
  status?: number;
  code?: string;
  retryable?: boolean;
  retryAfter?: number;
  error?: string;
  remaining?: number;
  tier?: "device" | "judge";
}

export interface QuotaStore {
  isJudgeCodeActive(tokenHash: string, signal?: AbortSignal): Promise<boolean>;
  revokeJudgeCode?(tokenHash: string): Promise<void>;
  checkAndConsume(input: QuotaCheckInput): Promise<QuotaCheckResult>;
}

export interface HttpRequest {
  method?: string;
  path?: string;
  headers?: Record<string, string | undefined>;
  bodyText?: string;
  ip?: string;
}

export interface HttpResponse {
  statusCode: number;
  headers: Record<string, string>;
  body: string;
}

export class UpstreamUnavailableError extends Error {
  readonly code = "upstream-unavailable";
  constructor(message = "Model service is temporarily unavailable.", readonly retryable = true) {
    super(message);
    this.name = "UpstreamUnavailableError";
  }
}

export class UpstreamTimeoutError extends Error {
  readonly code = "timeout";
  constructor(message = "Model request timed out.") {
    super(message);
    this.name = "UpstreamTimeoutError";
  }
}
