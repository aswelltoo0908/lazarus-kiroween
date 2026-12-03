import Foundation
import XCTest
@testable import LazarusKit

// Unit tests for AskValidator and WriteValidator (docs/api-contract.md v1, §6.2, §6.4, §8, §12;
// voice-assistant Requirements 7, 11, 19.2). Each rejection case mutates a Swift dictionary,
// serializes it, and validates the bytes.
final class AskWriteValidatorTests: XCTestCase {
    private static let generatedId = "req_generated"
    private let askValidator = AskValidator(newId: { AskWriteValidatorTests.generatedId })
    private let writeValidator = WriteValidator()

    // MARK: - Helpers

    private func data(_ object: Any) -> Data {
        return (try? JSONSerialization.data(withJSONObject: object, options: [])) ?? Data()
    }

    /// A valid Ask body with `requestId` "req_ask_base".
    private func askBase(_ changes: [String: Any?] = [:]) -> Data {
        var object: [String: Any] = [
            "requestId": "req_ask_base",
            "source": "live",
            "sentences": ["Here is a short answer."],
            "action": NSNull(),
            "needsClarification": NSNull()
        ]
        for (key, value) in changes {
            if let value = value { object[key] = value } else { object.removeValue(forKey: key) }
        }
        return data(object)
    }

    private func expectedUnknown(source: Source, requestId: String) -> AskValidationResult {
        return .unknown(AskResponse(requestId: requestId,
                                    source: source,
                                    sentences: [Copy.askUnknownSentence],
                                    action: nil,
                                    needsClarification: nil))
    }

    private func assertAskUnknown(_ bytes: Data,
                                  source: Source = .live,
                                  requestId: String = AskWriteValidatorTests.generatedId,
                                  _ message: String = "",
                                  file: StaticString = #file, line: UInt = #line) {
        XCTAssertEqual(askValidator.validate(bytes: bytes, source: source),
                       expectedUnknown(source: source, requestId: requestId),
                       message, file: file, line: line)
    }

    private func reminderAction(_ changes: [String: Any] = [:]) -> [String: Any] {
        var action: [String: Any] = ["type": "reminder", "title": "Take my pills", "start": NSNull(),
                                     "recurrence": "daily", "times": NSNull(), "days": NSNull()]
        for (key, value) in changes { action[key] = value }
        return action
    }

    private let clarification: [String: Any] = [
        "field": "start", "reason": "ambiguous-ampm",
        "options": [["label": "8:00 AM", "start": "2026-12-03T08:00:00-05:00"]]
    ]

    // MARK: - 7.9 accepted: §12 examples and fixtures

    func testSection12VoiceReminderExampleIsAcceptedUnchanged() {
        let json = """
        {
          "requestId": "req_ex2",
          "source": "fixture",
          "sentences": ["Sure. Do you mean 8 in the morning or 8 at night?"],
          "action": { "type": "reminder", "title": "Take my pills", "start": null, "recurrence": "daily", "times": null, "days": null },
          "needsClarification": {
            "field": "start",
            "reason": "ambiguous-ampm",
            "options": [
              { "label": "8:00 AM", "start": "2026-12-03T08:00:00-05:00" },
              { "label": "8:00 PM", "start": "2026-12-03T20:00:00-05:00" }
            ]
          }
        }
        """
        let expected = AskResponse(
            requestId: "req_ex2", source: .fixture,
            sentences: ["Sure. Do you mean 8 in the morning or 8 at night?"],
            action: ActionItem(type: .reminder, title: "Take my pills", start: nil,
                               recurrence: .daily, times: nil, days: nil),
            needsClarification: NeedsClarification(options: [
                ClarificationOption(label: "8:00 AM", start: "2026-12-03T08:00:00-05:00"),
                ClarificationOption(label: "8:00 PM", start: "2026-12-03T20:00:00-05:00")
            ]))
        XCTAssertEqual(askValidator.validate(bytes: Data(json.utf8), source: .fixture), .ok(expected))
    }

    func testVoiceReminderFixtureAcrossTimesAndTimeZonesIsAccepted() {
        let nows: [Date] = [Date(timeIntervalSince1970: 1_764_728_100),   // 2025-12-03 02:15 UTC
                            Date(timeIntervalSince1970: 1_780_000_000),
                            Date(timeIntervalSince1970: 1_700_000_000)]
        let zones = ["America/New_York", "Asia/Shanghai", "UTC", "Pacific/Auckland", "America/Los_Angeles"]
        for now in nows {
            for zoneId in zones {
                guard let zone = TimeZone(identifier: zoneId) else { XCTFail("zone \(zoneId)"); continue }
                let bytes = AskFixtures.voiceReminder(title: "Take my pills", now: now, timeZone: zone)
                let starts = AskFixtures.clarificationStarts(now: now, timeZone: zone)
                let expected = AskResponse(
                    requestId: AskFixtures.reminderRequestId, source: .fixture,
                    sentences: [AskFixtures.reminderQuestion],
                    action: ActionItem(type: .reminder, title: "Take my pills", start: nil,
                                       recurrence: .daily, times: nil, days: nil),
                    needsClarification: NeedsClarification(options: starts.map {
                        ClarificationOption(label: $0.label, start: $0.start)
                    }))
                XCTAssertEqual(askValidator.validate(bytes: bytes, source: .fixture), .ok(expected),
                               "\(zoneId) @ \(now)")
            }
        }
    }

    func testGenericAskFixtureIsAcceptedUnchanged() {
        let expected = AskResponse(requestId: AskFixtures.genericRequestId, source: .fixture,
                                   sentences: [Copy.askFixtureTestAnswer, Copy.askFixtureSwitchToLive],
                                   action: nil, needsClarification: nil)
        XCTAssertEqual(askValidator.validate(bytes: AskFixtures.generic, source: .fixture), .ok(expected))
    }

    func testMalformedAskFixtureIsRejectedKeepingItsRequestId() {
        assertAskUnknown(AskFixtures.malformed, source: .fixture, requestId: AskFixtures.malformedRequestId)
    }

    // MARK: - 7.1–7.8 rejections

    func testNonObjectBytesAreRejected() {
        assertAskUnknown(Data())
        assertAskUnknown(Data("not json".utf8))
        assertAskUnknown(Data("[1,2]".utf8))
        assertAskUnknown(Data("\"text\"".utf8))
        assertAskUnknown(Data("null".utf8), source: .fixture)
    }

    func testMissingKeyIsRejectedKeepingRawRequestId() {
        for key in ["requestId", "source", "sentences", "action", "needsClarification"] {
            let expectedId = key == "requestId" ? AskWriteValidatorTests.generatedId : "req_ask_base"
            assertAskUnknown(askBase([key: nil]), requestId: expectedId, "missing \(key)")
        }
    }

    func testUndocumentedKeysAreIgnored() {
        let result = askValidator.validate(bytes: askBase(["extra": "x"]), source: .live)
        guard case .ok(let response) = result else { return XCTFail("expected ok") }
        XCTAssertEqual(response.sentences, ["Here is a short answer."])
    }

    func testBadRequestIdIsRejectedWithGeneratedId() {
        assertAskUnknown(askBase(["requestId": ""]))
        assertAskUnknown(askBase(["requestId": 5]))
        assertAskUnknown(askBase(["requestId": NSNull()]))
    }

    func testBadSourceIsRejectedKeepingRawRequestIdAndCallerSource() {
        assertAskUnknown(askBase(["source": "cache"]), source: .fixture, requestId: "req_ask_base")
        assertAskUnknown(askBase(["source": 1]), source: .live, requestId: "req_ask_base")
    }

    func testSentenceCountOutsideOneToThreeIsRejected() {
        assertAskUnknown(askBase(["sentences": [String]()]), requestId: "req_ask_base")
        assertAskUnknown(askBase(["sentences": ["One.", "Two.", "Three.", "Four."]]), requestId: "req_ask_base")
        assertAskUnknown(askBase(["sentences": "One."]), requestId: "req_ask_base")
        let three = askValidator.validate(bytes: askBase(["sentences": ["One.", "Two.", "Three."]]), source: .live)
        if case .unknown = three { XCTFail("three sentences must be accepted") }
    }

    func testEmptySentenceAndNonStringSentenceAreRejected() {
        assertAskUnknown(askBase(["sentences": ["Fine.", ""]]), requestId: "req_ask_base")
        assertAskUnknown(askBase(["sentences": [7]]), requestId: "req_ask_base")
    }

    func testTwentySixWordSentenceIsRejectedAndTwentyFiveAccepted() {
        let words26 = Array(repeating: "word", count: 26).joined(separator: " ") + "."
        let words25 = Array(repeating: "word", count: 25).joined(separator: " ") + "."
        assertAskUnknown(askBase(["sentences": [words26]]), requestId: "req_ask_base")
        XCTAssertEqual(askValidator.validate(bytes: askBase(["sentences": [words25]]), source: .live),
                       .ok(AskResponse(requestId: "req_ask_base", source: .live, sentences: [words25],
                                       action: nil, needsClarification: nil)))
    }

    func testSpeakableTextRuleViolationsAreRejected() {
        let bad = ["Go to http://example.com now.",
                   "All done \u{1F600}.",
                   "This is safe to do.",
                   "This is **bold** text.",
                   "# Heading"]
        for sentence in bad {
            assertAskUnknown(askBase(["sentences": [sentence]]), requestId: "req_ask_base", sentence)
        }
    }

    func testBadActionIsRejected() {
        assertAskUnknown(askBase(["action": reminderAction(["type": "alarm"])]), requestId: "req_ask_base")
        assertAskUnknown(askBase(["action": "reminder"]), requestId: "req_ask_base")
        assertAskUnknown(askBase(["action": reminderAction(["title": ""])]), requestId: "req_ask_base")
    }

    func testBadClarificationIsRejected() {
        assertAskUnknown(askBase(["action": reminderAction(),
                                  "needsClarification": ["field": "start", "reason": "other", "options": []]]),
                         requestId: "req_ask_base")
    }

    func testClarificationWithoutActionIsRejected() {
        assertAskUnknown(askBase(["needsClarification": clarification]), requestId: "req_ask_base")
    }

    func testClarificationWithActionIsAccepted() {
        let result = askValidator.validate(bytes: askBase(["action": reminderAction(),
                                                           "needsClarification": clarification]),
                                           source: .live)
        guard case .ok(let response) = result else { return XCTFail("expected ok") }
        XCTAssertNotNil(response.action)
        XCTAssertNotNil(response.needsClarification)
    }

    // MARK: - Write

    private func writeBytes(_ changes: [String: Any?] = [:]) -> Data {
        var object: [String: Any] = ["requestId": "req_w", "source": "live", "result": "Hello there."]
        for (key, value) in changes {
            if let value = value { object[key] = value } else { object.removeValue(forKey: key) }
        }
        return data(object)
    }

    private func assertWriteUnknown(_ bytes: Data, _ message: String = "",
                                    file: StaticString = #file, line: UInt = #line) {
        XCTAssertEqual(writeValidator.validate(bytes: bytes, source: .live), .unknown, message,
                       file: file, line: line)
    }

    func testSection12BluntEmailExampleIsAcceptedUnchanged() {
        let json = """
        { "requestId": "req_ex4", "source": "fixture", "result": "Dear Professor,\\n\\nCould I ask for a short extension on the assignment? I am finding the current deadline hard to meet.\\n\\nI would be grateful for a reply when you have a moment.\\n\\nThank you." }
        """
        let expected = WriteResponse(requestId: "req_ex4", source: .fixture,
                                     result: "Dear Professor,\n\nCould I ask for a short extension on the assignment? I am finding the current deadline hard to meet.\n\nI would be grateful for a reply when you have a moment.\n\nThank you.")
        XCTAssertEqual(writeValidator.validate(bytes: Data(json.utf8), source: .fixture), .ok(expected))
        XCTAssertEqual(writeValidator.validate(bytes: WriteFixtures.bluntEmail, source: .fixture), .ok(expected))
    }

    func testGenericWriteFixtureIsAcceptedUnchanged() {
        XCTAssertEqual(writeValidator.validate(bytes: WriteFixtures.generic, source: .fixture),
                       .ok(WriteResponse(requestId: "req_fixture_write_generic", source: .fixture,
                                         result: Copy.writeFixtureGenericResult)))
    }

    func testMalformedWriteFixtureIsRejected() {
        assertWriteUnknown(WriteFixtures.malformed)
    }

    func testWriteNonObjectIsRejected() {
        assertWriteUnknown(Data())
        assertWriteUnknown(Data("garbage".utf8))
        assertWriteUnknown(Data("[]".utf8))
        assertWriteUnknown(Data("\"result\"".utf8))
    }

    func testWriteMissingKeysAreRejected() {
        for key in ["requestId", "source", "result"] {
            assertWriteUnknown(writeBytes([key: nil]), "missing \(key)")
        }
    }

    func testWriteBadRequestIdAndSourceAreRejected() {
        assertWriteUnknown(writeBytes(["requestId": ""]))
        assertWriteUnknown(writeBytes(["requestId": 3]))
        assertWriteUnknown(writeBytes(["source": "cache"]))
        assertWriteUnknown(writeBytes(["source": NSNull()]))
    }

    func testWriteBadResultIsRejected() {
        assertWriteUnknown(writeBytes(["result": 42]))
        assertWriteUnknown(writeBytes(["result": NSNull()]))
        assertWriteUnknown(writeBytes(["result": ["a"]]))
        assertWriteUnknown(writeBytes(["result": ""]))
        assertWriteUnknown(writeBytes(["result": " \n\t  "]))
    }

    func testWriteResultLengthBoundary() {
        let atLimit = String(repeating: "a", count: 6000)
        XCTAssertEqual(writeValidator.validate(bytes: writeBytes(["result": atLimit]), source: .live),
                       .ok(WriteResponse(requestId: "req_w", source: .live, result: atLimit)))
        assertWriteUnknown(writeBytes(["result": String(repeating: "a", count: 6001)]))
        // UTF-16 units, not characters: 3,001 emoji are 6,002 units.
        assertWriteUnknown(writeBytes(["result": String(repeating: "\u{1F600}", count: 3001)]))
    }

    func testWriteResultKeepsUrlAndListLineUnchanged() {
        let result = "See https://example.com/page for details.\n\n- first item\n- second item\n\n**keep** this safe text.\n"
        XCTAssertEqual(writeValidator.validate(bytes: writeBytes(["result": result]), source: .live),
                       .ok(WriteResponse(requestId: "req_w", source: .live, result: result)))
    }
}
