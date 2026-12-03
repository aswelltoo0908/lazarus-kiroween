// Unknown_Result: the client-side copy of the docs/api-contract.md v1 §8 `/v1/explain-image` fallback.
// Content fields are fixed; `requestId` and `source` come from the context (Requirements 6.1, 8.4).
import Foundation

enum UnknownResult {
    static let title = "Could not check this"
    static let sentences = [
        "I could not check this clearly enough to give a result.",
        "If it asks for money or personal details, contact the sender through their official website or phone number."
    ]
    static let advice = "If you are unsure, contact the sender through their official website or phone number."

    /// - Parameters:
    ///   - source: `.fixture` in Fixture_Mode, `.live` in Live_Mode.
    ///   - rawRequestId: the parsed response's `requestId` if it was a string, else nil.
    ///   - newId: generates a client identifier when `rawRequestId` is nil or empty.
    static func make(source: Source,
                     rawRequestId: String?,
                     newId: () -> String = { "req_" + UUID().uuidString }) -> ExplainResponse {
        let requestId: String
        if let raw = rawRequestId, !raw.isEmpty {
            requestId = raw
        } else {
            requestId = newId()
        }
        return ExplainResponse(requestId: requestId,
                               source: source,
                               kind: .unclear,
                               title: title,
                               keyPoints: [],
                               sentences: sentences,
                               action: nil,
                               needsClarification: nil,
                               risk: Risk(level: .unknown, category: .other, advice: advice))
    }
}
