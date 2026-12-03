import Foundation
import XCTest
@testable import LazarusKit

// Feature: voice-assistant, Property 10: Reminder fixture option times are the next 08:00 and 20:00
//
// For any current instant `now` and device time zone, the voice-reminder Ask_Fixture, read back through
// AskValidator, has two options "8:00 AM" and "8:00 PM" whose `start` is the earliest 08:00 and the earliest
// 20:00 strictly after `now` in that zone, formatted as ISO 8601 with a numeric UTC offset (never "Z").
//
// The expected values do not use Calendar. For a local date they take the naive wall time as if it were
// UTC, then find the instant whose zone offset (TimeZone.secondsFromGMT) matches the offset used. Civil
// dates come from integer day arithmetic. A wall time that does not exist (DST gap) yields no candidate.
// No real zone skips 08:00 or 20:00 on an ordinary day. Pacific/Apia skipped 2011-12-30 entirely, which
// the generator can reach; there both the oracle and the implementation move to the next existing day.
//
// Validates: Requirements 17.5
final class ReminderFixturePropertyTests: XCTestCase {
    private static let propertyName =
        "Feature: voice-assistant, Property 10: Reminder fixture option times are the next 08:00 and 20:00"
    private static let zoneIDs = [
        "UTC", "Asia/Kolkata", "Asia/Kathmandu", "America/St_Johns", "America/New_York",
        "America/Chicago", "America/Los_Angeles", "Europe/London", "Europe/Berlin",
        "Australia/Lord_Howe", "Australia/Sydney", "Pacific/Auckland", "Pacific/Chatham",
        "Asia/Tokyo", "Pacific/Kiritimati", "Pacific/Pago_Pago", "Pacific/Apia", "America/Sao_Paulo"
    ]
    private static let validator = AskValidator(newId: { "req_generated" })

    // MARK: Independent oracle

    private static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }

    /// Days since 1970-01-01 to (year, month, day), proleptic Gregorian (Hinnant's civil_from_days).
    private static func civil(fromDays days: Int) -> (Int, Int, Int) {
        let z = days + 719_468
        let era = floorDiv(z, 146_097)
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        return (y, m, d)
    }

    private static func offset(_ zone: TimeZone, at epoch: Int) -> Int {
        return zone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(epoch)))
    }

    /// Epoch seconds of the earliest instant at local day `day` (days since epoch, local) and `hour`:00:00,
    /// or nil if that wall time does not exist.
    private static func instant(day: Int, hour: Int, zone: TimeZone) -> Int? {
        let naive = day * 86_400 + hour * 3600
        var best: Int?
        for probe in [naive - 86_400, naive, naive + 86_400] {
            let o = offset(zone, at: probe)
            let candidate = naive - o
            if offset(zone, at: candidate) == o, best == nil || candidate < best! {
                best = candidate
            }
        }
        return best
    }

    private static func iso(epoch: Int, zone: TimeZone) -> String {
        let o = offset(zone, at: epoch)
        let local = epoch + o
        let day = floorDiv(local, 86_400)
        let secs = local - day * 86_400
        let (y, m, d) = civil(fromDays: day)
        let sign = o < 0 ? "-" : "+"
        let a = abs(o)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d%@%02d:%02d",
                      y, m, d, secs / 3600, (secs % 3600) / 60, secs % 60, sign, a / 3600, (a % 3600) / 60)
    }

    /// The earliest instant at `hour`:00 local that is strictly after `now`.
    private static func expectedEpoch(hour: Int, now: Date, zone: TimeZone) -> Int? {
        let nowSeconds = now.timeIntervalSince1970
        let nowFloor = Int(nowSeconds.rounded(.down))
        let today = floorDiv(nowFloor + offset(zone, at: nowFloor), 86_400)
        for day in (today - 1)...(today + 4) {
            if let e = instant(day: day, hour: hour, zone: zone), Double(e) > nowSeconds {
                return e
            }
        }
        return nil
    }

    // MARK: Checking

    private func check(now: Date, zone: TimeZone, _ propertyCase: PropertyCase?) -> [String] {
        var problems: [String] = []
        let bytes = AskFixtures.voiceReminder(title: "Take pills", now: now, timeZone: zone)
        guard case .ok(let response) = ReminderFixturePropertyTests.validator.validate(bytes: bytes, source: .fixture),
              let options = response.needsClarification?.options else {
            return ["fixture did not validate to .ok with a clarification"]
        }
        guard options.count == 2 else { return ["expected 2 options, got \(options.count)"] }
        let specs: [(String, Int)] = [("8:00 AM", 8), ("8:00 PM", 20)]
        for (index, spec) in specs.enumerated() {
            let option = options[index]
            if option.label != spec.0 { problems.append("label \(option.label) != \(spec.0)") }
            guard let epoch = ReminderFixturePropertyTests.expectedEpoch(hour: spec.1, now: now, zone: zone) else {
                problems.append("oracle found no \(spec.1):00 within 5 days")
                continue
            }
            let expected = ReminderFixturePropertyTests.iso(epoch: epoch, zone: zone)
            if option.start != expected { problems.append("\(spec.0) start \(option.start) != expected \(expected)") }
            if option.start.hasSuffix("Z") { problems.append("\(spec.0) start ends in Z") }
        }
        return problems
    }

    // MARK: Generation

    private struct Input: CustomStringConvertible {
        let now: Date
        let zoneID: String
        var description: String { return "now=\(now.timeIntervalSince1970) zone=\(zoneID)" }
    }

    private static func randomInput(_ rng: inout SeededRNG) -> Input {
        let zoneID = rng.pick(zoneIDs)
        let zone = TimeZone(identifier: zoneID) ?? TimeZone(secondsFromGMT: 0)!
        // 2015-01-01 to 2040-01-01.
        let base = rng.int(in: 1_420_070_400...2_208_988_800)
        var seconds = Double(base)
        switch rng.index(5) {
        case 0:
            break   // anywhere in range
        case 1, 2:
            // On or within a few seconds of a local 08:00 or 20:00 (boundary: strictly after).
            let day = floorDiv(base + offset(zone, at: base), 86_400)
            if let e = instant(day: day, hour: rng.bool() ? 8 : 20, zone: zone) {
                seconds = Double(e + rng.pick([-1, 0, 0, 1]))
                if rng.chance(1, in: 4) { seconds += 0.5 }
            }
        case 3:
            // Near local midnight.
            let day = floorDiv(base + offset(zone, at: base), 86_400)
            if let e = instant(day: day, hour: 0, zone: zone) {
                seconds = Double(e + rng.int(in: -3600...3600))
            }
        default:
            // Spring/autumn weeks, where DST transitions fall in the northern and southern zones.
            let year = 2015 + rng.int(in: 0...24)
            let month = rng.pick([3, 4, 10, 11])
            let day = rng.int(in: 1...28)
            let guess = daysFromCivil(year, month, day) * 86_400 + rng.int(in: 0...86_399)
            seconds = Double(guess)
        }
        return Input(now: Date(timeIntervalSince1970: seconds), zoneID: zoneID)
    }

    private static func daysFromCivil(_ y0: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? y0 - 1 : y0
        let era = floorDiv(y, 400)
        let yoe = y - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    // MARK: Tests

    func testOptionsAreNextEightAndTwentyHundredStrictlyAfterNow() {
        runProperty(name: ReminderFixturePropertyTests.propertyName, cases: 1000) { propertyCase in
            let input = ReminderFixturePropertyTests.randomInput(&propertyCase.rng)
            propertyCase.record(input: input)
            guard let zone = TimeZone(identifier: input.zoneID) else {
                propertyCase.fail("unknown zone \(input.zoneID)")
                return
            }
            for problem in self.check(now: input.now, zone: zone, propertyCase) { propertyCase.fail(problem) }
        }
    }

    /// Named edge cases from the property statement, with `now` given as a UTC instant.
    func testNamedEdgeCases() {
        let utc = TimeZone(secondsFromGMT: 0)!
        func epoch(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0, _ s: Int = 0) -> Date {
            let days = ReminderFixturePropertyTests.daysFromCivil(y, mo, d)
            return Date(timeIntervalSince1970: TimeInterval(days * 86_400 + h * 3600 + mi * 60 + s))
        }
        // Exactly 08:00:00 and 20:00:00 local roll to the next day for that option (UTC).
        let atEight = AskFixtures.clarificationStarts(now: epoch(2026, 12, 2, 8), timeZone: utc)
        XCTAssertEqual(atEight.map { $0.start }, ["2026-12-03T08:00:00+00:00", "2026-12-02T20:00:00+00:00"])
        let atTwenty = AskFixtures.clarificationStarts(now: epoch(2026, 12, 2, 20), timeZone: utc)
        XCTAssertEqual(atTwenty.map { $0.start }, ["2026-12-03T08:00:00+00:00", "2026-12-03T20:00:00+00:00"])
        XCTAssertEqual(atEight.map { $0.label }, ["8:00 AM", "8:00 PM"])
        // Fixed-offset zones.
        let kolkata = TimeZone(identifier: "Asia/Kolkata")!
        XCTAssertEqual(AskFixtures.clarificationStarts(now: epoch(2026, 12, 2, 2, 30), timeZone: kolkata).map { $0.start },
                       ["2026-12-03T08:00:00+05:30", "2026-12-02T20:00:00+05:30"])
        let kathmandu = TimeZone(identifier: "Asia/Kathmandu")!
        XCTAssertEqual(AskFixtures.clarificationStarts(now: epoch(2026, 12, 2, 0), timeZone: kathmandu).map { $0.start },
                       ["2026-12-02T08:00:00+05:45", "2026-12-02T20:00:00+05:45"])
        let kiritimati = TimeZone(identifier: "Pacific/Kiritimati")!
        XCTAssertEqual(AskFixtures.clarificationStarts(now: epoch(2026, 12, 2, 0), timeZone: kiritimati).map { $0.start },
                       ["2026-12-03T08:00:00+14:00", "2026-12-02T20:00:00+14:00"])
        // DST days: the offset in each option is the offset in force at that option's own instant.
        let newYork = TimeZone(identifier: "America/New_York")!
        // 2026-03-08 07:00 EDT-gap day: now = 2026-03-08 05:00 UTC (00:00 EST) .
        XCTAssertEqual(AskFixtures.clarificationStarts(now: epoch(2026, 3, 8, 5), timeZone: newYork).map { $0.start },
                       ["2026-03-08T08:00:00-04:00", "2026-03-08T20:00:00-04:00"])
        let london = TimeZone(identifier: "Europe/London")!
        XCTAssertEqual(AskFixtures.clarificationStarts(now: epoch(2026, 10, 25, 0), timeZone: london).map { $0.start },
                       ["2026-10-25T08:00:00+00:00", "2026-10-25T20:00:00+00:00"])
        let lordHowe = TimeZone(identifier: "Australia/Lord_Howe")!
        // 2026-04-05 02:00 local falls back 30 minutes (+11:00 to +10:30). Now = 2026-04-04 14:00 UTC.
        XCTAssertEqual(AskFixtures.clarificationStarts(now: epoch(2026, 4, 4, 14), timeZone: lordHowe).map { $0.start },
                       ["2026-04-05T08:00:00+10:30", "2026-04-05T20:00:00+10:30"])
        // Oracle agrees on every named zone around each case's instants.
        for id in ["America/New_York", "Europe/London", "Australia/Lord_Howe", "Asia/Kolkata", "Asia/Kathmandu", "Pacific/Kiritimati"] {
            let zone = TimeZone(identifier: id)!
            for hours in stride(from: 0, to: 24 * 400, by: 7) {
                let now = Date(timeIntervalSince1970: 1_767_225_600 + Double(hours) * 3600)
                XCTAssertEqual(check(now: now, zone: zone, nil), [], "\(id) hours=\(hours)")
            }
        }
    }
}
