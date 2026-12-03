// Every fixed user-visible string that Lazarus defines (Requirements 3, 4, 8, 9, 10, 11, 12, 14).
// English (en-US) only (14.3). No string here may contain the whole word "safe" (8.6) or the words
// "Apple" or "Siri" (14.4). Server-provided result text is not in this file; it is shown as received.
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

    /// Every fixed string above, for the 8.6 / 14.4 word checks. `healthConnected` is included
    /// with a sample version, because only the version part varies.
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
            backendURLSaved, inviteCodeSaved
        ]
    }
}
