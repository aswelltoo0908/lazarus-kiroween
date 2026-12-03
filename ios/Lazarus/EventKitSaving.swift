// Writes confirmed Save_Plan items to Reminders or Calendar with EventKit (voice-assistant 3.2, 3.6, 3.7,
// 16.3-16.5, 16.10-16.12). App target only. Access is requested only when `save` runs (the user tapped
// Save) and the status is not determined. The iOS 17 full-access calls sit behind `#available(iOS 17.0, *)`.
import EventKit
import Foundation
import LazarusKit

enum EventKitSaveResult: Equatable {
    /// Access for this entity type is denied or restricted. Nothing was written.
    case accessDenied(ActionType)
    /// Access was granted but the store has no default list or calendar. Nothing was written.
    case noDefaultContainer(ActionType)
    /// One outcome per input item, in input order. `true` means the item was written.
    case items([Bool])
}

protocol EventKitSaving: AnyObject {
    /// `completion` is always called on the main queue. All items must share one type.
    func save(items: [SaveItem], completion: @escaping (EventKitSaveResult) -> Void)
}

final class EventKitSaver: EventKitSaving {

    /// Event length for calendar events.
    static let eventDurationMinutes = 60

    private let store: EKEventStore

    init(store: EKEventStore = EKEventStore()) {
        self.store = store
    }

    func save(items: [SaveItem], completion: @escaping (EventKitSaveResult) -> Void) {
        guard let type = items.first?.type else {
            deliver(.items([]), completion)
            return
        }
        let entity: EKEntityType = type == .reminder ? .reminder : .event
        switch EKEventStore.authorizationStatus(for: entity) {
        case .authorized:
            write(items, type: type, completion: completion)
        case .denied, .restricted:
            deliver(.accessDenied(type), completion)
        case .notDetermined:
            requestAccess(for: entity) { [weak self] granted in
                guard let self = self else { return }
                if granted {
                    self.write(items, type: type, completion: completion)
                } else {
                    self.deliver(.accessDenied(type), completion)
                }
            }
        @unknown default:
            // Includes iOS 17 `.fullAccess` and `.writeOnly`.
            if #available(iOS 17.0, *) {
                if EKEventStore.authorizationStatus(for: entity) == .fullAccess
                    || EKEventStore.authorizationStatus(for: entity) == .writeOnly {
                    write(items, type: type, completion: completion)
                    return
                }
            }
            deliver(.accessDenied(type), completion)
        }
    }

    // MARK: - Access

    private func requestAccess(for entity: EKEntityType, completion: @escaping (Bool) -> Void) {
        let handler: (Bool, Error?) -> Void = { granted, _ in completion(granted) }
        if #available(iOS 17.0, *) {
            if entity == .reminder {
                store.requestFullAccessToReminders(completion: handler)
            } else {
                store.requestFullAccessToEvents(completion: handler)
            }
        } else {
            store.requestAccess(to: entity, completion: handler)
        }
    }

    // MARK: - Writing

    private func write(_ items: [SaveItem], type: ActionType, completion: @escaping (EventKitSaveResult) -> Void) {
        let work = { [weak self] in
            guard let self = self else { return }
            let result: EventKitSaveResult
            if type == .reminder {
                if let list = self.store.defaultCalendarForNewReminders() {
                    result = .items(items.map { self.writeReminder($0, calendar: list) })
                } else {
                    result = .noDefaultContainer(type)
                }
            } else {
                if let calendar = self.store.defaultCalendarForNewEvents {
                    result = .items(items.map { self.writeEvent($0, calendar: calendar) })
                } else {
                    result = .noDefaultContainer(type)
                }
            }
            self.deliver(result, completion)
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    private func writeReminder(_ item: SaveItem, calendar: EKCalendar) -> Bool {
        let reminder = EKReminder(eventStore: store)
        reminder.title = item.title
        reminder.calendar = calendar
        var cal = Calendar.current
        cal.timeZone = TimeZone.current
        let due = cal.dateComponents([.year, .month, .day, .hour, .minute], from: item.firstOccurrence)
        var dueComponents = due
        dueComponents.calendar = cal
        dueComponents.timeZone = cal.timeZone
        reminder.dueDateComponents = dueComponents
        reminder.addAlarm(EKAlarm(absoluteDate: item.firstOccurrence))
        if let rule = recurrenceRule(for: item) {
            reminder.addRecurrenceRule(rule)
        }
        do {
            try store.save(reminder, commit: true)
            return true
        } catch {
            store.reset()
            return false
        }
    }

    private func writeEvent(_ item: SaveItem, calendar: EKCalendar) -> Bool {
        let event = EKEvent(eventStore: store)
        event.title = item.title
        event.calendar = calendar
        event.startDate = item.firstOccurrence
        event.endDate = item.firstOccurrence.addingTimeInterval(TimeInterval(EventKitSaver.eventDurationMinutes * 60))
        event.addAlarm(EKAlarm(absoluteDate: item.firstOccurrence))
        if let rule = recurrenceRule(for: item) {
            event.addRecurrenceRule(rule)
        }
        do {
            try store.save(event, span: .thisEvent, commit: true)
            return true
        } catch {
            store.reset()
            return false
        }
    }

    /// No-end daily or weekly rule (16.5). Nil for one-time items.
    private func recurrenceRule(for item: SaveItem) -> EKRecurrenceRule? {
        switch item.recurrence {
        case .none:
            return nil
        case .daily:
            return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: nil)
        case .weekly:
            let days = item.days.map { EKRecurrenceDayOfWeek(EventKitSaver.dayOfWeek($0)) }
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1,
                                    daysOfTheWeek: days.isEmpty ? nil : days,
                                    daysOfTheMonth: nil, monthsOfTheYear: nil,
                                    weeksOfTheYear: nil, daysOfTheYear: nil,
                                    setPositions: nil, end: nil)
        }
    }

    private static func dayOfWeek(_ day: Weekday) -> EKWeekday {
        switch day {
        case .sun: return .sunday
        case .mon: return .monday
        case .tue: return .tuesday
        case .wed: return .wednesday
        case .thu: return .thursday
        case .fri: return .friday
        case .sat: return .saturday
        }
    }

    private func deliver(_ result: EventKitSaveResult, _ completion: @escaping (EventKitSaveResult) -> Void) {
        if Thread.isMainThread {
            completion(result)
        } else {
            DispatchQueue.main.async { completion(result) }
        }
    }
}
