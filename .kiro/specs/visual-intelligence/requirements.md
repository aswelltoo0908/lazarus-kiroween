# Requirements Document

## Introduction

Spec #1 for Lazarus: screenshot and photo risk guidance on an iPhone 6 running iOS 12. The user picks a photo from the library or takes one with the camera, previews the downscaled image, and taps Send for Analysis. The app sends the image to `POST /v1/explain-image` (or to a synthetic fixture source) and shows a result card with a title, key points, spoken-style sentences, a text-labelled risk banner, and a read-only description of any suggested reminder. Malformed or inconclusive responses become an Unknown result. Request failures show an actionable Retry state.

The feature covers the XcodeGen project (`ios/project.yml`), the `LazarusKit` static library, the `Lazarus` UIKit app, a Settings screen (Synthetic Fixture Mode, Live Backend URL, optional Judge Invite Code, health check), a SwiftPM test package run with `swift test` on macOS, and the build and logging checks.

API behavior follows `docs/api-contract.md` v1 (locked). Section references (§) point to that document.

Out of scope for this spec: voice input, the Share Extension, `/v1/ask`, `/v1/write`, the reminder confirmation card, EventKit, and the Reminders permission.

## Glossary

- **Lazarus_App**: The `Lazarus` iOS application target. Pure UIKit, iOS 12.0 deployment target, `AppDelegate` owns `window`, no scene lifecycle.
- **LazarusKit**: The static library target (`type: library.static`, `MACH_O_TYPE: staticlib`) linked into Lazarus_App. Contains models, Response_Validator, API_Client, Mock_API, Token_Store, and Image_Downscaler.
- **Kit_Package**: The SwiftPM package at `ios/LazarusKit/Package.swift`. Compiles the Foundation-only subset of LazarusKit sources plus the tests under a `Tests` directory.
- **Project_Spec**: The XcodeGen file `ios/project.yml`.
- **Explain_Response**: The `POST /v1/explain-image` `200` response body defined in §6.3, with fields `requestId`, `source`, `kind`, `title`, `keyPoints`, `sentences`, `action`, `needsClarification`, and `risk`.
- **Response_Validator**: The LazarusKit component that turns raw response bytes into either a validated Explain_Response or the Unknown_Result. The Response_Validator includes the Action_Parser.
- **Action_Parser**: The part of Response_Validator that parses and validates the `action` (§5.1) and `needsClarification` (§5.2) values.
- **Unknown_Result**: The client-side fallback Explain_Response that equals the §8 `/v1/explain-image` fallback: `kind` `"unclear"`, `title` `"Could not check this"`, `keyPoints` `[]`, `sentences` `["I could not check this clearly enough to give a result.", "If it asks for money or personal details, contact the sender through their official website or phone number."]`, `action` `null`, `needsClarification` `null`, `risk` `{ "level": "unknown", "category": "other", "advice": "If you are unsure, contact the sender through their official website or phone number." }`. The `requestId` is the raw response's `requestId` when that value is a non-empty string, otherwise a client-generated identifier. The `source` is `"fixture"` in Fixture_Mode and `"live"` in Live_Mode.
- **API_Client**: The LazarusKit component that sends `GET /v1/health` and `POST /v1/explain-image` requests with `URLSession.dataTask` and completion closures.
- **Mock_API**: The LazarusKit component that returns synthetic results for the selected Fixture_Scenario in place of network calls.
- **Fixture_Scenario**: One of five synthetic scenarios used by Mock_API: USPS scam text, Amoxicillin 500 mg bottle, Foreign menu, Malformed response, Network error.
- **Fixture_Mode**: The "Synthetic Fixture Mode" setting. Analysis requests go to Mock_API and no network request is made.
- **Live_Mode**: The "Live Backend" setting. Analysis requests go to the Backend_URL through API_Client.
- **Backend_URL**: The base URL of the Lazarus API entered in Settings, for example `https://api.example.com`.
- **Token_Store**: The LazarusKit component that holds the Device_Token and the optional Judge_Invite_Code and returns the bearer token to send.
- **Device_Token**: The string `"dev_" + UUID().uuidString.lowercased()` matching `^dev_[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$` (§2).
- **Judge_Invite_Code**: An invite code matching `^LAZARUS-JUDGE-[A-Z0-9-]{8,40}$` (§2), entered by a judge in Settings.
- **Image_Downscaler**: The LazarusKit component (UIKit and ImageIO, excluded from Kit_Package) that produces the Upload_JPEG.
- **Upload_JPEG**: The JPEG produced by Image_Downscaler: longest side at most 1,280 px, quality 0.6, at most 1,500,000 bytes.
- **Preview_Screen**: The Lazarus_App screen that shows the Upload_JPEG with a Send for Analysis control and a Choose Again control.
- **Result_Card**: The Lazarus_App view that shows one Explain_Response.
- **Risk_Banner**: The part of Result_Card that shows the `risk` object.
- **Retry_State**: The Lazarus_App error view with a one-sentence message and a Retry control that resends the same Upload_JPEG.
- **Settings_Screen**: The Lazarus_App screen for the mode, Backend_URL, Judge_Invite_Code, Fixture_Scenario, and health check.
- **Speech_Reader**: The Lazarus_App component that reads text aloud with `AVSpeechSynthesizer` and an `en-US` voice.
- **Property_Test_Suite**: The XCTest tests in Kit_Package that run seeded random cases against Response_Validator. Two properties are required: totality (Property 1) and the exact Unknown_Result for invalid input (Property 2).
- **Privacy_Copy**: The exact string "Lazarus only reads or uploads when you tap. Our server never stores your text or photos."
- **Word_Count**: The number of non-empty substrings produced by splitting a string on whitespace (§4).
- **URL_Text**: Text that contains `http://` or `https://` (case-insensitive), or a whitespace-separated token that contains `/`. Plain domains such as `ReportFraud.ftc.gov` and numbers such as `7726` are not URL_Text.
- **Markdown_Marker**: Any of `**`, `__`, a backtick, `](`, or a line that begins with `#`, `- `, `* `, `> `, or `|`.
- **Emoji_Character**: A Unicode scalar whose `isEmojiPresentation` property is true, or a scalar whose `isEmoji` property is true that is followed by the variation selector U+FE0F (for example "❤️"). Digits such as `7726` without U+FE0F are not Emoji_Character.
- **Sentence_Count**: The number of `.`, `!`, or `?` characters that are followed by whitespace or by the end of the string, with a minimum of 1 for non-empty text. The dots inside `ReportFraud.ftc.gov` do not count.
- **Build_Check**: The command `./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus --build`, an unsigned Release `xcodebuild` for `arm64-apple-ios12.0` on Xcode 15.4.
- **API_Scan**: The command `./scripts/check-ios12-apis.sh`, which reports iOS 13+ API uses in Swift files.
- **Kiro_Log**: The file `docs/KIRO_LOG.md`.
- **Repository**: The Lazarus Git working tree, including the tracked `.gitignore`.
- **Developer**: The person or Kiro agent implementing this spec and running its checks.

## Requirements

### Requirement 1: Xcode project definition

**User Story:** As a developer, I want the iOS project generated from one XcodeGen file, so that Xcode 15.4 on the build host builds the app for iOS 12.0 without hand edits.

#### Acceptance Criteria

1. THE Project_Spec SHALL set `IPHONEOS_DEPLOYMENT_TARGET` to `12.0`, `SWIFT_VERSION` to `5.0`, and `TARGETED_DEVICE_FAMILY` to `"1"` for every target.
2. THE Project_Spec SHALL define an `options.postGenCommand` that replaces `objectVersion = 77;` with `objectVersion = 56;` in the generated `project.pbxproj`, run from the directory that contains the generated `Lazarus.xcodeproj`.
3. THE Project_Spec SHALL define LazarusKit as a target with `type: library.static` and `MACH_O_TYPE: staticlib`.
4. THE Project_Spec SHALL define Lazarus_App as an iOS application target that links LazarusKit and embeds zero dynamic frameworks built from this repository.
5. THE Project_Spec SHALL compile LazarusKit from the same source files that Kit_Package uses, plus the UIKit and ImageIO source files, and SHALL exclude `Package.swift` and every `Tests` directory from the LazarusKit target.
6. THE Lazarus_App Info.plist SHALL omit `UIApplicationSceneManifest`, SHALL set the display name to `Lazarus`, and SHALL include an `NSCameraUsageDescription` string.
7. THE Repository `.gitignore` SHALL exclude `ios/build/`, the generated `ios/*.xcodeproj/` directory, and the SwiftPM `.build/` and `.swiftpm/` directories.
8. THE Lazarus_App and LazarusKit sources SHALL depend only on Apple system frameworks, with zero third-party packages.

### Requirement 2: Device token and judge invite code

**User Story:** As a judge, I want the app to work with no account and to accept my invite code, so that I can test the live backend with a higher quota.

#### Acceptance Criteria

1. WHEN Lazarus_App launches and Token_Store holds no Device_Token, THE Token_Store SHALL create a Device_Token and store the Device_Token in the Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
2. WHEN Lazarus_App launches and Token_Store holds a Device_Token, THE Token_Store SHALL reuse the stored Device_Token.
3. WHEN the user saves a Judge_Invite_Code in Settings_Screen, THE Token_Store SHALL store the Judge_Invite_Code in the Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
4. IF the user saves an invite code that, after trimming leading and trailing whitespace, does not match `^LAZARUS-JUDGE-[A-Z0-9-]{8,40}$`, THEN THE Settings_Screen SHALL keep the previous value and display "This invite code format is not valid."
5. WHILE a Judge_Invite_Code is stored, THE Token_Store SHALL return the Judge_Invite_Code as the bearer token.
6. WHEN the user clears the Judge_Invite_Code, THE Token_Store SHALL delete the Judge_Invite_Code and return the Device_Token as the bearer token.
7. THE API_Client SHALL send the bearer token only in the `Authorization: Bearer <token>` header, with the token absent from every URL and every log message.
8. THE Repository SHALL contain only synthetic tokens in source and test files, with zero real Judge_Invite_Code values.

### Requirement 3: Image selection with explicit consent

**User Story:** As Grandpa Joe, I want to choose a screenshot or take a photo and confirm before anything is sent, so that nothing leaves my phone without my tap.

#### Acceptance Criteria

1. THE Lazarus_App home screen SHALL display a "Choose from Library" control, a "Take Photo" control, and the Privacy_Copy.
2. WHEN the user taps "Choose from Library", THE Lazarus_App SHALL present `UIImagePickerController` with source type photo library.
3. WHEN the user taps "Take Photo", THE Lazarus_App SHALL present `UIImagePickerController` with source type camera.
4. IF the camera source type is unavailable when the user taps "Take Photo", THEN THE Lazarus_App SHALL display "The camera is not available on this device." and remain on the home screen.
5. WHEN the user cancels the image picker, THE Lazarus_App SHALL return to the home screen with no image retained.
6. WHEN the user selects or captures an image, THE Lazarus_App SHALL show the Preview_Screen with the Upload_JPEG, a "Send for Analysis" control, and a "Choose Again" control.
7. THE Lazarus_App SHALL start an analysis request only after the user taps "Send for Analysis" on the Preview_Screen.
8. THE Lazarus_App SHALL access the photo library only through `UIImagePickerController` after the user taps "Choose from Library".
9. WHILE an analysis request is in progress, THE Preview_Screen SHALL display a progress indicator with the text "Checking…" and disable the "Send for Analysis" control.

### Requirement 4: Image downscaling

**User Story:** As a user of an iPhone 6 with 1 GB of RAM, I want photos shrunk before upload, so that the app does not run out of memory and the upload stays within the API limits.

#### Acceptance Criteria

1. WHEN the picker result includes an image file URL, THE Image_Downscaler SHALL create the Upload_JPEG from that URL with an ImageIO thumbnail of maximum pixel size 1,280 that applies the image orientation transform, without decoding the full-size bitmap.
2. WHEN the picker result has no image file URL, THE Image_Downscaler SHALL downscale the returned image once to a longest side of at most 1,280 px and release the reference to the full-size image.
3. THE Image_Downscaler SHALL encode the Upload_JPEG with JPEG compression quality 0.6.
4. IF the encoded JPEG exceeds 1,500,000 bytes, THEN THE Image_Downscaler SHALL reduce the pixel dimensions and re-encode until the JPEG is at most 1,500,000 bytes.
5. IF the Image_Downscaler cannot produce a JPEG of at most 1,500,000 bytes with a longest side of at least 320 px, THEN THE Lazarus_App SHALL display "This photo could not be prepared. Please try another one." and offer "Choose Again".
6. IF the Image_Downscaler cannot read the selected image, THEN THE Lazarus_App SHALL display "This photo could not be read. Please try another one." and offer "Choose Again".
7. WHILE Fixture_Mode is active, THE Lazarus_App SHALL pass every selected image through Image_Downscaler before calling Mock_API.

### Requirement 5: Explain-image request

**User Story:** As a developer, I want the app to send requests exactly as the contract defines, so that the iOS app and the backend agree.

#### Acceptance Criteria

1. WHEN the user taps "Send for Analysis" in Live_Mode, THE API_Client SHALL send `POST <Backend_URL>/v1/explain-image` with `Content-Type: application/json` and a JSON body containing `imageBase64`, `question`, `locale`, `clientNow`, and `timeZone`.
2. THE API_Client SHALL set `imageBase64` to the standard base64 encoding of the Upload_JPEG without a `data:` prefix.
3. THE API_Client SHALL set `question` to `null` and `locale` to `"en-US"`.
4. THE API_Client SHALL set `clientNow` to the current device time in ISO 8601 with a numeric UTC offset and `timeZone` to the device IANA time zone name.
5. THE API_Client SHALL apply a 35-second timeout to every request, measured as the total time from sending the request to receiving the complete response.
6. THE API_Client SHALL deliver every completion result to the caller on the main queue.

### Requirement 6: Response validation

**User Story:** As Grandpa Joe, I want the app to show only results that pass the contract rules, so that a broken or odd answer never looks like a real verdict.

#### Acceptance Criteria

1. WHEN Response_Validator receives response bytes, THE Response_Validator SHALL return either a validated Explain_Response or the Unknown_Result.
2. IF the response bytes are not a JSON object, THEN THE Response_Validator SHALL return the Unknown_Result.
3. IF any of the nine documented Explain_Response keys is missing, THEN THE Response_Validator SHALL return the Unknown_Result.
4. THE Response_Validator SHALL ignore keys that the contract does not document.
5. IF `requestId` is not a non-empty string or `source` is not `"live"` or `"fixture"`, THEN THE Response_Validator SHALL return the Unknown_Result.
6. IF `kind` is not one of `"medicine"`, `"bill"`, `"flyer"`, `"sign"`, `"menu"`, `"manual"`, `"message"`, `"other"`, or `"unclear"`, THEN THE Response_Validator SHALL return the Unknown_Result.
7. IF `title` is not a string of 1 to 60 characters, THEN THE Response_Validator SHALL return the Unknown_Result.
8. IF `keyPoints` is not an array of 0 to 3 strings with a Word_Count of at most 11 each, THEN THE Response_Validator SHALL return the Unknown_Result.
9. IF `sentences` is not an array of 1 to 3 non-empty strings with a Word_Count of at most 25 each, THEN THE Response_Validator SHALL return the Unknown_Result.
10. IF `title`, any `keyPoints` item, any `sentences` item, or `risk.advice` contains URL_Text, a Markdown_Marker, an Emoji_Character, or the whole word "safe" (case-insensitive), THEN THE Response_Validator SHALL return the Unknown_Result.
11. IF `risk` is neither `null` nor an object with `level` in `"high"`, `"medium"`, `"low"`, `"unknown"`, `category` in `"delivery"`, `"toll"`, `"bank"`, `"payment-app"`, `"irs"`, `"job"`, `"crypto"`, `"romance"`, `"medicare"`, `"other"`, and a non-empty string `advice`, THEN THE Response_Validator SHALL return the Unknown_Result.
12. IF `risk.advice` has a Sentence_Count above 2 or contains a sentence with a Word_Count above 25, THEN THE Response_Validator SHALL return the Unknown_Result.
13. IF `kind` is `"message"` and `risk` is `null`, THEN THE Response_Validator SHALL return the Unknown_Result.
14. IF the Action_Parser rejects `action` or `needsClarification`, THEN THE Response_Validator SHALL return the Unknown_Result.
15. THE Response_Validator SHALL accept the §12 USPS example response and every valid Fixture_Scenario response as validated Explain_Response values with all field values unchanged.

### Requirement 7: Action and clarification parsing

**User Story:** As Grandpa Joe, I want a suggested reminder from a pill label described in plain words, so that I know what the label says without the app scheduling anything.

#### Acceptance Criteria

1. WHEN `action` is `null` or an object whose `type` is `null`, THE Action_Parser SHALL treat the action as absent.
2. IF `action` is neither `null` nor a JSON object, or is an object whose `type` is not `null`, `"reminder"`, or `"event"`, THEN THE Action_Parser SHALL reject the action.
3. IF `action.title` is not a string of 1 to 60 characters, THEN THE Action_Parser SHALL reject the action.
4. IF `action.start` is neither `null` nor an ISO 8601 date-time string with a numeric offset or `Z`, THEN THE Action_Parser SHALL reject the action.
5. IF `action.recurrence` is neither `null` nor one of `"daily"`, `"weekly"`, `"none"`, THEN THE Action_Parser SHALL reject the action.
6. IF `action.times` is neither `null` nor an array of strings matching 24-hour `HH:mm` (`00:00` to `23:59`), THEN THE Action_Parser SHALL reject the action.
7. IF `action.days` is neither `null` nor an array of strings from `"mon"`, `"tue"`, `"wed"`, `"thu"`, `"fri"`, `"sat"`, `"sun"`, THEN THE Action_Parser SHALL reject the action.
8. IF any of the six documented `action` keys is missing from an `action` object whose `type` is not `null`, THEN THE Action_Parser SHALL reject the action.
9. IF `needsClarification` is neither `null` nor a JSON object, or its `field` is not `"start"`, or its `reason` is not `"ambiguous-ampm"`, THEN THE Action_Parser SHALL reject the clarification.
10. IF `needsClarification.options` is not a non-empty array of objects that each contain a non-empty string `label` and an ISO 8601 `start` with a numeric offset or `Z`, THEN THE Action_Parser SHALL reject the clarification.
11. WHEN a validated Explain_Response has a present action, THE Result_Card SHALL display the action as read-only text in the form "Suggested reminder: <title>, <recurrence>, <times>", using "Suggested event" for `type` `"event"`; <recurrence> is "daily", "weekly", "one time" for `"none"`, or "repeat not printed" for `null`; <times> is the `times` values joined with " and ", or "times not printed" for `null`; for example "Suggested reminder: Take Amoxicillin 500 mg, daily, times not printed".
12. WHEN a validated Explain_Response has a non-null `needsClarification`, THE Result_Card SHALL display the option labels joined with " or " as read-only text, for example "Time not clear: 8:00 AM or 8:00 PM".
13. THE Result_Card SHALL display actions without any save, schedule, or confirm control, and THE Lazarus_App SHALL request no Reminders or Calendar permission.

### Requirement 8: Result card

**User Story:** As Grandpa Joe, I want a short, readable result, so that I understand what the photo shows and what to do next.

#### Acceptance Criteria

1. WHEN Response_Validator returns a result, THE Result_Card SHALL display the `title`, each `keyPoints` item, and each `sentences` item in contract order.
2. WHEN the displayed result has `source` `"fixture"`, THE Result_Card SHALL display a visible "Test data" label.
3. WHEN the displayed result has a non-null `risk`, THE Result_Card SHALL display the Risk_Banner above the `title`.
4. WHEN Response_Validator returns the Unknown_Result, THE Result_Card SHALL display the Unknown_Result text and a "Choose Another Photo" control.
5. WHEN the displayed result has `kind` `"unclear"`, THE Result_Card SHALL display a "Choose Another Photo" control.
6. THE Lazarus_App SHALL keep the word "safe" out of every user-visible string that the Lazarus_App defines.

### Requirement 9: Risk banner

**User Story:** As Grandpa Joe, I want the risk level written out in words with an official next step, so that I can act on it even if I cannot tell colors apart.

#### Acceptance Criteria

1. THE Risk_Banner SHALL display the text label "High risk" for `level` `"high"`, "Medium risk" for `"medium"`, "Low risk" for `"low"`, and "Unknown" for `"unknown"`.
2. THE Risk_Banner SHALL display the text label in addition to any background color, so that each level is identifiable without color.
3. THE Risk_Banner SHALL display the `risk.advice` text below the text label.
4. WHEN `risk.level` is `"high"` and `risk.advice` does not contain both "7726" and "ReportFraud.ftc.gov", THE Risk_Banner SHALL also display "If this came as a text, forward it to 7726, then report it at ReportFraud.ftc.gov."
5. WHEN `risk.level` is `"low"`, THE Risk_Banner SHALL also display "Low risk is not a guarantee."

### Requirement 10: Request failures and retry

**User Story:** As Maya, I want a clear message and a Retry button when the network fails, so that I can try again without picking the photo again.

#### Acceptance Criteria

1. IF the request fails with a network error or the 35-second timeout, THEN THE Lazarus_App SHALL show the Retry_State with "Could not reach Lazarus. Check your connection and tap Retry."
2. IF the response status is 500, 502, 503, or 504, THEN THE Lazarus_App SHALL show the Retry_State with "Lazarus is having trouble right now. Tap Retry to try again."
3. WHEN the user taps Retry in the Retry_State, THE Lazarus_App SHALL resend the same Upload_JPEG through the active mode without reopening the image picker.
4. IF the response is `429` with `error.code` `"rate-limited"`, THEN THE Lazarus_App SHALL show the Retry_State with "Too many checks in a short time. Please wait, then tap Retry." and the Retry control disabled for the number of seconds in the `Retry-After` header, and enabled immediately when the header is missing or is not a non-negative integer.
5. IF the response is `429` with `error.code` `"quota-exceeded"`, THEN THE Lazarus_App SHALL display "You have reached today's limit. Please try again tomorrow."
6. IF the response is `429` with `error.code` `"global-cap-reached"`, THEN THE Lazarus_App SHALL display "Lazarus is busy today. Please try again tomorrow."
7. IF the response is `413`, THEN THE Lazarus_App SHALL display "This image is too large. Please try another one." and offer "Choose Again".
8. IF the response is `401` while a Judge_Invite_Code is stored, THEN THE Lazarus_App SHALL display "This invite code is not valid. Check it in Settings."
9. IF the response is `400`, a `401` while no Judge_Invite_Code is stored, or any other non-`200` status not covered by this requirement, THEN THE Lazarus_App SHALL display "Something went wrong. Please try again later."
10. THE Lazarus_App SHALL display the fixed messages in this requirement in place of the server `error.message` text.

### Requirement 11: Read aloud

**User Story:** As Grandpa Joe, I want to hear the result when I tap a button, so that I do not have to read small text.

#### Acceptance Criteria

1. THE Result_Card SHALL display a "Read Aloud" control.
2. WHEN the user taps "Read Aloud", THE Speech_Reader SHALL speak, with an `en-US` voice, the Risk_Banner text label and any Requirement 9.4 or 9.5 line (when `risk` is non-null), followed by each `sentences` item in order.
3. WHILE the Speech_Reader is speaking, THE Result_Card SHALL show the control as "Stop Reading".
4. WHEN the user taps "Stop Reading", THE Speech_Reader SHALL stop speaking immediately.
5. WHEN the user leaves the Result_Card, THE Speech_Reader SHALL stop speaking.
6. THE Speech_Reader SHALL start speaking only after the user taps "Read Aloud".

### Requirement 12: Settings and backend selection

**User Story:** As a judge, I want to switch between test data and the live backend and check the connection, so that I can verify the real service from the phone.

#### Acceptance Criteria

1. WHILE no Backend_URL is saved, THE Lazarus_App SHALL use Fixture_Mode.
2. THE Settings_Screen SHALL display a mode choice with "Synthetic Fixture Mode" and "Live Backend", a Backend_URL field, a Judge_Invite_Code field with secure text entry, a Fixture_Scenario picker, a "Check Connection" control, and the Privacy_Copy.
3. IF the user saves a Backend_URL that, after trimming leading and trailing whitespace, has a scheme other than `https` or an empty host, THEN THE Settings_Screen SHALL keep the previous value and display "Enter an https:// address."
4. IF the user selects "Live Backend" while no valid Backend_URL is saved, THEN THE Settings_Screen SHALL keep Fixture_Mode selected and display "Enter an https:// address first."
5. WHEN the user clears the Backend_URL, THE Lazarus_App SHALL switch to Fixture_Mode.
6. THE Lazarus_App SHALL persist the mode, the Backend_URL, and the selected Fixture_Scenario across app launches.
7. WHILE Fixture_Mode is active, THE Lazarus_App home screen SHALL display the label "Test data mode".
8. WHEN the user taps "Check Connection" with a valid Backend_URL, THE API_Client SHALL send `GET <Backend_URL>/v1/health` without an `Authorization` header.
9. WHEN the health response is a `200` JSON object with `status` `"ok"` and a string `apiVersion`, THE Settings_Screen SHALL display "Connected. Service is running (API <apiVersion>)."
10. WHEN the health response is a `200` JSON object with `status` `"degraded"`, THE Settings_Screen SHALL display "Connected, but the service is degraded. Checks may fail."
11. IF the health request fails, times out, returns a non-`200` status, or returns any body not covered by criteria 9 and 10, THEN THE Settings_Screen SHALL display "Could not reach this backend. Check the address and try again."
12. IF the user taps "Check Connection" while no valid Backend_URL is entered, THEN THE Settings_Screen SHALL display "Enter an https:// address first." and send no request.

### Requirement 13: Synthetic fixture scenarios

**User Story:** As a developer and demo presenter, I want fixed synthetic scenarios, so that every result state can be shown on the device without a backend or real personal data.

#### Acceptance Criteria

1. THE Mock_API SHALL provide the five Fixture_Scenario values, with "USPS scam text" selected by default.
2. WHILE Fixture_Mode is active, WHEN the user taps "Send for Analysis" or Retry, THE Mock_API SHALL produce the result for the Fixture_Scenario selected in Settings_Screen.
3. WHEN the "USPS scam text" scenario runs, THE Mock_API SHALL return response bytes for a `kind` `"message"` response with `risk.level` `"high"` and `risk.category` `"delivery"` whose text mentions 7726 and ReportFraud.ftc.gov.
4. WHEN the "Amoxicillin 500 mg bottle" scenario runs, THE Mock_API SHALL return response bytes for a `kind` `"medicine"` response with `risk` `null` and an `action` of `type` `"reminder"`, `recurrence` `"daily"`, `start` `null`, and `times` `null`.
5. WHEN the "Foreign menu" scenario runs, THE Mock_API SHALL return response bytes for a `kind` `"menu"` response with `risk` `null` whose `title`, `keyPoints`, and `sentences` are in English.
6. WHEN the "Malformed response" scenario runs, THE Mock_API SHALL return response bytes that fail Response_Validator, so that the Result_Card shows the Unknown_Result.
7. WHEN the "Network error" scenario runs, THE Mock_API SHALL return a network failure, so that the Lazarus_App shows the Retry_State.
8. THE Mock_API SHALL set `source` to `"fixture"` in every fixture response.
9. THE Mock_API SHALL pass every fixture response through the same Response_Validator used in Live_Mode.
10. THE Mock_API fixtures SHALL contain only synthetic names, numbers, and text.

### Requirement 14: Accessibility, language, and naming

**User Story:** As Grandpa Joe, I want large readable English text, so that I can use the app with my usual text size.

#### Acceptance Criteria

1. THE Lazarus_App SHALL render every text element with a Dynamic Type text style that updates when the system content size category changes.
2. WHILE the largest accessibility text size is active, THE Lazarus_App SHALL wrap every text element and keep every text element reachable by scrolling, with zero truncated labels.
3. THE Lazarus_App SHALL present all user-visible text in English (en-US).
4. THE Lazarus_App SHALL exclude the words "Apple" and "Siri" and any Apple or Siri logo from the app name and every user-visible string that the Lazarus_App defines. Server-provided result text is shown as received, because a scam screenshot may name the company it imitates.
5. THE Lazarus_App and LazarusKit Swift sources SHALL produce zero API_Scan violations.

### Requirement 15: Property tests on macOS

**User Story:** As a developer, I want seeded property tests for the parser, so that no payload from the network can crash the app or produce a guessed result.

#### Acceptance Criteria

1. THE Kit_Package SHALL build and run its tests with `swift test` on macOS, with zero `iphonesimulator` use and zero third-party packages.
2. THE Kit_Package SHALL compile only Foundation-dependent LazarusKit sources, with Image_Downscaler and all UIKit and ImageIO code excluded.
3. THE Property_Test_Suite SHALL generate inputs with a hand-written seeded pseudo-random generator.
4. THE Property_Test_Suite SHALL run 1,000 cases per property, mixing random byte sequences, random JSON values, and mutated valid fixtures.
5. THE Property_Test_Suite SHALL mutate valid fixtures by deleting fields, changing field types, setting fields to `null`, inserting unknown enum values, using over-length strings, using `sentences` items with a Word_Count above 25 or containing URL_Text, and using `keyPoints` items with a Word_Count of 12 or more.
6. THE Property_Test_Suite SHALL verify that Response_Validator and Action_Parser return a value without a runtime trap for every generated input.
7. THE Property_Test_Suite SHALL verify that every generated input that is malformed or fails a Requirement 6 or Requirement 7 rule produces the Unknown_Result with every field equal to the §8 fallback values.
8. THE Property_Test_Suite SHALL print the base seed when each property starts, so a runtime trap that ends the test process can be replayed, and IF a property case fails, THEN THE Property_Test_Suite SHALL print the seed and case index of the failing case.
9. WHERE the environment variable `LAZARUS_PBT_SEED` is set, THE Property_Test_Suite SHALL use that value as the base seed.
10. THE Kit_Package tests SHALL verify, with fixed example assertions, that each valid Fixture_Scenario response and the §12 USPS example pass Response_Validator unchanged, so a validator that rejects every input cannot pass the suite.

### Requirement 16: Build verification and logging

**User Story:** As a developer, I want each check recorded separately, so that compile results are never mistaken for device tests.

#### Acceptance Criteria

1. WHEN implementation is complete, THE Developer SHALL run `swift test` in `ios/LazarusKit` and record the pass or fail result.
2. WHEN implementation is complete, THE Developer SHALL run the Build_Check and record the result, with exit status 0 and the line `REMOTE_XCODEBUILD_OK (Release)` counted as a pass.
3. WHEN implementation is complete, THE Developer SHALL run the API_Scan over all Swift files under `ios/` and record the result.
4. THE Kiro_Log SHALL contain a dated entry for this spec that records the local `git rev-parse HEAD`, whether `ios/` had uncommitted changes when each build host check ran, each change made, and each check with its outcome as a separate item.
5. THE Kiro_Log entry SHALL state that no signed installation and no on-device run were performed, unless they were performed.
6. THE Repository SHALL contain zero signing keys, provisioning profiles, signed builds, `.ipa` files, or real Judge_Invite_Code values after this spec is implemented.
7. THE Build_Check rsync, the API_Scan file search, and the `scripts/kiro-ios-verify.sh` change fingerprint SHALL skip the SwiftPM `.build/` and `.swiftpm/` directories, so `swift test` output in `ios/LazarusKit` is never synced to the build host, scanned, or treated as an `ios/` change.
