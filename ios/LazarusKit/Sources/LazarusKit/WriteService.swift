// Write_Service: routes a Write_Request to the Mock_API (Fixture_Mode) or the API_Client
// (Live_Mode), validates the bytes, and supports Retry. voice-assistant Requirements 9.4, 17.1,
// 17.11. Modeled on AnalysisService.
//
// Both modes pass `.success` bytes through the same Write_Validator (17.11). Every completion runs
// on the main queue, and the fixture path is asynchronous too. Nothing here logs the text or tokens.
import Foundation

/// What one write produces. The completion is called once, on the main queue.
public enum WriteServiceResult: Equatable {
    /// A validated Write_Response.
    case response(WriteResponse)
    /// The Write_Unknown_Result: show `Copy.writeUnknownMessage` with Retry and no Copy.
    case unknown
    /// A request failure, shown through `ResultPresentation.failure(for:hasJudgeCode:)`.
    /// Never `.success`: success bytes always become `.response` or `.unknown`.
    case failure(APIOutcome)
}

public final class WriteService {

    private let apiClient: APIClient
    private let tokenStore: TokenStore
    private let mockAPI: MockAPI
    private let validator: WriteValidator

    /// The last Write_Request. Retry resends it unchanged (9.4).
    public private(set) var lastRequest: WriteRequest?

    public init(apiClient: APIClient,
                tokenStore: TokenStore,
                mockAPI: MockAPI = MockAPI(),
                validator: WriteValidator = WriteValidator()) {
        self.apiClient = apiClient
        self.tokenStore = tokenStore
        self.mockAPI = mockAPI
        self.validator = validator
    }

    /// Whether Token_Store holds a Judge_Invite_Code; selects the 401 message.
    public var hasJudgeCode: Bool {
        return tokenStore.hasJudgeCode
    }

    /// Sends `request` and remembers it for Retry.
    ///
    /// - Parameters:
    ///   - mode: The active mode.
    ///   - scenario: The Fixture_Scenario from Settings; used only in Fixture_Mode.
    ///   - baseURL: The saved Backend_URL; used only in Live_Mode. Live_Mode with a nil `baseURL`
    ///     runs the Mock_API with zero network requests (17.1); the result carries
    ///     `source: "fixture"`.
    ///   - completion: Called once, on the main queue.
    public func write(request: WriteRequest,
                      mode: AppMode,
                      scenario: FixtureScenario,
                      baseURL: URL?,
                      completion: @escaping (WriteServiceResult) -> Void) {
        lastRequest = request
        send(request: request, mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
    }

    /// Retry: resends the last Write_Request unchanged (9.4). With no previous `write`, completes
    /// with `.failure(.genericError)` and sends nothing.
    public func retry(mode: AppMode,
                      scenario: FixtureScenario,
                      baseURL: URL?,
                      completion: @escaping (WriteServiceResult) -> Void) {
        guard let request = lastRequest else {
            DispatchQueue.main.async {
                completion(.failure(.genericError))
            }
            return
        }
        send(request: request, mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
    }

    // MARK: - Routing

    private func send(request: WriteRequest,
                      mode: AppMode,
                      scenario: FixtureScenario,
                      baseURL: URL?,
                      completion: @escaping (WriteServiceResult) -> Void) {
        let validator = self.validator
        if mode == .live, let url = baseURL {
            // APIClient already delivers on the main queue.
            apiClient.write(baseURL: url, body: request, bearerToken: tokenStore.bearerToken()) { outcome in
                completion(WriteService.result(for: outcome, source: .live, validator: validator))
            }
        } else {
            let outcome = mockAPI.writeOutcome(for: scenario, request: request)
            DispatchQueue.main.async {
                completion(WriteService.result(for: outcome, source: .fixture, validator: validator))
            }
        }
    }

    /// `.success` bytes go through the Write_Validator (17.11); every other outcome is a failure.
    static func result(for outcome: APIOutcome,
                       source: Source,
                       validator: WriteValidator) -> WriteServiceResult {
        switch outcome {
        case .success(let bytes):
            switch validator.validate(bytes: bytes, source: source) {
            case .ok(let response): return .response(response)
            case .unknown: return .unknown
            }
        case .retryable, .rateLimited, .quotaExceeded, .globalCapReached,
             .payloadTooLarge, .unauthorized, .genericError:
            return .failure(outcome)
        }
    }
}
