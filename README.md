# Lazarus
A Kiroween 2026 **Resurrection** project. Lazarus gives an iPhone 6 on iOS 12.5.7 a few AI-assisted everyday tools without modifying the operating system.

## Live judge portal
Try it in a browser, no install needed: **https://iyjuqlx2pmu3kfgnpguupgfuhi0auvkk.lambda-url.us-east-2.on.aws/demo**

## What the iOS app does
- **Visual Intelligence & Scam Shield:** pick a screenshot or photo, tap to submit, and get a risk level (High, Medium, Low, Unknown), a short reason, and a step through an official channel such as 7726 or ReportFraud.ftc.gov. Pill-label and foreign-language photos get a plain-English summary or translation.
- **Voice Assistant:** speak a request such as "Remind me every day at 8". A confirmation card asks for AM or PM and shows "Saved" only after you confirm and EventKit reports success.
- **Writing Tools:** rewrite a blunt message, then tap Copy to paste it into another app.

All three call one shared `/v1` backend: AWS Lambda, Amazon Bedrock (Nova 2 Lite), and DynamoDB, with zero retention of your text or photos. Lazarus only reads or uploads when you tap.

## Status
The app targets iOS 12.0 and builds unsigned on the build host. Signed installation and on-device runs on an iPhone 6 are tested by hand, not by CI. To test on a device, open Settings and tap **Use Official Cloud URL**. It fills the backend address and switches to live mode.

## Quick verification
```sh
cd ios/LazarusKit && swift test          # unit and property tests
scripts/check-ios12-apis.sh              # scans for APIs newer than iOS 12
curl https://iyjuqlx2pmu3kfgnpguupgfuhi0auvkk.lambda-url.us-east-2.on.aws/v1/health
```

## Kiro and docs
- Steering: [`.kiro/steering/`](.kiro/steering)
- Hooks: [`.kiro/hooks/`](.kiro/hooks)
- Specs: [`.kiro/specs/`](.kiro/specs)
- API contract (v1, locked): [`docs/api-contract.md`](docs/api-contract.md)
- Development log: [`docs/KIRO_LOG.md`](docs/KIRO_LOG.md)

## License
[MIT](LICENSE)
