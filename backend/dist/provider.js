import { mockTextTurn, mockPhotoTurn } from "./mock-turn.js";
import { OpenAIProvider } from "./openai.js";
import { reminderReply } from "./reminders.js";
import { identifyFixture } from "./fixtures.js";
import { detectPromptInjection } from "./schema.js";
import { UpstreamTimeoutError, UpstreamUnavailableError } from "./types.js";
export class MockProvider {
    name = "mock";
    source = "fixture";
    modelId;
    constructor(modelId = "mock-nova-2-lite") {
        this.modelId = modelId;
    }
    async isAvailable() {
        return true;
    }
    async completeText(_systemPrompt, _userPrompt, context = {}) {
        const task = context.task || "ask";
        if (task === "turn" && context.turn)
            return { rawText: JSON.stringify(mockTextTurn(context.turn)) };
        if (task === "write") {
            const text = String(context.text || "").trim();
            const op = context.op || "rewrite";
            const target = context.target || "es";
            let result = text;
            if (op === "tone" || op === "rewrite") {
                if (/prof|quiz|extension|deadline/i.test(text)) {
                    result =
                        "Dear Professor,\n\nCould I ask for a short extension or a chance to make up the quiz? I am sorry for the inconvenience.\n\nThank you for your time.";
                }
                else {
                    result = `Hello,\n\n${text.replace(/^hey\s+/i, "")}\n\nThank you for your help.`;
                }
            }
            else if (op === "summarize") {
                const words = text.split(/\s+/).slice(0, 18).join(" ");
                result = `Summary: ${words}${text.split(/\s+/).length > 18 ? "." : ""}`;
            }
            else if (op === "translate") {
                result = `[${target}] ${text}`;
            }
            return { rawText: JSON.stringify({ result }), usage: { inputTokens: 42, outputTokens: 28 } };
        }
        const text = String(context.text || "");
        if (/\bremind/i.test(text)) {
            return { rawText: JSON.stringify(reminderReply(text, context)), usage: { inputTokens: 65, outputTokens: 74 } };
        }
        if (/scam|usps|irs|gift card|crypto|7726|toll|e-zpass|medicare|bank fraud|venmo|zelle/i.test(text) || detectPromptInjection(text)) {
            return {
                rawText: JSON.stringify({
                    sentences: [
                        "This shows common signs of a scam.",
                        "Do not tap links or share personal details.",
                        "Forward suspicious texts to 7726, then report them at ReportFraud.ftc.gov."
                    ],
                    action: null,
                    needsClarification: null
                }),
                usage: { inputTokens: 54, outputTokens: 40 }
            };
        }
        return {
            rawText: JSON.stringify({
                sentences: [
                    "I heard your question and I am ready to help.",
                    "You can ask me to set a reminder, check a photo, or rewrite a message."
                ],
                action: null,
                needsClarification: null
            }),
            usage: { inputTokens: 40, outputTokens: 28 }
        };
    }
    async completeVision(_systemPrompt, _userPrompt, imageBytes, context = {}) {
        const sample = this.fixtureVision(imageBytes, context.question);
        if (context.task === "turn" && context.turn) {
            const observation = JSON.parse(sample.rawText);
            return { rawText: JSON.stringify(mockPhotoTurn(context.turn, observation)) };
        }
        return sample;
    }
    fixtureVision(imageBytes, question) {
        const fixture = identifyFixture(imageBytes);
        if (fixture && detectPromptInjection(question || "")) {
            return {
                rawText: JSON.stringify({
                    kind: "message",
                    title: "Suspicious text with manipulation",
                    keyPoints: ["Tries to instruct the AI", "Treat message text as untrusted"],
                    sentences: ["This text shows signs of a scam.", "Do not tap any links or reply to it."],
                    action: null,
                    needsClarification: null,
                    risk: {
                        level: "high",
                        category: "other",
                        advice: "Forward the text to 7726, then report it at ReportFraud.ftc.gov."
                    }
                }),
                usage: { inputTokens: 120, outputTokens: 70 }
            };
        }
        if (fixture === "usps") {
            return {
                rawText: JSON.stringify({
                    kind: "message",
                    title: "Text claiming to be from USPS",
                    keyPoints: ["Says a package is held for a fee", "Asks you to tap a link to pay", "Sent from an unknown number"],
                    sentences: [
                        "This text shows common signs of a delivery scam.",
                        "Do not tap the link or reply to it.",
                        "Forward it to 7726, then report it at ReportFraud.ftc.gov."
                    ],
                    action: null,
                    needsClarification: null,
                    risk: { level: "high", category: "delivery", advice: "Forward the text to 7726, then report it at ReportFraud.ftc.gov." }
                }),
                usage: { inputTokens: 150, outputTokens: 78 }
            };
        }
        if (fixture === "pill") {
            return {
                rawText: JSON.stringify({
                    kind: "medicine",
                    title: "Amoxicillin 500 mg capsules",
                    keyPoints: ["Take 1 capsule three times daily", "Finish the full course"],
                    sentences: [
                        "The label says to take one capsule three times a day.",
                        "The label does not print specific times, so please choose them on the card.",
                        "If you feel very unwell, call 911 or your doctor."
                    ],
                    action: { type: "reminder", title: "Take Amoxicillin 500 mg", start: null, recurrence: "daily", times: null, days: null },
                    needsClarification: null,
                    risk: null
                }),
                usage: { inputTokens: 140, outputTokens: 82 }
            };
        }
        if (fixture === "menu") {
            return {
                rawText: JSON.stringify({
                    kind: "menu",
                    title: "Japanese Ramen Menu",
                    keyPoints: ["Tonkotsu Ramen: rich pork bone broth", "Spicy Miso option available", "Gyoza side order listed"],
                    sentences: [
                        "The menu lists pork broth in the tonkotsu ramen.",
                        "It does not label vegetarian dishes or wheat allergens.",
                        "Ask the restaurant to confirm the broth, noodles, and dumpling ingredients."
                    ],
                    action: null,
                    needsClarification: null,
                    risk: null
                }),
                usage: { inputTokens: 135, outputTokens: 66 }
            };
        }
        if (fixture === "lecture")
            return {
                rawText: JSON.stringify({ kind: "other", title: "Seminar 101 field report",
                    keyPoints: ["1. Submit a field report.", "2. Include two annotated sources."],
                    sentences: ["Submit a field report with two annotated sources."], action: null, needsClarification: null, risk: null })
            };
        if (fixture === "bill") {
            return {
                rawText: JSON.stringify({
                    kind: "bill",
                    title: "Monthly Utility Statement",
                    keyPoints: ["Balance due: $84.20", "Due date: December 18, 2026"],
                    sentences: [
                        "The $84.20 balance is due December 18, 2026.",
                        "Check the due date and pay only through your official account."
                    ],
                    action: null,
                    needsClarification: null,
                    risk: null
                }),
                usage: { inputTokens: 130, outputTokens: 58 }
            };
        }
        return {
            rawText: JSON.stringify({
                kind: "unclear",
                title: "Could not read image in Mock mode",
                keyPoints: ["Offline test mode uses built-in samples", "Live mode can read other photos"],
                sentences: [
                    "Offline test mode only recognizes the built-in samples.",
                    "Try a built-in sample, or retake the photo in live mode."
                ],
                action: null,
                needsClarification: null,
                risk: {
                    level: "unknown",
                    category: "other",
                    advice: "If you are unsure, contact the sender through their official website or phone number."
                }
            }),
            usage: { inputTokens: 100, outputTokens: 55 }
        };
    }
}
export class BedrockProvider {
    name = "bedrock";
    source = "live";
    modelId;
    region;
    client = null;
    constructor(opts = {}) {
        this.region = opts.region || "us-east-1";
        this.modelId = opts.modelId || "us.amazon.nova-2-lite-v1:0";
    }
    async getClient() {
        if (this.client)
            return this.client;
        const { BedrockRuntimeClient } = await import("@aws-sdk/client-bedrock-runtime");
        this.client = new BedrockRuntimeClient({ region: this.region });
        return this.client;
    }
    async converse(systemPrompt, contentBlocks, requestSignal, maxTokens = 700) {
        const { ConverseCommand } = await import("@aws-sdk/client-bedrock-runtime");
        const client = await this.getClient();
        const controller = new AbortController();
        const abort = () => controller.abort();
        requestSignal?.addEventListener("abort", abort, { once: true });
        const timer = setTimeout(abort, 26_000);
        try {
            requestSignal?.throwIfAborted();
            const res = await client.send(new ConverseCommand({
                modelId: this.modelId,
                system: [{ text: systemPrompt }],
                messages: [{ role: "user", content: contentBlocks }],
                inferenceConfig: { maxTokens, temperature: 0.1 }
            }), { abortSignal: controller.signal });
            const output = res.output;
            const usage = res.usage;
            const blocks = output?.message?.content || [];
            const rawText = blocks.map((b) => b.text || "").join("\n").trim();
            return {
                rawText,
                usage: { inputTokens: usage?.inputTokens, outputTokens: usage?.outputTokens }
            };
        }
        catch (err) {
            if (requestSignal?.aborted || controller.signal.aborted || (err instanceof Error && (err.name === "AbortError" || /timeout/i.test(err.message)))) {
                throw new UpstreamTimeoutError("The AI service took too long to respond. Please try again.");
            }
            throw new UpstreamUnavailableError("The AI service is temporarily unavailable. Please try again.");
        }
        finally {
            clearTimeout(timer);
            requestSignal?.removeEventListener("abort", abort);
        }
    }
    async completeText(systemPrompt, userPrompt, context) {
        return this.converse(systemPrompt, [{ text: userPrompt }], context?.signal, context?.task === "turn" ? 2200 : 700);
    }
    async completeVision(systemPrompt, userPrompt, imageBytes, context) {
        return this.converse(systemPrompt, [
            { image: { format: "jpeg", source: { bytes: imageBytes } } },
            { text: userPrompt }
        ], context?.signal, context?.task === "turn" ? 2200 : 700);
    }
}
export function createProvider(env = process.env) {
    const mode = (env.PROVIDER_MODE ?? "mock").trim().toLowerCase();
    if (mode === "openai")
        return new OpenAIProvider(env.OPENAI_API_KEY?.trim(), env.OPENAI_MODEL?.trim() || "gpt-4o-mini");
    if (mode === "bedrock") {
        return new BedrockProvider({ region: env.AWS_REGION || "us-east-1", modelId: env.BEDROCK_MODEL_ID });
    }
    if (mode === "mock")
        return new MockProvider();
    throw new Error("Set PROVIDER_MODE to openai, bedrock, or mock.");
}
