// Write_Validator: turns raw `POST /v1/write` 200 bytes into a validated Write_Response or the
// Write_Unknown_Result (docs/api-contract.md v1, §6.4; voice-assistant Requirements 11.6–11.9).
// It never throws and never traps: JSON parsing is wrapped in `try?`, every read is an `as?` cast,
// and there are no force unwraps. `result` is kept exactly as received: no trimming, and no URL,
// Markdown, or "safe" screening, because it may repeat the user's own text (11.9).
import Foundation

public struct WriteValidator {
    /// Maximum UTF16_Length of `result` (§6.4, 11.8).
    static let resultMaxUTF16Length = 6000

    public init() {}

    /// Always returns a value: `.ok` with the parsed fields unchanged, or `.unknown` on any failure.
    /// `source` is the caller's mode and does not affect validation; the returned response carries
    /// the `source` parsed from the bytes, as in ResponseValidator.
    public func validate(bytes: Data, source: Source) -> WriteValidationResult {
        // A JSON object (11.6). Undocumented keys are ignored (11.7).
        guard let parsed = try? JSONSerialization.jsonObject(with: bytes, options: []),
              let object = parsed as? [String: Any] else { return .unknown }

        // requestId non-empty string; source "live" or "fixture" (11.7).
        guard let requestId = WriteValidator.string(object["requestId"]), !requestId.isEmpty,
              let sourceString = WriteValidator.string(object["source"]),
              let parsedSource = Source(rawValue: sourceString) else { return .unknown }

        // result: string, non-empty after trimming whitespace, UTF16_Length <= 6,000 (11.8).
        guard let result = WriteValidator.string(object["result"]),
              !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              ClippedText.utf16Length(result) <= WriteValidator.resultMaxUTF16Length else { return .unknown }

        return .ok(WriteResponse(requestId: requestId, source: parsedSource, result: result))
    }

    /// A JSON string only; NSNumber (JSON numbers and booleans) is excluded first.
    private static func string(_ value: Any?) -> String? {
        guard let value = value, !(value is NSNumber) else { return nil }
        return value as? String
    }
}
