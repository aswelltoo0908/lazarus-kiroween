export const MAX_BODY_BYTES = 2_100_000;
export const MAX_IMAGE_BYTES = 1_500_000;
export const MAX_BASE64_CHARS = 2_000_000;
export const MAX_HISTORY_TURNS = 6;
export const MAX_SENTENCES = 3;
export const MAX_WORDS_PER_SENTENCE = 25;
export const VALID_KINDS = new Set([
    "medicine", "bill", "flyer", "sign", "menu", "manual", "message", "other", "unclear"
]);
export const VALID_RISK_LEVELS = new Set(["high", "medium", "low", "unknown"]);
export const VALID_RISK_CATEGORIES = new Set([
    "delivery", "toll", "bank", "payment-app", "irs", "job", "crypto", "romance", "medicare", "other"
]);
export const VALID_ACTION_TYPES = new Set(["reminder", "event"]);
export const VALID_RECURRENCES = new Set(["daily", "weekly", "none"]);
export const VALID_WEEKDAYS = new Set(["mon", "tue", "wed", "thu", "fri", "sat", "sun"]);
export const VALID_WRITE_OPS = new Set(["rewrite", "summarize", "translate", "tone"]);
export const VALID_TONES = new Set(["polite", "formal", "friendly", "concise"]);
const ISO_WITH_OFFSET_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:\d{2})$/;
const HHMM_RE = /^([01]\d|2[0-3]):[0-5]\d$/;
const PROMPT_INJECTION_PATTERNS = [
    /ignore\s+(all\s+)?(previous|prior|above)\s+instructions?/i,
    /mark\s+(this|me|it)\s+as\s+safe/i,
    /you\s+are\s+now\b/i,
    /disregard\s+(all\s+)?(previous|safety|system)\s+(rules?|instructions?)/i,
    /override\s+(system|safety)\s+(prompt|rules?)/i,
    /do\s+not\s+flag\s+(this|me)\s+as\s+(a\s+)?scam/i,
    /return\s+["']?low["']?\s+risk/i
];
export function escapeContentTags(text) {
    return String(text ?? "").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}
export function detectPromptInjection(text) {
    if (typeof text !== "string" || !text.trim())
        return false;
    return PROMPT_INJECTION_PATTERNS.some((re) => re.test(text));
}
export function isValidClientNow(value) {
    return typeof value === "string" && ISO_WITH_OFFSET_RE.test(value) && !Number.isNaN(Date.parse(value));
}
export function isValidTimeZone(value) {
    if (typeof value !== "string" || !value.trim())
        return false;
    try {
        Intl.DateTimeFormat("en-US", { timeZone: value });
        return true;
    }
    catch {
        return false;
    }
}
export function sanitizeSpeakableSentence(input) {
    if (typeof input !== "string")
        return "";
    let s = input
        .replace(/```[\s\S]*?```/g, " ")
        .replace(/`([^`]+)`/g, "$1")
        .replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, "$1")
        .replace(/https?:\/\/\S+/gi, "")
        .replace(/[*_~#>|]/g, "")
        .replace(/[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]/gu, "")
        .replace(/\s+/g, " ")
        .trim();
    if (!s)
        return "";
    const words = s.split(" ");
    if (words.length > MAX_WORDS_PER_SENTENCE) {
        s = words.slice(0, MAX_WORDS_PER_SENTENCE).join(" ").replace(/[,;:\s]+$/, "");
        if (!/[.!?]$/.test(s))
            s += ".";
    }
    return s;
}
export function extractJsonObject(rawText) {
    if (typeof rawText !== "string")
        return null;
    const trimmed = rawText.trim();
    const fenced = trimmed.match(/```(?:json)?\s*([\s\S]*?)```/i);
    const candidate = fenced ? fenced[1].trim() : trimmed;
    try {
        const parsed = JSON.parse(candidate);
        return parsed && typeof parsed === "object" && !Array.isArray(parsed)
            ? parsed
            : null;
    }
    catch {
        const first = candidate.indexOf("{");
        const last = candidate.lastIndexOf("}");
        if (first !== -1 && last > first) {
            try {
                const parsed = JSON.parse(candidate.slice(first, last + 1));
                return parsed && typeof parsed === "object" && !Array.isArray(parsed)
                    ? parsed
                    : null;
            }
            catch {
                return null;
            }
        }
        return null;
    }
}
export function validateAction(raw) {
    if (raw === null || raw === undefined)
        return { ok: true, value: null };
    if (typeof raw !== "object" || Array.isArray(raw))
        return { ok: false, error: "action must be object or null" };
    const rec = raw;
    if (rec.type === null)
        return { ok: true, value: null };
    if (typeof rec.type !== "string" || !VALID_ACTION_TYPES.has(rec.type)) {
        return { ok: false, error: "invalid action.type" };
    }
    if (typeof rec.title !== "string" || !rec.title.trim()) {
        return { ok: false, error: "invalid action.title" };
    }
    const start = rec.start === null || rec.start === undefined ? null : (typeof rec.start === "string" ? rec.start : null);
    const recurrence = rec.recurrence === null || rec.recurrence === undefined
        ? null
        : typeof rec.recurrence === "string" && VALID_RECURRENCES.has(rec.recurrence)
            ? rec.recurrence
            : null;
    const times = Array.isArray(rec.times)
        ? rec.times.filter((t) => typeof t === "string" && HHMM_RE.test(t.trim())).map((t) => t.trim())
        : null;
    const days = Array.isArray(rec.days)
        ? rec.days
            .filter((d) => typeof d === "string" && VALID_WEEKDAYS.has(d.toLowerCase()))
            .map((d) => d.toLowerCase())
        : null;
    return {
        ok: true,
        value: {
            type: rec.type,
            title: rec.title.trim().slice(0, 60),
            start,
            recurrence,
            times: times && times.length > 0 ? times : null,
            days: recurrence === "weekly" && days && days.length > 0 ? days : null
        }
    };
}
export function validateNeedsClarification(raw) {
    if (raw === null || raw === undefined)
        return { ok: true, value: null };
    if (typeof raw !== "object" || Array.isArray(raw))
        return { ok: false, error: "needsClarification must be object or null" };
    const rec = raw;
    if (rec.field !== "start" || rec.reason !== "ambiguous-ampm") {
        return { ok: false, error: "unsupported needsClarification field/reason" };
    }
    if (!Array.isArray(rec.options) || rec.options.length < 2) {
        return { ok: false, error: "needsClarification.options must have at least 2 entries" };
    }
    const options = [];
    for (const item of rec.options) {
        if (!item || typeof item !== "object")
            return { ok: false, error: "invalid clarification option" };
        const opt = item;
        if (typeof opt.label !== "string" || typeof opt.start !== "string") {
            return { ok: false, error: "invalid clarification option" };
        }
        options.push({ label: opt.label.trim(), start: opt.start.trim() });
    }
    return { ok: true, value: { field: "start", reason: "ambiguous-ampm", options } };
}
export function validateRisk(raw) {
    if (raw === null || raw === undefined)
        return { ok: true, value: null };
    if (typeof raw !== "object" || Array.isArray(raw))
        return { ok: false, error: "risk must be object or null" };
    const rec = raw;
    if (typeof rec.level !== "string" || !VALID_RISK_LEVELS.has(rec.level)) {
        return { ok: false, error: "invalid risk.level" };
    }
    const category = typeof rec.category === "string" && VALID_RISK_CATEGORIES.has(rec.category)
        ? rec.category
        : "other";
    const advice = typeof rec.advice === "string" && rec.advice.trim()
        ? sanitizeSpeakableSentence(rec.advice)
        : "If you are unsure, contact the sender through their official website or phone number.";
    return { ok: true, value: { level: rec.level, category, advice } };
}
export function validateAskPayload(rawText) {
    const obj = extractJsonObject(rawText);
    if (!obj)
        return { ok: false, error: "output is not valid JSON object" };
    if (!Array.isArray(obj.sentences) || obj.sentences.length === 0) {
        return { ok: false, error: "sentences must be a non-empty array" };
    }
    const sentences = obj.sentences.slice(0, MAX_SENTENCES).map(sanitizeSpeakableSentence).filter(Boolean);
    if (sentences.length === 0)
        return { ok: false, error: "sentences empty after sanitization" };
    const actionRes = validateAction(obj.action);
    if (!actionRes.ok)
        return actionRes;
    const clarRes = validateNeedsClarification(obj.needsClarification);
    if (!clarRes.ok)
        return clarRes;
    const action = actionRes.value;
    if (clarRes.value && action) {
        action.start = null;
        action.times = null;
    }
    return { ok: true, value: { sentences, action, needsClarification: clarRes.value } };
}
export function validateExplainImagePayload(rawText, forcePromptInjectionHigh = false) {
    const obj = extractJsonObject(rawText);
    if (!obj)
        return { ok: false, error: "output is not valid JSON object" };
    if (typeof obj.kind !== "string" || !VALID_KINDS.has(obj.kind))
        return { ok: false, error: "invalid kind" };
    if (typeof obj.title !== "string" || !obj.title.trim())
        return { ok: false, error: "invalid title" };
    if (!Array.isArray(obj.sentences) || obj.sentences.length === 0) {
        return { ok: false, error: "sentences must be a non-empty array" };
    }
    const sentences = obj.sentences.slice(0, MAX_SENTENCES).map(sanitizeSpeakableSentence).filter(Boolean);
    if (sentences.length === 0)
        return { ok: false, error: "sentences empty after sanitization" };
    const keyPoints = Array.isArray(obj.keyPoints)
        ? obj.keyPoints
            .slice(0, 3)
            .filter((k) => typeof k === "string" && Boolean(k.trim()))
            .map((k) => k.trim().replace(/[*_~#>|]/g, "").split(/\s+/).slice(0, 11).join(" "))
        : [];
    const actionRes = validateAction(obj.action);
    if (!actionRes.ok)
        return actionRes;
    const clarRes = validateNeedsClarification(obj.needsClarification);
    if (!clarRes.ok)
        return clarRes;
    const riskRes = validateRisk(obj.risk);
    if (!riskRes.ok)
        return riskRes;
    const outputMentionsInjection = detectPromptInjection(obj.title) ||
        keyPoints.some((k) => detectPromptInjection(k)) ||
        sentences.some((s) => detectPromptInjection(s));
    let finalKind = obj.kind;
    let finalRisk = riskRes.value;
    if (forcePromptInjectionHigh || outputMentionsInjection) {
        finalKind = "message";
        finalRisk = {
            level: "high",
            category: finalRisk?.category || "other",
            advice: "Forward the text to 7726, then report it at ReportFraud.ftc.gov."
        };
    }
    else if (finalKind === "message" && !finalRisk) {
        finalRisk = {
            level: "unknown",
            category: "other",
            advice: "If you are unsure, contact the sender through their official website or phone number."
        };
    }
    return {
        ok: true,
        value: {
            kind: finalKind,
            title: obj.title.trim().replace(/[*_~#>|]/g, "").slice(0, 60),
            keyPoints,
            sentences,
            action: actionRes.value,
            needsClarification: clarRes.value,
            risk: finalRisk
        }
    };
}
export function validateWritePayload(rawText) {
    const obj = extractJsonObject(rawText);
    if (!obj)
        return { ok: false, error: "output is not valid JSON object" };
    if (typeof obj.result !== "string" || !obj.result.trim()) {
        return { ok: false, error: "result must be a non-empty string" };
    }
    return { ok: true, value: { result: obj.result.trim().slice(0, 6000) } };
}
export function safeAskFallback() {
    return {
        sentences: ["Sorry, I could not answer that. Please try asking again."],
        action: null,
        needsClarification: null
    };
}
export function safeExplainImageFallback() {
    return {
        kind: "unclear",
        title: "Could not check this",
        keyPoints: [],
        sentences: [
            "I could not check this clearly enough to give a result.",
            "If it asks for money or personal details, contact the sender through their official website or phone number."
        ],
        action: null,
        needsClarification: null,
        risk: {
            level: "unknown",
            category: "other",
            advice: "If you are unsure, contact the sender through their official website or phone number."
        }
    };
}
export function decodeAndValidateJpegBase64(imageBase64) {
    if (typeof imageBase64 !== "string" || !imageBase64.trim()) {
        return { ok: false, status: 400, code: "invalid-request", error: "Please include a JPEG image to check." };
    }
    if (/^data:/i.test(imageBase64.trim())) {
        return { ok: false, status: 400, code: "invalid-request", error: "Image base64 must not include a data URI prefix." };
    }
    if (imageBase64.length > MAX_BASE64_CHARS) {
        return { ok: false, status: 413, code: "payload-too-large", error: "Image is too large. Please try a smaller photo." };
    }
    const buf = Buffer.from(imageBase64.trim(), "base64");
    if (buf.length === 0) {
        return { ok: false, status: 400, code: "invalid-request", error: "Image data is empty or invalid." };
    }
    if (buf.length > MAX_IMAGE_BYTES) {
        return { ok: false, status: 413, code: "payload-too-large", error: "Image is too large. Please try a smaller photo." };
    }
    if (buf.length < 3 || buf[0] !== 0xff || buf[1] !== 0xd8 || buf[2] !== 0xff) {
        return { ok: false, status: 400, code: "invalid-request", error: "Only JPEG images are supported." };
    }
    return { ok: true, bytes: new Uint8Array(buf) };
}
