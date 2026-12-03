# Implementation Plan: visual-intelligence

## Overview

Swift 5.0, iOS 12.0, pure UIKit, zero third-party packages. The build order is: Foundation-only LazarusKit code and its `swift test` suite (including the required seeded property tests) first, then the UIKit/ImageIO/Security platform files, then the XcodeGen project and app shell, then the UIKit screens, then the local and remote verification checks and the `docs/KIRO_LOG.md` entry.

Every file under `ios/LazarusKit/Sources/LazarusKit/` must import only `Foundation`, so the same files compile in both the SwiftPM package and the Xcode `LazarusKit` static library. Every Swift file must avoid the iOS 13+ APIs listed in `.kiro/steering/ios12.md` (the `ios12-api-scan` hook reports violations after each agent save).

## Tasks

- [x] 1. Set up the SwiftPM package and repository ignores
  - [x] 1.1 Create the Kit_Package skeleton
    - Create `ios/LazarusKit/Package.swift` (`swift-tools-version:5.10`, Swift 5 language mode, `platforms: [.macOS(.v12)]`, library product `LazarusKit`, target `LazarusKit` at `Sources/LazarusKit`, test target `LazarusKitTests` at `Tests/LazarusKitTests`, no dependencies)
    - Create the directories `ios/LazarusKit/Sources/LazarusKit/`, `ios/LazarusKit/Platform/`, `ios/LazarusKit/Tests/LazarusKitTests/`
    - _Requirements: 1.8, 15.1, 15.2_
  - [x] 1.2 Update `.gitignore`
    - Add `ios/build/`, `ios/*.xcodeproj/`, `.build/`, `.swiftpm/` (keep every existing entry)
    - _Requirements: 1.7, 16.6_
  - [x] 1.3 Make the scripts skip SwiftPM output
    - `scripts/shanghai-sync-check.sh`: add `--exclude '.build/'` and `--exclude '.swiftpm/'` to the rsync call
    - `scripts/check-ios12-apis.sh`: add `-not -path '*/.build/*' -not -path '*/.swiftpm/*'` to the `find ios` fallback (the generated `.build/.../test_entry_point.swift` contains `async`/`await`)
    - `scripts/kiro-ios-verify.sh`: add the same two `-not -path` filters to `fingerprint()`
    - Update the rsync exclusion list in `.kiro/steering/tech.md`; run `bash -n` on the three scripts
    - _Requirements: 16.3, 16.7_

- [x] 2. Implement Foundation models and text rules
  - [x] 2.1 Create `Sources/LazarusKit/Models.swift`
    - `Source`, `Kind`, `RiskLevel`, `RiskCategory` (`paymentApp = "payment-app"`), `Risk`, `ActionType`, `Recurrence`, `Weekday`, `ActionItem`, `ClarificationOption`, `NeedsClarification`, `ExplainResponse` as in the design; all `public` and `Equatable`
    - _Requirements: 6.15_
  - [x] 2.2 Create `Sources/LazarusKit/TextRules.swift`
    - `wordCount`, `sentenceCount`, `containsURLText`, `containsMarkdownMarker`, `containsEmoji` (`isEmojiPresentation`, or `isEmoji` followed by U+FE0F), `containsWholeWordSafe`, exactly matching the glossary definitions
    - `ReportFraud.ftc.gov` and `7726` are not URL_Text; dots inside `ReportFraud.ftc.gov` do not count as sentence ends; "unsafe" does not match the whole word "safe"
    - _Requirements: 6.8, 6.9, 6.10, 6.12_
  - [x] 2.3 Write unit tests for TextRules in `Tests/LazarusKitTests/TextRulesUnitTests.swift`
    - Each Markdown_Marker form, `http://`/`https://` case-insensitive, `a/b` token, emoji vs non-presentation scalars, "Safe"/"SAFE"/"unsafe"/"safety", sentence counting edge cases
    - _Requirements: 6.10, 6.12_
  - [x] 2.4 Create `Sources/LazarusKit/UnknownResult.swift`
    - `UnknownResult.make(source:rawRequestId:newId:)` returning the exact §8 fallback content; `requestId` is `rawRequestId` when non-empty, else `newId()`
    - _Requirements: 6.1, 8.4_

- [x] 3. Implement the Action_Parser and Response_Validator
  - [x] 3.1 Create `Sources/LazarusKit/ActionParser.swift`
    - `ActionParseResult` (`absent`/`action`/`reject`), `ClarificationParseResult` (`absent`/`clarification`/`reject`), `parseAction(_:)`, `parseClarification(_:)`
    - Treat `NSNull` and an object with `type: null` as absent; reject any other non-object value; require all six action keys when `type` is not `null`; ISO 8601 check requires a numeric offset or `Z`; `HH:mm` range `00:00`–`23:59`
    - Defensive `as?` casts only; no force unwraps, no unchecked indexing
    - _Requirements: 7.1, 7.2, 7.3, 7.4, 7.5, 7.6, 7.7, 7.8, 7.9, 7.10_
  - [x] 3.2 Write unit tests for ActionParser in `Tests/LazarusKitTests/ActionParserUnitTests.swift`
    - One accept and one reject case per rule; `type: null` absent; `action` and `needsClarification` as a number, string, or array rejected; each missing key; `24:00` and `7:5` rejected; offsetless `start` rejected; empty `options` rejected
    - _Requirements: 7.1–7.10_
  - [x] 3.3 Create `Sources/LazarusKit/ResponseValidator.swift`
    - `ResponseValidator(newId:)` and `validate(bytes:source:) -> ExplainResponse`, following the 12-step order in the design; every failure returns `UnknownResult.make` with the captured raw `requestId` and the caller-supplied `source`
    - Ignore undocumented keys; distinguish a missing key from an `NSNull` value; screen `title`, `keyPoints`, `sentences`, and `risk.advice` with TextRules
    - _Requirements: 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 6.7, 6.8, 6.9, 6.10, 6.11, 6.12, 6.13, 6.14, 6.15_
  - [x] 3.4 Write unit tests for the validator in `Tests/LazarusKitTests/ValidatorUnitTests.swift`
    - Title 0/1/60/61 characters; keyPoints 11 vs 12 words and 3 vs 4 items; sentences 25 vs 26 words, 0 and 4 items, empty string; `kind: "message"` with `risk: null`; advice with 3 sentences; undocumented key ignored; non-object JSON (array, string, number) yields Unknown; raw `requestId` carried into Unknown_Result
    - _Requirements: 6.2–6.14_

- [x] 4. Implement API models, fixtures, and the Mock_API
  - [x] 4.1 Create `Sources/LazarusKit/APIModels.swift`
    - `ExplainImageRequest: Encodable` (encodes `question` as JSON `null`, not omitted), `HealthStatus`, `RetryKind` (`network`, `server`), `APIOutcome` as in the design
    - _Requirements: 5.1, 5.2, 5.3, 5.4, 10.1–10.9_
  - [x] 4.2 Create `Sources/LazarusKit/Fixtures.swift` and `Sources/LazarusKit/MockAPI.swift`
    - `Fixtures.uspsExample`: the §12 USPS response from `docs/api-contract.md`, byte-for-byte content
    - Valid fixture JSON for USPS scam text (`message`, high/delivery, mentions 7726 and ReportFraud.ftc.gov), Amoxicillin 500 mg bottle (`medicine`, `risk: null`, reminder/daily/`start: null`/`times: null`), Foreign menu (`menu`, `risk: null`, English text); all with `source: "fixture"` and synthetic content only
    - A malformed fixture that fails validation
    - `FixtureScenario` (`CaseIterable`, `uspsScam` default, display names matching the glossary) and `MockAPI.outcome(for:)` returning `.success(bytes)` or `.retryable(.network)` for `networkError`
    - _Requirements: 13.1, 13.3, 13.4, 13.5, 13.6, 13.7, 13.8, 13.10_
  - [x] 4.3 Write fixture tests in `Tests/LazarusKitTests/FixtureTests.swift`
    - Each scenario through `ResponseValidator` gives the expected kind, risk, and action; malformed yields Unknown_Result; networkError yields `.retryable(.network)`; every fixture has `source: "fixture"`
    - _Requirements: 13.3–13.9, 6.15_

- [x] 5. Implement the seeded Property_Test_Suite
  - [x] 5.1 Create `Tests/LazarusKitTests/SeededRNG.swift` and `Tests/LazarusKitTests/Generators.swift`
    - Hand-written SplitMix64 (or xorshift) RNG; base seed from `LAZARUS_PBT_SEED` when set, else a fixed constant; per-case seed derived from base seed and case index
    - Generators for random byte sequences, random JSON values (nested objects, arrays, strings with emoji/URLs/Markdown, numbers, bools, null), and mutated valid fixtures
    - Mutation catalogue tagged so each mutated case is known to be invalid: delete a field, change a field type, set a required non-null field to `null` (never `action.type`, and `risk` only when `kind` is `"message"`, because those nulls are valid), insert unknown enum values, over-length strings, `sentences` items with Word_Count > 25 or URL_Text, `keyPoints` items with Word_Count ≥ 12, invalid action and clarification fields
    - `runProperty(name:cases: 1000, body:)` helper that prints the base seed when the property starts (so a trap can be replayed) and reports the base seed, case index, and input on failure
    - _Requirements: 15.3, 15.4, 15.5, 15.8, 15.9_
  - [x] 5.2 Write the totality property test in `Tests/LazarusKitTests/TotalityPropertyTests.swift`
    - **Property 1: The validator is total and never traps**
    - 1,000 seeded cases mixing all three generator families; call `validate(bytes:source:)` for both sources and `ActionParser` directly on random JSON
    - Tag: `Feature: visual-intelligence, Property 1`
    - **Validates: Requirements 6.1, 6.2, 7.1–7.10, 15.3, 15.4, 15.6**
  - [x] 5.3 Write the Unknown_Result property test in `Tests/LazarusKitTests/UnknownResultPropertyTests.swift`
    - **Property 2: Malformed or invalid input yields the exact Unknown_Result**
    - 1,000 seeded cases of known-invalid input; assert every content field equals the §8 fallback, `source` equals the supplied mode, and `requestId` equals the raw non-empty `requestId` or the injected `newId()` value
    - Tag: `Feature: visual-intelligence, Property 2`
    - **Validates: Requirements 6.2, 6.3, 6.5–6.14, 15.5, 15.7**
  - [x] 5.4 Write the fixed valid-response checks in `Tests/LazarusKitTests/ValidFixtureTests.swift`
    - Example assertions (not a property): `Fixtures.uspsExample` and the three valid fixtures pass `validate(bytes:source:)` with every field equal to the fixture values; the same with one undocumented key added
    - Guards Properties 1 and 2 against a validator that rejects every input
    - _Requirements: 6.4, 6.15, 15.10_
  - [x] 5.5 Write the valid-response property test in `Tests/LazarusKitTests/ValidResponsePropertyTests.swift`
    - **Property 3: Valid responses are accepted unchanged**
    - 1,000 seeded cases built from a valid-response generator (random valid enums, in-range strings, valid actions and clarifications, optional undocumented keys); assert the validated output equals the generated values
    - Tag: `Feature: visual-intelligence, Property 3`
    - **Validates: Requirements 6.4, 6.15**

- [x] 6. Checkpoint - Ensure all tests pass
  - Run `swift test` in `ios/LazarusKit`. Ensure all tests pass, ask the user if questions arise.

- [x] 7. Implement fixed user-visible copy and result presentation (Foundation)
  - [x] 7.1 Create `Sources/LazarusKit/Copy.swift` and `Sources/LazarusKit/ResultPresentation.swift`
    - `Copy`: Privacy_Copy and every fixed message and label from Requirements 3, 4, 8, 9, 10, 11, 12, 14
    - `ResultPresentation`: risk text label per level; the extra 7726/ReportFraud.ftc.gov line when `high` advice lacks both; "Low risk is not a guarantee." for `low`; action summary ("Suggested reminder"/"Suggested event", recurrence words, times joined with " and ", "repeat not printed"/"times not printed" for null fields); clarification text (labels joined with " or "); speech utterance list (risk label and any 9.4/9.5 line, then sentences); `APIOutcome` plus `hasJudgeCode` → fixed message and whether Retry or Choose Again is offered
    - _Requirements: 7.11, 7.12, 8.6, 9.1, 9.4, 9.5, 10.1–10.10, 11.2, 14.3, 14.4_
  - [x] 7.2 Write unit tests in `Tests/LazarusKitTests/ResultPresentationTests.swift`
    - Exact strings for each risk level, action summary example "Suggested reminder: Take Amoxicillin 500 mg, daily, times not printed", clarification example, utterance order, outcome→message table; assert no `Copy` string contains the whole word "safe", "Apple", or "Siri"
    - _Requirements: 7.11, 7.12, 8.6, 9.1, 9.4, 9.5, 10.1–10.10, 14.4_

- [x] 8. Implement networking, tokens, and analysis routing (Foundation)
  - [x] 8.1 Create `Sources/LazarusKit/APIClient.swift`
    - `health(baseURL:completion:)` (no `Authorization` header) and `explainImage(baseURL:body:bearerToken:completion:)` with `URLSession.dataTask(with:completionHandler:)`, completions dispatched with `DispatchQueue.main.async`
    - Session from `URLSessionConfiguration.ephemeral` with `timeoutIntervalForRequest = 35` and `timeoutIntervalForResource = 35` (total timeout, no disk cache); injectable configuration for `URLProtocol` stubs; endpoint URLs via `appendingPathComponent`
    - Pure static mapping functions for testability: HTTP status + `error.code` + `Retry-After` → `APIOutcome` (non-negative integer or nil; 401 → `.unauthorized`), and health body → `HealthStatus`
    - Read `Retry-After` from `allHeaderFields` with a case-insensitive key match; do not use `HTTPURLResponse.value(forHTTPHeaderField:)` (iOS 13+, not caught by `swift test` or the API_Scan)
    - `clientNow` in ISO 8601 with numeric offset (`yyyy-MM-dd'T'HH:mm:ssxxx`, `en_US_POSIX`), `timeZone` = `TimeZone.current.identifier`, base64 without a `data:` prefix
    - `static func validBackendURL(_:) -> URL?` (trim whitespace; scheme `https`, non-empty host)
    - Bearer token only in the `Authorization` header; no logging of tokens or bodies
    - _Requirements: 2.7, 5.1, 5.2, 5.3, 5.4, 5.5, 5.6, 10.1, 10.2, 10.4–10.9, 12.3, 12.8, 12.9, 12.10, 12.11_
  - [x] 8.2 Write APIClient tests in `Tests/LazarusKitTests/APIClientTests.swift`
    - `URLProtocol` stub session: request method, path (including a Backend_URL with a trailing slash), headers, JSON body fields (`question` present as `null`), both timeout values, main-queue delivery, lowercase `retry-after` header, token absent from URL, no `Authorization` on health; status mapping table and `Retry-After` parsing (missing, `-1`, `abc`, `30`); `validBackendURL` cases
    - _Requirements: 2.7, 5.1–5.6, 10.1–10.9, 12.3, 12.8–12.11_
  - [x] 8.3 Create `Sources/LazarusKit/DeviceToken.swift` and `Sources/LazarusKit/TokenStore.swift`
    - `DeviceToken.make()` (`"dev_" + UUID().uuidString.lowercased()`), `TokenStorage` protocol, `TokenKey`, `TokenStore` with `ensureDeviceToken`, `bearerToken`, `saveJudgeCode` (trim whitespace, then regex `^LAZARUS-JUDGE-[A-Z0-9-]{8,40}$`, no change on mismatch), `clearJudgeCode`, `hasJudgeCode`
    - _Requirements: 2.1, 2.2, 2.4, 2.5, 2.6_
  - [x] 8.4 Write TokenStore tests in `Tests/LazarusKitTests/TokenStoreTests.swift`
    - In-memory `TokenStorage`; create vs reuse; device token regex; judge code precedence; invalid code keeps previous value; clear falls back to device token; only synthetic codes such as `LAZARUS-JUDGE-TEST-0000`
    - _Requirements: 2.1, 2.2, 2.4, 2.5, 2.6, 2.8_
  - [x] 8.5 Create `Sources/LazarusKit/AnalysisService.swift`
    - Holds the current Upload_JPEG bytes; `analyze(mode:scenario:baseURL:completion:)` and `retry(...)` resend the same bytes; Fixture_Mode calls `MockAPI`, Live_Mode calls `APIClient` with `TokenStore.bearerToken()`; both pass `.success` bytes through the same `ResponseValidator`; completion on the main queue with either a validated/Unknown `ExplainResponse` or a failure `APIOutcome`
    - _Requirements: 5.1, 10.3, 13.2, 13.9_
  - [x] 8.6 Write AnalysisService tests in `Tests/LazarusKitTests/AnalysisServiceTests.swift`
    - Fixture scenarios produce the expected result or failure; retry resends identical bytes; live path uses the stub session; 401 maps to the judge message only when a judge code is stored
    - _Requirements: 10.3, 10.8, 13.2, 13.9_

- [x] 9. Checkpoint - Ensure all tests pass
  - Run `swift test` in `ios/LazarusKit`. Ensure all tests pass, ask the user if questions arise.

- [x] 10. Implement LazarusKit platform files (excluded from SwiftPM)
  - [x] 10.1 Create `ios/LazarusKit/Platform/ImageDownscaler.swift`
    - From file URL: `CGImageSourceCreateWithURL` + `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailFromImageAlways`, `kCGImageSourceCreateThumbnailWithTransform`, `kCGImageSourceThumbnailMaxPixelSize: 1280`, `kCGImageSourceShouldCacheImmediately`
    - From `UIImage` (no URL): one redraw to longest side ≤ 1,280 px, then drop the full-size reference
    - JPEG quality 0.6; if > 1,500,000 bytes, shrink dimensions and re-encode; fail with `.tooLarge` below a 320 px longest side; `.unreadable` when the source cannot be read
    - Run on a background queue, deliver on the main queue
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.5, 4.6_
  - [x] 10.2 Create `ios/LazarusKit/Platform/KeychainTokenStorage.swift`
    - `TokenStorage` implementation with `SecItemAdd`/`SecItemCopyMatching`/`SecItemUpdate`/`SecItemDelete`, generic-password class, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
    - _Requirements: 2.1, 2.3_

- [x] 11. Create the XcodeGen project and app shell
  - [x] 11.1 Create `ios/project.yml`, `ios/Lazarus/Info.plist`, and `ios/Lazarus/LaunchScreen.storyboard`
    - Project `Lazarus`; `options.postGenCommand: sed -i '' 's/objectVersion = 77;/objectVersion = 56;/' Lazarus.xcodeproj/project.pbxproj`
    - `IPHONEOS_DEPLOYMENT_TARGET: "12.0"`, `SWIFT_VERSION: "5.0"`, `TARGETED_DEVICE_FAMILY: "1"` on every target
    - `LazarusKit`: `type: library.static`, `MACH_O_TYPE: staticlib`, sources `LazarusKit/Sources/LazarusKit` and `LazarusKit/Platform` only (never `Package.swift` or `Tests`)
    - `Lazarus`: `type: application`, sources `Lazarus`, dependency `- target: LazarusKit` (linked, not embedded), no other frameworks
    - Info.plist: `CFBundleDisplayName` `Lazarus`, `NSCameraUsageDescription`, `UILaunchStoryboardName` `LaunchScreen`, portrait only, no `UIApplicationSceneManifest`
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.8, 14.4_
  - [x] 11.2 Create `ios/Lazarus/AppDelegate.swift` and `ios/Lazarus/AppSettingsStore.swift`
    - `@UIApplicationMain` `AppDelegate` owns `window`; on launch calls `TokenStore(storage: KeychainTokenStorage()).ensureDeviceToken()`; temporary root `UINavigationController` with a placeholder view controller
    - `AppSettingsStore` (UserDefaults): mode, Backend_URL, Fixture_Scenario; Fixture_Mode when no URL is saved; clearing the URL switches to Fixture_Mode
    - _Requirements: 2.1, 2.2, 12.1, 12.5, 12.6_
  - [x] 11.3 Create Dynamic Type and layout helpers in `ios/Lazarus/UI/`
    - Label and button factories using `UIFont.preferredFont(forTextStyle:)`, `adjustsFontForContentSizeCategory = true`, `numberOfLines = 0`; a scrolling vertical stack container; explicit `UIColor` palette (no `systemBackground`/`label`)
    - _Requirements: 14.1, 14.2_

- [x] 12. Checkpoint - First remote Debug build
  - Record `git rev-parse HEAD` and whether `git status --porcelain ios/` is non-empty, then run `./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus` (Debug). Confirm the `postGenCommand` ran in the directory containing `Lazarus.xcodeproj` and that `LazarusKit` links as a static library. Ensure all tests pass, ask the user if questions arise.

- [x] 13. Implement the UIKit screens
  - [x] 13.1 Create `ios/Lazarus/RiskBannerView.swift`
    - Text label from `ResultPresentation` plus background color, advice below, high-risk 7726/ReportFraud.ftc.gov line, low-risk note; accessibility label combines the texts
    - _Requirements: 9.1, 9.2, 9.3, 9.4, 9.5_
  - [x] 13.2 Create `ios/Lazarus/RetryStateView.swift`
    - One-sentence message from `ResultPresentation`; Retry control (disabled for `Retry-After` seconds with a `Timer`, enabled when nil); Choose Again for 413 and image-preparation failures; no Retry for quota, global cap, invite-code, or generic messages
    - _Requirements: 4.5, 4.6, 10.1–10.10_
  - [x] 13.3 Create `ios/Lazarus/SpeechReader.swift`
    - `AVSpeechSynthesizer` with `AVSpeechSynthesisVoice(language: "en-US")`; `speak(_ utterances:)`, `stop()` with `.immediate`; delegate callback for state changes; speaks only when called
    - _Requirements: 11.2, 11.4, 11.6_
  - [x] 13.4 Create `ios/Lazarus/ResultCardViewController.swift`
    - Risk banner above title when `risk` is non-null; title, key points, sentences in order; "Test data" label for `source: "fixture"`; read-only action and clarification text; no save/schedule/confirm control; "Read Aloud"/"Stop Reading" toggle; stop speech in `viewWillDisappear`; "Choose Another Photo" for Unknown_Result or `kind: "unclear"`
    - _Requirements: 7.11, 7.12, 7.13, 8.1, 8.2, 8.3, 8.4, 8.5, 11.1, 11.3, 11.5_
  - [x] 13.5 Create `ios/Lazarus/SettingsViewController.swift`
    - Mode segmented control, Backend_URL field (https validation, keep previous value on error), secure Judge_Invite_Code field with Save and Clear, Fixture_Scenario picker, "Check Connection" with the three health messages, Privacy_Copy
    - _Requirements: 2.3, 2.4, 2.6, 12.2, 12.3, 12.4, 12.5, 12.6, 12.8, 12.9, 12.10, 12.11, 12.12, 13.1_
  - [x] 13.6 Create `ios/Lazarus/PreviewViewController.swift`
    - Shows the Upload_JPEG, "Send for Analysis" and "Choose Again"; on Send shows "Checking…" with `UIActivityIndicatorView` and disables Send; calls `AnalysisService` with the current settings; pushes `ResultCardViewController` on a result, shows `RetryStateView` on failure; Retry resends the same bytes
    - _Requirements: 3.6, 3.7, 3.9, 10.3, 13.2_
  - [x] 13.7 Create `ios/Lazarus/HomeViewController.swift` and wire it as the root in `AppDelegate.swift`
    - "Choose from Library" and "Take Photo" (`UIImagePickerController` `.photoLibrary`/`.camera`), camera-unavailable message, cancel keeps no image, Privacy_Copy, "Test data mode" label in Fixture_Mode, Settings navigation item
    - Picker result: `UIImagePickerController.InfoKey.imageURL` when present, else `.originalImage`; run `ImageDownscaler` in both modes; on success push `PreviewViewController`, on failure show the 4.5/4.6 message with Choose Again
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.8, 4.1, 4.2, 4.5, 4.6, 4.7, 12.7_

- [x] 14. Checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

- [x] 15. Final verification and logging
  - [x] 15.1 Run `swift test` in `ios/LazarusKit` locally
    - Fix failures and rerun until it passes; record the test count, the base seed used, and the result
    - _Requirements: 15.1, 15.4, 16.1_
  - [x] 15.2 Run `./scripts/check-ios12-apis.sh`
    - Fix every reported `path:line:col` violation and rerun until it reports zero violations; record the result
    - _Requirements: 14.5, 16.3_
  - [x] 15.3 Run the Build_Check: `./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus --build`
    - Before each run, record `git rev-parse HEAD` and whether `git status --porcelain ios/` is non-empty
    - Pass = exit 0 and `REMOTE_XCODEBUILD_OK (Release)` (unsigned, `arm64-apple-ios12.0`, Xcode 15.4)
    - Per `.kiro/steering/ios-verify.md`: fix only the reported compiler errors, at most 3 rounds, then stop and report the remaining errors; on SSH, rsync, or XcodeGen failures, change no Swift code and report the failure; if any Swift file changed, rerun 15.1 and 15.2
    - _Requirements: 1.1–1.6, 16.2_
  - [x] 15.4 Check repository hygiene
    - `git status --porcelain --ignored` shows `ios/*.xcodeproj/`, `.build/`, `.swiftpm/` as ignored; no `.ipa`, provisioning profiles, signing keys, or signed builds are tracked or staged; searching for `LAZARUS-JUDGE-` finds only synthetic codes
    - _Requirements: 1.7, 2.8, 16.6_
  - [x] 15.5 Add a dated entry to `docs/KIRO_LOG.md`
    - Follow the file's existing format; record the spec name, the git HEAD and `ios/` dirty state for each build host run (task 12 and 15.3), each change made (including the task 1.3 script edits), and each check (task 12, 15.1, 15.2, 15.3, 15.4) as a separate item with its actual outcome, including failures and reruns
    - Attribute only work Kiro performed to Kiro; state that no signed installation and no on-device run were performed
    - _Requirements: 16.4, 16.5_

## Notes

- Tasks marked with `*` are optional. The two required property tests are 5.2 (Property 1) and 5.3 (Property 2), built on the 5.1 generators. Task 5.4 is a required set of fixed example checks for Requirement 15.10, not a third property test. Property 3 (5.5) is optional.
- `Copy.swift`, `ResultPresentation.swift`, and `AnalysisService.swift` keep user-visible strings, banner/action text, and mode routing in the Foundation subset so `swift test` covers them.
- `swift test` passes on macOS even when shared code calls an iOS 13-only Foundation API. The task 12 and 15.3 build host runs are the iOS 12.0 availability check.
- `LaunchScreen.storyboard` is added so iOS 12 runs the app at the iPhone 6 native resolution instead of letterboxed compatibility mode.
- The `ios12-api-scan` hook runs after each agent save of `ios/**/*.swift`; the `ios-remote-verify` hook may ask to run `./scripts/kiro-ios-verify.sh` when the agent stops with `ios/` changes. Task 15.3 is still the recorded Release check.
- On-device checks (picker, camera, speech, Dynamic Type at the largest size) are outside this plan and must not be logged as done unless performed.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "1.2", "1.3"] },
    { "id": 1, "tasks": ["2.1"] },
    { "id": 2, "tasks": ["2.2", "2.4", "4.1"] },
    { "id": 3, "tasks": ["2.3", "3.1"] },
    { "id": 4, "tasks": ["3.2", "3.3"] },
    { "id": 5, "tasks": ["3.4", "4.2"] },
    { "id": 6, "tasks": ["4.3", "5.1", "7.1", "8.1", "8.3"] },
    { "id": 7, "tasks": ["5.2", "5.3", "5.4", "5.5", "7.2", "8.2", "8.4", "8.5"] },
    { "id": 8, "tasks": ["8.6", "10.1", "10.2", "11.1"] },
    { "id": 9, "tasks": ["11.2", "11.3"] },
    { "id": 10, "tasks": ["13.1", "13.2", "13.3"] },
    { "id": 11, "tasks": ["13.4", "13.5"] },
    { "id": 12, "tasks": ["13.6"] },
    { "id": 13, "tasks": ["13.7"] },
    { "id": 14, "tasks": ["15.1"] },
    { "id": 15, "tasks": ["15.2", "15.4"] },
    { "id": 16, "tasks": ["15.3"] },
    { "id": 17, "tasks": ["15.5"] }
  ]
}
```
