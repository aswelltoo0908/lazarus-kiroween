// Action and clarification parsing (docs/api-contract.md v1, §5.1 and §5.2; Requirement 7).
// Input values come from JSONSerialization. Every read is a defensive `as?` cast; there are no
// force unwraps and no unchecked indexing, so arbitrary JSON shapes cannot trap.
import Foundation

enum ActionParseResult: Equatable {
    case absent
    case action(ActionItem)
    case reject
}

enum ClarificationParseResult: Equatable {
    case absent
    case clarification(NeedsClarification)
    case reject
}

enum ActionParser {
    /// The six documented `action` keys (§5.1). All must be present when `type` is not null (7.8).
    static let actionKeys: [String] = ["type", "title", "start", "recurrence", "times", "days"]

    static let titleMaxCharacters = 60

    // MARK: - action (§5.1)

    /// `json` is the value of the top-level `action` key. A Swift `nil` (missing key) is rejected:
    /// only an explicit JSON `null` means absent (7.1). The validator rejects a missing key first (6.3).
    static func parseAction(_ json: Any?) -> ActionParseResult {
        guard let value = json else { return .reject }
        if value is NSNull { return .absent }                       // 7.1
        guard let object = value as? [String: Any] else { return .reject }  // 7.2

        // `type` must be present. Only an explicit null means absent (7.1); a missing `type`
        // is a missing documented key on an object whose type is not null (7.8).
        guard let typeValue = object["type"] else { return .reject }
        if typeValue is NSNull { return .absent }                   // 7.1

        for key in actionKeys where object[key] == nil {            // 7.8
            return .reject
        }

        guard let typeString = string(typeValue),
              let type = ActionType(rawValue: typeString) else { return .reject }  // 7.2

        guard let title = string(object["title"]),
              title.count >= 1, title.count <= titleMaxCharacters else { return .reject }  // 7.3

        // 7.4: null or ISO 8601 with a numeric offset or Z.
        var start: String?
        if let startValue = object["start"], !(startValue is NSNull) {
            guard let s = string(startValue), isISO8601WithZone(s) else { return .reject }
            start = s
        }

        // 7.5: null or daily/weekly/none.
        var recurrence: Recurrence?
        if let recurrenceValue = object["recurrence"], !(recurrenceValue is NSNull) {
            guard let s = string(recurrenceValue), let r = Recurrence(rawValue: s) else { return .reject }
            recurrence = r
        }

        // 7.6: null or an array of "HH:mm" strings, 00:00 to 23:59.
        var times: [String]?
        if let timesValue = object["times"], !(timesValue is NSNull) {
            guard let items = timesValue as? [Any] else { return .reject }
            var parsed: [String] = []
            for item in items {
                guard let s = string(item), isTimeOfDay(s) else { return .reject }
                parsed.append(s)
            }
            times = parsed
        }

        // 7.7: null or an array of mon...sun.
        var days: [Weekday]?
        if let daysValue = object["days"], !(daysValue is NSNull) {
            guard let items = daysValue as? [Any] else { return .reject }
            var parsed: [Weekday] = []
            for item in items {
                guard let s = string(item), let day = Weekday(rawValue: s) else { return .reject }
                parsed.append(day)
            }
            days = parsed
        }

        return .action(ActionItem(type: type,
                                  title: title,
                                  start: start,
                                  recurrence: recurrence,
                                  times: times,
                                  days: days))
    }

    // MARK: - needsClarification (§5.2)

    /// `json` is the value of the top-level `needsClarification` key. A Swift `nil` (missing key) is rejected.
    static func parseClarification(_ json: Any?) -> ClarificationParseResult {
        guard let value = json else { return .reject }
        if value is NSNull { return .absent }
        guard let object = value as? [String: Any] else { return .reject }   // 7.9

        guard string(object["field"]) == "start",
              string(object["reason"]) == "ambiguous-ampm" else { return .reject }  // 7.9

        // 7.10: a non-empty array of { label: non-empty string, start: ISO 8601 with offset or Z }.
        guard let items = object["options"] as? [Any], !items.isEmpty else { return .reject }
        var options: [ClarificationOption] = []
        for item in items {
            guard let option = item as? [String: Any],
                  let label = string(option["label"]), !label.isEmpty,
                  let start = string(option["start"]), isISO8601WithZone(start) else { return .reject }
            options.append(ClarificationOption(label: label, start: start))
        }
        return .clarification(NeedsClarification(options: options))
    }

    // MARK: - Value checks

    /// A JSON string only. JSONSerialization bridges strings as NSString and numbers/booleans as
    /// NSNumber; an NSNumber never casts to String, so a number is never accepted as a string.
    static func string(_ value: Any?) -> String? {
        guard let value = value, !(value is NSNumber) else { return nil }
        return value as? String
    }

    /// 24-hour "HH:mm", ASCII digits only, 00:00 to 23:59.
    static func isTimeOfDay(_ s: String) -> Bool {
        let bytes = Array(s.utf8)
        guard bytes.count == 5, bytes[2] == UInt8(ascii: ":") else { return false }
        guard let h1 = digit(bytes[0]), let h2 = digit(bytes[1]),
              let m1 = digit(bytes[3]), let m2 = digit(bytes[4]) else { return false }
        let hour = h1 * 10 + h2
        let minute = m1 * 10 + m2
        return hour <= 23 && minute <= 59
    }

    /// ISO 8601 internet date-time that ends in `Z` or `±HH:MM`; an offsetless value is rejected (7.4, 7.10).
    static func isISO8601WithZone(_ s: String) -> Bool {
        guard hasZoneSuffix(s) else { return false }
        if internetDateTime.date(from: s) != nil { return true }
        return internetDateTimeFractional.date(from: s) != nil
    }

    /// The instant for a string that passed `isISO8601WithZone`; nil otherwise. Reuses the same
    /// formatters, so there is one definition of a valid zone-aware timestamp.
    static func parseISO8601(_ s: String) -> Date? {
        guard hasZoneSuffix(s) else { return nil }
        return internetDateTime.date(from: s) ?? internetDateTimeFractional.date(from: s)
    }

    // MARK: - Private helpers

    private static let internetDateTime: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let internetDateTimeFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func hasZoneSuffix(_ s: String) -> Bool {
        let bytes = Array(s.utf8)
        let n = bytes.count
        if n >= 1 && bytes[n - 1] == UInt8(ascii: "Z") { return true }
        guard n >= 6 else { return false }
        let sign = bytes[n - 6]
        guard sign == UInt8(ascii: "+") || sign == UInt8(ascii: "-") else { return false }
        return digit(bytes[n - 5]) != nil
            && digit(bytes[n - 4]) != nil
            && bytes[n - 3] == UInt8(ascii: ":")
            && digit(bytes[n - 2]) != nil
            && digit(bytes[n - 1]) != nil
    }

    private static func digit(_ b: UInt8) -> Int? {
        guard b >= UInt8(ascii: "0") && b <= UInt8(ascii: "9") else { return nil }
        return Int(b - UInt8(ascii: "0"))
    }
}
