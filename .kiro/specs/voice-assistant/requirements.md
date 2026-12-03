# Requirements Document

## Introduction

Spec #2 for Lazarus. It builds on the existing `ios/` codebase from `.kiro/specs/visual-intelligence` (spec #1) and adds three things to the iPhone 6 / iOS 12 app:

1. A Voice tab. The user taps Talk and speaks, or types, a request such as "Remind me every day at 8". The app sends the text to `POST /v1/ask` and reads the reply aloud automatically. Speech recognition uses the en-US system recognizer with a 60-second session limit, and typed text or keyboard dictation is the fallback.
2. A Write tab. The user pastes or types text and picks Rewrite, Summarize, Translate, or Change Tone. The app sends the text to `POST /v1/write` and shows the result with a one-tap Copy control. The result is read aloud only on tap.
3. A Confirmation_Card. Any `action` from a Voice reply or from a Visual result (for example the pill bottle) opens an editable card. The user resolves an ambiguous time with explicit option buttons, fills in missing fields, and taps Save. The app writes `EKReminder` or `EKEvent` items and shows "Saved" only after every EventKit write succeeds.

The app root becomes a tab bar with Visual, Voice, Write, and Settings tabs, preceded by a one-page first-launch onboarding screen. Permissions are requested only on first use.

API behavior follows `docs/api-contract.md` v1 (locked, no change needed). Section references (§) point to that document. Requirement references of the form "spec #1 Requirement N.M" point to `.kiro/specs/visual-intelligence/requirements.md`.

**Supersedes:** this spec supersedes spec #1 Requirement 7.13 ("THE Result_Card SHALL display actions without any save, schedule, or confirm control, and THE Lazarus_App SHALL request no Reminders or Calendar permission"). Visual results with an action now open the Confirmation_Card (Requirement 13). Spec #1 Requirements 7.11 and 7.12 (the read-only action and clarification text) remain in force.

**Scope note:** `.kiro/steering/product.md` defers voice until the screenshot flow works on the device, and `docs/KIRO_LOG.md` records no on-device run as of HEAD `5fc4d7d`. The user requested this spec now.

Out of scope: the Share Extension, wake words or hands-free listening, persisting conversation History to disk, editing reminders after they are saved, reading Voice failure messages aloud, and any change to `docs/api-contract.md`.

## Glossary

Terms reused from spec #1 keep their spec #1 definitions: **Lazarus_App**, **LazarusKit**, **Kit_Package**, **API_Client**, **Mock_API**, **Fixture_Scenario**, **Fixture_Mode**, **Live_Mode**, **Backend_URL**, **Token_Store**, **Judge_Invite_Code**, **Response_Validator**, **Action_Parser**, **Explain_Response**, **Result_Card**, **Retry_State**, **Settings_Screen**, **Speech_Reader**, **Property_Test_Suite**, **Privacy_Copy**, **Word_Count**, **URL_Text**, **Markdown_Marker**, **Emoji_Character**, **Build_Check**, **API_Scan**, **Kiro_Log**, **Repository**, **Developer**. For the Voice and Write tabs, the Retry control of the Retry_State resends the same Ask_Request or Write_Request instead of an Upload_JPEG.

New terms:

- **Tab_Bar_Controller**: The `UITabBarController` that is the window root view controller after onboarding. It holds four tabs in this order: Visual, Voice, Write, Settings.
- **Visual_Screen**: The spec #1 home screen (Choose from Library, Take Photo) and its Preview_Screen and Result_Card flow, shown in the Visual tab.
- **Voice_Screen**: The screen in the Voice tab with the Talk control, the typed question field, the transcript, and the reply.
- **Write_Screen**: The screen in the Write tab with the text input, the Write_Operation choice, the Tone and Target_Language choices, the Send control, and the Write_Result_Card.
- **Onboarding_Screen**: The single first-launch page that describes each tab, shows the Privacy_Copy, and has a "Get Started" control.
- **Onboarding_Flag**: The persisted value, stored in `UserDefaults`, that records that the user tapped "Get Started".
- **Speech_Listener**: The Lazarus_App component that records the microphone with `AVAudioEngine` and converts speech to text with `SFSpeechRecognizer` for locale `en-US`.
- **Listening_Session**: One period of recording and recognition. A Listening_Session starts when the user taps Talk and ends on Done, on the 60-second limit, on an error, or when the user leaves the Voice tab.
- **Transcript**: The text that Speech_Listener produced in a Listening_Session: the final recognition result, or the latest partial result when no final result is available.
- **UTF16_Length**: The number of UTF-16 code units in a string. The backend measures `text` limits this way.
- **Clipped_Text**: A string trimmed of leading and trailing whitespace and then shortened, at a `Character` boundary, to the longest prefix whose UTF16_Length is at most a stated limit.
- **History_Item**: An object `{ "role": "user" | "assistant", "text": string }` with a `text` UTF16_Length of at most 1,000 (§6.2).
- **History**: The in-memory list of at most 6 History_Item values for the Voice_Screen, oldest first. Six items means six messages, not six exchanges.
- **Ask_Request**: The §6.2 request body with exactly the keys `text`, `locale`, `history`, `clientNow`, and `timeZone`.
- **Ask_Response**: A validated §6.2 response with the keys `requestId`, `source`, `sentences`, `action`, and `needsClarification`.
- **Ask_Validator**: The LazarusKit component that turns raw `/v1/ask` response bytes into either an Ask_Response or the Ask_Unknown_Result. Ask_Validator uses the spec #1 Action_Parser for `action` and `needsClarification`.
- **Ask_Unknown_Result**: The Ask_Response equal to the §8 `/v1/ask` fallback: `sentences` `["Sorry, I could not answer that. Please try asking again."]`, `action` `null`, `needsClarification` `null`. The `requestId` is the raw response's `requestId` when that value is a non-empty string, otherwise a client-generated identifier. The `source` is `"fixture"` in Fixture_Mode and `"live"` in Live_Mode.
- **Write_Operation**: One of the four `/v1/write` `op` values, shown as "Rewrite" (`"rewrite"`), "Summarize" (`"summarize"`), "Translate" (`"translate"`), and "Change Tone" (`"tone"`).
- **Tone**: One of `"polite"`, `"formal"`, `"friendly"`, `"concise"`, shown as "Polite", "Formal", "Friendly", "Concise".
- **Target_Language**: One of the translation targets, shown by English name with its BCP 47 tag: English (`en-US`), Spanish (`es`), Chinese, Simplified (`zh-Hans`), Tagalog (`tl`), Vietnamese (`vi`), Korean (`ko`), French (`fr`).
- **Write_Request**: The §6.4 request body with exactly the keys `text`, `op`, `tone`, `target`, and `locale`.
- **Write_Response**: A validated §6.4 response with the keys `requestId`, `source`, and `result`.
- **Write_Validator**: The LazarusKit component that turns raw `/v1/write` response bytes into either a Write_Response or the Write_Unknown_Result.
- **Write_Unknown_Result**: The client-side result shown when `/v1/write` response bytes fail Write_Validator. It displays the fixed text "Sorry, I could not write that. Please try again." with a Retry control and no Copy control. The `/v1/write` endpoint has no server fallback text (§8).
- **Write_Result_Card**: The part of the Write_Screen that shows one Write_Response or the Write_Unknown_Result.
- **Action_Source**: The validated response that carries the action shown on a Confirmation_Card: an Ask_Response or an Explain_Response.
- **Confirmation_Card**: The modal screen that shows every §5.1 action field, lets the user edit the fields and resolve `needsClarification`, and saves with EventKit.
- **Action_Draft**: The editable copy of an `action` on the Confirmation_Card, with the fields `type`, `title`, `start`, `recurrence`, `times`, and `days`.
- **Display_Time**: The en-US 12-hour form of an `HH:mm` value, for example "8:00 AM" for `08:00` and "8:00 PM" for `20:00`.
- **Save_Item**: One EventKit item that the Lazarus_App writes for an Action_Draft: one `EKReminder` for `type` `"reminder"` or one `EKEvent` for `type` `"event"`.
- **Save_Plan**: The list of Save_Item values that a complete Action_Draft produces, as defined in Requirement 16.
- **EventKit_Saver**: The Lazarus_App component that requests Reminders or Calendars access and writes Save_Item values with `EKEventStore`.
- **Fixture_Preset**: A control shown in Fixture_Mode that fills an input with fixed synthetic text without sending a request.
- **Ask_Fixture**: A synthetic `/v1/ask` response produced by Mock_API.
- **Write_Fixture**: A synthetic `/v1/write` response produced by Mock_API.
- **Speakable_Text_Rules**: The spec #1 text rules for spoken text: no URL_Text, no Markdown_Marker, no Emoji_Character, and no whole word "safe" (case-insensitive).

## Requirements

### Requirement 1: Tab bar app structure

**User Story:** As Grandpa Joe, I want the app's tools in labeled tabs, so that I can find photo checks, voice questions, writing help, and settings with one tap.

#### Acceptance Criteria

1. WHEN Lazarus_App finishes launching and the Onboarding_Flag is stored, THE Lazarus_App SHALL set the Tab_Bar_Controller as the window root view controller.
2. THE Tab_Bar_Controller SHALL show four tab items in this order, titled "Visual", "Voice", "Write", and "Settings", each with a text title and with zero SF Symbols images.
3. THE Visual tab SHALL show the Visual_Screen inside its own navigation controller, with every spec #1 Requirement 3 to 11 behavior unchanged except the Requirement 7.13 behavior that this spec supersedes.
4. THE Settings tab SHALL show the Settings_Screen with every spec #1 Requirement 12 control, and THE Visual_Screen SHALL show no navigation bar Settings control.
5. WHILE Fixture_Mode is active, THE Visual_Screen, the Voice_Screen, and the Write_Screen SHALL each display the label "Test data mode", and each screen SHALL show or hide the label to match the current mode every time the screen appears.
6. WHEN the user selects a different tab, THE Speech_Reader SHALL stop speaking and THE Speech_Listener SHALL end any Listening_Session without sending a request.
7. WHEN the user returns to the Voice tab or the Write tab, THE Lazarus_App SHALL show the input text and the last displayed result that the tab showed before the user left.

### Requirement 2: First-launch onboarding

**User Story:** As Grandpa Joe, I want one short page that explains the app before I start, so that I know what each tab does and what is sent.

#### Acceptance Criteria

1. WHEN Lazarus_App finishes launching and no Onboarding_Flag is stored, THE Lazarus_App SHALL show the Onboarding_Screen as the window root view controller.
2. THE Onboarding_Screen SHALL display one sentence for each of the Visual, Voice, Write, and Settings tabs, each sentence naming the tab and what the tab does.
3. THE Onboarding_Screen SHALL display the Privacy_Copy exactly as defined.
4. THE Onboarding_Screen SHALL display a "Get Started" control.
5. WHEN the user taps "Get Started", THE Lazarus_App SHALL store the Onboarding_Flag and show the Tab_Bar_Controller with the Visual tab selected.
6. THE Onboarding_Screen SHALL request zero permissions and SHALL access zero photos, microphone audio, reminders, or calendars.

### Requirement 3: Permissions on first use and Info.plist

**User Story:** As Grandpa Joe, I want the app to ask for each permission only when I use the feature that needs it, so that I understand why it asks.

#### Acceptance Criteria

1. THE Lazarus_App Info.plist SHALL contain `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`, `NSRemindersUsageDescription`, and `NSCalendarsUsageDescription` strings, in addition to the existing `NSCameraUsageDescription`.
2. THE Lazarus_App Info.plist SHALL also contain `NSRemindersFullAccessUsageDescription` and `NSCalendarsFullAccessUsageDescription` strings, so that a build from `iPhoneOS17.5.sdk` can request access on iOS 17 or later.
3. THE Lazarus_App Info.plist usage strings SHALL each name the tap that triggers the access ("Talk" for microphone and speech recognition, "Save" for Reminders and Calendars) and SHALL exclude the words "Apple" and "Siri".
4. THE `NSSpeechRecognitionUsageDescription` string SHALL state that the device's speech recognition service may send audio over the network to turn speech into text.
5. WHEN the user taps Talk and the speech recognition or microphone authorization status is not determined, THE Speech_Listener SHALL request speech recognition authorization and microphone permission before recording.
6. WHEN the user taps Save on a Confirmation_Card and the authorization status for the Action_Draft `type` is not determined, THE EventKit_Saver SHALL request Reminders access for `"reminder"` or Calendars access for `"event"` before writing.
7. THE Lazarus_App SHALL request microphone, speech recognition, Reminders, and Calendars permission only from the triggers in criteria 5 and 6.

### Requirement 4: Voice listening

**User Story:** As Grandpa Joe, I want to tap one big button and speak, so that I can ask without typing.

#### Acceptance Criteria

1. THE Voice_Screen SHALL display a "Talk" control, a text field labeled "Or type your question", an "Ask" control, and the Privacy_Copy.
2. WHEN the user taps Talk with speech recognition and microphone permission granted and the `en-US` recognizer available, THE Speech_Listener SHALL start a Listening_Session.
3. THE Speech_Listener SHALL start recording only after the user taps Talk.
4. WHILE a Listening_Session is active, THE Voice_Screen SHALL show the Talk control as "Done" and display "Listening…" and the latest partial Transcript.
5. WHEN the user taps Done, THE Speech_Listener SHALL stop recording and deliver the final Transcript, or the latest partial Transcript when no final result arrives within 3 seconds.
6. WHEN the Speech_Listener delivers a non-empty Transcript after the user taps Done, THE Lazarus_App SHALL send an Ask_Request with that Transcript.
7. WHEN a Listening_Session reaches 60 seconds, THE Speech_Listener SHALL stop recording, place the Transcript in the "Or type your question" field, and THE Voice_Screen SHALL display "Listening stopped after 60 seconds. Tap Ask to send." without sending a request.
8. IF the Transcript is empty after trimming whitespace when a Listening_Session ends, THEN THE Voice_Screen SHALL display "I did not catch that. Tap Talk to try again." and send no request.
9. WHEN the user taps Talk while the Speech_Reader is speaking, THE Speech_Reader SHALL stop speaking before the Speech_Listener starts recording.
10. WHEN a Listening_Session ends, THE Speech_Listener SHALL stop audio input within 1 second, and THE Speech_Reader SHALL play the next reply through the built-in speaker when no headphones or other audio route are connected.
11. THE Lazarus_App SHALL keep audio and Transcript text in memory only, sending audio only to the system speech recognizer and Transcript text only in an Ask_Request, with zero audio or Transcript text written to disk or to logs.

### Requirement 5: Voice fallback to typed text and dictation

**User Story:** As Grandpa Joe, I want to type or use the keyboard microphone when voice input does not work, so that I can still ask my question.

#### Acceptance Criteria

1. IF speech recognition or microphone permission is denied or restricted when the user taps Talk, THEN THE Voice_Screen SHALL display "Voice input is off. Turn on Microphone and Speech Recognition for Lazarus in Settings, or type your question." and record nothing.
2. IF the `en-US` speech recognizer is unavailable when the user taps Talk, THEN THE Voice_Screen SHALL display "Voice input is not available right now. Type your question, or use the microphone key on the keyboard." and record nothing.
3. IF recognition fails, the audio input fails to start, or an audio interruption occurs during a Listening_Session, THEN THE Speech_Listener SHALL end the Listening_Session, place the latest partial Transcript in the "Or type your question" field, and THE Voice_Screen SHALL display "Voice input stopped. Check the text and tap Ask, or tap Talk to try again."
4. THE "Or type your question" field SHALL accept typed text and keyboard dictation.
5. WHEN the user taps Ask with text that is non-empty after trimming whitespace, THE Lazarus_App SHALL send an Ask_Request with that text.
6. IF the user taps Ask with text that is empty after trimming whitespace, THEN THE Voice_Screen SHALL display "Type or say a question first." and send no request.

### Requirement 6: Ask request and History

**User Story:** As a developer, I want the ask request to match the locked contract, so that the iOS app, `/demo`, and the backend behave the same.

#### Acceptance Criteria

1. WHEN an Ask_Request is sent in Live_Mode, THE API_Client SHALL send `POST <Backend_URL>/v1/ask` with `Content-Type: application/json`, the `Authorization: Bearer <token>` header from Token_Store, and an Ask_Request JSON body.
2. THE API_Client SHALL set the Ask_Request `text` to the Clipped_Text of the Transcript or typed text with a limit of 1,000.
3. THE API_Client SHALL set `locale` to `"en-US"`, `clientNow` to the current device time in ISO 8601 with a numeric UTC offset, and `timeZone` to the device IANA time zone name.
4. THE API_Client SHALL set `history` to the History items oldest first, with at most 6 items, and to `[]` when History is empty.
5. THE API_Client SHALL apply the 35-second timeout to every `/v1/ask` request and deliver every completion result on the main queue, as in spec #1 Requirements 5.5 and 5.6.
6. WHEN the Voice_Screen displays an Ask_Response other than the Ask_Unknown_Result, THE Lazarus_App SHALL append a `"user"` History_Item with the sent `text` and an `"assistant"` History_Item with the `sentences` joined by single spaces as a Clipped_Text with a limit of 1,000, then remove the oldest items until History holds at most 6 items.
7. IF an Ask_Request fails or produces the Ask_Unknown_Result, THEN THE Lazarus_App SHALL leave History unchanged.
8. THE Lazarus_App SHALL keep History in memory only, so that History is empty after every app launch.
9. WHILE an Ask_Request is in progress, THE Voice_Screen SHALL display "Checking…" and disable the Talk and Ask controls.

### Requirement 7: Ask response validation

**User Story:** As Grandpa Joe, I want a broken answer to say so, so that I am never misled by a guess.

#### Acceptance Criteria

1. WHEN Ask_Validator receives response bytes, THE Ask_Validator SHALL return either a validated Ask_Response or the Ask_Unknown_Result, without a runtime trap for any input.
2. IF the response bytes are not a JSON object or any of the five documented Ask_Response keys is missing, THEN THE Ask_Validator SHALL return the Ask_Unknown_Result.
3. THE Ask_Validator SHALL ignore keys that the contract does not document.
4. IF `requestId` is not a non-empty string or `source` is not `"live"` or `"fixture"`, THEN THE Ask_Validator SHALL return the Ask_Unknown_Result.
5. IF `sentences` is not an array of 1 to 3 non-empty strings with a Word_Count of at most 25 each, THEN THE Ask_Validator SHALL return the Ask_Unknown_Result.
6. IF any `sentences` item breaks the Speakable_Text_Rules, THEN THE Ask_Validator SHALL return the Ask_Unknown_Result.
7. IF the Action_Parser rejects `action` or `needsClarification`, THEN THE Ask_Validator SHALL return the Ask_Unknown_Result.
8. IF `needsClarification` is non-null and the action is absent, THEN THE Ask_Validator SHALL return the Ask_Unknown_Result.
9. THE Ask_Validator SHALL accept the §12 voice reminder example response and every valid Ask_Fixture as validated Ask_Response values with all field values unchanged.

### Requirement 8: Voice reply and automatic read aloud

**User Story:** As Grandpa Joe, I want to hear the answer right away and stop it when I want, so that I do not have to read small text.

#### Acceptance Criteria

1. WHEN the Voice_Screen receives an Ask_Response, including the Ask_Unknown_Result, THE Voice_Screen SHALL display "You said: <text>" with the sent `text`, followed by each `sentences` item in order.
2. WHEN the Voice_Screen displays an Ask_Response, THE Speech_Reader SHALL speak each `sentences` item in order with an `en-US` voice, once, without a further tap.
3. WHILE the Speech_Reader is speaking a Voice reply, THE Voice_Screen SHALL display a "Stop Reading" control, and WHEN the user taps "Stop Reading", THE Speech_Reader SHALL stop speaking immediately.
4. WHILE a Voice reply is displayed and the Speech_Reader is not speaking, THE Voice_Screen SHALL display a "Read Aloud" control that speaks the `sentences` again when tapped.
5. WHEN the displayed Ask_Response has `source` `"fixture"`, THE Voice_Screen SHALL display a visible "Test data" label.
6. WHEN the displayed Ask_Response has a present action, THE Voice_Screen SHALL display the action text in the spec #1 Requirement 7.11 format and a "Review Reminder" control for `type` `"reminder"` or a "Review Event" control for `type` `"event"`.
7. WHEN the displayed Ask_Response has a non-null `needsClarification`, THE Voice_Screen SHALL display the option labels in the spec #1 Requirement 7.12 format, for example "Time not clear: 8:00 AM or 8:00 PM".
8. WHEN the user taps "Review Reminder" or "Review Event", THE Lazarus_App SHALL present the Confirmation_Card with that Ask_Response as the Action_Source.

### Requirement 9: Request failures for Voice and Write

**User Story:** As Maya, I want a clear message and a Retry button when a request fails, so that I can try again without retyping or speaking again.

#### Acceptance Criteria

1. IF an Ask_Request or a Write_Request fails, THEN THE Lazarus_App SHALL map the outcome with the spec #1 Requirement 10 status rules and display the spec #1 Requirement 10 fixed message for that outcome, with the Retry_State for network errors, timeouts, and status 500, 502, 503, and 504.
2. IF a `/v1/ask` or `/v1/write` response has status 413, THEN THE Lazarus_App SHALL display "Something went wrong. Please try again later." with no "Choose Again" control.
3. WHEN the user taps Retry in a Voice_Screen Retry_State, THE Lazarus_App SHALL resend the same `text` and `history` with a fresh `clientNow`, without starting a Listening_Session.
4. WHEN the user taps Retry in a Write_Screen Retry_State or on the Write_Unknown_Result, THE Lazarus_App SHALL resend the same Write_Request.
5. IF the response is `429` with `error.code` `"rate-limited"`, THEN THE Lazarus_App SHALL keep the Retry control disabled for the `Retry-After` seconds, as in spec #1 Requirement 10.4.
6. WHEN the Lazarus_App displays a request failure, THE Voice_Screen or Write_Screen SHALL keep the user's input text in its input field.

### Requirement 10: Write input and operations

**User Story:** As Maya, I want to paste my text and choose what to do with it, so that I can fix a blunt email in a few taps.

#### Acceptance Criteria

1. THE Write_Screen SHALL display a multi-line text input labeled "Paste or type your text", a Write_Operation choice with "Rewrite" selected by default, a "Send" control, and the Privacy_Copy.
2. WHILE the selected Write_Operation is "Rewrite" or "Change Tone", THE Write_Screen SHALL display a Tone choice with "Polite" selected by default.
3. WHILE the selected Write_Operation is "Translate", THE Write_Screen SHALL display a Target_Language choice with English (`en-US`) selected by default.
4. THE Write_Screen SHALL show the selected Write_Operation, Tone, and Target_Language with a text label or check mark, so that each selection is identifiable without color.
5. IF the user taps Send with text that is empty after trimming whitespace, THEN THE Write_Screen SHALL display "Paste or type some text first." and send no request.
6. IF the user taps Send with trimmed text whose UTF16_Length exceeds 4,000, THEN THE Write_Screen SHALL display "This text is too long. Please shorten it to 4,000 characters or fewer." and send no request.
7. THE Lazarus_App SHALL send a Write_Request only after the user taps Send.
8. WHILE a Write_Request is in progress, THE Write_Screen SHALL display "Writing…" and disable the Send control.

### Requirement 11: Write request and response validation

**User Story:** As a developer, I want the write request and response checked against the locked contract, so that a broken result is never shown as real.

#### Acceptance Criteria

1. WHEN a Write_Request is sent in Live_Mode, THE API_Client SHALL send `POST <Backend_URL>/v1/write` with `Content-Type: application/json`, the `Authorization: Bearer <token>` header from Token_Store, and a Write_Request JSON body with the 35-second timeout.
2. THE API_Client SHALL set `text` to the input trimmed of leading and trailing whitespace, `op` to the selected Write_Operation value, and `locale` to `"en-US"`.
3. THE API_Client SHALL set `tone` to the selected Tone for `"rewrite"` and `"tone"`, and to `null` for `"summarize"` and `"translate"`.
4. THE API_Client SHALL set `target` to the selected Target_Language tag for `"translate"`, and to `null` for every other Write_Operation.
5. THE API_Client SHALL send the Write_Request body without `clientNow` and `timeZone` keys.
6. WHEN Write_Validator receives response bytes, THE Write_Validator SHALL return either a validated Write_Response or the Write_Unknown_Result, without a runtime trap for any input.
7. IF the response bytes are not a JSON object, any of `requestId`, `source`, or `result` is missing, `requestId` is not a non-empty string, or `source` is not `"live"` or `"fixture"`, THEN THE Write_Validator SHALL return the Write_Unknown_Result.
8. IF `result` is not a string, is empty after trimming whitespace, or has a UTF16_Length greater than 6,000, THEN THE Write_Validator SHALL return the Write_Unknown_Result.
9. THE Write_Validator SHALL keep `result` unchanged, including any URL_Text or Markdown_Marker characters, because the user's own text may contain links or list lines.
10. THE Write_Validator SHALL accept the §12 blunt email example response and every valid Write_Fixture as validated Write_Response values with all field values unchanged.

### Requirement 12: Write result card

**User Story:** As Maya, I want to copy the result with one tap and hear it only if I ask, so that I can paste it back into my mail app.

#### Acceptance Criteria

1. WHEN Write_Validator returns a Write_Response, THE Write_Result_Card SHALL display the `result` text with each `\n\n`-separated paragraph shown as a separate paragraph, a "Copy" control, and a "Read Aloud" control.
2. WHEN the user taps "Copy", THE Lazarus_App SHALL set `UIPasteboard.general.string` to the exact `result` text and display "Copied".
3. WHEN the displayed Write_Response has `source` `"fixture"`, THE Write_Result_Card SHALL display a visible "Test data" label.
4. THE Speech_Reader SHALL start speaking a Write_Response only after the user taps "Read Aloud".
5. WHILE the Speech_Reader is speaking a Write_Response, THE Write_Result_Card SHALL show the control as "Stop Reading", and WHEN the user taps "Stop Reading", THE Speech_Reader SHALL stop speaking immediately.
6. WHERE the Write_Response came from the "Translate" Write_Operation with a Target_Language other than English, THE Speech_Reader SHALL use a voice for that Target_Language when the device has one, and an `en-US` voice otherwise.
7. WHEN Write_Validator returns the Write_Unknown_Result, THE Write_Result_Card SHALL display "Sorry, I could not write that. Please try again." and a Retry control, with no Copy control.

### Requirement 13: Confirmation card entry points

**User Story:** As Grandpa Joe, I want every suggested reminder to open a card I can check, so that nothing is scheduled without my confirmation.

#### Acceptance Criteria

1. THE Lazarus_App SHALL write EventKit items only from the Confirmation_Card after the user taps Save, replacing spec #1 Requirement 7.13.
2. WHEN a validated Explain_Response with a present action is displayed, THE Result_Card SHALL display the spec #1 Requirement 7.11 action text and a "Review Reminder" control for `type` `"reminder"` or a "Review Event" control for `type` `"event"`.
3. WHEN the user taps "Review Reminder" or "Review Event" on the Result_Card, THE Lazarus_App SHALL present the Confirmation_Card with that Explain_Response as the Action_Source.
4. WHEN the Confirmation_Card opens, THE Confirmation_Card SHALL fill the Action_Draft with the Action_Source `action` field values unchanged.
5. THE Confirmation_Card SHALL display a "Cancel" control, and WHEN the user taps "Cancel" before any Save_Item is written, THE Lazarus_App SHALL dismiss the Confirmation_Card with zero EventKit items written.
6. WHILE at least one Save_Item has been written, THE Confirmation_Card SHALL display a "Done" control in place of "Cancel" that dismisses the Confirmation_Card when tapped.

### Requirement 14: Confirmation card fields and clarification

**User Story:** As Grandpa Joe, I want to pick 8 AM or 8 PM myself and fill in anything missing, so that the app never guesses my reminder.

#### Acceptance Criteria

1. THE Confirmation_Card SHALL display the heading "Reminder" for `type` `"reminder"` or "Event" for `type` `"event"`, and the fields Title, Starts, Repeat, Times, and Days, with "Not set" for each Action_Draft field that is `null`.
2. THE Confirmation_Card SHALL let the user edit the title, and IF the trimmed title is empty or longer than 60 characters, THEN THE Confirmation_Card SHALL display "Enter a title of 1 to 60 characters."
3. WHEN the Action_Source has a non-null `needsClarification`, THE Confirmation_Card SHALL display "Choose a time:" and one control per option, labeled with the option `label`, with no option selected.
4. WHEN the user taps a clarification option, THE Confirmation_Card SHALL set the Action_Draft `start` to that option's `start` and mark that option as selected with a check mark or text.
5. WHEN the user taps a clarification option while the Action_Draft `recurrence` is `"daily"` or `"weekly"`, THE Confirmation_Card SHALL set the Action_Draft `times` to the single `HH:mm` value of that option's `start` in the device time zone (§5.2).
6. WHEN the user taps the Starts field, THE Confirmation_Card SHALL show a date and time picker, and THE Confirmation_Card SHALL set `start` only from a picker value the user confirms or from a clarification option the user taps.
7. THE Confirmation_Card SHALL display a Repeat choice of "One time" (`"none"`), "Daily" (`"daily"`), and "Weekly" (`"weekly"`), with no choice selected while the Action_Draft `recurrence` is `null`.
8. WHILE the Action_Draft `recurrence` is `"weekly"`, THE Confirmation_Card SHALL display seven weekday controls, Mon to Sun, each showing its selected state with a check mark or text, with no weekday selected while the Action_Draft `days` is `null`.
9. THE Confirmation_Card SHALL enable Save only while the Action_Draft has a valid title, a non-null `start`, a non-null `recurrence`, no unresolved `needsClarification` (a clarification counts as resolved once the user taps an option or confirms a Starts picker value), at least one time when `recurrence` is `"daily"` or `"weekly"`, and at least one weekday when `recurrence` is `"weekly"`.
10. WHILE Save is disabled, THE Confirmation_Card SHALL display "To save, fill in: " followed by the names of the missing fields, listing an unresolved clarification as "Starts", for example "To save, fill in: Starts, Times".

### Requirement 15: Several times per day

**User Story:** As Grandpa Joe, I want to add both 8 AM and 8 PM for a twice-daily pill, so that one card sets up all my reminders.

#### Acceptance Criteria

1. WHILE the Action_Draft `recurrence` is `"daily"` or `"weekly"`, THE Confirmation_Card SHALL display each Action_Draft `times` value as a Display_Time with a "Remove" control, and an "Add Time" control.
2. WHEN the user taps "Add Time" and confirms a time in the time picker, THE Confirmation_Card SHALL add the confirmed time to the Action_Draft `times` as `HH:mm`.
3. WHEN the user taps a listed time and confirms a new time in the time picker, THE Confirmation_Card SHALL replace that time in the Action_Draft `times`.
4. WHEN the user taps "Remove" for a listed time, THE Confirmation_Card SHALL remove that time from the Action_Draft `times`.
5. IF the user adds or edits a time that is already in the Action_Draft `times`, THEN THE Confirmation_Card SHALL keep one copy and display "That time is already on the list."
6. THE Confirmation_Card SHALL list the Action_Draft `times` in ascending order.
7. WHILE the Action_Draft `recurrence` is `"none"`, THE Confirmation_Card SHALL hide the Times and Days fields.

### Requirement 16: Saving with EventKit

**User Story:** As Grandpa Joe, I want "Saved" to mean my reminders are really saved, so that I can rely on them.

#### Acceptance Criteria

1. WHEN the Action_Draft `recurrence` is `"none"`, THE Save_Plan SHALL contain one Save_Item at `start`.
2. WHEN the Action_Draft `recurrence` is `"daily"` or `"weekly"`, THE Save_Plan SHALL contain one Save_Item per `times` value, each first occurring at the earliest date-time at or after `start` that has that time of day and, for `"weekly"`, falls on a selected weekday.
3. THE EventKit_Saver SHALL write each `"reminder"` Save_Item as an `EKReminder` in the default reminders list, with the Action_Draft title, due date components for the first occurrence, and an alarm at the due date.
4. THE EventKit_Saver SHALL write each `"event"` Save_Item as an `EKEvent` in the default calendar, with the Action_Draft title, a start at the first occurrence, an end 60 minutes after the start, and an alarm at the start.
5. WHEN the Action_Draft `recurrence` is `"daily"` or `"weekly"`, THE EventKit_Saver SHALL attach to each Save_Item a recurrence rule with no end date: daily, or weekly on the selected weekdays.
6. IF the Action_Draft `recurrence` is `"none"` and `start` is earlier than the current time when the user taps Save, THEN THE Confirmation_Card SHALL display "Choose a start time in the future." and write zero Save_Items.
7. WHILE the EventKit_Saver is writing, THE Confirmation_Card SHALL display "Saving…" and disable the Save control.
8. WHEN EventKit reports success for every Save_Item in the Save_Plan, THE Confirmation_Card SHALL display "Saved" and disable Save and every field.
9. THE Confirmation_Card SHALL display "Saved" only after EventKit reports success for every Save_Item in the Save_Plan.
10. IF Reminders access is denied or restricted for a `"reminder"` Action_Draft, THEN THE Confirmation_Card SHALL display "Not saved. Allow Reminders for Lazarus in Settings, then tap Retry." and a Retry control.
11. IF Calendars access is denied or restricted for an `"event"` Action_Draft, THEN THE Confirmation_Card SHALL display "Not saved. Allow Calendars for Lazarus in Settings, then tap Retry." and a Retry control.
12. IF no default reminders list or default calendar exists, or EventKit reports failure for every Save_Item, THEN THE Confirmation_Card SHALL display "Not saved. Tap Retry to try again." and a Retry control.
13. IF EventKit reports success for some Save_Items and failure for others, THEN THE Confirmation_Card SHALL display "Not saved for " followed by the Display_Time of each failed Save_Item joined with " and ", then ". Tap Retry to save these.", for example "Not saved for 8:00 PM. Tap Retry to save these.", and a Retry control.
14. WHEN the user taps Retry on the Confirmation_Card, THE EventKit_Saver SHALL check the authorization status again and write only the Save_Items that have not been written successfully.

### Requirement 17: Synthetic fixtures for Voice and Write

**User Story:** As a developer and demo presenter, I want fixed synthetic Voice and Write results, so that I can show the ambiguous reminder and Maya's email on the device without a backend.

#### Acceptance Criteria

1. WHILE Fixture_Mode is active, THE Lazarus_App SHALL send every Ask_Request and Write_Request to Mock_API and make zero network requests for Voice and Write.
2. WHILE Fixture_Mode is active, THE Voice_Screen SHALL display a Fixture_Preset "Try: Remind me every day at 8" that, when tapped, places "Remind me every day at 8" in the "Or type your question" field without sending a request.
3. WHILE Fixture_Mode is active, THE Write_Screen SHALL display a Fixture_Preset "Try: Maya's email" that, when tapped, places "I need an extension. The deadline is unfair. Reply today." in the text input and selects "Rewrite" and "Polite" without sending a request.
4. WHEN Mock_API receives an Ask_Request whose `text` contains "remind" (case-insensitive) and the standalone number "8", THE Mock_API SHALL return the §12 voice reminder Ask_Fixture with `title` "Take my pills" when `text` contains "pill" (case-insensitive) and "Daily reminder" otherwise.
5. THE Mock_API SHALL set the reminder Ask_Fixture option `start` values to the next 08:00 and the next 20:00 after the current time in the device time zone, each as ISO 8601 with the device's numeric UTC offset, with the labels "8:00 AM" and "8:00 PM".
6. WHEN Mock_API receives any other Ask_Request, THE Mock_API SHALL return an Ask_Fixture with `sentences` `["This is a test answer from Lazarus.", "Switch to Live Backend in Settings to get real answers."]`, `action` `null`, and `needsClarification` `null`.
7. WHEN Mock_API receives a Write_Request with `op` `"rewrite"` or `"tone"` whose `text` contains "extension" (case-insensitive), THE Mock_API SHALL return a Write_Fixture with the §12 blunt email example `result`.
8. WHEN Mock_API receives any other Write_Request, THE Mock_API SHALL return a Write_Fixture whose `result` is "This is a test result from Lazarus.\n\nSwitch to Live Backend in Settings to get a real result."
9. WHILE Fixture_Mode is active and the selected Fixture_Scenario is "Malformed response", THE Mock_API SHALL return Ask and Write response bytes that fail Ask_Validator and Write_Validator.
10. WHILE Fixture_Mode is active and the selected Fixture_Scenario is "Network error", THE Mock_API SHALL return a network failure for Ask_Request and Write_Request, so that the Voice_Screen and Write_Screen show the Retry_State.
11. THE Mock_API SHALL set `source` to `"fixture"` in every Ask_Fixture and Write_Fixture and pass every fixture response through the same Ask_Validator or Write_Validator used in Live_Mode.
12. THE Lazarus_App SHALL keep the existing `FixtureScenario` raw values unchanged, so that a Fixture_Scenario selection saved by the spec #1 build still loads.
13. THE Ask_Fixture and Write_Fixture values SHALL contain only synthetic names, numbers, and text.

### Requirement 18: Accessibility, language, naming, and iOS 12

**User Story:** As Grandpa Joe, I want large readable English text on every new screen, so that I can use the new tabs with my usual text size.

#### Acceptance Criteria

1. THE Onboarding_Screen, Voice_Screen, Write_Screen, Write_Result_Card, and Confirmation_Card SHALL render every text element with a Dynamic Type text style that updates when the system content size category changes.
2. WHILE the largest accessibility text size is active, THE Onboarding_Screen, Voice_Screen, Write_Screen, Write_Result_Card, and Confirmation_Card SHALL wrap every text element and keep every control reachable by scrolling, with zero truncated labels.
3. THE Tab_Bar_Controller SHALL use the system tab bar item titles, which iOS 12 shows enlarged on long press at accessibility text sizes.
4. THE Lazarus_App SHALL present every new fixed user-visible string in English (en-US) and define every new fixed string in LazarusKit `Copy`.
5. THE Lazarus_App SHALL exclude the words "Apple", "Siri", and the whole word "safe", and any Apple or Siri logo, from every new user-visible string and Info.plist usage string that the Lazarus_App defines.
6. THE Lazarus_App and LazarusKit Swift sources SHALL produce zero API_Scan violations and SHALL use only UIKit, Foundation, AVFoundation, Speech, and EventKit APIs available in iOS 12.0, except the iOS 17 EventKit full-access request methods called only inside an `#available(iOS 17.0, *)` check (Requirement 3.2), with closures and GCD for asynchronous work and zero third-party packages.
7. THE LazarusKit SHALL remain a static library, with Ask_Validator, Write_Validator, History, Mock_API fixtures, the Ask and Write request routing services, and Save_Plan computation in Foundation-only LazarusKit sources compiled by Kit_Package, and Speech_Listener and EventKit_Saver excluded from Kit_Package.

### Requirement 19: Tests on macOS

**User Story:** As a developer, I want the new contract logic covered by `swift test`, so that no Voice or Write payload can crash the app or produce a guessed result.

#### Acceptance Criteria

1. THE Kit_Package tests SHALL verify with fixed examples the Ask_Request keys and Clipped_Text limits, the History rules of Requirement 6, the Write_Request keys and `tone` and `target` rules of Requirement 11, the Mock_API keyword matching of Requirement 17, the clarification rules of Requirement 14.4 and 14.5, and the Save_Plan rules of Requirement 16.1 and 16.2.
2. THE Kit_Package tests SHALL verify that the §12 voice reminder example, the §12 blunt email example, and every valid Ask_Fixture and Write_Fixture pass Ask_Validator or Write_Validator unchanged.
3. THE Property_Test_Suite SHALL run 1,000 seeded cases each for Ask_Validator and Write_Validator, verifying a return without a runtime trap for every generated input and the exact Ask_Unknown_Result or Write_Unknown_Result for every malformed input, with the spec #1 seed printing and `LAZARUS_PBT_SEED` rules.
4. THE Kit_Package SHALL pass every existing spec #1 test after this spec is implemented.

### Requirement 20: Build verification and logging

**User Story:** As a developer, I want each check recorded separately, so that compile results are never mistaken for device tests.

#### Acceptance Criteria

1. WHEN implementation is complete, THE Developer SHALL run `swift test` in `ios/LazarusKit` and record the pass or fail result with the test count.
2. WHEN implementation is complete, THE Developer SHALL run the API_Scan over all Swift files under `ios/` and record the result.
3. WHEN implementation is complete, THE Developer SHALL run `./scripts/shanghai-sync-check.sh --ios-dir ios --target Lazarus` (Debug) and the Build_Check (Release) and record each result, with exit status 0 and the line `REMOTE_XCODEBUILD_OK (Release)` counted as a Release pass.
4. THE Kiro_Log SHALL contain a dated entry for this spec that records the local `git rev-parse HEAD`, whether `ios/` had uncommitted changes when each build host check ran, each change made, and each check with its outcome as a separate item.
5. THE Kiro_Log entry SHALL state that no signed installation and no on-device run were performed, unless they were performed.
6. THE Repository SHALL contain zero signing keys, provisioning profiles, signed builds, `.ipa` files, or real Judge_Invite_Code values after this spec is implemented.
