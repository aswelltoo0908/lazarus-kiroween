import Foundation
import XCTest
@testable import LazarusKit

// Unit tests for ResponseValidator (docs/api-contract.md v1, §4, §5, §6.3, §8, §12; Requirement 6).
// The base input is a test-local copy of the §12 USPS example. Each case mutates a Swift dictionary,
// serializes it with JSONSerialization, and validates the bytes. Unknown_Result values are compared
// exactly against `UnknownResult.make(...)` with a deterministic `newId`.
final class ValidatorUnitTests: XCTestCase {

    // MARK: - Fixtures and helpers

    private static let generatedId = "req_test"
    private static let baseRequestId = "req_ex1"
    private static let baseAdvice =
        "Forward the text to 7726, then report it at ReportFraud.ftc.gov. "
        + "Track packages only on the USPS website you type in yourself."

    private let validator = ResponseValidator(newId: { ValidatorUnitTests.generatedId })

    /// The §12 USPS example response.
    private func base() -> [String: Any] {
        return [
            "requestId": ValidatorUnitTests.baseRequestId,
            "source": "fixture",
            "kind": "message",
            "title": "Text claiming to be from USPS",
            "keyPoints": [
                "Says a package is held for an unpaid fee",
                "Asks you to tap a link to pay",
                "Sent from an unknown number"
            ],
            "sentences": [
                "This text shows common signs of a delivery scam.",
                "Do not tap the link or reply to it.",
                "Forward it to 7726, then report it at ReportFraud.ftc.gov."
            ],
            "action": NSNull(),
            "needsClarification": NSNull(),
            "risk": [
                "level": "high",
                "category": "delivery",
                "advice": ValidatorUnitTests.baseAdvice
            ]
        ]
    }

    /// The validated value expected for `base()`.
    private func expectedBase() -> ExplainResponse {
        return ExplainResponse(
            requestId: ValidatorUnitTests.baseRequestId,
            source: .fixture,
            kind: .message,
            title: "Text claiming to be from USPS",
            keyPoints: [
                "Says a package is held for an unpaid fee",
                "Asks you to tap a link to pay",
                "Sent from an unknown number"
            ],
            sentences: [
                "This text shows common signs of a delivery scam.",
                "Do not tap the link or reply to it.",
                "Forward it to 7726, then report it at ReportFraud.ftc.gov."
            ],
            action: nil,
            needsClarification: nil,
            risk: Risk(level: .high, category: .delivery, advice: ValidatorUnitTests.baseAdvice))
    }

    /// `base()` with `changes` applied to the top level.
    private func base(_ changes: [String: Any]) -> [String: Any] {
        var object = base()
        for (key, value) in changes { object[key] = value }
        return object
    }

    /// `base()` with `changes` applied to the `risk` object.
    private func baseWithRisk(_ changes: [String: Any]) -> [String: Any] {
        var risk = (base()["risk"] as? [String: Any]) ?? [:]
        for (key, value) in changes { risk[key] = value }
        return base(["risk": risk])
    }

    private func serialize(_ object: Any, file: StaticString = #filePath, line: UInt = #line) -> Data {
        do {
            return try JSONSerialization.data(withJSONObject: object, options: [])
        } catch {
            XCTFail("Test object did not serialize: \(error)", file: file, line: line)
            return Data()
        }
    }

    private func validate(_ object: [String: Any], source: Source = .live) -> ExplainResponse {
        return validator.validate(bytes: serialize(object), source: source)
    }

    private func words(_ count: Int, ending: String = "") -> String {
        return Array(repeating: "word", count: count).joined(separator: " ") + ending
    }

    /// Asserts that the bytes yield exactly the Unknown_Result for both caller sources, with
    /// `requestId` equal to `rawRequestId` when it is non-empty, else the injected `newId()` value.
    private func assertUnknown(bytes: Data,
                               rawRequestId: String?,
                               _ message: String = "",
                               file: StaticString = #filePath,
                               line: UInt = #line) {
        for source in [Source.live, Source.fixture] {
            let result = validator.validate(bytes: bytes, source: source)
            let expected = UnknownResult.make(source: source,
                                              rawRequestId: rawRequestId,
                                              newId: { ValidatorUnitTests.generatedId })
            XCTAssertEqual(result, expected, "\(message) [source: \(source.rawValue)]", file: file, line: line)
        }
    }

    private func assertUnknown(_ object: [String: Any],
                               rawRequestId: String? = ValidatorUnitTests.baseRequestId,
                               _ message: String = "",
                               file: StaticString = #filePath,
                               line: UInt = #line) {
        assertUnknown(bytes: serialize(object, file: file, line: line),
                      rawRequestId: rawRequestId, message, file: file, line: line)
    }

    // MARK: - Unknown_Result content (§8)

    func testUnknownResultMatchesContractFallback() {
        let result = UnknownResult.make(source: .live, rawRequestId: nil, newId: { "req_x" })
        XCTAssertEqual(result.requestId, "req_x")
        XCTAssertEqual(result.source, .live)
        XCTAssertEqual(result.kind, .unclear)
        XCTAssertEqual(result.title, "Could not check this")
        XCTAssertEqual(result.keyPoints, [])
        XCTAssertEqual(result.sentences, [
            "I could not check this clearly enough to give a result.",
            "If it asks for money or personal details, contact the sender through their official website or phone number."
        ])
        XCTAssertNil(result.action)
        XCTAssertNil(result.needsClarification)
        XCTAssertEqual(result.risk, Risk(level: .unknown, category: .other,
                                         advice: "If you are unsure, contact the sender through their official website or phone number."))
    }

    // MARK: - Valid input (6.4, 6.15)

    func testUSPSExampleValidatesUnchanged() {
        XCTAssertEqual(validate(base(), source: .live), expectedBase())
        XCTAssertEqual(validate(base(), source: .fixture), expectedBase())
    }

    func testValidLiveSourceIsKept() {
        XCTAssertEqual(validate(base(["source": "live"]), source: .fixture).source, .live)
    }

    func testUndocumentedKeysAreIgnored() {
        var object = base(["debug": ["model": "x"], "extraNumber": 3])
        var risk = (object["risk"] as? [String: Any]) ?? [:]
        risk["score"] = 0.9
        object["risk"] = risk
        XCTAssertEqual(validate(object), expectedBase())
    }

    func testNonMessageKindWithNullRiskIsValid() {
        let result = validate(base(["kind": "menu", "risk": NSNull()]))
        XCTAssertEqual(result.kind, .menu)
        XCTAssertNil(result.risk)
        XCTAssertEqual(result.title, "Text claiming to be from USPS")
    }

    func testPresentActionAndClarificationAreParsed() {
        let action: [String: Any] = [
            "type": "reminder", "title": "Take Amoxicillin 500 mg", "start": NSNull(),
            "recurrence": "daily", "times": NSNull(), "days": NSNull()
        ]
        let clarification: [String: Any] = [
            "field": "start", "reason": "ambiguous-ampm",
            "options": [
                ["label": "8:00 AM", "start": "2026-12-03T08:00:00-05:00"],
                ["label": "8:00 PM", "start": "2026-12-03T20:00:00-05:00"]
            ]
        ]
        let result = validate(base(["kind": "medicine", "risk": NSNull(),
                                    "action": action, "needsClarification": clarification]))
        XCTAssertEqual(result.action, ActionItem(type: .reminder, title: "Take Amoxicillin 500 mg",
                                                 start: nil, recurrence: .daily, times: nil, days: nil))
        XCTAssertEqual(result.needsClarification, NeedsClarification(options: [
            ClarificationOption(label: "8:00 AM", start: "2026-12-03T08:00:00-05:00"),
            ClarificationOption(label: "8:00 PM", start: "2026-12-03T20:00:00-05:00")
        ]))
    }

    func testActionWithNullTypeIsAbsent() {
        let action: [String: Any] = ["type": NSNull()]
        XCTAssertEqual(validate(base(["action": action])), expectedBase())
    }

    // MARK: - Non-object JSON (6.2)

    func testNonObjectJSONYieldsUnknown() {
        let inputs = ["[1, 2, 3]", "[]", "\"hello\"", "42", "3.5", "true", "null", "", "{", "not json", "{\"a\":}"]
        for text in inputs {
            assertUnknown(bytes: Data(text.utf8), rawRequestId: nil, "input: \(text)")
        }
        assertUnknown(bytes: Data([0xFF, 0xFE, 0x00, 0x7B]), rawRequestId: nil, "binary bytes")
    }

    func testArrayContainingValidObjectYieldsUnknown() {
        assertUnknown(bytes: serialize([base()]), rawRequestId: nil)
    }

    // MARK: - Missing keys and null values (6.3, 6.5)

    func testEachMissingDocumentedKeyYieldsUnknown() {
        for key in ResponseValidator.documentedKeys {
            var object = base()
            object.removeValue(forKey: key)
            let raw: String? = key == "requestId" ? nil : ValidatorUnitTests.baseRequestId
            assertUnknown(object, rawRequestId: raw, "missing \(key)")
        }
        XCTAssertEqual(ResponseValidator.documentedKeys.count, 9)
    }

    func testNullForRequiredNonNullFieldYieldsUnknown() {
        for key in ["requestId", "source", "kind", "title", "keyPoints", "sentences"] {
            let raw: String? = key == "requestId" ? nil : ValidatorUnitTests.baseRequestId
            assertUnknown(base([key: NSNull()]), rawRequestId: raw, "null \(key)")
        }
        for key in ["level", "category", "advice"] {
            assertUnknown(baseWithRisk([key: NSNull()]), "null risk.\(key)")
        }
    }

    // MARK: - requestId and source (6.5)

    func testEmptyRequestIdUsesNewId() {
        assertUnknown(base(["requestId": ""]), rawRequestId: nil)
    }

    func testNonStringRequestIdUsesNewId() {
        assertUnknown(base(["requestId": 123]), rawRequestId: nil)
        assertUnknown(base(["requestId": true]), rawRequestId: nil)
        assertUnknown(base(["requestId": ["req_ex1"]]), rawRequestId: nil)
    }

    func testRawRequestIdIsCarriedIntoUnknown() {
        let object = base(["requestId": "req_raw_42", "title": ""])
        assertUnknown(object, rawRequestId: "req_raw_42")
        XCTAssertEqual(validate(object).requestId, "req_raw_42")
    }

    func testInvalidSourceYieldsUnknownWithCallerSource() {
        for value: Any in ["demo", "", "LIVE", "Fixture", 1, NSNull()] {
            assertUnknown(base(["source": value]), "source: \(value)")
        }
        // The raw source never replaces the caller-supplied source in the fallback.
        let result = validate(base(["source": "fixture", "kind": "letter"]), source: .live)
        XCTAssertEqual(result.source, .live)
    }

    // MARK: - kind (6.6)

    func testUnknownKindYieldsUnknown() {
        for value: Any in ["letter", "", "Message", "MESSAGE", 7] {
            assertUnknown(base(["kind": value]), "kind: \(value)")
        }
    }

    func testEveryDocumentedKindIsAccepted() {
        for kind in ["medicine", "bill", "flyer", "sign", "menu", "manual", "message", "other", "unclear"] {
            XCTAssertEqual(validate(base(["kind": kind])).kind, Kind(rawValue: kind), "kind: \(kind)")
        }
    }

    // MARK: - title (6.7)

    func testTitleLengthBoundaries() {
        assertUnknown(base(["title": ""]), "0 characters")
        XCTAssertEqual(validate(base(["title": "A"])).title, "A")
        let sixty = String(repeating: "A", count: 60)
        XCTAssertEqual(validate(base(["title": sixty])).title, sixty)
        assertUnknown(base(["title": String(repeating: "A", count: 61)]), "61 characters")
    }

    func testNonStringTitleYieldsUnknown() {
        assertUnknown(base(["title": 5]))
        assertUnknown(base(["title": ["Text"]]))
    }

    // MARK: - keyPoints (6.8)

    func testKeyPointWordBoundaries() {
        let eleven = words(11)
        XCTAssertEqual(validate(base(["keyPoints": [eleven]])).keyPoints, [eleven])
        assertUnknown(base(["keyPoints": [words(12)]]), "12 words")
    }

    func testKeyPointCountBoundaries() {
        XCTAssertEqual(validate(base(["keyPoints": [String]()])).keyPoints, [])
        let three = ["One point", "Two point", "Three point"]
        XCTAssertEqual(validate(base(["keyPoints": three])).keyPoints, three)
        assertUnknown(base(["keyPoints": three + ["Four point"]]), "4 items")
    }

    func testNonStringKeyPointsYieldUnknown() {
        assertUnknown(base(["keyPoints": "One point"]), "string instead of array")
        assertUnknown(base(["keyPoints": ["One point", 2]]), "number item")
        assertUnknown(base(["keyPoints": [NSNull()]]), "null item")
    }

    // MARK: - sentences (6.9)

    func testSentenceWordBoundaries() {
        let twentyFive = words(25, ending: ".")
        XCTAssertEqual(validate(base(["sentences": [twentyFive]])).sentences, [twentyFive])
        assertUnknown(base(["sentences": [words(26, ending: ".")]]), "26 words")
    }

    func testSentenceCountBoundaries() {
        assertUnknown(base(["sentences": [String]()]), "0 items")
        XCTAssertEqual(validate(base(["sentences": ["One."]])).sentences, ["One."])
        assertUnknown(base(["sentences": ["One.", "Two.", "Three.", "Four."]]), "4 items")
    }

    func testEmptySentenceYieldsUnknown() {
        assertUnknown(base(["sentences": [""]]), "only item empty")
        assertUnknown(base(["sentences": ["One.", ""]]), "second item empty")
    }

    func testNonStringSentencesYieldUnknown() {
        assertUnknown(base(["sentences": "One."]), "string instead of array")
        assertUnknown(base(["sentences": ["One.", 2]]), "number item")
    }

    // MARK: - Screening (6.10)

    private static let screeningFailures: [(String, String)] = [
        ("https URL", "Pay at https://usps-fee.example now"),
        ("http URL uppercase", "Pay at HTTP://usps-fee.example now"),
        ("path token", "Visit usps.example/pay today"),
        ("bold Markdown", "This is **urgent**"),
        ("backtick", "Tap `here`"),
        ("Markdown link", "See [link](x)"),
        ("heading line", "# Warning"),
        ("list line", "- Pay the fee"),
        ("emoji", "Package held \u{1F4E6}"),
        ("emoji with FE0F", "We love you \u{2764}\u{FE0F}"),
        ("whole word safe", "This link is safe."),
        ("whole word SAFE", "SAFE to tap")
    ]

    func testScreeningRejectsTitle() {
        for (name, text) in ValidatorUnitTests.screeningFailures {
            assertUnknown(base(["title": text]), "title: \(name)")
        }
    }

    func testScreeningRejectsKeyPoints() {
        for (name, text) in ValidatorUnitTests.screeningFailures {
            assertUnknown(base(["keyPoints": ["Sent from an unknown number", text]]), "keyPoints: \(name)")
        }
    }

    func testScreeningRejectsSentences() {
        for (name, text) in ValidatorUnitTests.screeningFailures {
            assertUnknown(base(["sentences": ["This shows signs of a scam.", text]]), "sentences: \(name)")
        }
    }

    func testScreeningRejectsAdvice() {
        for (name, text) in ValidatorUnitTests.screeningFailures {
            assertUnknown(baseWithRisk(["advice": text]), "advice: \(name)")
        }
    }

    func testScreeningAllowsPlainDomainNumberAndUnsafe() {
        let text = "This looks unsafe. Report it at ReportFraud.ftc.gov or forward it to 7726."
        XCTAssertEqual(validate(base(["sentences": [text]])).sentences, [text])
        XCTAssertEqual(validate(baseWithRisk(["advice": text])).risk?.advice, text)
        XCTAssertEqual(validate(base(["title": "Not safety advice"])).title, "Not safety advice")
    }

    // MARK: - risk (6.11, 6.12, 6.13)

    func testMessageWithNullRiskYieldsUnknown() {
        assertUnknown(base(["kind": "message", "risk": NSNull()]))
    }

    func testUnknownLevelOrCategoryYieldsUnknown() {
        for value: Any in ["critical", "", "High", 3] {
            assertUnknown(baseWithRisk(["level": value]), "level: \(value)")
        }
        for value: Any in ["paypal", "payment_app", "paymentApp", "", "Delivery", 3] {
            assertUnknown(baseWithRisk(["category": value]), "category: \(value)")
        }
    }

    func testEveryDocumentedLevelAndCategoryIsAccepted() {
        for level in ["high", "medium", "low", "unknown"] {
            XCTAssertEqual(validate(baseWithRisk(["level": level])).risk?.level, RiskLevel(rawValue: level))
        }
        for category in ["delivery", "toll", "bank", "payment-app", "irs", "job", "crypto",
                         "romance", "medicare", "other"] {
            XCTAssertEqual(validate(baseWithRisk(["category": category])).risk?.category,
                           RiskCategory(rawValue: category))
        }
    }

    func testRiskShapeFailuresYieldUnknown() {
        assertUnknown(base(["risk": "high"]), "risk string")
        assertUnknown(base(["risk": ["high"]]), "risk array")
        assertUnknown(base(["risk": 1]), "risk number")
        assertUnknown(baseWithRisk(["advice": ""]), "empty advice")
        assertUnknown(baseWithRisk(["advice": 5]), "number advice")
        for key in ["level", "category", "advice"] {
            var risk = (base()["risk"] as? [String: Any]) ?? [:]
            risk.removeValue(forKey: key)
            assertUnknown(base(["risk": risk]), "missing risk.\(key)")
        }
    }

    func testAdviceSentenceCountBoundaries() {
        let two = "Do not tap the link. Report it at ReportFraud.ftc.gov."
        XCTAssertEqual(validate(baseWithRisk(["advice": two])).risk?.advice, two)
        assertUnknown(baseWithRisk(["advice": "Do not tap the link. Do not reply. Report it at ReportFraud.ftc.gov."]),
                      "3 sentences")
    }

    func testAdviceSentenceWordBoundaries() {
        let twentyFive = words(25, ending: ".") + " Report it."
        XCTAssertEqual(validate(baseWithRisk(["advice": twentyFive])).risk?.advice, twentyFive)
        assertUnknown(baseWithRisk(["advice": words(26, ending: ".") + " Report it."]), "26-word sentence")
        assertUnknown(baseWithRisk(["advice": words(26)]), "26 words, no terminator")
    }

    // MARK: - action and needsClarification (6.14)

    func testActionRejectionYieldsUnknown() {
        assertUnknown(base(["action": 5]), "action number")
        assertUnknown(base(["action": "reminder"]), "action string")
        assertUnknown(base(["action": [String]()]), "action array")
        let badType: [String: Any] = [
            "type": "alarm", "title": "Take pills", "start": NSNull(),
            "recurrence": NSNull(), "times": NSNull(), "days": NSNull()
        ]
        assertUnknown(base(["action": badType]), "action type alarm")
        let missingDays: [String: Any] = [
            "type": "reminder", "title": "Take pills", "start": NSNull(),
            "recurrence": "daily", "times": ["08:00"]
        ]
        assertUnknown(base(["action": missingDays]), "action missing days")
        let badTime: [String: Any] = [
            "type": "reminder", "title": "Take pills", "start": NSNull(),
            "recurrence": "daily", "times": ["24:00"], "days": NSNull()
        ]
        assertUnknown(base(["action": badTime]), "action time 24:00")
    }

    func testClarificationRejectionYieldsUnknown() {
        assertUnknown(base(["needsClarification": "x"]), "clarification string")
        assertUnknown(base(["needsClarification": 1]), "clarification number")
        let emptyOptions: [String: Any] = ["field": "start", "reason": "ambiguous-ampm", "options": [Any]()]
        assertUnknown(base(["needsClarification": emptyOptions]), "empty options")
        let badReason: [String: Any] = [
            "field": "start", "reason": "unclear",
            "options": [["label": "8:00 AM", "start": "2026-12-03T08:00:00-05:00"]]
        ]
        assertUnknown(base(["needsClarification": badReason]), "bad reason")
    }
}
