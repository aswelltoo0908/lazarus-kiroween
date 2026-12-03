// Ask_Request and Ask_Response models for `POST /v1/ask` (docs/api-contract.md v1 §6.2, §8;
// voice-assistant Requirements 6.1, 6.3, 6.4, 7.2).
// The Ask_Validator turns raw `/v1/ask` bytes into an AskValidationResult. Ask_Unknown_Result is the
// client-side copy of the §8 `/v1/ask` fallback: its content is fixed, `requestId` and `source` vary.
import Foundation

/// Body of `POST /v1/ask` (§6.2) with exactly the keys `text`, `locale`, `history`, `clientNow`,
/// and `timeZone`. `history` encodes as `[]` when empty.
public struct AskRequest: Encodable, Equatable {
    /// Clipped_Text with a limit of 1,000 UTF-16 code units (6.2).
    public let text: String
    /// `"en-US"` (§3).
    public let locale: String
    /// At most 6 items, oldest first (6.4).
    public let history: [HistoryItem]
    /// ISO 8601 with a numeric UTC offset (§3).
    public let clientNow: String
    /// IANA time zone name (§3).
    public let timeZone: String

    public init(text: String,
                locale: String = "en-US",
                history: [HistoryItem],
                clientNow: String,
                timeZone: String) {
        self.text = text
        self.locale = locale
        self.history = history
        self.clientNow = clientNow
        self.timeZone = timeZone
    }

    /// Builds the §6.2 body: `text` clipped to 1,000 UTF-16 code units, `locale` `"en-US"`,
    /// `clientNow` with a numeric UTC offset, and the IANA `timeZone` identifier.
    public static func make(text: String,
                            history: [HistoryItem],
                            now: Date = Date(),
                            timeZone: TimeZone = .current) -> AskRequest {
        return AskRequest(text: ClippedText.clip(text, limit: 1000),
                          locale: "en-US",
                          history: history,
                          clientNow: APIClient.clientNowString(now, timeZone: timeZone),
                          timeZone: timeZone.identifier)
    }

    private enum CodingKeys: String, CodingKey {
        case text, locale, history, clientNow, timeZone
    }
}

/// A validated Ask_Response (§6.2).
public struct AskResponse: Equatable {
    public let requestId: String
    public let source: Source
    public let sentences: [String]
    public let action: ActionItem?
    public let needsClarification: NeedsClarification?

    public init(requestId: String,
                source: Source,
                sentences: [String],
                action: ActionItem?,
                needsClarification: NeedsClarification?) {
        self.requestId = requestId
        self.source = source
        self.sentences = sentences
        self.action = action
        self.needsClarification = needsClarification
    }

    /// Ask_Unknown_Result: `sentences` is `[Copy.askUnknownSentence]`, with no action and no
    /// clarification (7.2).
    /// - Parameters:
    ///   - source: the mode `Source`: `.fixture` in Fixture_Mode, `.live` in Live_Mode.
    ///   - rawRequestId: the parsed response's `requestId` if it was a string, else nil.
    ///   - newId: generates a client identifier when `rawRequestId` is nil or empty.
    public static func unknown(source: Source,
                               rawRequestId: String? = nil,
                               newId: () -> String = { "req_" + UUID().uuidString }) -> AskResponse {
        let requestId: String
        if let raw = rawRequestId, !raw.isEmpty {
            requestId = raw
        } else {
            requestId = newId()
        }
        return AskResponse(requestId: requestId,
                           source: source,
                           sentences: [Copy.askUnknownSentence],
                           action: nil,
                           needsClarification: nil)
    }
}

/// What the Ask_Validator returns for raw `/v1/ask` bytes.
public enum AskValidationResult: Equatable {
    /// A validated Ask_Response.
    case ok(AskResponse)
    /// The Ask_Unknown_Result (see `AskResponse.unknown`).
    case unknown(AskResponse)
}
