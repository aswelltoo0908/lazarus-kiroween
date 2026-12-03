// Unit tests for Save_Plan, clarification and draft logic (voice-assistant Requirements 14.4, 14.5,
// 14.9, 14.10, 15.5, 15.6, 16.1, 16.2, 16.6, 16.13, 19.1). Every test uses a fixed-zone Gregorian calendar.
import XCTest
@testable import LazarusKit

final class SavePlanTests: XCTestCase {

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Chicago")!
        return cal
    }

    /// 2026-12-04 is a Friday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let parts = DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts)!
    }

    private func draft(recurrence: Recurrence?,
                       start: Date?,
                       times: [String]? = nil,
                       days: [Weekday]? = nil,
                       title: String = "Take pills") -> ActionDraft {
        return ActionDraft(type: .reminder, title: title, start: start,
                           recurrence: recurrence, times: times, days: days)
    }

    // MARK: Clarification (14.4, 14.5)

    func testDailyClarificationSetsStartAndTimes() {
        let d = draft(recurrence: .daily, start: nil, times: ["08:00"])
        let out = SavePlan.applyClarification(d, optionStart: date(4, 20), calendar: calendar)
        XCTAssertEqual(out.start, date(4, 20))
        XCTAssertEqual(out.times, ["20:00"])
    }

    func testOneTimeClarificationKeepsTimes() {
        let d = draft(recurrence: Recurrence.none, start: nil, times: ["07:00"])
        let out = SavePlan.applyClarification(d, optionStart: date(4, 20), calendar: calendar)
        XCTAssertEqual(out.start, date(4, 20))
        XCTAssertEqual(out.times, ["07:00"])
    }

    // MARK: Save_Plan (16.1, 16.2)

    func testOneTimeGivesOneItemAtStart() {
        let d = draft(recurrence: Recurrence.none, start: date(5, 9))
        let items = SavePlan.build(d, calendar: calendar)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.firstOccurrence, date(5, 9))
        XCTAssertNil(items.first?.hhmm)
    }

    func testDailyTwoTimesFromNineAm() {
        let d = draft(recurrence: .daily, start: date(4, 9), times: ["08:00", "20:00"])
        let items = SavePlan.build(d, calendar: calendar)
        XCTAssertEqual(items.map { $0.hhmm }, ["08:00", "20:00"])
        XCTAssertEqual(items.map { $0.firstOccurrence }, [date(5, 8), date(4, 20)])
    }

    func testWeeklyMonThuFromFridayStartsNextMonday() {
        let d = draft(recurrence: .weekly, start: date(4, 7), times: ["08:00"], days: [.mon, .thu])
        let items = SavePlan.build(d, calendar: calendar)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.firstOccurrence, date(7, 8))
    }

    func testIncompleteDraftGivesEmptyPlan() {
        XCTAssertTrue(SavePlan.build(draft(recurrence: .daily, start: date(4, 9)), calendar: calendar).isEmpty)
        XCTAssertTrue(SavePlan.build(draft(recurrence: nil, start: date(4, 9)), calendar: calendar).isEmpty)
    }

    // MARK: Past one-time start (16.6)

    func testIsPastOneTime() {
        let now = date(4, 12)
        XCTAssertTrue(SavePlan.isPastOneTime(draft(recurrence: Recurrence.none, start: date(4, 8)), now: now))
        XCTAssertFalse(SavePlan.isPastOneTime(draft(recurrence: Recurrence.none, start: date(4, 13)), now: now))
        XCTAssertFalse(SavePlan.isPastOneTime(draft(recurrence: .daily, start: date(4, 8)), now: now))
    }

    // MARK: Missing fields (14.9, 14.10)

    func testMissingFieldOrder() {
        let d = draft(recurrence: .weekly, start: nil, times: nil, days: nil, title: "  ")
        XCTAssertEqual(d.missingFields(hasUnresolvedClarification: false),
                       ["Title", "Starts", "Times", "Days"])
        XCTAssertFalse(d.isSaveEnabled(hasUnresolvedClarification: false))
        XCTAssertEqual(draft(recurrence: nil, start: date(4, 9)).missingFields(hasUnresolvedClarification: false),
                       ["Repeat"])
    }

    func testUnresolvedClarificationListedOnceAsStarts() {
        let d = draft(recurrence: .daily, start: nil, times: nil)
        XCTAssertEqual(d.missingFields(hasUnresolvedClarification: true), ["Starts", "Times"])
        XCTAssertEqual(d.missingFieldsMessage(hasUnresolvedClarification: true),
                       "To save, fill in: Starts, Times")
        let withStart = draft(recurrence: Recurrence.none, start: date(4, 9))
        XCTAssertEqual(withStart.missingFields(hasUnresolvedClarification: true), ["Starts"])
        XCTAssertNil(withStart.missingFieldsMessage(hasUnresolvedClarification: false))
        XCTAssertTrue(withStart.isSaveEnabled(hasUnresolvedClarification: false))
    }

    // MARK: Time edits (15.5, 15.6)

    func testAddDuplicateTimeKeepsOneCopy() {
        var d = draft(recurrence: .daily, start: date(4, 9), times: ["20:00", "08:00"])
        XCTAssertEqual(d.addTime("08:00"), .duplicate)
        XCTAssertEqual(d.times, ["20:00", "08:00"])
        XCTAssertEqual(d.addTime("12:00"), .changed)
        XCTAssertEqual(d.times, ["08:00", "12:00", "20:00"])
    }

    func testReplaceTimeToExistingValueReportsDuplicate() {
        var d = draft(recurrence: .daily, start: date(4, 9), times: ["08:00", "20:00"])
        XCTAssertEqual(d.replaceTime("20:00", with: "08:00"), .duplicate)
        XCTAssertEqual(d.times, ["08:00"])
        XCTAssertEqual(d.replaceTime("08:00", with: "07:30"), .changed)
        XCTAssertEqual(d.times, ["07:30"])
    }

    // MARK: DisplayTime (16.13)

    func testDisplayTimeFormats() {
        XCTAssertEqual(DisplayTime.format("00:00"), "12:00 AM")
        XCTAssertEqual(DisplayTime.format("08:00"), "8:00 AM")
        XCTAssertEqual(DisplayTime.format("12:00"), "12:00 PM")
        XCTAssertEqual(DisplayTime.format("20:00"), "8:00 PM")
    }

    func testPartialFailureMessage() {
        XCTAssertEqual(DisplayTime.partialFailureMessage(failedTimes: ["08:00", "20:00"]),
                       "Not saved for 8:00 AM and 8:00 PM. Tap Retry to save these.")
    }
}
