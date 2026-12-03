import Foundation
import XCTest
@testable import LazarusKit

// Feature: voice-assistant, Property 8: Write_Request field rules hold for every selection
//
// For any (WriteOperation, Tone, TargetLanguage, text) selection, the JSON of
// `WriteRequest.make(op:tone:target:text:)` has exactly the keys text, op, tone, target, locale.
// `tone` is non-null iff op is rewrite or tone, and then equals the Tone raw value. `target` is
// non-null iff op is translate, and then equals the language tag. `locale` is "en-US". `text` is the
// input without leading and trailing whitespace. `op` is the operation raw value.
//
// The first 112 cases walk all 4 x 4 x 7 selections once, in order; the rest are random selections.
// Every case uses a random text with whitespace padding, emoji, and newlines.
//
// Validates: Requirements 11.2, 11.3, 11.4, 11.5
final class WriteRequestPropertyTests: XCTestCase {
    private static let propertyName =
        "Feature: voice-assistant, Property 8: Write_Request field rules hold for every selection"

    private static let paddingPieces = [" ", "  ", "\t", "\n", "\r\n", "\n\n", "\u{00A0}", "\u{2003}"]
    // Characters that are not whitespace; used for the first and last position of the core text.
    private static let edgePieces = ["a", "Z", "7", "é", "中", "!", "😀", "👩‍👩‍👧", "—", "\"", "https://x.example/a"]
    // The core may also contain whitespace and newlines inside.
    private static let innerPieces = edgePieces + [" ", "  ", "\n", "\n\n", "\t", "\r\n"]

    private static func randomText(_ rng: inout SeededRNG) -> (input: String, expected: String) {
        func padding(_ rng: inout SeededRNG) -> String {
            var s = ""
            for _ in 0..<rng.int(in: 0...4) { s += rng.pick(paddingPieces) }
            return s
        }
        var core = rng.pick(edgePieces)
        for _ in 0..<rng.int(in: 0...12) { core += rng.pick(innerPieces) }
        if rng.bool() { core += rng.pick(edgePieces) }
        // A core ending in inner whitespace would change the expected value, so end on an edge piece.
        if let last = core.unicodeScalars.last, CharacterSet.whitespacesAndNewlines.contains(last) {
            core += rng.pick(edgePieces)
        }
        return (padding(&rng) + core + padding(&rng), core)
    }

    func testWriteRequestFieldRulesHoldForEverySelection() {
        let ops = WriteOperation.allCases
        let tones = Tone.allCases
        let languages = TargetLanguage.allCases
        XCTAssertEqual(ops.count * tones.count * languages.count, 112)
        let exhaustiveCount = ops.count * tones.count * languages.count
        var seen = Set<String>()

        runProperty(name: WriteRequestPropertyTests.propertyName, cases: exhaustiveCount + 1000) { c in
            let op: WriteOperation, tone: Tone, language: TargetLanguage
            if c.index < exhaustiveCount {
                op = ops[c.index / (tones.count * languages.count)]
                tone = tones[(c.index / languages.count) % tones.count]
                language = languages[c.index % languages.count]
                seen.insert("\(op.rawValue)/\(tone.rawValue)/\(language.tag)")
            } else {
                op = c.rng.pick(ops)
                tone = c.rng.pick(tones)
                language = c.rng.pick(languages)
            }
            let text = WriteRequestPropertyTests.randomText(&c.rng)
            c.record(input: "op=\(op.rawValue) tone=\(tone.rawValue) target=\(language.tag) text=\(text.input.debugDescription)")

            let request = WriteRequest.make(op: op, tone: tone, target: language, text: text.input)
            guard let data = try? JSONEncoder().encode(request),
                  let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
                c.fail("request did not encode to a JSON object")
                return
            }

            c.expect(Set(object.keys) == ["text", "op", "tone", "target", "locale"],
                     "keys were \(object.keys.sorted())")
            c.expect(object["clientNow"] == nil && object["timeZone"] == nil, "clientNow or timeZone present")
            c.expect(object["text"] as? String == text.expected,
                     "text was \(String(describing: object["text"])), expected \(text.expected.debugDescription)")
            c.expect(object["op"] as? String == op.rawValue, "op was \(String(describing: object["op"]))")
            c.expect(object["locale"] as? String == "en-US", "locale was \(String(describing: object["locale"]))")

            if op == .rewrite || op == .tone {
                c.expect(object["tone"] as? String == tone.rawValue, "tone was \(String(describing: object["tone"]))")
            } else {
                c.expect(object["tone"] is NSNull, "tone should be null, was \(String(describing: object["tone"]))")
            }
            if op == .translate {
                c.expect(object["target"] as? String == language.tag, "target was \(String(describing: object["target"]))")
            } else {
                c.expect(object["target"] is NSNull, "target should be null, was \(String(describing: object["target"]))")
            }
        }

        XCTAssertEqual(seen.count, exhaustiveCount, "exhaustive cases did not cover every selection")
    }
}
