// Action_Draft, Save_Plan and display times (spec #2 Requirements 13.4, 14.2, 14.4, 14.5, 14.9, 14.10,
// 15.2-15.6, 16.1, 16.2, 16.6, 16.13). Foundation only: no UIKit, no EventKit, no DateFormatter.
//
// Deviations from the design sketch:
// - `ActionDraft.times` and `days` are optional (`[String]?`, `[Weekday]?`) because `ActionItem` allows
//   null, and 13.4 requires nil to stay distinguishable from empty (14.1 "Not set", 14.8).
// - `start` is parsed from the ActionItem string with `ActionParser.parseISO8601` (new internal helper that
//   reuses the existing zone-aware formatters). A value that does not parse becomes nil.
// - Time edits return `TimeEditResult` so the caller can show `Copy.timeAlreadyListed` (15.5).
import Foundation

public struct ActionDraft: Equatable {
    public var type: ActionType
    public var title: String
    public var start: Date?
    public var recurrence: Recurrence?
    public var times: [String]?
    public var days: [Weekday]?

    public init(type: ActionType,
                title: String,
                start: Date?,
                recurrence: Recurrence?,
                times: [String]?,
                days: [Weekday]?) {
        self.type = type
        self.title = title
        self.start = start
        self.recurrence = recurrence
        self.times = times
        self.days = days
    }

    /// Copies every field unchanged (13.4).
    public init(action: ActionItem) {
        self.type = action.type
        self.title = action.title
        self.start = action.start.flatMap { ActionParser.parseISO8601($0) }
        self.recurrence = action.recurrence
        self.times = action.times
        self.days = action.days
    }

    // MARK: - Validation (14.2, 14.9, 14.10)

    public var hasValidTitle: Bool {
        let count = title.trimmingCharacters(in: .whitespacesAndNewlines).count
        return count >= 1 && count <= ActionParser.titleMaxCharacters
    }

    /// Field names in the order Title, Starts, Repeat, Times, Days. An unresolved clarification is
    /// listed as "Starts", once only.
    public func missingFields(hasUnresolvedClarification: Bool) -> [String] {
        var names: [String] = []
        if !hasValidTitle { names.append(Copy.fieldTitle) }
        if start == nil || hasUnresolvedClarification { names.append(Copy.fieldStarts) }
        if recurrence == nil { names.append(Copy.fieldRepeat) }
        if recurrence == .daily || recurrence == .weekly {
            if (times ?? []).isEmpty { names.append(Copy.fieldTimes) }
        }
        if recurrence == .weekly {
            if (days ?? []).isEmpty { names.append(Copy.fieldDays) }
        }
        return names
    }

    public func isSaveEnabled(hasUnresolvedClarification: Bool) -> Bool {
        return missingFields(hasUnresolvedClarification: hasUnresolvedClarification).isEmpty
    }

    /// "To save, fill in: Starts, Times", or nil when nothing is missing (14.10).
    public func missingFieldsMessage(hasUnresolvedClarification: Bool) -> String? {
        let names = missingFields(hasUnresolvedClarification: hasUnresolvedClarification)
        if names.isEmpty { return nil }
        return Copy.missingFieldsPrefix + names.joined(separator: Copy.missingFieldsSeparator)
    }

    // MARK: - Times (15.2-15.6)

    public enum TimeEditResult: Equatable {
        case changed
        case duplicate
    }

    /// Adds `hhmm` keeping `times` unique and ascending. An existing value is kept once and reported.
    @discardableResult
    public mutating func addTime(_ hhmm: String) -> TimeEditResult {
        var list = times ?? []
        if list.contains(hhmm) {
            return .duplicate
        }
        list.append(hhmm)
        list.sort()
        times = list
        return .changed
    }

    /// Replaces `old` with `new`. If `new` already exists, one copy remains and `.duplicate` is returned.
    @discardableResult
    public mutating func replaceTime(_ old: String, with new: String) -> TimeEditResult {
        var list = times ?? []
        guard let index = list.firstIndex(of: old) else { return addTime(new) }
        if old == new { return .changed }
        list.remove(at: index)
        var result = TimeEditResult.changed
        if list.contains(new) {
            result = .duplicate
        } else {
            list.append(new)
        }
        list.sort()
        times = list
        return result
    }

    public mutating func removeTime(_ hhmm: String) {
        guard var list = times else { return }
        list.removeAll { $0 == hhmm }
        times = list
    }
}

public struct SaveItem: Equatable {
    public let type: ActionType
    public let title: String
    public let firstOccurrence: Date
    /// "HH:mm" for daily/weekly items, nil for one-time items.
    public let hhmm: String?
    /// Recurrence of the saved item (16.5). `.none` for one-time items.
    public let recurrence: Recurrence
    /// Selected weekdays for weekly items; empty otherwise.
    public let days: [Weekday]

    public init(type: ActionType, title: String, firstOccurrence: Date, hhmm: String?,
                recurrence: Recurrence = .none, days: [Weekday] = []) {
        self.type = type
        self.title = title
        self.firstOccurrence = firstOccurrence
        self.hhmm = hhmm
        self.recurrence = recurrence
        self.days = days
    }
}

public enum SavePlan {
    /// 16.1 and 16.2. An incomplete draft gives an empty plan.
    public static func build(_ draft: ActionDraft, calendar: Calendar) -> [SaveItem] {
        guard let start = draft.start, let recurrence = draft.recurrence else { return [] }
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)

        switch recurrence {
        case .none:
            return [SaveItem(type: draft.type, title: title, firstOccurrence: start, hhmm: nil)]
        case .daily, .weekly:
            let times = draft.times ?? []
            let days = draft.days ?? []
            if times.isEmpty { return [] }
            if recurrence == .weekly && days.isEmpty { return [] }
            var items: [SaveItem] = []
            for hhmm in times {
                guard let first = firstOccurrence(hhmm: hhmm,
                                                  weekly: recurrence == .weekly,
                                                  days: days,
                                                  start: start,
                                                  calendar: calendar) else { continue }
                items.append(SaveItem(type: draft.type, title: title, firstOccurrence: first, hhmm: hhmm,
                                     recurrence: recurrence,
                                     days: recurrence == .weekly ? days : []))
            }
            return items
        }
    }

    /// 16.6: a one-time draft whose start is before `now`.
    public static func isPastOneTime(_ draft: ActionDraft, now: Date) -> Bool {
        guard draft.recurrence == Recurrence.none, let start = draft.start else { return false }
        return start < now
    }

    /// 14.4 and 14.5.
    public static func applyClarification(_ draft: ActionDraft, optionStart: Date, calendar: Calendar) -> ActionDraft {
        var result = draft
        result.start = optionStart
        if draft.recurrence == .daily || draft.recurrence == .weekly {
            let parts = calendar.dateComponents([.hour, .minute], from: optionStart)
            let hour = parts.hour ?? 0
            let minute = parts.minute ?? 0
            result.times = [String(format: "%02d:%02d", hour, minute)]
        }
        return result
    }

    // MARK: - Private

    private static func firstOccurrence(hhmm: String, weekly: Bool, days: [Weekday],
                                        start: Date, calendar: Calendar) -> Date? {
        guard let (hour, minute) = hourMinute(hhmm) else { return nil }
        let dayStart = calendar.startOfDay(for: start)
        // 8 consecutive days always contain every weekday; 15 leaves room for DST gaps.
        for offset in 0..<15 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: dayStart),
                  let candidate = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  candidate >= start else { continue }
            if weekly {
                let number = calendar.component(.weekday, from: candidate)
                guard let weekday = weekday(forComponent: number), days.contains(weekday) else { continue }
            }
            return candidate
        }
        return nil
    }

    private static func weekday(forComponent number: Int) -> Weekday? {
        switch number {
        case 1: return .sun
        case 2: return .mon
        case 3: return .tue
        case 4: return .wed
        case 5: return .thu
        case 6: return .fri
        case 7: return .sat
        default: return nil
        }
    }

    fileprivate static func hourMinute(_ hhmm: String) -> (Int, Int)? {
        guard ActionParser.isTimeOfDay(hhmm) else { return nil }
        let bytes = Array(hhmm.utf8)
        let zero = Int(UInt8(ascii: "0"))
        let hour = (Int(bytes[0]) - zero) * 10 + (Int(bytes[1]) - zero)
        let minute = (Int(bytes[3]) - zero) * 10 + (Int(bytes[4]) - zero)
        return (hour, minute)
    }
}

public enum DisplayTime {
    /// "HH:mm" to en-US 12-hour, independent of device locale: "08:00" is "8:00 AM", "00:00" is
    /// "12:00 AM". A string that is not a valid "HH:mm" is returned unchanged.
    public static func format(_ hhmm: String) -> String {
        guard let (hour, minute) = SavePlan.hourMinute(hhmm) else { return hhmm }
        let suffix = hour < 12 ? "AM" : "PM"
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        let minuteText = minute < 10 ? "0\(minute)" : "\(minute)"
        return "\(hour12):\(minuteText) \(suffix)"
    }

    /// 16.13: "Not saved for 8:00 PM. Tap Retry to save these."
    public static func partialFailureMessage(failedTimes: [String]) -> String {
        let shown = failedTimes.map { format($0) }.joined(separator: Copy.timesSeparator)
        return Copy.notSavedForPrefix + shown + Copy.notSavedForSuffix
    }
}
