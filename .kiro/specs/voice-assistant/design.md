# Design Document

## Overview

Spec #2 adds a Voice tab, a Write tab, a shared Confirmation_Card, a four-tab root, and a one-page onboarding to the existing iOS 12 app from spec #1 (`visual-intelligence`). It reuses the spec #1 LazarusKit pipeline (static library, `swift test`-covered, Foundation only) and adds parallel request/validate/mock pieces for `POST /v1/ask` and `POST /v1/write`, plus two pure logic units — `History` and `Save_Plan` — and a pure clarification transform. The app layer replaces the `UINavigationController(HomeViewController)` root with a `UITabBarController`, adds `SpeechListener` (microphone + `SFSpeechRecognizer`) and `EventKitSaver` (behind a protocol), and reuses `SpeechReader`, `RetryStateView`, `ResultPresentation`, and the `UI/` factory.

API behavior follows `docs/api-contract.md` v1 (locked). Section references (§) point to that file. This design changes nothing in the contract and adds no endpoints.

This document fully replaces the earlier untracked draft. The earlier draft omitted `/v1/write`, the tab bar, and multi-time editing; none of its structure is carried forward.

### Key constraints (binding)

- **iOS 12.0 only.** UIKit, Foundation, AVFoundation, Speech, and EventKit APIs available in iOS 12.0. No iOS 13+ API, except the iOS 17 EventKit full-access request methods inside `#available(iOS 17.0, *)` (Requirement 18.6). No SF Symbols, no third-party packages. Async work uses closures and GCD. `check-ios12-apis.sh` is a first pass; the iOS 12.0 compile on the build host is authoritative.
- **LazarusKit stays a static library.** Ask_Validator, Write_Validator, History, Mock_API fixtures, `AskService`/`WriteService`, clarification application, and Save_Plan computation live in Foundation-only sources compiled by `Kit_Package` and covered by `swift test`. `SpeechListener` and `EventKitSaver` are app-target only and never enter `Kit_Package` (Requirement 18.7).
- **Contract is locked.** `clientNowString`, `outcome(statusCode:...)`, the 35-second timeout, and the §9 error mapping are reused from spec #1 unchanged.
- **English only (en-US), Dynamic Type everywhere.** Risk labels are always text. Never the words "Apple", "Siri", or the whole word "safe". Never imply a result is definitive.
- **Credentials and privacy.** No audio or Transcript text to disk or logs; History in memory only. "Saved" only after every EventKit write succeeds. No microphone recording or network upload before an explicit tap. No signing keys, profiles, `.ipa`, or real judge codes committed.

## Architecture

### Layer diagram

```
App target (ios/Lazarus, UIKit/AVFoundation/Speech/EventKit)
  AppDelegate ─ builds AppDependencies, chooses root: Onboarding or TabBar
  OnboardingViewController (once, AppSettingsStore flag)
  UITabBarController root
    ├─ Visual  → UINavigationController(HomeViewController)   [spec #1, unchanged except 7.13]
    ├─ Voice   → VoiceViewController ── SpeechListener, SpeechReader, AskService
    ├─ Write   → WriteViewController ── SpeechReader, WriteService
    └─ Settings→ SettingsViewController                       [spec #1 controls]
  ConfirmationCardViewController (modal) ── EventKitSaver  [shared by Voice + Visual]

LazarusKit (ios/LazarusKit/Sources/LazarusKit, Foundation only, swift test)
  AskRequest / WriteRequest  (Encodable request bodies)
  AskResponse / WriteResponse + AskUnknownResult / WriteUnknownResult (models)
  AskValidator / WriteValidator (reuse ActionParser, TextRules)
  History (in-memory buffer, max 6, each ≤1000 UTF-16)
  ClippedText (pure)
  MockAPI (ask/write fixture routing) + Fixtures (ask/write JSON)
  SavePlan (pure builder: Action_Draft → [SaveItem])
  Clarification.apply (pure: option → Action_Draft.start/.times)
  APIClient.ask/.write (reuse outcome(...), clientNowString, 35s timeout)
  AskService / WriteService (mode routing + Retry, next to AnalysisService)

Platform (ios/LazarusKit/Platform, compiled only into the app, never into Kit_Package)
  (unchanged: ImageDownscaler, KeychainTokenStorage)
```

### File layout (new and changed)

LazarusKit `Sources/LazarusKit/` (new, Foundation only):
- `AskModels.swift` — `AskRequest`, `AskResponse`, `AskUnknownResult`.
- `AskValidator.swift` — raw `/v1/ask` bytes → `AskResponse` or `AskUnknownResult`.
- `WriteModels.swift` — `WriteOperation`, `Tone`, `TargetLanguage`, `WriteRequest`, `WriteResponse`, `WriteUnknownResult`.
- `WriteValidator.swift` — raw `/v1/write` bytes → `WriteResponse` or `WriteUnknownResult`.
- `History.swift` — `HistoryItem`, `History` buffer.
- `ClippedText.swift` — `ClippedText.clip(_:limit:)` and `utf16Length`.
- `SavePlan.swift` — `ActionDraft`, `SaveItem`, `SavePlan.build(...)`, clarification `apply(...)`.
- `AskFixtures.swift`, `WriteFixtures.swift` — synthetic ask/write bodies.
- `AskService.swift`, `WriteService.swift` — mode routing and Retry, next to the existing `AnalysisService.swift` (which already lives in `Sources/LazarusKit`).

LazarusKit `Sources/LazarusKit/` (changed):
- `APIClient.swift` — add `ask(...)` and `write(...)` (reuse `outcome`, `clientNowString`, timeout).
- `MockAPI.swift` — add `askOutcome(for:text:now:timeZone:)` and `writeOutcome(for:request:)`; keep `FixtureScenario` raw values.
- `Copy.swift` — add every new fixed string; extend `allFixedStrings`.

App target `ios/Lazarus/` (new):
- `OnboardingViewController.swift`, `VoiceViewController.swift`, `WriteViewController.swift`, `WriteResultCardView.swift`, `ConfirmationCardViewController.swift`.
- `SpeechListener.swift` (Speech + AVAudioEngine), `EventKitSaving.swift` (protocol + `EventKitSaver`), `TabActivityStopping.swift` (protocol the tab bar delegate calls on tab change, 1.6).

App target `ios/Lazarus/` (changed):
- `AppDelegate.swift` — root selection (onboarding vs tab bar), build `SpeechListener`/`EventKitSaver`.
- `HomeViewController.swift` — remove the Settings nav-bar button (now a tab).
- `ResultCardViewController.swift` — add "Review Reminder"/"Review Event" for a present action (supersedes 7.13).
- `Info.plist` — add the six usage strings (Requirement 3.1, 3.2).
- `AppSettingsStore.swift` — add the Onboarding_Flag.

### How the two build systems share sources

Unchanged from spec #1: `Kit_Package` compiles only `Sources/LazarusKit` (Foundation). The Xcode `LazarusKit` static-library target compiles `Sources/LazarusKit` + `Platform`. Every new pure-logic file goes under `Sources/LazarusKit` so `swift test` covers it. `SpeechListener` and `EventKitSaver` are app-target files (they import Speech/AVFoundation/EventKit and UIKit), so they are never in the package (18.7). This keeps `MACH_O_TYPE: staticlib` and avoids shipping any dynamic framework.

### Root-selection flow

```
didFinishLaunching
  ensureDeviceToken()
  if settings.onboardingDone → window.root = TabBarController(visual selected)
  else                       → window.root = OnboardingViewController
Get Started tapped → settings.onboardingDone = true → swap root to TabBarController (Visual selected)
```

### Voice request flow

```
Talk tapped
  if not-determined → request speech + mic auth (3.5); denied/restricted → 5.1 message
  recognizer en-US unavailable → 5.2 message
  SpeechReader.stop() (4.9); start Listening_Session; button → "Done"; show "Listening…" + partials
Done / 60s / error
  Done → final transcript or latest partial after 3s (4.5)
  60s  → stop, put transcript in field, show 60s message, no send (4.7)
  error/interruption → put partial in field, 5.3 message
  empty transcript → 4.8 message, no send
send Ask_Request (Fixture→MockAPI, Live→APIClient) with text=ClippedText(1000), history
  success bytes → AskValidator → AskResponse (or AskUnknownResult)
    display "You said: <text>" + sentences; SpeechReader speaks sentences once (8.2)
    if not Unknown: append user + assistant HistoryItem, trim to 6 (6.6)
    present action → "Review Reminder"/"Review Event"; clarification → option labels text
  failure → ResultPresentation.failure(...) via RetryStateView; keep input text
```

### Write request flow

```
Send tapped
  trimmed empty → 10.5 message; UTF16 length > 4000 → 10.6 message; else
  build Write_Request (op/tone/target rules 11.2–11.5), show "Writing…", disable Send
  Fixture→MockAPI.writeOutcome, Live→APIClient.write (35s)
  success bytes → WriteValidator
    WriteResponse → Write_Result_Card: paragraphs on \n\n, Copy, tap-only Read Aloud, Test data badge for fixture
    WriteUnknownResult → fixed message + Retry, no Copy
  failure → RetryStateView; Retry resends the same Write_Request; keep input text
```

### Confirmation card flow (shared Voice + Visual)

```
Review Reminder/Event (Voice Ask_Response or Visual Explain_Response = Action_Source)
  present modal; Action_Draft = Action_Source.action unchanged (13.4)
  if Action_Source.needsClarification: show "Choose a time:" + one button per option, none selected
    tap option → Clarification.apply: start := option.start; daily/weekly → times := [HH:mm(option.start, device zone)]
  edit Title / Starts (picker) / Repeat / Times (add/edit/remove, ascending, de-dup) / Days (Mon–Sun)
  Save enabled only when: valid title, start non-null, recurrence non-null, no unresolved clarification
    (resolved once an option is tapped or a Starts picker value is confirmed),
    ≥1 time if daily/weekly, ≥1 weekday if weekly  (14.9); else "To save, fill in: …",
    with an unresolved clarification listed as "Starts" (14.10)
Save
  one-time start < now → "Choose a start time in the future.", 0 writes (16.6)
  else build Save_Plan, request Reminders/Calendars auth per type (3.6), write with EKEventStore
  all succeed → "Saved", disable Save + fields (16.8, 16.9); Cancel becomes Done once ≥1 item written (13.6)
  denied/restricted → 16.10/16.11 message + Retry; all fail / no default list → 16.12; partial → 16.13 (names failed times)
  Retry → re-check auth, write only not-yet-written items (16.14)
```

## Components and Interfaces

### Request models (`AskModels.swift`, `WriteModels.swift`)

`AskRequest` is `Encodable` with exactly `text`, `locale`, `history`, `clientNow`, `timeZone` (§6.2). `history` encodes as an array of `{role, text}` objects, `[]` when empty.

```swift
public struct AskRequest: Encodable, Equatable {
    public let text: String        // ClippedText.clip(_, limit: 1000)
    public let locale: String      // "en-US"
    public let history: [HistoryItem]
    public let clientNow: String   // APIClient.clientNowString(now, timeZone)
    public let timeZone: String    // TimeZone.current.identifier
}
```

`WriteRequest` is `Encodable` with exactly `text`, `op`, `tone`, `target`, `locale` (§6.4). `clientNow` and `timeZone` are never encoded (11.5). `tone` and `target` are explicit JSON `null` when not applicable (custom `encode(to:)` like `ExplainImageRequest`), so keys are always present.

```swift
public enum WriteOperation: String { case rewrite, summarize, translate, tone }
public enum Tone: String { case polite, formal, friendly, concise }
public struct TargetLanguage: Equatable { public let tag: String; public let displayName: String } // en-US, es, zh-Hans, tl, vi, ko, fr

public struct WriteRequest: Encodable, Equatable {
    public let text: String        // input trimmed of leading/trailing whitespace
    public let op: String
    public let tone: String?       // selected tone for rewrite/tone; nil otherwise (11.3)
    public let target: String?     // selected tag for translate; nil otherwise (11.4)
    public let locale: String      // "en-US"

    public static func make(op: WriteOperation, tone: Tone, target: TargetLanguage, text: String) -> WriteRequest
}
```

`WriteRequest.make` encodes the 11.2–11.4 rules in one pure place: `tone` is non-nil iff `op ∈ {rewrite, tone}`; `target` is non-nil iff `op == translate`.

### History (`History.swift`)

```swift
public struct HistoryItem: Encodable, Equatable { public enum Role: String { case user, assistant }
    public let role: Role
    public let text: String }      // ClippedText to 1000 on construction

public struct History: Equatable {
    public private(set) var items: [HistoryItem] = []   // oldest first, count ≤ 6
    public static let maxItems = 6
    public static let itemLimit = 1000
    // Append a user item then an assistant item, each ClippedText(1000), then drop oldest to ≤ 6 (6.6).
    public mutating func record(userText: String, assistantSentences: [String])
}
```

`record` appends the sent user `text` and the `sentences` joined by single spaces (both clipped to 1000), then removes oldest until `items.count ≤ 6`. The Voice screen calls `record` only for an Ask_Response other than Ask_Unknown_Result (6.6); it is never called on failure/Unknown (6.7). History is a value held in memory by `VoiceViewController`, empty on every launch (6.8).

### Clipped text (`ClippedText.swift`)

```swift
public enum ClippedText {
    public static func utf16Length(_ s: String) -> Int { s.utf16.count }
    // Trim leading/trailing whitespace, then the longest Character-boundary prefix whose UTF16_Length ≤ limit.
    public static func clip(_ s: String, limit: Int) -> String
}
```

Builds the prefix by appending whole `Character` values while the running UTF-16 count stays ≤ `limit`, so it never splits a grapheme and never exceeds the backend's measure.

### Ask validator (`AskValidator.swift`)

Mirrors `ResponseValidator`: `JSONSerialization` wrapped in `try?`, every read an `as?` cast, no force-unwraps, arrays only iterated. Returns `AskResponse` or `AskUnknownResult`.

```swift
public struct AskResponse: Equatable {
    public let requestId: String; public let source: Source
    public let sentences: [String]
    public let action: ActionItem?
    public let needsClarification: NeedsClarification?
}
public func validate(bytes: Data, source: Source) -> AskValidationResult // .ok(AskResponse) or .unknown(AskResponse=fallback)
```

Rules (Requirement 7): object with all five documented keys present (7.2); undocumented keys ignored (7.3); `requestId` non-empty string, `source` live/fixture (7.4); `sentences` 1–3 non-empty strings, Word_Count ≤ 25 each (7.5); Speakable_Text_Rules via the existing `TextRules` screening (7.6); `action`/`needsClarification` via the existing `ActionParser` (7.7); reject when `needsClarification` is non-null but action is absent (7.8). On any failure return the Ask_Unknown_Result = §8 `/v1/ask` fallback: `sentences ["Sorry, I could not answer that. Please try asking again."]`, `action nil`, `needsClarification nil`, `source` from mode, `requestId` = raw `requestId` when a non-empty string else a client id (same `newId` injection as `UnknownResult`). The §12 voice-reminder example and every valid Ask_Fixture validate unchanged (7.9).

### Write validator (`WriteValidator.swift`)

```swift
public struct WriteResponse: Equatable { public let requestId: String; public let source: Source; public let result: String }
public func validate(bytes: Data, source: Source) -> WriteValidationResult // .ok(WriteResponse) or .unknown
```

Rules (Requirement 11): object with `requestId`, `source`, `result` present; `requestId` non-empty string; `source` live/fixture (11.7); `result` a string, non-empty after trimming, UTF16_Length ≤ 6,000 (11.8; the backend slices `result` to 6,000 UTF-16 units). `result` is kept unchanged, including any URL or Markdown characters (11.9) — no `TextRules` screening here, because the user's own text may contain links. On failure the screen shows the Write_Unknown_Result (fixed text + Retry, no Copy). The §12 blunt-email example and every valid Write_Fixture validate unchanged (11.10).

### API client additions (`APIClient.swift`)

Two methods parallel to `explainImage`, reusing the same session, 35-second timeout, `Authorization: Bearer`, main-queue delivery, and `outcome(data:response:error:)` → `APIOutcome` mapping (§9). No new error mapping is written.

```swift
public func ask(baseURL: URL, body: AskRequest, bearerToken: String, completion: @escaping (APIOutcome) -> Void)
public func write(baseURL: URL, body: WriteRequest, bearerToken: String, completion: @escaping (APIOutcome) -> Void)
public static func askURL(baseURL: URL) -> URL     // <base>/v1/ask
public static func writeURL(baseURL: URL) -> URL   // <base>/v1/write
public static func makeAskRequest(text: String, history: [HistoryItem], now: Date = Date(), timeZone: TimeZone = .current) -> AskRequest
```

A 413 on ask/write maps through the existing `.payloadTooLarge`; the Voice/Write screens show "Something went wrong. Please try again later." with no Choose Again control (9.2). Retry resends the same `text`/`history` with a fresh `clientNow` (9.3) or the same Write_Request (9.4).

### Mock API additions (`MockAPI.swift`)

Keeps the existing `FixtureScenario` cases and raw values unchanged (17.12) and keeps `outcome(for:)` for explain-image. Adds ask/write routing that returns raw bytes (routed through the same validators, 17.11) or a network failure.

```swift
public func askOutcome(for scenario: FixtureScenario, text: String, now: Date = Date(), timeZone: TimeZone = .current) -> APIOutcome
public func writeOutcome(for scenario: FixtureScenario, request: WriteRequest) -> APIOutcome
```

- `.malformed` → bytes that fail Ask_Validator / Write_Validator (17.9).
- `.networkError` → `.retryable(.network)`, so both screens show the Retry_State (17.10).
- Otherwise keyword routing:
  - Ask: `text` contains "remind" (case-insensitive) and the standalone number "8" → the §12 voice-reminder Ask_Fixture, `title` "Take my pills" when `text` contains "pill" else "Daily reminder" (17.4); option `start` values are the next 08:00 and next 20:00 after `now` in `timeZone`, ISO 8601 with the numeric offset, labels "8:00 AM"/"8:00 PM" (17.5). Any other text → generic `sentences ["This is a test answer from Lazarus.", "Switch to Live Backend in Settings to get real answers."]`, action/clarification null (17.6).
  - Write: `op ∈ {rewrite, tone}` and `text` contains "extension" (case-insensitive) → the §12 blunt-email `result` (17.7). Any other → `result "This is a test result from Lazarus.\n\nSwitch to Live Backend in Settings to get a real result."` (17.8).
- Every fixture sets `source "fixture"` (17.11) and contains only synthetic text (17.13).

"Standalone number 8" means an `8` token not adjacent to another digit (so "18"/"80" do not match), checked on whitespace/boundary split.

### Ask/Write services (`AskService.swift`, `WriteService.swift`)

LazarusKit routing objects modeled on `AnalysisService` (which lives in `Sources/LazarusKit`): pick Mock_API (Fixture_Mode, or Live with no Backend_URL) or APIClient, run the shared validator, and deliver `.response`/`.failure` on the main queue. They hold the last sent request for Retry (9.3, 9.4). `AskService` owns the in-memory `History` and calls `record` only for an Ask_Response other than the Ask_Unknown_Result (6.6, 6.7). They are Foundation-only, so they live in `Sources/LazarusKit` and `swift test` covers their routing and Retry rules.

### Save plan and clarification (`SavePlan.swift`)

Pure logic, Foundation only, so `swift test` covers it. Uses a `Calendar` whose `timeZone` is supplied by the caller (device zone in the app; fixed in tests).

```swift
public struct ActionDraft: Equatable {
    public var type: ActionType
    public var title: String
    public var start: Date?          // resolved first-occurrence anchor
    public var recurrence: Recurrence?
    public var times: [String]       // "HH:mm", ascending, unique
    public var days: [Weekday]       // weekly only
}

public struct SaveItem: Equatable { public let type: ActionType; public let title: String; public let firstOccurrence: Date; public let hhmm: String? }

public enum SavePlan {
    // 16.1/16.2: none → one item at start; daily/weekly → one item per time, each the earliest
    // instant ≥ start with that time of day (and, weekly, on a selected weekday).
    public static func build(_ draft: ActionDraft, calendar: Calendar) -> [SaveItem]
    public static func isPastOneTime(_ draft: ActionDraft, now: Date) -> Bool   // 16.6
    // 14.4/14.5: set start from the option; for daily/weekly also set the single HH:mm time.
    public static func applyClarification(_ draft: ActionDraft, optionStart: Date, calendar: Calendar) -> ActionDraft
}
```

First-occurrence rule: for each `HH:mm`, start from `start`'s day at that time; if that instant is before `start`, step forward one day at a time (weekly: to the next selected weekday) until the instant is `≥ start`. Items are produced one per `times` value for daily/weekly, one at `start` for `none`. The app maps each `SaveItem` to an `EKReminder` (due components + alarm at due) or `EKEvent` (start, end +60 min, alarm at start) and attaches a no-end recurrence rule for daily/weekly (16.3–16.5).

### Speech listener (`SpeechListener.swift`, app target)

Wraps `SFSpeechRecognizer(locale: en-US)` + `AVAudioEngine`. Requests speech + microphone authorization on the first Talk tap when not determined (3.5); records only after Talk (4.3); emits partials; stops on Done (final, or latest partial after 3 s), on the 60-second limit, on error/interruption, or on leaving the tab (1.6). Switches the `AVAudioSession` to record and back to `SpeechReader`'s `.playback` so a reply plays on the built-in speaker (4.10). Keeps audio and Transcript in memory only (4.11). It is excluded from `Kit_Package` (18.7).

```swift
protocol SpeechListening: AnyObject {
    var onPartial: ((String) -> Void)? { get set }
    var onFinal: ((String) -> Void)? { get set }
    var onUnavailable: ((SpeechUnavailable) -> Void)? { get set }   // denied, restricted, recognizerUnavailable, audioError
    func start(); func stop()
}
```

### EventKit saver (`EventKitSaving.swift`, app target)

Behind a protocol so the Confirmation_Card logic is testable with a fake. Requests access per entity type (Reminders for reminder, Calendars for event) on first Save when not determined (3.6), reports per-item success/failure for partial-failure handling (16.13), and retries only the failed items (16.14). Uses `requestFullAccessToReminders`/`requestFullAccessToEvents` inside `#available(iOS 17.0, *)` and `requestAccess(to:)` otherwise; the iOS 17 path needs the Info.plist keys in 3.2. These are the only post-iOS 12 calls allowed (18.6), and the iOS 12.0 build-host compile checks the `#available` guard. Excluded from `Kit_Package` (18.7).

### UI components (app target)

Reuse `ScrollingStackView`, `UIFactory`, `Palette`, `WrappingButton`, `InsetTextField`, `RetryStateView`, and `SpeechReader`. Every new screen uses Dynamic Type text styles with `adjustsFontForContentSizeCategory = true`, wraps labels, and stays reachable by scrolling at the largest accessibility size (18.1, 18.2). Tab items use system titles only, no images (1.2, 18.3). All new fixed strings are defined in `Copy` (18.4) and excluded from the "Apple"/"Siri"/"safe" words (18.5).

- `OnboardingViewController` — one sentence per tab, the Privacy_Copy verbatim, and a "Get Started" control; requests no permission and touches no photos/mic/reminders/calendars (2.2–2.6).
- `VoiceViewController` — Talk, "Or type your question" field, Ask, Privacy_Copy, transcript, reply, Test data mode label in Fixture_Mode, the "Try: Remind me every day at 8" preset in Fixture_Mode (17.2), and the Review control for a present action.
- `WriteViewController` + `WriteResultCardView` — "Paste or type your text", operation/tone/target choices shown with text or a check mark, Send, Privacy_Copy, Test data mode label, the "Try: Maya's email" preset (17.3), and the result card with Copy (sets `UIPasteboard.general.string`) and tap-only Read Aloud.
- `ConfirmationCardViewController` — the fields, clarification option buttons, multi-time editing, Save/Cancel/Done, and the save-status messages; shared by Voice and Visual (supersedes spec #1 7.13).

State preservation (1.7): `VoiceViewController` and `WriteViewController` hold their input text and last displayed result in memory, so returning to the tab restores them. Changing tabs stops the `SpeechReader` and ends any Listening_Session without sending (1.6).

## Data Models

New LazarusKit models: `AskRequest`, `AskResponse`, `WriteOperation`, `Tone`, `TargetLanguage`, `WriteRequest`, `WriteResponse`, `HistoryItem`, `History`, `ActionDraft`, `SaveItem`. Reused from spec #1: `Source`, `ActionItem`, `ActionType`, `Recurrence`, `Weekday`, `NeedsClarification`, `ClarificationOption`, `APIOutcome`, `RetryKind`, `ExplainResponse`. `ActionDraft` uses a resolved `Date` for `start`; the ISO-8601 string from `action.start`/`option.start` is parsed with the same zone-aware parsing the `ActionParser` already validates.

## Error Handling

- Both validators are total: any bytes return a value, never a trap. Malformed bytes become the Ask_Unknown_Result or the Write_Unknown_Result.
- Request failures reuse spec #1 Requirement 10 mapping via `ResultPresentation.failure(for:hasJudgeCode:)` and `RetryStateView` (9.1). 413 shows the generic message with no Choose Again (9.2). `rate-limited` keeps Retry disabled for `Retry-After` seconds (9.5). Input text is preserved on failure (9.6).
- Voice input failures (denied/restricted, recognizer unavailable, audio error, empty transcript, 60-second stop) show the fixed Requirement 4/5 messages and are not read aloud (out-of-scope note).
- EventKit: "Saved" appears only after every Save_Item succeeds (16.9); denial, no default list, total failure, and partial failure each have a distinct message and a Retry that writes only the unwritten items.
- All completion handlers run on the main queue, so UI updates never touch UIKit off-thread.

## Testing Strategy

**Dual approach.** Property tests cover the pure logic across a large input space; unit/example tests cover fixed strings, field boundaries, and examples. UIKit/AVFoundation/Speech/EventKit behavior (tab bar, onboarding, listening, read-aloud, pickers, EventKit writes, Dynamic Type) has no automated test: the app target has no test target and `Kit_Package` is Foundation-only. It is checked by the iOS 12.0 build-host compile and by the user's on-device run.

**Property suite mechanics** (Requirement 19): `swift test` in `ios/LazarusKit`, macOS, no simulator, no third-party packages; reuse `SeededRNG`, `PBTSeed`, and `runProperty` from spec #1 with the same `LAZARUS_PBT_SEED` and base-seed printing (19.3). Ask_Validator and Write_Validator each run ≥ 1,000 seeded cases mixing random bytes, random JSON, and mutated valid fixtures. Each property test is tagged **Feature: voice-assistant, Property {n}: {text}**.

**Unit/example tests** (Requirement 19.1, 19.2): Ask_Request keys and Clipped_Text limits; History rules (6.4, 6.6, 6.7); Write_Request keys and the `tone`/`target` rules (11.2–11.5); Mock_API keyword matching (17.4–17.8); clarification (14.4, 14.5); Save_Plan (16.1, 16.2); and that the §12 voice-reminder and blunt-email examples and every valid Ask_Fixture/Write_Fixture validate unchanged (19.2). Every existing spec #1 test must still pass (19.4).

**Build verification** (Requirement 20): run `swift test` in `ios/LazarusKit` and record the pass/fail and test count; run `check-ios12-apis.sh` over all `ios/` Swift files; run `./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus` (Debug) and the Build_Check (Release, exit 0 with `REMOTE_XCODEBUILD_OK (Release)`). Record each check separately in `docs/KIRO_LOG.md` with the local `git rev-parse HEAD`, whether `ios/` had uncommitted changes when each build-host check ran, each change, and each outcome, and state that no signed install and no on-device run were performed unless they were (20.4, 20.5). The repository keeps zero signing keys, profiles, signed builds, `.ipa` files, or real judge codes (20.6).

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system — essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

### Property 1: Ask_Validator is total and never traps

*For any* sequence of bytes — random bytes, random JSON values, or arbitrarily mutated valid `/v1/ask` responses — `AskValidator.validate(bytes:source:)`, including the `ActionParser` it calls, returns an `AskResponse` value without a runtime trap, overflow, force-unwrap failure, or out-of-bounds access, for both caller sources.

**Validates: Requirements 7.1, 19.3**

### Property 2: Malformed ask input yields the exact Ask_Unknown_Result

*For any* input that is not a JSON object, is missing one of the five documented keys, or fails any Requirement 7 rule, `AskValidator.validate(bytes:source:)` returns the Ask_Unknown_Result whose content fields exactly equal the §8 `/v1/ask` fallback — `sentences == ["Sorry, I could not answer that. Please try asking again."]`, `action == nil`, `needsClarification == nil` — with `source` equal to the current mode and `requestId` equal to the raw response's `requestId` when it is a non-empty string, otherwise a client-generated identifier.

**Validates: Requirements 7.2, 7.4, 7.5, 7.6, 7.7, 7.8, 19.3**

### Property 3: Valid ask responses are accepted unchanged

*For any* response that satisfies every Requirement 7 rule, `AskValidator.validate(bytes:source:)` returns an `AskResponse` whose `requestId`, `source`, `sentences`, `action`, and `needsClarification` equal the values carried in the input, with no field dropped or rewritten. In particular the §12 voice-reminder example and every valid Ask_Fixture pass through unchanged.

**Validates: Requirements 7.3, 7.9, 19.2**

### Property 4: Write_Validator is total and never traps

*For any* sequence of bytes — random bytes, random JSON values, or arbitrarily mutated valid `/v1/write` responses — `WriteValidator.validate(bytes:source:)` returns a value (a `WriteResponse` or the Write_Unknown_Result) without a runtime trap, for both caller sources.

**Validates: Requirements 11.6, 19.3**

### Property 5: Write validation preserves valid results and rejects malformed ones

*For any* input that is not a JSON object, is missing `requestId`/`source`/`result`, has a non-string or non-`live`/`fixture` `source`, or has a `result` that is non-string, empty after trimming, or longer than 6,000 UTF-16 code units, `WriteValidator.validate(bytes:source:)` returns the Write_Unknown_Result; and *for any* response that satisfies every Requirement 11 rule it returns a `WriteResponse` whose `result` equals the input `result` byte-for-byte, including any URL or Markdown characters.

**Validates: Requirements 11.7, 11.8, 11.9, 11.10, 19.2**

### Property 6: Clipped_Text is trimmed, bounded, and a grapheme-safe prefix

*For any* string `s` and limit `n ≥ 0`, `ClippedText.clip(s, limit: n)` returns a value that is trimmed of leading and trailing whitespace, has `utf16Length ≤ n`, is a `Character`-boundary prefix of the trimmed string, and equals the trimmed string whenever the trimmed string's `utf16Length ≤ n`.

**Validates: Requirements 6.2, 6.6**

### Property 7: History stays ordered and capped

*For any* sequence of successful exchanges recorded into a `History`, after each `record(userText:assistantSentences:)` the item count is at most 6, every item's `text` has `utf16Length ≤ 1000`, the last two items are the sent user text and the space-joined assistant sentences (each clipped to 1000) in that order, and the remaining items are the most recent previous items in their original oldest-first order.

**Validates: Requirements 6.4, 6.6**

### Property 8: Write_Request field rules hold for every selection

*For any* `(WriteOperation, Tone, TargetLanguage, text)` selection, the `WriteRequest` built by `WriteRequest.make` encodes exactly the keys `text`, `op`, `tone`, `target`, `locale` (never `clientNow` or `timeZone`), with `tone` non-null if and only if `op ∈ {rewrite, tone}` and `target` non-null if and only if `op == translate`, and `locale == "en-US"`.

**Validates: Requirements 11.2, 11.3, 11.4, 11.5**

### Property 9: Mock_API routes ask and write requests by keyword

*For any* ask `text` that contains "remind" (case-insensitive) and the standalone number "8", `MockAPI.askOutcome` returns the voice-reminder Ask_Fixture with `title` "Take my pills" when `text` contains "pill" and "Daily reminder" otherwise; *for any* ask `text` without those keywords it returns the generic Ask_Fixture; *for any* write request with `op ∈ {rewrite, tone}` whose `text` contains "extension" it returns the blunt-email Write_Fixture, and otherwise the generic Write_Fixture. Every returned fixture carries `source "fixture"` and passes its validator unchanged.

**Validates: Requirements 17.4, 17.6, 17.7, 17.8, 17.11**

### Property 10: Reminder fixture option times are the next 08:00 and 20:00

*For any* current instant `now` and device time zone, the voice-reminder Ask_Fixture's two options have `start` equal to the earliest 08:00 and the earliest 20:00 strictly after `now` in that zone, each formatted as ISO 8601 with the zone's numeric UTC offset, with labels "8:00 AM" and "8:00 PM".

**Validates: Requirements 17.5**

### Property 11: Clarification application sets start and the single recurring time

*For any* Action_Draft and any chosen clarification option, `SavePlan.applyClarification` returns a draft whose `start` equals the option's `start`; when the draft's `recurrence` is `"daily"` or `"weekly"` its `times` becomes the single `HH:mm` value of the option's `start` in the device time zone, and when the recurrence is `"none"` or `null` its `times` is left unchanged.

**Validates: Requirements 14.4, 14.5**

### Property 12: Save_Plan count and first-occurrence rule

*For any* complete Action_Draft, `SavePlan.build` returns exactly one `SaveItem` at `start` when `recurrence` is `"none"`, and otherwise one `SaveItem` per `times` value; and each `SaveItem`'s first occurrence has that value's time of day, is the earliest instant at or after `start` with that time of day, and, for `"weekly"`, falls on one of the selected weekdays.

**Validates: Requirements 16.1, 16.2**
