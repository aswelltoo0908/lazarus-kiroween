// Response_Validator: turns raw `POST /v1/explain-image` 200 bytes into a validated Explain_Response
// or the Unknown_Result (docs/api-contract.md v1, §4, §5, §6.3, §8; Requirement 6).
// It never throws and never traps: JSON parsing is wrapped in `try?`, every read is an `as?` cast,
// there are no force unwraps, and arrays are only iterated, never indexed.
import Foundation

public struct ResponseValidator {
    /// The nine documented Explain_Response keys (§6.3). All must be present (6.3).
    static let documentedKeys: [String] = [
        "requestId", "source", "kind", "title", "keyPoints",
        "sentences", "action", "needsClarification", "risk"
    ]

    static let titleMaxCharacters = 60
    static let keyPointsMaxCount = 3
    static let keyPointMaxWords = 11          // "under 12 words" (§6.3)
    static let sentencesMaxCount = 3
    static let sentenceMaxWords = 25          // §4
    static let adviceMaxSentences = 2         // §4

    private let newId: () -> String

    public init(newId: @escaping () -> String = { "req_" + UUID().uuidString }) {
        self.newId = newId
    }

    /// Always returns a value: the validated response, or the Unknown_Result with the raw `requestId`
    /// (when it is a non-empty string) and the caller-supplied `source` (Requirement 6.1).
    public func validate(bytes: Data, source: Source) -> ExplainResponse {
        // Step 1: a JSON object (6.2). Capture the raw requestId for the fallback.
        guard let parsed = try? JSONSerialization.jsonObject(with: bytes, options: []),
              let object = parsed as? [String: Any] else {
            return unknown(source: source, rawRequestId: nil)
        }
        let rawRequestId = ResponseValidator.string(object["requestId"])
        let fail = { () -> ExplainResponse in
            return self.unknown(source: source, rawRequestId: rawRequestId)
        }

        // Step 2: all nine documented keys present; undocumented keys are ignored (6.3, 6.4).
        // A key whose value is JSON null is present (NSNull); only a missing key is nil.
        for key in ResponseValidator.documentedKeys where object[key] == nil {
            return fail()
        }

        // Step 3: requestId non-empty string; source "live" or "fixture" (6.5).
        guard let requestId = rawRequestId, !requestId.isEmpty,
              let sourceString = ResponseValidator.string(object["source"]),
              let parsedSource = Source(rawValue: sourceString) else { return fail() }

        // Step 4: kind is one of the nine values (6.6).
        guard let kindString = ResponseValidator.string(object["kind"]),
              let kind = Kind(rawValue: kindString) else { return fail() }

        // Step 5: title is a string of 1 to 60 characters (6.7).
        guard let title = ResponseValidator.string(object["title"]),
              title.count >= 1, title.count <= ResponseValidator.titleMaxCharacters else { return fail() }

        // Step 6: keyPoints is an array of 0 to 3 strings, each Word_Count <= 11 (6.8).
        guard let keyPointItems = object["keyPoints"] as? [Any],
              keyPointItems.count <= ResponseValidator.keyPointsMaxCount else { return fail() }
        var keyPoints: [String] = []
        for item in keyPointItems {
            guard let s = ResponseValidator.string(item),
                  TextRules.wordCount(s) <= ResponseValidator.keyPointMaxWords else { return fail() }
            keyPoints.append(s)
        }

        // Step 7: sentences is an array of 1 to 3 non-empty strings, each Word_Count <= 25 (6.9).
        guard let sentenceItems = object["sentences"] as? [Any],
              sentenceItems.count >= 1,
              sentenceItems.count <= ResponseValidator.sentencesMaxCount else { return fail() }
        var sentences: [String] = []
        for item in sentenceItems {
            guard let s = ResponseValidator.string(item), !s.isEmpty,
                  TextRules.wordCount(s) <= ResponseValidator.sentenceMaxWords else { return fail() }
            sentences.append(s)
        }

        // Step 8: screen title, keyPoints, sentences, and risk.advice (6.10). risk.advice is screened
        // only when risk is an object with a string advice; any other risk shape fails in step 9.
        let riskValue = object["risk"]
        let riskObject = riskValue as? [String: Any]
        var screened: [String] = [title]
        screened.append(contentsOf: keyPoints)
        screened.append(contentsOf: sentences)
        if let advice = ResponseValidator.string(riskObject?["advice"]) {
            screened.append(advice)
        }
        for text in screened where ResponseValidator.failsScreening(text) {
            return fail()
        }

        // Step 9: risk is null or { level, category, non-empty advice } (6.11);
        // advice Sentence_Count <= 2 and no sentence with Word_Count > 25 (6.12).
        var risk: Risk?
        if !(riskValue is NSNull) {
            guard let riskFields = riskObject,
                  let levelString = ResponseValidator.string(riskFields["level"]),
                  let level = RiskLevel(rawValue: levelString),
                  let categoryString = ResponseValidator.string(riskFields["category"]),
                  let category = RiskCategory(rawValue: categoryString),
                  let advice = ResponseValidator.string(riskFields["advice"]),
                  !advice.isEmpty else { return fail() }
            guard TextRules.sentenceCount(advice) <= ResponseValidator.adviceMaxSentences else { return fail() }
            for sentence in TextRules.sentences(advice)
                where TextRules.wordCount(sentence) > ResponseValidator.sentenceMaxWords {
                return fail()
            }
            risk = Risk(level: level, category: category, advice: advice)
        }

        // Step 10: a message always carries a risk (6.13).
        if kind == .message && risk == nil { return fail() }

        // Step 11: action and needsClarification (6.14). Both keys exist (step 2); NSNull means null.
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

        // Step 12: the validated response with all field values unchanged (6.15).
        return ExplainResponse(requestId: requestId,
                               source: parsedSource,
                               kind: kind,
                               title: title,
                               keyPoints: keyPoints,
                               sentences: sentences,
                               action: action,
                               needsClarification: needsClarification,
                               risk: risk)
    }

    // MARK: - Helpers

    private func unknown(source: Source, rawRequestId: String?) -> ExplainResponse {
        return UnknownResult.make(source: source, rawRequestId: rawRequestId, newId: newId)
    }

    /// A JSON string only. JSONSerialization bridges numbers and booleans as NSNumber, which is
    /// excluded first, so a JSON number or `true` is never accepted as a string.
    static func string(_ value: Any?) -> String? {
        guard let value = value, !(value is NSNumber) else { return nil }
        return value as? String
    }

    /// True when `text` contains URL_Text, a Markdown_Marker, an Emoji_Character, or the whole word "safe" (6.10).
    static func failsScreening(_ text: String) -> Bool {
        return TextRules.containsURLText(text)
            || TextRules.containsMarkdownMarker(text)
            || TextRules.containsEmoji(text)
            || TextRules.containsWholeWordSafe(text)
    }
}
