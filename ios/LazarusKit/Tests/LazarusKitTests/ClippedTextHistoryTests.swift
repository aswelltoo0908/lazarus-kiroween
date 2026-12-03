// Unit tests for ClippedText and History (voice-assistant Requirements 6.2, 6.4, 6.6, 19.1).
import XCTest
@testable import LazarusKit

final class ClippedTextHistoryTests: XCTestCase {

    // MARK: ClippedText

    func testExactlyAtLimitIsUnchanged() {
        let s = String(repeating: "a", count: 1000)
        let out = ClippedText.clip(s, limit: 1000)
        XCTAssertEqual(out, s)
        XCTAssertEqual(ClippedText.utf16Length(out), 1000)
    }

    func testOneOverLimitIsCutToLimit() {
        let s = String(repeating: "a", count: 1001)
        let out = ClippedText.clip(s, limit: 1000)
        XCTAssertEqual(out, String(repeating: "a", count: 1000))
    }

    func testEmojiStraddlingLimitIsDroppedWhole() {
        // 999 units, then a 2-unit emoji ending at unit 1,001.
        let s = String(repeating: "a", count: 999) + "😀" + "b"
        let out = ClippedText.clip(s, limit: 1000)
        XCTAssertEqual(out, String(repeating: "a", count: 999))
        XCTAssertEqual(ClippedText.utf16Length(out), 999)
    }

    func testCombiningSequenceStraddlingLimitIsDroppedWhole() {
        // "e" + U+0301 is one Character of 2 units, starting at unit 999.
        let s = String(repeating: "a", count: 999) + "e\u{301}" + "b"
        let out = ClippedText.clip(s, limit: 1000)
        XCTAssertEqual(out, String(repeating: "a", count: 999))
    }

    func testWhitespaceOnlyBecomesEmpty() {
        XCTAssertEqual(ClippedText.clip("  \n\t  ", limit: 1000), "")
        XCTAssertEqual(ClippedText.clip("", limit: 1000), "")
    }

    func testLeadingAndTrailingWhitespaceIsTrimmed() {
        XCTAssertEqual(ClippedText.clip("  \n hello world \t\n", limit: 1000), "hello world")
    }

    // MARK: History

    func testEmptyHistoryEncodesAsEmptyArray() throws {
        let data = try JSONEncoder().encode(History().items)
        XCTAssertEqual(String(data: data, encoding: .utf8), "[]")
    }

    func testFourExchangesKeepLastSixItemsOldestFirst() {
        var h = History()
        for i in 1...4 {
            h.record(userText: "q\(i)", assistantSentences: ["a\(i)"])
        }
        XCTAssertEqual(h.items.count, 6)
        XCTAssertEqual(h.items.map { $0.text }, ["q2", "a2", "q3", "a3", "q4", "a4"])
        XCTAssertEqual(h.items.map { $0.role },
                       [.user, .assistant, .user, .assistant, .user, .assistant])
    }

    func testAssistantSentencesAreJoinedBySingleSpaces() {
        var h = History()
        h.record(userText: "hi", assistantSentences: ["One.", "Two."])
        XCTAssertEqual(h.items.last?.text, "One. Two.")
    }

    func testLongSentencesClipToLimit() {
        var h = History()
        let long = String(repeating: "x", count: 1500)
        h.record(userText: long, assistantSentences: [long])
        XCTAssertEqual(h.items.count, 2)
        for item in h.items {
            XCTAssertEqual(ClippedText.utf16Length(item.text), 1000)
        }
    }

    func testItemJSONHasExactlyRoleAndText() throws {
        let item = HistoryItem(role: .assistant, text: "hello")
        let data = try JSONEncoder().encode(item)
        let obj = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        XCTAssertEqual(Set(obj?.keys.map { $0 } ?? []), ["role", "text"])
        XCTAssertEqual(obj?["role"] as? String, "assistant")
        XCTAssertEqual(obj?["text"] as? String, "hello")
    }
}
