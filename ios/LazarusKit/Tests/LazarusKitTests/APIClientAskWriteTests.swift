// APIClient ask/write transport tests (voice-assistant task 5.6).
// docs/api-contract.md v1 §6.2, §6.4. Requirements 6.1, 6.5, 9.2, 11.1.
// Reuses `StubURLProtocol` from APIClientTests.swift. Tokens are synthetic.
import Foundation
import XCTest
@testable import LazarusKit

final class APIClientAskWriteTests: XCTestCase {

    private let token = "dev_00000000-0000-4000-8000-000000000000"
    private var hosts: [String] = []

    override func tearDown() {
        hosts.forEach(StubURLProtocol.unregister)
        hosts = []
        super.tearDown()
    }

    private enum Endpoint {
        case ask, write
        var path: String { return self == .ask ? "/v1/ask" : "/v1/write" }
    }

    private func makeClient() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return APIClient(configuration: config)
    }

    private func stub(_ reply: StubURLProtocol.Reply, trailingSlash: Bool = false) -> (host: String, base: URL) {
        let host = StubURLProtocol.register(reply)
        hosts.append(host)
        return (host, URL(string: "https://" + host + (trailingSlash ? "/" : ""))!)
    }

    private func askBody() -> AskRequest {
        let history = [HistoryItem(role: .user, text: "Hi"), HistoryItem(role: .assistant, text: "Hello")]
        return AskRequest.make(text: "What time is it?", history: history,
                               now: Date(timeIntervalSince1970: 1_796_264_100),
                               timeZone: TimeZone(identifier: "America/New_York")!)
    }

    private func writeBody() -> WriteRequest {
        return WriteRequest.make(op: .rewrite, tone: .polite, target: .english, text: "  Fix this.  ")
    }

    /// Sends one request of the given kind and returns the outcome, asserting main-queue delivery.
    private func send(_ endpoint: Endpoint,
                      base: URL,
                      token: String? = nil,
                      file: StaticString = #filePath,
                      line: UInt = #line) -> APIOutcome? {
        let client = makeClient()
        let done = expectation(description: "completion")
        var result: APIOutcome?
        let completion: (APIOutcome) -> Void = { outcome in
            XCTAssertTrue(Thread.isMainThread, "completion off the main queue", file: file, line: line)
            result = outcome
            done.fulfill()
        }
        switch endpoint {
        case .ask:
            client.ask(baseURL: base, body: askBody(), bearerToken: token ?? self.token, completion: completion)
        case .write:
            client.write(baseURL: base, body: writeBody(), bearerToken: token ?? self.token, completion: completion)
        }
        wait(for: [done], timeout: 5)
        return result
    }

    private func capture(_ endpoint: Endpoint, trailingSlash: Bool = false) throws -> StubURLProtocol.Captured {
        let target = stub(.http(status: 200, headers: [:], body: Data("{}".utf8)), trailingSlash: trailingSlash)
        _ = send(endpoint, base: target.base)
        return try XCTUnwrap(StubURLProtocol.captures(for: target.host).first)
    }

    private func jsonObject(_ capture: StubURLProtocol.Captured) throws -> [String: Any] {
        let data = try XCTUnwrap(capture.body)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any])
    }

    // MARK: Shared request shape

    func testBothEndpointsPostToTheV1PathWithHeaders() throws {
        for endpoint in [Endpoint.ask, .write] {
            let request = try capture(endpoint).request
            XCTAssertEqual(request.httpMethod, "POST", endpoint.path)
            XCTAssertEqual(request.url?.path, endpoint.path)
            XCTAssertNil(request.url?.query)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json", endpoint.path)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer " + token, endpoint.path)
            XCTAssertFalse(request.url?.absoluteString.contains(token) ?? true)
        }
    }

    func testTrailingSlashBaseProducesSingleSlashPaths() throws {
        for endpoint in [Endpoint.ask, .write] {
            let request = try capture(endpoint, trailingSlash: true).request
            XCTAssertEqual(request.url?.path, endpoint.path)
        }
        let base = URL(string: "https://api.example.com/prod/")!
        XCTAssertEqual(APIClient.askURL(baseURL: base).absoluteString, "https://api.example.com/prod/v1/ask")
        XCTAssertEqual(APIClient.writeURL(baseURL: base).absoluteString, "https://api.example.com/prod/v1/write")
        let bare = URL(string: "https://api.example.com")!
        XCTAssertEqual(APIClient.askURL(baseURL: bare).absoluteString, "https://api.example.com/v1/ask")
        XCTAssertEqual(APIClient.writeURL(baseURL: bare).absoluteString, "https://api.example.com/v1/write")
    }

    func testRequestsCarryTheThirtyFiveSecondTimeout() throws {
        for endpoint in [Endpoint.ask, .write] {
            XCTAssertEqual(try capture(endpoint).request.timeoutInterval, 35, endpoint.path)
        }
    }

    // MARK: Body keys

    func testAskBodyHasExactlyTheContractKeys() throws {
        let object = try jsonObject(try capture(.ask))
        XCTAssertEqual(Set(object.keys), ["text", "locale", "history", "clientNow", "timeZone"])
        XCTAssertEqual(object["text"] as? String, "What time is it?")
        XCTAssertEqual(object["locale"] as? String, "en-US")
        XCTAssertEqual(object["clientNow"] as? String, "2026-12-02T21:15:00-05:00")
        XCTAssertEqual(object["timeZone"] as? String, "America/New_York")
        let history = try XCTUnwrap(object["history"] as? [[String: String]])
        XCTAssertEqual(history, [["role": "user", "text": "Hi"], ["role": "assistant", "text": "Hello"]])
    }

    func testAskBodyEncodesEmptyHistoryAsEmptyArray() throws {
        let target = stub(.http(status: 200, headers: [:], body: Data("{}".utf8)))
        let client = makeClient()
        let done = expectation(description: "ask")
        client.ask(baseURL: target.base, body: AskRequest.make(text: "Hi", history: []), bearerToken: token) { _ in
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        let object = try jsonObject(try XCTUnwrap(StubURLProtocol.captures(for: target.host).first))
        let history = try XCTUnwrap(object["history"] as? [Any])
        XCTAssertTrue(history.isEmpty)
    }

    func testWriteBodyHasExactlyTheContractKeysAndNoClientClock() throws {
        let object = try jsonObject(try capture(.write))
        XCTAssertEqual(Set(object.keys), ["text", "op", "tone", "target", "locale"])
        XCTAssertNil(object["clientNow"])
        XCTAssertNil(object["timeZone"])
        XCTAssertEqual(object["text"] as? String, "Fix this.")
        XCTAssertEqual(object["op"] as? String, "rewrite")
        XCTAssertEqual(object["tone"] as? String, "polite")
        XCTAssertTrue(object["target"] is NSNull, "target must be present as JSON null")
        XCTAssertEqual(object["locale"] as? String, "en-US")
    }

    func testWriteTranslateSendsTargetAndNullTone() throws {
        let target = stub(.http(status: 200, headers: [:], body: Data("{}".utf8)))
        let client = makeClient()
        let done = expectation(description: "write")
        let body = WriteRequest.make(op: .translate, tone: .formal, target: .spanish, text: "Hello")
        client.write(baseURL: target.base, body: body, bearerToken: token) { _ in done.fulfill() }
        wait(for: [done], timeout: 5)
        let object = try jsonObject(try XCTUnwrap(StubURLProtocol.captures(for: target.host).first))
        XCTAssertEqual(Set(object.keys), ["text", "op", "tone", "target", "locale"])
        XCTAssertEqual(object["op"] as? String, "translate")
        XCTAssertTrue(object["tone"] is NSNull)
        XCTAssertEqual(object["target"] as? String, "es")
    }

    // MARK: Outcomes and delivery

    func testStatus413MapsToPayloadTooLarge() {
        let body = Data("{\"error\":{\"code\":\"payload-too-large\"}}".utf8)
        for endpoint in [Endpoint.ask, .write] {
            let target = stub(.http(status: 413, headers: [:], body: body))
            XCTAssertEqual(send(endpoint, base: target.base), .payloadTooLarge, endpoint.path)
        }
    }

    func testSuccessBytesPassThroughUnchanged() {
        let bytes = Data("{\"unvalidated\":true}".utf8)
        for endpoint in [Endpoint.ask, .write] {
            let target = stub(.http(status: 200, headers: [:], body: bytes))
            XCTAssertEqual(send(endpoint, base: target.base), .success(bytes), endpoint.path)
        }
    }

    func testTransportFailureIsDeliveredOnTheMainQueue() {
        for endpoint in [Endpoint.ask, .write] {
            let target = stub(.failure(URLError(.notConnectedToInternet)))
            XCTAssertEqual(send(endpoint, base: target.base), .retryable(.network), endpoint.path)
        }
    }
}
