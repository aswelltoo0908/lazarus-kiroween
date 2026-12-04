import { readFileSync } from "node:fs";
import { fixtureImages } from "./fixtures.js";

const clientScript = readFileSync(new URL("./demo-client.js", import.meta.url), "utf8");
const idleMascot = readFileSync(new URL("./assets/mascot/mascot_idle.png", import.meta.url)).toString("base64");
const workingMascot = readFileSync(new URL("./assets/mascot/mascot_working.png", import.meta.url)).toString("base64");
const samples = JSON.stringify(Object.fromEntries(Object.entries(fixtureImages).map(([name, bytes]) => [name, bytes.toString("base64")])));

export function renderDemoHtml(): string {
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0, interactive-widget=resizes-content" />
  <title>Ask Lazarus — Live Omnibar Demo</title>
  <style>
    :root {
      --mascot-idle: url(data:image/png;base64,${idleMascot});
      --mascot-working: url(data:image/png;base64,${workingMascot});
      --ink: #141417;
      --muted: #665b51;
      --line: #E6DFD3;
      --accent: #EA6A00;
      --high-bg: #fef2f2; --high-border: #dc2626; --high-ink: #991b1b;
      --med-bg: #fffbeb; --med-border: #d97706; --med-ink: #92400e;
      --low-bg: #ecfdf5; --low-border: #059669; --low-ink: #065f46;
      --unk-bg: #f1f5f9; --unk-border: #655b52; --unk-ink: #433d38;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: #09090C;
      color: #FAF7F0;
      min-height: 100vh;
      padding: 24px 16px 48px;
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
      background: #151416;
      border-radius: 36px;
      padding: 18px 14px 24px;
      border: 2px solid #433d38;
      box-shadow: 0 24px 60px rgba(0, 0, 0, 0.55);
      position: relative;
    }
    .phone-speaker { width: 56px; height: 5px; border-radius: 99px; background: #433d38; margin: 0 auto 12px; }
    .phone-screen {
      width: 375px;
      height: 667px;
      background: #FAF7F0;
      color: var(--ink);
      border-radius: 12px;
      overflow: hidden;
      display: flex;
      flex-direction: column;
      position: relative;
    }
    .phone-home { width: 44px; height: 44px; border-radius: 50%; border: 2px solid #665b51; margin: 14px auto 0; }

    .mascot { display: inline-block; flex: none; width: 34px; height: 42px; background: var(--mascot-idle) center / contain no-repeat; }
    .header-mascot { animation: breathe 4s ease-in-out infinite; }
    .header-mascot.busy { background-image: var(--mascot-working); }
    .working-mascot { width: 42px; height: 50px; background-image: var(--mascot-working); animation: mascotHop 1.5s ease-in-out infinite; }
    .pending { display: flex; align-items: center; gap: 10px; }
    .intro { position: absolute; inset: 0; z-index: 35; display: flex; flex-direction: column; justify-content: center; align-items: center;
      background: radial-gradient(ellipse at center, #ffe0ad, #FAF7F0 58%); color: #38251a; pointer-events: none; }
    .intro[hidden], .scene-suggestion[hidden] { display: none; }
    .intro.show { animation: introExit 1.05s ease-in-out both; }
    .intro .mascot { width: 118px; height: 140px; animation: arrive .8s ease-out both; }
    .intro strong { font-size: 25px; }
    @keyframes arrive { 0% {transform:scale(.72);opacity:0} 65% {transform:scale(1.04);opacity:1} 100% {transform:scale(1)} }
    @keyframes introExit { 0%,78% {opacity:1} 100% {opacity:0} }
    @keyframes breathe { 50% {transform:translateY(-1px) scale(1.035)} }
    @keyframes mascotHop { 50% {transform:translateY(-3px) rotate(-3deg)} }
    @media (prefers-reduced-motion: reduce) { .header-mascot, .working-mascot, .intro, .intro .mascot {animation:none} .intro {display:none} }

    /* Zone 1: Minimal Header */
    .app-header {
      background: #FAF7F0;
      color: #141417;
      padding: 8px 10px;
      display: flex;
      justify-content: space-between;
      align-items: center;
      flex-shrink: 0;
    }
    .header-left { display: flex; align-items: center; gap: 8px; }
    .header-left, .header-label { min-width: 0; }
    .header-controls { display: flex; align-items: center; gap: 3px; }
    .header-label span { display: block; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .app-header h1 { margin: 0; font-size: 15.5px; letter-spacing: 0.2px; }
    .badge { font-size: 10.5px; color: #6a4a30; padding: 2px 0; border-radius: 999px; font-weight: 600; }
    .header-btn {
      border: 1px solid #E6DFD3;
      background: white;
      color: #4d3728;
      font-size: 11.5px;
      font-weight: 600;
      padding: 5px 9px;
      border-radius: 8px;
      cursor: pointer;
    }

    /* Zone 2: Horizontal Scene Chips */
    .scene-bar {
      display: flex;
      gap: 6px;
      overflow-x: auto;
      padding: 8px 10px;
      background: #ffffff;
      border-bottom: 1px solid var(--line);
      flex-shrink: 0;
      scrollbar-width: none;
    }
    .scene-bar::-webkit-scrollbar { display: none; }
    .scene-suggestion { display: flex; align-items: center; justify-content: space-between; gap: 6px;
      font-size: 12px; line-height: 1.35; padding: 4px 10px; background: #fff8ed; flex: none; }
    .scene-suggestion button { flex: none; max-width: 44%; }
    .scene-chip {
      white-space: nowrap;
      border: 1px solid #e6dfd3;
      background: #FAF7F0;
      color: #392e25;
      padding: 6px 10px;
      border-radius: 999px;
      font-size: 12px;
      font-weight: 600;
      cursor: pointer;
    }
    .scene-chip:hover, .scene-chip.active {
      background: #fff3e0;
      border-color: var(--accent);
      color: #97400c;
    }

    /* Zone 3: Unified Chat Stream */
    .chat-stream {
      flex: 1;
      overflow-y: auto;
      padding: 12px;
      display: flex;
      flex-direction: column;
      gap: 10px;
    }
    .empty-hero {
      margin: auto 0;
      text-align: center;
      padding: 12px 8px;
    }
    .empty-hero h2 { margin: 0 0 6px; font-size: 17px; color: #141417; }
    .empty-hero p { margin: 0 0 12px; font-size: 12.5px; color: #665b51; line-height: 1.45; }
    .quick-grid {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 8px;
      text-align: left;
    }
    .quick-card {
      background: #fff;
      border: 1px solid #e6dfd3;
      border-radius: 10px;
      padding: 9px 10px;
      cursor: pointer;
      font-size: 12px;
      color: #141417;
    }
    .quick-card strong { display: block; font-size: 12.5px; margin-bottom: 2px; }
    .quick-card span { color: #655b52; font-size: 11px; }
    .quick-card:hover { border-color: var(--accent); background: #fff3e0; }

    .msg-user {
      align-self: flex-end;
      max-width: 84%;
      background: #FFF3E0;
      color: #141417;
      border-radius: 14px 14px 4px 14px;
      padding: 9px 11px;
      font-size: 13.5px;
      line-height: 1.4;
      word-break: break-word;
    }
    .msg-user img { max-width: 180px; max-height: 120px; border-radius: 8px; display: block; margin-bottom: 6px; }
    .msg-tag { font-size: 10.5px; opacity: 0.85; margin-bottom: 3px; display: block; font-weight: 600; }

    .msg-bot {
      align-self: flex-start;
      width: 92%;
      background: #fff;
      border: 1px solid var(--line);
      border-radius: 14px 14px 14px 4px;
      padding: 10px 11px;
      font-size: 13.5px;
      line-height: 1.45;
      box-shadow: 0 2px 6px rgba(15, 23, 42, 0.05);
    }
    .fixture-tag {
      display: inline-block; font-size: 10.5px; font-weight: 700;
      background: #fef3c7; color: #92400e; padding: 2px 7px; border-radius: 999px; margin-bottom: 6px;
    }
    .risk-banner {
      border-radius: 8px; padding: 8px 9px; margin-bottom: 8px;
      border-left: 4px solid; font-size: 12.5px; line-height: 1.4;
    }
    .risk-high { background: var(--high-bg); border-color: var(--high-border); color: var(--high-ink); }
    .risk-medium { background: var(--med-bg); border-color: var(--med-border); color: var(--med-ink); }
    .risk-low { background: var(--low-bg); border-color: var(--low-border); color: var(--low-ink); }
    .risk-unknown { background: var(--unk-bg); border-color: var(--unk-border); color: var(--unk-ink); }
    ul.kp { margin: 5px 0; padding-left: 17px; font-size: 12.5px; color: #433d38; }
    ul.kp li { margin-bottom: 2px; }
    .card-actions { display: flex; gap: 6px; margin-top: 8px; flex-wrap: wrap; }
    .follow-up { align-self: flex-start; max-width: 92%; }
    .reply-tail { position: relative; }
    /* Reserve only the end of the last line for the speaker. */
    .reply-tail::after { content: ""; display: inline-block; width: 18px; }
    .reply-speaker {
      position: absolute; right: -6px; bottom: -6px;
      width: 24px; height: 24px; min-height: 0; margin: 0; padding: 0;
      display: flex; align-items: center; justify-content: center;
      border: 0; border-radius: 50%; background: transparent; cursor: pointer;
      font-size: 12px; line-height: 1;
    }
    .reply-speaker::before { content: "🔊"; }
    .reply-speaker[aria-pressed="true"] { background: #FFF3E0; }
    .reply-speaker:focus-visible { outline: 2px solid #C2410C; outline-offset: -3px; }
    .reply-speaker:disabled { opacity: .45; cursor: default; }
    .btn-mini {
      background: #E6DFD3; color: #141417; border: 0; border-radius: 7px;
      padding: 6px 9px; font-size: 12px; font-weight: 600; cursor: pointer;
    }
    .confirm-box {
      margin-top: 8px; padding: 8px 9px; background: #FAF7F0;
      border: 1px dashed #9a9186; border-radius: 8px; font-size: 12px;
    }
    .confirm-box input {
      width: 100%; margin-top: 4px; padding: 6px 8px; border: 1px solid #e6dfd3;
      border-radius: 6px; font-size: 12.5px;
    }

    /* Zone 4: Omnibar Composer */
    .omnibar-wrap {
      background: #ffffff;
      border-top: 1px solid var(--line);
      padding: 7px 8px 9px;
      flex-shrink: 0;
      position: relative;
    }
    .tray {
      display: none;
      margin-bottom: 7px;
      padding: 7px 8px;
      border-radius: 9px;
      background: #f1f5f9;
      border: 1px solid #e6dfd3;
      font-size: 11.5px;
    }
    .tray.open { display: flex; align-items: center; justify-content: space-between; gap: 8px; }
    .tray-left { display: flex; align-items: center; gap: 8px; min-width: 0; }
    .tray-left img { width: 38px; height: 38px; object-fit: cover; border-radius: 6px; flex-shrink: 0; }
    .tray-meta { overflow: hidden; }
    .tray-meta strong { display: block; font-size: 12px; color: #141417; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .tray-meta span { font-size: 10.5px; color: #665b51; }
    .tray-close {
      border: 0; background: #e6dfd3; color: #141417; width: 24px; height: 24px;
      border-radius: 50%; font-weight: 700; cursor: pointer; flex-shrink: 0;
    }
    .write-tray {
      display: none;
      margin-bottom: 7px;
      padding: 6px 7px;
      border-radius: 9px;
      background: #fff3e0;
      border: 1px solid #ebc69e;
      gap: 5px;
      align-items: center;
      flex-wrap: wrap;
    }
    .write-tray.open { display: flex; }
    .write-opt {
      border: 1px solid #d8ad86; background: #fff; color: #783713;
      border-radius: 999px; padding: 4px 8px; font-size: 11px; font-weight: 700; cursor: pointer;
    }
    .write-opt.active { background: #C2410C; color: #fff; border-color: #C2410C; }

    .composer-row {
      display: flex;
      align-items: center;
      gap: 6px;
    }
    .composer-row > * { height: 44px; margin: 0; }
    .icon-btn {
      width: 44px; border-radius: 10px; border: 1px solid #e6dfd3;
      background: #FAF7F0; color: #141417; font-size: 17px; cursor: pointer;
      display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0;
    }
    .icon-btn.recording { background: #dc2626; color: #fff; border-color: #dc2626; }
    .send-btn {
      width: 44px; border-radius: 10px; border: 0;
      background: #C2410C; color: #fff; font-size: 16px; font-weight: 700;
      cursor: pointer; display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0;
    }
    .send-btn:disabled { opacity: 0.45; cursor: not-allowed; }
    .omni-input {
      flex: 1;
      resize: none;
      overflow-y: auto;
      border: 1px solid #e6dfd3;
      border-radius: 10px;
      padding: 10px;
      font-size: 16px;
      font-family: inherit;
      line-height: 22px;
    }
    .omni-input:placeholder-shown { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }

    /* Attachment Action Sheet & Camera Modal inside Phone Screen */
    .attach-menu {
      display: none;
      position: absolute;
      left: 8px;
      bottom: 54px;
      width: 225px;
      background: #fff;
      border: 1px solid #e6dfd3;
      border-radius: 12px;
      box-shadow: 0 10px 28px rgba(15, 23, 42, 0.2);
      padding: 6px;
      z-index: 20;
    }
    .attach-menu.open { display: block; }
    .attach-item {
      width: 100%;
      text-align: left;
      border: 0;
      background: transparent;
      padding: 8px 9px;
      border-radius: 8px;
      font-size: 12.5px;
      font-weight: 600;
      color: #141417;
      cursor: pointer;
      display: block;
    }
    .attach-item:hover { background: #fff3e0; color: #97400c; }

    .camera-modal {
      display: none;
      position: absolute;
      inset: 0;
      background: #151416;
      z-index: 30;
      flex-direction: column;
      justify-content: space-between;
      padding: 12px;
    }
    .camera-modal.open { display: flex; }
    #btnCaptureCam { background: #C2410C; color: white; }
    .camera-modal video {
      width: 100%;
      flex: 1;
      object-fit: cover;
      border-radius: 10px;
      background: #141417;
    }
    .camera-controls {
      display: flex;
      justify-content: space-between;
      align-items: center;
      padding-top: 10px;
      gap: 8px;
    }

    /* Right Info Column */
    .info-col { display: flex; flex-direction: column; gap: 18px; }
    .info-card {
      background: #19191c;
      border: 1px solid #433d38;
      border-radius: 16px;
      padding: 18px 20px;
    }
    .info-card h2 { color: #FFB02E; margin: 0 0 8px; font-size: 18px; }
    .info-card p { margin: 0 0 10px; color: #e6dfd3; font-size: 14px; line-height: 1.5; }
    .token-row { display: flex; gap: 8px; flex-wrap: wrap; }
    .token-row input {
      flex: 1; min-width: 210px; border: 1px solid #665b51; border-radius: 8px;
      padding: 8px 10px; font-size: 13.5px; background: #fff; color: #141417;
    }
    .btn-secondary {
      background: #E6DFD3; color: #141417; border: 0; border-radius: 8px;
      padding: 7px 10px; font-size: 12.5px; font-weight: 600; cursor: pointer;
    }
    .status-line { font-size: 12.5px; color: #d8ad86; margin-top: 8px; }
    .video-slot {
      border: 1.5px dashed #665b51; border-radius: 12px; padding: 18px;
      text-align: center; color: #9a9186; font-size: 13.5px; background: rgba(15, 23, 42, 0.55);
    }
    .phone-screen { width: 100%; max-width: 375px; }
    .info-col, .omni-input { min-width: 0; }
    .chat-stream { min-height: 0; }
    .msg-user, .msg-bot { overflow-wrap: anywhere; }
    .draft-text { white-space: pre-wrap; overflow-wrap: break-word; margin: 4px 0; }
    button { min-height: 44px; }
    .header-btn, .tray-close { min-width: 44px; }
    .tray-close { border-radius: 10px; }
    #targetLanguage { width: 100%; min-height: 44px; font-size: 16px; border: 1px solid #d8ad86; border-radius: 7px; padding: 6px 8px; }
    #composeStatus { font-size: 12.5px; color: #433d38; }
    #composeStatus:not(:empty) { margin: 3px 0 7px; }
    .attach-menu { bottom: 100%; max-height: 45vh; overflow: auto; }
    .btn-mini:disabled { opacity: .5; }
    @media (max-width: 450px) {
      body { padding: 0 0 20px; }
      .page { display: block; }
      .phone-bezel { width: 100%; padding: 0; border: 0; border-radius: 0; }
      .phone-speaker, .phone-home { display: none; }
      .phone-screen { width: 100%; max-width: none; height: var(--visible-height, 100vh); max-height: 740px; border-radius: 0; }
      .info-col { margin: 14px 8px 0; }
      .token-row input { width: 100%; min-width: 0; }
    }
  </style>
</head>
<body>
  <div class="page">
    <div class="phone-bezel" aria-label="Ask Lazarus 375 by 667 Omnibar demo frame">
      <div class="phone-speaker"></div>
      <div class="phone-screen">
        <div class="intro" id="intro" aria-hidden="true" hidden><span class="mascot"></span><strong>Lazarus</strong></div>
        <!-- Zone 1: Minimal Header -->
        <div class="app-header">
          <div class="header-left">
            <span class="mascot header-mascot" aria-hidden="true"></span>
            <div class="header-label"><h1>Ask Lazarus</h1><span class="badge" id="modeBadge" role="status">Checking…</span></div>
          </div>
          <div class="header-controls">
            <button class="header-btn" id="btnReplay" aria-label="Replay Intro" title="Replay Intro">↻</button>
            <button class="header-btn" id="btnNewChat">New</button>
            <button class="header-btn" id="btnSettings" aria-label="Settings" title="Settings">⚙</button>
          </div>
        </div>

        <!-- Zone 2: Scene Chips -->
        <div class="scene-bar" id="sceneBar">
          <button class="scene-chip" data-scene="menu">🍜 Menu Q&amp;A</button>
          <button class="scene-chip" data-scene="camera">📷 Live Camera</button>
          <button class="scene-chip" data-scene="calendar">📅 Add to Calendar</button>
          <button class="scene-chip" data-scene="remind">⏰ 8:00 AM/PM Guard</button>
          <button class="scene-chip" data-scene="write">✉️ Polish / Translate</button>
          <button class="scene-chip" data-scene="scam">🛡️ Scam SMS Shield</button>
          <button class="scene-chip" data-scene="ask">🧠 Ask Anything</button>
        </div>
        <div class="scene-suggestion" id="sceneSuggestion" hidden>
          <span id="samplePrompt"></span><button class="btn-mini" id="useSceneSample" type="button">Use sample</button>
        </div>

        <!-- Zone 3: Unified Conversation Stream -->
        <div class="chat-stream" id="chatStream" role="log" aria-label="Conversation" aria-live="polite">
          <div class="empty-hero" id="emptyHero">
            <h2>What would you like to ask?</h2>
            <p>Type, speak, or add a photo. You can follow up on any reply.</p>
            <div class="quick-grid">
              <button class="quick-card" data-preset="lecture"><strong>Try a lecture sheet</strong><span>Ask what to submit</span></button>
              <button class="quick-card" data-preset="bill"><strong>Try a utility bill</strong><span>Ask when payment is due</span></button>
            </div>
          </div>
        </div>

        <!-- Zone 4: Omnibar Composer -->
        <div class="omnibar-wrap">
          <div class="attach-menu" id="attachMenu">
            <button class="attach-item" id="actTakePhoto">Take Photo (Live Camera)</button>
            <button class="attach-item" id="actUploadFile">Choose Photo / Screenshot</button>
            <button class="attach-item" data-preset="usps">Sample: Fake USPS Scam SMS</button>
            <button class="attach-item" data-preset="pill">Sample: Amoxicillin Pill Bottle</button>
            <button class="attach-item" data-preset="menu">Sample: Foreign Ramen Menu</button>
            <button class="attach-item" data-preset="lecture">Sample lecture sheet</button>
            <button class="attach-item" data-preset="bill">Sample utility bill</button>
          </div>
          <input id="cameraInput" type="file" accept="image/*" capture="environment" hidden />
          <input id="fileInput" type="file" accept="image/*" hidden />

          <div class="tray" id="photoTray">
            <div class="tray-left">
              <img id="trayThumb" alt="Attached photo preview" />
              <div class="tray-meta">
                <strong id="trayLabel">Photo ready</strong>
                <span>Uploads only when you tap Send</span>
              </div>
            </div>
            <button class="tray-close" id="btnRemovePhoto" aria-label="Remove photo" title="Remove photo">&times;</button>
          </div>

          <div class="write-tray" id="writeTray">
            <button class="write-opt active" data-wop="tone">More Polite</button>
            <button class="write-opt" data-wop="rewrite">Rewrite</button>
            <button class="write-opt" data-wop="summarize">Summarize</button>
            <button class="write-opt" data-wop="translate">Translate</button>
            <button class="tray-close" id="btnExitWrite" aria-label="Close writing options" title="Exit writing mode" style="margin-left:auto">&times;</button>
          </div>

          <input id="targetLanguage" maxlength="60" aria-label="Translation language" placeholder="Target language, e.g. French" hidden />
          <div id="composeStatus" role="status" aria-live="polite"></div>
          <div class="composer-row">
            <button class="icon-btn" id="btnAttach" aria-label="Attach a photo" title="Attach or take photo">&#128247;</button>
            <textarea class="omni-input" id="omniInput" rows="1" maxlength="4000" aria-label="Message" placeholder="Ask Lazarus…"></textarea>
            <button class="icon-btn" id="btnMic" aria-label="Dictate message" title="Speak">&#127908;</button>
            <button class="send-btn" id="btnSend" aria-label="Send" title="Send" disabled>&#10148;</button>
          </div>
        </div>

        <!-- Live Camera Overlay -->
        <div class="camera-modal" id="cameraModal">
          <video id="cameraVideo" autoplay playsinline muted></video>
          <div class="camera-controls">
            <button class="btn-secondary" id="btnCancelCam">Cancel</button>
            <button class="btn-secondary" id="btnCaptureCam">Capture Photo</button>
          </div>
        </div>
      </div>
      <div class="phone-home" aria-hidden="true"></div>
    </div>

    <!-- Right: Judge Controls & Architecture -->
    <div class="info-col">
      <div class="info-card">
        <h2>Judge Access &amp; Live Backend</h2>
        <p>Try a device session or enter your invite code. Replies marked “Test data” use the bundled examples.</p>
        <div class="token-row">
          <input id="tokenInput" type="password" aria-label="Judge invite code" placeholder="Judge invite code" />
          <button class="btn-secondary" id="btnSaveToken">Apply Token</button>
          <button class="btn-secondary" id="btnResetToken">Use Auto Device Token</button>
        </div>
        <div class="status-line" id="tokenStatus"></div>
      </div>

      <div class="info-card">
        <h2>Try a follow-up</h2>
        <p>Attach the lecture sheet and ask “What do I submit?” Then say “Draft an email asking my professor about the second requirement” and “Make it shorter.”</p>
        <p>For a reminder, attach the utility bill, ask for a reminder the day before it is due, then choose a time. This page previews the draft. Saving a reminder happens on the iPhone after confirmation.</p>
      </div>
      <section class="info-card" id="deviceClipSlot" hidden>
        <h2>iPhone 6 device recording</h2>
      </section>
    </div>
  </div>

  <script type="application/json" id="samples">${samples}</script>
  <script>${clientScript}</script>
</body>
</html>`;
}
