import Foundation
import XCTest
@testable import LazarusKit

// Feature: voice-assistant, Property 11: Clarification application sets start and the single recurring time
//
// For any ActionDraft and any chosen option start, `SavePlan.applyClarification` returns a draft whose
// start equals the option start. When recurrence is daily or weekly, times is exactly one "HH:mm" of
// the option start in the calendar's time zone. When recurrence is none or nil, times is unchanged
// (nil stays nil). type, title, recurrence and days never change. The expected "HH:mm" comes from the
// zone's UTC offset and integer arithmetic, not from Calendar components.
//
// Validates: Requirements 14.4, 14.5
final class ClarificationPropertyTests: XCTestCase {
    private static let propertyName =
        "Feature: voice-assistant, Property 11: Clarification application sets start and the single recurring time"

    private static let zoneIDs = [
        "UTC", "Asia/Kolkata", "Asia/Kathmandu", "America/St_Johns", "America/New_York",
        "America/Los_Angeles", "Europe/London", "Europe/Berlin", "Australia/Lord_Howe",
        "Pacific/Auckland", "Pacific/Chatham", "Asia/Tokyo", "Pacific/Kiritimati", "Pacific/Pago_Pago"
    ]
    private static let types: [ActionType] = [.reminder, .event]
    private static let recurrences: [Recurrence?] = [nil, .none, .daily, .weekly]
    private static let allDays: [Weekday] = [.mon, .tue, .wed, .thu, .fri, .sat, .sun]
    private static let titles = ["", "Take pills", "  Call Maya  ", "Dentist \u{1F9B7}", "A very long title indeed"]

    private struct Input: CustomStringConvertible {
        let draft: ActionDraft
        let optionStart: Date
        let zoneID: String
        var description: String {
            return "draft=\(draft) optionStart=\(optionStart.timeIntervalSince1970) zone=\(zoneID)"
        }
    }

    private static func randomHHmm(_ rng: inout SeededRNG) -> String {
        return String(format: "%02d:%02d", rng.int(in: 0...23), rng.int(in: 0...59))
    }

    private static func randomInput(_ rng: inout SeededRNG) -> Input {
        let times: [String]?
        switch rng.index(3) {
        case 0: times = nil
        case 1: times = []
        default: times = (0..<rng.int(in: 1...4)).map { _ in randomHHmm(&rng) }
        }
        let days: [Weekday]?
        switch rng.index(3) {
        case 0: days = nil
        case 1: days = []
        default: days = Array(rng.shuffle(allDays).prefix(rng.int(in: 1...7)))
        }
        let start: Date? = rng.bool() ? nil : Date(timeIntervalSince1970: Double(rng.int(in: 1_500_000_000...2_100_000_000)))
        let draft = ActionDraft(type: rng.pick(types),
                                title: rng.pick(titles),
                                start: start,
                                recurrence: rng.pick(recurrences),
                                times: times,
                                days: days)
        // Whole-second instants plus a fractional part in some cases; spans many DST transitions.
        var seconds = Double(rng.int(in: 1_500_000_000...2_100_000_000))
        if rng.chance(1, in: 3) { seconds += rng.unit() }
        return Input(draft: draft, optionStart: Date(timeIntervalSince1970: seconds), zoneID: rng.pick(zoneIDs))
    }

    /// "HH:mm" of `instant` in `zone`, from the UTC offset in effect at that instant.
    private static func expectedHHmm(_ instant: Date, zone: TimeZone) -> String {
        let local = Int((instant.timeIntervalSince1970).rounded(.down)) + zone.secondsFromGMT(for: instant)
        var secondOfDay = local % 86_400
        if secondOfDay < 0 { secondOfDay += 86_400 }
        let minuteOfDay = secondOfDay / 60
        return String(format: "%02d:%02d", minuteOfDay / 60, minuteOfDay % 60)
    }

    func testClarificationSetsStartAndSingleRecurringTime() {
        runProperty(name: ClarificationPropertyTests.propertyName, cases: 1000) { propertyCase in
            let input = ClarificationPropertyTests.randomInput(&propertyCase.rng)
            propertyCase.record(input: input)
            guard let zone = TimeZone(identifier: input.zoneID) else {
                propertyCase.fail("unknown time zone \(input.zoneID)")
                return
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone

            let draft = input.draft
            let result = SavePlan.applyClarification(draft, optionStart: input.optionStart, calendar: calendar)

            propertyCase.expect(result.start == input.optionStart, "start \(String(describing: result.start)) != optionStart")
            propertyCase.expect(result.type == draft.type, "type changed")
            propertyCase.expect(result.title == draft.title, "title changed")
            propertyCase.expect(result.recurrence == draft.recurrence, "recurrence changed")
            propertyCase.expect(result.days == draft.days, "days changed")

            if draft.recurrence == .daily || draft.recurrence == .weekly {
                let expected = ClarificationPropertyTests.expectedHHmm(input.optionStart, zone: zone)
                propertyCase.expect(result.times == [expected],
                                    "times \(String(describing: result.times)) != [\(expected)]")
            } else {
                propertyCase.expect(result.times == draft.times,
                                    "times \(String(describing: result.times)) changed from \(String(describing: draft.times))")
            }
        }
    }
}
