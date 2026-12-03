import Foundation
import XCTest
@testable import LazarusKit

// Mock_API Ask/Write routing (voice-assistant Requirements 17.4, 17.6–17.10, 17.12, 19.1).
final class MockAPIAskWriteTests: XCTestCase {

    private let mock = MockAPI()
    private let askValidator = AskValidator(newId: { "req_generated" })
    private let writeValidator = WriteValidator()
    private let zone = TimeZone(identifier: "America/Los_Angeles")!
    private let now = Date(timeIntervalSince1970: 1_796_000_000) // fixed instant

    private let routedScenarios: [FixtureScenario] = [.uspsScam, .amoxicillin, .foreignMenu]

    // MARK: - Helpers

    private func askResponse(_ text: String, _ scenario: FixtureScenario = .uspsScam,
                             file: StaticString = #filePath, line: UInt = #line) -> AskResponse? {
        guard case .success(let data) = mock.askOutcome(for: scenario, text: text, now: now, timeZone: zone) else {
            XCTFail("Expected .success for \(text)", file: file, line: line)
            return nil
        }
        guard case .ok(let response) = askValidator.validate(bytes: data, source: .fixture) else {
            XCTFail("Ask fixture did not validate as .ok for \(text)", file: file, line: line)
            return nil
        }
        XCTAssertEqual(response.source, .fixture, file: file, line: line)
        return response
    }

    private func writeRequest(op: WriteOperation, text: String) -> WriteRequest {
        return WriteRequest.make(op: op, tone: .polite, target: .spanish, text: text)
    }

    private func writeResponse(_ request: WriteRequest, _ scenario: FixtureScenario = .uspsScam,
                               file: StaticString = #filePath, line: UInt = #line) -> WriteResponse? {
        guard case .success(let data) = mock.writeOutcome(for: scenario, request: request) else {
            XCTFail("Expected .success for \(request.op)", file: file, line: line)
            return nil
        }
        guard case .ok(let response) = writeValidator.validate(bytes: data, source: .fixture) else {
            XCTFail("Write fixture did not validate as .ok for \(request.op)", file: file, line: line)
            return nil
        }
        XCTAssertEqual(response.source, .fixture, file: file, line: line)
        return response
    }

    private func assertReminder(_ text: String, title: String,
                                file: StaticString = #filePath, line: UInt = #line) {
        guard let response = askResponse(text, file: file, line: line) else { return }
        XCTAssertEqual(response.requestId, AskFixtures.reminderRequestId, file: file, line: line)
        XCTAssertEqual(response.action?.title, title, file: file, line: line)
        XCTAssertNotNil(response.needsClarification, file: file, line: line)
    }

    private func assertGenericAsk(_ text: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        guard let response = askResponse(text, file: file, line: line) else { return }
        XCTAssertEqual(response.requestId, AskFixtures.genericRequestId, file: file, line: line)
        XCTAssertNil(response.action, file: file, line: line)
        XCTAssertNil(response.needsClarification, file: file, line: line)
    }

    // MARK: - Ask routing

    func testDailyReminderRoutesToDailyReminderFixture() {
        assertReminder("Remind me every day at 8", title: "Daily reminder")
    }

    func testPillReminderRoutesToTakeMyPills() {
        assertReminder("Remind me to take my pill at 8", title: "Take my pills")
    }

    func testReminderRoutingIsCaseInsensitive() {
        assertReminder("REMIND ME EVERY DAY AT 8", title: "Daily reminder")
    }

    func testRemindAt18AndAt80RouteToGeneric() {
        assertGenericAsk("remind me at 18")
        assertGenericAsk("remind me at 80")
    }

    func testTextWithoutRemindRoutesToGeneric() {
        assertGenericAsk("What time is it at 8")
        assertGenericAsk("Hello there")
    }

    func testReminderRoutingAppliesToAllRoutedScenarios() {
        for scenario in routedScenarios {
            let response = askResponse("Remind me every day at 8", scenario)
            XCTAssertEqual(response?.action?.title, "Daily reminder", "\(scenario)")
        }
    }

    // MARK: - Write routing

    func testMayaEmailWithRewriteAndToneRoutesToBluntEmail() {
        for op in [WriteOperation.rewrite, .tone] {
            let request = writeRequest(op: op, text: Copy.writePresetText)
            XCTAssertEqual(request.text, "I need an extension. The deadline is unfair. Reply today.")
            let response = writeResponse(request)
            XCTAssertEqual(response?.requestId, "req_ex4", "\(op)")
            XCTAssertEqual(response?.result, WriteFixtures.bluntEmailResult, "\(op)")
        }
    }

    func testMayaEmailWithSummarizeAndTranslateRoutesToGenericWrite() {
        for op in [WriteOperation.summarize, .translate] {
            let response = writeResponse(writeRequest(op: op, text: Copy.writePresetText))
            XCTAssertEqual(response?.requestId, "req_fixture_write_generic", "\(op)")
            XCTAssertEqual(response?.result, Copy.writeFixtureGenericResult, "\(op)")
        }
    }

    func testRewriteWithoutExtensionRoutesToGenericWrite() {
        let response = writeResponse(writeRequest(op: .rewrite, text: "Please send the report."))
        XCTAssertEqual(response?.requestId, "req_fixture_write_generic")
    }

    func testWriteRoutingAppliesToAllRoutedScenarios() {
        for scenario in routedScenarios {
            let response = writeResponse(writeRequest(op: .rewrite, text: Copy.writePresetText), scenario)
            XCTAssertEqual(response?.result, WriteFixtures.bluntEmailResult, "\(scenario)")
        }
    }

    // MARK: - Malformed and network error

    func testMalformedScenarioFailsBothValidators() {
        guard case .success(let askBytes) = mock.askOutcome(for: .malformed, text: "Remind me at 8",
                                                            now: now, timeZone: zone) else {
            return XCTFail("Expected .success for malformed ask")
        }
        guard case .unknown(let unknown) = askValidator.validate(bytes: askBytes, source: .fixture) else {
            return XCTFail("Malformed ask bytes must fail Ask_Validator")
        }
        XCTAssertEqual(unknown.source, .fixture)

        let request = writeRequest(op: .rewrite, text: Copy.writePresetText)
        guard case .success(let writeBytes) = mock.writeOutcome(for: .malformed, request: request) else {
            return XCTFail("Expected .success for malformed write")
        }
        XCTAssertEqual(writeValidator.validate(bytes: writeBytes, source: .fixture), .unknown)
    }

    func testNetworkErrorScenarioIsRetryableNetwork() {
        XCTAssertEqual(mock.askOutcome(for: .networkError, text: "Remind me at 8", now: now, timeZone: zone),
                       .retryable(.network))
        let request = writeRequest(op: .rewrite, text: Copy.writePresetText)
        XCTAssertEqual(mock.writeOutcome(for: .networkError, request: request), .retryable(.network))
    }

    // MARK: - FixtureScenario raw values (spec #1, 12.6)

    func testFixtureScenarioRawValuesUnchanged() {
        XCTAssertEqual(FixtureScenario.allCases.map { $0.rawValue },
                       ["uspsScam", "amoxicillin", "foreignMenu", "malformed", "networkError"])
        XCTAssertEqual(FixtureScenario.defaultScenario, .uspsScam)
    }
}
