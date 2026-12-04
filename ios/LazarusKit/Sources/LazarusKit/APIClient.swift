// API_Client: `GET /v1/health` and `POST /v1/explain-image` (docs/api-contract.md v1, §1, §2,
// §3, §6.1, §6.3, §9). Requirements 2.7, 5.1–5.6, 10.1, 10.2, 10.4–10.9, 12.3, 12.8–12.11.
//
// iOS 12 rules: `URLSession.dataTask(with:completionHandler:)`, completions on
// `DispatchQueue.main.async`, and headers read through `allHeaderFields` because
// `HTTPURLResponse.value(forHTTPHeaderField:)` is iOS 13+.
//
// The bearer token goes only into the `Authorization` header. Nothing in this file logs
// tokens, request bodies, or response bodies (2.7).
import Foundation

public final class APIClient {

    /// Contract client timeout in seconds (§1, Requirement 5.5).
    public static let defaultTimeout: TimeInterval = 35

    private let session: URLSession

    /// - Parameters:
    ///   - configuration: Defaults to `.ephemeral`, which keeps responses out of the on-disk
    ///     URL cache. Tests pass a configuration whose `protocolClasses` holds a `URLProtocol` stub.
    ///   - timeout: Applied to both `timeoutIntervalForRequest` and `timeoutIntervalForResource`,
    ///     so it bounds the total time of a request, including a slow upload (5.5).
    public init(configuration: URLSessionConfiguration = .ephemeral,
                timeout: TimeInterval = APIClient.defaultTimeout) {
        // Copy so the caller's configuration object is not mutated.
        let config = (configuration.copy() as? URLSessionConfiguration) ?? configuration
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        self.session = URLSession(configuration: config)
    }

    deinit {
        // Lets in-flight requests finish and deliver their completions, then releases the session.
        session.finishTasksAndInvalidate()
    }

    /// A copy of the configuration the session uses.
    public var sessionConfiguration: URLSessionConfiguration {
        return session.configuration
    }

    // MARK: - Endpoints

    /// `GET <baseURL>/v1/health` with no `Authorization` header (12.8). Not counted toward quota.
    public func health(baseURL: URL, completion: @escaping (HealthStatus) -> Void) {
        var request = URLRequest(url: APIClient.healthURL(baseURL: baseURL))
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = session.configuration.timeoutIntervalForRequest

        let task = session.dataTask(with: request) { data, response, error in
            let status = APIClient.healthStatus(data: data, response: response, error: error)
            DispatchQueue.main.async {
                completion(status)
            }
        }
        task.resume()
    }

    /// `POST <baseURL>/v1/explain-image` with `Authorization: Bearer <token>` (2.7, 5.1).
    public func explainImage(baseURL: URL,
                             body: ExplainImageRequest,
                             bearerToken: String,
                             completion: @escaping (APIOutcome) -> Void) {
        let bodyData: Data
        do {
            bodyData = try JSONEncoder().encode(body)
        } catch {
            DispatchQueue.main.async {
                completion(.genericError)
            }
            return
        }

        var request = URLRequest(url: APIClient.explainImageURL(baseURL: baseURL))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + bearerToken, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = session.configuration.timeoutIntervalForRequest
        request.httpBody = bodyData

        let task = session.dataTask(with: request) { data, response, error in
            let outcome = APIClient.outcome(data: data, response: response, error: error)
            DispatchQueue.main.async {
                completion(outcome)
            }
        }
        task.resume()
    }

    /// `POST <baseURL>/v1/ask` with `Authorization: Bearer <token>` (6.1, 6.3, 6.5).
    public func ask(baseURL: URL,
                    body: AskRequest,
                    bearerToken: String,
                    completion: @escaping (APIOutcome) -> Void) {
        postJSON(url: APIClient.askURL(baseURL: baseURL),
                 body: body,
                 bearerToken: bearerToken,
                 completion: completion)
    }

    /// `POST <baseURL>/v1/write` with `Authorization: Bearer <token>` (11.1).
    public func write(baseURL: URL,
                      body: WriteRequest,
                      bearerToken: String,
                      completion: @escaping (APIOutcome) -> Void) {
        postJSON(url: APIClient.writeURL(baseURL: baseURL),
                 body: body,
                 bearerToken: bearerToken,
                 completion: completion)
    }

    /// `POST <baseURL>/v1/turn` with `Authorization: Bearer <token>` (V6 Omnibar unified turn).
    public func turn(baseURL: URL,
                     bodyData: Data,
                     bearerToken: String,
                     completion: @escaping (APIOutcome) -> Void) {
        var request = URLRequest(url: APIClient.turnURL(baseURL: baseURL))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + bearerToken, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = session.configuration.timeoutIntervalForRequest
        request.httpBody = bodyData

        let task = session.dataTask(with: request) { data, response, error in
            let outcome = APIClient.outcome(data: data, response: response, error: error)
            DispatchQueue.main.async {
                completion(outcome)
            }
        }
        task.resume()
    }

    /// Shared by `ask` and `write`; mirrors `explainImage`.
    private func postJSON<Body: Encodable>(url: URL,
                                           body: Body,
                                           bearerToken: String,
                                           completion: @escaping (APIOutcome) -> Void) {
        let bodyData: Data
        do {
            bodyData = try JSONEncoder().encode(body)
        } catch {
            DispatchQueue.main.async {
                completion(.genericError)
            }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + bearerToken, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = session.configuration.timeoutIntervalForRequest
        request.httpBody = bodyData

        let task = session.dataTask(with: request) { data, response, error in
            let outcome = APIClient.outcome(data: data, response: response, error: error)
            DispatchQueue.main.async {
                completion(outcome)
            }
        }
        task.resume()
    }

    // MARK: - URLs

    /// `<baseURL>/v1/ask`.
    public static func askURL(baseURL: URL) -> URL {
        return baseURL.appendingPathComponent("v1").appendingPathComponent("ask")
    }

    /// `<baseURL>/v1/write`.
    public static func writeURL(baseURL: URL) -> URL {
        return baseURL.appendingPathComponent("v1").appendingPathComponent("write")
    }

    /// `<baseURL>/v1/turn`.
    public static func turnURL(baseURL: URL) -> URL {
        return baseURL.appendingPathComponent("v1").appendingPathComponent("turn")
    }

    /// `<baseURL>/v1/health`. `appendingPathComponent` handles a trailing slash on `baseURL`.
    public static func healthURL(baseURL: URL) -> URL {
        return baseURL.appendingPathComponent("v1").appendingPathComponent("health")
    }

    /// `<baseURL>/v1/explain-image`.
    public static func explainImageURL(baseURL: URL) -> URL {
        return baseURL.appendingPathComponent("v1").appendingPathComponent("explain-image")
    }

    /// The Backend_URL rule (12.3): trim leading and trailing whitespace, then require scheme
    /// `https` and a non-empty host. Returns nil when the text does not qualify. Text with
    /// whitespace or control characters inside it is also rejected, so it is never silently
    /// percent-encoded into a different host.
    public static func validBackendURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              trimmed.rangeOfCharacter(from: .controlCharacters) == nil,
              let url = URL(string: trimmed),
              let scheme = url.scheme, scheme.lowercased() == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    // MARK: - Request body

    /// Builds the §6.3 body: standard base64 without a `data:` prefix (5.2), optional trimmed
    /// `question` (nil when absent or blank) and `locale` `"en-US"` (5.3), `clientNow` with a
    /// numeric offset and the IANA `timeZone` (5.4).
    public static func makeExplainRequest(jpeg: Data,
                                          question: String? = nil,
                                          now: Date = Date(),
                                          timeZone: TimeZone = .current) -> ExplainImageRequest {
        let trimmed = question?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanQuestion: String?
        if let q = trimmed, !q.isEmpty {
            cleanQuestion = ClippedText.clip(q, limit: 1000)
        } else {
            cleanQuestion = nil
        }
        return ExplainImageRequest(imageBase64: jpeg.base64EncodedString(),
                                   question: cleanQuestion,
                                   locale: "en-US",
                                   clientNow: clientNowString(now, timeZone: timeZone),
                                   timeZone: timeZone.identifier)
    }

    /// Builds the §6.2 body: `text` clipped to 1,000 UTF-16 code units (6.2), `locale` `"en-US"`,
    /// `history` as given, `clientNow` and `timeZone` as in `makeExplainRequest`.
    public static func makeAskRequest(text: String,
                                      history: [HistoryItem],
                                      now: Date = Date(),
                                      timeZone: TimeZone = .current) -> AskRequest {
        return AskRequest.make(text: text, history: history, now: now, timeZone: timeZone)
    }

    /// ISO 8601 with a numeric UTC offset, for example `2026-12-02T21:15:00-05:00` (§3).
    /// UTC is written as `+00:00`. Locale-independent: `en_US_POSIX` with a Gregorian calendar.
    public static func clientNowString(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssxxx"
        return formatter.string(from: date)
    }

    // MARK: - Explain-image status mapping (§9, Requirement 10)

    /// Maps a `dataTask` result to an outcome. A transport error, including the client
    /// timeout, or a response that is not HTTP is `.retryable(.network)` (10.1).
    public static func outcome(data: Data?, response: URLResponse?, error: Error?) -> APIOutcome {
        if error != nil {
            return .retryable(.network)
        }
        guard let http = response as? HTTPURLResponse else {
            return .retryable(.network)
        }
        let body = data ?? Data()
        return outcome(statusCode: http.statusCode,
                       errorCode: errorCode(from: body),
                       retryAfter: retryAfterHeader(in: http.allHeaderFields),
                       body: body)
    }

    /// Pure mapping from HTTP status, the §9 `error.code`, and the raw `Retry-After` header
    /// value. `200` returns the raw bytes for the Response_Validator.
    public static func outcome(statusCode: Int,
                               errorCode: String?,
                               retryAfter: String?,
                               body: Data) -> APIOutcome {
        switch statusCode {
        case 200:
            return .success(body)
        case 500, 502, 503, 504:
            return .retryable(.server)                                 // 10.2
        case 429:
            switch errorCode {
            case "rate-limited"?:
                return .rateLimited(retryAfter: parseRetryAfter(retryAfter)) // 10.4
            case "quota-exceeded"?:
                return .quotaExceeded                                  // 10.5
            case "global-cap-reached"?:
                return .globalCapReached                               // 10.6
            default:
                return .genericError                                   // 10.9
            }
        case 413:
            return .payloadTooLarge                                    // 10.7
        case 401:
            return .unauthorized                                       // 10.8, 10.9
        default:
            return .genericError                                       // 400 and the rest (10.9)
        }
    }

    /// `error.code` from a §9 error body, or nil when the body does not have that shape.
    public static func errorCode(from body: Data?) -> String? {
        guard let body = body, !body.isEmpty,
              let object = (try? JSONSerialization.jsonObject(with: body, options: [])) as? [String: Any],
              let error = object["error"] as? [String: Any],
              let code = error["code"] as? String else {
            return nil
        }
        return code
    }

    /// The `Retry-After` value from `allHeaderFields`, matching the header name
    /// case-insensitively.
    public static func retryAfterHeader(in headers: [AnyHashable: Any]) -> String? {
        for (key, value) in headers {
            guard let name = key as? String,
                  name.caseInsensitiveCompare("Retry-After") == .orderedSame else {
                continue
            }
            if let text = value as? String {
                return text
            }
            if let number = value as? NSNumber {
                return number.stringValue
            }
        }
        return nil
    }

    /// Delay-seconds form of `Retry-After`: after trimming whitespace, one or more ASCII digits
    /// that fit in `Int`. Anything else (missing, empty, `-1`, `abc`, `1.5`, an HTTP date,
    /// overflow) is nil, which enables Retry immediately (10.4).
    public static func parseRetryAfter(_ value: String?) -> Int? {
        guard let value = value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        for scalar in trimmed.unicodeScalars {
            guard scalar.value >= 0x30 && scalar.value <= 0x39 else { return nil }
        }
        return Int(trimmed)   // nil on overflow
    }

    // MARK: - Health mapping (§6.1, Requirement 12.9–12.11)

    /// Maps a `dataTask` result to a health status. Transport errors, timeouts, and non-HTTP
    /// responses are `.unusable` (12.11).
    public static func healthStatus(data: Data?, response: URLResponse?, error: Error?) -> HealthStatus {
        guard error == nil, let http = response as? HTTPURLResponse else {
            return HealthStatus(state: .unusable, apiVersion: nil)
        }
        return healthStatus(statusCode: http.statusCode, body: data)
    }

    /// `200` + object with `status` `"ok"` and a string `apiVersion` → `.ok` (12.9);
    /// `200` + `status` `"degraded"` → `.degraded`, keeping `apiVersion` when it is a string
    /// (12.10); anything else → `.unusable` (12.11).
    public static func healthStatus(statusCode: Int, body: Data?) -> HealthStatus {
        let unusable = HealthStatus(state: .unusable, apiVersion: nil)
        guard statusCode == 200,
              let body = body, !body.isEmpty,
              let object = (try? JSONSerialization.jsonObject(with: body, options: [])) as? [String: Any],
              let status = object["status"] as? String else {
            return unusable
        }
        let apiVersion = object["apiVersion"] as? String
        switch status {
        case "ok":
            guard let version = apiVersion else { return unusable }
            return HealthStatus(state: .ok, apiVersion: version)
        case "degraded":
            return HealthStatus(state: .degraded, apiVersion: apiVersion)
        default:
            return unusable
        }
    }
}
