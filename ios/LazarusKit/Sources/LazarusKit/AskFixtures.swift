// Synthetic `POST /v1/ask` response bodies for Fixture_Mode and the Kit_Package tests
// (docs/api-contract.md v1, §6.2 and §12; voice-assistant Requirement 17.4 to 17.7, 17.9, 17.11, 17.13).
// Every name, number, and sentence here is synthetic. Every body carries `source: "fixture"`.
// Builders return response bytes so the same Ask_Validator runs on them as on live bytes.
import Foundation

public enum AskFixtures {

    /// Fixed synthetic request ids.
    public static let reminderRequestId = "req_fixture_ask_reminder"
    public static let genericRequestId = "req_fixture_ask_generic"
    public static let malformedRequestId = "req_fixture_ask_malformed"

    /// §12 voice reminder question, unchanged.
    public static let reminderQuestion = "Sure. Do you mean 8 in the morning or 8 at night?"

    /// The next 08:00 and 20:00 strictly after `now` in `timeZone`, as ISO 8601 with a numeric UTC offset.
    /// Returns `[(label, start)]` for "8:00 AM" and "8:00 PM" in that order. A wall time that falls in a
    /// DST gap resolves to the next valid time (`.nextTime`), so this never traps.
    public static func clarificationStarts(now: Date, timeZone: TimeZone) -> [(label: String, start: String)] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let specs: [(String, Int)] = [("8:00 AM", 8), ("8:00 PM", 20)]
        return specs.map { spec in
            var parts = DateComponents()
            parts.hour = spec.1
            parts.minute = 0
            parts.second = 0
            let date = calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime)
                ?? now.addingTimeInterval(24 * 3600)
            return (spec.0, APIClient.clientNowString(date, timeZone: timeZone))
        }
    }

    /// §12 voice reminder Ask_Fixture: a daily reminder with `start`, `times`, and `days` null, and a
    /// `needsClarification` of `field` "start", `reason` "ambiguous-ampm" with the 8:00 AM and 8:00 PM options.
    public static func voiceReminder(title: String, now: Date, timeZone: TimeZone = .current) -> Data {
        let options: [[String: Any]] = clarificationStarts(now: now, timeZone: timeZone).map {
            ["label": $0.label, "start": $0.start]
        }
        let object: [String: Any] = [
            "requestId": reminderRequestId,
            "source": "fixture",
            "sentences": [reminderQuestion],
            "action": [
                "type": "reminder",
                "title": title,
                "start": NSNull(),
                "recurrence": "daily",
                "times": NSNull(),
                "days": NSNull()
            ] as [String: Any],
            "needsClarification": [
                "field": "start",
                "reason": "ambiguous-ampm",
                "options": options
            ] as [String: Any]
        ]
        return encode(object)
    }

    /// Generic Ask_Fixture (17.6): two fixed sentences, `action` and `needsClarification` null.
    public static let generic: Data = encode([
        "requestId": genericRequestId,
        "source": "fixture",
        "sentences": [Copy.askFixtureTestAnswer, Copy.askFixtureSwitchToLive],
        "action": NSNull(),
        "needsClarification": NSNull()
    ])

    /// Malformed Ask_Fixture: a JSON object that fails Ask_Validator (`sentences` is a string and
    /// `needsClarification` is missing). `requestId` is valid, so the Ask_Unknown_Result keeps it.
    public static let malformed = Data("""
    {
      "requestId": "\(malformedRequestId)",
      "source": "fixture",
      "sentences": "This field should be an array.",
      "action": null
    }
    """.utf8)

    private static func encode(_ object: [String: Any]) -> Data {
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }
}
