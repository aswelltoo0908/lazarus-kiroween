"""Run against the built backend using Python Playwright and installed Chromium."""
import asyncio
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess

from playwright.async_api import async_playwright, expect

BACKEND = Path(__file__).resolve().parents[1]


async def verify(browser, port):
    mobile = await browser.new_context(viewport={"width": 375, "height": 667}, timezone_id="America/Detroit",
                                       permissions=["camera"])
    page = await mobile.new_page()
    await page.clock.set_fixed_time("2026-12-04T17:30:00Z")
    errors, requests = [], []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("request", lambda req: requests.append(req.post_data_json) if req.url.endswith("/v1/turn") else None)
    await page.goto(f"http://127.0.0.1:{port}/demo")
    message = page.locator("#omniInput")
    send_button = page.locator("#btnSend")

    async def new_chat():
        await page.locator("#btnNewChat").click()
        await expect(page.locator(".msg-user")).to_have_count(0)

    async def send(text):
        await message.fill(text)
        async with page.expect_response(lambda r: r.url.endswith("/v1/turn")) as pending:
            await send_button.click()
        result = await (await pending.value).json()
        await page.wait_for_function("!document.getElementById('omniInput').readOnly")
        return result

    for width, height in ((320, 568), (375, 667), (375, 380), (1024, 768)):
        await page.set_viewport_size({"width": width, "height": height})
        assert await page.evaluate("document.documentElement.scrollWidth === window.innerWidth")
        for draft in ("", "Short message", "A long draft, ready to edit.\n" * 10):
            await message.fill(draft)
            boxes = await page.locator(".composer-row > *").evaluate_all(
                "nodes => nodes.map(n => { const b = n.getBoundingClientRect(); return [b.top, b.bottom, b.width] })")
            assert len(boxes) == 4
            assert all(top == boxes[0][0] and bottom == boxes[0][1] and bottom - top == 44 and w >= 44
                       for top, bottom, w in boxes), (width, boxes)
        assert await message.evaluate("n => n.scrollHeight > n.clientHeight")
        assert await message.input_value() == draft
    await message.fill("")
    await page.set_viewport_size({"width": 375, "height": 667})

    await expect(page.locator(".scene-chip")).to_have_count(7)
    await page.locator("[data-scene=menu]").click()
    await page.locator("#useSceneSample").click()
    await expect(message).to_have_value("Which dish is vegetarian, and any wheat allergens?")
    await expect(page.locator("#trayLabel")).to_have_text("Japanese Ramen Menu")
    await page.locator("#btnReplay").click()
    await expect(page.locator("#intro")).to_be_visible()
    await expect(page.locator("#intro")).to_be_hidden(timeout=2500)
    assert not requests
    await send(await message.input_value())
    await expect(page.locator(".msg-bot").last).to_contain_text("wheat allergens")
    await expect(page.locator(".risk-banner")).to_have_count(0)
    await expect(page.locator(".fixture-tag").last).to_have_text("Test data")
    await expect(page.locator(".msg-bot").last.get_by_role("button", name="Read aloud")).to_have_count(1)

    await new_chat()
    await page.locator("[data-scene=scam]").click()
    await page.locator("#useSceneSample").click()
    await send(await message.input_value())
    await expect(page.locator(".risk-banner")).to_contain_text("HIGH RISK")
    await expect(page.locator(".risk-banner")).to_contain_text("7726")
    await send("An unrelated question")
    await expect(page.locator(".msg-bot").last.locator(".risk-banner")).to_have_count(0)

    await new_chat()
    await page.locator("[data-scene=calendar]").click()
    await page.locator("#useSceneSample").click()
    await send(await message.input_value())
    await expect(page.locator(".confirm-box")).to_contain_text("Calendar Event Draft")
    assert not requests[-1]["hint"]
    await new_chat()
    await page.emulate_media(reduced_motion="reduce")
    await page.locator("#btnReplay").click()
    await expect(page.locator("#intro")).to_be_hidden()
    await page.emulate_media(reduced_motion="no-preference")

    await page.locator("[data-scene=ask]").click()
    await page.locator("#useSceneSample").click()
    await send(await message.input_value())
    await expect(page.locator(".msg-bot").last.get_by_role("button")).to_have_count(1)
    await page.locator("#chatStream > .follow-up").click()
    await expect(message).to_have_value("How does Lazarus avoid that?")
    await new_chat()
    await expect(page.locator(".follow-up")).to_have_count(0)

    await page.locator(".quick-card[data-preset=lecture]").click()
    assert (await send("What should I submit?"))["kind"] == "photo"
    letter = await send("Draft an email asking my professor about the second requirement.")
    shorter = await send("Make it shorter.")
    assert "two sources" in shorter["reply"]["result"]
    assert len(shorter["reply"]["result"]) < len(letter["reply"]["result"])
    assert not requests[-1].get("hint") and "imageBase64" not in requests[-1]
    await expect(page.locator(".draft-text").last).to_have_text(shorter["reply"]["result"])

    await new_chat()
    await page.locator(".quick-card[data-preset=bill]").click()
    await send("When is this due?")
    draft = await send("Remind me the day before.")
    assert draft["context"]["actionDate"] == "2026-12-17" and draft["reply"]["action"]["start"] is None
    await expect(page.locator(".confirm-box").last).to_contain_text("Choose a time")
    await send("Make it 9 instead.")
    await page.get_by_role("button", name="9:00 AM", exact=True).click()
    await expect(page.locator(".confirm-box").last).to_contain_text("9:00:00 AM")
    await send("Change it to 10 AM.")
    assert requests[-1]["context"]["action"]["start"] == "2026-12-17T09:00:00-05:00"
    await expect(page.locator(".confirm-box").last).to_contain_text("10:00:00 AM")
    await expect(page.locator(".confirm-box").first.get_by_role("button", name="Read aloud")).to_be_enabled()
    assert not await page.get_by_role("button", name="Confirm").count()

    await new_chat()
    french = await send("Translate into French: The library closes at five.")
    assert french["reply"]["result"] == "La bibliothèque ferme à cinq heures."
    await page.evaluate("""() => {
      window.testSpeech = {utterances: [], cancellations: 0};
      Object.defineProperty(window, 'speechSynthesis', { configurable: true, value: {
        speak(u) { testSpeech.utterances.push(u) }, cancel() { testSpeech.cancellations++ }
      }});
    }""")
    card = page.locator(".msg-bot").last
    await expect(card.get_by_role("button")).to_have_count(1)
    french_speaker = page.get_by_role("button", name="Read aloud", exact=True).first
    assert "🔊" in await french_speaker.evaluate("b => getComputedStyle(b, '::before').content")
    for width in (320, 375, 430):
        await page.set_viewport_size({"width": width, "height": 667})
        metrics = await card.locator(".reply-tail").evaluate(r"""tail => {
          const probe = tail.cloneNode(true);
          tail.after(probe);
          const text = probe.firstChild, button = probe.querySelector("button");
          const range = document.createRange();
          text.data = "0";
          range.selectNodeContents(text);
          const full = "0".repeat(Math.floor((probe.clientWidth - 1) / range.getBoundingClientRect().width));
          const result = ["OK.", full, full + "\nA short last line."].map(sample => {
            text.data = sample;
            probe.classList.remove("reply-tail");
            const natural = probe.getBoundingClientRect().height;
            probe.classList.add("reply-tail");
            range.selectNodeContents(text);
            const box = probe.getBoundingClientRect(), hit = button.getBoundingClientRect();
            const overlaps = Array.from(range.getClientRects()).some(r =>
              r.width > 0 && r.right > hit.left && r.left < hit.right && r.bottom > hit.top && r.top < hit.bottom);
            return { extra: box.height - natural, line: parseFloat(getComputedStyle(probe).lineHeight),
              overlaps, right: hit.right - box.right, bottom: hit.bottom - box.bottom };
          });
          probe.remove();
          return result;
        }""")
        for item in metrics:
            assert not item["overlaps"] and 0 <= item["extra"] <= item["line"] + 0.1, (width, item)
            assert 0 <= item["right"] <= 8 and 0 <= item["bottom"] <= 8, (width, item)
        assert metrics[0]["extra"] == metrics[2]["extra"] == 0
        assert abs(metrics[1]["extra"] - metrics[1]["line"]) < 0.1
    await page.set_viewport_size({"width": 375, "height": 667})
    await french_speaker.click()
    await expect(french_speaker).to_have_attribute("aria-pressed", "true")
    assert await page.evaluate("testSpeech.utterances[0].text") == french["reply"]["result"]
    await french_speaker.click()
    await expect(french_speaker).to_have_attribute("aria-pressed", "false")
    assert await page.evaluate("testSpeech.cancellations") == 1
    await french_speaker.click()
    await page.evaluate("testSpeech.utterances[0].onend()")
    await expect(french_speaker).to_have_attribute("aria-pressed", "true")
    await page.evaluate("testSpeech.utterances[1].onend()")
    await expect(french_speaker).to_have_attribute("aria-pressed", "false")
    await page.locator(".scene-chip[data-scene=write]").click()
    await page.locator("[data-wop=translate]").click()
    await page.locator("#targetLanguage").fill("Spanish")
    await page.locator("[data-scene=menu]").click()
    await page.locator("[data-scene=write]").click()
    await expect(page.locator("#targetLanguage")).to_have_value("Spanish")
    assert (await send("The library closes at five."))["reply"]["result"] == "La biblioteca cierra a las cinco."
    spanish_speaker = page.get_by_role("button", name="Read aloud", exact=True).last
    await french_speaker.click()
    await spanish_speaker.click()
    await expect(french_speaker).to_have_attribute("aria-pressed", "false")
    await expect(spanish_speaker).to_have_attribute("aria-pressed", "true")

    await new_chat()
    assert await page.evaluate("testSpeech.cancellations") == 3
    await page.locator("#fileInput").set_input_files(BACKEND / "eval/fixtures/utility-bill.jpg")
    await expect(page.locator("#trayLabel")).to_have_text("utility-bill.jpg")
    preview = await page.locator("#trayThumb").get_attribute("src")
    original = "Please check my own screenshot."
    await message.fill(original)
    for name in ("scam", "remind", "write", "ask"):
        await page.locator(".scene-chip[data-scene=" + name + "]").click()
        assert await message.input_value() == original
        assert await page.locator("#trayThumb").get_attribute("src") == preview
    attempts = []
    async def fail_once(route):
        attempts.append(route.request.post_data_json)
        if len(attempts) == 1:
            await route.fulfill(status=503, content_type="application/json",
                                body=json.dumps({"error": {"message": "Try again.", "retryable": True}}))
        else:
            await route.continue_()
    await page.route("**/v1/turn", fail_once)
    await send_button.click()
    retry = page.get_by_role("button", name="Retry", exact=True)
    await expect(retry).to_be_visible()
    assert await message.input_value() == original and await page.locator("#trayThumb").get_attribute("src") == preview
    await retry.click()
    await expect(message).to_have_value("")
    assert len(attempts) == 2 and attempts[0]["imageBase64"] == attempts[1]["imageBase64"] == preview.split(",")[1]
    await expect(page.locator(".msg-user")).to_have_count(1)
    await page.unroute("**/v1/turn", fail_once)

    await new_chat()
    # Simulate a browser/transport where cancelling fetch is unavailable. A late response must still be ignored.
    await page.evaluate("window.AbortController = undefined")
    arrived, release, returned = asyncio.Event(), asyncio.Event(), asyncio.Event()
    async def delayed(route):
        if route.request.post_data_json["text"] == "Old question":
            arrived.set()
            await release.wait()
        await route.continue_()
    await page.route("**/v1/turn", delayed)
    page.on("requestfinished", lambda req: returned.set() if req.url.endswith("/v1/turn")
            and req.post_data_json["text"] == "Old question" else None)
    await message.fill("Old question")
    await send_button.click()
    await asyncio.wait_for(arrived.wait(), 5)
    await expect(send_button).to_be_disabled()
    await new_chat()
    await send("Hello in the new chat.")
    assert requests[-1]["context"] is None
    release.set()
    await asyncio.wait_for(returned.wait(), 5)
    await send("Another question.")
    assert "Old question" not in json.dumps(requests[-1]["context"])
    await expect(page.locator(".msg-user")).to_have_count(2)
    await page.unroute("**/v1/turn", delayed)

    await new_chat()
    await page.locator("[data-scene=camera]").click()
    await page.wait_for_function("document.getElementById('cameraVideo').videoWidth > 0")
    await page.locator("#btnCaptureCam").click()
    await expect(page.locator("#trayLabel")).to_have_text("Camera photo")
    await page.evaluate("""() => { window.SpeechRecognition = class {
      start() { window.testRecognition = this } abort() {} stop() { this.onend() }
    }; }""")
    await message.fill("About this photo,")
    await page.locator("#btnMic").click()
    await page.evaluate("""testRecognition.onresult({resultIndex:0,results:[[{transcript:'what does it say?'}]]});
      testRecognition.onend()""")
    await expect(message).to_have_value("About this photo, what does it say?")
    response = await send(await message.input_value())
    assert response["reply"]["kind"] == "unclear"
    assert requests[-1]["imageBase64"] and requests[-1]["text"].endswith("what does it say?")
    await page.evaluate("testSpeech.utterances.length = 0")
    await page.locator("#btnMic").click()
    await page.evaluate("""testRecognition.onresult({resultIndex:0,results:[[{transcript:'What is this?'}]]});
      testRecognition.onend()""")
    await send_button.click()
    await page.wait_for_function("testSpeech.utterances.length === 1")
    auto_speaker = page.locator(".msg-bot").last.get_by_role("button", name="Read aloud", exact=True)
    await expect(auto_speaker).to_have_attribute("aria-pressed", "true")
    await auto_speaker.click()
    await expect(auto_speaker).to_have_attribute("aria-pressed", "false")
    assert not errors, errors
    await mobile.close()
    print("Passed: seven scenes, draft-only samples, mascot replay and reduced motion, per-turn risk, calendar events, "
          "aligned composer, reply speaker, photo to email, bill reminders, translation, retry, late responses, camera and dictation.")


async def main():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    env = dict(os.environ, PORT=str(port), PROVIDER_MODE="mock", STORAGE_MODE="memory", IP_PER_MINUTE_LIMIT="100")
    with subprocess.Popen(["node", "dist/local-server.js"], cwd=BACKEND, env=env,
                          stdout=subprocess.DEVNULL) as server:
        try:
            for _ in range(100):
                try:
                    with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                        break
                except OSError:
                    await asyncio.sleep(.05)
            assert server.poll() is None
            async with async_playwright() as playwright:
                browser = await playwright.chromium.launch(executable_path=shutil.which("chromium"),
                    args=["--use-fake-device-for-media-stream", "--use-fake-ui-for-media-stream"])
                try:
                    await verify(browser, port)
                finally:
                    await browser.close()
        finally:
            server.terminate()


if __name__ == "__main__":
    asyncio.run(main())
