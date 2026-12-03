// Ask_Validator: turns raw `POST /v1/ask` 200 bytes into a validated Ask_Response or the
// Ask_Unknown_Result (docs/api-contract.md v1, §6.2, §8; voice-assistant Requirement 7).
// It never throws and never traps: JSON parsing is wrapped in `try?`, every read is an `as?` cast,
// there are no force unwraps, and arrays are only iterated, never indexed.
import Foundation

public struct AskValidator {
    /// The five documented Ask_Response keys (§6.2). All must be present (7.2).
    static let documentedKeys: [String] = [
        "requestId", "source", "sentences", "action", "needsClarification"
    ]

    static let sentencesMaxCount = 3
    static let sentenceMaxWords = 25

    private let newId: () -> String

    public init(newId: @escaping () -> String = { "req_" + UUID().uuidString }) {
        self.newId = newId
    }

    /// Always returns a value: the validated response, or the Ask_Unknown_Result with the raw
    /// `requestId` (when it is a non-empty string) and the caller-supplied `source` (7.1).
    public func validate(bytes: Data, source: Source) -> AskValidationResult {
        // Step 1: a JSON object (7.2).
        guard let parsed = try? JSONSerialization.jsonObject(with: bytes, options: []),
              let object = parsed as? [String: Any] else {
            return unknown(source: source, rawRequestId: nil)
        }
        let rawRequestId = ResponseValidator.string(object["requestId"])
        let fail = { () -> AskValidationResult in
            return self.unknown(source: source, rawRequestId: rawRequestId)
        }

        // Step 2: all five keys present; undocumented keys are ignored (7.2, 7.3).
        // A key whose value is JSON null is present (NSNull); only a missing key is nil.
        for key in AskValidator.documentedKeys where object[key] == nil {
            return fail()
        }

        // Step 3: requestId non-empty string; source "live" or "fixture" (7.4).
        guard let requestId = rawRequestId, !requestId.isEmpty,
              let sourceString = ResponseValidator.string(object["source"]),
              let parsedSource = Source(rawValue: sourceString) else { return fail() }

        // Step 4: sentences is an array of 1 to 3 non-empty strings, each Word_Count <= 25 (7.5).
        guard let sentenceItems = object["sentences"] as? [Any],
              sentenceItems.count >= 1,
              sentenceItems.count <= AskValidator.sentencesMaxCount else { return fail() }
        var sentences: [String] = []
        for item in sentenceItems {
            guard let s = ResponseValidator.string(item), !s.isEmpty,
                  TextRules.wordCount(s) <= AskValidator.sentenceMaxWords else { return fail() }
            sentences.append(s)
        }

        // Step 5: Speakable_Text_Rules on every sentence (7.6).
        for s in sentences where ResponseValidator.failsScreening(s) {
            return fail()
        }

        // Step 6: action and needsClarification via the Action_Parser (7.7).
        let action: ActionItem?
        switch ActionParser.parseAction(object["action"]) {
        case .absent: action = nil
        case .action(let item): action = item
        case .reject: return fail()
        }
        let needsClarification: NeedsClarification?
        switch ActionParser.parseClarification(object["needsClarification"]) {
        case .absent: needsClarification = nil
        case .clarification(let value): needsClarification = value
        case .reject: return fail()
        }

        // Step 7: a clarification needs an action (7.8).
        if needsClarification != nil && action == nil { return fail() }

        // Step 8: the validated response with all field values unchanged (7.9).
        return .ok(AskResponse(requestId: requestId,
                               source: parsedSource,
                               sentences: sentences,
                               action: action,
                               needsClarification: needsClarification))
    }

    private func unknown(source: Source, rawRequestId: String?) -> AskValidationResult {
        return .unknown(AskResponse.unknown(source: source, rawRequestId: rawRequestId, newId: newId))
    }
}
