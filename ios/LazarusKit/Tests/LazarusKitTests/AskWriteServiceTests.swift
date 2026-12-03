// AskService and WriteService tests (voice-assistant task 5.7).
// Requirements 6.6, 6.7, 9.3, 9.4, 17.1.
//
// Fixture_Mode runs against the real Mock_API and validators. Live_Mode runs the real API_Client
// over `StubURLProtocol` (defined in APIClientTests.swift), one unique host per stub.
// Tokens and texts are synthetic.
import Foundation
import XCTest
@testable import LazarusKit

/// In-memory TokenStorage for these tests only.
private final class AskWriteServiceTestsStorage: TokenStorage {
    private var values: [TokenKey: String] = [:]
    func string(for key: TokenKey) -> String? { return values[key] }
    func set(_ value: String, for key: TokenKey) { values[key] = value }
    func remove(_ key: TokenKey) { values[key] = nil }
}

/// A clock that advances 60 seconds on every read.
private final class AdvancingClock {
    private var current = Date(timeIntervalSince1970: 1_796_264_100)
    func read() -> Date {
        let value = current
        current = current.addingTimeInterval(60)
        return value
    }
}

final class AskWriteServiceTests: XCTestCase {

    private let deviceToken = "dev_00000000-0000-4000-8000-000000000000"
    private let zone = TimeZone(identifier: "America/New_York")!
    private var hosts: [String] = []

    override func tearDown() {
        hosts.forEach(StubURLProtocol.unregister)
        hosts = []
        super.tearDown()
    }

    // MARK: - Helpers

    private func makeClientAndTokens() -> (APIClient, TokenStore) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let tokens = TokenStore(storage: AskWriteServiceTestsStorage(),
                                makeDeviceToken: { [deviceToken] in deviceToken })
        return (APIClient(configuration: config), tokens)
    }

    private func makeAsk() -> AskService {
        let (client, tokens) = makeClientAndTokens()
        let clock = AdvancingClock()
        return AskService(apiClient: client, tokenStore: tokens,
                          now: { clock.read() }, timeZone: { [zone] in zone })
    }

    private func makeWrite() -> WriteService {
        let (client, tokens) = makeClientAndTokens()
        return WriteService(apiClient: client, tokenStore: tokens)
    }

    private func stub(_ reply: StubURLProtocol.Reply) -> (host: String, base: URL) {
        let host = StubURLProtocol.register(reply)
        hosts.append(host)
        return (host, URL(string: "https://" + host)!)
    }

    private func http(_ status: Int, body: Data = Data()) -> StubURLProtocol.Reply {
        return .http(status: status, headers: ["Content-Type": "application/json"], body: body)
    }

    private func validAskBytes(_ id: String = "req_live_ask") -> Data {
        let json = """
        { "requestId": "\(id)", "source": "live", "sentences": ["It is a sunny day."],
          "action": null, "needsClarification": null }
        """
        return Data(json.utf8)
    }

    private func validWriteBytes() -> Data {
        return Data("""
        { "requestId": "req_live_write", "source": "live", "result": "Hello there." }
        """.utf8)
    }

    private func ask(_ service: AskService, text: String = "What is the weather?",
                     mode: AppMode, scenario: FixtureScenario = .defaultScenario,
                     baseURL: URL? = nil, retry: Bool = false,
                     file: StaticString = #filePath, line: UInt = #line) -> AskServiceResult? {
        let done = expectation(description: "ask completion")
        var result: AskServiceResult?
        var returned = false
        let completion: (AskServiceResult) -> Void = { value in
            XCTAssertTrue(Thread.isMainThread, "completion off the main queue", file: file, line: line)
            XCTAssertTrue(returned, "completion ran before the call returned", file: file, line: line)
            result = value
            done.fulfill()
        }
        if retry {
            service.retry(mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
        } else {
            service.ask(text: text, mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
        }
        returned = true
        wait(for: [done], timeout: 5)
        return result
    }

    private func write(_ service: WriteService, request: WriteRequest? = nil,
                       mode: AppMode, scenario: FixtureScenario = .defaultScenario,
                       baseURL: URL? = nil, retry: Bool = false,
                       file: StaticString = #filePath, line: UInt = #line) -> WriteServiceResult? {
        let done = expectation(description: "write completion")
        var result: WriteServiceResult?
        var returned = false
        let completion: (WriteServiceResult) -> Void = { value in
            XCTAssertTrue(Thread.isMainThread, "completion off the main queue", file: file, line: line)
            XCTAssertTrue(returned, "completion ran before the call returned", file: file, line: line)
            result = value
            done.fulfill()
        }
        if retry {
            service.retry(mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
        } else if let request = request {
            service.write(request: request, mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
        }
        returned = true
        wait(for: [done], timeout: 5)
        return result
    }

    private func decodeAskBody(_ capture: StubURLProtocol.Captured) throws -> [String: Any] {
        let data = try XCTUnwrap(capture.body)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func sampleWrite() -> WriteRequest {
        return WriteRequest.make(op: .rewrite, tone: .polite, target: .english, text: "  Fix this.  ")
    }

    // MARK: - Zero network (17.1)

    func testFixtureModeAskAndWriteMakeNoNetworkCalls() {
        let target = stub(http(200, body: validAskBytes()))
        let askService = makeAsk()
        for scenario in FixtureScenario.allCases {
            _ = ask(askService, mode: .fixture, scenario: scenario, baseURL: target.base)
        }
        let writeService = makeWrite()
        for scenario in FixtureScenario.allCases {
            _ = write(writeService, request: sampleWrite(), mode: .fixture, scenario: scenario, baseURL: target.base)
        }
        XCTAssertEqual(StubURLProtocol.captures(for: target.host).count, 0)
    }

    func testLiveModeWithNilBaseURLUsesMockAPIWithoutNetwork() {
        let target = stub(http(200, body: validAskBytes()))
        let askResult = ask(makeAsk(), mode: .live, baseURL: nil)
        guard case .response(let response)? = askResult else {
            return XCTFail("expected fixture response, got \(String(describing: askResult))")
        }
        XCTAssertEqual(response.source, .fixture)
        let writeResult = write(makeWrite(), request: sampleWrite(), mode: .live, baseURL: nil)
        guard case .response(let written)? = writeResult else {
            return XCTFail("expected fixture response, got \(String(describing: writeResult))")
        }
        XCTAssertEqual(written.source, .fixture)
        XCTAssertEqual(StubURLProtocol.captures(for: target.host).count, 0)
    }

    // MARK: - AskService history (6.6, 6.7)

    func testHistoryGrowsByTwoOnValidReply() {
        let target = stub(http(200, body: validAskBytes()))
        let service = makeAsk()
        XCTAssertEqual(service.history.items.count, 0)
        guard case .response? = ask(service, text: "First", mode: .live, baseURL: target.base) else {
            return XCTFail("expected response")
        }
        XCTAssertEqual(service.history.items.count, 2)
        XCTAssertEqual(service.history.items.first, HistoryItem(role: .user, text: "First"))
        XCTAssertEqual(service.history.items.last, HistoryItem(role: .assistant, text: "It is a sunny day."))
        _ = ask(service, text: "Second", mode: .live, baseURL: target.base)
        XCTAssertEqual(service.history.items.count, 4)
    }

    func testHistoryUnchangedOnRequestFailure() {
        let good = stub(http(200, body: validAskBytes()))
        let service = makeAsk()
        _ = ask(service, text: "First", mode: .live, baseURL: good.base)
        let before = service.history

        let server = stub(http(500))
        guard case .failure? = ask(service, text: "Second", mode: .live, baseURL: server.base) else {
            return XCTFail("expected failure for 500")
        }
        XCTAssertEqual(service.history, before)

        let network = stub(.failure(URLError(.notConnectedToInternet)))
        guard case .failure? = ask(service, text: "Third", mode: .live, baseURL: network.base) else {
            return XCTFail("expected failure for network error")
        }
        XCTAssertEqual(service.history, before)
    }

    func testHistoryUnchangedOnUnknownResultFromFixtureAndLiveBytes() {
        let service = makeAsk()
        guard case .unknown(let fixtureUnknown)? = ask(service, mode: .fixture, scenario: .malformed) else {
            return XCTFail("expected unknown for malformed fixture")
        }
        XCTAssertEqual(fixtureUnknown.sentences, [Copy.askUnknownSentence])
        XCTAssertEqual(service.history.items.count, 0)

        let bad = stub(http(200, body: Data("{ \"sentences\": 7 ".utf8)))
        guard case .unknown(let liveUnknown)? = ask(service, mode: .live, baseURL: bad.base) else {
            return XCTFail("expected unknown for malformed live bytes")
        }
        XCTAssertEqual(liveUnknown.source, .live)
        XCTAssertEqual(service.history.items.count, 0)
    }

    func testFixtureNetworkErrorScenarioIsFailureAndNotRecorded() {
        let service = makeAsk()
        guard case .failure(.retryable(.network))? = ask(service, mode: .fixture, scenario: .networkError) else {
            return XCTFail("expected retryable network failure")
        }
        XCTAssertEqual(service.history.items.count, 0)
    }

    // MARK: - AskService retry (9.3)

    func testRetryResendsSameTextAndHistoryWithNewClientNow() throws {
        let target = stub(http(200, body: validAskBytes()))
        let service = makeAsk()
        _ = ask(service, text: "Seed question", mode: .live, baseURL: target.base)
        XCTAssertEqual(service.history.items.count, 2)

        let failing = stub(http(500))
        _ = ask(service, text: "Retry me", mode: .live, baseURL: failing.base)
        XCTAssertEqual(service.lastText, "Retry me")
        XCTAssertEqual(service.lastHistory?.count, 2)
        _ = ask(service, mode: .live, baseURL: failing.base, retry: true)

        let captures = StubURLProtocol.captures(for: failing.host)
        XCTAssertEqual(captures.count, 2)
        let first = try decodeAskBody(captures[0])
        let second = try decodeAskBody(captures[1])
        XCTAssertEqual(first["text"] as? String, "Retry me")
        XCTAssertEqual(second["text"] as? String, "Retry me")
        XCTAssertEqual(first["history"] as? [[String: String]], second["history"] as? [[String: String]])
        XCTAssertEqual((second["history"] as? [Any])?.count, 2)
        let firstNow = try XCTUnwrap(first["clientNow"] as? String)
        let secondNow = try XCTUnwrap(second["clientNow"] as? String)
        XCTAssertNotEqual(firstNow, secondNow)
        XCTAssertEqual(second["timeZone"] as? String, "America/New_York")
    }

    func testRetryAfterSuccessResendsOriginalHistorySnapshot() throws {
        let target = stub(http(200, body: validAskBytes()))
        let service = makeAsk()
        _ = ask(service, text: "One", mode: .live, baseURL: target.base)
        _ = ask(service, mode: .live, baseURL: target.base, retry: true)
        let captures = StubURLProtocol.captures(for: target.host)
        XCTAssertEqual(captures.count, 2)
        let retried = try decodeAskBody(captures[1])
        XCTAssertEqual(retried["text"] as? String, "One")
        XCTAssertEqual((retried["history"] as? [Any])?.count, 0)
    }

    func testAskRetryWithNothingStoredFailsSafely() {
        let target = stub(http(200, body: validAskBytes()))
        let service = makeAsk()
        XCTAssertNil(service.lastText)
        XCTAssertNil(service.lastHistory)
        let result = ask(service, mode: .live, baseURL: target.base, retry: true)
        XCTAssertEqual(result, .failure(.genericError))
        XCTAssertEqual(StubURLProtocol.captures(for: target.host).count, 0)
        XCTAssertEqual(service.history.items.count, 0)
    }

    // MARK: - WriteService (9.4)

    func testWriteRetryResendsEqualRequest() throws {
        let failing = stub(http(500))
        let service = makeWrite()
        let request = sampleWrite()
        _ = write(service, request: request, mode: .live, baseURL: failing.base)
        XCTAssertEqual(service.lastRequest, request)
        _ = write(service, mode: .live, baseURL: failing.base, retry: true)
        XCTAssertEqual(service.lastRequest, request)
        let captures = StubURLProtocol.captures(for: failing.host)
        XCTAssertEqual(captures.count, 2)
        let first = try XCTUnwrap(captures[0].body)
        let second = try XCTUnwrap(captures[1].body)
        let a = try XCTUnwrap(JSONSerialization.jsonObject(with: first) as? NSDictionary)
        let b = try XCTUnwrap(JSONSerialization.jsonObject(with: second) as? NSDictionary)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a["text"] as? String, "Fix this.")
    }

    func testWriteRetryWithNothingStoredFailsSafely() {
        let target = stub(http(200, body: validWriteBytes()))
        let service = makeWrite()
        XCTAssertNil(service.lastRequest)
        XCTAssertEqual(write(service, mode: .live, baseURL: target.base, retry: true), .failure(.genericError))
        XCTAssertEqual(StubURLProtocol.captures(for: target.host).count, 0)
    }

    func testWriteOutcomesMapCorrectly() {
        let service = makeWrite()
        let request = sampleWrite()

        let ok = stub(http(200, body: validWriteBytes()))
        XCTAssertEqual(write(service, request: request, mode: .live, baseURL: ok.base),
                       .response(WriteResponse(requestId: "req_live_write", source: .live, result: "Hello there.")))

        let bad = stub(http(200, body: Data("{ \"result\": 42 }".utf8)))
        XCTAssertEqual(write(service, request: request, mode: .live, baseURL: bad.base), .unknown)

        XCTAssertEqual(write(service, request: request, mode: .fixture, scenario: .malformed), .unknown)

        let server = stub(http(500))
        guard case .failure? = write(service, request: request, mode: .live, baseURL: server.base) else {
            return XCTFail("expected failure for 500")
        }

        let network = stub(.failure(URLError(.notConnectedToInternet)))
        guard case .failure? = write(service, request: request, mode: .live, baseURL: network.base) else {
            return XCTFail("expected failure for network error")
        }

        XCTAssertEqual(write(service, request: request, mode: .fixture, scenario: .networkError),
                       .failure(.retryable(.network)))
    }
}
