// Request bodies and the health/error outcomes (docs/api-contract.md v1, §3, §6.1, §6.3, §9).
// Requirements 5.1–5.4 and 10.1–10.9.
import Foundation

/// Body of `POST /v1/explain-image` (§6.3). Every key is always present; `question` is
/// encoded as JSON `null` when nil instead of being omitted (Requirement 5.1, 5.3).
public struct ExplainImageRequest: Encodable, Equatable {
    /// Standard base64 of the Upload_JPEG, without a `data:` prefix (5.2).
    public let imageBase64: String
    /// Always nil in this spec (5.3).
    public let question: String?
    /// `"en-US"` (5.3, §3).
    public let locale: String
    /// ISO 8601 with a numeric UTC offset or `Z` (5.4, §3).
    public let clientNow: String
    /// IANA time zone name (5.4, §3).
    public let timeZone: String

    public init(imageBase64: String,
                question: String? = nil,
                locale: String = "en-US",
                clientNow: String,
                timeZone: String) {
        self.imageBase64 = imageBase64
        self.question = question
        self.locale = locale
        self.clientNow = clientNow
        self.timeZone = timeZone
    }

    private enum CodingKeys: String, CodingKey {
        case imageBase64, question, locale, clientNow, timeZone
    }

    // Synthesized Encodable uses encodeIfPresent for optionals, which would omit `question`.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(imageBase64, forKey: .imageBase64)
        if let question = question {
            try container.encode(question, forKey: .question)
        } else {
            try container.encodeNil(forKey: .question)
        }
        try container.encode(locale, forKey: .locale)
        try container.encode(clientNow, forKey: .clientNow)
        try container.encode(timeZone, forKey: .timeZone)
    }
}

/// Result of `GET /v1/health` (§6.1).
public struct HealthStatus: Equatable {
    public enum State: Equatable {
        /// `status: "ok"`.
        case ok
        /// `status: "degraded"`: the model is unreachable and `POST` endpoints return `503`.
        case degraded
        /// Unreachable, non-`200`, or a body that does not match §6.1.
        case unusable
    }

    public let state: State
    public let apiVersion: String?

    public init(state: State, apiVersion: String?) {
        self.state = state
        self.apiVersion = apiVersion
    }
}

/// Why a request can be retried as-is.
public enum RetryKind: Equatable {
    /// Transport error or the 35-second client timeout (10.1).
    case network
    /// HTTP 500, 502, 503, or 504 (10.2).
    case server
}

/// What `APIClient` hands back for `POST /v1/explain-image` (§9).
public enum APIOutcome: Equatable {
    /// Raw `200` body, to be interpreted by the ResponseValidator.
    case success(Data)
    /// Shown as the Retry_State (10.1, 10.2).
    case retryable(RetryKind)
    /// `429 rate-limited`; `retryAfter` is the `Retry-After` seconds, or nil when missing
    /// or not a non-negative integer (10.4).
    case rateLimited(retryAfter: Int?)
    /// `429 quota-exceeded` (10.5).
    case quotaExceeded
    /// `429 global-cap-reached` (10.6).
    case globalCapReached
    /// `413` (10.7).
    case payloadTooLarge
    /// `401`; the message depends on whether a Judge_Invite_Code is stored (10.8, 10.9).
    case unauthorized
    /// `400` or any other non-`200` status not covered above (10.9).
    case genericError
}
