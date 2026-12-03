import { fixtureImages } from "./fixtures.js";

export function renderDemoHtml(): string {
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Lazarus Live Demo — Cloud Brain for Legacy Phones</title>
  <style>
    :root {
      --bg: #0f172a;
      --ink: #0f172a;
      --line: #e2e8f0;
      --accent: #2563eb;
      --high-bg: #fef2f2; --high-border: #dc2626; --high-ink: #991b1b;
      --med-bg: #fffbeb; --med-border: #d97706; --med-ink: #92400e;
      --low-bg: #ecfdf5; --low-border: #059669; --low-ink: #065f46;
      --unk-bg: #f1f5f9; --unk-border: #64748b; --unk-ink: #334155;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: linear-gradient(160deg, #0b1120 0%, #1e293b 100%);
      color: #f8fafc;
      min-height: 100vh;
      padding: 28px 16px 48px;
    }
    .page {
      max-width: 1120px;
      margin: 0 auto;
      display: grid;
      grid-template-columns: 405px 1fr;
      gap: 28px;
      align-items: start;
    }
    @media (max-width: 920px) {
      .page { grid-template-columns: 1fr; justify-items: center; }
    }
    /* Generic 375x667 Phone Frame */
    .phone-bezel {
      width: 403px;
      background: #020617;
      border-radius: 36px;
      padding: 18px 14px 24px;
      border: 2px solid #334155;
      box-shadow: 0 24px 60px rgba(0, 0, 0, 0.55);
    }
    .phone-speaker { width: 56px; height: 5px; border-radius: 99px; background: #334155; margin: 0 auto 12px; }
    .phone-screen {
      width: 375px;
      height: 667px;
      background: #f8fafc;
      color: var(--ink);
      border-radius: 12px;
      overflow: hidden;
      display: flex;
      flex-direction: column;
    }
    .phone-home { width: 44px; height: 44px; border-radius: 50%; border: 2px solid #475569; margin: 14px auto 0; }
    .app-header {
      background: #0f172a; color: #fff; padding: 12px 14px;
      display: flex; justify-content: space-between; align-items: center;
    }
    .app-header h1 { margin: 0; font-size: 16px; }
    .badge { font-size: 11px; background: #1d4ed8; color: #e0f2fe; padding: 3px 8px; border-radius: 999px; font-weight: 600; }
    .fixture-tag {
      display: inline-block; font-size: 11px; font-weight: 700;
      background: #fef3c7; color: #92400e; padding: 2px 7px; border-radius: 999px; margin-bottom: 6px;
    }
    .tabs { display: grid; grid-template-columns: repeat(3, 1fr); background: #e2e8f0; padding: 4px; gap: 4px; }
    .tab-btn { border: 0; background: transparent; padding: 8px 6px; font-size: 13px; font-weight: 600; color: #334155; border-radius: 8px; cursor: pointer; }
    .tab-btn.active { background: #fff; color: #0f172a; box-shadow: 0 1px 3px rgba(0, 0, 0, 0.12); }
    .screen-body { flex: 1; overflow-y: auto; padding: 12px 14px 16px; font-size: 14px; }
    .panel { display: none; }
    .panel.active { display: block; }
    .privacy-strip { background: #eff6ff; border: 1px solid #bfdbfe; color: #1e3a8a; font-size: 11.5px; padding: 7px 9px; border-radius: 8px; margin-bottom: 10px; line-height: 1.35; }
    label.field-label { display: block; font-size: 12px; font-weight: 700; color: #334155; margin: 8px 0 4px; }
    textarea, input[type="text"], select {
      width: 100%; border: 1px solid #cbd5e1; border-radius: 8px; padding: 8px 10px;
      font-size: 13.5px; font-family: inherit; background: #fff; color: var(--ink);
    }
    textarea { resize: vertical; min-height: 70px; }
    .preset-row { display: flex; flex-wrap: wrap; gap: 6px; margin: 8px 0; }
    .chip { border: 1px solid #cbd5e1; background: #fff; color: #1e293b; padding: 5px 8px; border-radius: 999px; font-size: 11.5px; font-weight: 600; cursor: pointer; }
    .chip:hover { border-color: var(--accent); color: var(--accent); }
    .btn-primary { width: 100%; margin-top: 8px; background: var(--accent); color: #fff; border: 0; border-radius: 10px; padding: 10px 12px; font-size: 14px; font-weight: 700; cursor: pointer; }
    .btn-primary:disabled { opacity: 0.55; cursor: not-allowed; }
    .btn-secondary { background: #e2e8f0; color: #0f172a; border: 0; border-radius: 8px; padding: 7px 10px; font-size: 12.5px; font-weight: 600; cursor: pointer; }
    .result-card { margin-top: 12px; background: #fff; border: 1px solid var(--line); border-radius: 12px; padding: 11px 12px; box-shadow: 0 2px 6px rgba(15, 23, 42, 0.06); }
    .risk-banner { border-radius: 9px; padding: 9px 10px; margin-bottom: 8px; border-left: 4px solid; font-size: 12.5px; line-height: 1.4; }
    .risk-high { background: var(--high-bg); border-color: var(--high-border); color: var(--high-ink); }
    .risk-medium { background: var(--med-bg); border-color: var(--med-border); color: var(--med-ink); }
    .risk-low { background: var(--low-bg); border-color: var(--low-border); color: var(--low-ink); }
    .risk-unknown { background: var(--unk-bg); border-color: var(--unk-border); color: var(--unk-ink); }
    .card-actions { display: flex; gap: 8px; margin-top: 8px; flex-wrap: wrap; }
    .confirm-box { margin-top: 10px; padding: 9px 10px; background: #f8fafc; border: 1px dashed #94a3b8; border-radius: 9px; font-size: 12.5px; }
    .preview-box { margin-top: 8px; padding: 8px; background: #f1f5f9; border-radius: 8px; font-size: 12px; color: #334155; text-align: center; }
    .preview-box img { max-width: 100%; max-height: 130px; border-radius: 6px; display: block; margin: 0 auto 6px; }
    .info-col { display: flex; flex-direction: column; gap: 18px; }
    .info-card { background: rgba(30, 41, 59, 0.88); border: 1px solid #334155; border-radius: 16px; padding: 18px 20px; }
    .info-card h2 { margin: 0 0 8px; font-size: 18px; }
    .info-card p { margin: 0 0 10px; color: #cbd5e1; font-size: 14px; line-height: 1.5; }
    .token-row { display: flex; gap: 8px; flex-wrap: wrap; }
    .token-row input { flex: 1; min-width: 210px; }
    .status-line { font-size: 12.5px; color: #93c5fd; margin-top: 8px; }
    .video-slot { border: 1.5px dashed #475569; border-radius: 12px; padding: 18px; text-align: center; color: #94a3b8; font-size: 13.5px; background: rgba(15, 23, 42, 0.55); }
    ul.kp { margin: 6px 0; padding-left: 18px; font-size: 13px; color: #334155; }
    ul.kp li { margin-bottom: 3px; }
  </style>
</head>
<body>
  <div class="page">
    <div class="phone-bezel" aria-label="Lazarus 375 by 667 mobile demo frame">
      <div class="phone-speaker"></div>
      <div class="phone-screen">
        <div class="app-header">
          <h1>Lazarus</h1>
          <span class="badge" id="modeBadge">Checking API...</span>
        </div>

        <div class="tabs" role="tablist">
          <button class="tab-btn active" data-tab="visual" role="tab">Visual</button>
          <button class="tab-btn" data-tab="voice" role="tab">Voice</button>
          <button class="tab-btn" data-tab="writing" role="tab">Writing</button>
        </div>

        <div class="screen-body">
          <div class="privacy-strip">
            Lazarus only reads or uploads when you tap. Our server never stores your text or photos.
          </div>

          <section class="panel active" id="panel-visual">
            <label class="field-label">Quick Synthetic Samples</label>
            <div class="preset-row">
              <button class="chip" data-visual-preset="usps">Fake USPS Scam SMS</button>
              <button class="chip" data-visual-preset="pill">Amoxicillin Pill Bottle</button>
              <button class="chip" data-visual-preset="menu">Foreign Menu</button>
            </div>

            <label class="field-label" for="imgFile">Or Choose Photo / Screenshot</label>
            <input id="imgFile" type="file" accept="image/*" />

            <div class="preview-box" id="visualPreview">
              Pick a sample or choose an image, then tap <strong>Send for Analysis</strong>.
            </div>

            <label class="field-label" for="visualQuestion">Optional Question</label>
            <input id="visualQuestion" type="text" placeholder="Leave blank or ask a question..." />

            <button class="btn-primary" id="btnSendVisual" disabled>Send for Analysis</button>
            <div id="visualResult"></div>
          </section>

          <section class="panel" id="panel-voice">
            <label class="field-label">Try Grandpa Joe's Reminder</label>
            <div class="preset-row">
              <button class="chip" data-voice-preset="Remind me every day at 8 to take my pills">Daily pill at 8 (ambiguous)</button>
              <button class="chip" data-voice-preset="I got a text saying my USPS package is on hold and needs a $3 fee">Ask about USPS text</button>
            </div>
            <label class="field-label" for="voiceInput">Ask Lazarus (English)</label>
            <textarea id="voiceInput" placeholder="Type or speak a request..."></textarea>
            <button class="btn-primary" id="btnSendVoice">Ask Lazarus</button>
            <div id="voiceResult"></div>
          </section>

          <section class="panel" id="panel-writing">
            <label class="field-label">Try Maya's Email Rewrite</label>
            <div class="preset-row">
              <button class="chip" data-write-preset="I need an extension. The deadline is unfair. Reply today.">Blunt email to professor</button>
            </div>
            <label class="field-label" for="writeInput">Text to Transform</label>
            <textarea id="writeInput" placeholder="Paste text here..."></textarea>
            <label class="field-label" for="writeOp">Operation</label>
            <select id="writeOp">
              <option value="tone">Change Tone — More Polite</option>
              <option value="rewrite">Rewrite Clearly</option>
              <option value="summarize">Summarize</option>
              <option value="translate">Translate to Spanish (es)</option>
            </select>
            <button class="btn-primary" id="btnSendWrite">Transform Text</button>
            <div id="writeResult"></div>
          </section>
        </div>
      </div>
      <div class="phone-home" aria-hidden="true"></div>
    </div>

    <div class="info-col">
      <div class="info-card">
        <h2>Judge Access &amp; Live Backend</h2>
        <p>
          This 375&times;667 web app calls the exact same <code>/v1/*</code> endpoints used by our iOS 12 app on a 2014 iPhone 6.
          A local <code>dev_&lt;uuid&gt;</code> token is generated automatically (50 req/day), or enter a judge invite code below.
        </p>
        <div class="token-row">
          <input id="tokenInput" type="text" placeholder="Enter Judge Invite Code (e.g. LAZARUS-JUDGE-2026-DEMO)" />
          <button class="btn-secondary" id="btnSaveToken">Apply Token</button>
          <button class="btn-secondary" id="btnResetToken">Use Auto Device Token</button>
        </div>
        <div class="status-line" id="tokenStatus"></div>
      </div>

      <div class="info-card">
        <h2>How iOS 12 Entry Points Connect to One Cloud Brain</h2>
        <p>
          Thin client on iPhone 6 (iOS 12.5.7): speech, TTS, ImageIO downscaling, and EventKit stay on-device; reasoning and safety checks run on AWS Lambda + Amazon Bedrock.
        </p>
        <svg viewBox="0 0 640 170" width="100%" role="img" aria-label="Lazarus iOS 12 system entry diagram">
          <rect x="8" y="14" width="185" height="60" rx="10" fill="#1d4ed8" />
          <text x="100" y="39" text-anchor="middle" fill="#fff" font-size="13" font-weight="700">Main iOS 12 App</text>
          <text x="100" y="58" text-anchor="middle" fill="#dbeafe" font-size="11">Voice + Camera / Photo Library</text>
          <rect x="8" y="96" width="185" height="60" rx="10" fill="#0f766e" />
          <text x="100" y="121" text-anchor="middle" fill="#fff" font-size="13" font-weight="700">Writing Tools Entry</text>
          <text x="100" y="140" text-anchor="middle" fill="#ccfbf1" font-size="11">iOS 12 Share Menu / App Paste</text>
          <line x1="193" y1="44" x2="255" y2="85" stroke="#94a3b8" stroke-width="2" />
          <line x1="193" y1="126" x2="255" y2="85" stroke="#94a3b8" stroke-width="2" />
          <rect x="255" y="52" width="160" height="66" rx="10" fill="#334155" stroke="#64748b" />
          <text x="335" y="79" text-anchor="middle" fill="#fff" font-size="13" font-weight="700">AWS Lambda /v1/*</text>
          <text x="335" y="99" text-anchor="middle" fill="#cbd5e1" font-size="11">Schema + Safety + Quotas</text>
          <line x1="415" y1="85" x2="465" y2="85" stroke="#94a3b8" stroke-width="2" />
          <rect x="465" y="52" width="165" height="66" rx="10" fill="#4338ca" />
          <text x="547" y="79" text-anchor="middle" fill="#fff" font-size="13" font-weight="700">Amazon Bedrock</text>
          <text x="547" y="99" text-anchor="middle" fill="#e0e7ff" font-size="11">Nova 2 Lite (Multimodal)</text>
        </svg>
      </div>

      <div class="info-card">
        <h2>Real iPhone 6 (iOS 12.5.7) Device Clip (&lt;20s)</h2>
        <div class="video-slot" id="deviceClipSlot">
          Real hardware clip slot: embed our &lt;20s iPhone 6 recording showing Share Menu / EventKit Reminder creation once finalized.
        </div>
      </div>
    </div>
  </div>

  <script>
    (function () {
      var STORAGE_KEY = "lazarus_demo_token";
      function genDevToken() {
        var id = crypto.randomUUID
          ? crypto.randomUUID().toLowerCase()
          : "00000000-0000-4000-8000-" + Date.now().toString(16).padStart(12, "0").slice(-12);
        return "dev_" + id;
      }
      function getToken() {
        var t = localStorage.getItem(STORAGE_KEY);
        if (!t) {
          t = genDevToken();
          localStorage.setItem(STORAGE_KEY, t);
        }
        return t;
      }
      function updateTokenUI() {
        var t = getToken();
        document.getElementById("tokenInput").value = t;
        var isJudge = !t.startsWith("dev_");
        document.getElementById("tokenStatus").textContent = isJudge
          ? "Active token: Judge Invite Code (high non-expiring quota)"
          : "Active token: Auto-generated device token (" + t.slice(0, 14) + "..., 50 req/day)";
      }

      function clientMeta() {
        var now = new Date();
        var pad = function (n) { return String(Math.abs(n)).padStart(2, "0"); };
        var off = -now.getTimezoneOffset();
        var sign = off >= 0 ? "+" : "-";
        var hh = pad(Math.floor(Math.abs(off) / 60));
        var mm = pad(Math.abs(off) % 60);
        var iso = now.getFullYear() + "-" + pad(now.getMonth() + 1) + "-" + pad(now.getDate())
          + "T" + pad(now.getHours()) + ":" + pad(now.getMinutes()) + ":" + pad(now.getSeconds()) + sign + hh + ":" + mm;
        return {
          locale: "en-US",
          clientNow: iso,
          timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone || "America/New_York"
        };
      }

      function speak(text) {
        if (!window.speechSynthesis || !text) return;
        window.speechSynthesis.cancel();
        var u = new SpeechSynthesisUtterance(text);
        u.lang = "en-US";
        window.speechSynthesis.speak(u);
      }

      async function apiPost(path, body) {
        var controller = new AbortController();
        var timer = setTimeout(function () { controller.abort(); }, 35000);
        try {
          var res = await fetch(path, {
            method: "POST",
            headers: { "Content-Type": "application/json", "Authorization": "Bearer " + getToken() },
            body: JSON.stringify(body),
            signal: controller.signal
          });
          var data = await res.json();
          if (!res.ok) throw new Error((data.error && data.error.message) || ("HTTP " + res.status));
          return data;
        } catch (err) {
          if (controller.signal.aborted) throw new Error("Request timed out. Please try again.");
          throw err;
        } finally {
          clearTimeout(timer);
        }
      }

      function escapeHtml(s) {
        return String(s || "").replace(/[&<>"']/g, function (c) {
          return ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c];
        });
      }

      function fixtureBadgeHtml(data) {
        return data && data.source === "fixture" ? '<div class="fixture-tag">Test data</div>' : "";
      }

      document.querySelectorAll(".tab-btn").forEach(function (btn) {
        btn.addEventListener("click", function () {
          document.querySelectorAll(".tab-btn").forEach(function (b) { b.classList.remove("active"); });
          document.querySelectorAll(".panel").forEach(function (p) { p.classList.remove("active"); });
          btn.classList.add("active");
          document.getElementById("panel-" + btn.dataset.tab).classList.add("active");
        });
      });

      fetch("/v1/health")
        .then(function (r) { return r.json(); })
        .then(function (h) {
          document.getElementById("modeBadge").textContent = h.status === "ok" ? "API v1 OK" : "DEGRADED";
        })
        .catch(function () {
          document.getElementById("modeBadge").textContent = "OFFLINE";
        });

      document.getElementById("btnSaveToken").addEventListener("click", function () {
        var val = document.getElementById("tokenInput").value.trim();
        if (val) {
          localStorage.setItem(STORAGE_KEY, val);
          updateTokenUI();
        }
      });
      document.getElementById("btnResetToken").addEventListener("click", function () {
        localStorage.setItem(STORAGE_KEY, genDevToken());
        updateTokenUI();
      });
      updateTokenUI();

      var pendingImageBase64 = null;
      var selection = 0;
      var presets = {
        usps: { label: "Fake USPS SMS Screenshot", jpeg: "${fixtureImages.usps.toString("base64")}" },
        pill: { label: "Amoxicillin 500 mg Bottle", jpeg: "${fixtureImages.pill.toString("base64")}" },
        menu: { label: "Japanese Ramen Menu", jpeg: "${fixtureImages.menu.toString("base64")}" },
      };

      function resetSelection() {
        selection++;
        pendingImageBase64 = null;
        document.getElementById("btnSendVisual").disabled = true;
        document.getElementById("visualPreview").textContent = "";
        document.getElementById("visualResult").textContent = "";
        return selection;
      }

      document.querySelectorAll("[data-visual-preset]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          var p = presets[btn.dataset.visualPreset];
          resetSelection();
          document.getElementById("imgFile").value = "";
          pendingImageBase64 = p.jpeg;
          var dataUrl = "data:image/jpeg;base64," + p.jpeg;
          document.getElementById("visualQuestion").value = "";
          document.getElementById("visualPreview").innerHTML =
            '<img src="' + dataUrl + '" alt="Selected preview" />' +
            '<div>Ready to send: <strong>' + escapeHtml(p.label) + '</strong></div>';
          document.getElementById("btnSendVisual").disabled = false;
        });
      });

      document.getElementById("imgFile").addEventListener("change", function (ev) {
        var current = resetSelection();
        var file = ev.target.files && ev.target.files[0];
        if (!file) return;
        var reader = new FileReader();
        reader.onerror = function () {
          if (current === selection) document.getElementById("visualPreview").textContent = "Could not open this photo. Please choose another.";
        };
        reader.onload = function () {
          var img = new Image();
          img.onerror = reader.onerror;
          img.onload = function () {
            if (current !== selection) return;
            var maxDim = 1280;
            var w = img.width, h = img.height;
            if (Math.max(w, h) > maxDim) {
              var scale = maxDim / Math.max(w, h);
              w = Math.round(w * scale);
              h = Math.round(h * scale);
            }
            var c = document.createElement("canvas");
            c.width = w; c.height = h;
            c.getContext("2d").drawImage(img, 0, 0, w, h);
            var dataUrl = c.toDataURL("image/jpeg", 0.6);
            pendingImageBase64 = dataUrl.split(",")[1];
            document.getElementById("visualPreview").innerHTML =
              '<img src="' + dataUrl + '" alt="Uploaded preview" />' +
              '<div>Ready to send (' + w + '&times;' + h + ' JPEG)</div>';
            document.getElementById("btnSendVisual").disabled = false;
          };
          img.src = reader.result;
        };
        reader.readAsDataURL(file);
      });

      document.getElementById("btnSendVisual").addEventListener("click", async function () {
        if (!pendingImageBase64) return;
        var current = selection;
        var out = document.getElementById("visualResult");
        out.innerHTML = '<div class="result-card">Analyzing image...</div>';
        try {
          var meta = clientMeta();
          var data = await apiPost("/v1/explain-image", {
            imageBase64: pendingImageBase64,
            question: document.getElementById("visualQuestion").value.trim() || null,
            locale: meta.locale,
            clientNow: meta.clientNow,
            timeZone: meta.timeZone
          });
          if (current !== selection) return;
          var riskHtml = "";
          if (data.risk) {
            var lvl = data.risk.level || "unknown";
            riskHtml = '<div class="risk-banner risk-' + escapeHtml(lvl) + '">' +
              '<strong>RISK: ' + escapeHtml(lvl.toUpperCase()) + ' (' + escapeHtml(data.risk.category) + ')</strong><br/>' +
              escapeHtml(data.risk.advice) + '</div>';
          }
          var kpHtml = (data.keyPoints && data.keyPoints.length)
            ? '<ul class="kp">' + data.keyPoints.map(function (k) { return '<li>' + escapeHtml(k) + '</li>'; }).join("") + '</ul>'
            : "";
          var actionHtml = data.action
            ? '<div class="confirm-box"><strong>Reminder Draft (Not Saved Yet)</strong><br/>' +
              'Title: ' + escapeHtml(data.action.title) + '<br/>' +
              '<label class="field-label">Time (fill missing field):</label><input type="text" placeholder="e.g. 08:00, 14:00, 20:00" />' +
              '<div class="card-actions"><button class="btn-secondary" id="btnConfirmAction">Confirm Reminder</button></div></div>'
            : "";
          var speakText = (data.sentences || []).join(" ");
          out.innerHTML = '<div class="result-card">' + fixtureBadgeHtml(data) + riskHtml +
            '<strong>' + escapeHtml(data.title) + '</strong>' + kpHtml +
            '<p style="margin:6px 0;font-size:13.5px;">' + escapeHtml(speakText) + '</p>' +
            '<div class="card-actions"><button class="btn-secondary" id="btnSpeakVisual">Read Aloud</button></div>' +
            actionHtml + '</div>';
          document.getElementById("btnSpeakVisual").addEventListener("click", function () { speak(speakText); });
          var confirmBtn = document.getElementById("btnConfirmAction");
          if (confirmBtn) {
            confirmBtn.addEventListener("click", function () { confirmBtn.textContent = "Confirmed in Demo"; });
          }
        } catch (err) {
          if (current !== selection) return;
          out.innerHTML = '<div class="result-card risk-high">Error: ' + escapeHtml(err.message) + '</div>';
        }
      });

      document.querySelectorAll("[data-voice-preset]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          document.getElementById("voiceInput").value = btn.dataset.voicePreset;
        });
      });

      document.getElementById("btnSendVoice").addEventListener("click", async function () {
        var text = document.getElementById("voiceInput").value.trim();
        if (!text) return;
        var out = document.getElementById("voiceResult");
        out.innerHTML = '<div class="result-card">Thinking...</div>';
        try {
          var meta = clientMeta();
          var data = await apiPost("/v1/ask", {
            text: text,
            history: [],
            locale: meta.locale,
            clientNow: meta.clientNow,
            timeZone: meta.timeZone
          });
          var speakText = (data.sentences || []).join(" ");
          speak(speakText);
          var clarHtml = "";
          if (data.needsClarification && data.needsClarification.options) {
            clarHtml = '<div class="confirm-box"><strong>Choose Time (Never Guessed):</strong><div class="card-actions">' +
              data.needsClarification.options.map(function (o) {
                return '<button class="btn-secondary" data-pick-start="' + escapeHtml(o.start) + '">' + escapeHtml(o.label) + '</button>';
              }).join("") + '</div><div id="pickedSlot" style="margin-top:6px;color:#0f766e;"></div></div>';
          } else if (data.action) {
            clarHtml = '<div class="confirm-box"><strong>Reminder Draft (Not Saved Yet):</strong> ' +
              escapeHtml(data.action.title) + '</div>';
          }
          out.innerHTML = '<div class="result-card">' + fixtureBadgeHtml(data) +
            '<p style="margin:0 0 8px;">' + escapeHtml(speakText) + '</p>' +
            '<div class="card-actions"><button class="btn-secondary" id="btnStopSpeak">Stop Audio</button></div>' +
            clarHtml + '</div>';
          document.getElementById("btnStopSpeak").addEventListener("click", function () {
            if (window.speechSynthesis) window.speechSynthesis.cancel();
          });
          out.querySelectorAll("[data-pick-start]").forEach(function (b) {
            b.addEventListener("click", function () {
              document.getElementById("pickedSlot").textContent =
                "Selected " + b.textContent + " (" + b.dataset.pickStart + "). Ready for EventKit confirmation on iPhone 6.";
            });
          });
        } catch (err) {
          out.innerHTML = '<div class="result-card risk-high">Error: ' + escapeHtml(err.message) + '</div>';
        }
      });

      document.querySelectorAll("[data-write-preset]").forEach(function (btn) {
        btn.addEventListener("click", function () {
          document.getElementById("writeInput").value = btn.dataset.writePreset;
        });
      });

      document.getElementById("btnSendWrite").addEventListener("click", async function () {
        var text = document.getElementById("writeInput").value.trim();
        if (!text) return;
        var op = document.getElementById("writeOp").value;
        var payload = { text: text, op: op, tone: null, target: null, locale: "en-US" };
        if (op === "tone" || op === "rewrite") payload.tone = "polite";
        if (op === "translate") payload.target = "es";

        var out = document.getElementById("writeResult");
        out.innerHTML = '<div class="result-card">Transforming text...</div>';
        try {
          var data = await apiPost("/v1/write", payload);
          out.innerHTML = '<div class="result-card">' + fixtureBadgeHtml(data) +
            '<p style="margin:0 0 8px;white-space:pre-wrap;">' + escapeHtml(data.result) + '</p>' +
            '<div class="card-actions">' +
            '<button class="btn-secondary" id="btnCopyWrite">Copy</button>' +
            '<button class="btn-secondary" id="btnSpeakWrite">Read Aloud</button>' +
            '</div></div>';
          document.getElementById("btnCopyWrite").addEventListener("click", async function () {
            try { await navigator.clipboard.writeText(data.result); } catch (e) {}
            document.getElementById("btnCopyWrite").textContent = "Copied!";
          });
          document.getElementById("btnSpeakWrite").addEventListener("click", function () { speak(data.result); });
        } catch (err) {
          out.innerHTML = '<div class="result-card risk-high">Error: ' + escapeHtml(err.message) + '</div>';
        }
      });
    })();
  </script>
</body>
</html>`;
}
