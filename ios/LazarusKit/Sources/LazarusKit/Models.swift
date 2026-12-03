// Validated Explain_Response models (docs/api-contract.md v1, §5 and §6.3).
// The validator produces these from raw JSON; values are kept exactly as received (Requirement 6.15).
import Foundation

public enum Source: String, Equatable {
    case live, fixture
}

public enum Kind: String, Equatable {
    case medicine, bill, flyer, sign, menu, manual, message, other, unclear
}

public enum RiskLevel: String, Equatable {
    case high, medium, low, unknown
}

public enum RiskCategory: String, Equatable {
    case delivery, toll, bank
    case paymentApp = "payment-app"
    case irs, job, crypto, romance, medicare, other
}

public struct Risk: Equatable {
    public let level: RiskLevel
    public let category: RiskCategory
    public let advice: String

    public init(level: RiskLevel, category: RiskCategory, advice: String) {
        self.level = level
        self.category = category
        self.advice = advice
    }
}

public enum ActionType: String, Equatable {
    case reminder, event
}

public enum Recurrence: String, Equatable {
    case daily, weekly, none
}

public enum Weekday: String, Equatable {
    case mon, tue, wed, thu, fri, sat, sun
}

/// A present, validated action (§5.1). An absent action (`action` null or `type` null) is `nil` on `ExplainResponse`.
public struct ActionItem: Equatable {
    public let type: ActionType
    public let title: String
    /// ISO 8601 with a `Z` or `±HH:MM` offset, or nil.
    public let start: String?
    public let recurrence: Recurrence?
    /// Local times as "HH:mm".
    public let times: [String]?
    public let days: [Weekday]?

    public init(type: ActionType,
                title: String,
                start: String?,
                recurrence: Recurrence?,
                times: [String]?,
                days: [Weekday]?) {
        self.type = type
        self.title = title
        self.start = start
        self.recurrence = recurrence
        self.times = times
        self.days = days
    }
}

public struct ClarificationOption: Equatable {
    public let label: String
    /// ISO 8601 with a `Z` or `±HH:MM` offset.
    public let start: String

    public init(label: String, start: String) {
        self.label = label
        self.start = start
    }
}

/// §5.2. In v1 the only valid shape is `field: "start"`, `reason: "ambiguous-ampm"`, so only the options are stored.
public struct NeedsClarification: Equatable {
    public let options: [ClarificationOption]

    public init(options: [ClarificationOption]) {
        self.options = options
    }
}

public struct ExplainResponse: Equatable {
    public let requestId: String
    public let source: Source
    public let kind: Kind
    public let title: String
    public let keyPoints: [String]
    public let sentences: [String]
    public let action: ActionItem?
    public let needsClarification: NeedsClarification?
    public let risk: Risk?

    public init(requestId: String,
                source: Source,
                kind: Kind,
                title: String,
                keyPoints: [String],
                sentences: [String],
                action: ActionItem?,
                needsClarification: NeedsClarification?,
                risk: Risk?) {
        self.requestId = requestId
        self.source = source
        self.kind = kind
        self.title = title
        self.keyPoints = keyPoints
        self.sentences = sentences
        self.action = action
        self.needsClarification = needsClarification
        self.risk = risk
    }
}
