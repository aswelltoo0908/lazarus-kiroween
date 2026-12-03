# Implementation Plan: Voice Assistant (spec #2)

## Overview

Swift 5 on iOS 12.0, building on the spec #1 codebase. Work goes in three stages:

1. LazarusKit pure logic in `ios/LazarusKit/Sources/LazarusKit` (Foundation only), covered by `swift test` in `ios/LazarusKit`: copy strings, Clipped_Text, History, ask/write models, Ask_Validator and Write_Validator, fixtures, Mock_API ask/write routing, `APIClient.ask`/`write`, Ask/Write services, and `SavePlan` (build, clarification, draft editing helpers).
2. App layer in `ios/Lazarus`: Info.plist keys, Onboarding_Flag, onboarding and tab bar root, Voice tab with `SpeechListener`, the Confirmation_Card with `EventKitSaver`, shared by Voice and Visual (this replaces spec #1 Requirement 7.13), and then the Write tab with the Write_Result_Card.
3. Verification: API_Scan, `swift test`, the remote Debug sync check, the Release Build_Check, a repository hygiene check, and a `docs/KIRO_LOG.md` entry.

Each new pure-logic file goes under `Sources/LazarusKit`, so the Xcode static-library target and `Kit_Package` both pick it up without `project.yml` changes. `SpeechListener` and `EventKitSaver` stay in the app target (Requirement 18.7). New tests go in `ios/LazarusKit/Tests/LazarusKitTests/` and reuse `SeededRNG`, `PBTSeed`, `runProperty`, and `LAZARUS_PBT_SEED` from spec #1.

## Tasks

- [x] 1. Add fixed copy, Clipped_Text, and History to LazarusKit
  - [x] 1.1 Add every new fixed string to `Copy.swift`
    - Onboarding sentences (one per tab), "Get Started", tab titles "Visual", "Voice", "Write", "Settings"
    - Voice strings: "Talk", "Done", "Or type your question", "Ask", "Listening…", "Checking…", "You said: ", "Stop Reading", "Read Aloud", "Review Reminder", "Review Event", "Try: Remind me every day at 8", and the messages in Requirements 4.7, 4.8, 5.1, 5.2, 5.3, 5.6
    - Ask_Unknown_Result sentence "Sorry, I could not answer that. Please try asking again." and generic ask fixture sentences (17.6)
    - Write strings: "Paste or type your text", the four Write_Operation labels, Tone labels, Target_Language names, "Send", "Writing…", "Copy", "Copied", "Try: Maya's email", and the messages in 10.5, 10.6, 12.7
    - Confirmation_Card strings: "Reminder", "Event", field names, "Not set", "Choose a time:", "One time", "Daily", "Weekly", Mon–Sun, "Add Time", "Remove", "Save", "Saving…", "Saved", "Cancel", "Done", "Retry", "To save, fill in: ", and the messages in 14.2, 15.5, 16.6, 16.10–16.13
    - Extend `allFixedStrings` with every new string so the existing spec #1 word-ban test also screens them for "Apple", "Siri", and the whole word "safe"
    - _Requirements: 2.2, 2.4, 18.4, 18.5_

  - [x] 1.2 Create `ClippedText.swift`
    - `utf16Length(_:)` and `clip(_:limit:)`: trim leading and trailing whitespace, then append whole `Character` values while the UTF-16 count stays within the limit
    - _Requirements: 6.2, 6.6_

  - [x] 1.3 Create `History.swift`
    - `HistoryItem` (`role` user/assistant, `text` clipped to 1,000, `Encodable` as `{role, text}`)
    - `History` value with `items` oldest first, `maxItems = 6`, `itemLimit = 1000`, and `record(userText:assistantSentences:)` that appends the user item, then the space-joined sentences as the assistant item, then drops oldest items until 6 remain
    - _Requirements: 6.4, 6.6, 6.8_

  - [x] 1.4 Write unit tests for Clipped_Text and History in `ClippedTextHistoryTests.swift`
    - Clip at exactly 1,000 UTF-16 units, at 1,001, with a multi-unit emoji or combining sequence straddling the limit, and whitespace-only input
    - History: empty encodes as `[]`; four exchanges keep the last six items oldest first; long sentences clip to 1,000
    - _Requirements: 6.2, 6.4, 6.6, 19.1_

  - [x] 1.5 Write property test for Clipped_Text in `ClippedTextPropertyTests.swift`
    - **Property 6: Clipped_Text is trimmed, bounded, and a grapheme-safe prefix**
    - **Validates: Requirements 6.2, 6.6**

  - [x] 1.6 Write property test for History in `HistoryPropertyTests.swift`
    - **Property 7: History stays ordered and capped**
    - **Validates: Requirements 6.4, 6.6**

- [x] 2. Add ask and write request and response models
  - [x] 2.1 Create `AskModels.swift`
    - `AskRequest` (`Encodable`, exactly `text`, `locale`, `history`, `clientNow`, `timeZone`), `AskResponse`, `AskValidationResult` (`.ok` / `.unknown`), and an Ask_Unknown_Result factory that takes the mode `Source`, an optional raw `requestId`, and the injected `newId` used by spec #1 `UnknownResult`
    - _Requirements: 6.1, 6.3, 6.4, 7.2_

  - [x] 2.2 Create `WriteModels.swift`
    - `WriteOperation` (`rewrite`, `summarize`, `translate`, `tone`), `Tone`, `TargetLanguage` with the seven fixed tags and display names and English (`en-US`) as default
    - `WriteRequest` with a custom `encode(to:)` that always writes `tone` and `target` keys (explicit `null` when not applicable) and never writes `clientNow` or `timeZone`
    - `WriteRequest.make(op:tone:target:text:)`: trims `text`, sets `tone` only for rewrite/tone, `target` only for translate, `locale` "en-US"
    - `WriteResponse` and `WriteValidationResult` (`.ok` / `.unknown`)
    - _Requirements: 10.2, 10.3, 11.2, 11.3, 11.4, 11.5_

  - [x] 2.3 Write unit tests for request bodies in `RequestModelTests.swift`
    - Decode the encoded `AskRequest` with `JSONSerialization` and assert exactly the five keys, `locale` "en-US", and `clientNow` with a numeric UTC offset
    - For each Write_Operation assert exactly the five keys, `tone`/`target` null or set per 11.3 and 11.4, and no `clientNow`/`timeZone`
    - _Requirements: 6.3, 6.4, 11.2, 11.3, 11.4, 11.5, 19.1_

  - [x] 2.4 Write property test for Write_Request field rules in `WriteRequestPropertyTests.swift`
    - **Property 8: Write_Request field rules hold for every selection**
    - **Validates: Requirements 11.2, 11.3, 11.4, 11.5**

- [x] 3. Implement Ask_Validator, Write_Validator, and fixtures
  - [x] 3.1 Create `AskValidator.swift`
    - Mirror `ResponseValidator`: `try? JSONSerialization`, `as?` casts only, no force-unwraps
    - Require the five keys; ignore undocumented keys; check `requestId`, `source`, `sentences` (1–3 non-empty, Word_Count ≤ 25, `TextRules` Speakable_Text_Rules); parse `action` and `needsClarification` with the existing `ActionParser`; reject non-null `needsClarification` without an action
    - Return the Ask_Unknown_Result on any failure, keeping a non-empty raw `requestId`
    - _Requirements: 7.1, 7.2, 7.3, 7.4, 7.5, 7.6, 7.7, 7.8_

  - [x] 3.2 Create `WriteValidator.swift`
    - Require `requestId` (non-empty string), `source` (live/fixture), and `result` (string, non-empty after trimming, UTF16_Length at most 6,000)
    - Keep `result` unchanged with no `TextRules` screening; return `.unknown` on any failure
    - _Requirements: 11.6, 11.7, 11.8, 11.9_

  - [x] 3.3 Create `AskFixtures.swift` and `WriteFixtures.swift`
    - §12 voice-reminder Ask_Fixture builder taking `title`, `now`, and `timeZone`; option `start` values are the next 08:00 and next 20:00 strictly after `now`, ISO 8601 with numeric offset, labels "8:00 AM" and "8:00 PM"
    - Generic Ask_Fixture (17.6), §12 blunt-email Write_Fixture, generic Write_Fixture with `\n\n` (17.8), and malformed ask/write bytes
    - `source` "fixture" everywhere; synthetic text only
    - _Requirements: 17.4, 17.5, 17.6, 17.7, 17.8, 17.9, 17.11, 17.13_

  - [x] 3.4 Write unit tests for both validators in `AskWriteValidatorTests.swift`
    - The §12 voice-reminder and blunt-email examples and every valid Ask_Fixture and Write_Fixture validate with all fields unchanged
    - One rejection example per rule in 7.2–7.8 and 11.7–11.8; a `result` with a URL and a "- " list line passes unchanged (11.9)
    - _Requirements: 7.9, 11.9, 11.10, 19.2_

  - [x] 3.5 Add ask and write generators in `AskWriteGenerators.swift`
    - Seeded generators for random bytes, random JSON values, and mutated valid ask/write responses (drop key, wrong type, empty string, 0 or 4 sentences, 26-word sentence, URL/emoji/"safe" sentence, 6,001-character result), reusing `SeededRNG`
    - _Requirements: 19.3_

  - [x] 3.6 Write property test for Ask_Validator totality in `AskTotalityPropertyTests.swift`
    - Required by Requirement 19.3: 1,000 seeded cases with spec #1 seed printing
    - **Property 1: Ask_Validator is total and never traps**
    - **Validates: Requirements 7.1, 19.3**

  - [x] 3.7 Write property test for the Ask_Unknown_Result in `AskUnknownPropertyTests.swift`
    - Required by Requirement 19.3
    - **Property 2: Malformed ask input yields the exact Ask_Unknown_Result**
    - **Validates: Requirements 7.2, 7.4, 7.5, 7.6, 7.7, 7.8, 19.3**

  - [x] 3.8 Write property test for valid ask responses in `AskValidPropertyTests.swift`
    - **Property 3: Valid ask responses are accepted unchanged**
    - **Validates: Requirements 7.3, 7.9, 19.2**

  - [x] 3.9 Write property test for Write_Validator totality in `WriteTotalityPropertyTests.swift`
    - Required by Requirement 19.3: 1,000 seeded cases
    - **Property 4: Write_Validator is total and never traps**
    - **Validates: Requirements 11.6, 19.3**

  - [x] 3.10 Write property test for write validation in `WriteValidationPropertyTests.swift`
    - Required by Requirement 19.3
    - **Property 5: Write validation preserves valid results and rejects malformed ones**
    - **Validates: Requirements 11.7, 11.8, 11.9, 11.10, 19.2**

- [x] 4. Checkpoint - Ensure all tests pass
  - Run `swift test` in `ios/LazarusKit`; every spec #1 test and every new test must pass. Ensure all tests pass, ask the user if questions arise.
  - _Requirements: 19.4_

- [x] 5. Add Mock_API routing, API client methods, and Ask/Write services
  - [x] 5.1 Extend `MockAPI.swift` with `askOutcome(for:text:now:timeZone:)` and `writeOutcome(for:request:)`
    - `.malformed` returns the malformed bytes; `.networkError` returns `.retryable(.network)`
    - Ask: "remind" (case-insensitive) plus a standalone "8" (not adjacent to another digit) returns the reminder fixture with "Take my pills" when "pill" is present, else "Daily reminder"; anything else returns the generic fixture
    - Write: `op` rewrite/tone with "extension" (case-insensitive) returns the blunt-email fixture; anything else returns the generic fixture
    - Leave `FixtureScenario` cases, raw values, and `outcome(for:)` unchanged
    - _Requirements: 17.4, 17.6, 17.7, 17.8, 17.9, 17.10, 17.12_

  - [x] 5.2 Extend `APIClient.swift` with `ask` and `write`
    - `askURL`/`writeURL` (`<base>/v1/ask`, `<base>/v1/write`), `makeAskRequest(text:history:now:timeZone:)` using `ClippedText.clip(_, limit: 1000)` and the existing `clientNowString`
    - Both methods: `POST`, `Content-Type: application/json`, `Authorization: Bearer`, the existing 35-second timeout, `outcome(data:response:error:)` mapping, main-queue delivery
    - _Requirements: 6.1, 6.2, 6.3, 6.5, 11.1_

  - [x] 5.3 Extend `ResultPresentation.swift` for Voice and Write failures
    - Add a Voice/Write failure context that reuses the spec #1 Requirement 10 messages and Retry rules, maps 413 to "Something went wrong. Please try again later." with no "Choose Again" control, and keeps the `Retry-After` disable for `rate-limited`
    - _Requirements: 9.1, 9.2, 9.5_

  - [x] 5.4 Create `AskService.swift` and `WriteService.swift` in LazarusKit
    - Route like `AnalysisService`: Fixture_Mode (or Live with no Backend_URL) to Mock_API with zero network requests, Live_Mode to `APIClient`; run the shared validator on every outcome's bytes; deliver on the main queue
    - `AskService` owns the in-memory `History`, calls `record` only for an Ask_Response other than the Ask_Unknown_Result, keeps the last `text` and `history` for Retry, and rebuilds `clientNow` on each Retry
    - `WriteService` keeps the last Write_Request and resends it unchanged on Retry
    - _Requirements: 6.6, 6.7, 6.8, 9.3, 9.4, 17.1, 17.11_

  - [x] 5.5 Write unit tests for Mock_API ask/write routing in `MockAPIAskWriteTests.swift`
    - "Remind me every day at 8" → "Daily reminder"; "Remind me to take my pill at 8" → "Take my pills"; "remind me at 18" and "at 80" → generic; Maya's email with rewrite and tone → blunt email, with summarize → generic
    - Malformed scenario fails both validators; network scenario returns `.retryable(.network)`; existing `FixtureScenario` raw values unchanged
    - _Requirements: 17.4, 17.6, 17.7, 17.8, 17.9, 17.10, 17.12, 19.1_

  - [x] 5.6 Write unit tests for `APIClient.ask` and `write` in `APIClientAskWriteTests.swift`
    - Use the stubbing approach in the existing `APIClientTests.swift`; assert URL, method, headers, body keys, 35-second timeout, 413 → `.payloadTooLarge`, and main-queue completion
    - _Requirements: 6.1, 6.5, 9.2, 11.1_

  - [x] 5.7 Write unit tests for the services in `AskWriteServiceTests.swift`
    - Fixture_Mode makes zero network calls; History grows on a valid reply and stays unchanged on failure and on the Ask_Unknown_Result; Ask Retry resends the same `text` and `history` with a new `clientNow`; Write Retry resends an equal Write_Request
    - _Requirements: 6.6, 6.7, 9.3, 9.4, 17.1_

  - [x] 5.8 Write property test for Mock_API keyword routing in `MockAPIRoutingPropertyTests.swift`
    - **Property 9: Mock_API routes ask and write requests by keyword**
    - **Validates: Requirements 17.4, 17.6, 17.7, 17.8, 17.11**

  - [x] 5.9 Write property test for reminder fixture option times in `ReminderFixturePropertyTests.swift`
    - **Property 10: Reminder fixture option times are the next 08:00 and 20:00**
    - **Validates: Requirements 17.5**

- [x] 6. Implement Save_Plan and Confirmation_Card logic in LazarusKit
  - [x] 6.1 Create `SavePlan.swift`
    - `ActionDraft` with `init(action:)` copying every field unchanged, `SaveItem`, `SavePlan.build(_:calendar:)`, `isPastOneTime(_:now:)`, and `applyClarification(_:optionStart:calendar:)`
    - Draft helpers: `missingFields(hasUnresolvedClarification:)` returning the field names for "To save, fill in: " (title 1–60 trimmed characters, Starts, Repeat, Times, Days), listing an unresolved clarification as "Starts"; the card treats a clarification as resolved once an option is tapped or a Starts picker value is confirmed, `addTime`/`replaceTime`/`removeTime` that keep `times` unique and ascending and report a duplicate
    - `DisplayTime.format("HH:mm")` (en-US 12-hour) and the partial-failure message builder for 16.13
    - _Requirements: 13.4, 14.2, 14.4, 14.5, 14.9, 14.10, 15.2, 15.3, 15.4, 15.5, 15.6, 16.1, 16.2, 16.6, 16.13_

  - [x] 6.2 Write unit tests for Save_Plan and draft logic in `SavePlanTests.swift`
    - Clarification: daily reminder at 8 picks 20:00 → `start` set and `times == ["20:00"]`; one-time draft keeps `times`
    - Save_Plan: one item for "none"; daily 08:00 and 20:00 with `start` at 09:00 → 20:00 today and 08:00 tomorrow; weekly Mon/Thu from a Friday start → next Monday
    - Past one-time start, missing-field list order, an unresolved clarification listed as "Starts", duplicate time, `DisplayTime` for 00:00, 08:00, 12:00, 20:00, and "Not saved for 8:00 AM and 8:00 PM. Tap Retry to save these."
    - Use a fixed-zone `Calendar` in every test
    - _Requirements: 14.4, 14.5, 14.9, 14.10, 15.5, 15.6, 16.1, 16.2, 16.6, 16.13, 19.1_

  - [x] 6.3 Write property test for clarification application in `ClarificationPropertyTests.swift`
    - **Property 11: Clarification application sets start and the single recurring time**
    - **Validates: Requirements 14.4, 14.5**

  - [x] 6.4 Write property test for Save_Plan in `SavePlanPropertyTests.swift`
    - **Property 12: Save_Plan count and first-occurrence rule**
    - **Validates: Requirements 16.1, 16.2**

- [x] 7. Checkpoint - Ensure all tests pass
  - Run `swift test` in `ios/LazarusKit` and confirm `Package.swift` still compiles only `Sources/LazarusKit`. Ensure all tests pass, ask the user if questions arise.
  - _Requirements: 18.7, 19.4_

- [x] 8. Add Info.plist keys, the Onboarding_Flag, and the tab activity protocol
  - [x] 8.1 Add usage strings to `ios/Lazarus/Info.plist`
    - `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription` (states that speech may be sent over the network to be turned into text), `NSRemindersUsageDescription`, `NSCalendarsUsageDescription`, `NSRemindersFullAccessUsageDescription`, `NSCalendarsFullAccessUsageDescription`; keep `NSCameraUsageDescription`
    - Each string names "Talk" or "Save" and excludes "Apple" and "Siri"
    - _Requirements: 3.1, 3.2, 3.3, 3.4_

  - [x] 8.2 Add the Onboarding_Flag to `AppSettingsStore.swift`
    - `onboardingDone` Bool in `UserDefaults`, default false; leave existing keys unchanged
    - _Requirements: 1.1, 2.1, 2.5_

  - [x] 8.3 Create `ios/Lazarus/TabActivityStopping.swift`
    - Protocol with `stopActivity()`, which the Voice and Write screens implement and the tab bar delegate calls on tab change
    - _Requirements: 1.6_

- [x] 9. Build the onboarding screen and the tab bar root
  - [x] 9.1 Create `OnboardingViewController.swift`
    - `ScrollingStackView` with one Dynamic Type sentence per tab, the Privacy_Copy verbatim, and "Get Started"; no permission request and no photo, microphone, reminders, or calendar access
    - "Get Started" sets the Onboarding_Flag and calls a completion closure
    - _Requirements: 2.2, 2.3, 2.4, 2.5, 2.6, 18.1, 18.2_

  - [x] 9.2 Update `HomeViewController.swift` for the Visual tab
    - Remove the navigation bar Settings control and `settingsTapped`; refresh the "Test data mode" label in `viewWillAppear`
    - _Requirements: 1.3, 1.4, 1.5_

  - [x] 9.3 Update `SettingsViewController.swift` to work as a tab root
    - Keep every spec #1 Requirement 12 control; stop relying on being pushed (no pop or back-button assumptions)
    - _Requirements: 1.4_

  - [x] 9.4 Build the root selection and tab bar in `AppDelegate.swift`
    - Show `OnboardingViewController` when the Onboarding_Flag is absent, else a `UITabBarController`; "Get Started" swaps the root to the tab bar with Visual selected
    - Start with Visual (`UINavigationController(HomeViewController)`) and Settings tabs, using text-only `UITabBarItem` titles and no images
    - Add a tab bar delegate that calls `stopActivity()` on the previously selected controller when the selection changes
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.6, 2.1, 2.5, 18.3_

- [x] 10. Build the Voice tab
  - [x] 10.1 Create `SpeechListener.swift` (app target only)
    - `SpeechListening` protocol and `SpeechListener` using `SFSpeechRecognizer(locale: en-US)` and `AVAudioEngine`
    - On `start()`: request speech and microphone authorization when not determined; report denied/restricted, recognizer unavailable, or audio failure; record only after `start()`
    - Emit partials; on `stop()` deliver the final Transcript or the latest partial after 3 seconds; end at 60 seconds with a distinct reason; end on recognition error or `AVAudioSession` interruption with the latest partial
    - Remove the input tap and stop the engine within 1 second, then return the session to `.playback` so replies use the built-in speaker; keep audio and Transcript in memory only with no logging
    - _Requirements: 3.5, 3.7, 4.2, 4.3, 4.5, 4.7, 4.10, 4.11, 5.1, 5.2, 5.3, 18.6, 18.7_

  - [x] 10.2 Create `VoiceViewController.swift`
    - Talk/Done control, "Or type your question" field (accepts typing and dictation), Ask, Privacy_Copy, "Listening…" with the partial Transcript, the "Test data mode" label refreshed on every appear, and the Fixture_Mode preset that fills the field without sending
    - Talk stops `SpeechReader` before starting; Done with a non-empty Transcript sends; empty Transcript, 60-second stop, denied, unavailable, and error states show their fixed messages without sending; Ask validates trimmed text
    - While a request runs show "Checking…" and disable Talk and Ask; on a reply show "You said: <text>" and the sentences, the "Test data" label for fixtures, the 7.11 action text, and the 7.12 clarification text; read the sentences aloud once automatically with "Stop Reading" / "Read Aloud"
    - On failure show `RetryStateView` with the task 5.3 Voice/Write failure presentation, keep the input text, and Retry through `AskService` without listening
    - Conform to `TabActivityStopping` (stop the reader, end the Listening_Session without sending); keep input and last result in memory across tab switches
    - Dynamic Type everywhere, wrapping labels, scrollable content
    - _Requirements: 1.5, 1.6, 1.7, 4.1, 4.4, 4.6, 4.7, 4.8, 4.9, 5.1, 5.2, 5.3, 5.4, 5.5, 5.6, 6.9, 8.1, 8.2, 8.3, 8.4, 8.5, 8.6, 8.7, 9.1, 9.3, 9.5, 9.6, 17.2, 18.1, 18.2_

  - [x] 10.3 Add the Voice tab to the tab bar in `AppDelegate.swift`
    - Insert the Voice tab between Visual and Settings, built with `AskService` and a `SpeechListener`
    - _Requirements: 1.2_

- [x] 11. Build the Confirmation_Card with EventKit, shared by Voice and Visual
  - Depends only on tasks 1–10 (LazarusKit `SavePlan`, the Voice tab, and the spec #1 Visual result card); nothing here uses the Write tab from task 12
  - [x] 11.1 Create `EventKitSaving.swift` (app target only) and add the saver to `AppDependencies` in `AppDelegate.swift`
    - `EventKitSaving` protocol and `EventKitSaver` on `EKEventStore`: check status and request Reminders or Calendars access only when Save is tapped and the status is not determined (`requestFullAccessToReminders`/`Events` behind `#available(iOS 17.0, *)`, `requestAccess(to:)` otherwise)
    - Write `EKReminder` in the default list (due components plus alarm) or `EKEvent` in the default calendar (60-minute duration plus alarm), with a no-end daily or weekly recurrence rule when recurring
    - Report per-item success or failure, and distinct denied/restricted and no-default-container outcomes
    - _Requirements: 3.2, 3.6, 3.7, 16.3, 16.4, 16.5, 16.10, 16.11, 16.12, 18.6, 18.7_

  - [x] 11.2 Create `ConfirmationCardViewController.swift`
    - Take an Action_Source (`AskResponse` or `ExplainResponse`) and fill an `ActionDraft` unchanged; heading "Reminder" or "Event"; Title, Starts, Repeat, Times, Days with "Not set" for null fields
    - Title editing with the 1–60 character message; Starts date-and-time picker that sets `start` only on confirm; Repeat choice with none selected for null; Mon–Sun weekday controls for weekly; Times list with Display_Time, Remove, Add Time, tap-to-edit, duplicate message, ascending order; hide Times and Days for "One time"
    - "Choose a time:" with one option button per clarification option, none selected; a tap calls `SavePlan.applyClarification` and marks the choice with a check mark or text; confirming a Starts picker value also resolves the clarification
    - Save enabled only when `missingFields` is empty, otherwise "To save, fill in: …"; past one-time start shows its message with zero writes; "Saving…" while writing; "Saved" and all fields disabled only after every item succeeds; denied, no-default, total, and partial failure messages with Retry that re-checks access and writes only unwritten items
    - "Cancel" dismisses with zero writes; "Done" replaces it once any item is written
    - Dynamic Type everywhere, wrapping labels, scrollable content
    - _Requirements: 13.1, 13.4, 13.5, 13.6, 14.1, 14.2, 14.3, 14.4, 14.5, 14.6, 14.7, 14.8, 14.9, 14.10, 15.1, 15.2, 15.3, 15.4, 15.5, 15.6, 15.7, 16.6, 16.7, 16.8, 16.9, 16.10, 16.11, 16.12, 16.13, 16.14, 18.1, 18.2_

  - [x] 11.3 Wire "Review Reminder" / "Review Event" into `VoiceViewController.swift`
    - Show the control for a present action by `type`, and present the Confirmation_Card with the displayed Ask_Response as the Action_Source
    - _Requirements: 8.6, 8.8_

  - [x] 11.4 Wire "Review Reminder" / "Review Event" into `ResultCardViewController.swift`
    - Keep the 7.11 action text and 7.12 clarification text; add the control for a present action and present the Confirmation_Card with the Explain_Response as the Action_Source; update the file header comment to note that this supersedes spec #1 Requirement 7.13
    - _Requirements: 1.3, 13.1, 13.2, 13.3_

- [x] 12. Build the Write tab
  - [x] 12.1 Add a language option to `SpeechReader.swift`
    - `speak(_:language:)` that uses `AVSpeechSynthesisVoice(language:)` for the tag when the device has it and `en-US` otherwise; keep the existing `speak(_:)` behavior
    - _Requirements: 12.6_

  - [x] 12.2 Create `WriteResultCardView.swift`
    - Response state: `result` split on `\n\n` into paragraph labels, "Copy" (sets `UIPasteboard.general.string` to the exact `result`, then shows "Copied"), tap-only "Read Aloud" / "Stop Reading", and "Test data" for fixtures
    - Unknown state: "Sorry, I could not write that. Please try again." with Retry and no Copy
    - _Requirements: 12.1, 12.2, 12.3, 12.4, 12.5, 12.6, 12.7, 18.1, 18.2_

  - [x] 12.3 Create `WriteViewController.swift`
    - Multi-line "Paste or type your text" input, Write_Operation choice (Rewrite default), Tone choice for Rewrite and Change Tone (Polite default), Target_Language choice for Translate (English default), each selection marked with a check mark or text
    - Send validates empty and over-4,000 UTF-16 input, builds the request with `WriteRequest.make`, shows "Writing…" and disables Send while running
    - Failure shows `RetryStateView` with the task 5.3 Voice/Write failure presentation and keeps the input; Retry resends through `WriteService`
    - Fixture_Mode preset "Try: Maya's email" fills the text and selects Rewrite and Polite without sending; "Test data mode" label refreshed on every appear
    - Conform to `TabActivityStopping`; keep input and last result across tab switches
    - _Requirements: 1.5, 1.6, 1.7, 9.1, 9.4, 9.5, 9.6, 10.1, 10.2, 10.3, 10.4, 10.5, 10.6, 10.7, 10.8, 17.3, 18.1, 18.2_

  - [x] 12.4 Add the Write tab to the tab bar in `AppDelegate.swift`
    - Insert the Write tab between Voice and Settings (after the Voice tab from task 10.3), built with `WriteService`, giving the final order Visual, Voice, Write, Settings
    - _Requirements: 1.2_

- [x] 13. Checkpoint - Ensure all tests pass
  - Run `swift test` in `ios/LazarusKit` and `./scripts/check-ios12-apis.sh`; fix any failure or violation. Ensure all tests pass, ask the user if questions arise.
  - _Requirements: 18.6, 19.4_

- [x] 14. Verify builds and record results
  - [x] 14.1 Run `swift test` and the API_Scan and record both results
    - `swift test` in `ios/LazarusKit`: record pass or fail and the test count
    - `./scripts/check-ios12-apis.sh` over every Swift file under `ios/`: record the result and fix any violation
    - _Requirements: 18.6, 19.4, 20.1, 20.2_

  - [x] 14.2 Check repository hygiene
    - Confirm `git ls-files` lists no signing keys, provisioning profiles, signed builds, `.ipa` files, or real Judge_Invite_Code values
    - _Requirements: 20.6_

  - [x] 14.3 Run the remote Debug sync check
    - Record `git rev-parse HEAD` and whether `ios/` has uncommitted changes, then run `./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus`; fix compiler errors and rerun until exit 0
    - If linking fails for Speech or EventKit, add `sdk:` dependencies for those frameworks in `ios/project.yml`
    - _Requirements: 18.6, 20.3_

  - [x] 14.4 Run the Release Build_Check
    - Record HEAD and `ios/` dirty state again, run `./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus --build`, and count it as a pass only with exit 0 and `REMOTE_XCODEBUILD_OK (Release)`
    - _Requirements: 20.3_

  - [x] 14.5 Add the spec #2 entry to `docs/KIRO_LOG.md`
    - Dated entry with the local HEAD, the `ios/` dirty state for each build-host check, each change, and each check (`swift test` with count, API_Scan, Debug, Release, hygiene) as a separate item with its outcome
    - Label only work done in Kiro as Kiro work; state that no signed installation and no on-device run were performed
    - _Requirements: 20.4, 20.5_

- [x] 15. Final checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

## Notes

- Tasks marked with `*` are optional and can be skipped for the Dec 4, 2026 14:00 PT deadline. Properties 1, 2, 4, and 5 (tasks 3.6, 3.7, 3.9, 3.10) are not optional because Requirement 19.3 requires 1,000 seeded validator cases. The fixed-example unit tests (1.4, 2.3, 3.4, 5.5, 5.6, 5.7, 6.2) cover Requirement 19.1 and 19.2 and are also required.
- Task 11 (Confirmation_Card) runs before task 12 (Write tab), and every task 11 sub-task sits in an earlier wave than every task 12 sub-task. `AppDelegate.swift` is edited in waves 7 (11.1), 8 (9.4), 9 (10.3), and 13 (12.4), one edit per wave; the tab order is Visual, Settings after 9.4, Visual, Voice, Settings after 10.3, and Visual, Voice, Write, Settings after 12.4.
- The `ios12-api-scan` hook runs `check-ios12-apis.sh` after each agent edit to `ios/**/*.swift`. The iOS 12.0 compile on the build host is the authoritative check.
- `AskService` and `WriteService` go in LazarusKit next to the existing `AnalysisService`, which already lives in `Sources/LazarusKit`, so `swift test` covers their routing and Retry rules.
- The `SavePlan.swift` draft helpers (`missingFields`, `addTime`/`replaceTime`/`removeTime`, `DisplayTime`) are a small addition to the design's `SavePlan` interface. They keep the Requirement 14.9, 14.10, 15.5, 15.6, and 16.13 rules testable without UIKit.
- **User step (not an agent task):** installing the unsigned `.ipa` with Sideloadly (`./scripts/shanghai-build-ipa.sh`) and running the Voice, Write, and Confirmation_Card flows on the iPhone 6 must be done by the user. Microphone input, speech recognition, built-in speaker routing, EventKit writes, and Dynamic Type at the largest size are verified only by that device run. The agent must not record a device result it did not observe.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "1.2"] },
    { "id": 1, "tasks": ["1.3", "2.2", "6.1"] },
    { "id": 2, "tasks": ["2.1", "1.4", "1.5", "1.6", "2.4", "6.2", "6.3", "6.4"] },
    { "id": 3, "tasks": ["2.3", "3.1", "3.2", "3.3", "5.3"] },
    { "id": 4, "tasks": ["3.4", "3.5", "5.1", "5.2"] },
    { "id": 5, "tasks": ["3.6", "3.7", "3.8", "3.9", "3.10", "5.4", "5.5", "5.6", "5.8", "5.9"] },
    { "id": 6, "tasks": ["5.7", "8.1", "8.2", "8.3", "9.2", "9.3", "10.1"] },
    { "id": 7, "tasks": ["9.1", "10.2", "11.1"] },
    { "id": 8, "tasks": ["9.4", "11.2"] },
    { "id": 9, "tasks": ["10.3", "11.3", "11.4"] },
    { "id": 10, "tasks": ["12.1"] },
    { "id": 11, "tasks": ["12.2"] },
    { "id": 12, "tasks": ["12.3"] },
    { "id": 13, "tasks": ["12.4"] },
    { "id": 14, "tasks": ["14.1", "14.2"] },
    { "id": 15, "tasks": ["14.3"] },
    { "id": 16, "tasks": ["14.4"] },
    { "id": 17, "tasks": ["14.5"] }
  ]
}
```
