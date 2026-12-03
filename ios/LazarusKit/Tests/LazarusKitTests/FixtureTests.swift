import Foundation
import XCTest
@testable import LazarusKit

// Fixture tests for Mock_API and Fixtures (Requirement 13.1, 13.3–13.9; Requirement 6.15).
// Every response scenario is routed through the same ResponseValidator used in Live_Mode (13.9),
// with a deterministic `newId` so Unknown_Result values can be compared exactly.
final class FixtureTests: XCTestCase {

    private static let generatedId = "req_test_fixture"
    private let validator = ResponseValidator(newId: { FixtureTests.generatedId })
    private let mock = MockAPI()

    // MARK: - Helpers

    /// The raw bytes Mock_API returns for a response scenario; fails the test for any other outcome.
    private func bytes(for scenario: FixtureScenario,
                       file: StaticString = #filePath,
                       line: UInt = #line) -> Data? {
        guard case .success(let data) = mock.outcome(for: scenario) else {
            XCTFail("Expected .success bytes for \(scenario)", file: file, line: line)
            return nil
        }
        return data
    }

    /// Mock_API bytes for `scenario`, validated as Fixture_Mode does.
    private func validated(_ scenario: FixtureScenario,
                           file: StaticString = #filePath,
                           line: UInt = #line) -> ExplainResponse? {
        guard let data = bytes(for: scenario, file: file, line: line) else { return nil }
        return validator.validate(bytes: data, source: .fixture)
    }

    private func jsonObject(_ data: Data,
                            file: StaticString = #filePath,
                            line: UInt = #line) -> [String: Any]? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            XCTFail("Fixture bytes are not a JSON object", file: file, line: line)
            return nil
        }
        return object
    }

    // MARK: - Scenarios (13.1)

    func testFiveScenariosWithUSPSScamAsDefault() {
        XCTAssertEqual(FixtureScenario.allCases,
                       [.uspsScam, .amoxicillin, .foreignMenu, .malformed, .networkError])
        XCTAssertEqual(FixtureScenario.defaultScenario, .uspsScam)
        XCTAssertEqual(FixtureScenario.defaultScenario.displayName, "USPS scam text")
    }

    func testDisplayNamesMatchGlossary() {
        XCTAssertEqual(FixtureScenario.allCases.map { $0.displayName }, [
            "USPS scam text",
            "Amoxicillin 500 mg bottle",
            "Foreign menu",
            "Malformed response",
            "Network error"
        ])
    }

    func testMockAPIReturnsFixtureBytesForEachResponseScenario() {
        XCTAssertEqual(mock.outcome(for: .uspsScam), .success(Fixtures.uspsScam))
        XCTAssertEqual(mock.outcome(for: .amoxicillin), .success(Fixtures.amoxicillin))
        XCTAssertEqual(mock.outcome(for: .foreignMenu), .success(Fixtures.foreignMenu))
        XCTAssertEqual(mock.outcome(for: .malformed), .success(Fixtures.malformed))
        XCTAssertEqual(Fixtures.uspsScam, Fixtures.uspsExample)
    }

    // MARK: - USPS scam text (13.3, 6.15)

    func testUSPSScamValidatesUnchanged() {
        let expected = ExplainResponse(
            requestId: "req_ex1",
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
            risk: Risk(level: .high,
                       category: .delivery,
                       advice: "Forward the text to 7726, then report it at ReportFraud.ftc.gov. "
                           + "Track packages only on the USPS website you type in yourself."))
        guard let result = validated(.uspsScam) else { return }
        XCTAssertEqual(result, expected)
        XCTAssertEqual(validator.validate(bytes: Fixtures.uspsExample, source: .fixture), expected)
    }

    func testUSPSScamIsHighDeliveryAndMentionsOfficialChannels() {
        guard let result = validated(.uspsScam) else { return }
        XCTAssertEqual(result.kind, .message)
        XCTAssertEqual(result.risk?.level, .high)
        XCTAssertEqual(result.risk?.category, .delivery)
        XCTAssertNil(result.action)
        let text = (result.sentences + [result.risk?.advice ?? ""]).joined(separator: " ")
        XCTAssertTrue(text.contains("7726"))
        XCTAssertTrue(text.contains("ReportFraud.ftc.gov"))
    }

    // MARK: - Amoxicillin 500 mg bottle (13.4, 6.15)

    func testAmoxicillinValidatesUnchanged() {
        let expected = ExplainResponse(
            requestId: "req_fixture_amoxicillin",
            source: .fixture,
            kind: .medicine,
            title: "Amoxicillin 500 mg capsules",
            keyPoints: [
                "Take 1 capsule by mouth once daily",
                "Take with a full glass of water",
                "Refills printed: 0"
            ],
            sentences: [
                "The label says to take one capsule by mouth once a day with water.",
                "The label does not print a time, so please choose one on the card.",
                "If you have questions about this medicine, ask your pharmacist or doctor."
            ],
            action: ActionItem(type: .reminder,
                               title: "Take Amoxicillin 500 mg",
                               start: nil,
                               recurrence: .daily,
                               times: nil,
                               days: nil),
            needsClarification: nil,
            risk: nil)
        guard let result = validated(.amoxicillin) else { return }
        XCTAssertEqual(result, expected)
    }

    func testAmoxicillinIsDailyReminderWithNoStartOrTimes() {
        guard let result = validated(.amoxicillin) else { return }
        XCTAssertEqual(result.kind, .medicine)
        XCTAssertNil(result.risk)
        XCTAssertEqual(result.action?.type, .reminder)
        XCTAssertEqual(result.action?.recurrence, .daily)
        XCTAssertNotNil(result.action)
        XCTAssertNil(result.action?.start)
        XCTAssertNil(result.action?.times)
    }

    // MARK: - Foreign menu (13.5, 6.15)

    func testForeignMenuValidatesUnchangedInEnglish() {
        let expected = ExplainResponse(
            requestId: "req_fixture_menu",
            source: .fixture,
            kind: .menu,
            title: "Restaurant menu in Spanish",
            keyPoints: [
                "Grilled chicken with rice",
                "Vegetable soup of the day",
                "Fruit salad for dessert"
            ],
            sentences: [
                "This looks like a restaurant menu written in Spanish.",
                "It lists grilled chicken with rice, a vegetable soup, and a fruit salad.",
                "If you have food allergies, ask the staff about the ingredients."
            ],
            action: nil,
            needsClarification: nil,
            risk: nil)
        guard let result = validated(.foreignMenu) else { return }
        XCTAssertEqual(result, expected)
        XCTAssertEqual(result.kind, .menu)
        XCTAssertNil(result.risk)
        XCTAssertNil(result.action)
    }

    // MARK: - Malformed response (13.6)

    func testMalformedYieldsExactUnknownResultWithRawRequestId() {
        guard let result = validated(.malformed) else { return }
        let expected = UnknownResult.make(source: .fixture,
                                          rawRequestId: "req_fixture_malformed",
                                          newId: { FixtureTests.generatedId })
        XCTAssertEqual(result, expected)
        XCTAssertEqual(result.requestId, "req_fixture_malformed")
        XCTAssertEqual(result.kind, .unclear)
        XCTAssertEqual(result.risk?.level, .unknown)
        XCTAssertEqual(result.risk?.category, .other)
        XCTAssertNil(result.action)
    }

    // MARK: - Network error (13.7)

    func testNetworkErrorIsRetryableNetwork() {
        XCTAssertEqual(mock.outcome(for: .networkError), .retryable(.network))
    }

    // MARK: - source "fixture" (13.8)

    func testEveryFixtureHasSourceFixtureInRawJSON() {
        let all: [(String, Data)] = [
            ("uspsExample", Fixtures.uspsExample),
            ("uspsScam", Fixtures.uspsScam),
            ("amoxicillin", Fixtures.amoxicillin),
            ("foreignMenu", Fixtures.foreignMenu),
            ("malformed", Fixtures.malformed)
        ]
        for (name, data) in all {
            guard let object = jsonObject(data) else { continue }
            XCTAssertEqual(object["source"] as? String, "fixture", "\(name) source")
        }
    }

    func testEveryResponseScenarioValidatesWithSourceFixture() {
        for scenario in FixtureScenario.allCases where scenario != .networkError {
            guard let data = bytes(for: scenario),
                  let object = jsonObject(data) else { continue }
            XCTAssertEqual(object["source"] as? String, "fixture", "\(scenario) raw source")
            XCTAssertEqual(validator.validate(bytes: data, source: .fixture).source, .fixture,
                           "\(scenario) validated source")
        }
    }
}
