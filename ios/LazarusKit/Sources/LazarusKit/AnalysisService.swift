// Analysis_Service: holds the current Upload_JPEG and routes "Send for Analysis" and Retry to
// the Mock_API (Fixture_Mode) or the API_Client (Live_Mode). Requirements 5.1, 10.3, 13.2, 13.9.
//
// Both modes pass `.success` bytes through the same Response_Validator (13.9). Every completion
// runs on the main queue, and the fixture path is asynchronous too, so the Preview_Screen's
// "Checking…" state behaves the same in both modes. Nothing here logs the image bytes or tokens.
import Foundation

/// Which backend answers "Send for Analysis" (Requirement 12). Raw values are stable identifiers
/// for UserDefaults persistence (12.6); do not rename them.
public enum AppMode: String, CaseIterable, Equatable {
    /// Synthetic Fixture Mode: the Mock_API answers; no network request is made.
    case fixture
    /// Live Backend: `POST <Backend_URL>/v1/explain-image`.
    case live

    /// The default while no Backend_URL is saved (12.1).
    public static let defaultMode: AppMode = .fixture

    /// The `source` the Response_Validator stamps on the Unknown_Result in this mode (6.1).
    public var source: Source {
        switch self {
        case .fixture: return .fixture
        case .live: return .live
        }
    }
}

/// What one analysis produces.
public enum AnalysisResult: Equatable {
    /// A validated Explain_Response or the Unknown_Result. Shown on the Result_Card.
    case response(ExplainResponse)
    /// A request failure, shown through `ResultPresentation.failure(for:hasJudgeCode:)`.
    /// Never `.success`: success bytes always become `.response`.
    case failure(APIOutcome)
}

public final class AnalysisService {

    private let apiClient: APIClient
    private let tokenStore: TokenStore
    private let mockAPI: MockAPI
    private let validator: ResponseValidator

    /// The current Upload_JPEG. Retry resends exactly these bytes (10.3).
    public private(set) var uploadJPEG: Data?
    /// Optional question attached to the current Upload_JPEG.
    public private(set) var lastQuestion: String?

    public init(apiClient: APIClient,
                tokenStore: TokenStore,
                mockAPI: MockAPI = MockAPI(),
                validator: ResponseValidator = ResponseValidator()) {
        self.apiClient = apiClient
        self.tokenStore = tokenStore
        self.mockAPI = mockAPI
        self.validator = validator
    }

    /// Stores the Upload_JPEG produced by the Image_Downscaler.
    public func setUploadJPEG(_ jpeg: Data) {
        uploadJPEG = jpeg
    }

    /// Drops the stored Upload_JPEG, for example on "Choose Again" or picker cancel (3.5).
    public func clear() {
        uploadJPEG = nil
        lastQuestion = nil
    }

    /// Whether Token_Store holds a Judge_Invite_Code; selects the 401 message (10.8, 10.9).
    public var hasJudgeCode: Bool {
        return tokenStore.hasJudgeCode
    }

    /// "Send for Analysis" with the stored Upload_JPEG.
    ///
    /// - Parameters:
    ///   - mode: The active mode.
    ///   - scenario: The Fixture_Scenario selected in Settings_Screen; used only in Fixture_Mode (13.2).
    ///   - baseURL: The saved Backend_URL; used only in Live_Mode. Live_Mode with a nil
    ///     `baseURL` runs in Fixture_Mode, because Fixture_Mode applies while no Backend_URL
    ///     is saved (12.1). A fixture result always carries `source: "fixture"` and the
    ///     "Test data" label, so it cannot pass for a live answer.
    ///   - completion: Called once, on the main queue. With no stored Upload_JPEG it is called
    ///     with `.failure(.genericError)` and nothing is sent.
    public func analyze(mode: AppMode,
                        scenario: FixtureScenario,
                        baseURL: URL?,
                        question: String? = nil,
                        completion: @escaping (AnalysisResult) -> Void) {
        guard let jpeg = uploadJPEG else {
            DispatchQueue.main.async {
                completion(.failure(.genericError))
            }
            return
        }
        lastQuestion = question

        if mode == .live, let url = baseURL {
            runLive(jpeg: jpeg, question: question, baseURL: url, completion: completion)
        } else {
            runFixture(scenario: scenario, completion: completion)
        }
    }

    /// Retry from the Retry_State: resends the same stored Upload_JPEG through the active mode
    /// without reopening the image picker (10.3). Same parameters and behavior as `analyze`.
    public func retry(mode: AppMode,
                      scenario: FixtureScenario,
                      baseURL: URL?,
                      completion: @escaping (AnalysisResult) -> Void) {
        analyze(mode: mode, scenario: scenario, baseURL: baseURL, question: lastQuestion, completion: completion)
    }

    // MARK: - Routing

    private func runFixture(scenario: FixtureScenario,
                            completion: @escaping (AnalysisResult) -> Void) {
        let outcome = mockAPI.outcome(for: scenario)
        let validator = self.validator
        DispatchQueue.main.async {
            completion(AnalysisService.result(for: outcome, source: .fixture, validator: validator))
        }
    }

    private func runLive(jpeg: Data,
                         question: String?,
                         baseURL: URL,
                         completion: @escaping (AnalysisResult) -> Void) {
        let body = APIClient.makeExplainRequest(jpeg: jpeg, question: question)
        let validator = self.validator
        // APIClient already delivers on the main queue (5.6).
        apiClient.explainImage(baseURL: baseURL,
                               body: body,
                               bearerToken: tokenStore.bearerToken()) { outcome in
            completion(AnalysisService.result(for: outcome, source: .live, validator: validator))
        }
    }

    /// `.success` bytes go through the Response_Validator (13.9); every other outcome is a failure.
    static func result(for outcome: APIOutcome,
                       source: Source,
                       validator: ResponseValidator) -> AnalysisResult {
        switch outcome {
        case .success(let bytes):
            return .response(validator.validate(bytes: bytes, source: source))
        case .retryable, .rateLimited, .quotaExceeded, .globalCapReached,
             .payloadTooLarge, .unauthorized, .genericError:
            return .failure(outcome)
        }
    }
}
