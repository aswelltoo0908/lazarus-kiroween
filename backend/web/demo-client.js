(function () {
  "use strict";
  function id(name) { return document.getElementById(name); }
  function all(selector) { return Array.from(document.querySelectorAll(selector)); }
  function element(parent, tag, label, className) {
    var node = document.createElement(tag);
    if (label) node.textContent = label;
    if (className) node.className = className;
    parent.appendChild(node);
    return node;
  }
  function button(parent, label, fn) {
    var node = element(parent, "button", label, "btn-mini");
    node.type = "button";
    node.addEventListener("click", fn);
    return node;
  }
  var input = id("omniInput"), stream = id("chatStream"), menu = id("attachMenu");
  var samples = JSON.parse(id("samples").textContent);
  var labels = { usps: "Fake USPS SMS Screenshot", pill: "Amoxicillin 500 mg Bottle",
    menu: "Japanese Ramen Menu", bill: "Utility bill", lecture: "Lecture sheet" };
  var placeholders = { ask: "Ask Lazarus…", menu: "What would you like to know about the menu?",
    camera: "Ask about your photo…", calendar: "What goes on your calendar?",
    remind: "What would you like to be reminded of?", write: "Make this more polite…",
    scam: "Paste the message or attach a screenshot…" };
  var examples = {
    menu: { image: "menu", text: "Which dish is vegetarian, and any wheat allergens?" },
    calendar: { text: "Put team study session on my calendar tomorrow at 3 PM" },
    remind: { text: "Remind me every day at 8" },
    write: { text: "Professor, I need an extension on the assignment. Can you move the deadline?" },
    scam: { image: "usps", text: "Does this delivery message look suspicious?" },
    ask: { text: "Explain why a 1 GB RAM phone crashes decoding large photos, in simple terms." }
  };
  var context = null, photo = null, active = null, scene = "ask", op = "tone";
  var showExample = false, failedCard = null, introTimer = null;
  var mediaVersion = 0, preparing = false, camera = null, recognition = null, dictated = false, actionCard = null;
  var tokenKey = "lazarus_demo_token", token;
  function deviceToken() {
    if (window.crypto.randomUUID) return "dev_" + window.crypto.randomUUID().toLowerCase();
    var bytes = new Uint8Array(16);
    window.crypto.getRandomValues(bytes);
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    var hex = Array.from(bytes, function (n) { return ("0" + n.toString(16)).slice(-2); }).join("");
    return "dev_" + [hex.slice(0,8), hex.slice(8,12), hex.slice(12,16), hex.slice(16,20), hex.slice(20)].join("-");
  }
  function setToken(value) {
    token = value;
    try { localStorage.setItem(tokenKey, value); } catch (err) { /* Private browsing can disable storage. */ }
    id("tokenInput").value = value.indexOf("dev_") === 0 ? "" : value;
    id("tokenStatus").textContent = value.indexOf("dev_") === 0 ? "Using a device token." : "Using the entered judge code.";
  }
  try { token = localStorage.getItem(tokenKey); } catch (err) { /* Use an in-memory token. */ }
  var originalDevice;
  try { originalDevice = localStorage.getItem("lazarus_demo_device"); } catch (err) { /* Optional persistence. */ }
  if (!originalDevice) {
    originalDevice = token && token.indexOf("dev_") === 0 ? token : deviceToken();
    try { localStorage.setItem("lazarus_demo_device", originalDevice); } catch (err) { /* Keep it in memory. */ }
  }
  setToken(token || originalDevice);
  id("btnSaveToken").onclick = function () { if (id("tokenInput").value.trim()) setToken(id("tokenInput").value.trim()); };
  id("btnResetToken").onclick = function () { setToken(originalDevice); };
  fetch("/v1/health").then(function (r) { return r.json(); }).then(function (data) {
    id("modeBadge").textContent = data.status === "ok" ? "Ready · Ask, snap, or paste" : "Degraded";
  }).catch(function () { id("modeBadge").textContent = "Offline"; });

  function status(message) { id("composeStatus").textContent = message || ""; }
  function replayIntro() {
    var intro = id("intro");
    clearTimeout(introTimer); intro.classList.remove("show"); intro.hidden = true;
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    intro.hidden = false;
    void intro.offsetWidth;
    intro.classList.add("show");
    introTimer = setTimeout(function () { intro.hidden = true; }, 1050);
  }
  id("btnReplay").onclick = replayIntro;
  id("btnSettings").onclick = function () { id("tokenInput").focus(); id("tokenInput").scrollIntoView({ block: "center" }); };
  function clearFailure() {
    if (failedCard) failedCard.remove();
    failedCard = null;
  }
  function setActionChoicesDisabled(disabled) {
    if (actionCard) {
      actionCard.querySelectorAll(".card-actions button").forEach(function (choice) { choice.disabled = disabled; });
    }
  }
  function sync() {
    var locked = Boolean(active);
    document.querySelector(".header-mascot").classList.toggle("busy", locked);
    input.readOnly = locked;
    id("btnSend").disabled = locked || preparing || Boolean(recognition) || !(input.value.trim() || photo);
    all("[data-scene], [data-wop], [data-preset], #btnRemovePhoto, #btnExitWrite, #btnAttach, #btnMic, #targetLanguage, #actTakePhoto, #actUploadFile")
      .forEach(function (n) { n.disabled = locked; });
    all(".quick-card[data-preset]").forEach(function (n) { n.disabled = locked || Boolean(photo || input.value.trim()); });
    setActionChoicesDisabled(locked);
    id("sceneSuggestion").hidden = !showExample || !examples[scene] || Boolean(input.value.trim() || photo || preparing || locked);
  }
  function pickScene(next, focus) {
    scene = next;
    showExample = Boolean(focus && examples[scene]);
    all("[data-scene]").forEach(function (n) {
      var on = n.dataset.scene === scene;
      n.classList.toggle("active", on);
      n.setAttribute("aria-pressed", String(on));
    });
    all("[data-wop]").forEach(function (n) {
      var on = n.dataset.wop === op;
      n.classList.toggle("active", on);
      n.setAttribute("aria-pressed", String(on));
    });
    id("writeTray").classList.toggle("open", scene === "write");
    id("targetLanguage").hidden = scene !== "write" || op !== "translate";
    input.placeholder = placeholders[scene];
    menu.classList.remove("open");
    if (showExample) {
      id("samplePrompt").textContent = examples[scene].text;
      id("useSceneSample").textContent = scene === "write" ? "📋 Paste Sample Clipboard" : "Use sample";
    }
    if (focus) { status(""); if (scene !== "camera") input.focus(); }
    sync();
  }
  all("[data-scene]").forEach(function (n) { n.onclick = function () {
    pickScene(n.dataset.scene, true);
    if (scene === "camera") id("actTakePhoto").click();
  }; });
  id("useSceneSample").onclick = function () {
    var example = examples[scene];
    if (active || preparing || photo || input.value.trim() || !example) return;
    if (example.image) setPhoto(samples[example.image], labels[example.image]);
    input.value = example.text; dictated = false; showExample = false;
    sync(); input.focus();
  };
  all("[data-wop]").forEach(function (n) {
    n.onclick = function () { op = n.dataset.wop; pickScene("write", true); if (op === "translate") id("targetLanguage").focus(); };
  });
  id("btnExitWrite").onclick = function () { pickScene("ask", true); };
  function setPhoto(jpeg, label) {
    photo = jpeg ? { jpeg: jpeg, label: label } : null;
    if (photo) id("trayThumb").src = "data:image/jpeg;base64," + jpeg;
    else id("trayThumb").removeAttribute("src");
    id("trayLabel").textContent = label || "";
    id("photoTray").classList.toggle("open", Boolean(photo));
    menu.classList.remove("open");
    status("");
    sync();
  }
  all("[data-preset]").forEach(function (n) { n.onclick = function () {
    stopCamera(); setPhoto(samples[n.dataset.preset], labels[n.dataset.preset]);
  }; });
  id("btnRemovePhoto").onclick = function () { stopCamera(); setPhoto(null); };
  id("btnAttach").onclick = function () { menu.classList.toggle("open"); };
  id("actUploadFile").onclick = function () { menu.classList.remove("open"); id("fileInput").click(); };

  function jpegOf(source, width, height) {
    if (!width || !height) throw new Error("The photo is not ready yet.");
    var scale = Math.min(1, 1280 / Math.max(width, height));
    var canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(scale * width));
    canvas.height = Math.max(1, Math.round(scale * height));
    var painter = canvas.getContext("2d");
    painter.fillStyle = "#fff";
    painter.fillRect(0, 0, canvas.width, canvas.height);
    painter.drawImage(source, 0, 0, canvas.width, canvas.height);
    var data = canvas.toDataURL("image/jpeg", 0.6);
    if (data.indexOf("data:image/jpeg;base64,") !== 0) throw new Error("Could not prepare a JPEG.");
    var jpeg = data.split(",")[1];
    if (jpeg.length > 2000000) throw new Error("The compressed photo is too large. Try a smaller photo.");
    return jpeg;
  }
  function attachFile(event) {
    var file = event.target.files[0];
    event.target.value = "";
    if (!file || active) return;
    stopCamera();
    var version = mediaVersion;
    preparing = true; status("Preparing photo…"); sync();
    var image = new Image();
    var url = URL.createObjectURL(file);
    function done() {
      URL.revokeObjectURL(url);
      if (mediaVersion !== version) return false;
      preparing = false; sync(); return true;
    }
    image.onload = function () {
      if (!done()) return;
      try { setPhoto(jpegOf(image, image.naturalWidth, image.naturalHeight), file.name); }
      catch (err) { status(err.message || "Could not read this photo. Try a JPEG or PNG."); }
    };
    image.onerror = function () { if (done()) status("Could not read this photo. Try a JPEG or PNG."); };
    image.src = url;
  }
  id("fileInput").onchange = attachFile;
  id("cameraInput").onchange = attachFile;
  function stopCamera() {
    mediaVersion++; preparing = false;
    if (camera) camera.getTracks().forEach(function (track) { track.stop(); });
    camera = null;
    id("cameraVideo").srcObject = null;
    id("cameraModal").classList.remove("open");
    sync();
  }
  id("actTakePhoto").onclick = async function () {
    menu.classList.remove("open");
    stopCamera();
    if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) { id("cameraInput").click(); return; }
    var version = mediaVersion;
    preparing = true; sync();
    id("cameraModal").classList.add("open");
    try {
      var media = await navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: "environment" } }, audio: false });
      if (mediaVersion !== version) { media.getTracks().forEach(function (t) { t.stop(); }); return; }
      camera = media; id("cameraVideo").srcObject = media;
    } catch (err) {
      if (mediaVersion !== version) return;
      stopCamera(); status("Camera unavailable. Choose a photo from your library.");
      menu.classList.add("open");
    }
  };
  id("btnCancelCam").onclick = function () { stopCamera(); status(""); };
  id("btnCaptureCam").onclick = function () {
    var video = id("cameraVideo");
    try { var jpg = jpegOf(video, video.videoWidth, video.videoHeight); stopCamera(); setPhoto(jpg, "Camera photo"); }
    catch (err) { status("Wait for the camera image before capturing."); }
  };
  function stopMic() {
    var old = recognition; recognition = null;
    if (old) { try { old.abort(); } catch (err) { /* Already stopped. */ } }
    id("btnMic").classList.remove("recording");
    id("btnMic").setAttribute("aria-pressed", "false");
    sync();
  }
  id("btnMic").onclick = function () {
    if (recognition) { recognition.stop(); return; }
    var Speech = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!Speech) { status("Dictation is unavailable in this browser. You can type or use keyboard dictation."); input.focus(); return; }
    var rec = new Speech();
    rec.lang = "en-US"; rec.interimResults = false; rec.continuous = false;
    recognition = rec; sync();
    rec.onresult = function (event) {
      if (recognition !== rec) return;
      var choice = event.results[event.resultIndex || 0][0];
      dictated = dictated || !input.value.trim();
      input.value = (input.value.trim() ? input.value.trim() + " " : "") + choice.transcript;
      status(input.value.length > 4000 ? "Shorten your message to 4,000 characters before sending." : "");
    };
    rec.onerror = function () { if (recognition === rec) { stopMic(); status("Dictation stopped. You can type or try the microphone again."); } };
    rec.onend = function () { if (recognition === rec) { recognition = null; id("btnMic").classList.remove("recording"); id("btnMic").setAttribute("aria-pressed", "false"); sync(); } };
    try { rec.start(); status(""); id("btnMic").classList.add("recording"); id("btnMic").setAttribute("aria-pressed", "true"); }
    catch (err) { stopMic(); status("Could not start dictation."); }
  };

  var reading = null;
  function stopReading() {
    if (!reading) return;
    reading.finish();
    window.speechSynthesis.cancel();
  }
  function addSpeaker(tail, text) {
    tail.classList.add("reply-tail");
    var speaker = element(tail, "button", "", "reply-speaker");
    speaker.type = "button";
    speaker.setAttribute("aria-label", "Read aloud");
    speaker.setAttribute("aria-pressed", "false");
    speaker.disabled = !window.speechSynthesis || typeof window.SpeechSynthesisUtterance !== "function";
    speaker.title = speaker.disabled ? "Read aloud is unavailable in this browser." : "Read aloud";
    speaker.onclick = function () {
      var sameReply = reading && reading.button === speaker;
      stopReading();
      if (sameReply) return;
      var utterance = new SpeechSynthesisUtterance(text);
      function finish(event) {
        if (!reading || reading.utterance !== utterance) return;
        reading = null;
        speaker.setAttribute("aria-pressed", "false");
        speaker.title = "Read aloud";
        if (event && event.type === "error" && event.error !== "canceled" && event.error !== "interrupted") {
          status("Read aloud is unavailable in this browser.");
        }
      }
      reading = { button: speaker, utterance: utterance, finish: finish };
      speaker.setAttribute("aria-pressed", "true");
      speaker.title = "Stop reading aloud";
      utterance.onend = finish;
      utterance.onerror = finish;
      try { window.speechSynthesis.speak(utterance); }
      catch (err) { finish(); status("Read aloud is unavailable in this browser."); }
    };
    return speaker;
  }
  function showAction(card, reply) {
    setActionChoicesDisabled(true);
    var box = element(card, "div", "", "confirm-box");
    actionCard = box;
    var action = context.action;
    element(box, "strong", (action.type === "event" ? "Calendar Event Draft · " : "Reminder Draft · ") + action.title);
    var detail = element(box, "div");
    function describe() {
      var parts = [action.start ? new Date(action.start).toLocaleString() : context.actionDate,
        !action.start && "Choose a time", action.recurrence !== "none" && action.recurrence,
        action.times && action.times.join(", "), action.days && action.days.join(", ")];
      detail.textContent = parts.filter(Boolean).join(" · ");
    }
    describe();
    if (reply.needsClarification) {
      var choices = element(box, "div", "", "card-actions");
      reply.needsClarification.options.forEach(function (choice) {
        button(choices, choice.label, function () {
          if (active || actionCard !== box) return;
          action.start = choice.start;
          var parts = new Intl.DateTimeFormat("en-US", { year: "numeric", month: "2-digit", day: "2-digit",
            hour: "2-digit", minute: "2-digit", hour12: false }).formatToParts(new Date(choice.start));
          var local = {}; parts.forEach(function (part) { local[part.type] = part.value; });
          context.actionDate = [local.year, local.month, local.day].join("-");
          if (action.recurrence && action.recurrence !== "none") action.times = [(local.hour === "24" ? "00" : local.hour) + ":" + local.minute];
          context.action = action;
          choices.remove(); describe();
        });
      });
    }
    return element(box, "div", "Review and save on your iPhone.");
  }
  function render(card, data, sentPhoto) {
    card.textContent = "";
    var reply = data.reply;
    if (data.source === "fixture") element(card, "div", "Test data", "fixture-tag");
    var observation = data.kind === "photo" ? reply : sentPhoto && data.context.photo;
    if (observation && observation.risk && (observation.kind === "message" || observation.risk.level !== "low")) {
      var risk = observation.risk;
      var warning = element(card, "div", "", "risk-banner risk-" + risk.level);
      element(warning, "strong", risk.level === "unknown" ? "UNKNOWN" : risk.level.toUpperCase() + " RISK");
      element(warning, "div", risk.advice);
      if (data.kind !== "photo" && observation.keyPoints.length) {
        var points = element(warning, "ul", "", "kp");
        observation.keyPoints.slice(0, 3).forEach(function (point) { element(points, "li", point); });
      }
    }
    var spoken, tail;
    if (data.kind === "writing") {
      spoken = reply.result;
      tail = element(card, "div", spoken, "draft-text");
    } else {
      if (data.kind === "photo") {
        element(card, "strong", reply.title);
        if (reply.keyPoints.length) {
          var list = element(card, "ul", "", "kp");
          reply.keyPoints.forEach(function (point) { element(list, "li", point); });
        }
      }
      spoken = reply.sentences.join(" ");
      tail = element(card, "div", spoken);
      if (reply.action) tail = showAction(card, reply);
    }
    return addSpeaker(tail, spoken);
  }
  async function send() {
    if (active || preparing || recognition || (!input.value.trim() && !photo)) return;
    if (input.value.length > 4000) { status("Shorten your message to 4,000 characters before sending."); return; }
    var outgoing = { text: input.value.trim(), locale: "en-US", clientNow: new Date().toISOString(),
      timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC", context: context,
      hint: scene === "remind" ? "reminder" : scene === "scam" ? "scam" : scene === "write" ? op : null };
    if (outgoing.hint === "translate") outgoing.target = id("targetLanguage").value.trim() || null;
    var sentPhoto = photo;
    if (sentPhoto) outgoing.imageBase64 = sentPhoto.jpeg;
    clearFailure();
    var request = { controller: window.AbortController ? new AbortController() : null };
    active = request; sync(); menu.classList.remove("open"); status(""); id("emptyHero").hidden = true;
    var user = element(stream, "div", "", "msg-user");
    if (sentPhoto) { var img = element(user, "img"); img.alt = sentPhoto.label; img.src = "data:image/jpeg;base64," + sentPhoto.jpeg; }
    if (outgoing.text) element(user, "div", outgoing.text);
    var card = element(stream, "div", "", "msg-bot");
    var pending = element(card, "div", "", "pending");
    element(pending, "span", "", "mascot working-mascot").setAttribute("aria-hidden", "true");
    element(pending, "span", sentPhoto ? "Analyzing photo…" : scene === "write" && ["rewrite","tone"].indexOf(op) >= 0 ? "Polishing text…" : "Thinking…");
    stream.scrollTop = stream.scrollHeight;
    var retryable = true;
    try {
      var options = { method: "POST", headers: { "Content-Type": "application/json", Authorization: "Bearer " + token }, body: JSON.stringify(outgoing) };
      if (request.controller) options.signal = request.controller.signal;
      var res = await fetch("/v1/turn", options);
      var data = await res.json();
      if (active !== request) return;
      if (!res.ok) {
        if (res.status >= 500) id("modeBadge").textContent = "Degraded";
        retryable = data.error ? Boolean(data.error.retryable) : res.status >= 500;
        throw new Error(data.error && data.error.message || "Could not send your message.");
      }
      if (!data.context || !data.reply || ["writing", "answer", "photo"].indexOf(data.kind) < 0) throw new Error("The response was incomplete.");
      context = data.context;
      id("modeBadge").textContent = data.source === "fixture" ? "Test data" : "Ready · Ask, snap, or paste";
      if (actionCard && !context.action) {
        setActionChoicesDisabled(true);
        actionCard = null;
      }
      var speaker = render(card, data, sentPhoto);
      if (outgoing.text === examples.ask.text) {
        var followup = button(stream, "How does Lazarus avoid that?", function () {
          if (!active && !photo && !input.value.trim()) { input.value = followup.textContent; dictated = false; sync(); input.focus(); }
        });
        followup.classList.add("follow-up");
      }
      input.value = ""; setPhoto(null); op = "tone"; id("targetLanguage").value = ""; pickScene("ask", false);
      if (dictated && data.kind === "answer" && !sentPhoto) speaker.click();
      dictated = false;
    } catch (err) {
      if (active !== request) return;
      user.remove(); card.textContent = ""; failedCard = card;
      if (err instanceof TypeError) id("modeBadge").textContent = "Offline";
      element(card, "div", (err.message || "Could not reach the server.") + " Your draft is here.");
      if (retryable) button(card, "Retry", send);
    } finally {
      if (active === request) { active = null; sync(); stream.scrollTop = stream.scrollHeight; }
    }
  }
  id("btnNewChat").onclick = function () {
    var old = active; active = null;
    if (old && old.controller) old.controller.abort();
    context = null; actionCard = null; dictated = false; clearFailure(); stopCamera(); stopMic();
    stopReading();
    all(".msg-user, .msg-bot, .follow-up").forEach(function (node) { node.remove(); });
    input.value = ""; id("targetLanguage").value = ""; op = "tone"; setPhoto(null); pickScene("ask", false);
    id("emptyHero").hidden = false; sync();
  };
  input.oninput = function () { dictated = false; status(""); sync(); };
  id("targetLanguage").oninput = function () { status(""); };
  input.onkeydown = function (ev) {
    if (ev.key === "Enter" && !ev.shiftKey && !ev.isComposing && ev.keyCode !== 229) { ev.preventDefault(); send(); }
  };
  id("btnSend").onclick = send;
  if (window.visualViewport) {
    function fitViewport() { document.documentElement.style.setProperty("--visible-height", window.visualViewport.height + "px"); }
    window.visualViewport.addEventListener("resize", fitViewport); fitViewport();
  }
  pickScene("ask", false); replayIntro();
}());
