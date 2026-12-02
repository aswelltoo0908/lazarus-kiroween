---
inclusion: always
---

# Product

Lazarus gives an iPhone 6 on iOS 12 a few AI-assisted everyday tools. Kiroween 2026, Resurrection track. Submission deadline: Dec 4, 2026, 14:00 PT.

## Scope
- First release: screenshot risk guidance. Defer voice and the Share Extension until that flow works on the device.
- Use synthetic screenshots, labels, and messages for tests and the demo.
- API behavior is defined in `docs/api-contract.md` (v1, locked).

## Core journeys
- Grandpa Joe screenshots a suspicious "USPS" text, taps Choose from library, and gets a scam warning: forward it to 7726 and report it at ReportFraud.ftc.gov.
- Grandpa Joe photographs a pill bottle and gets a plain summary of what the label says.
- Grandpa Joe says "Remind me every day at 8", picks 8 AM on the confirmation card, and the reminder is saved with EventKit.
- Maya rewrites a blunt email to her professor, taps Copy, and pastes it back into her mail app.
- Maya photographs a menu or manual in another language and reads it in English.

## UI
- English only (en-US). All text uses Dynamic Type.
- Risk levels always show a text label (High, Medium, Low, Unknown), never color alone.
- Voice replies are read aloud automatically. Image and writing results are read aloud only when the user taps.
- Show a risk level, a short reason, and an action through an official channel. Never imply a result is definitive, and never call something "safe".
- Malformed or inconclusive responses show an Unknown result. Request failures show an actionable retry state.
- Show "Saved" only after the user confirms the card and EventKit reports success.
- Never use Apple or Siri names or logos in the app name or UI.

## Privacy
- Privacy copy: "Lazarus only reads or uploads when you tap. Our server never stores your text or photos."
- Never read the photo library, record audio, or upload a selected image before an explicit user tap.
