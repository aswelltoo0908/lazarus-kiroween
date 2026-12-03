// APIClient tests (task 8.2). docs/api-contract.md v1 §1, §3, §6.1, §6.3, §9.
// Requirements 2.7, 5.1–5.6, 10.1–10.9, 12.3, 12.8–12.11.
//
// Requests go through `StubURLProtocol`. Each test registers its reply under a unique host,
// so stub state never leaks between tests or test classes running in the same process.
// Tokens are synthetic.
import Foundation
import XCTest
@testable import LazarusKit

// MARK: - URLProtocol stub

final class StubURLProtocol: URLProtocol {

    enum Reply {
        case http(status: Int, headers: [String: String], body: Data)
        case failure(URLError)
        /// Never answers, so only the session timeout can end the request.
        case hang
    }

    struct Captured {
        let request: URLRequest
        let body: Data?
    }

    private static let lock = NSLock()
    private static var replies: [String: Reply] = [:]
    private static var captured: [String: [Captured]] = [:]

    /// Registers a reply for `https://<unique host>` and returns that host.
    static func register(_ reply: Reply) -> String {
        let host = "stub-" + UUID().uuidString.lowercased() + ".example.test"
        lock.lock()
        replies[host] = reply
        captured[host] = []
        lock.unlock()
        return host
    }

    static func unregister(_ host: String) {
        lock.lock()
        replies[host] = nil
        captured[host] = nil
        lock.unlock()
    }

    static func captures(for host: String) -> [Captured] {
        lock.lock()
        defer { lock.unlock() }
        return captured[host] ?? []
    }

    private static func reply(for host: String?, capturing capture: Captured) -> Reply? {
        lock.lock()
        defer { lock.unlock() }
        guard let host = host, let reply = replies[host] else { return nil }
        captured[host, default: []].append(capture)
        return reply
    }

    /// Inside a URLProtocol, `httpBody` is usually nil and the body arrives as a stream.
    private static func readBody(of request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let size = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: size)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    override class func canInit(with request: URLRequest) -> Bool {
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        return request
    }

    override func startLoading() {
        let capture = Captured(request: request, body: StubURLProtocol.readBody(of: request))
        guard let reply = StubURLProtocol.reply(for: request.url?.host, capturing: capture) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        switch reply {
        case let .http(status, headers, body):
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: status,
                                                 httpVersion: "HTTP/1.1", headerFields: headers) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        case let .failure(error):
            client?.urlProtocol(self, didFailWithError: error)
        case .hang:
            break
        }
    }

    override func stopLoading() {}
}

// MARK: - Tests

final class APIClientTests: XCTestCase {

    private let deviceToken = "dev_00000000-0000-4000-8000-000000000000"
    private let judgeCode = "LAZARUS-JUDGE-TEST-0000"
    private var hosts: [String] = []

    override func tearDown() {
        hosts.forEach(StubURLProtocol.unregister)
        hosts = []
        super.tearDown()
    }

    // MARK: Helpers

    private func stubConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return config
    }

    private func makeClient(timeout: TimeInterval = APIClient.defaultTimeout) -> APIClient {
        return APIClient(configuration: stubConfiguration(), timeout: timeout)
    }

    /// Registers a reply and returns its base URL (with a trailing slash when asked).
    private func stub(_ reply: StubURLProtocol.Reply, trailingSlash: Bool = false) -> (host: String, base: URL) {
        let host = StubURLProtocol.register(reply)
        hosts.append(host)
        let base = URL(string: "https://" + host + (trailingSlash ? "/" : ""))!
        return (host, base)
    }

    private func errorBody(_ code: String, retryable: Bool = false) -> Data {
        let json = """
        { "requestId": "req_test0001", "error": { "code": "\(code)", "message": "Synthetic message.", "retryable": \(retryable) } }
        """
        return Data(json.utf8)
    }

    private func sampleRequest() -> ExplainImageRequest {
        return APIClient.makeExplainRequest(jpeg: Data([0xFF, 0xD8, 0xFF, 0xE0]),
                                            now: Date(timeIntervalSince1970: 1_796_264_100),
                                            timeZone: TimeZone(identifier: "America/New_York")!)
    }

    /// Runs `explainImage` against a stubbed reply and returns the outcome, asserting
    /// main-queue delivery (5.6).
    private func explain(_ reply: StubURLProtocol.Reply,
                         token: String? = nil,
                         file: StaticString = #filePath,
                         line: UInt = #line) -> APIOutcome? {
        let client = makeClient()
        let target = stub(reply)
        let done = expectation(description: "explainImage completion")
        var result: APIOutcome?
        client.explainImage(baseURL: target.base, body: sampleRequest(),
                            bearerToken: token ?? deviceToken) { outcome in
            XCTAssertTrue(Thread.isMainThread, "completion off the main queue", file: file, line: line)
            result = outcome
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        return result
    }

    private func health(_ reply: StubURLProtocol.Reply,
                        file: StaticString = #filePath,
                        line: UInt = #line) -> HealthStatus? {
        let client = makeClient()
        let target = stub(reply)
        let done = expectation(description: "health completion")
        var result: HealthStatus?
        client.health(baseURL: target.base) { status in
            XCTAssertTrue(Thread.isMainThread, "completion off the main queue", file: file, line: line)
            result = status
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        return result
    }

    private func http(_ status: Int, headers: [String: String] = [:], body: Data = Data()) -> StubURLProtocol.Reply {
        return .http(status: status, headers: headers, body: body)
    }

    private func healthBody(_ json: String) -> StubURLProtocol.Reply {
        return http(200, headers: ["Content-Type": "application/json"], body: Data(json.utf8))
    }

    // MARK: Session configuration (5.5)

    func testDefaultSessionUsesThirtyFiveSecondRequestAndResourceTimeouts() {
        let client = APIClient()
        XCTAssertEqual(APIClient.defaultTimeout, 35)
        XCTAssertEqual(client.sessionConfiguration.timeoutIntervalForRequest, 35)
        XCTAssertEqual(client.sessionConfiguration.timeoutIntervalForResource, 35)
    }

    func testCustomTimeoutAppliesToBothValuesWithoutMutatingCallerConfiguration() {
        let config = stubConfiguration()
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 600
        let client = APIClient(configuration: config, timeout: 7)
        XCTAssertEqual(client.sessionConfiguration.timeoutIntervalForRequest, 7)
        XCTAssertEqual(client.sessionConfiguration.timeoutIntervalForResource, 7)
        XCTAssertEqual(config.timeoutIntervalForRequest, 60)
        XCTAssertEqual(config.timeoutIntervalForResource, 600)
    }

    func testRequestsCarryTheThirtyFiveSecondTimeout() {
        let target = stub(http(200, body: Data("{}".utf8)))
        let client = makeClient()
        let first = expectation(description: "explain")
        let second = expectation(description: "health")
        client.explainImage(baseURL: target.base, body: sampleRequest(), bearerToken: deviceToken) { _ in
            first.fulfill()
        }
        client.health(baseURL: target.base) { _ in second.fulfill() }
        wait(for: [first, second], timeout: 5)
        let captured = StubURLProtocol.captures(for: target.host)
        XCTAssertEqual(captured.count, 2)
        for capture in captured {
            XCTAssertEqual(capture.request.timeoutInterval, 35)
        }
    }

    func testHungRequestEndsAsNetworkRetryWhenTheSessionTimeoutExpires() {
        let client = makeClient(timeout: 1)
        let target = stub(.hang)
        let done = expectation(description: "timeout")
        var result: APIOutcome?
        client.explainImage(baseURL: target.base, body: sampleRequest(), bearerToken: deviceToken) { outcome in
            XCTAssertTrue(Thread.isMainThread)
            result = outcome
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        XCTAssertEqual(result, .retryable(.network))
    }

    // MARK: explain-image request shape (2.7, 5.1–5.4)

    func testExplainImageSendsPostWithHeadersAndContractBody() throws {
        // These bytes encode to "+/+//9j/4A==", which uses both standard-alphabet symbols.
        let jpeg = Data([0xFB, 0xFF, 0xBF, 0xFF, 0xD8, 0xFF, 0xE0])
        let zone = TimeZone(identifier: "America/New_York")!
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-03T02:15:00Z"))
        let body = APIClient.makeExplainRequest(jpeg: jpeg, now: now, timeZone: zone)

        let target = stub(http(200, body: Data("{}".utf8)))
        let client = makeClient()
        let done = expectation(description: "explain")
        client.explainImage(baseURL: target.base, body: body, bearerToken: deviceToken) { outcome in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(outcome, .success(Data("{}".utf8)))
            done.fulfill()
        }
        wait(for: [done], timeout: 5)

        let capture = try XCTUnwrap(StubURLProtocol.captures(for: target.host).first)
        let request = capture.request
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/v1/explain-image")
        XCTAssertNil(request.url?.query)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer " + deviceToken)

        let bodyData = try XCTUnwrap(capture.body)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: bodyData, options: []) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["imageBase64", "question", "locale", "clientNow", "timeZone"])

        let base64 = try XCTUnwrap(object["imageBase64"] as? String)
        XCTAssertEqual(base64, jpeg.base64EncodedString())
        XCTAssertEqual(base64, "+/+//9j/4A==")
        XCTAssertFalse(base64.hasPrefix("data:"))
        XCTAssertEqual(Data(base64Encoded: base64), jpeg)

        XCTAssertTrue(object["question"] is NSNull, "question must be present as JSON null")
        XCTAssertEqual(object["locale"] as? String, "en-US")
        XCTAssertEqual(object["clientNow"] as? String, "2026-12-02T21:15:00-05:00")
        XCTAssertEqual(object["timeZone"] as? String, "America/New_York")
    }

    func testBackendURLWithTrailingSlashProducesSingleSlashPaths() throws {
        let target = stub(http(200, body: Data("{}".utf8)), trailingSlash: true)
        XCTAssertTrue(target.base.absoluteString.hasSuffix("/"))
        XCTAssertEqual(APIClient.explainImageURL(baseURL: target.base).absoluteString,
                       "https://\(target.host)/v1/explain-image")
        XCTAssertEqual(APIClient.healthURL(baseURL: target.base).absoluteString,
                       "https://\(target.host)/v1/health")

        // A pasted Backend_URL with spaces and a trailing slash, end to end through the stub.
        let base = try XCTUnwrap(APIClient.validBackendURL("  https://\(target.host)/  "))
        let client = makeClient()
        let first = expectation(description: "explain")
        let second = expectation(description: "health")
        client.explainImage(baseURL: base, body: sampleRequest(), bearerToken: deviceToken) { _ in first.fulfill() }
        client.health(baseURL: base) { _ in second.fulfill() }
        wait(for: [first, second], timeout: 5)
        let paths = Set(StubURLProtocol.captures(for: target.host).compactMap { $0.request.url?.path })
        XCTAssertEqual(paths, ["/v1/explain-image", "/v1/health"])
    }

    func testBackendURLWithPathPrefixKeepsThePrefix() {
        let base = URL(string: "https://api.example.com/prod/")!
        XCTAssertEqual(APIClient.healthURL(baseURL: base).absoluteString, "https://api.example.com/prod/v1/health")
        XCTAssertEqual(APIClient.explainImageURL(baseURL: base).absoluteString,
                       "https://api.example.com/prod/v1/explain-image")
    }

    func testBearerTokenIsOnlyInAuthorizationHeader() throws {
        for token in [deviceToken, judgeCode] {
            let target = stub(http(200, body: Data("{}".utf8)))
            let client = makeClient()
            let done = expectation(description: "explain \(token)")
            client.explainImage(baseURL: target.base, body: sampleRequest(), bearerToken: token) { _ in done.fulfill() }
            wait(for: [done], timeout: 5)

            let capture = try XCTUnwrap(StubURLProtocol.captures(for: target.host).first)
            XCTAssertEqual(capture.request.value(forHTTPHeaderField: "Authorization"), "Bearer " + token)
            let url = try XCTUnwrap(capture.request.url?.absoluteString)
            XCTAssertFalse(url.contains(token))
            XCTAssertNil(capture.request.url?.query)
            let body = try XCTUnwrap(capture.body)
            XCTAssertNil(String(data: body, encoding: .utf8)?.range(of: token), "token leaked into the body")
            for (name, value) in capture.request.allHTTPHeaderFields ?? [:] where name.lowercased() != "authorization" {
                XCTAssertFalse(value.contains(token), "token leaked into header \(name)")
            }
        }
    }

    // MARK: clientNow (5.4, §3)

    func testClientNowUsesNumericOffsetsForTheGivenZone() throws {
        let iso = ISO8601DateFormatter()
        let winter = try XCTUnwrap(iso.date(from: "2026-12-03T02:15:00Z"))
        let summer = try XCTUnwrap(iso.date(from: "2026-07-01T12:00:00Z"))
        XCTAssertEqual(APIClient.clientNowString(winter, timeZone: TimeZone(identifier: "America/New_York")!),
                       "2026-12-02T21:15:00-05:00")
        XCTAssertEqual(APIClient.clientNowString(summer, timeZone: TimeZone(identifier: "America/New_York")!),
                       "2026-07-01T08:00:00-04:00")
        XCTAssertEqual(APIClient.clientNowString(winter, timeZone: TimeZone(identifier: "Asia/Kolkata")!),
                       "2026-12-03T07:45:00+05:30")
        XCTAssertEqual(APIClient.clientNowString(winter, timeZone: TimeZone(identifier: "UTC")!),
                       "2026-12-03T02:15:00+00:00")
    }

    func testClientNowAlwaysMatchesTheOffsetPattern() throws {
        let pattern = try NSRegularExpression(pattern: "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}[+-]\\d{2}:\\d{2}$")
        let zones = ["America/New_York", "America/Los_Angeles", "Europe/London", "Asia/Shanghai",
                     "Asia/Kathmandu", "Pacific/Chatham", "UTC"].compactMap(TimeZone.init(identifier:)) + [TimeZone.current]
        for zone in zones {
            let request = APIClient.makeExplainRequest(jpeg: Data([0xFF]), now: Date(), timeZone: zone)
            let range = NSRange(request.clientNow.startIndex..., in: request.clientNow)
            XCTAssertEqual(pattern.numberOfMatches(in: request.clientNow, options: [], range: range), 1,
                           "\(zone.identifier): \(request.clientNow)")
            XCTAssertEqual(request.timeZone, zone.identifier)
            XCTAssertNil(request.question)
            XCTAssertEqual(request.locale, "en-US")
        }
    }

    // MARK: Status mapping through the stub (10.1–10.9)

    func testTransportErrorsMapToNetworkRetry() {
        XCTAssertEqual(explain(.failure(URLError(.notConnectedToInternet))), .retryable(.network))
        XCTAssertEqual(explain(.failure(URLError(.timedOut))), .retryable(.network))
    }

    func testSuccessReturnsTheRawBodyBytes() {
        let body = Data("{\"not\":\"validated here\"}".utf8)
        XCTAssertEqual(explain(http(200, body: body)), .success(body))
    }

    func testServerErrorsMapToServerRetry() {
        let cases: [(Int, String)] = [(500, "internal"), (502, "generation-failed"),
                                      (503, "upstream-unavailable"), (504, "timeout")]
        for (status, code) in cases {
            XCTAssertEqual(explain(http(status, body: errorBody(code, retryable: true))), .retryable(.server),
                           "HTTP \(status)")
        }
    }

    func testRateLimitedReadsRetryAfter() {
        let body = errorBody("rate-limited", retryable: true)
        XCTAssertEqual(explain(http(429, headers: ["Retry-After": "30"], body: body)), .rateLimited(retryAfter: 30))
        XCTAssertEqual(explain(http(429, headers: ["retry-after": "30"], body: body)), .rateLimited(retryAfter: 30),
                       "lowercase header name")
        XCTAssertEqual(explain(http(429, headers: ["Retry-After": "0"], body: body)), .rateLimited(retryAfter: 0))
        XCTAssertEqual(explain(http(429, body: body)), .rateLimited(retryAfter: nil), "missing header")
        XCTAssertEqual(explain(http(429, headers: ["Retry-After": "-1"], body: body)), .rateLimited(retryAfter: nil))
        XCTAssertEqual(explain(http(429, headers: ["Retry-After": "abc"], body: body)), .rateLimited(retryAfter: nil))
    }

    func testOther429CodesMapToTheirOwnOutcomes() {
        let headers = ["Retry-After": "3600"]
        XCTAssertEqual(explain(http(429, headers: headers, body: errorBody("quota-exceeded"))), .quotaExceeded)
        XCTAssertEqual(explain(http(429, headers: headers, body: errorBody("global-cap-reached"))), .globalCapReached)
        XCTAssertEqual(explain(http(429, headers: headers, body: errorBody("slow-down"))), .genericError)
        XCTAssertEqual(explain(http(429, headers: headers, body: Data("not json".utf8))), .genericError)
        XCTAssertEqual(explain(http(429, headers: headers)), .genericError)
    }

    func testClientErrorStatuses() {
        XCTAssertEqual(explain(http(413, body: errorBody("payload-too-large"))), .payloadTooLarge)
        XCTAssertEqual(explain(http(401, body: errorBody("unauthorized")), token: judgeCode), .unauthorized)
        XCTAssertEqual(explain(http(401)), .unauthorized)
        XCTAssertEqual(explain(http(400, body: errorBody("invalid-request"))), .genericError)
        XCTAssertEqual(explain(http(400, body: errorBody("unsupported-locale"))), .genericError)
        XCTAssertEqual(explain(http(404)), .genericError)
        XCTAssertEqual(explain(http(418, body: Data("<html></html>".utf8))), .genericError)
    }

    // MARK: Pure mapping helpers

    func testPureStatusTable() {
        let body = Data("{}".utf8)
        XCTAssertEqual(APIClient.outcome(statusCode: 200, errorCode: nil, retryAfter: nil, body: body), .success(body))
        for status in [500, 502, 503, 504] {
            XCTAssertEqual(APIClient.outcome(statusCode: status, errorCode: nil, retryAfter: nil, body: body),
                           .retryable(.server))
        }
        XCTAssertEqual(APIClient.outcome(statusCode: 429, errorCode: "rate-limited", retryAfter: "30", body: body),
                       .rateLimited(retryAfter: 30))
        for header in [nil, "-1", "abc"] as [String?] {
            XCTAssertEqual(APIClient.outcome(statusCode: 429, errorCode: "rate-limited", retryAfter: header, body: body),
                           .rateLimited(retryAfter: nil), "\(String(describing: header))")
        }
        XCTAssertEqual(APIClient.outcome(statusCode: 429, errorCode: "quota-exceeded", retryAfter: "60", body: body),
                       .quotaExceeded)
        XCTAssertEqual(APIClient.outcome(statusCode: 429, errorCode: "global-cap-reached", retryAfter: "60", body: body),
                       .globalCapReached)
        XCTAssertEqual(APIClient.outcome(statusCode: 429, errorCode: nil, retryAfter: "60", body: body), .genericError)
        XCTAssertEqual(APIClient.outcome(statusCode: 413, errorCode: nil, retryAfter: nil, body: body), .payloadTooLarge)
        XCTAssertEqual(APIClient.outcome(statusCode: 401, errorCode: nil, retryAfter: nil, body: body), .unauthorized)
        for status in [400, 403, 404, 418, 501, 302, 201] {
            XCTAssertEqual(APIClient.outcome(statusCode: status, errorCode: nil, retryAfter: nil, body: body),
                           .genericError, "HTTP \(status)")
        }
    }

    func testOutcomeWithoutHTTPResponseIsNetworkRetry() {
        let url = URL(string: "https://api.example.com/v1/explain-image")!
        let plain = URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
        XCTAssertEqual(APIClient.outcome(data: Data(), response: plain, error: nil), .retryable(.network))
        XCTAssertEqual(APIClient.outcome(data: nil, response: nil, error: nil), .retryable(.network))
        XCTAssertEqual(APIClient.outcome(data: nil, response: nil, error: URLError(.timedOut)), .retryable(.network))
    }

    func testParseRetryAfter() {
        XCTAssertNil(APIClient.parseRetryAfter(nil))
        XCTAssertNil(APIClient.parseRetryAfter(""))
        XCTAssertNil(APIClient.parseRetryAfter("-1"))
        XCTAssertNil(APIClient.parseRetryAfter("abc"))
        XCTAssertNil(APIClient.parseRetryAfter("1.5"))
        XCTAssertNil(APIClient.parseRetryAfter("+30"))
        XCTAssertNil(APIClient.parseRetryAfter("Wed, 02 Dec 2026 22:42:00 GMT"))
        XCTAssertNil(APIClient.parseRetryAfter("99999999999999999999999"))
        XCTAssertEqual(APIClient.parseRetryAfter("30"), 30)
        XCTAssertEqual(APIClient.parseRetryAfter(" 30 "), 30)
        XCTAssertEqual(APIClient.parseRetryAfter("0"), 0)
    }

    func testRetryAfterHeaderNameIsCaseInsensitive() {
        XCTAssertEqual(APIClient.retryAfterHeader(in: ["retry-after": "30"]), "30")
        XCTAssertEqual(APIClient.retryAfterHeader(in: ["RETRY-AFTER": "5"]), "5")
        XCTAssertEqual(APIClient.retryAfterHeader(in: ["Retry-After": NSNumber(value: 12)]), "12")
        XCTAssertNil(APIClient.retryAfterHeader(in: ["Content-Type": "application/json"]))
    }

    func testErrorCodeReadsTheSection9Envelope() {
        XCTAssertEqual(APIClient.errorCode(from: errorBody("rate-limited")), "rate-limited")
        XCTAssertNil(APIClient.errorCode(from: nil))
        XCTAssertNil(APIClient.errorCode(from: Data()))
        XCTAssertNil(APIClient.errorCode(from: Data("[]".utf8)))
        XCTAssertNil(APIClient.errorCode(from: Data("{\"code\":\"rate-limited\"}".utf8)))
        XCTAssertNil(APIClient.errorCode(from: Data("{\"error\":{\"code\":429}}".utf8)))
    }

    // MARK: Health (12.8–12.11)

    func testHealthSendsGetWithoutAuthorization() throws {
        let target = stub(healthBody("{\"status\":\"ok\",\"apiVersion\":\"v1\"}"), trailingSlash: true)
        let client = makeClient()
        let done = expectation(description: "health")
        client.health(baseURL: target.base) { status in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(status, HealthStatus(state: .ok, apiVersion: "v1"))
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        let request = try XCTUnwrap(StubURLProtocol.captures(for: target.host).first).request
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/v1/health")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertFalse((request.allHTTPHeaderFields ?? [:]).keys.contains { $0.lowercased() == "authorization" })
    }

    func testHealthMappingThroughTheStub() {
        let ok = "{ \"requestId\": \"req_abc123\", \"status\": \"ok\", \"apiVersion\": \"v1\", \"build\": \"47ff508\", \"time\": \"2026-12-02T22:42:00Z\" }"
        XCTAssertEqual(health(healthBody(ok)), HealthStatus(state: .ok, apiVersion: "v1"))
        XCTAssertEqual(health(healthBody("{\"status\":\"degraded\",\"apiVersion\":\"v1\"}")),
                       HealthStatus(state: .degraded, apiVersion: "v1"))
        XCTAssertEqual(health(healthBody("{\"status\":\"ok\",\"apiVersion\":1}")),
                       HealthStatus(state: .unusable, apiVersion: nil))
        XCTAssertEqual(health(http(503, body: Data(ok.utf8))), HealthStatus(state: .unusable, apiVersion: nil))
        XCTAssertEqual(health(healthBody("<html>ok</html>")), HealthStatus(state: .unusable, apiVersion: nil))
        XCTAssertEqual(health(healthBody("[{\"status\":\"ok\",\"apiVersion\":\"v1\"}]")),
                       HealthStatus(state: .unusable, apiVersion: nil))
        XCTAssertEqual(health(.failure(URLError(.notConnectedToInternet))),
                       HealthStatus(state: .unusable, apiVersion: nil))
        XCTAssertEqual(health(.failure(URLError(.timedOut))), HealthStatus(state: .unusable, apiVersion: nil))
    }

    func testPureHealthMapping() {
        func status(_ json: String, code: Int = 200) -> HealthStatus {
            return APIClient.healthStatus(statusCode: code, body: Data(json.utf8))
        }
        let unusable = HealthStatus(state: .unusable, apiVersion: nil)
        XCTAssertEqual(status("{\"status\":\"ok\",\"apiVersion\":\"v1\"}"), HealthStatus(state: .ok, apiVersion: "v1"))
        XCTAssertEqual(status("{\"status\":\"ok\"}"), unusable)
        XCTAssertEqual(status("{\"status\":\"ok\",\"apiVersion\":null}"), unusable)
        XCTAssertEqual(status("{\"status\":\"degraded\"}"), HealthStatus(state: .degraded, apiVersion: nil))
        XCTAssertEqual(status("{\"status\":\"degraded\",\"apiVersion\":2}"), HealthStatus(state: .degraded, apiVersion: nil))
        XCTAssertEqual(status("{\"status\":\"down\",\"apiVersion\":\"v1\"}"), unusable)
        XCTAssertEqual(status("{\"status\":\"OK\",\"apiVersion\":\"v1\"}"), unusable)
        XCTAssertEqual(status("{\"apiVersion\":\"v1\"}"), unusable)
        XCTAssertEqual(status("\"ok\""), unusable)
        XCTAssertEqual(status("{\"status\":\"ok\",\"apiVersion\":\"v1\"}", code: 204), unusable)
        XCTAssertEqual(APIClient.healthStatus(statusCode: 200, body: nil), unusable)
        XCTAssertEqual(APIClient.healthStatus(statusCode: 200, body: Data()), unusable)

        let url = URL(string: "https://api.example.com/v1/health")!
        let plain = URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
        XCTAssertEqual(APIClient.healthStatus(data: Data("{\"status\":\"ok\",\"apiVersion\":\"v1\"}".utf8),
                                              response: plain, error: nil), unusable)
    }

    // MARK: Backend_URL validation (12.3)

    func testValidBackendURL() {
        XCTAssertEqual(APIClient.validBackendURL("https://api.example.com")?.absoluteString, "https://api.example.com")
        XCTAssertEqual(APIClient.validBackendURL("  https://api.example.com/  ")?.absoluteString,
                       "https://api.example.com/")
        XCTAssertEqual(APIClient.validBackendURL("\nhttps://api.example.com/prod\t")?.host, "api.example.com")
        XCTAssertEqual(APIClient.validBackendURL("https://api.example.com:8443")?.port, 8443)

        XCTAssertNil(APIClient.validBackendURL("http://api.example.com"))
        XCTAssertNil(APIClient.validBackendURL("https://"))
        XCTAssertNil(APIClient.validBackendURL("api.example.com"))
        XCTAssertNil(APIClient.validBackendURL(""))
        XCTAssertNil(APIClient.validBackendURL("   "))
        XCTAssertNil(APIClient.validBackendURL("ftp://x"))
        XCTAssertNil(APIClient.validBackendURL("https:api.example.com"))
        XCTAssertNil(APIClient.validBackendURL("https:///v1"))
        XCTAssertNil(APIClient.validBackendURL("https://api.example .com"))
        XCTAssertNil(APIClient.validBackendURL("https:// api.example.com"))
    }

    /// URL schemes are case-insensitive (RFC 3986 §3.1), so an upper-case scheme is accepted.
    func testUppercaseSchemeIsAccepted() {
        let url = APIClient.validBackendURL("HTTPS://api.example.com")
        XCTAssertNotNil(url)
        XCTAssertEqual(url?.host, "api.example.com")
        XCTAssertEqual(url?.scheme?.lowercased(), "https")
    }
}
