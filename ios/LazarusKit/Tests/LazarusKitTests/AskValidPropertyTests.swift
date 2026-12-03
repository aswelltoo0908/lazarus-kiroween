import Foundation
import XCTest
@testable import LazarusKit

// Feature: voice-assistant, Property 3: Valid ask responses are accepted unchanged
//
// For any response that satisfies every Requirement 7 rule, `AskValidator.validate(bytes:source:)`
// returns `.ok` with an AskResponse whose requestId, source, sentences, action, and needsClarification
// equal the values carried in the input. The §12 voice-reminder example, AskFixtures.voiceReminder (any
// `now`, any time zone) and AskFixtures.generic pass through unchanged. The caller-supplied source only
// matters for the Unknown result; a valid response keeps its own `source`.
//
// Validates: Requirements 7.3, 7.9, 19.2
final class AskValidPropertyTests: XCTestCase {
    private static let generatedId = "req_generated"
    private let validator = AskValidator(newId: { AskValidPropertyTests.generatedId })

    static let propertyName = "Feature: voice-assistant, Property 3: Valid ask responses are accepted unchanged"

    private static let zoneIDs = [
        "UTC", "Asia/Kolkata", "Asia/Kathmandu", "America/St_Johns", "America/New_York",
        "America/Los_Angeles", "Europe/London", "Europe/Berlin", "Australia/Lord_Howe",
        "Pacific/Auckland", "Pacific/Chatham", "Asia/Tokyo", "Asia/Shanghai", "Pacific/Kiritimati",
        "Pacific/Pago_Pago"
    ]
    private static let titles = ["Take my pills", "Daily reminder", "Call Maya", "药 time", "Café ☕ visit", "A"]

    // MARK: - Generated valid responses

    func testValidAskResponsesAreAcceptedUnchanged() {
        var styles = Set<String>()
        var sawClarification = false
        var sawActionNil = false
        var sawActionPresent = false
        var sawLive = false
        var sawFixture = false

        runProperty(name: AskValidPropertyTests.propertyName, cases: 1000) { c in
            // Alternate between the general generator and the reminder style so both are well covered.
            let generated = c.index % 4 == 0 ? AskWriteGenerators.askReminderStyle(&c.rng)
                                              : AskWriteGenerators.askValid(&c.rng)
            c.record(input: generated)

            guard let expected = generated.expectedValid else {
                c.fail("generator returned a case without a .valid expectation")
                return
            }
            styles.insert(generated.label)
            if expected.needsClarification != nil { sawClarification = true }
            if expected.action == nil { sawActionNil = true } else { sawActionPresent = true }
            if expected.source == .live { sawLive = true } else { sawFixture = true }

            for source in [Source.live, Source.fixture] {
                let result = validator.validate(bytes: generated.bytes, source: source)
                guard case .ok(let actual) = result else {
                    c.fail("validate(source: .\(source.rawValue)) did not return .ok: \(result)")
                    continue
                }
                AskValidPropertyTests.compare(actual, expected, c, "validate(source: .\(source.rawValue))")
            }
        }

        XCTAssertTrue(sawClarification && sawActionNil && sawActionPresent && sawLive && sawFixture,
                      "[PBT] \(AskValidPropertyTests.propertyName): generator coverage gap "
                        + "(clarification \(sawClarification), action nil \(sawActionNil), "
                        + "action present \(sawActionPresent), live \(sawLive), fixture \(sawFixture))")
    }

    // MARK: - voiceReminder across random now and time zones

    func testVoiceReminderFixtureIsAcceptedUnchangedForAnyNowAndTimeZone() {
        runProperty(name: AskValidPropertyTests.propertyName + " (AskFixtures.voiceReminder)", cases: 1000) { c in
            var seconds = Double(c.rng.int(in: 1_500_000_000...2_100_000_000))
            if c.rng.chance(1, in: 3) { seconds += c.rng.unit() }
            let now = Date(timeIntervalSince1970: seconds)
            let zoneID = c.rng.pick(AskValidPropertyTests.zoneIDs)
            let title = c.rng.pick(AskValidPropertyTests.titles)
            c.record(input: "now=\(seconds) zone=\(zoneID) title=\(title)")

            guard let zone = TimeZone(identifier: zoneID) else {
                c.fail("unknown time zone \(zoneID)")
                return
            }
            let bytes = AskFixtures.voiceReminder(title: title, now: now, timeZone: zone)
            let starts = AskFixtures.clarificationStarts(now: now, timeZone: zone)
            let expected = AskResponse(
                requestId: AskFixtures.reminderRequestId, source: .fixture,
                sentences: [AskFixtures.reminderQuestion],
                action: ActionItem(type: .reminder, title: title, start: nil,
                                   recurrence: .daily, times: nil, days: nil),
                needsClarification: NeedsClarification(options: starts.map {
                    ClarificationOption(label: $0.label, start: $0.start)
                }))
            let result = validator.validate(bytes: bytes, source: .fixture)
            guard case .ok(let actual) = result else {
                c.fail("did not return .ok: \(result)")
                return
            }
            AskValidPropertyTests.compare(actual, expected, c, "voiceReminder")
        }
    }

    // MARK: - Fixed examples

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
        XCTAssertEqual(validator.validate(bytes: Data(json.utf8), source: .fixture), .ok(expected))
        XCTAssertEqual(validator.validate(bytes: Data(json.utf8), source: .live), .ok(expected))
    }

    func testGenericAskFixtureIsAcceptedUnchanged() {
        let expected = AskResponse(requestId: AskFixtures.genericRequestId, source: .fixture,
                                   sentences: [Copy.askFixtureTestAnswer, Copy.askFixtureSwitchToLive],
                                   action: nil, needsClarification: nil)
        XCTAssertEqual(validator.validate(bytes: AskFixtures.generic, source: .fixture), .ok(expected))
        XCTAssertEqual(validator.validate(bytes: AskFixtures.generic, source: .live), .ok(expected))
    }

    // MARK: - Failure detail

    private static func compare(_ actual: AskResponse, _ expected: AskResponse, _ c: PropertyCase, _ context: String) {
        c.expect(actual.requestId == expected.requestId,
                 "\(context) requestId: got \(actual.requestId), expected \(expected.requestId)")
        c.expect(actual.source == expected.source,
                 "\(context) source: got \(actual.source), expected \(expected.source)")
        c.expect(actual.sentences == expected.sentences,
                 "\(context) sentences: got \(actual.sentences), expected \(expected.sentences)")
        c.expect(actual.action == expected.action,
                 "\(context) action: got \(String(describing: actual.action)), expected \(String(describing: expected.action))")
        c.expect(actual.needsClarification == expected.needsClarification,
                 "\(context) needsClarification: got \(String(describing: actual.needsClarification)), "
                    + "expected \(String(describing: expected.needsClarification))")
    }
}
