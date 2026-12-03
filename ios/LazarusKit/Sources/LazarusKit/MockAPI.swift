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
}
