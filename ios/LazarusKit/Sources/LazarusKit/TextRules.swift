// Text screening helpers for the Response_Validator (docs/api-contract.md v1, §4).
// Each function implements one glossary term from the visual-intelligence requirements
// (Word_Count, Sentence_Count, URL_Text, Markdown_Marker, Emoji_Character) and must match it exactly.
// "Whitespace" means `Character.isWhitespace` everywhere in this file.
import Foundation

enum TextRules {

    // MARK: Word_Count

    /// Word_Count: the number of non-empty substrings produced by splitting `s` on whitespace.
    static func wordCount(_ s: String) -> Int {
        return words(s).count
    }

    // MARK: Sentence_Count

    /// Sentence_Count: the number of `.`, `!`, or `?` characters followed by whitespace or by
    /// the end of the string, with a minimum of 1 for non-empty text. The dots inside
    /// `ReportFraud.ftc.gov` are followed by letters, so they do not count.
    static func sentenceCount(_ s: String) -> Int {
        if s.isEmpty { return 0 }
        let chars = Array(s)
        var count = 0
        for i in chars.indices where isSentenceEnd(chars, at: i) {
            count += 1
        }
        return max(count, 1)
    }

    /// Splits `s` into sentences at the same boundaries `sentenceCount` counts. Each sentence keeps
    /// its terminator; text after the last terminator is its own sentence. Segments are trimmed and
    /// whitespace-only segments are dropped. Used for the per-sentence Word_Count limit (Requirement 6.12).
    static func sentences(_ s: String) -> [String] {
        let chars = Array(s)
        var result: [String] = []
        var current: [Character] = []
        for i in chars.indices {
            current.append(chars[i])
            if isSentenceEnd(chars, at: i) {
                appendTrimmed(current, to: &result)
                current = []
            }
        }
        appendTrimmed(current, to: &result)
        return result
    }

    // MARK: URL_Text

    /// URL_Text: contains `http://` or `https://` (case-insensitive), or a whitespace-separated
    /// token that contains `/`. Plain domains (`ReportFraud.ftc.gov`) and numbers (`7726`) are not URL_Text.
    static func containsURLText(_ s: String) -> Bool {
        if s.range(of: "http://", options: .caseInsensitive) != nil { return true }
        if s.range(of: "https://", options: .caseInsensitive) != nil { return true }
        return words(s).contains { $0.contains("/") }
    }

    // MARK: Markdown_Marker

    private static let inlineMarkers: [String] = ["**", "__", "`", "]("]
    private static let linePrefixes: [String] = ["#", "- ", "* ", "> ", "|"]

    /// Markdown_Marker: any of `**`, `__`, a backtick, `](`, or a line that begins with
    /// `#`, `- `, `* `, `> `, or `|`. Lines are separated by `Character.isNewline`; a line's
    /// first character is checked as is, without trimming leading whitespace.
    static func containsMarkdownMarker(_ s: String) -> Bool {
        for marker in inlineMarkers where s.range(of: marker, options: .literal) != nil {
            return true
        }
        let lines = s.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline })
        for line in lines {
            for prefix in linePrefixes where line.hasPrefix(prefix) {
                return true
            }
        }
        return false
    }

    // MARK: Emoji_Character

    private static let variationSelector16: Unicode.Scalar = "\u{FE0F}"

    /// Emoji_Character: a scalar whose `isEmojiPresentation` is true, or a scalar whose `isEmoji`
    /// is true that is followed by U+FE0F (for example "❤\u{FE0F}"). Digits such as `7726`
    /// without U+FE0F are not Emoji_Character.
    static func containsEmoji(_ s: String) -> Bool {
        let scalars = Array(s.unicodeScalars)
        for i in scalars.indices {
            let props = scalars[i].properties
            if props.isEmojiPresentation { return true }
            let next = i + 1
            if props.isEmoji, next < scalars.count, scalars[next] == variationSelector16 {
                return true
            }
        }
        return false
    }

    // MARK: Whole word "safe"

    private static let safeLetters: [String] = ["s", "a", "f", "e"]

    /// True when `s` contains "safe" (case-insensitive) as a whole word: the match is not directly
    /// preceded or followed by a letter, a number, or `_`. "Safe." and "SAFE" match;
    /// "unsafe" and "safety" do not.
    static func containsWholeWordSafe(_ s: String) -> Bool {
        let chars = Array(s)
        let n = safeLetters.count
        guard chars.count >= n else { return false }
        for start in 0...(chars.count - n) {
            var matches = true
            for k in 0..<n where chars[start + k].lowercased() != safeLetters[k] {
                matches = false
                break
            }
            if !matches { continue }
            let before = start - 1
            let after = start + n
            if before >= 0, isWordCharacter(chars[before]) { continue }
            if after < chars.count, isWordCharacter(chars[after]) { continue }
            return true
        }
        return false
    }

    // MARK: Helpers

    private static func words(_ s: String) -> [Substring] {
        return s.split(whereSeparator: { $0.isWhitespace })
    }

    private static func isSentenceEnd(_ chars: [Character], at i: Int) -> Bool {
        let c = chars[i]
        guard c == "." || c == "!" || c == "?" else { return false }
        let next = i + 1
        return next >= chars.count || chars[next].isWhitespace
    }

    private static func appendTrimmed(_ chars: [Character], to result: inout [String]) {
        let trimmed = String(chars).trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { result.append(trimmed) }
    }

    private static func isWordCharacter(_ c: Character) -> Bool {
        return c.isLetter || c.isNumber || c == "_"
    }
}
