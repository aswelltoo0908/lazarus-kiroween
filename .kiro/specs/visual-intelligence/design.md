# Design Document

## Overview

This design implements Spec #1 of Lazarus: screenshot and photo risk guidance on an iPhone 6 running iOS 12.0. The user picks or captures an image, previews the downscaled JPEG, taps Send for Analysis, and sees a result card with a title, key points, speakable sentences, a text-labelled risk banner, and a read-only description of any suggested reminder. Malformed or inconclusive responses become an Unknown result; request failures become an actionable Retry state.

The feature is split so that the correctness-critical logic (response validation, action parsing, request/response models, the Mock_API fixtures, token selection, and the API client) is Foundation-only and testable off-device with `swift test`, while the UIKit and ImageIO code (image downscaling, Keychain, all view controllers) stays in platform-only files that the test package never compiles. The same source files back both the SwiftPM package and the XcodeGen project, so what `swift test` checks on macOS is the same logic the iOS 12.0 app ships.

Everything follows `docs/api-contract.md` v1 (locked). Section references (§) point to that document. This spec renders `action` and `needsClarification` as read-only text only; there is no EventKit, no Reminders permission, and no Calendar permission.

### Key constraints (from the clarify phase, binding)

- iOS 12.0 deployment target, Swift 5.0, pure UIKit, `AppDelegate` owns `window`, no `SceneDelegate` or `UIApplicationSceneManifest`, Dynamic Type everywhere, English (en-US) only.
- No SwiftUI, Combine, async/await, `Task {`, `actor`, `UIScene`, SF Symbols (`UIImage(systemName:)`), `UIColor.systemBackground`/`.label`, PHPicker, VisionKit, Vision OCR, diffable data sources, compositional layout, `UIMenu`, `URLSession.bytes`, or web socket tasks. The forbidden list is enforced by `scripts/check-ios12-apis.sh` (sourced from `.kiro/steering/ios12.md`).
- `LazarusKit` is a static library (`type: library.static`, `MACH_O_TYPE: staticlib`) linked into the `Lazarus` app. No dynamic frameworks of our own, so Sideloadly free-account re-signing never hits `dyld: Library not loaded`.
- Zero third-party dependencies; Apple system frameworks only.
- Networking uses `URLSession.dataTask(with:completionHandler:)` with closures, a 35-second timeout, and completion delivery on the main queue.
- Property tests use a hand-rolled seeded RNG, 1,000 cases per property, print the seed on failure, and replay from `LAZARUS_PBT_SEED`.

## Architecture

### Layer diagram

```
┌─────────────────────────────────────────────────────────────┐
│ Lazarus app target (UIKit, app-only files)                    │
│   AppDelegate (owns window, no scene)                         │
│   HomeViewController ─ PreviewViewController ─ ResultCardVC    │
│   RiskBannerView · RetryStateView · SettingsViewController     │
│   SpeechReader (AVSpeechSynthesizer) · AppSettingsStore        │
└───────────────┬───────────────────────────────┬──────────────┘
                │ links (static)                 │ links (static)
┌───────────────▼───────────────┐   ┌────────────▼──────────────┐
│ LazarusKit · Platform files    │   │ LazarusKit · Foundation    │
│ (UIKit + ImageIO + Security)   │   │ subset (shared, testable)  │
│   ImageDownscaler              │   │   Models · TextRules       │
│   KeychainTokenStorage         │   │   ResponseValidator        │
│                                │   │   ActionParser · APIClient │
│  excluded from SwiftPM target  │   │   MockAPI · Fixtures       │
│                                │   │   TokenStore · APIModels   │
└────────────────────────────────┘   └────────────▲──────────────┘
                                                   │ compiled by
                                      ┌────────────┴──────────────┐
                                      │ Kit_Package (SwiftPM)      │
                                      │   swift test on macOS      │
                                      │   Property_Test_Suite      │
                                      └────────────────────────────┘
```

The Foundation subset depends only on `Foundation`. The Platform files depend on `UIKit`, `ImageIO`, `CoreGraphics`, and `Security`. The SwiftPM package compiles only the Foundation subset plus the tests; it never sees the Platform files, so `swift test` runs on macOS without a simulator.

### File layout

```
ios/
  project.yml                              # XcodeGen (the single source of the Xcode project)
  Lazarus/                                 # app target (UIKit), not in LazarusKit
    AppDelegate.swift
    Info.plist                             # no UIApplicationSceneManifest; NSCameraUsageDescription
    HomeViewController.swift
    PreviewViewController.swift
    ResultCardViewController.swift
    RiskBannerView.swift
    RetryStateView.swift
    SettingsViewController.swift
    SpeechReader.swift
    AppSettingsStore.swift                 # UserDefaults-backed mode/URL/scenario
    LaunchScreen.storyboard                # native iPhone 6 resolution, no letterboxing
    UI/                                     # Dynamic Type helpers, scrolling containers
  LazarusKit/
    Package.swift                          # SwiftPM, swift-tools-version:5.10, Swift 5 language mode
    Sources/
      LazarusKit/                          # Foundation-only subset (shared + tested)
        Models.swift
        TextRules.swift
        ResponseValidator.swift
        ActionParser.swift
        UnknownResult.swift
        APIModels.swift
        APIClient.swift
        MockAPI.swift
        Fixtures.swift
        TokenStore.swift
        DeviceToken.swift
        Copy.swift                         # every fixed user-visible string
        ResultPresentation.swift           # banner/action/clarification text, utterances, outcome → message
        AnalysisService.swift              # holds the Upload_JPEG bytes, routes fixture/live, retry
    Platform/                              # UIKit/ImageIO/Security, excluded from SwiftPM
      ImageDownscaler.swift
      KeychainTokenStorage.swift
    Tests/
      LazarusKitTests/
        SeededRNG.swift
        Generators.swift
        TotalityPropertyTests.swift        # Property 1 (required)
        UnknownResultPropertyTests.swift   # Property 2 (required)
        ValidFixtureTests.swift            # fixed USPS §12 + fixture "unchanged" checks (required, 15.10)
        ValidResponsePropertyTests.swift   # Property 3 (optional)
        TextRulesUnitTests.swift
        ValidatorUnitTests.swift           # boundaries & examples
        ActionParserUnitTests.swift
        FixtureTests.swift
        ResultPresentationTests.swift
        APIClientTests.swift
        TokenStoreTests.swift
        AnalysisServiceTests.swift
```

`Copy.swift`, `ResultPresentation.swift`, and `AnalysisService.swift` keep user-visible strings, banner and action text, and mode routing in the Foundation subset, so `swift test` covers them and the UIKit views only lay them out.

`Platform/` sits outside `Sources/`, so SwiftPM ignores it by convention; only the `Sources/LazarusKit` files and the `Tests` tree are part of the package.

### How the two build systems share sources (and why the remote build is unaffected)

`ios/project.yml` defines the `LazarusKit` target with two source roots and explicit exclusions:

```yaml
targets:
  LazarusKit:
    type: library.static
    platform: iOS
    sources:
      - path: LazarusKit/Sources/LazarusKit
      - path: LazarusKit/Platform
    settings:
      base:
        MACH_O_TYPE: staticlib
        IPHONEOS_DEPLOYMENT_TARGET: "12.0"
        SWIFT_VERSION: "5.0"
        TARGETED_DEVICE_FAMILY: "1"
```

`LazarusKit/Package.swift` and `LazarusKit/Tests` are never listed as Xcode sources, so XcodeGen does not add them to any target. The Xcode `LazarusKit` target therefore compiles the Foundation subset *and* the Platform files; the SwiftPM package compiles the Foundation subset *and* the tests. The intersection (the Foundation subset) is identical for both, satisfying Requirement 1.5.

This holds up against the scripts, with one required script change:

- **SwiftPM output inside `ios/`.** `swift test` in `ios/LazarusKit` creates `ios/LazarusKit/.build/` (about 115 MB for a trivial package with the local Swift 6.4 toolchain) and may create `.swiftpm/`. None of the current scripts skip them: the rsync excludes `build/` but not `.build/`, `check-ios12-apis.sh` skips `*/build/*` but not `*/.build/*`, and the `kiro-ios-verify.sh` fingerprint hashes every file under `ios/`. A probe run confirmed that the generated `.build/.../DerivedSources/test_entry_point.swift` contains `async`/`await` and makes the full `ios/` API_Scan report 6 violations. Task 1.3 adds `.build/` and `.swiftpm/` exclusions to all three scripts (Requirement 16.7).
- **`scripts/shanghai-sync-check.sh`** rsyncs the repo to the build host excluding `.git/`, `build/`, `DerivedData/`, and `*.xcodeproj/` (plus `.build/` and `.swiftpm/` after task 1.3), but it does **not** exclude `Package.swift`, `Sources/`, or `Tests/`. On the host it runs `xcodegen generate`, patches `objectVersion = 77;` → `56;` in every generated `*.xcodeproj/project.pbxproj`, then runs an incremental `xcodebuild -project Lazarus.xcodeproj -target Lazarus`. Because a `.xcodeproj` now exists, the script takes its `xcodebuild` branch — it never runs the fallback `find ... -name '*.swift'` typecheck that would otherwise pick up stray files. `xcodebuild` builds only the targets XcodeGen generated, and neither `Package.swift` nor the `Tests` tree is a member of any target, so the synced test files and `Package.swift` are inert on the host. Building the `Lazarus` app target transitively builds its `LazarusKit` dependency, which is what we want.
- **`scripts/check-ios12-apis.sh`** scans every `*.swift` under `ios/` (excluding `build/` and `DerivedData/`, plus `.build/` and `.swiftpm/` after task 1.3). It scans the Platform files and the test files too. The Foundation subset and Platform files must stay clean; the Platform files legitimately use UIKit/ImageIO/Security, none of which are on the forbidden list. Test files must also avoid forbidden tokens (they are plain XCTest + Foundation, so they will be). The scanner blanks comments and string literals before matching, so fixture JSON strings that happen to contain forbidden substrings do not trip it.

The scanner forbids the bare word `async` except after a dot, so `DispatchQueue.main.async` is allowed. `UIMenu` is forbidden but `UIMenuController` is allowed; this spec needs neither.

The scanner does not check availability. `swift test` on macOS does not catch iOS 13-only Foundation APIs either, because the package builds against the macOS SDK. Example: `HTTPURLResponse.value(forHTTPHeaderField:)` is iOS 13.0+ (confirmed with `swiftc -target arm64-apple-ios12.0 -typecheck`), so the shared `APIClient` reads headers through `allHeaderFields` instead. The Build_Check is the authoritative iOS 12.0 availability check for the shared files.

### Flow

```
Home ──Choose from Library / Take Photo──▶ UIImagePickerController
  │                                               │ picks/captures
  │◀────────── cancel (no image retained) ────────┤
  │                                               ▼
  │                                      ImageDownscaler → Upload_JPEG
  │                                               │ (fail → "could not be prepared/read" + Choose Again)
  │                                               ▼
  └──────────────────────────────────▶ Preview (Send for Analysis / Choose Again)
                                                  │ tap Send  → "Checking…" spinner, Send disabled
                              ┌───────────────────┴───────────────────┐
                     Fixture_Mode                                 Live_Mode
                     MockAPI(scenario)                       APIClient.explainImage
                              └───────────────────┬───────────────────┘
                                                  ▼
                                         ResponseValidator
                              ┌───────────────────┼───────────────────┐
                        validated result      Unknown_Result       transport/HTTP error
                              ▼                   ▼                   ▼
                         ResultCard          ResultCard (Unknown)  RetryState (Retry resends same JPEG)
```

## Components and Interfaces

Code examples use Swift (the detected language). Signatures are indicative; implementation fills in the bodies.

### Data models (`Models.swift`)

`Explain_Response` and its sub-objects model §6.3. They keep validated values exactly as received (Requirement 6.15), so the models store already-constrained Swift types produced by the validator, not raw JSON.

```swift
public enum Kind: String {
    case medicine, bill, flyer, sign, menu, manual, message, other, unclear
}

public enum RiskLevel: String { case high, medium, low, unknown }

public enum RiskCategory: String {
    case delivery, toll, bank
    case paymentApp = "payment-app"
    case irs, job, crypto, romance, medicare, other
}

public struct Risk {
    public let level: RiskLevel
    public let category: RiskCategory
    public let advice: String
}

public enum ActionType: String { case reminder, event }
public enum Recurrence: String { case daily, weekly, none }
public enum Weekday: String { case mon, tue, wed, thu, fri, sat, sun }

public struct ActionItem {                 // a present, validated action (§5.1)
    public let type: ActionType
    public let title: String
    public let start: String?               // ISO 8601 with offset/Z, or nil
    public let recurrence: Recurrence?
    public let times: [String]?             // "HH:mm"
    public let days: [Weekday]?
}

public struct ClarificationOption {
    public let label: String
    public let start: String                // ISO 8601 with offset/Z
}

public struct NeedsClarification {          // §5.2, v1 only field:"start"/reason:"ambiguous-ampm"
    public let options: [ClarificationOption]
}

public struct ExplainResponse {
    public let requestId: String
    public let source: Source               // .live / .fixture
    public let kind: Kind
    public let title: String
    public let keyPoints: [String]
    public let sentences: [String]
    public let action: ActionItem?          // nil means "absent" (action null or type null)
    public let needsClarification: NeedsClarification?
    public let risk: Risk?
}

public enum Source: String { case live, fixture }
```

### Text rules (`TextRules.swift`)

Pure helpers the validator uses; these carry the glossary definitions and must match them exactly. They are the highest-value units for the property tests because the screening rules (Requirement 6.10) are easy to get subtly wrong.

```swift
enum TextRules {
    static func wordCount(_ s: String) -> Int            // split on whitespace, non-empty tokens (§4)
    static func sentenceCount(_ s: String) -> Int        // . ! ? followed by whitespace/end; min 1 for non-empty
    static func containsURLText(_ s: String) -> Bool     // http(s):// or a whitespace token containing '/'
    static func containsMarkdownMarker(_ s: String) -> Bool  // ** __ ` ]( or line starting with # "- " "* " "> " "|"
    static func containsEmoji(_ s: String) -> Bool       // isEmojiPresentation scalar, or isEmoji scalar followed by U+FE0F
    static func containsWholeWordSafe(_ s: String) -> Bool   // whole word "safe", case-insensitive
}
```

`containsURLText` must treat `ReportFraud.ftc.gov` and `7726` as allowed (not URL_Text), and `sentenceCount` must not count the dots inside `ReportFraud.ftc.gov`. These edge cases are pinned by targeted unit tests and exercised by the generators.

### Unknown result (`UnknownResult.swift`)

Builds the §8 fallback. The content fields are fixed; `requestId` and `source` are contextual per the Unknown_Result glossary.

```swift
enum UnknownResult {
    // rawRequestId: the parsed response's requestId if it was a non-empty string, else nil
    static func make(source: Source, rawRequestId: String?,
                     newId: () -> String = { "req_" + UUID().uuidString }) -> ExplainResponse
    // kind=.unclear, title="Could not check this", keyPoints=[],
    // sentences=[<two fixed strings>], action=nil, needsClarification=nil,
    // risk=Risk(level:.unknown, category:.other, advice:<fixed>)
    // requestId = rawRequestId ?? newId(); source as given
}
```

### Response validator (`ResponseValidator.swift`)

The core of Requirement 6. It takes raw bytes plus the current source and returns either a validated `ExplainResponse` or the Unknown_Result. It never throws to the caller and never traps; any failure path returns the Unknown_Result (Requirement 6.1, 6.2).

```swift
public struct ResponseValidator {
    private let newId: () -> String
    public init(newId: @escaping () -> String = { "req_" + UUID().uuidString })

    /// Always returns a value. Never traps. (Req 6.1)
    public func validate(bytes: Data, source: Source) -> ExplainResponse
}
```

Validation order (each failing step returns `UnknownResult.make(source:rawRequestId:)`):

1. Parse `bytes` as JSON with `JSONSerialization`. Not a JSON **object** → Unknown (6.2). Capture `rawRequestId` = the top-level `requestId` if it is a non-empty string, for use in the fallback.
2. All nine documented keys present (`requestId`, `source`, `kind`, `title`, `keyPoints`, `sentences`, `action`, `needsClarification`, `risk`); a missing key → Unknown (6.3). Undocumented keys are ignored (6.4).
3. `requestId` non-empty string and `source` ∈ {`live`,`fixture`} (6.5).
4. `kind` ∈ the nine values (6.6).
5. `title` string, 1–60 characters (6.7).
6. `keyPoints` array of 0–3 strings, each Word_Count ≤ 11 (6.8).
7. `sentences` array of 1–3 non-empty strings, each Word_Count ≤ 25 (6.9).
8. Screen `title`, each `keyPoints`, each `sentences`, and `risk.advice` for URL_Text, Markdown_Marker, Emoji, or the whole word "safe" (6.10).
9. `risk` is `null` or an object with valid `level`, `category`, and non-empty `advice` (6.11); `risk.advice` Sentence_Count ≤ 2 and no sentence Word_Count > 25 (6.12).
10. If `kind == "message"` then `risk` non-null (6.13).
11. `ActionParser.parseAction` and `ActionParser.parseClarification` accept `action` and `needsClarification`; rejection → Unknown (6.14).
12. Build the validated `ExplainResponse` with all field values unchanged (6.15).

`source` in the output is the actual parsed `source` for a validated response (it has already been checked to be `live`/`fixture`), while the Unknown_Result's `source` is the caller-supplied current mode. The validator reads every value defensively (`as?` casts, no force-unwraps, no array index without bounds checks) so arbitrary JSON shapes cannot trap.

### Action parser (`ActionParser.swift`)

Part of the validator (Requirement 7). Returns a three-state result for `action` and a two-state result for `needsClarification`, distinguishing "absent" from "present & valid" from "reject".

```swift
enum ActionParseResult { case absent, action(ActionItem), reject }
enum ClarificationParseResult { case absent, clarification(NeedsClarification), reject }

enum ActionParser {
    static func parseAction(_ json: Any?) -> ActionParseResult
    static func parseClarification(_ json: Any?) -> ClarificationParseResult
}
```

- `action` is `null`, or an object whose `type` is `null` → `.absent` (7.1). Any other non-object value → `.reject` (7.2). The validator has already rejected a missing top-level `action` key (6.3), so the parser never treats "missing" as absent.
- Object with a non-null `type` and all six documented keys present (7.8); `type` ∈ {`reminder`,`event`} (7.2); `title` 1–60 chars (7.3); `start` `null` or ISO 8601 with numeric offset or `Z` (7.4); `recurrence` `null`/`daily`/`weekly`/`none` (7.5); `times` `null` or array of `HH:mm` 00:00–23:59 (7.6); `days` `null` or array from mon–sun (7.7). Any violation → `.reject`.
- `needsClarification` `null` → `.absent`; a non-object → `.reject`; else `field == "start"` and `reason == "ambiguous-ampm"` (7.9) with `options` a non-empty array of `{label: non-empty string, start: ISO 8601 offset/Z}` (7.10); else `.reject`.

ISO 8601 checking requires the string to end in `Z` or `±HH:MM` and to parse with `ISO8601DateFormatter` using `.withInternetDateTime`, retrying with `.withFractionalSeconds` added (both available on iOS 12). An offsetless value is rejected.

### API models (`APIModels.swift`)

Request bodies and the health/error envelopes (§3, §6.1, §6.3, §9).

```swift
struct ExplainImageRequest: Encodable {     // §6.3
    let imageBase64: String
    let question: String?                    // always nil this spec (5.3)
    let locale: String                       // "en-US"
    let clientNow: String                    // ISO 8601 numeric offset
    let timeZone: String                     // IANA name
}

struct HealthStatus { enum State { case ok, degraded, unusable }; let state: State; let apiVersion: String? }

enum RetryKind { case network, server }     // transport/timeout (10.1) vs 500/502/503/504 (10.2)

enum APIOutcome {                            // what APIClient hands back
    case success(Data)                       // raw 200 body for the validator
    case retryable(RetryKind)                // → Retry_State
    case rateLimited(retryAfter: Int?)       // 429 rate-limited
    case quotaExceeded, globalCapReached     // 429 variants
    case payloadTooLarge                     // 413
    case unauthorized                        // 401; the message depends on whether a judge code is stored
    case genericError                        // 400 / other non-200
}
```

`APIClient` does not know whether the bearer token is a judge code. `ResultPresentation` maps `.unauthorized` to the invite-code message (10.8) when `TokenStore.hasJudgeCode` is true, else to the generic message (10.9).

### API client (`APIClient.swift`)

Requirement 5, 10, 12. Uses `URLSession.dataTask(with:completionHandler:)`, a 35-second timeout, and delivers every completion on `DispatchQueue.main` (5.6). The bearer token is set only on the `Authorization` header and never logged or placed in a URL (2.7).

The session is built from `URLSessionConfiguration.ephemeral` with `timeoutIntervalForRequest = 35` and `timeoutIntervalForResource = 35`. `URLRequest.timeoutInterval` alone is an idle timeout and would let a slow 2 MB upload run past the contract's 35-second client timeout (§1, Requirement 5.5). The ephemeral configuration also keeps responses out of the on-disk URL cache. Tests pass a configuration with a `URLProtocol` stub in `protocolClasses`.

`Retry-After` is read from `HTTPURLResponse.allHeaderFields` with a case-insensitive key match, because `value(forHTTPHeaderField:)` is iOS 13+. Endpoint URLs are built with `appendingPathComponent`, so a Backend_URL with a trailing slash still produces `/v1/...`.

```swift
public final class APIClient {
    public init(configuration: URLSessionConfiguration = .ephemeral, timeout: TimeInterval = 35)

    public func health(baseURL: URL,
                       completion: @escaping (HealthStatus) -> Void)     // no Authorization header (12.8)

    public func explainImage(baseURL: URL, body: ExplainImageRequest, bearerToken: String,
                             completion: @escaping (APIOutcome) -> Void)
}
```

Status mapping (10.1–10.9) is computed from the `URLResponse` status and, for 429, the parsed `error.code` and the `Retry-After` header. A transport error or timeout → `.retryable(.network)`. The client returns raw `200` bytes; interpreting them is the validator's job, so a `200` fallback body still flows to the Result_Card as the Unknown_Result rather than the Retry_State.

### Token store (`TokenStore.swift` + `KeychainTokenStorage.swift`)

Requirement 2. The selection logic is Foundation-only and testable; the Keychain persistence is a protocol with a Security-framework implementation in `Platform/`.

```swift
public protocol TokenStorage {               // in-memory double used by swift test
    func string(for key: TokenKey) -> String?
    func set(_ value: String, for key: TokenKey)
    func remove(_ key: TokenKey)
}
public enum TokenKey { case device, judge }

public struct TokenStore {
    public init(storage: TokenStorage, makeDeviceToken: () -> String = DeviceToken.make)
    public func bearerToken() -> String           // judge code if stored, else device token (2.5/2.6)
    public func ensureDeviceToken()               // create+persist if absent, else reuse (2.1/2.2)
    @discardableResult
    public func saveJudgeCode(_ raw: String) -> Bool   // trims whitespace; false (and no change) if regex fails (2.4)
    public func clearJudgeCode()
    public var hasJudgeCode: Bool { get }              // selects the 401 message (10.8/10.9)
}
```

`DeviceToken.make` returns `"dev_" + UUID().uuidString.lowercased()`. `KeychainTokenStorage` writes with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (2.1/2.3). The invite-code regex `^LAZARUS-JUDGE-[A-Z0-9-]{8,40}$` is validated in the Foundation subset so it is unit-testable.

### Mock API and fixtures (`MockAPI.swift`, `Fixtures.swift`)

Requirement 13. `MockAPI` returns, for the selected scenario, either raw response **bytes** (routed through the *same* `ResponseValidator` the live path uses, 13.9) or a simulated network failure.

```swift
public enum FixtureScenario: String, CaseIterable {
    case uspsScam, amoxicillin, foreignMenu, malformed, networkError   // USPS default (13.1)
}

public struct MockAPI {
    public func outcome(for scenario: FixtureScenario) -> APIOutcome
    // .success(bytes) for uspsScam/amoxicillin/foreignMenu/malformed; .retryable(.network) for networkError
}
```

Fixture bytes carry `source: "fixture"` (13.8) and only synthetic names/numbers (13.10). The downscaler still runs on the selected image before `MockAPI` is called (Requirement 4.7), even though the bytes are ignored, so the fixture path exercises the real image pipeline. The four non-error scenarios validate unchanged; `malformed` fails the validator (→ Unknown); `networkError` → Retry.

| Scenario | kind | risk | action | validator outcome |
|---|---|---|---|---|
| USPS scam text (default) | `message` | high / delivery, mentions 7726 + ReportFraud.ftc.gov | null | valid (13.3) |
| Amoxicillin 500 mg bottle | `medicine` | null | reminder, daily, start null, times null | valid (13.4) |
| Foreign menu | `menu` | null | null | valid, English text (13.5) |
| Malformed response | — | — | — | fails → Unknown_Result (13.6) |
| Network error | — | — | — | transport failure → Retry_State (13.7) |

### UI components (app target)

- **HomeViewController** (Requirement 3, 12.7): "Choose from Library", "Take Photo", Privacy_Copy, and a "Test data mode" label while Fixture_Mode is active. Presents `UIImagePickerController` with `.photoLibrary` / `.camera`; if the camera is unavailable, shows "The camera is not available on this device." and stays put (3.4). Cancel retains no image (3.5).
- **PreviewViewController** (Requirement 3.6–3.9): shows the Upload_JPEG, "Send for Analysis", "Choose Again". During a request it shows a "Checking…" spinner and disables Send.
- **ResultCardViewController** (Requirements 8, 9, 7.11–7.13, 11): renders risk banner (above title when risk non-null), title, key points, sentences in contract order; a "Test data" label for fixture results; read-only action/clarification text; "Read Aloud" / "Stop Reading"; and "Choose Another Photo" for Unknown or `kind == "unclear"`. No save/schedule/confirm control (7.13).
- **RiskBannerView** (Requirement 9): fixed label per level ("High risk"/"Medium risk"/"Low risk"/"Unknown"), always shown alongside any color (never color alone); advice below; high-risk 7726/ReportFraud line appended when advice lacks both; "Low risk is not a guarantee." for low.
- **RetryStateView** (Requirement 10): one-sentence message + Retry that resends the same Upload_JPEG through the active mode (10.3), with Retry disabled for `Retry-After` seconds on rate-limit (10.4).
- **SettingsViewController** (Requirement 12): mode choice, Backend_URL field (https + non-empty host, else keep previous + "Enter an https:// address." ), secure Judge_Invite_Code field, Fixture_Scenario picker, "Check Connection", Privacy_Copy.
- **SpeechReader** (Requirement 11): `AVSpeechSynthesizer` with an `en-US` voice; the utterance list (built by `ResultPresentation`) is the risk label plus any 7726/ReportFraud.ftc.gov or "Low risk is not a guarantee." line (when risk non-null), then each sentence in order; speaks only on tap; stops on tap or when the card is left.

All text uses `UIFont.preferredFont(forTextStyle:)` with `adjustsFontForContentSizeCategory = true`, wraps, and lives in scroll views so the largest accessibility size never truncates (Requirement 14). Colors are explicit (no `UIColor.systemBackground`/`.label`).

## Data Models

The in-memory models above are the validated forms. Persistence:

- **UserDefaults** (`AppSettingsStore`): mode, Backend_URL, selected Fixture_Scenario (12.6). No Backend_URL saved ⇒ Fixture_Mode (12.1); clearing the URL ⇒ Fixture_Mode (12.5).
- **Keychain** (`KeychainTokenStorage`): Device_Token and optional Judge_Invite_Code, both `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
- **No image or response persistence.** Images live only in memory between pick and result; nothing is written to disk, matching the Privacy_Copy.

## Error Handling

- **Validation failures** (any Requirement 6/7 rule) → Unknown_Result on the Result_Card, never a guess (6.1, 8.4).
- **Transport error / 35 s timeout** → Retry_State "Could not reach Lazarus. Check your connection and tap Retry." (10.1).
- **500/502/503/504** → Retry_State "Lazarus is having trouble right now. Tap Retry to try again." (10.2).
- **429 rate-limited** → Retry_State "Too many checks in a short time. Please wait, then tap Retry." with Retry disabled for `Retry-After` seconds; enabled immediately if the header is missing or not a non-negative integer (10.4).
- **429 quota-exceeded / global-cap-reached** → fixed "try again tomorrow" / "busy today" messages (10.5, 10.6).
- **413** → "This image is too large. Please try another one." + Choose Again (10.7).
- **401 (`APIOutcome.unauthorized`) with a judge code stored** → "This invite code is not valid. Check it in Settings." (10.8); **400 / 401 without judge code / other non-200** → "Something went wrong. Please try again later." (10.9).
- **Image preparation** → "This photo could not be prepared. Please try another one." (cannot hit size floor, 4.5) or "This photo could not be read. Please try another one." (unreadable, 4.6), each with Choose Again.
- The fixed client messages always replace the server `error.message` (10.10).

All completion handlers run on the main queue (5.6), so error UI updates never touch UIKit off-thread.

## Testing Strategy

**Dual approach.** Property tests cover the parser/validator across a large input space; unit tests cover specific boundaries, the fixed-string mappings, and examples. UIKit/ImageIO behavior (downscaling, pickers, speech, Dynamic Type) is verified by example tests and on-device checks, not by the Foundation-only suite.

**Property suite mechanics** (Requirement 15):

- `swift test` in `ios/LazarusKit`, macOS, no simulator, no third-party packages (15.1), compiling only the Foundation subset (15.2 — `ImageDownscaler`, `KeychainTokenStorage`, and all UIKit live in `Platform/`, outside the package).
- `SeededRNG`: a hand-written deterministic PRNG (e.g. SplitMix64/xorshift) seeded from `LAZARUS_PBT_SEED` when set, else a fixed base seed (15.3, 15.9).
- Two properties are required: Property 1 (totality) and Property 2 (exact Unknown_Result). Property 3 (random valid responses accepted unchanged) is an optional supplement. Requirement 15.10 is covered by required fixed example assertions in `ValidFixtureTests.swift`, which stop a validator that rejects everything from passing Properties 1 and 2.
- Each property runs ≥ 1,000 cases (15.4), mixing (a) random byte sequences, (b) random JSON values, and (c) mutated valid fixtures. Mutations delete fields, change types, set fields to `null`, insert unknown enum values, use over-length strings, use `sentences` with Word_Count > 25 or URL_Text, and use `keyPoints` with Word_Count ≥ 12 (15.5).
- Each property prints its base seed when it starts, because a runtime trap ends the XCTest process before any failure message (15.8). On failure a property prints the base seed and the case index (15.8) and the generated input, so the exact case replays under `LAZARUS_PBT_SEED`.
- Each property test is tagged **Feature: visual-intelligence, Property {n}: {text}**.

**Unit/example tests**: validator field boundaries (title 0/1/60/61 chars; keyPoints 11 vs 12 words; sentences 25 vs 26 words; `kind == "message"` with `risk == null`; `ReportFraud.ftc.gov` not URL_Text; `safe` whole-word vs substring like "unsafe"); ActionParser branches and the exact read-only strings (7.11/7.12); TokenStore create/reuse/select and the invite-code regex (2.1–2.6); Backend_URL validation and health status mapping (12.3, 12.9–12.11); the status→message table (10.1–10.9) including Retry-After parsing; and each fixture scenario end-to-end through the shared validator (13.3–13.7). The USPS §12 example and the four non-error fixtures assert the validator returns them unchanged (6.15, 15.10).

**Build verification** (Requirement 16): run `swift test` in `ios/LazarusKit`; then `./scripts/check-ios12-apis.sh` over all `ios/` Swift files; then `./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus --build` (pass = exit 0 with `REMOTE_XCODEBUILD_OK (Release)`). Following `.kiro/steering/ios-verify.md`, compiler errors get at most 3 fix rounds; SSH, rsync, or XcodeGen failures are reported without changing Swift code. Record each check separately in `docs/KIRO_LOG.md` with the local `git rev-parse HEAD`, whether `ios/` had uncommitted changes, and a statement that no signed install or on-device run was performed unless it was.

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system — essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

### Property 1: The validator is total and never traps

*For any* sequence of bytes — random bytes, random JSON values, or arbitrarily mutated fixtures — `ResponseValidator.validate(bytes:source:)`, including the `ActionParser` it calls, returns an `ExplainResponse` value without a runtime trap, overflow, force-unwrap failure, or out-of-bounds access.

**Validates: Requirements 6.1, 6.2, 7.1, 7.2, 7.3, 7.4, 7.5, 7.6, 7.7, 7.8, 7.9, 7.10, 15.3, 15.4, 15.6**

### Property 2: Malformed or invalid input yields the exact Unknown_Result

*For any* input that is not a JSON object, is missing one of the nine documented keys, or fails any Requirement 6 or Requirement 7 rule, `ResponseValidator.validate(bytes:source:)` returns the Unknown_Result whose content fields exactly equal the §8 `/v1/explain-image` fallback — `kind == "unclear"`, `title == "Could not check this"`, `keyPoints == []`, the two fixed `sentences`, `action == nil`, `needsClarification == nil`, and `risk == {level: "unknown", category: "other", advice: <fixed>}` — with `source` equal to the current mode and `requestId` equal to the raw response's `requestId` when it is a non-empty string, otherwise a client-generated identifier.

**Validates: Requirements 6.2, 6.3, 6.5, 6.6, 6.7, 6.8, 6.9, 6.10, 6.11, 6.12, 6.13, 6.14, 15.5, 15.7**

### Property 3: Valid responses are accepted unchanged (optional)

Properties 1 and 2 are the required property tests. This property is an optional supplement; the fixed §12 USPS and fixture assertions in `ValidFixtureTests.swift` are required and cover Requirement 15.10.

*For any* response that satisfies every Requirement 6 and Requirement 7 rule, `ResponseValidator.validate(bytes:source:)` returns a validated `ExplainResponse` whose `requestId`, `source`, `kind`, `title`, `keyPoints`, `sentences`, `action`, `needsClarification`, and `risk` all equal the values carried in the input, with no field dropped, reordered, or rewritten. In particular the §12 USPS example and every valid Fixture_Scenario response pass through unchanged.

**Validates: Requirements 6.4, 6.15, 13.9, 15.10**
