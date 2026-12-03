// Every fixed user-visible string that Lazarus defines (Requirements 3, 4, 8, 9, 10, 11, 12, 14).
// English (en-US) only (14.3). No string here may contain the whole word "safe" (8.6) or the words
// "Apple" or "Siri" (14.4). Server-provided result text is not in this file; it is shown as received.
// Spec #2 (voice-assistant) strings are in the sections marked "spec #2" (Requirements 18.4, 18.5).
// Those sections also hold the synthetic Mock_API ask and write text (spec #2 17.6, 17.8), so that
// the word check screens it.
import Foundation

public enum Copy {

    // MARK: - App and privacy

    public static let appName = "Lazarus"

    /// Privacy_Copy (Requirements 3.1, 12.2).
    public static let privacy = "Lazarus only reads or uploads when you tap. Our server never stores your text or photos."

    // MARK: - Home and preview (Requirement 3)

    public static let chooseFromLibrary = "Choose from Library"
    public static let takePhoto = "Take Photo"
    public static let cameraUnavailable = "The camera is not available on this device."
    /// Shown if the photo library source type is unavailable (counterpart of 3.4).
    public static let photoLibraryUnavailable = "The photo library is not available on this device."
    public static let sendForAnalysis = "Send for Analysis"
    public static let chooseAgain = "Choose Again"
    /// Uses U+2026 HORIZONTAL ELLIPSIS (3.9).
    public static let checking = "Checking\u{2026}"
    /// VoiceOver label for the Upload_JPEG on the Preview_Screen (3.6, 14).
    public static let selectedPhoto = "Selected photo"
    public static let ok = "OK"

    // MARK: - Image preparation (Requirement 4)

    public static let photoNotPrepared = "This photo could not be prepared. Please try another one."
    public static let photoNotRead = "This photo could not be read. Please try another one."

    // MARK: - Result card (Requirements 7, 8)

    public static let testDataLabel = "Test data"
    public static let testDataMode = "Test data mode"
    public static let chooseAnotherPhoto = "Choose Another Photo"

    public static let suggestedReminder = "Suggested reminder"
    public static let suggestedEvent = "Suggested event"
    public static let recurrenceDaily = "daily"
    public static let recurrenceWeekly = "weekly"
    public static let recurrenceNone = "one time"
    public static let recurrenceNotPrinted = "repeat not printed"
    public static let timesNotPrinted = "times not printed"
    public static let timesSeparator = " and "
    public static let clarificationPrefix = "Time not clear: "
    public static let clarificationSeparator = " or "

    // MARK: - Risk banner (Requirement 9)

    public static let riskHigh = "High risk"
    public static let riskMedium = "Medium risk"
    public static let riskLow = "Low risk"
    public static let riskUnknown = "Unknown"
    public static let highRiskReportLine = "If this came as a text, forward it to 7726, then report it at ReportFraud.ftc.gov."
    public static let lowRiskNote = "Low risk is not a guarantee."

    // MARK: - Request failures (Requirement 10)

    public static let networkFailure = "Could not reach Lazarus. Check your connection and tap Retry."
    public static let serverTrouble = "Lazarus is having trouble right now. Tap Retry to try again."
    public static let rateLimited = "Too many checks in a short time. Please wait, then tap Retry."
    public static let quotaExceeded = "You have reached today's limit. Please try again tomorrow."
    public static let globalCapReached = "Lazarus is busy today. Please try again tomorrow."
    public static let imageTooLarge = "This image is too large. Please try another one."
    public static let inviteCodeNotValid = "This invite code is not valid. Check it in Settings."
    public static let genericError = "Something went wrong. Please try again later."
    public static let retry = "Retry"

    // MARK: - Read aloud (Requirement 11)

    public static let readAloud = "Read Aloud"
    public static let stopReading = "Stop Reading"

    // MARK: - Settings (Requirements 2, 12)

    public static let settings = "Settings"
    public static let save = "Save"
    public static let clear = "Clear"
    public static let modeLabel = "Mode"
    public static let syntheticFixtureMode = "Synthetic Fixture Mode"
    public static let liveBackend = "Live Backend"
    public static let backendURLLabel = "Backend URL"
    public static let backendURLPlaceholder = "https://api.example.com"
    public static let judgeInviteCodeLabel = "Judge Invite Code"
    public static let fixtureScenarioLabel = "Fixture Scenario"
    public static let checkConnection = "Check Connection"
    public static let enterHTTPSAddress = "Enter an https:// address."
    public static let enterHTTPSAddressFirst = "Enter an https:// address first."
    public static let healthDegraded = "Connected, but the service is degraded. Checks may fail."
    public static let healthUnreachable = "Could not reach this backend. Check the address and try again."
    public static let inviteCodeFormatNotValid = "This invite code format is not valid."
    /// Shown after a valid Backend_URL is saved (12.3).
    public static let backendURLSaved = "Backend URL saved."
    /// Shown while a Judge_Invite_Code is stored. The code itself is never displayed.
    public static let inviteCodeSaved = "An invite code is saved."

    /// "Connected. Service is running (API <apiVersion>)." (12.9)
    public static func healthConnected(apiVersion: String) -> String {
        return "Connected. Service is running (API " + apiVersion + ")."
    }

    // MARK: - Onboarding and tab bar (spec #2 Requirements 1.2, 2.2, 2.4)

    /// One sentence per tab, each naming the tab and what it does (2.2). The Onboarding_Screen
    /// shows them with `privacy` (2.3).
    public static let onboardingVisual = "The Visual tab explains a screenshot or photo and shows a risk level for possible scams."
    public static let onboardingVoice = "The Voice tab answers a question you say or type, reads the answer aloud, and can help you set up reminders."
    public static let onboardingWrite = "The Write tab can rewrite, summarize, translate, or change the tone of text you paste or type."
    public static let onboardingSettings = "The Settings tab lets you switch between test data and Live Backend and enter an invite code."
    public static let getStarted = "Get Started"
    /// Heading of the Onboarding_Screen.
    public static let onboardingTitle = "Welcome to Lazarus"

    /// Tab titles, in tab bar order (1.2). The Settings tab title is `settings`.
    public static let tabVisual = "Visual"
    public static let tabVoice = "Voice"
    public static let tabWrite = "Write"

    // MARK: - Voice tab (spec #2 Requirements 4, 5, 7, 8, 17.2)

    /// The Talk control. It reads `done` while a Listening_Session is active (4.4).
    public static let talk = "Talk"
    /// Ends a Listening_Session (4.4). The Confirmation_Card also shows it in place of `cancel`
    /// once a Save_Item is written (13.6).
    public static let done = "Done"
    /// Label of the typed question field (4.1).
    public static let orTypeYourQuestion = "Or type your question"
    public static let ask = "Ask"
    /// Uses U+2026 HORIZONTAL ELLIPSIS (4.4). While an Ask_Request is in progress the
    /// Voice_Screen shows `checking` (6.9).
    public static let listening = "Listening\u{2026}"
    /// Followed by the sent `text` (8.1).
    public static let youSaidPrefix = "You said: "
    /// Opens the Confirmation_Card for a present action, by `type` (8.6, 13.2).
    public static let reviewReminder = "Review Reminder"
    public static let reviewEvent = "Review Event"
    /// The Fixture_Preset control and the text it places in the question field (17.2).
    public static let voicePresetLabel = "Try: Remind me every day at 8"
    public static let voicePresetText = "Remind me every day at 8"

    /// The 60-second Listening_Session limit was reached (4.7).
    public static let listeningStoppedAtLimit = "Listening stopped after 60 seconds. Tap Ask to send."
    /// The Transcript is empty after trimming (4.8).
    public static let didNotCatchThat = "I did not catch that. Tap Talk to try again."
    /// Speech recognition or microphone permission is denied or restricted (5.1).
    public static let voiceInputOff = "Voice input is off. Turn on Microphone and Speech Recognition for Lazarus in Settings, or type your question."
    /// The en-US recognizer is unavailable (5.2).
    public static let voiceInputNotAvailable = "Voice input is not available right now. Type your question, or use the microphone key on the keyboard."
    /// Recognition or audio input failed, or an audio interruption occurred (5.3).
    public static let voiceInputStopped = "Voice input stopped. Check the text and tap Ask, or tap Talk to try again."
    /// Ask tapped with empty trimmed text (5.6).
    public static let typeOrSayQuestionFirst = "Type or say a question first."

    /// The only sentence of the Ask_Unknown_Result, equal to the `/v1/ask` fallback (§8).
    public static let askUnknownSentence = "Sorry, I could not answer that. Please try asking again."

    // MARK: - Write tab (spec #2 Requirements 10, 12, 17.3)

    /// Label of the multi-line text input (10.1).
    public static let pasteOrTypeYourText = "Paste or type your text"

    /// Write_Operation labels for `op` "rewrite", "summarize", "translate", and "tone".
    public static let rewrite = "Rewrite"
    public static let summarize = "Summarize"
    public static let translate = "Translate"
    public static let changeTone = "Change Tone"

    /// Tone labels for "polite", "formal", "friendly", and "concise".
    public static let tonePolite = "Polite"
    public static let toneFormal = "Formal"
    public static let toneFriendly = "Friendly"
    public static let toneConcise = "Concise"
    /// Group headings above the tone and target-language buttons.
    public static let toneHeading = "Tone"
    public static let targetLanguageHeading = "Translate to"

    /// Target_Language names for the tags en-US, es, zh-Hans, tl, vi, ko, and fr.
    public static let languageEnglish = "English"
    public static let languageSpanish = "Spanish"
    public static let languageChineseSimplified = "Chinese, Simplified"
    public static let languageTagalog = "Tagalog"
    public static let languageVietnamese = "Vietnamese"
    public static let languageKorean = "Korean"
    public static let languageFrench = "French"

    public static let send = "Send"
    /// Uses U+2026 HORIZONTAL ELLIPSIS (10.8).
    public static let writing = "Writing\u{2026}"
    /// The Write_Result_Card Copy control and its confirmation (12.1, 12.2).
    public static let copy = "Copy"
    public static let copied = "Copied"
    /// The Fixture_Preset control and the text it places in the input (17.3).
    public static let writePresetLabel = "Try: Maya's email"
    public static let writePresetText = "I need an extension. The deadline is unfair. Reply today."

    /// Send tapped with empty trimmed text (10.5).
    public static let pasteOrTypeTextFirst = "Paste or type some text first."
    /// Trimmed text longer than 4,000 UTF-16 code units (10.6).
    public static let textTooLong = "This text is too long. Please shorten it to 4,000 characters or fewer."
    /// The Write_Unknown_Result text (12.7). `/v1/write` has no server fallback text (§8).
    public static let writeUnknownMessage = "Sorry, I could not write that. Please try again."

    // MARK: - Confirmation_Card (spec #2 Requirements 13, 14, 15, 16)

    /// Heading for `type` "reminder" or "event" (14.1).
    public static let reminderHeading = "Reminder"
    public static let eventHeading = "Event"

    /// Field names (14.1). The `missingFieldsPrefix` list uses the same names (14.10).
    public static let fieldTitle = "Title"
    public static let fieldStarts = "Starts"
    public static let fieldRepeat = "Repeat"
    public static let fieldTimes = "Times"
    public static let fieldDays = "Days"
    /// Shown for each Action_Draft field that is `null` (14.1).
    public static let notSet = "Not set"
    /// Shown above the clarification option controls (14.3).
    public static let chooseATime = "Choose a time:"

    /// Repeat choices for `recurrence` "none", "daily", and "weekly" (14.7).
    public static let repeatOneTime = "One time"
    public static let repeatDaily = "Daily"
    public static let repeatWeekly = "Weekly"

    /// Weekday controls, Mon to Sun (14.8).
    public static let weekdayMon = "Mon"
    public static let weekdayTue = "Tue"
    public static let weekdayWed = "Wed"
    public static let weekdayThu = "Thu"
    public static let weekdayFri = "Fri"
    public static let weekdaySat = "Sat"
    public static let weekdaySun = "Sun"

    /// Times list controls (15.1). Save uses `save`; Retry uses `retry`.
    public static let addTime = "Add Time"
    public static let remove = "Remove"
    /// Uses U+2026 HORIZONTAL ELLIPSIS (16.7).
    public static let saving = "Saving\u{2026}"
    /// Shown only after EventKit reports success for every Save_Item (16.8, 16.9).
    public static let saved = "Saved"
    public static let cancel = "Cancel"

    /// Followed by the missing field names joined by `missingFieldsSeparator`, with an unresolved
    /// clarification listed as `fieldStarts`, for example "To save, fill in: Starts, Times" (14.10).
    public static let missingFieldsPrefix = "To save, fill in: "
    public static let missingFieldsSeparator = ", "

    /// The trimmed title is empty or longer than 60 characters (14.2).
    public static let enterValidTitle = "Enter a title of 1 to 60 characters."
    /// An added or edited time is already in `times` (15.5).
    public static let timeAlreadyListed = "That time is already on the list."
    /// A one-time `start` is in the past when Save is tapped (16.6).
    public static let chooseFutureStart = "Choose a start time in the future."
    /// Reminders access is denied or restricted (16.10).
    public static let notSavedAllowReminders = "Not saved. Allow Reminders for Lazarus in Settings, then tap Retry."
    /// Calendars access is denied or restricted (16.11).
    public static let notSavedAllowCalendars = "Not saved. Allow Calendars for Lazarus in Settings, then tap Retry."
    /// No default list or calendar, or every Save_Item failed (16.12).
    public static let notSavedTryAgain = "Not saved. Tap Retry to try again."
    /// Partial failure (16.13): `notSavedForPrefix`, the Display_Time of each failed Save_Item joined
    /// by `timesSeparator` (" and "), then `notSavedForSuffix`, for example
    /// "Not saved for 8:00 PM. Tap Retry to save these."
    public static let notSavedForPrefix = "Not saved for "
    public static let notSavedForSuffix = ". Tap Retry to save these."

    // MARK: - Synthetic fixture text (spec #2 Requirement 17)

    /// The generic Ask_Fixture `sentences`, in order (17.6).
    public static let askFixtureTestAnswer = "This is a test answer from Lazarus."
    public static let askFixtureSwitchToLive = "Switch to Live Backend in Settings to get real answers."
    /// The generic Write_Fixture `result` (17.8).
    public static let writeFixtureGenericResult = "This is a test result from Lazarus.\n\nSwitch to Live Backend in Settings to get a real result."

    /// Every fixed string above, for the 8.6 / 14.4 word checks (and spec #2 18.5). `healthConnected`
    /// is included with a sample version, because only the version part varies.
    public static var allFixedStrings: [String] {
        return [
            appName, privacy,
            chooseFromLibrary, takePhoto, cameraUnavailable, photoLibraryUnavailable, sendForAnalysis, chooseAgain, checking, selectedPhoto, ok,
            photoNotPrepared, photoNotRead,
            testDataLabel, testDataMode, chooseAnotherPhoto,
            suggestedReminder, suggestedEvent, recurrenceDaily, recurrenceWeekly, recurrenceNone,
            recurrenceNotPrinted, timesNotPrinted, timesSeparator, clarificationPrefix, clarificationSeparator,
            riskHigh, riskMedium, riskLow, riskUnknown, highRiskReportLine, lowRiskNote,
            networkFailure, serverTrouble, rateLimited, quotaExceeded, globalCapReached,
            imageTooLarge, inviteCodeNotValid, genericError, retry,
            readAloud, stopReading,
            settings, save, clear, modeLabel, syntheticFixtureMode, liveBackend,
            backendURLLabel, backendURLPlaceholder, judgeInviteCodeLabel, fixtureScenarioLabel,
            checkConnection, enterHTTPSAddress, enterHTTPSAddressFirst,
            healthConnected(apiVersion: "1"), healthDegraded, healthUnreachable, inviteCodeFormatNotValid,
            backendURLSaved, inviteCodeSaved,
            // spec #2: onboarding and tab bar
            onboardingVisual, onboardingVoice, onboardingWrite, onboardingSettings, getStarted, onboardingTitle,
            tabVisual, tabVoice, tabWrite,
            // spec #2: Voice tab
            talk, done, orTypeYourQuestion, ask, listening, youSaidPrefix, reviewReminder, reviewEvent,
            voicePresetLabel, voicePresetText,
            listeningStoppedAtLimit, didNotCatchThat, voiceInputOff, voiceInputNotAvailable, voiceInputStopped,
            typeOrSayQuestionFirst, askUnknownSentence,
            // spec #2: Write tab
            pasteOrTypeYourText, rewrite, summarize, translate, changeTone,
            tonePolite, toneFormal, toneFriendly, toneConcise, toneHeading, targetLanguageHeading,
            languageEnglish, languageSpanish, languageChineseSimplified, languageTagalog,
            languageVietnamese, languageKorean, languageFrench,
            send, writing, copy, copied, writePresetLabel, writePresetText,
            pasteOrTypeTextFirst, textTooLong, writeUnknownMessage,
            // spec #2: Confirmation_Card
            reminderHeading, eventHeading, fieldTitle, fieldStarts, fieldRepeat, fieldTimes, fieldDays,
            notSet, chooseATime, repeatOneTime, repeatDaily, repeatWeekly,
            weekdayMon, weekdayTue, weekdayWed, weekdayThu, weekdayFri, weekdaySat, weekdaySun,
            addTime, remove, saving, saved, cancel, missingFieldsPrefix, missingFieldsSeparator,
            enterValidTitle, timeAlreadyListed, chooseFutureStart,
            notSavedAllowReminders, notSavedAllowCalendars, notSavedTryAgain, notSavedForPrefix, notSavedForSuffix,
            // spec #2: synthetic fixture text
            askFixtureTestAnswer, askFixtureSwitchToLive, writeFixtureGenericResult
        ]
    }
}
