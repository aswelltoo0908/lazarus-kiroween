// AnalysisService tests (task 8.6). Requirements 10.3, 10.8, 13.2, 13.9.
//
// Fixture_Mode runs against the real Mock_API and Response_Validator. Live_Mode runs the real
// API_Client over `StubURLProtocol` (defined in APIClientTests.swift), one unique host per stub.
// The validator gets a fixed `newId` so Unknown_Result values compare exactly.
// Tokens are synthetic.
import Foundation
import XCTest
@testable import LazarusKit

/// In-memory TokenStorage for these tests only.
private final class AnalysisServiceTestsStorage: TokenStorage {
    private var values: [TokenKey: String] = [:]
    func string(for key: TokenKey) -> String? { return values[key] }
    func set(_ value: String, for key: TokenKey) { values[key] = value }
    func remove(_ key: TokenKey) { values[key] = nil }
}

final class AnalysisServiceTests: XCTestCase {
    private static let generatedId = "req_client_generated"
    private let deviceToken = "dev_00000000-0000-4000-8000-000000000000"
    private let judgeCode = "LAZARUS-JUDGE-TEST-0000"
    /// Synthetic bytes standing in for an Upload_JPEG (JPEG SOI marker plus filler).
    private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0xFF, 0xD9])
    private let validator = ResponseValidator(newId: { AnalysisServiceTests.generatedId })
    private var hosts: [String] = []

    override func tearDown() {
        hosts.forEach(StubURLProtocol.unregister)
        hosts = []
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeService(storeJPEG: Bool = true) -> (service: AnalysisService, tokens: TokenStore) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let tokens = TokenStore(storage: AnalysisServiceTestsStorage(),
                                makeDeviceToken: { [deviceToken] in deviceToken })
        let service = AnalysisService(apiClient: APIClient(configuration: config),
                                      tokenStore: tokens,
                                      validator: validator)
        if storeJPEG {
            service.setUploadJPEG(jpeg)
        }
        return (service, tokens)
    }

    private func stub(_ reply: StubURLProtocol.Reply) -> (host: String, base: URL) {
        let host = StubURLProtocol.register(reply)
        hosts.append(host)
        return (host, URL(string: "https://" + host)!)
    }

    private func http(_ status: Int, body: Data = Data()) -> StubURLProtocol.Reply {
        return .http(status: status, headers: ["Content-Type": "application/json"], body: body)
    }

    /// Calls `analyze` (or `retry`) and waits. Asserts main-queue delivery and that the
    /// completion did not run before the call returned.
    private func run(_ service: AnalysisService,
                     mode: AppMode,
                     scenario: FixtureScenario = .defaultScenario,
                     baseURL: URL? = nil,
                     retry: Bool = false,
                     file: StaticString = #filePath,
                     line: UInt = #line) -> AnalysisResult? {
        let done = expectation(description: "analysis completion")
        var result: AnalysisResult?
        var returned = false
        let completion: (AnalysisResult) -> Void = { value in
            XCTAssertTrue(Thread.isMainThread, "completion off the main queue", file: file, line: line)
            XCTAssertTrue(returned, "completion ran before the call returned", file: file, line: line)
            result = value
            done.fulfill()
        }
        if retry {
            service.retry(mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
        } else {
            service.analyze(mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
        }
        returned = true
        wait(for: [done], timeout: 5)
        return result
    }

    private func expectedResponse(_ bytes: Data, source: Source) -> ExplainResponse {
        return validator.validate(bytes: bytes, source: source)
    }

    /// The `imageBase64` string from a captured request body.
    private func imageBase64(_ capture: StubURLProtocol.Captured,
                             file: StaticString = #filePath,
                             line: UInt = #line) -> String? {
        guard let body = capture.body,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let value = object["imageBase64"] as? String else {
            XCTFail("request body has no imageBase64 string", file: file, line: line)
            return nil
        }
        return value
    }

    /// The USPS example with `source: "live"`, as a live backend would send it.
    private var liveUSPSBody: Data {
        let json = Fixtures.uspsExampleJSON.replacingOccurrences(of: "\"source\": \"fixture\"",
                                                                 with: "\"source\": \"live\"")
        return Data(json.utf8)
    }

    // MARK: - Fixture_Mode (13.2, 13.9)

    func testFixtureUSPSScenario() {
        let service = makeService().service
        let result = run(service, mode: .fixture, scenario: .uspsScam)
        let expected = expectedResponse(Fixtures.uspsScam, source: .fixture)
        XCTAssertEqual(result, .response(expected))
        XCTAssertEqual(expected.source, .fixture)
        XCTAssertEqual(expected.kind, .message)
        XCTAssertEqual(expected.risk?.level, .high)
        XCTAssertEqual(expected.requestId, "req_ex1")
    }

    func testFixtureAmoxicillinScenario() {
        let service = makeService().service
        let result = run(service, mode: .fixture, scenario: .amoxicillin)
        let expected = expectedResponse(Fixtures.amoxicillin, source: .fixture)
        XCTAssertEqual(result, .response(expected))
        XCTAssertEqual(expected.source, .fixture)
        XCTAssertEqual(expected.kind, .medicine)
        XCTAssertNotNil(expected.action)
    }

    func testFixtureForeignMenuScenario() {
        let service = makeService().service
        let result = run(service, mode: .fixture, scenario: .foreignMenu)
        let expected = expectedResponse(Fixtures.foreignMenu, source: .fixture)
        XCTAssertEqual(result, .response(expected))
        XCTAssertEqual(expected.source, .fixture)
        XCTAssertEqual(expected.kind, .menu)
    }

    func testFixtureMalformedScenarioYieldsUnknownResult() {
        let service = makeService().service
        let result = run(service, mode: .fixture, scenario: .malformed)
        let expected = UnknownResult.make(source: .fixture,
                                          rawRequestId: "req_fixture_malformed",
                                          newId: { AnalysisServiceTests.generatedId })
        XCTAssertEqual(result, .response(expected))
    }

    func testFixtureNetworkErrorScenarioYieldsRetryableNetworkFailure() {
        let service = makeService().service
        XCTAssertEqual(run(service, mode: .fixture, scenario: .networkError),
                       .failure(.retryable(.network)))
    }

    func testFixtureModeSendsNoRequestEvenWithBaseURL() {
        let service = makeService().service
        let target = stub(http(200, body: liveUSPSBody))
        let result = run(service, mode: .fixture, scenario: .amoxicillin, baseURL: target.base)
        XCTAssertEqual(result, .response(expectedResponse(Fixtures.amoxicillin, source: .fixture)))
        XCTAssertTrue(StubURLProtocol.captures(for: target.host).isEmpty)
    }

    func testLiveModeWithoutBaseURLUsesFixturePath() {
        let service = makeService().service
        let result = run(service, mode: .live, scenario: .foreignMenu, baseURL: nil)
        XCTAssertEqual(result, .response(expectedResponse(Fixtures.foreignMenu, source: .fixture)))
    }

    func testFixtureRetryYieldsSameResultForEachScenario() {
        let service = makeService().service
        for scenario in FixtureScenario.allCases {
            let first = run(service, mode: .fixture, scenario: scenario)
            let second = run(service, mode: .fixture, scenario: scenario, retry: true)
            XCTAssertNotNil(first, "\(scenario)")
            XCTAssertEqual(first, second, "\(scenario)")
        }
    }

    // MARK: - No Upload_JPEG

    func testNoStoredJPEGFailsWithGenericErrorAndSendsNothing() {
        let service = makeService(storeJPEG: false).service
        let target = stub(http(200, body: liveUSPSBody))
        XCTAssertEqual(run(service, mode: .live, baseURL: target.base), .failure(.genericError))
        XCTAssertEqual(run(service, mode: .fixture), .failure(.genericError))
        XCTAssertTrue(StubURLProtocol.captures(for: target.host).isEmpty)
    }

    func testClearDropsStoredJPEG() {
        let service = makeService().service
        XCTAssertEqual(service.uploadJPEG, jpeg)
        service.clear()
        XCTAssertNil(service.uploadJPEG)
        XCTAssertEqual(run(service, mode: .fixture), .failure(.genericError))
    }

    // MARK: - Live_Mode request (5.1, 10.3)

    func testLiveRequestTargetsExplainImageWithStoredBytesAndDeviceToken() {
        let service = makeService().service
        let target = stub(http(200, body: liveUSPSBody))
        _ = run(service, mode: .live, baseURL: target.base)
        let captures = StubURLProtocol.captures(for: target.host)
        XCTAssertEqual(captures.count, 1)
        guard let capture = captures.first else { return }
        XCTAssertEqual(capture.request.httpMethod, "POST")
        XCTAssertEqual(capture.request.url?.absoluteString, "https://" + target.host + "/v1/explain-image")
        XCTAssertEqual(capture.request.value(forHTTPHeaderField: "Authorization"), "Bearer " + deviceToken)
        if let encoded = imageBase64(capture) {
            XCTAssertEqual(Data(base64Encoded: encoded), jpeg)
        }
    }

    func testLiveRequestUsesJudgeCodeAfterOneIsSaved() {
        let (service, tokens) = makeService()
        let target = stub(http(200, body: liveUSPSBody))
        _ = run(service, mode: .live, baseURL: target.base)
        XCTAssertTrue(tokens.saveJudgeCode(judgeCode))
        _ = run(service, mode: .live, baseURL: target.base)
        let captures = StubURLProtocol.captures(for: target.host)
        XCTAssertEqual(captures.count, 2)
        guard captures.count == 2 else { return }
        XCTAssertEqual(captures[0].request.value(forHTTPHeaderField: "Authorization"), "Bearer " + deviceToken)
        XCTAssertEqual(captures[1].request.value(forHTTPHeaderField: "Authorization"), "Bearer " + judgeCode)
    }

    func testLiveRetryResendsIdenticalImageBytes() {
        let service = makeService().service
        let target = stub(http(503))
        XCTAssertEqual(run(service, mode: .live, baseURL: target.base), .failure(.retryable(.server)))
        XCTAssertEqual(run(service, mode: .live, baseURL: target.base, retry: true), .failure(.retryable(.server)))
        let captures = StubURLProtocol.captures(for: target.host)
        XCTAssertEqual(captures.count, 2)
        guard captures.count == 2,
              let first = imageBase64(captures[0]),
              let second = imageBase64(captures[1]) else { return }
        XCTAssertEqual(first, second)
        XCTAssertEqual(Data(base64Encoded: second), jpeg)
    }

    // MARK: - Live_Mode responses (13.9, 10.8)

    func testLive200WithValidBodyYieldsLiveResponse() {
        let service = makeService().service
        let target = stub(http(200, body: liveUSPSBody))
        let result = run(service, mode: .live, baseURL: target.base)
        let expected = expectedResponse(liveUSPSBody, source: .live)
        XCTAssertEqual(result, .response(expected))
        XCTAssertEqual(expected.source, .live)
        XCTAssertEqual(expected.kind, .message)
        XCTAssertEqual(expected.requestId, "req_ex1")
    }

    func testLive200WithMalformedBodyYieldsLiveUnknownResult() {
        let service = makeService().service
        let target = stub(http(200, body: Fixtures.malformed))
        let expected = UnknownResult.make(source: .live,
                                          rawRequestId: "req_fixture_malformed",
                                          newId: { AnalysisServiceTests.generatedId })
        XCTAssertEqual(run(service, mode: .live, baseURL: target.base), .response(expected))
    }

    func testLive200WithNonJSONBodyYieldsUnknownResultWithGeneratedId() {
        let service = makeService().service
        let target = stub(http(200, body: Data("not json".utf8)))
        let expected = UnknownResult.make(source: .live,
                                          rawRequestId: nil,
                                          newId: { AnalysisServiceTests.generatedId })
        XCTAssertEqual(run(service, mode: .live, baseURL: target.base), .response(expected))
    }

    func testLive503YieldsRetryableServerFailure() {
        let service = makeService().service
        let target = stub(http(503))
        XCTAssertEqual(run(service, mode: .live, baseURL: target.base), .failure(.retryable(.server)))
    }

    func testLive401WithoutJudgeCodeShowsGenericMessage() {
        let service = makeService().service
        let target = stub(http(401))
        let result = run(service, mode: .live, baseURL: target.base)
        XCTAssertEqual(result, .failure(.unauthorized))
        XCTAssertFalse(service.hasJudgeCode)
        XCTAssertEqual(ResultPresentation.failure(for: .unauthorized, hasJudgeCode: service.hasJudgeCode)?.message,
                       "Something went wrong. Please try again later.")
    }

    func testLive401WithJudgeCodeShowsInviteCodeMessage() {
        let (service, tokens) = makeService()
        XCTAssertTrue(tokens.saveJudgeCode(judgeCode))
        let target = stub(http(401))
        let result = run(service, mode: .live, baseURL: target.base)
        XCTAssertEqual(result, .failure(.unauthorized))
        XCTAssertTrue(service.hasJudgeCode)
        XCTAssertEqual(ResultPresentation.failure(for: .unauthorized, hasJudgeCode: service.hasJudgeCode)?.message,
                       "This invite code is not valid. Check it in Settings.")
        tokens.clearJudgeCode()
        XCTAssertFalse(service.hasJudgeCode)
        XCTAssertEqual(ResultPresentation.failure(for: .unauthorized, hasJudgeCode: service.hasJudgeCode)?.message,
                       "Something went wrong. Please try again later.")
    }

    func testLiveNetworkFailureYieldsRetryableNetworkFailure() {
        let service = makeService().service
        let target = stub(.failure(URLError(.notConnectedToInternet)))
        XCTAssertEqual(run(service, mode: .live, baseURL: target.base), .failure(.retryable(.network)))
    }

    // MARK: - result(for:source:validator:)

    func testResultMapsEveryNonSuccessOutcomeToFailure() {
        let outcomes: [APIOutcome] = [.retryable(.network), .retryable(.server), .rateLimited(retryAfter: 30),
                                      .rateLimited(retryAfter: nil), .quotaExceeded, .globalCapReached,
                                      .payloadTooLarge, .unauthorized, .genericError]
        for outcome in outcomes {
            XCTAssertEqual(AnalysisService.result(for: outcome, source: .live, validator: validator),
                           .failure(outcome))
        }
    }
}
