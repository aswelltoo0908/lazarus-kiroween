// Turns validated results and request outcomes into the fixed text the UIKit views lay out.
// Requirements 7.11, 7.12, 8.6, 9.1, 9.4, 9.5, 10.1–10.10, 11.2, 14.3, 14.4.
import Foundation

/// How a failed request is shown: a fixed one-sentence message (never the server
/// `error.message`, 10.10) and which controls are offered.
public struct FailurePresentation: Equatable {
    public let message: String
    /// Retry resends the same Upload_JPEG through the active mode (10.3).
    public let offersRetry: Bool
    /// Seconds to keep Retry disabled (10.4). Nil means Retry is enabled immediately.
    public let retryDisabledSeconds: Int?
    /// "Choose Again" returns to the image picker (4.5, 4.6, 10.7).
    public let offersChooseAgain: Bool

    public init(message: String, offersRetry: Bool, retryDisabledSeconds: Int?, offersChooseAgain: Bool) {
        self.message = message
        self.offersRetry = offersRetry
        self.retryDisabledSeconds = retryDisabledSeconds
        self.offersChooseAgain = offersChooseAgain
    }

    /// The Image_Downscaler cannot reach 1,500,000 bytes at a longest side of at least 320 px (4.5).
    public static let photoNotPrepared = FailurePresentation(message: Copy.photoNotPrepared,
                                                             offersRetry: false,
                                                             retryDisabledSeconds: nil,
                                                             offersChooseAgain: true)

    /// The Image_Downscaler cannot read the selected image (4.6).
    public static let photoNotRead = FailurePresentation(message: Copy.photoNotRead,
                                                         offersRetry: false,
                                                         retryDisabledSeconds: nil,
                                                         offersChooseAgain: true)
}

/// Which screen a failed request came from. Voice and Write have no image to choose again.
public enum FailureContext: Equatable {
    case image
    case voice
    case write
}

public enum ResultPresentation {

    // MARK: - Voice and Write failures (voice-assistant Requirement 9)

    /// Same as `failure(for:hasJudgeCode:)`, adjusted for `context`. For `.voice` and `.write`,
    /// 413 shows the generic message and "Choose Again" is never offered (9.2). All other outcomes,
    /// including the `Retry-After` disable for `rate-limited`, match spec #1 Requirement 10 (9.1, 9.5).
    public static func failure(for outcome: APIOutcome, hasJudgeCode: Bool,
                               context: FailureContext) -> FailurePresentation? {
        guard let base = failure(for: outcome, hasJudgeCode: hasJudgeCode) else { return nil }
        switch context {
        case .image:
            return base
        case .voice, .write:
            if case .payloadTooLarge = outcome {
                return FailurePresentation(message: Copy.genericError, offersRetry: false,
                                           retryDisabledSeconds: nil, offersChooseAgain: false)
            }
            return FailurePresentation(message: base.message, offersRetry: base.offersRetry,
                                       retryDisabledSeconds: base.retryDisabledSeconds,
                                       offersChooseAgain: false)
        }
    }

    // MARK: - Risk banner (Requirement 9)

    /// The text label shown with every risk level, never color alone (9.1, 9.2).
    public static func riskLabel(_ level: RiskLevel) -> String {
        switch level {
        case .high: return Copy.riskHigh
        case .medium: return Copy.riskMedium
        case .low: return Copy.riskLow
        case .unknown: return Copy.riskUnknown
        }
    }

    /// The extra banner line, or nil:
    /// - `high` when the advice does not contain both "7726" and "ReportFraud.ftc.gov" (9.4);
    /// - `low` always (9.5).
    public static func riskExtraLine(for risk: Risk) -> String? {
        switch risk.level {
        case .high:
            let hasBoth = risk.advice.contains("7726") && risk.advice.contains("ReportFraud.ftc.gov")
            return hasBoth ? nil : Copy.highRiskReportLine
        case .low:
            return Copy.lowRiskNote
        case .medium, .unknown:
            return nil
        }
    }

    // MARK: - Action and clarification (Requirement 7)

    /// "Suggested reminder: <title>, <recurrence>, <times>" (7.11).
    /// An empty `times` array is shown like `null` ("times not printed").
    public static func actionSummary(_ action: ActionItem) -> String {
        let prefix: String
        switch action.type {
        case .reminder: prefix = Copy.suggestedReminder
        case .event: prefix = Copy.suggestedEvent
        }

        let recurrence: String
        if let value = action.recurrence {
            switch value {
            case .daily: recurrence = Copy.recurrenceDaily
            case .weekly: recurrence = Copy.recurrenceWeekly
            case .none: recurrence = Copy.recurrenceNone
            }
        } else {
            recurrence = Copy.recurrenceNotPrinted
        }

        let times: String
        if let values = action.times, !values.isEmpty {
            times = values.joined(separator: Copy.timesSeparator)
        } else {
            times = Copy.timesNotPrinted
        }

        return prefix + ": " + action.title + ", " + recurrence + ", " + times
    }

    /// "Time not clear: <label> or <label>" (7.12).
    public static func clarificationText(_ clarification: NeedsClarification) -> String {
        let labels = clarification.options.map { $0.label }
        return Copy.clarificationPrefix + labels.joined(separator: Copy.clarificationSeparator)
    }

    // MARK: - Read aloud (Requirement 11.2)

    /// What the Speech_Reader speaks, in order: when `risk` is non-null, the risk label and any
    /// 9.4 / 9.5 line; then each `sentences` item.
    public static func utterances(for response: ExplainResponse) -> [String] {
        var result: [String] = []
        if let risk = response.risk {
            result.append(riskLabel(risk.level))
            if let extra = riskExtraLine(for: risk) {
                result.append(extra)
            }
        }
        result.append(contentsOf: response.sentences)
        return result
    }

    // MARK: - Request failures (Requirement 10)

    /// The fixed message and controls for a request outcome. Returns nil for `.success`, which is
    /// not a failure: its bytes go to the Response_Validator.
    /// - Parameter hasJudgeCode: whether Token_Store holds a Judge_Invite_Code; selects the 401 message (10.8, 10.9).
    public static func failure(for outcome: APIOutcome, hasJudgeCode: Bool) -> FailurePresentation? {
        switch outcome {
        case .success:
            return nil
        case .retryable(.network):
            return FailurePresentation(message: Copy.networkFailure, offersRetry: true,
                                       retryDisabledSeconds: nil, offersChooseAgain: false)
        case .retryable(.server):
            return FailurePresentation(message: Copy.serverTrouble, offersRetry: true,
                                       retryDisabledSeconds: nil, offersChooseAgain: false)
        case .rateLimited(let retryAfter):
            var seconds: Int? = nil
            if let value = retryAfter, value >= 0 {
                seconds = value
            }
            return FailurePresentation(message: Copy.rateLimited, offersRetry: true,
                                       retryDisabledSeconds: seconds, offersChooseAgain: false)
        case .quotaExceeded:
            return FailurePresentation(message: Copy.quotaExceeded, offersRetry: false,
                                       retryDisabledSeconds: nil, offersChooseAgain: false)
        case .globalCapReached:
            return FailurePresentation(message: Copy.globalCapReached, offersRetry: false,
                                       retryDisabledSeconds: nil, offersChooseAgain: false)
        case .payloadTooLarge:
            return FailurePresentation(message: Copy.imageTooLarge, offersRetry: false,
                                       retryDisabledSeconds: nil, offersChooseAgain: true)
        case .unauthorized:
            return FailurePresentation(message: hasJudgeCode ? Copy.inviteCodeNotValid : Copy.genericError,
                                       offersRetry: false, retryDisabledSeconds: nil, offersChooseAgain: false)
        case .genericError:
            return FailurePresentation(message: Copy.genericError, offersRetry: false,
                                       retryDisabledSeconds: nil, offersChooseAgain: false)
        }
    }
}
