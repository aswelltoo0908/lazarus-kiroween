import Foundation
@testable import LazarusKit

// Input generators for the Property_Test_Suite (Requirement 15.4, 15.5).
//
// Three families of inputs for `ResponseValidator.validate(bytes:source:)`:
//   - random byte sequences,
//   - random JSON values (nested objects and arrays, strings with emoji, URLs, Markdown, the word
//     "safe", control characters, numbers, booleans, null),
//   - valid fixtures from `Fixtures.swift` (plus derived valid variants) mutated by one entry of a
//     tagged mutation catalogue. Every mutation is chosen so that the result is guaranteed to fail a
//     Requirement 6 or 7 rule; `GeneratorSmokeTests` checks this for every mutation kind and base.
//
// JSON is modelled as `JSONValue` with ordered object members and serialized by hand, so the bytes
// depend only on the seed (no Dictionary ordering, no JSONSerialization writing).

// MARK: - JSON model

indirect enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([JSONMember])
}

struct JSONMember: Equatable {
    var key: String
    var value: JSONValue
}

/// One step of a path into a JSON tree.
enum PathStep {
    case key(String)
    case index(Int)
}

extension JSONValue {
    /// Object member access. Setting `nil` removes the member; setting on a non-object does nothing.
    subscript(_ key: String) -> JSONValue? {
        get {
            guard case .object(let members) = self else { return nil }
            return members.first(where: { $0.key == key })?.value
        }
        set {
            guard case .object(var members) = self else { return }
            if let i = members.firstIndex(where: { $0.key == key }) {
                if let value = newValue {
                    members[i].value = value
                } else {
                    members.remove(at: i)
                }
            } else if let value = newValue {
                members.append(JSONMember(key: key, value: value))
            }
            self = .object(members)
        }
    }

    var isObject: Bool {
        if case .object = self { return true }
        return false
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let items) = self { return items }
        return nil
    }

    var memberKeys: [String] {
        if case .object(let members) = self { return members.map { $0.key } }
        return []
    }

    func value(at path: [PathStep]) -> JSONValue? {
        guard let first = path.first else { return self }
        let rest = Array(path.dropFirst())
        switch first {
        case .key(let key):
            return self[key]?.value(at: rest)
        case .index(let i):
            guard let items = arrayValue, i >= 0, i < items.count else { return nil }
            return items[i].value(at: rest)
        }
    }

    /// Sets (or, with `nil`, removes) the value at `path`. Missing intermediate values are left alone.
    mutating func setValue(_ newValue: JSONValue?, at path: [PathStep]) {
        guard let first = path.first else {
            if let value = newValue { self = value }
            return
        }
        let rest = Array(path.dropFirst())
        switch first {
        case .key(let key):
            if rest.isEmpty {
                self[key] = newValue
            } else if var child = self[key] {
                child.setValue(newValue, at: rest)
                self[key] = child
            }
        case .index(let i):
            guard var items = arrayValue, i >= 0, i < items.count else { return }
            if rest.isEmpty {
                if let value = newValue {
                    items[i] = value
                } else {
                    items.remove(at: i)
                }
            } else {
                items[i].setValue(newValue, at: rest)
            }
            self = .array(items)
        }
    }

    // MARK: Serialization

    func serialized() -> Data {
        var out = ""
        append(to: &out)
        return Data(out.utf8)
    }

    var jsonText: String {
        var out = ""
        append(to: &out)
        return out
    }

    private func append(to out: inout String) {
        switch self {
        case .null:
            out += "null"
        case .bool(let b):
            out += b ? "true" : "false"
        case .int(let i):
            out += String(i)
        case .double(let d):
            out += d.isFinite ? "\(d)" : "0"
        case .string(let s):
            JSONValue.appendQuoted(s, to: &out)
        case .array(let items):
            out += "["
            for (i, item) in items.enumerated() {
                if i > 0 { out += "," }
                item.append(to: &out)
            }
            out += "]"
        case .object(let members):
            out += "{"
            for (i, member) in members.enumerated() {
                if i > 0 { out += "," }
                JSONValue.appendQuoted(member.key, to: &out)
                out += ":"
                member.value.append(to: &out)
            }
            out += "}"
        }
    }

    private static func appendQuoted(_ s: String, to out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04X", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }

    // MARK: Foundation bridging

    /// The value as JSONSerialization would produce it (NSNull, NSNumber, NSString, arrays, dictionaries),
    /// for calling `ActionParser` directly.
    func foundationObject() -> Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return NSNumber(value: b)
        case .int(let i): return NSNumber(value: i)
        case .double(let d): return NSNumber(value: d)
        case .string(let s): return s as NSString
        case .array(let items): return items.map { $0.foundationObject() }
        case .object(let members):
            var dict: [String: Any] = [:]
            for member in members { dict[member.key] = member.value.foundationObject() }
            return dict
        }
    }

    /// Converts a JSONSerialization result. Object members are sorted by key, so the tree is deterministic.
    static func from(foundation value: Any) -> JSONValue? {
        if value is NSNull { return .null }
        if let number = value as? NSNumber {
            if CFGetTypeID(number as CFTypeRef) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            if CFNumberIsFloatType(number as CFNumber) { return .double(number.doubleValue) }
            return .int(number.intValue)
        }
        if let s = value as? String { return .string(s) }
        if let items = value as? [Any] {
            var result: [JSONValue] = []
            for item in items {
                guard let converted = from(foundation: item) else { return nil }
                result.append(converted)
            }
            return .array(result)
        }
        if let dict = value as? [String: Any] {
            var members: [JSONMember] = []
            for key in dict.keys.sorted() {
                guard let raw = dict[key], let converted = from(foundation: raw) else { return nil }
                members.append(JSONMember(key: key, value: converted))
            }
            return .object(members)
        }
        return nil
    }

    static func parse(_ data: Data) -> JSONValue? {
        guard let parsed = try? JSONSerialization.jsonObject(with: data, options: []) else { return nil }
        return from(foundation: parsed)
    }
}

// MARK: - Generated cases

struct GeneratedCase: CustomStringConvertible {
    enum Family: String {
        case randomBytes, randomJSON, mutatedFixture
    }

    let family: Family
    /// What was generated, e.g. "amoxicillin: setNull action.title".
    let label: String
    let bytes: Data
    /// True only when the input is guaranteed to fail a Requirement 6 or 7 rule (or is not a JSON object).
    let knownInvalid: Bool
    /// The `requestId` the Unknown_Result must carry: the raw non-empty string `requestId`, or nil when
    /// the validator must fall back to its injected `newId()`. Meaningful when `knownInvalid` is true.
    let expectedRawRequestId: String?
    let mutation: MutationKind?

    var description: String {
        return "[\(family.rawValue)] \(label); knownInvalid=\(knownInvalid); "
            + "expectedRawRequestId=\(expectedRawRequestId.map { "\"\($0)\"" } ?? "nil"); "
            + "bytes(\(bytes.count)): \(Generators.preview(bytes))"
    }
}

struct ValidCase: CustomStringConvertible {
    let label: String
    let bytes: Data
    /// The validated response the validator must return, field for field (Property 3).
    let expected: ExplainResponse

    var description: String {
        return "[validResponse] \(label); bytes(\(bytes.count)): \(Generators.preview(bytes))"
    }
}

struct FixtureBase {
    let name: String
    let value: JSONValue
}

// MARK: - Mutation catalogue

/// Each kind is applied so that the mutated fixture is guaranteed invalid (Requirement 15.5).
/// Nulls that the contract allows are never used as mutations: `action`, `needsClarification`,
/// `action.type`, `action.start`/`recurrence`/`times`/`days`, and `risk` unless `kind` is "message".
enum MutationKind: String, CaseIterable {
    case deleteField            // a top-level key, or a required key of a present action/risk/clarification
    case changeType             // a value of a type the contract rejects (never a valid null)
    case setNull                // a required non-null field set to null
    case unknownEnum            // a near-miss value for an enum field
    case outOfRangeLength       // title or action.title with 0 or 61+ characters
    case longKeyPoint           // a keyPoints item with Word_Count >= 12
    case tooManyKeyPoints       // 4 to 6 keyPoints
    case longSentence           // a sentences item with Word_Count > 25
    case urlSentence            // a sentences item containing URL_Text
    case sentenceCount          // 0 sentences, 4 to 6 sentences, or an empty sentence
    case screenedText           // Markdown, emoji, URL_Text, or the whole word "safe" in a screened field
    case invalidAdvice          // empty advice, > 2 sentences, or a sentence with Word_Count > 25
    case messageWithoutRisk     // kind "message" with risk null
    case invalidAction          // bad start or times, or an action object missing documented keys
    case invalidClarification   // bad field, reason, or options
    case emptyRequestId         // requestId ""
}

enum Generators {

    // MARK: Vocabulary and pools

    /// Words that pass every screening rule. Includes the allowed edge tokens `7726`,
    /// `ReportFraud.ftc.gov`, and `unsafe` (not the whole word "safe"). No word is a prefix-cut risk
    /// for "safe" when titles are cut to an exact length.
    static let words: [String] = [
        "the", "label", "says", "package", "held", "for", "a", "fee", "call", "your", "bank",
        "using", "number", "on", "card", "take", "one", "capsule", "daily", "with", "water",
        "menu", "lists", "soup", "rice", "chicken", "check", "sender", "official", "website",
        "phone", "7726", "ReportFraud.ftc.gov", "USPS", "500", "mg", "unsafe", "today", "notice",
        "pay", "toll", "road", "reminder", "morning", "evening", "pharmacist", "doctor", "ask",
        "staff", "café", "naïve"
    ]

    static let documentedKeys: [String] = ResponseValidator.documentedKeys
    static let actionKeys: [String] = ActionParser.actionKeys
    static let riskKeys: [String] = ["level", "category", "advice"]
    static let clarificationKeys: [String] = ["field", "reason", "options"]
    static let optionKeys: [String] = ["label", "start"]

    /// Undocumented top-level keys (case variants of documented keys included; the contract is case-sensitive).
    static let noiseKeys: [String] = [
        "model", "debug", "x-trace", "requestID", "Source", "risk_level", "extra", "_meta",
        "keypoints", "Title", "confidence"
    ]

    static let kinds: [Kind] = [.medicine, .bill, .flyer, .sign, .menu, .manual, .message, .other, .unclear]
    static let riskLevels: [RiskLevel] = [.high, .medium, .low, .unknown]
    static let riskCategories: [RiskCategory] = [
        .delivery, .toll, .bank, .paymentApp, .irs, .job, .crypto, .romance, .medicare, .other
    ]
    static let weekdays: [Weekday] = [.mon, .tue, .wed, .thu, .fri, .sat, .sun]
    static let recurrences: [Recurrence] = [.daily, .weekly, .none]

    static let interestingStrings: [String] = [
        "", "a", "safe", "Safe.", "unsafe", "https://x", "HTTP://EXAMPLE.COM", "a/b", "**bold**",
        "__x__", "`code`", "[link](page)", "# Heading", "- item", "> quote", "| cell |", "😀", "❤\u{FE0F}",
        "7726", "ReportFraud.ftc.gov", "\u{0000}", "\n", "\r\n", "\"quoted\"", "back\\slash", "\u{202E}rtl",
        "e\u{0301}", "𝕏", "中文", "live", "fixture", "message", "unclear", "high", "unknown", "delivery",
        "payment-app", "reminder", "event", "daily", "none", "08:00", "24:00", "mon", "start",
        "ambiguous-ampm", "2026-12-03T08:00:00-05:00", "2026-12-03T08:00:00", "req_ex1",
        String(repeating: "word ", count: 80), String(repeating: "x", count: 300)
    ]

    static let stringCharacters: [String] = [
        "a", "Z", "0", " ", "\n", "\t", "/", "#", "*", "-", "|", ">", "`", "_", "\"", "\\", ".", "!",
        "é", "中", "😀", "❤", "\u{FE0F}", "\u{0301}", "\u{0000}", "\u{001F}", "\u{2028}", "𝕏", "7"
    ]

    static let interestingInts: [Int] = [0, 1, -1, 7726, 11, 12, 25, 26, 60, 61, Int.max, Int.min]
    static let interestingDoubles: [Double] = [0.5, -0.0, 3.14159, 1e300, -1e-300, 2.5e10, 0.1]

    static let invalidStarts: [String] = [
        "2026-12-03T08:00:00", "2026-12-03", "8 AM", "", "tomorrow at 8", "2026-12-03T08:00:00+0500",
        "Z", "12/03/2026 08:00 -05:00", "08:00"
    ]
    static let invalidTimes: [String] = [
        "24:00", "7:5", "8:00", "08:60", "0800", "", "08:00:00", "8am", "-1:00", "٠٨:٠٠", "08:0a", " 08:00"
    ]
    static let urlTokens: [String] = [
        "https://x", "http://example.com", "HTTPS://WWW.EXAMPLE.COM", "a/b", "and/or",
        "www.example.com/pay", "hTtP://x"
    ]
    static let markdownTokens: [String] = [
        "**Note**", "__note__", "`code`", "[link](page)", "\n# Heading", "\n- item", "\n* item",
        "\n> quote", "\n| cell |", "\n#tag"
    ]
    static let markdownPrefixes: [String] = ["# ", "- ", "* ", "> ", "| ", "#"]
    static let emojiTokens: [String] = ["😀", "❤\u{FE0F}", "🚨", "👍🏽", "📦", "\u{2705}"]
    static let safeTokens: [String] = ["safe", "Safe", "SAFE", "safe.", "(safe)", "safe,"]

    static let enumNearMisses: [String: [String]] = [
        "source": ["", "Live", "FIXTURE", "test", "live ", " fixture", "mock", "offline"],
        "kind": ["", "Message", "scam", "warning", "receipt", "medicines", " menu", "unclear "],
        "level": ["", "High", "critical", "none", "moderate", "unknown "],
        "category": ["", "payment_app", "paymentApp", "Delivery", "phishing", "tax", "other "],
        "type": ["", "Reminder", "alarm", "task", "reminders", "event "],
        "recurrence": ["", "Daily", "monthly", "yearly", "once", "never"],
        "days": ["", "monday", "Mon", "MON", "mo", "sun ", "weekday"],
        "field": ["", "Start", "time", "end", "date"],
        "reason": ["", "ambiguous", "ambiguous-date", "Ambiguous-AMPM", "ampm"]
    ]

    // MARK: Valid bases

    /// The valid fixtures and derived valid variants that mutations start from. Every base must pass
    /// the validator unchanged (checked by `GeneratorSmokeTests`).
    static let validBases: [FixtureBase] = {
        let usps = JSONValue.parse(Fixtures.uspsExample) ?? .null
        let amoxicillin = JSONValue.parse(Fixtures.amoxicillin) ?? .null
        let menu = JSONValue.parse(Fixtures.foreignMenu) ?? .null

        // A present action with every optional field set, plus a clarification.
        var scheduled = amoxicillin
        scheduled["requestId"] = .string("req_fixture_amoxicillin_scheduled")
        scheduled.setValue(.string("2026-12-03T08:00:00-05:00"), at: [.key("action"), .key("start")])
        scheduled.setValue(.string("weekly"), at: [.key("action"), .key("recurrence")])
        scheduled.setValue(.array([.string("08:00"), .string("20:00")]), at: [.key("action"), .key("times")])
        scheduled.setValue(.array([.string("mon"), .string("thu")]), at: [.key("action"), .key("days")])
        scheduled["needsClarification"] = .object([
            JSONMember(key: "field", value: .string("start")),
            JSONMember(key: "reason", value: .string("ambiguous-ampm")),
            JSONMember(key: "options", value: .array([
                .object([JSONMember(key: "label", value: .string("8:00 AM")),
                         JSONMember(key: "start", value: .string("2026-12-03T08:00:00-05:00"))]),
                .object([JSONMember(key: "label", value: .string("8:00 PM")),
                         JSONMember(key: "start", value: .string("2026-12-03T20:00:00-05:00"))])
            ]))
        ])

        // An action object whose type is null (absent, 7.1); its other keys may be missing.
        var nullTypeAction = menu
        nullTypeAction["requestId"] = .string("req_fixture_menu_typenull")
        nullTypeAction["action"] = .object([JSONMember(key: "type", value: .null)])

        // A non-message kind with a risk object.
        var otherWithRisk = usps
        otherWithRisk["requestId"] = .string("req_fixture_other_low")
        otherWithRisk["kind"] = .string("other")
        otherWithRisk.setValue(.string("low"), at: [.key("risk"), .key("level")])
        otherWithRisk.setValue(.string("bank"), at: [.key("risk"), .key("category")])

        return [
            FixtureBase(name: "uspsExample", value: usps),
            FixtureBase(name: "amoxicillin", value: amoxicillin),
            FixtureBase(name: "foreignMenu", value: menu),
            FixtureBase(name: "amoxicillinScheduled", value: scheduled),
            FixtureBase(name: "menuNullTypeAction", value: nullTypeAction),
            FixtureBase(name: "otherWithLowRisk", value: otherWithRisk)
        ]
    }()

    // MARK: Mixed families

    /// Any input (Property 1): random bytes, random JSON, or a mutated fixture. Some random JSON
    /// inputs may happen to be valid; `knownInvalid` is true only when invalidity is guaranteed.
    static func anyInput(_ rng: inout SeededRNG) -> GeneratedCase {
        switch rng.int(in: 0...9) {
        case 0...1: return randomBytesCase(&rng, guaranteedInvalid: false)
        case 2...4: return randomJSONCase(&rng, guaranteedInvalid: false)
        default: return mutatedFixtureCase(&rng)
        }
    }

    /// A known-invalid input (Property 2) from one of the three families.
    static func invalidInput(_ rng: inout SeededRNG) -> GeneratedCase {
        switch rng.int(in: 0...9) {
        case 0...1: return randomBytesCase(&rng, guaranteedInvalid: true)
        case 2...4: return randomJSONCase(&rng, guaranteedInvalid: true)
        default: return mutatedFixtureCase(&rng)
        }
    }

    // MARK: Random bytes

    static func randomBytesCase(_ rng: inout SeededRNG, guaranteedInvalid: Bool) -> GeneratedCase {
        var attempt = 0
        while true {
            let (label, bytes) = randomBytes(&rng, allowValidLooking: !guaranteedInvalid)
            let parsed = JSONValue.parse(bytes)
            let looksComplete = parsed.map(hasAllDocumentedKeys) ?? false
            if !guaranteedInvalid || !looksComplete {
                return GeneratedCase(family: .randomBytes, label: label, bytes: bytes,
                                     knownInvalid: !looksComplete,
                                     expectedRawRequestId: rawRequestId(parsing: bytes),
                                     mutation: nil)
            }
            attempt += 1
            if attempt > 8 {
                return GeneratedCase(family: .randomBytes, label: "empty", bytes: Data(),
                                     knownInvalid: true, expectedRawRequestId: nil, mutation: nil)
            }
        }
    }

    static let byteSoupTokens: [String] = [
        "{", "}", "[", "]", ":", ",", "\"", "null", "true", "false", "1", "-", "e", "0.5", " ", "\n",
        "\\", "\\u00", "\"requestId\"", "\"req_x\"", "\"kind\"", "\"message\"", "\"risk\"", "{}", "[]"
    ]

    /// Byte sequences: uniform random bytes, JSON-token soup, strict prefixes of a valid fixture,
    /// and (only when `allowValidLooking`) a fixture with trailing garbage or in UTF-16.
    static func randomBytes(_ rng: inout SeededRNG, allowValidLooking: Bool) -> (String, Data) {
        let modes = allowValidLooking ? 6 : 4
        switch rng.int(in: 0...(modes - 1)) {
        case 0:
            return ("empty", Data())
        case 1:
            let count = rng.int(in: 1...256)
            var bytes = [UInt8]()
            for _ in 0..<count { bytes.append(rng.byte()) }
            return ("uniform bytes", Data(bytes))
        case 2:
            var text = ""
            for _ in 0..<rng.int(in: 1...40) { text += rng.pick(byteSoupTokens) }
            return ("token soup", Data(text.utf8))
        case 3:
            let base = rng.pick(validBases)
            let full = base.value.serialized()
            let cut = rng.int(in: 0...(full.count - 1))
            return ("\(base.name) prefix \(cut)/\(full.count)", full.prefix(cut))
        case 4:
            let base = rng.pick(validBases)
            var data = base.value.serialized()
            data.append(contentsOf: Array(rng.pick(["}", "x", ",", "]]", "{}"]).utf8))
            return ("\(base.name) with trailing garbage", data)
        default:
            let base = rng.pick(validBases)
            let data = base.value.jsonText.data(using: .utf16) ?? Data()
            return ("\(base.name) as UTF-16", data)
        }
    }

    // MARK: Random JSON

    static func randomJSONCase(_ rng: inout SeededRNG, guaranteedInvalid: Bool) -> GeneratedCase {
        var value: JSONValue
        let shape: String
        switch rng.int(in: 0...3) {
        case 0:
            value = randomJSON(&rng, depth: 4)          // a top-level scalar (not a JSON object)
            shape = "top-level value"
        case 1:
            value = .array(randomArrayItems(&rng, depth: 1))
            shape = "top-level array"
        case 2:
            value = randomObject(&rng, depth: 1)
            shape = "random object"
        default:
            value = responseShaped(&rng)
            shape = "response-shaped object"
        }
        var label = shape
        if guaranteedInvalid && hasAllDocumentedKeys(value) {
            let key = rng.pick(documentedKeys)
            value[key] = nil
            label += ", deleted \(key)"
        }
        return GeneratedCase(family: .randomJSON, label: label, bytes: value.serialized(),
                             knownInvalid: !hasAllDocumentedKeys(value),
                             expectedRawRequestId: rawRequestId(of: value),
                             mutation: nil)
    }

    static func randomJSON(_ rng: inout SeededRNG, depth: Int, maxDepth: Int = 4) -> JSONValue {
        let roll = depth >= maxDepth ? rng.int(in: 0...4) : rng.int(in: 0...7)
        switch roll {
        case 0: return .null
        case 1: return .bool(rng.bool())
        case 2: return .int(randomInt(&rng))
        case 3: return .double(randomDouble(&rng))
        case 4: return .string(randomString(&rng))
        case 5: return .array(randomArrayItems(&rng, depth: depth + 1, maxDepth: maxDepth))
        default: return randomObject(&rng, depth: depth + 1, maxDepth: maxDepth)
        }
    }

    static func randomArrayItems(_ rng: inout SeededRNG, depth: Int, maxDepth: Int = 4) -> [JSONValue] {
        var items: [JSONValue] = []
        for _ in 0..<rng.int(in: 0...5) {
            items.append(randomJSON(&rng, depth: depth, maxDepth: maxDepth))
        }
        return items
    }

    static func randomObject(_ rng: inout SeededRNG, depth: Int, maxDepth: Int = 4) -> JSONValue {
        let keyPool = documentedKeys + actionKeys + riskKeys + clarificationKeys + optionKeys + noiseKeys
        var members: [JSONMember] = []
        for _ in 0..<rng.int(in: 0...6) {
            let key = rng.chance(3, in: 4) ? rng.pick(keyPool) : randomString(&rng)
            if members.contains(where: { $0.key == key }) { continue }   // unique keys only
            members.append(JSONMember(key: key, value: randomJSON(&rng, depth: depth, maxDepth: maxDepth)))
        }
        return .object(members)
    }

    /// A valid base with each documented value replaced by random JSON with probability 1/3, so the
    /// validator's later steps and the ActionParser see arbitrary shapes.
    static func responseShaped(_ rng: inout SeededRNG) -> JSONValue {
        var value = rng.pick(validBases).value
        for key in documentedKeys where rng.chance(1, in: 3) {
            value[key] = randomJSON(&rng, depth: 1)
        }
        return value
    }

    static func randomInt(_ rng: inout SeededRNG) -> Int {
        return rng.bool() ? rng.pick(interestingInts) : rng.int(in: -1_000_000...1_000_000)
    }

    static func randomDouble(_ rng: inout SeededRNG) -> Double {
        return rng.bool() ? rng.pick(interestingDoubles) : rng.unit() * 2000 - 1000
    }

    static func randomString(_ rng: inout SeededRNG) -> String {
        if rng.bool() { return rng.pick(interestingStrings) }
        var s = ""
        for _ in 0..<rng.int(in: 0...20) { s += rng.pick(stringCharacters) }
        return s
    }

    // MARK: Mutated fixtures

    static func mutatedFixtureCase(_ rng: inout SeededRNG) -> GeneratedCase {
        let base = rng.pick(validBases)
        var root = base.value
        let noise = addNoise(&root, &rng)
        let kind = rng.pick(MutationKind.allCases)
        let detail = mutate(&root, kind: kind, rng: &rng)
        let label = "\(base.name): \(kind.rawValue) \(detail)" + (noise.isEmpty ? "" : " (+\(noise))")
        return GeneratedCase(family: .mutatedFixture, label: label, bytes: root.serialized(),
                             knownInvalid: true, expectedRawRequestId: rawRequestId(of: root),
                             mutation: kind)
    }

    /// Adds 0 to 2 undocumented top-level keys (ignored by the validator, 6.4) and shuffles member order.
    @discardableResult
    static func addNoise(_ root: inout JSONValue, _ rng: inout SeededRNG) -> String {
        var added: [String] = []
        for _ in 0..<rng.int(in: 0...2) {
            let key = rng.pick(noiseKeys)
            if root[key] != nil { continue }
            root[key] = randomJSON(&rng, depth: 2)
            added.append(key)
        }
        if case .object(let members) = root {
            root = .object(rng.shuffle(members))
        }
        return added.joined(separator: ", ")
    }

    /// An edit the catalogue can apply to a base. `apply` returns a description of what changed.
    struct Edit {
        let apply: (inout JSONValue, inout SeededRNG) -> String
    }

    /// Applies one mutation of `kind` to a valid response object and returns a description.
    /// The result is guaranteed to fail a Requirement 6 or 7 rule. Every kind has at least one edit
    /// that applies to any valid response object.
    static func mutate(_ root: inout JSONValue, kind: MutationKind, rng: inout SeededRNG) -> String {
        let edits = candidateEdits(kind: kind, root: root)
        guard !edits.isEmpty else { return "(no applicable edit)" }
        let edit = edits[rng.index(edits.count)]
        return edit.apply(&root, &rng)
    }

    static func candidateEdits(kind: MutationKind, root: JSONValue) -> [Edit] {
        let actionIsObject = root["action"]?.isObject == true
        let actionPresent = actionIsObject && root["action"]?["type"]?.stringValue != nil
        let riskIsObject = root["risk"]?.isObject == true
        let clarificationIsObject = root["needsClarification"]?.isObject == true
        let optionCount = root["needsClarification"]?["options"]?.arrayValue?.count ?? 0
        let kindIsMessage = root["kind"]?.stringValue == "message"

        let action: [PathStep] = [.key("action")]
        let risk: [PathStep] = [.key("risk")]
        let clarification: [PathStep] = [.key("needsClarification")]
        let options = clarification + [.key("options")]

        var edits: [Edit] = []

        switch kind {
        case .deleteField:
            var paths: [[PathStep]] = documentedKeys.map { [.key($0)] }
            if actionPresent { paths += actionKeys.map { action + [.key($0)] } }
            if riskIsObject { paths += riskKeys.map { risk + [.key($0)] } }
            if clarificationIsObject { paths += clarificationKeys.map { clarification + [.key($0)] } }
            for i in 0..<optionCount {
                paths += optionKeys.map { options + [.index(i), .key($0)] }
            }
            edits += paths.map { path in setEdit(path, "delete") { _ in nil } }

        case .changeType:
            for key in ["requestId", "source", "kind", "title"] {
                edits.append(setEdit([.key(key)], "changeType") { nonString(&$0) })
            }
            for key in ["keyPoints", "sentences"] {
                edits.append(setEdit([.key(key)], "changeType") { nonArray(&$0) })
                edits.append(itemEdit([.key(key)], "changeType item") { nonStringOrNull(&$0) })
            }
            for key in ["action", "needsClarification", "risk"] {
                edits.append(setEdit([.key(key)], "changeType") { nonObject(&$0) })
            }
            if actionIsObject {
                edits.append(setEdit(action + [.key("type")], "changeType") { nonString(&$0) })
            }
            if actionPresent {
                for key in ["title", "start", "recurrence"] {
                    edits.append(setEdit(action + [.key(key)], "changeType") { nonString(&$0) })
                }
                for key in ["times", "days"] {
                    edits.append(setEdit(action + [.key(key)], "changeType") { nonArray(&$0) })
                    edits.append(itemEdit(action + [.key(key)], "changeType item") { nonStringOrNull(&$0) })
                }
            }
            if riskIsObject {
                edits += riskKeys.map { key in setEdit(risk + [.key(key)], "changeType") { nonString(&$0) } }
            }
            if clarificationIsObject {
                for key in ["field", "reason"] {
                    edits.append(setEdit(clarification + [.key(key)], "changeType") { nonString(&$0) })
                }
                edits.append(setEdit(options, "changeType") { nonArray(&$0) })
                edits.append(itemEdit(options, "changeType item") { nonObjectOrNull(&$0) })
                for i in 0..<optionCount {
                    edits += optionKeys.map { key in
                        setEdit(options + [.index(i), .key(key)], "changeType") { nonString(&$0) }
                    }
                }
            }

        case .setNull:
            var paths: [[PathStep]] = ["requestId", "source", "kind", "title", "keyPoints", "sentences"]
                .map { [.key($0)] }
            if kindIsMessage { paths.append([.key("risk")]) }
            if actionPresent { paths.append(action + [.key("title")]) }
            if riskIsObject { paths += riskKeys.map { risk + [.key($0)] } }
            if clarificationIsObject { paths += clarificationKeys.map { clarification + [.key($0)] } }
            for i in 0..<optionCount {
                paths += optionKeys.map { options + [.index(i), .key($0)] }
            }
            edits += paths.map { path in setEdit(path, "setNull") { _ in .null } }
            edits.append(itemEdit([.key("keyPoints")], "setNull item") { _ in .null })
            edits.append(itemEdit([.key("sentences")], "setNull item") { _ in .null })
            if actionPresent {
                edits.append(itemEdit(action + [.key("times")], "setNull item") { _ in .null })
                edits.append(itemEdit(action + [.key("days")], "setNull item") { _ in .null })
            }
            if clarificationIsObject {
                edits.append(itemEdit(options, "setNull item") { _ in .null })
            }

        case .unknownEnum:
            edits.append(enumEdit([.key("source")], pool: "source"))
            edits.append(enumEdit([.key("kind")], pool: "kind"))
            if riskIsObject {
                edits.append(enumEdit(risk + [.key("level")], pool: "level"))
                edits.append(enumEdit(risk + [.key("category")], pool: "category"))
            }
            if actionIsObject { edits.append(enumEdit(action + [.key("type")], pool: "type")) }
            if actionPresent {
                edits.append(enumEdit(action + [.key("recurrence")], pool: "recurrence"))
                let pool = enumNearMisses["days"] ?? [""]
                edits.append(itemEdit(action + [.key("days")], "unknownEnum item") { .string($0.pick(pool)) })
            }
            if clarificationIsObject {
                edits.append(enumEdit(clarification + [.key("field")], pool: "field"))
                edits.append(enumEdit(clarification + [.key("reason")], pool: "reason"))
            }

        case .outOfRangeLength:
            var paths: [[PathStep]] = [[.key("title")]]
            if actionPresent { paths.append(action + [.key("title")]) }
            edits += paths.map { path in
                setEdit(path, "length") { rng in
                    rng.chance(1, in: 4) ? .string("") : .string(text(&rng, characters: 61...140))
                }
            }

        case .longKeyPoint:
            edits.append(itemEdit([.key("keyPoints")], "longKeyPoint") { rng in
                .string(sentence(&rng, words: 12...40, terminator: ""))
            })

        case .tooManyKeyPoints:
            edits.append(setEdit([.key("keyPoints")], "tooMany") { rng in
                var items: [JSONValue] = []
                for _ in 0..<rng.int(in: 4...6) {
                    items.append(.string(sentence(&rng, words: 1...8, terminator: "")))
                }
                return .array(items)
            })

        case .longSentence:
            edits.append(itemEdit([.key("sentences")], "longSentence") { rng in
                .string(sentence(&rng, words: 26...60, terminator: "."))
            })

        case .urlSentence:
            edits.append(itemEdit([.key("sentences")], "urlSentence") { rng in
                var tokens = sentence(&rng, words: 1...20, terminator: "")
                    .split(separator: " ").map(String.init)
                tokens.insert(rng.pick(urlTokens), at: rng.int(in: 0...tokens.count))
                return .string(tokens.joined(separator: " ") + ".")
            })

        case .sentenceCount:
            edits.append(setEdit([.key("sentences")], "sentenceCount") { rng in
                if rng.bool() { return .array([]) }
                var items: [JSONValue] = []
                for _ in 0..<rng.int(in: 4...6) {
                    items.append(.string(sentence(&rng, words: 1...12, terminator: ".")))
                }
                return .array(items)
            })
            edits.append(itemEdit([.key("sentences")], "emptySentence") { _ in .string("") })

        case .screenedText:
            edits.append(screenEdit([.key("title")], item: false))
            edits.append(screenEdit([.key("keyPoints")], item: true))
            edits.append(screenEdit([.key("sentences")], item: true))
            if riskIsObject { edits.append(screenEdit(risk + [.key("advice")], item: false)) }

        case .invalidAdvice:
            let makeAdvice: (inout SeededRNG) -> JSONValue = { rng in
                switch rng.int(in: 0...2) {
                case 0:
                    return .string("")
                case 1:
                    var parts: [String] = []
                    for _ in 0..<rng.int(in: 3...5) {
                        let terminator = rng.pick([".", "!", "?"])
                        parts.append(sentence(&rng, words: 2...6, terminator: terminator))
                    }
                    return .string(parts.joined(separator: " "))
                default:
                    return .string(sentence(&rng, words: 26...40, terminator: "."))
                }
            }
            if riskIsObject {
                edits.append(setEdit(risk + [.key("advice")], "invalidAdvice", makeAdvice))
            } else {
                edits.append(setEdit(risk, "riskWithInvalidAdvice") { rng in
                    .object([JSONMember(key: "level", value: .string("high")),
                             JSONMember(key: "category", value: .string("other")),
                             JSONMember(key: "advice", value: makeAdvice(&rng))])
                })
            }

        case .messageWithoutRisk:
            edits.append(Edit { root, _ in
                root["kind"] = .string("message")
                root["risk"] = .null
                return "kind=\"message\", risk=null"
            })

        case .invalidAction:
            if actionPresent {
                edits.append(setEdit(action + [.key("start")], "invalidStart") { .string($0.pick(invalidStarts)) })
                edits.append(itemEdit(action + [.key("times")], "invalidTime") { .string($0.pick(invalidTimes)) })
            }
            edits.append(setEdit(action, "partialAction") { rng in partialAction(&rng) })

        case .invalidClarification:
            if clarificationIsObject {
                edits.append(setEdit(options, "emptyOptions") { _ in .array([]) })
                for i in 0..<optionCount {
                    edits.append(setEdit(options + [.index(i), .key("label")], "emptyLabel") { _ in .string("") })
                    edits.append(setEdit(options + [.index(i), .key("start")], "invalidStart") {
                        .string($0.pick(invalidStarts))
                    })
                }
            }
            edits.append(setEdit(clarification, "partialClarification") { rng in partialClarification(&rng) })

        case .emptyRequestId:
            edits.append(setEdit([.key("requestId")], "emptyRequestId") { _ in .string("") })
        }
        return edits
    }

    // MARK: Edit builders

    /// Sets (or deletes, when `make` returns nil) the value at `path`.
    static func setEdit(_ path: [PathStep], _ name: String,
                        _ make: @escaping (inout SeededRNG) -> JSONValue?) -> Edit {
        return Edit { root, rng in
            let value = make(&rng)
            root.setValue(value, at: path)
            return "\(name) \(describe(path)) = \(value.map { short($0.jsonText) } ?? "<deleted>")"
        }
    }

    /// Replaces a random item of the array at `path`, or sets the array to `[item]` when it is
    /// empty or not an array. Either way the array then contains the invalid item.
    static func itemEdit(_ path: [PathStep], _ name: String,
                         _ make: @escaping (inout SeededRNG) -> JSONValue) -> Edit {
        return Edit { root, rng in
            let value = make(&rng)
            if let items = root.value(at: path)?.arrayValue, !items.isEmpty {
                let i = rng.index(items.count)
                root.setValue(value, at: path + [.index(i)])
                return "\(name) \(describe(path + [.index(i)])) = \(short(value.jsonText))"
            }
            root.setValue(.array([value]), at: path)
            return "\(name) \(describe(path)) = [\(short(value.jsonText))]"
        }
    }

    static func enumEdit(_ path: [PathStep], pool: String) -> Edit {
        let values = enumNearMisses[pool] ?? [""]
        return setEdit(path, "unknownEnum") { .string($0.pick(values)) }
    }

    /// Adds a Markdown_Marker, Emoji_Character, URL_Text, or the whole word "safe" to a screened field.
    static func screenEdit(_ path: [PathStep], item: Bool) -> Edit {
        return Edit { root, rng in
            var target = path
            if item {
                if let items = root.value(at: path)?.arrayValue, !items.isEmpty {
                    target = path + [.index(rng.index(items.count))]
                } else {
                    root.setValue(.array([.string("Short note")]), at: path)
                    target = path + [.index(0)]
                }
            }
            let original = root.value(at: target)?.stringValue ?? "Short note"
            let updated: String
            switch rng.int(in: 0...4) {
            case 0: updated = original + " " + rng.pick(markdownTokens)
            case 1: updated = rng.pick(markdownPrefixes) + original
            case 2:
                let token = rng.pick(emojiTokens)
                updated = insertWord(token, into: original, &rng)
            case 3:
                let token = rng.pick(safeTokens)
                updated = insertWord(token, into: original, &rng)
            default:
                let token = rng.pick(urlTokens)
                updated = insertWord(token, into: original, &rng)
            }
            root.setValue(.string(updated), at: target)
            return "screen \(describe(target)) = \(short(JSONValue.string(updated).jsonText))"
        }
    }

    /// An action object with a non-null type that is missing at least one documented key (7.8),
    /// or `{}` (no type key).
    static func partialAction(_ rng: inout SeededRNG) -> JSONValue {
        if rng.chance(1, in: 6) { return .object([]) }
        let others: [JSONMember] = [
            JSONMember(key: "title", value: .string("Take a pill")),
            JSONMember(key: "start", value: .null),
            JSONMember(key: "recurrence", value: .null),
            JSONMember(key: "times", value: .null),
            JSONMember(key: "days", value: .null)
        ]
        let shuffled = rng.shuffle(others)
        let keptCount = rng.int(in: 0...4)
        let kept = Array(shuffled.prefix(keptCount))
        let type = JSONMember(key: "type", value: .string(rng.pick(["reminder", "event"])))
        return .object(rng.shuffle([type] + kept))
    }

    /// A clarification object that fails 7.9 or 7.10.
    static func partialClarification(_ rng: inout SeededRNG) -> JSONValue {
        let field = JSONMember(key: "field", value: .string("start"))
        let reason = JSONMember(key: "reason", value: .string("ambiguous-ampm"))
        let goodStart = JSONMember(key: "start", value: .string("2026-12-03T08:00:00-05:00"))
        let goodLabel = JSONMember(key: "label", value: .string("8:00 AM"))
        let goodOptions = JSONMember(key: "options", value: .array([.object([goodLabel, goodStart])]))
        switch rng.int(in: 0...5) {
        case 0: return .object([field, reason])                                            // no options
        case 1: return .object([field, reason, JSONMember(key: "options", value: .array([]))])
        case 2: return .object([field, reason, JSONMember(key: "options", value: .array([.object([goodLabel])]))])
        case 3: return .object([field, reason, JSONMember(key: "options", value: .array([.object([goodStart])]))])
        case 4: return .object([field, goodOptions])                                       // no reason
        default: return .object([reason, goodOptions])                                     // no field
        }
    }

    // MARK: Wrong-type values (never a valid null)

    static func nonString(_ rng: inout SeededRNG) -> JSONValue {
        switch rng.int(in: 0...4) {
        case 0: return .int(randomInt(&rng))
        case 1: return .double(randomDouble(&rng))
        case 2: return .bool(rng.bool())
        case 3: return .array(randomArrayItems(&rng, depth: 3))
        default: return randomObject(&rng, depth: 3)
        }
    }

    static func nonStringOrNull(_ rng: inout SeededRNG) -> JSONValue {
        return rng.chance(1, in: 6) ? .null : nonString(&rng)
    }

    static func nonArray(_ rng: inout SeededRNG) -> JSONValue {
        switch rng.int(in: 0...4) {
        case 0: return .int(randomInt(&rng))
        case 1: return .double(randomDouble(&rng))
        case 2: return .bool(rng.bool())
        case 3: return .string(randomString(&rng))
        default: return randomObject(&rng, depth: 3)
        }
    }

    static func nonObject(_ rng: inout SeededRNG) -> JSONValue {
        switch rng.int(in: 0...4) {
        case 0: return .int(randomInt(&rng))
        case 1: return .double(randomDouble(&rng))
        case 2: return .bool(rng.bool())
        case 3: return .string(randomString(&rng))
        default: return .array(randomArrayItems(&rng, depth: 3))
        }
    }

    static func nonObjectOrNull(_ rng: inout SeededRNG) -> JSONValue {
        return rng.chance(1, in: 5) ? .null : nonObject(&rng)
    }

    // MARK: Valid responses (Property 3)

    /// A response that satisfies every Requirement 6 and 7 rule, with the validated value it must produce.
    static func validResponse(_ rng: inout SeededRNG) -> ValidCase {
        let alnum = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-").map(String.init)
        var requestId = "req_"
        for _ in 0..<rng.int(in: 1...24) { requestId += rng.pick(alnum) }
        let source: Source = rng.bool() ? .live : .fixture
        let kind = rng.pick(kinds)
        let title = text(&rng, characters: 1...60)

        var keyPoints: [String] = []
        for _ in 0..<rng.int(in: 0...3) {
            keyPoints.append(rng.chance(1, in: 20) ? "" : sentence(&rng, words: 1...11, terminator: ""))
        }
        var sentences: [String] = []
        for _ in 0..<rng.int(in: 1...3) {
            let terminator = rng.pick([".", "?", "!", ""])
            sentences.append(sentence(&rng, words: 1...25, terminator: terminator))
        }

        var riskJSON = JSONValue.null
        var risk: Risk?
        if kind == .message || rng.bool() {
            let level = rng.pick(riskLevels)
            let category = rng.pick(riskCategories)
            var parts: [String] = []
            for _ in 0..<rng.int(in: 1...2) {
                parts.append(sentence(&rng, words: 1...25, terminator: "."))
            }
            let advice = parts.joined(separator: " ")
            risk = Risk(level: level, category: category, advice: advice)
            riskJSON = .object(rng.shuffle([
                JSONMember(key: "level", value: .string(level.rawValue)),
                JSONMember(key: "category", value: .string(category.rawValue)),
                JSONMember(key: "advice", value: .string(advice))
            ]))
        }

        var actionJSON = JSONValue.null
        var action: ActionItem?
        switch rng.int(in: 0...3) {
        case 0:
            break
        case 1:
            // type null: absent, whatever else the object holds (7.1).
            var members = [JSONMember(key: "type", value: .null)]
            for key in actionKeys.dropFirst() where rng.bool() {
                members.append(JSONMember(key: key, value: randomJSON(&rng, depth: 3)))
            }
            actionJSON = .object(rng.shuffle(members))
        default:
            let type: ActionType = rng.bool() ? .reminder : .event
            let actionTitle = text(&rng, characters: 1...60)
            let start: String? = rng.bool() ? isoDateTime(&rng) : nil
            let recurrence: Recurrence? = rng.bool() ? rng.pick(recurrences) : nil
            var times: [String]?
            if rng.bool() {
                var values: [String] = []
                for _ in 0..<rng.int(in: 0...3) {
                    let hour = rng.int(in: 0...23)
                    let minute = rng.int(in: 0...59)
                    values.append(String(format: "%02ld:%02ld", hour, minute))
                }
                times = values
            }
            var days: [Weekday]?
            if rng.bool() {
                var values: [Weekday] = []
                for _ in 0..<rng.int(in: 0...3) { values.append(rng.pick(weekdays)) }
                days = values
            }
            action = ActionItem(type: type, title: actionTitle, start: start,
                                recurrence: recurrence, times: times, days: days)
            actionJSON = .object(rng.shuffle([
                JSONMember(key: "type", value: .string(type.rawValue)),
                JSONMember(key: "title", value: .string(actionTitle)),
                JSONMember(key: "start", value: start.map { .string($0) } ?? .null),
                JSONMember(key: "recurrence", value: recurrence.map { .string($0.rawValue) } ?? .null),
                JSONMember(key: "times", value: times.map { .array($0.map { .string($0) }) } ?? .null),
                JSONMember(key: "days", value: days.map { .array($0.map { .string($0.rawValue) }) } ?? .null)
            ]))
        }

        var clarificationJSON = JSONValue.null
        var clarification: NeedsClarification?
        if rng.chance(1, in: 3) {
            var optionValues: [ClarificationOption] = []
            for _ in 0..<rng.int(in: 1...3) {
                let label = sentence(&rng, words: 1...4, terminator: "")
                let start = isoDateTime(&rng)
                optionValues.append(ClarificationOption(label: label, start: start))
            }
            clarification = NeedsClarification(options: optionValues)
            clarificationJSON = .object(rng.shuffle([
                JSONMember(key: "field", value: .string("start")),
                JSONMember(key: "reason", value: .string("ambiguous-ampm")),
                JSONMember(key: "options", value: .array(optionValues.map { option in
                    .object([JSONMember(key: "label", value: .string(option.label)),
                             JSONMember(key: "start", value: .string(option.start))])
                }))
            ]))
        }

        var root = JSONValue.object([
            JSONMember(key: "requestId", value: .string(requestId)),
            JSONMember(key: "source", value: .string(source.rawValue)),
            JSONMember(key: "kind", value: .string(kind.rawValue)),
            JSONMember(key: "title", value: .string(title)),
            JSONMember(key: "keyPoints", value: .array(keyPoints.map { .string($0) })),
            JSONMember(key: "sentences", value: .array(sentences.map { .string($0) })),
            JSONMember(key: "action", value: actionJSON),
            JSONMember(key: "needsClarification", value: clarificationJSON),
            JSONMember(key: "risk", value: riskJSON)
        ])
        let noise = addNoise(&root, &rng)

        let expected = ExplainResponse(requestId: requestId, source: source, kind: kind, title: title,
                                       keyPoints: keyPoints, sentences: sentences, action: action,
                                       needsClarification: clarification, risk: risk)
        let label = "kind=\(kind.rawValue) risk=\(risk == nil ? "null" : "object") "
            + "action=\(action == nil ? "absent" : "present") clarification=\(clarification == nil ? "null" : "object")"
            + (noise.isEmpty ? "" : " (+\(noise))")
        return ValidCase(label: label, bytes: root.serialized(), expected: expected)
    }

    /// A valid ISO 8601 internet date-time with `Z` or a `±HH:MM` offset, sometimes with fractional seconds.
    static func isoDateTime(_ rng: inout SeededRNG) -> String {
        let year = rng.int(in: 2000...2099)
        let month = rng.int(in: 1...12)
        let day = rng.int(in: 1...28)
        let hour = rng.int(in: 0...23)
        let minute = rng.int(in: 0...59)
        let second = rng.int(in: 0...59)
        var s = String(format: "%04ld-%02ld-%02ldT%02ld:%02ld:%02ld", year, month, day, hour, minute, second)
        if rng.chance(1, in: 4) {
            let millis = rng.int(in: 0...999)
            s += String(format: ".%03ld", millis)
        }
        s += rng.pick(["Z", "+00:00", "-05:00", "+05:30", "-08:00", "+09:00", "+12:00", "-03:30"])
        return s
    }

    // MARK: Text helpers

    /// A word count drawn from `wordRange`, that many vocabulary words joined by single spaces,
    /// then `terminator`. Ranges are passed in (not counts) so call sites never overlap `rng` accesses.
    static func sentence(_ rng: inout SeededRNG, words wordRange: ClosedRange<Int>, terminator: String) -> String {
        let count = rng.int(in: wordRange)
        var parts: [String] = []
        for _ in 0..<count { parts.append(rng.pick(words)) }
        return parts.joined(separator: " ") + terminator
    }

    /// Vocabulary text cut to exactly n Characters, with n drawn from `characterRange`.
    static func text(_ rng: inout SeededRNG, characters characterRange: ClosedRange<Int>) -> String {
        let characters = rng.int(in: characterRange)
        var s = rng.pick(words)
        while s.count < characters { s += " " + rng.pick(words) }
        return String(s.prefix(characters))
    }

    /// Inserts `token` as a separate whitespace-delimited word at a random position.
    static func insertWord(_ token: String, into text: String, _ rng: inout SeededRNG) -> String {
        var tokens = text.split(separator: " ").map(String.init)
        tokens.insert(token, at: rng.int(in: 0...tokens.count))
        return tokens.joined(separator: " ")
    }

    // MARK: Expectations and descriptions

    static func hasAllDocumentedKeys(_ value: JSONValue) -> Bool {
        guard value.isObject else { return false }
        return documentedKeys.allSatisfy { value[$0] != nil }
    }

    /// The Unknown_Result `requestId` source for a generated tree: the top-level `requestId` when it
    /// is a non-empty string, else nil (the validator then uses its injected `newId()`).
    static func rawRequestId(of value: JSONValue) -> String? {
        guard let s = value["requestId"]?.stringValue, !s.isEmpty else { return nil }
        return s
    }

    /// The same expectation for raw bytes: parse them as a JSON object and read a non-empty string `requestId`.
    static func rawRequestId(parsing bytes: Data) -> String? {
        guard let parsed = try? JSONSerialization.jsonObject(with: bytes, options: []),
              let object = parsed as? [String: Any],
              let value = object["requestId"], !(value is NSNumber),
              let s = value as? String, !s.isEmpty else { return nil }
        return s
    }

    static func describe(_ path: [PathStep]) -> String {
        var out = ""
        for step in path {
            switch step {
            case .key(let key): out += out.isEmpty ? key : "." + key
            case .index(let i): out += "[\(i)]"
            }
        }
        return out
    }

    static func short(_ s: String, limit: Int = 80) -> String {
        return s.count <= limit ? s : String(s.prefix(limit)) + "…"
    }

    /// UTF-8 text (escaped, truncated) when the bytes decode, else hex of the first 160 bytes.
    static func preview(_ bytes: Data, limit: Int = 1200) -> String {
        if let text = String(data: bytes, encoding: .utf8) {
            let escaped = String(text.debugDescription.dropFirst().dropLast())
            return escaped.count <= limit ? escaped : String(escaped.prefix(limit)) + "…"
        }
        let hex = bytes.prefix(160).map { String(format: "%02x", $0) }.joined()
        return "hex " + hex + (bytes.count > 160 ? "…" : "")
    }
}
