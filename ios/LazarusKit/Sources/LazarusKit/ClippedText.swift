// Clipped_Text and UTF16_Length (voice-assistant Requirements 6.2, 6.6).
// docs/api-contract.md v1 §6.2 caps the ask `text` and each History_Item `text` at 1,000 characters,
// and the backend measures both with JavaScript `length`, which counts UTF-16 code units.
// The client measures the same way and cuts only between whole `Character` values, so a clipped
// string never splits an emoji sequence or a letter with combining marks.
// "Whitespace" means `CharacterSet.whitespacesAndNewlines` in this file.
import Foundation

public enum ClippedText {

    /// UTF16_Length: the number of UTF-16 code units in `s`.
    public static func utf16Length(_ s: String) -> Int {
        return s.utf16.count
    }

    /// Clipped_Text: `s` trimmed of leading and trailing whitespace, then shortened to the longest
    /// `Character`-boundary prefix whose UTF16_Length is at most `limit`.
    ///
    /// Whole `Character` values are appended while the running UTF-16 count stays within `limit`;
    /// the first `Character` that does not fit ends the prefix. The trimmed string is returned
    /// unchanged when it already fits, and a zero or negative `limit` returns "".
    /// When the cut falls right after a space, the prefix keeps that space: trimming it again
    /// would make the result shorter than the longest prefix.
    public static func clip(_ s: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if utf16Length(trimmed) <= limit { return trimmed }
        var prefix = ""
        var used = 0
        for character in trimmed {
            let width = String(character).utf16.count
            if width > limit - used { break }
            prefix.append(character)
            used += width
        }
        return prefix
    }
}
