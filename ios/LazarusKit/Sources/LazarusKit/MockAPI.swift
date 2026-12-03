// Mock_API: the Fixture_Mode stand-in for `POST /v1/explain-image` (Requirement 13).
// It returns raw response bytes, which the caller routes through the same Response_Validator
// used in Live_Mode (13.9), or a simulated network failure. It makes no network request.
import Foundation

/// The five synthetic scenarios (Requirement 13.1). Raw values are stable identifiers for
/// UserDefaults persistence (12.6); do not rename them.
public enum FixtureScenario: String, CaseIterable {
    case uspsScam
    case amoxicillin
    case foreignMenu
    case malformed
    case networkError

    /// "USPS scam text" is selected by default (13.1).
    public static let defaultScenario: FixtureScenario = .uspsScam

    /// The Fixture_Scenario names from the requirements glossary, shown in the Settings_Screen picker.
    public var displayName: String {
        switch self {
        case .uspsScam: return "USPS scam text"
        case .amoxicillin: return "Amoxicillin 500 mg bottle"
        case .foreignMenu: return "Foreign menu"
        case .malformed: return "Malformed response"
        case .networkError: return "Network error"
        }
    }
}

public struct MockAPI {

    public init() {}

    /// `.success(bytes)` for the four response scenarios (13.3–13.6) and
    /// `.retryable(.network)` for "Network error", which shows the Retry_State (13.7).
    public func outcome(for scenario: FixtureScenario) -> APIOutcome {
        switch scenario {
        case .uspsScam: return .success(Fixtures.uspsScam)
        case .amoxicillin: return .success(Fixtures.amoxicillin)
        case .foreignMenu: return .success(Fixtures.foreignMenu)
        case .malformed: return .success(Fixtures.malformed)
        case .networkError: return .retryable(.network)
        }
    }

    // MARK: - Voice and Write (Requirement 17)

    /// Ask_Request routing (17.4, 17.6, 17.9, 17.10). Returns raw bytes so the service runs the same
    /// Ask_Validator on them as in Live_Mode (17.11). Scenarios other than "Malformed response" and
    /// "Network error" use the keyword-routed fixture.
    public func askOutcome(for scenario: FixtureScenario, text: String, now: Date, timeZone: TimeZone) -> APIOutcome {
        switch scenario {
        case .malformed: return .success(AskFixtures.malformed)
        case .networkError: return .retryable(.network)
        case .uspsScam, .amoxicillin, .foreignMenu:
            let lowered = text.lowercased()
            if lowered.contains("remind") && MockAPI.containsStandaloneEight(lowered) {
                let title = lowered.contains("pill") ? "Take my pills" : "Daily reminder"
                return .success(AskFixtures.voiceReminder(title: title, now: now, timeZone: timeZone))
            }
            return .success(AskFixtures.generic)
        }
    }

    /// Write_Request routing (17.7, 17.8, 17.9, 17.10).
    public func writeOutcome(for scenario: FixtureScenario, request: WriteRequest) -> APIOutcome {
        switch scenario {
        case .malformed: return .success(WriteFixtures.malformed)
        case .networkError: return .retryable(.network)
        case .uspsScam, .amoxicillin, .foreignMenu:
            let isRewriteOrTone = request.op == WriteOperation.rewrite.rawValue
                || request.op == WriteOperation.tone.rawValue
            if isRewriteOrTone && request.text.lowercased().contains("extension") {
                return .success(WriteFixtures.bluntEmail)
            }
            return .success(WriteFixtures.generic)
        }
    }

    /// True when the text has an ASCII digit 8 that is not next to another ASCII digit.
    static func containsStandaloneEight(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        func isDigit(_ s: Unicode.Scalar) -> Bool { return s.value >= 0x30 && s.value <= 0x39 }
        for (i, s) in scalars.enumerated() where s.value == 0x38 {
            let prevDigit = i > 0 && isDigit(scalars[i - 1])
            let nextDigit = i + 1 < scalars.count && isDigit(scalars[i + 1])
            if !prevDigit && !nextDigit { return true }
        }
        return false
    }
}
