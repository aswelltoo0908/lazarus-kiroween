import XCTest
@testable import LazarusKit

// Feature: voice-assistant, Property 6: Clipped_Text is trimmed, bounded, and a grapheme-safe prefix
//
// For any string s and limit n >= 0, ClippedText.clip(s, limit: n):
//   1. has no leading whitespace and UTF16_Length <= n;
//   2. is a Character-boundary prefix of s trimmed with .whitespacesAndNewlines;
//   3. equals the trimmed input whenever its UTF16_Length <= n;
//   4. is the longest such prefix (appending the next Character would exceed n).
// Trailing whitespace is allowed only for over-limit input, where the cut may land right after a space.
//
// The base seed is printed first by `runProperty`; replay with LAZARUS_PBT_SEED.
//
// **Validates: Requirements 6.2, 6.6**

final class ClippedTextPropertyTests: XCTestCase {

    private static let pieces: [String] = [
        "a", "b", "Z", "0", "7", ".", ",", "-", "hello", "USPS", "text",
        " ", " ", "  ", "\n", "\t", "\r\n", "\u{00A0}", "\u{2003}", "\u{2028}",
        "😀", "🎉", "👍🏽", "🇺🇸", "🇯🇵", "👨‍👩‍👧‍👦", "🏳️‍🌈", "👩‍💻",
        "e\u{0301}", "a\u{0308}\u{0323}", "n\u{0303}", "\u{0915}\u{094D}\u{0937}",
        "é", "中", "文", "한", "\u{1F1E6}"
    ]

    private static func generateString(_ rng: inout SeededRNG) -> String {
        let count: Int
        switch rng.index(4) {
        case 0: count = rng.int(in: 0...3)
        case 1: count = rng.int(in: 0...30)
        case 2: count = rng.int(in: 0...120)
        default: count = rng.int(in: 300...900)
        }
        var s = ""
        for _ in 0..<count { s += rng.pick(pieces) }
        return s
    }

    private static func generateLimit(_ rng: inout SeededRNG) -> Int {
        switch rng.index(5) {
        case 0: return 0
        case 1: return 1
        case 2: return 1000
        case 3: return rng.int(in: 0...12)
        default: return rng.int(in: 0...200)
        }
    }

    private func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }

    func testClippedTextIsTrimmedBoundedAndGraphemeSafePrefix() {
        runProperty(name: "Feature: voice-assistant, Property 6: Clipped_Text is trimmed, bounded, and a grapheme-safe prefix",
                    cases: 1000) { pc in
            let s = ClippedTextPropertyTests.generateString(&pc.rng)
            let n = ClippedTextPropertyTests.generateLimit(&pc.rng)
            pc.record(input: "limit \(n), scalars \(s.unicodeScalars.map { String($0.value, radix: 16) })")

            let result = ClippedText.clip(s, limit: n)
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            let resultLength = result.utf16.count

            // 1. No leading whitespace, bounded.
            if let first = result.unicodeScalars.first {
                pc.expect(!isWhitespace(first), "result has leading whitespace")
            }
            pc.expect(resultLength <= n, "utf16Length \(resultLength) exceeds limit \(n)")
            pc.expect(ClippedText.utf16Length(result) == resultLength, "utf16Length disagrees with utf16.count")

            // 2. Character-boundary prefix of the trimmed input.
            let resultChars = Array(result)
            let trimmedChars = Array(trimmed)
            let isPrefix = resultChars.count <= trimmedChars.count
                && Array(trimmedChars.prefix(resultChars.count)) == resultChars
                && trimmed.unicodeScalars.starts(with: result.unicodeScalars)
            pc.expect(isPrefix, "result is not a Character-boundary prefix of the trimmed input")

            // 3. Equals the trimmed input when that fits (n == 0 only fits the empty string).
            if trimmed.utf16.count <= n {
                pc.expect(result == trimmed, "trimmed input fits but result differs")
                if let last = result.unicodeScalars.last {
                    pc.expect(!isWhitespace(last), "result fits yet has trailing whitespace")
                }
            }

            // 4. Longest prefix: the next Character would not fit.
            if isPrefix, resultChars.count < trimmedChars.count {
                let next = String(trimmedChars[resultChars.count]).utf16.count
                pc.expect(resultLength + next > n,
                          "not the longest prefix: next Character (\(next) units) fits after \(resultLength) of \(n)")
            }
        }
    }
}
