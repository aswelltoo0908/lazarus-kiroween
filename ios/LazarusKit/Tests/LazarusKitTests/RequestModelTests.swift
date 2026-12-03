import Foundation
import XCTest
@testable import LazarusKit

// Request body shapes for /v1/ask and /v1/write, checked on the encoded JSON.
//
// Validates: Requirements 6.3, 6.4, 11.2, 11.3, 11.4, 11.5, 19.1
final class RequestModelTests: XCTestCase {

    private let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)

    private func jsonObject<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        let object = try JSONSerialization.jsonObject(with: data, options: [])
        return try XCTUnwrap(object as? [String: Any])
    }

    private func askJSON(text: String, history: [HistoryItem], zone: String = "America/New_York") throws -> [String: Any] {
        let tz = try XCTUnwrap(TimeZone(identifier: zone))
        return try jsonObject(AskRequest.make(text: text, history: history, now: fixedNow, timeZone: tz))
    }

    // MARK: Ask

    func testAskEmptyHistoryEncodesExactKeysAndEmptyArray() throws {
        let json = try askJSON(text: "Remind me every day at 8", history: [])
        XCTAssertEqual(Set(json.keys), ["text", "locale", "history", "clientNow", "timeZone"])
        XCTAssertEqual(json["text"] as? String, "Remind me every day at 8")
        XCTAssertEqual(json["locale"] as? String, "en-US")
        let history = try XCTUnwrap(json["history"] as? [Any])
        XCTAssertTrue(history.isEmpty)
        XCTAssertEqual(json["timeZone"] as? String, "America/New_York")
    }

    func testAskClientNowHasNumericOffsetNotZ() throws {
        for zone in ["America/New_York", "Asia/Kolkata", "UTC"] {
            let json = try askJSON(text: "hi", history: [], zone: zone)
            let now = try XCTUnwrap(json["clientNow"] as? String)
            XCTAssertNotNil(now.range(of: "[+-]\\d{2}:\\d{2}$", options: .regularExpression), "\(zone): \(now)")
            XCTAssertFalse(now.hasSuffix("Z"), "\(zone): \(now)")
            XCTAssertEqual(json["timeZone"] as? String, TimeZone(identifier: zone)?.identifier)
        }
    }

    func testAskNonEmptyHistoryEncodesRoleAndTextOnly() throws {
        let history = [HistoryItem(role: .user, text: "What day is it?"),
                       HistoryItem(role: .assistant, text: "It is Tuesday.")]
        let json = try askJSON(text: "And tomorrow?", history: history)
        let items = try XCTUnwrap(json["history"] as? [[String: Any]])
        XCTAssertEqual(items.count, 2)
        for item in items {
            XCTAssertEqual(Set(item.keys), ["role", "text"])
        }
        XCTAssertEqual(items[0]["role"] as? String, "user")
        XCTAssertEqual(items[0]["text"] as? String, "What day is it?")
        XCTAssertEqual(items[1]["role"] as? String, "assistant")
        XCTAssertEqual(items[1]["text"] as? String, "It is Tuesday.")
    }

    func testAskTextIsClippedToThousandUTF16Units() throws {
        let json = try askJSON(text: String(repeating: "a", count: 1500), history: [])
        let text = try XCTUnwrap(json["text"] as? String)
        XCTAssertEqual(text.utf16.count, 1000)

        let emoji = try askJSON(text: String(repeating: "😀", count: 700), history: [])
        let clipped = try XCTUnwrap(emoji["text"] as? String)
        XCTAssertLessThanOrEqual(clipped.utf16.count, 1000)
    }

    // MARK: Write

    private func writeJSON(_ op: WriteOperation, tone: Tone = .formal, target: TargetLanguage = .spanish,
                           text: String = "  Hello there \n") throws -> [String: Any] {
        return try jsonObject(WriteRequest.make(op: op, tone: tone, target: target, text: text))
    }

    func testEveryWriteOperationEncodesExactlyFiveKeys() throws {
        for op in WriteOperation.allCases {
            let json = try writeJSON(op)
            XCTAssertEqual(Set(json.keys), ["text", "op", "tone", "target", "locale"], op.rawValue)
            XCTAssertNil(json["clientNow"])
            XCTAssertNil(json["timeZone"])
            XCTAssertEqual(json["locale"] as? String, "en-US")
            XCTAssertEqual(json["op"] as? String, op.rawValue)
            XCTAssertEqual(json["text"] as? String, "Hello there")
        }
    }

    func testWriteToneAndTargetAreNullOrSetPerOperation() throws {
        for op in WriteOperation.allCases {
            let json = try writeJSON(op, tone: .concise, target: .french)
            let tone = json["tone"]
            let target = json["target"]
            if op == .rewrite || op == .tone {
                XCTAssertEqual(tone as? String, "concise", op.rawValue)
            } else {
                XCTAssertTrue(tone is NSNull, op.rawValue)
            }
            if op == .translate {
                XCTAssertEqual(target as? String, "fr")
            } else {
                XCTAssertTrue(target is NSNull, op.rawValue)
            }
        }
    }
}
