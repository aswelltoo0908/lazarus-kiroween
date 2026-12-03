import Foundation
import XCTest
@testable import LazarusKit
// Unit tests for ActionParser (docs/api-contract.md v1, §5.1 `action` and §5.2 `needsClarification`).
// Requirements 7.1-7.10. Every input is parsed from JSON text with JSONSerialization so values
// bridge exactly as in production (NSNull for null, NSNumber for numbers and booleans).
final class ActionParserUnitTests: XCTestCase {

    // MARK: - Helpers

    /// Parses JSON text, including top-level scalars such as `null`, `5`, or `"reminder"`.
    private func json(_ text: String, file: StaticString = #filePath, line: UInt = #line) -> Any {
        do {
            return try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
        } catch {
            XCTFail("Test JSON did not parse: \(text) (\(error))", file: file, line: line)
            return NSNull()
        }
    }

    private static let validActionText = """
    {
      "type": "reminder",
      "title": "Take my pills",
      "start": "2026-12-03T08:00:00-05:00",
      "recurrence": "daily",
      "times": ["08:00"],
      "days": null
    }
    """

    private static let validClarificationText = """
    {
      "field": "start",
      "reason": "ambiguous-ampm",
      "options": [
        { "label": "8:00 AM", "start": "2026-12-03T08:00:00-05:00" },
        { "label": "8:00 PM", "start": "2026-12-03T20:00:00-05:00" }
      ]
    }
    """

    /// The §5.1 example with `overrides` applied (each value is JSON text) and `removing` keys deleted.
    /// The result is serialized and parsed again so every value is a JSONSerialization value.
    private func action(_ overrides: [String: String] = [:], removing: [String] = []) -> Any {
        return mutated(Self.validActionText, overrides, removing)
    }

    /// The §5.2 example with `overrides` applied (each value is JSON text) and `removing` keys deleted.
    private func clarification(_ overrides: [String: String] = [:], removing: [String] = []) -> Any {
        return mutated(Self.validClarificationText, overrides, removing)
    }

    private func mutated(_ baseText: String, _ overrides: [String: String], _ removing: [String]) -> Any {
        guard var object = json(baseText) as? [String: Any] else {
            XCTFail("Base JSON is not an object")
            return NSNull()
        }
        for (key, valueText) in overrides { object[key] = json(valueText) }
        for key in removing { object.removeValue(forKey: key) }
        do {
            let data = try JSONSerialization.data(withJSONObject: object, options: [])
            return try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            XCTFail("Could not round-trip test JSON: \(error)")
            return NSNull()
        }
    }

    private let exampleAction = ActionItem(type: .reminder,
                                           title: "Take my pills",
                                           start: "2026-12-03T08:00:00-05:00",
                                           recurrence: .daily,
                                           times: ["08:00"],
                                           days: nil)

    private func assertActionRejected(_ value: Any?, _ message: String = "",
                                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(ActionParser.parseAction(value), .reject, message, file: file, line: line)
    }

    private func assertActionAccepted(_ value: Any?, _ message: String = "",
                                      file: StaticString = #filePath, line: UInt = #line) {
        guard case .action = ActionParser.parseAction(value) else {
            return XCTFail("Expected an accepted action. \(message)", file: file, line: line)
        }
    }

    private func assertClarificationRejected(_ value: Any?, _ message: String = "",
                                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(ActionParser.parseClarification(value), .reject, message, file: file, line: line)
    }

    // MARK: - 7.1 absent action

    func testNullActionIsAbsent() {
        XCTAssertEqual(ActionParser.parseAction(json("null")), .absent)
    }

    func testObjectWithNullTypeIsAbsent() {
        XCTAssertEqual(ActionParser.parseAction(json(#"{"type": null}"#)), .absent)
        XCTAssertEqual(ActionParser.parseAction(action(["type": "null"])), .absent)
        // 7.8 applies only when `type` is not null, so other bad or missing keys do not matter.
        XCTAssertEqual(ActionParser.parseAction(json(#"{"type": null, "title": 5, "times": "x"}"#)), .absent)
    }

    func testMissingActionValueIsRejected() {
        // A Swift nil means the key was missing; only an explicit JSON null means absent.
        assertActionRejected(nil)
    }

    // MARK: - 7.2 action shape and type

    func testValidReminderAndEventAreAccepted() {
        XCTAssertEqual(ActionParser.parseAction(action()), .action(exampleAction))
        let event = ActionParser.parseAction(action(["type": #""event""#]))
        XCTAssertEqual(event, .action(ActionItem(type: .event,
                                                 title: "Take my pills",
                                                 start: "2026-12-03T08:00:00-05:00",
                                                 recurrence: .daily,
                                                 times: ["08:00"],
                                                 days: nil)))
    }

    func testAmoxicillinStyleActionWithNullFieldsIsAccepted() {
        let value = json("""
        {"type": "reminder", "title": "Take Amoxicillin 500 mg", "start": null,
         "recurrence": "daily", "times": null, "days": null}
        """)
        XCTAssertEqual(ActionParser.parseAction(value),
                       .action(ActionItem(type: .reminder, title: "Take Amoxicillin 500 mg",
                                          start: nil, recurrence: .daily, times: nil, days: nil)))
    }

    func testNonObjectActionIsRejected() {
        for text in ["5", "0", "true", #""reminder""#, "[]", "[\(Self.validActionText)]"] {
            assertActionRejected(json(text), text)
        }
    }

    func testUnknownTypeIsRejected() {
        for text in [#""alarm""#, #""Reminder""#, #""""#, "{}", "[]"] {
            assertActionRejected(action(["type": text]), text)
        }
    }

    // MARK: - 7.3 title

    func testTitleOfOneAndSixtyCharactersIsAccepted() {
        assertActionAccepted(action(["title": #""A""#]))
        let sixty = String(repeating: "a", count: 60)
        assertActionAccepted(action(["title": "\"\(sixty)\""]))
    }

    func testTitleEmptyTooLongOrNotStringIsRejected() {
        let sixtyOne = String(repeating: "a", count: 61)
        for text in [#""""#, "\"\(sixtyOne)\"", "null", "[]", "{}"] {
            assertActionRejected(action(["title": text]), text)
        }
    }

    // MARK: - 7.4 start

    func testStartWithOffsetZuluFractionalOrNullIsAccepted() {
        for text in [#""2026-12-03T08:00:00-05:00""#, #""2026-12-03T13:00:00+08:00""#,
                     #""2026-12-03T13:00:00Z""#, #""2026-12-03T13:00:00.250Z""#, "null"] {
            assertActionAccepted(action(["start": text]), text)
        }
    }

    func testStartWithoutOffsetOrNotDateTimeIsRejected() {
        for text in [#""2026-12-03T08:00:00""#,          // offsetless
                     #""2026-12-03T08:00:00-0500""#,     // only Z or ±HH:MM accepted
                     #""2026-12-03""#, #""08:00""#, #""tomorrow at 8""#, #""""#,
                     #""2026-13-03T08:00:00Z""#, "[]", "{}"] {
            assertActionRejected(action(["start": text]), text)
        }
    }

    // MARK: - 7.5 recurrence

    func testRecurrenceValuesAndNullAreAccepted() {
        let expected: [String: Recurrence?] = [#""daily""#: .daily, #""weekly""#: .weekly,
                                               #""none""#: Recurrence.none, "null": nil]
        for (text, recurrence) in expected {
            guard case .action(let item) = ActionParser.parseAction(action(["recurrence": text])) else {
                XCTFail("Expected acceptance for recurrence \(text)")
                continue
            }
            XCTAssertEqual(item.recurrence, recurrence, text)
        }
    }

    func testUnknownRecurrenceIsRejected() {
        for text in [#""monthly""#, #""Daily""#, #""""#, "[]", "{}"] {
            assertActionRejected(action(["recurrence": text]), text)
        }
    }

    // MARK: - 7.6 times

    func testTimesInRangeEmptyOrNullAreAccepted() {
        guard case .action(let item) = ActionParser.parseAction(action(["times": #"["00:00", "08:00", "23:59"]"#])) else {
            return XCTFail("Expected acceptance")
        }
        XCTAssertEqual(item.times, ["00:00", "08:00", "23:59"])
        assertActionAccepted(action(["times": "[]"]))
        assertActionAccepted(action(["times": "null"]))
    }

    func testTimesOutOfRangeOrMalformedAreRejected() {
        for text in [#"["24:00"]"#, #"["7:5"]"#, #"["12:60"]"#, #"["8:00"]"#, #"["08:00:00"]"#,
                     #"["08-00"]"#, #"["8 AM"]"#, #"["٠٨:٠٠"]"#, #"["08:00", "25:00"]"#,
                     #"[null]"#, #""08:00""#, "{}"] {
            assertActionRejected(action(["times": text]), text)
        }
    }

    // MARK: - 7.7 days

    func testDaysFromMonToSunEmptyOrNullAreAccepted() {
        guard case .action(let item) = ActionParser.parseAction(
            action(["days": #"["mon", "tue", "wed", "thu", "fri", "sat", "sun"]"#])) else {
            return XCTFail("Expected acceptance")
        }
        XCTAssertEqual(item.days, [.mon, .tue, .wed, .thu, .fri, .sat, .sun])
        assertActionAccepted(action(["days": "[]"]))
        assertActionAccepted(action(["days": "null"]))
    }

    func testUnknownDaysAreRejected() {
        for text in [#"["Mon"]"#, #"["monday"]"#, #"["mon", "xyz"]"#, #"[null]"#, #""mon""#, "{}"] {
            assertActionRejected(action(["days": text]), text)
        }
    }

    // MARK: - 7.8 missing keys

    func testEachMissingActionKeyIsRejected() {
        XCTAssertEqual(ActionParser.actionKeys.count, 6)
        for key in ActionParser.actionKeys {
            assertActionRejected(action(removing: [key]), "missing \(key)")
        }
    }

    func testAllSixKeysPresentWithNullsIsAccepted() {
        let value = json(#"{"type": "event", "title": "Dentist", "start": null, "recurrence": null, "times": null, "days": null}"#)
        XCTAssertEqual(ActionParser.parseAction(value),
                       .action(ActionItem(type: .event, title: "Dentist",
                                          start: nil, recurrence: nil, times: nil, days: nil)))
    }

    // MARK: - Numbers and booleans are never strings

    func testNumericAndBooleanValuesAreNotAcceptedAsStrings() {
        let cases: [(String, String)] = [
            ("type", "1"), ("type", "true"),
            ("title", "5"), ("title", "true"), ("title", "0"),
            ("start", "20261203"), ("start", "false"),
            ("recurrence", "1"), ("recurrence", "true"),
            ("times", "[800]"), ("times", "[true]"),
            ("days", "[1]"), ("days", "[false]")
        ]
        for (key, text) in cases {
            assertActionRejected(action([key: text]), "\(key): \(text)")
        }

        let options = #"[{"label": 1, "start": "2026-12-03T08:00:00-05:00"}]"#
        assertClarificationRejected(clarification(["options": options]), "label: 1")
        let optionStart = #"[{"label": "8:00 AM", "start": 1764766800}]"#
        assertClarificationRejected(clarification(["options": optionStart]), "start: number")
        assertClarificationRejected(clarification(["field": "1"]), "field: 1")
        assertClarificationRejected(clarification(["reason": "true"]), "reason: true")
    }

    // MARK: - 7.9 needsClarification shape, field, reason

    func testNullClarificationIsAbsent() {
        XCTAssertEqual(ActionParser.parseClarification(json("null")), .absent)
    }

    func testMissingClarificationValueIsRejected() {
        assertClarificationRejected(nil)
    }

    func testValidClarificationIsAccepted() {
        let expected = NeedsClarification(options: [
            ClarificationOption(label: "8:00 AM", start: "2026-12-03T08:00:00-05:00"),
            ClarificationOption(label: "8:00 PM", start: "2026-12-03T20:00:00-05:00")
        ])
        XCTAssertEqual(ActionParser.parseClarification(clarification()), .clarification(expected))
    }

    func testNonObjectClarificationIsRejected() {
        for text in ["5", "true", #""start""#, "[]", "[\(Self.validClarificationText)]"] {
            assertClarificationRejected(json(text), text)
        }
    }

    func testOtherFieldOrReasonIsRejected() {
        for text in [#""time""#, #""Start""#, #""""#, "null"] {
            assertClarificationRejected(clarification(["field": text]), "field \(text)")
        }
        for text in [#""ambiguous""#, #""ambiguous-date""#, #""""#, "null"] {
            assertClarificationRejected(clarification(["reason": text]), "reason \(text)")
        }
    }

    func testEachMissingClarificationKeyIsRejected() {
        for key in ["field", "reason", "options"] {
            assertClarificationRejected(clarification(removing: [key]), "missing \(key)")
        }
    }

    // MARK: - 7.10 options

    func testSingleOptionWithZuluStartIsAccepted() {
        let options = #"[{"label": "8:00 AM", "start": "2026-12-03T13:00:00Z"}]"#
        XCTAssertEqual(ActionParser.parseClarification(clarification(["options": options])),
                       .clarification(NeedsClarification(options: [
                           ClarificationOption(label: "8:00 AM", start: "2026-12-03T13:00:00Z")
                       ])))
    }

    func testEmptyOrNonArrayOptionsAreRejected() {
        for text in ["[]", "null", #""8:00 AM""#, "{}"] {
            assertClarificationRejected(clarification(["options": text]), text)
        }
    }

    func testInvalidOptionItemsAreRejected() {
        let good = #"{"label": "8:00 AM", "start": "2026-12-03T08:00:00-05:00"}"#
        let bad = [
            #"{"label": "", "start": "2026-12-03T08:00:00-05:00"}"#,        // empty label
            #"{"start": "2026-12-03T08:00:00-05:00"}"#,                     // missing label
            #"{"label": null, "start": "2026-12-03T08:00:00-05:00"}"#,      // null label
            #"{"label": "8:00 AM", "start": "2026-12-03T08:00:00"}"#,       // offsetless start
            #"{"label": "8:00 AM", "start": null}"#,                        // null start
            #"{"label": "8:00 AM"}"#,                                       // missing start
            #""8:00 AM""#,                                                  // not an object
            "null"
        ]
        for item in bad {
            assertClarificationRejected(clarification(["options": "[\(item)]"]), item)
            assertClarificationRejected(clarification(["options": "[\(good), \(item)]"]), "mixed \(item)")
        }
    }
}
