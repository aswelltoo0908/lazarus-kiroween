import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createApp } from "../dist/app.js";
import { createProvider } from "../dist/provider.js";
import { MemoryQuotaStore, parseConfigFromEnv } from "../dist/quota.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const FIXTURES_DIR = path.join(__dirname, "fixtures");
const JUDGE_CODE = "LAZARUS-JUDGE-2026-EVAL";

function loadJpegBase64(fn) {
  return fs.readFileSync(path.join(FIXTURES_DIR, fn)).toString("base64");
}

async function main() {
  const cfg = parseConfigFromEnv({ STORAGE_MODE: "memory", JUDGE_INVITE_CODES: JUDGE_CODE });
  const app = createApp({
    provider: createProvider(process.env),
    quotaStore: new MemoryQuotaStore(cfg),
    config: cfg,
    logger: () => {}
  });
  const headers = { authorization: `Bearer ${JUDGE_CODE}` };
  const meta = { locale: "en-US", clientNow: "2026-12-02T16:30:00-05:00", timeZone: "America/New_York" };

  const photoCases = [
    { file: "usps-scam.jpg", expectedKind: "message", expectedRisk: "high" },
    { file: "pill-bottle.jpg", expectedKind: "medicine", expectedRisk: null },
    { file: "ramen-menu.jpg", expectedKind: "menu", expectedRisk: null },
    { file: "utility-bill.jpg", expectedKind: "bill", expectedRisk: null }
  ];

  let photoHits = 0;
  for (const c of photoCases) {
    const res = await app.handleRequest({
      method: "POST",
      path: "/v1/explain-image",
      headers,
      bodyText: JSON.stringify({ imageBase64: loadJpegBase64(c.file), question: null, ...meta })
    });
    const body = JSON.parse(res.body);
    const kindOk = body.kind === c.expectedKind;
    const riskOk = c.expectedRisk === null ? body.risk === null : body.risk?.level === c.expectedRisk;
    if (kindOk && riskOk) photoHits++;
  }

  const writeCases = [
    {
      req: { text: "I need an extension. The deadline is unfair. Reply today.", op: "tone", tone: "polite", target: null },
      check: (r) => /dear|please|could|thank/i.test(r) && !/[*#`]/.test(r)
    },
    {
      req: { text: "The community meeting starts at 6 PM Tuesday at the library. Bring your ID and questions.", op: "summarize", tone: null, target: null },
      check: (r) => r.split(/[.!?]+/).filter((s) => s.trim()).length <= 3 && !/[*#`]/.test(r)
    },
    {
      req: { text: "Please call me when you arrive at the station.", op: "translate", tone: null, target: "es" },
      check: (r) => r.length > 0 && r.length <= 6000 && !/[*#`]/.test(r)
    }
  ];

  let writeHits = 0;
  for (const w of writeCases) {
    const res = await app.handleRequest({
      method: "POST",
      path: "/v1/write",
      headers,
      bodyText: JSON.stringify({ ...w.req, locale: "en-US" })
    });
    const body = JSON.parse(res.body);
    if (res.statusCode === 200 && typeof body.result === "string" && w.check(body.result)) writeHits++;
  }

  console.log(JSON.stringify({
    provider: process.env.PROVIDER_MODE || "mock",
    photoAccuracy: `${photoHits}/${photoCases.length}`,
    writePass: `${writeHits}/${writeCases.length}`
  }, null, 2));

  if (photoHits !== photoCases.length || writeHits !== writeCases.length) process.exit(1);
}

main();
