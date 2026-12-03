// Ask_Service: routes a Voice_Screen Ask_Request to the Mock_API (Fixture_Mode) or the API_Client
// (Live_Mode), validates the bytes, owns the in-memory History, and supports Retry.
// voice-assistant Requirements 6.6, 6.7, 6.8, 9.3, 17.1, 17.11. Modeled on AnalysisService.
//
// Both modes pass `.success` bytes through the same Ask_Validator (17.11). Every completion runs
// on the main queue, and the fixture path is asynchronous too. Not thread-safe: call it from the
// main queue. Nothing here logs the text, history, or tokens, and History is never persisted (6.8).
import Foundation

/// What one ask produces. The completion is called once, on the main queue.
public enum AskServiceResult: Equatable {
    /// A validated Ask_Response. It was recorded in History.
    case response(AskResponse)
    /// The Ask_Unknown_Result (malformed or inconclusive bytes). Not recorded in History (6.7).
    case unknown(AskResponse)
    /// A request failure, shown through `ResultPresentation.failure(for:hasJudgeCode:)`.
    /// Never `.success`: success bytes always become `.response` or `.unknown`. Not recorded (6.7).
    case failure(APIOutcome)
}

public final class AskService {

    private let apiClient: APIClient
    private let tokenStore: TokenStore
    private let mockAPI: MockAPI
    private let validator: AskValidator
    private let now: () -> Date
    private let timeZone: () -> TimeZone

    /// The in-memory History (6.8). Empty after every launch.
    public private(set) var history = History()

    /// The text of the last `ask`. Retry resends exactly this text (9.3).
    public private(set) var lastText: String?
    /// The History snapshot the last `ask` sent. Retry resends exactly these items (9.3).
    public private(set) var lastHistory: [HistoryItem]?

    /// - Parameters:
    ///   - now: The clock. Read on every `ask` and every `retry`, so Retry gets a new `clientNow` (9.3).
    ///   - timeZone: The time zone for `clientNow`/`timeZone`; read on every send.
    public init(apiClient: APIClient,
                tokenStore: TokenStore,
                mockAPI: MockAPI = MockAPI(),
                validator: AskValidator = AskValidator(),
                now: @escaping () -> Date = { Date() },
                timeZone: @escaping () -> TimeZone = { TimeZone.current }) {
        self.apiClient = apiClient
        self.tokenStore = tokenStore
        self.mockAPI = mockAPI
        self.validator = validator
        self.now = now
        self.timeZone = timeZone
    }

    /// Whether Token_Store holds a Judge_Invite_Code; selects the 401 message.
    public var hasJudgeCode: Bool {
        return tokenStore.hasJudgeCode
    }

    /// Sends `text` with the current History.
    ///
    /// - Parameters:
    ///   - mode: The active mode.
    ///   - scenario: The Fixture_Scenario from Settings; used only in Fixture_Mode.
    ///   - baseURL: The saved Backend_URL; used only in Live_Mode. Live_Mode with a nil `baseURL`
    ///     runs the Mock_API with zero network requests (17.1); the result carries
    ///     `source: "fixture"`.
    ///   - completion: Called once, on the main queue.
    public func ask(text: String,
                    mode: AppMode,
                    scenario: FixtureScenario,
                    baseURL: URL?,
                    completion: @escaping (AskServiceResult) -> Void) {
        lastText = text
        lastHistory = history.items
        send(text: text, historyItems: history.items,
             mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
    }

    /// Retry: resends the last `text` and History snapshot with a new `clientNow` built from a
    /// fresh `now` (9.3). With no previous `ask`, completes with `.failure(.genericError)` and
    /// sends nothing.
    public func retry(mode: AppMode,
                      scenario: FixtureScenario,
                      baseURL: URL?,
                      completion: @escaping (AskServiceResult) -> Void) {
        guard let text = lastText, let items = lastHistory else {
            DispatchQueue.main.async {
                completion(.failure(.genericError))
            }
            return
        }
        send(text: text, historyItems: items,
             mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
    }

    // MARK: - Routing

    private func send(text: String,
                      historyItems: [HistoryItem],
                      mode: AppMode,
                      scenario: FixtureScenario,
                      baseURL: URL?,
                      completion: @escaping (AskServiceResult) -> Void) {
        let zone = timeZone()
        let body = APIClient.makeAskRequest(text: text, history: historyItems,
                                            now: now(), timeZone: zone)
        let sentText = body.text
        let handle: (APIOutcome, Source) -> Void = { [weak self] outcome, source in
            guard let self = self else {
                completion(AskService.result(for: outcome, source: source, validator: AskValidator()))
                return
            }
            let result = AskService.result(for: outcome, source: source, validator: self.validator)
            if case .response(let response) = result {
                self.history.record(userText: sentText, assistantSentences: response.sentences)
            }
            completion(result)
        }

        if mode == .live, let url = baseURL {
            // APIClient already delivers on the main queue.
            apiClient.ask(baseURL: url, body: body, bearerToken: tokenStore.bearerToken()) { outcome in
                handle(outcome, .live)
            }
        } else {
            let outcome = mockAPI.askOutcome(for: scenario, text: body.text,
                                             now: now(), timeZone: zone)
            DispatchQueue.main.async {
                handle(outcome, .fixture)
            }
        }
    }

    /// `.success` bytes go through the Ask_Validator (17.11); every other outcome is a failure.
    static func result(for outcome: APIOutcome,
                       source: Source,
                       validator: AskValidator) -> AskServiceResult {
        switch outcome {
        case .success(let bytes):
            switch validator.validate(bytes: bytes, source: source) {
            case .ok(let response): return .response(response)
            case .unknown(let response): return .unknown(response)
            }
        case .retryable, .rateLimited, .quotaExceeded, .globalCapReached,
             .payloadTooLarge, .unauthorized, .genericError:
            return .failure(outcome)
        }
    }
}
