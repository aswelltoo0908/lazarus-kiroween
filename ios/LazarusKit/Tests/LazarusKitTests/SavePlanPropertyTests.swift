import Foundation
import XCTest
@testable import LazarusKit

// Feature: voice-assistant, Property 12: Save_Plan count and first-occurrence rule
//
// For any complete ActionDraft, `SavePlan.build(_:calendar:)` returns exactly one SaveItem at `start`
// when recurrence is "none", and otherwise one SaveItem per `times` value (in order). Each item's
// first occurrence has that value's time of day in `calendar.timeZone`, is the earliest instant
// >= start with that time of day (and, for "weekly", on a selected weekday). The expectation is
// computed independently by stepping day by day from start's day. Incomplete drafts give an empty
// plan.
//
// DST note: the implementation does not document a rule for a time of day that falls in a DST gap or
// repeats at a fall-back. To keep the expectation unambiguous, generated times in zones with DST
// start at 04:00 (every transition in the chosen zones happens between 00:00 and 03:59).
// Zones without DST use the full 00:00-23:59 range.
//
// Validates: Requirements 16.1, 16.2
final class SavePlanPropertyTests: XCTestCase {
    private static let propertyName = "Feature: voice-assistant, Property 12: Save_Plan count and first-occurrence rule"

    private struct Zone {
        let id: String
        let hasDST: Bool
    }

    private static let zones: [Zone] = [
        Zone(id: "UTC", hasDST: false),
        Zone(id: "America/New_York", hasDST: true),
        Zone(id: "America/Los_Angeles", hasDST: true),
        Zone(id: "Europe/London", hasDST: true),
        Zone(id: "Europe/Berlin", hasDST: true),
        Zone(id: "Australia/Sydney", hasDST: true),
        Zone(id: "Australia/Lord_Howe", hasDST: true),   // 30-minute DST shift
        Zone(id: "Asia/Kolkata", hasDST: false),         // +05:30
        Zone(id: "Asia/Kathmandu", hasDST: false),       // +05:45
        Zone(id: "Asia/Tokyo", hasDST: false),
        Zone(id: "Pacific/Auckland", hasDST: true)
    ]

    private static let allWeekdays: [Weekday] = [.sun, .mon, .tue, .wed, .thu, .fri, .sat]

    private static func component(of weekday: Weekday) -> Int {
        return (allWeekdays.firstIndex(of: weekday) ?? 0) + 1
    }

    private struct Scenario: CustomStringConvertible {
        let zoneID: String
        let draft: ActionDraft
        var description: String {
            let start = draft.start.map { String($0.timeIntervalSince1970) } ?? "nil"
            return "zone=\(zoneID) start=\(start) recurrence=\(draft.recurrence?.rawValue ?? "nil") "
                + "times=\(draft.times.map { $0.description } ?? "nil") "
                + "days=\(draft.days.map { $0.map { $0.rawValue }.description } ?? "nil")"
        }
    }

    private static func makeCalendar(_ id: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: id) ?? TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private static func hhmm(_ hour: Int, _ minute: Int) -> String {
        return String(format: "%02d:%02d", hour, minute)
    }

    private static func randomTimes(_ rng: inout SeededRNG, hasDST: Bool) -> [String] {
        let count = rng.int(in: 1...4)
        var result: [String] = []
        while result.count < count {
            let hour = rng.int(in: (hasDST ? 4 : 0)...23)
            let minute = rng.chance(1, in: 2) ? rng.pick([0, 15, 30, 45]) : rng.int(in: 0...59)
            let value = hhmm(hour, minute)
            if !result.contains(value) { result.append(value) }
        }
        return result
    }

    private static func randomDays(_ rng: inout SeededRNG) -> [Weekday] {
        let count = rng.int(in: 1...7)
        return Array(rng.shuffle(allWeekdays).prefix(count))
    }

    private static func randomStart(_ rng: inout SeededRNG, calendar: Calendar, times: [String]) -> Date {
        // 2024-01-01 .. 2027-01-01 UTC, so DST transitions of several years are crossed.
        let seconds = Double(rng.int(in: 1_704_067_200...1_798_761_600))
        let raw = Date(timeIntervalSince1970: seconds)
        if rng.chance(1, in: 4), let value = times.first, let (hour, minute) = parse(value) {
            // Land exactly on one of the times to exercise the ">= start" boundary.
            var parts = calendar.dateComponents([.year, .month, .day], from: raw)
            parts.hour = hour
            parts.minute = minute
            parts.second = 0
            if let snapped = calendar.date(from: parts) { return snapped }
        }
        return raw
    }

    private static func parse(_ value: String) -> (Int, Int)? {
        let pieces = value.split(separator: ":")
        guard pieces.count == 2, let hour = Int(pieces[0]), let minute = Int(pieces[1]) else { return nil }
        return (hour, minute)
    }

    /// Reference: the earliest instant >= start at `hhmm`, optionally on a selected weekday.
    private static func expectedFirst(hhmm value: String, start: Date, days: [Weekday]?, calendar: Calendar) -> Date? {
        guard let (hour, minute) = parse(value) else { return nil }
        let base = calendar.dateComponents([.year, .month, .day], from: start)
        guard let baseDay = calendar.date(from: base) else { return nil }
        for offset in 0..<15 {
            guard let day = calendar.date(byAdding: DateComponents(day: offset), to: baseDay) else { continue }
            var parts = calendar.dateComponents([.year, .month, .day], from: day)
            parts.hour = hour
            parts.minute = minute
            parts.second = 0
            guard let candidate = calendar.date(from: parts), candidate >= start else { continue }
            if let days = days {
                let number = calendar.component(.weekday, from: candidate)
                if !days.contains(where: { component(of: $0) == number }) { continue }
            }
            return candidate
        }
        return nil
    }

    func testSavePlanCountAndFirstOccurrence() {
        runProperty(name: SavePlanPropertyTests.propertyName, cases: 1500) { testCase in
            let zone = SavePlanPropertyTests.zones[testCase.rng.index(SavePlanPropertyTests.zones.count)]
            let calendar = SavePlanPropertyTests.makeCalendar(zone.id)
            let recurrence = testCase.rng.pick([Recurrence.none, .daily, .weekly])
            let times = SavePlanPropertyTests.randomTimes(&testCase.rng, hasDST: zone.hasDST)
            let days = SavePlanPropertyTests.randomDays(&testCase.rng)
            let start = SavePlanPropertyTests.randomStart(&testCase.rng, calendar: calendar, times: times)

            let draft: ActionDraft
            switch recurrence {
            case .none:
                // times and days are irrelevant for a one-time draft; sometimes leave them set.
                let extra = testCase.rng.bool()
                draft = ActionDraft(type: testCase.rng.pick([ActionType.reminder, .event]), title: "Call Sam",
                                    start: start, recurrence: Recurrence.none,
                                    times: extra ? times : nil, days: extra ? days : nil)
            case .daily:
                draft = ActionDraft(type: testCase.rng.pick([ActionType.reminder, .event]), title: "Take pills",
                                    start: start, recurrence: .daily, times: times,
                                    days: testCase.rng.bool() ? days : nil)
            case .weekly:
                draft = ActionDraft(type: testCase.rng.pick([ActionType.reminder, .event]), title: "Take pills",
                                    start: start, recurrence: .weekly, times: times, days: days)
            }
            testCase.record(input: Scenario(zoneID: zone.id, draft: draft))

            let plan = SavePlan.build(draft, calendar: calendar)

            if recurrence == .none {
                testCase.expect(plan.count == 1, "one-time plan has \(plan.count) items, expected 1")
                if let item = plan.first {
                    testCase.expect(item.firstOccurrence == start, "one-time item is not at start")
                }
                return
            }

            testCase.expect(plan.count == times.count, "plan has \(plan.count) items, expected \(times.count)")
            guard plan.count == times.count else { return }

            for (index, value) in times.enumerated() {
                let item = plan[index]
                testCase.expect(item.hhmm == value, "item \(index) hhmm \(item.hhmm ?? "nil") != \(value)")
                let first = item.firstOccurrence
                testCase.expect(first >= start, "item \(value) is before start")

                if let (hour, minute) = SavePlanPropertyTests.parse(value) {
                    let parts = calendar.dateComponents([.hour, .minute, .second], from: first)
                    testCase.expect(parts.hour == hour && parts.minute == minute && parts.second == 0,
                                    "item \(value) has time of day \(parts.hour ?? -1):\(parts.minute ?? -1):\(parts.second ?? -1)")
                }
                if recurrence == .weekly {
                    let number = calendar.component(.weekday, from: first)
                    testCase.expect(days.contains { SavePlanPropertyTests.component(of: $0) == number },
                                    "item \(value) falls on weekday \(number), not in \(days.map { $0.rawValue })")
                }

                let expected = SavePlanPropertyTests.expectedFirst(
                    hhmm: value, start: start, days: recurrence == .weekly ? days : nil, calendar: calendar)
                testCase.expect(expected == first,
                                "item \(value) first occurrence \(first) is not the earliest qualifying instant \(String(describing: expected))")
            }
        }
    }

    func testIncompleteDraftsGiveEmptyPlan() {
        runProperty(name: SavePlanPropertyTests.propertyName + " (incomplete drafts)", cases: 1000) { testCase in
            let zone = SavePlanPropertyTests.zones[testCase.rng.index(SavePlanPropertyTests.zones.count)]
            let calendar = SavePlanPropertyTests.makeCalendar(zone.id)
            let times = SavePlanPropertyTests.randomTimes(&testCase.rng, hasDST: zone.hasDST)
            let days = SavePlanPropertyTests.randomDays(&testCase.rng)
            let start = SavePlanPropertyTests.randomStart(&testCase.rng, calendar: calendar, times: times)

            let draft: ActionDraft
            switch testCase.rng.index(5) {
            case 0:
                draft = ActionDraft(type: .reminder, title: "Take pills", start: nil,
                                    recurrence: testCase.rng.pick([Recurrence.none, .daily, .weekly]),
                                    times: times, days: days)
            case 1:
                draft = ActionDraft(type: .event, title: "Take pills", start: start, recurrence: nil,
                                    times: times, days: days)
            case 2:
                draft = ActionDraft(type: .reminder, title: "Take pills", start: start, recurrence: .daily,
                                    times: testCase.rng.bool() ? nil : [], days: days)
            case 3:
                draft = ActionDraft(type: .reminder, title: "Take pills", start: start, recurrence: .weekly,
                                    times: testCase.rng.bool() ? nil : [], days: days)
            default:
                draft = ActionDraft(type: .reminder, title: "Take pills", start: start, recurrence: .weekly,
                                    times: times, days: testCase.rng.bool() ? nil : [])
            }
            testCase.record(input: Scenario(zoneID: zone.id, draft: draft))
            let plan = SavePlan.build(draft, calendar: calendar)
            testCase.expect(plan.isEmpty, "incomplete draft produced \(plan.count) items")
        }
    }
}
