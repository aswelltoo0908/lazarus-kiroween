# Lazarus
A Kiroween 2026 **Resurrection** project. Lazarus gives an iPhone 6 on iOS 12.5.7 a few AI-assisted everyday tools without modifying the operating system.

## Live judge portal
Try it in a browser, no install needed: **https://iyjuqlx2pmu3kfgnpguupgfuhi0auvkk.lambda-url.us-east-2.on.aws/demo**

## What the iOS app does
- **Ask, the V6 Unified Multimodal Omnibar** (`AssistantHubViewController`): one feed for typed or spoken questions, questions about a photo or screenshot, and writing help. Each turn goes to `/v1/turn` through `TurnService` in LazarusKit, which also has an offline fixture mode.
- **Calendar and Reminders:** when a reply contains an event or a reminder, a confirmation card asks for AM or PM if needed and saves it with EventKit (`EKEvent`, `EKReminder`). "Saved" appears only after you confirm and EventKit reports success.
- **Visual Intelligence & Scam Shield** (Visual tab): pick a screenshot or photo, tap to submit, and get a risk level (High, Medium, Low, Unknown), a short reason, and a step through an official channel such as 7726 or ReportFraud.ftc.gov. You can add an optional question about the photo.
- **Writing Tools** (Write tab): rewrite a blunt message, then tap Copy to paste it into another app.
- **Mascot:** a short splash intro and a 3-state animated mascot (idle, working, done) that shows what the assistant is doing.

Every tab calls the same `/v1` backend: AWS Lambda, Amazon Bedrock (Nova 2 Lite), and DynamoDB, with zero retention of your text or photos. Lazarus only reads or uploads when you tap.

## Status
The app targets iOS 12.0 with pure UIKit and no third-party dependencies. Signed installation and on-device runs on an iPhone 6 are tested by hand, not by CI; [`docs/KIRO_LOG.md`](docs/KIRO_LOG.md) records which builds and device tests were run for each revision. On first launch the app uses the official cloud backend in live mode. **Settings > Use Official Cloud URL** restores that address.

## Quick verification
```sh
cd ios/LazarusKit && swift test          # unit and property tests
scripts/check-ios12-apis.sh              # scans for APIs newer than iOS 12
curl https://iyjuqlx2pmu3kfgnpguupgfuhi0auvkk.lambda-url.us-east-2.on.aws/v1/health
```

## Kiro and docs
- Steering: [`.kiro/steering/`](.kiro/steering)
- Hooks: [`.kiro/hooks/`](.kiro/hooks)
- Specs: [`.kiro/specs/`](.kiro/specs): `visual-intelligence`, `voice-assistant`, and [`cloud-brain-prompts`](.kiro/specs/cloud-brain-prompts) (prompt upgrade for `/v1/ask` and `/v1/explain-image`)
- API contract (v1, locked): [`docs/api-contract.md`](docs/api-contract.md)
- Development log: [`docs/KIRO_LOG.md`](docs/KIRO_LOG.md)

## License
[MIT](LICENSE)
