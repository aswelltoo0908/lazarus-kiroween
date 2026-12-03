import Foundation
@testable import LazarusKit

// Input generators for the voice-assistant Property_Test_Suite (Requirement 19.3; design Properties 1 to 5).
//
// Two validators, one generator family each:
//   - `AskValidator.validate(bytes:source:)` for `/v1/ask`  (Requirement 7), and
//   - `WriteValidator.validate(bytes:source:)` for `/v1/write` (Requirement 11).
//
// Every generated case carries its bytes and an expectation:
//   - `.valid(response)`: the input satisfies every rule; the validator must return exactly `response`
//     (Properties 3 and 5, second half).
//   - `.malformed`: the input is guaranteed to fail a rule; the validator must return the Unknown result
//     (Properties 2 and 5, first half). Ask carries the raw `requestId` the Unknown result must keep.
//   - `.unclassified`: random input that may or may not be valid; use it for totality only
//     (Properties 1 and 4).
// Mutations are built so they cannot leave a response valid: each one breaks a specific rule, and
// `.malformed` is only produced for inputs where that rule is known to fail. Nulls that the contract
// allows (`action`, `needsClarification`, `action.type`, `action.start`/`recurrence`/`times`/`days`) are
// never used as mutations.
//
// Everything builds on `SeededRNG` and the `JSONValue` model from Generators.swift, so bytes depend only
// on the seed. Example, for case `c` of `runProperty`:
//     let g = AskWriteGenerators.askMalformed(&c.rng)       // or askValid / askAny
//     c.record(input: g)
//     let result = AskValidator().validate(bytes: g.bytes, source: .live)

// MARK: - Cases and expectations

enum AskWriteFamily: String {
    case randomBytes, randomJSON, mutated, valid
}

enum AskExpectation: Equatable {
    /// Every Requirement 7 rule holds. `AskResponse` is what the validator must return, field for field.
    case valid(AskResponse)
    /// Guaranteed to fail a rule. `rawRequestId` is the non-empty string `requestId` in the input, or nil
    /// when the Ask_Unknown_Result must carry the validator's generated id.
    case malformed(rawRequestId: String?)
    /// Random input that may be valid or not.
    case unclassified
}

struct AskCase: CustomStringConvertible {
    let family: AskWriteFamily
    let label: String
    let bytes: Data
    let expectation: AskExpectation

    var expectedValid: AskResponse? {
        if case .valid(let response) = expectation { return response }
        return nil
    }

    var isMalformed: Bool {
        if case .malformed = expectation { return true }
        return false
    }

    var expectedRawRequestId: String? {
        if case .malformed(let id) = expectation { return id }
        return nil
    }

    var description: String {
        let kind: String
        switch expectation {
        case .valid: kind = "valid"
        case .malformed(let id): kind = "malformed(rawRequestId: \(id.map { "\"\($0)\"" } ?? "nil"))"
        case .unclassified: kind = "unclassified"
        }
        return "[ask \(family.rawValue)] \(label); \(kind); bytes(\(bytes.count)): \(Generators.preview(bytes))"
    }
}

enum WriteExpectation: Equatable {
    /// Every Requirement 11 rule holds. The validator must return exactly this response, `result`
    /// byte-for-byte.
    case valid(WriteResponse)
    /// Guaranteed to fail a rule: the validator must return `.unknown`.
    case malformed
    /// Random input that may be valid or not.
    case unclassified
}

struct WriteCase: CustomStringConvertible {
    let family: AskWriteFamily
    let label: String
    let bytes: Data
    let expectation: WriteExpectation

    var expectedValid: WriteResponse? {
        if case .valid(let response) = expectation { return response }
        return nil
    }

    var isMalformed: Bool {
        if case .malformed = expectation { return true }
        return false
    }

    var description: String {
        let kind: String
        switch expectation {
        case .valid: kind = "valid"
        case .malformed: kind = "malformed"
        case .unclassified: kind = "unclassified"
        }
        return "[write \(family.rawValue)] \(label); \(kind); bytes(\(bytes.count)): \(Generators.preview(bytes))"
    }
}

/// A valid Ask_Response as a JSON tree plus the response the validator must return for it.
struct AskTree {
    let root: JSONValue
    let expected: AskResponse
    let label: String
}

/// A valid Write_Response as a JSON tree plus the response the validator must return for it.
struct WriteTree {
    let root: JSONValue
    let expected: WriteResponse
    let label: String
}

/// Shape of a valid ask response.
enum AskStyle: String, CaseIterable {
    case plain                    // action null, needsClarification null
    case actionOnly               // action present, needsClarification null
    case actionWithClarification  // action present and a clarification with 1 to 3 options
    case reminder                 // the §12 voice-reminder shape: daily, start null, 8:00 AM / 8:00 PM options
    case typeNullAction           // action object with `type: null` means absent, so action is nil
}

/// One entry per way to break a Requirement 7 rule. `allCases` lets a smoke test hit each kind.
enum AskMutation: String, CaseIterable {
    case dropTopLevelKey
    case wrongTopLevelType
    case emptyRequestId
    case badSource
    case wrongSentenceItemType
    case emptySentence
    case zeroSentences
    case tooManySentences          // 4 to 6 clean sentences
    case longSentence              // Word_Count 26 to 40
    case screenedSentence          // URL_Text, emoji, whole word "safe", or a Markdown_Marker
    case invalidAction
    case invalidClarification
    case clarificationWithoutAction
    case nonObjectRoot
    case brokenJSON
}

/// One entry per way to break a Requirement 11 rule.
enum WriteMutation: String, CaseIterable {
    case dropKey
    case wrongTypeRequestId
    case wrongTypeSource
    case wrongTypeResult
    case emptyRequestId
    case badSource
    case emptyResult
    case whitespaceResult
    case tooLongResult             // 6,001 or more UTF-16 code units
    case nonObjectRoot
    case brokenJSON
}

// MARK: - Generators

enum AskWriteGenerators {

    // MARK: Pools

    static let askKeys = ["requestId", "source", "sentences", "action", "needsClarification"]
    static let writeKeys = ["requestId", "source", "result"]
    static let actionObjectKeys = ["type", "title", "start", "recurrence", "times", "days"]
    static let clarificationObjectKeys = ["field", "reason", "options"]
    static let noiseKeys = ["extra", "debug", "traceId", "version", "note"]

    /// Plain words: no whitespace, `/`, Markdown characters, emoji, or the whole word "safe".
    /// "unsafe" and "safety" are included on purpose: only the whole word "safe" is screened.
    static let cleanWords: [String] = [
        "please", "call", "your", "bank", "using", "the", "number", "on", "back", "of", "card", "set",
        "a", "reminder", "for", "tomorrow", "7726", "ReportFraud.ftc.gov", "unsafe", "safety", "Maya's",
        "it's", "take", "pill", "with", "water", "at", "8", "o'clock", "Sure", "you", "can", "ask",
        "your", "doctor", "about", "this", "message", "and", "forward", "it", "to", "ok", "yes,", "no."
    ]

    static let titleSamples: [String] = [
        "Take pills", "Call Maya", "Pay the electric bill", "Doctor appointment", "Water the plants",
        "Café ☕ visit", "Take medicine 💊", "药 time", "Meeting"
    ]

    static let optionLabels = ["8:00 AM", "8:00 PM", "Morning", "Evening", "Option 1", "Option 2", "Option 3"]

    static let screenedSentences: [String] = [
        "Visit https://example.com for details.", "Go to HTTP://example.com now.", "Say yes/no to continue.",
        "Open www.example.com/help today.", "Call 7726 😀", "I love you ❤️", "That is safe.",
        "It is SAFE to continue.", "Is this safe? Yes, safe!", "**Important** call now.", "Use `code` here.",
        "A __bold__ move.", "See [this](page).", "# Heading", "- first item", "* first item", "> quoted",
        "| a | b |", "Line one.\n- second line"
    ]

    /// Inserted as a separate word into a clean sentence; each one alone fails the screening rules.
    static let screenedTokens = ["https://a.bc", "http://x", "a/b", "**", "__", "`", "](", "😀", "🎉", "safe", "Safe.", "SAFE!"]

    // MARK: Ask: top-level entry points

    /// Any ask input (Property 1): random bytes, random JSON, mutated responses, and valid responses.
    static func askAny(_ rng: inout SeededRNG) -> AskCase {
        switch rng.int(in: 0...9) {
        case 0...1: return askRandomBytes(&rng, guaranteedMalformed: false)
        case 2...4: return askRandomJSON(&rng, guaranteedMalformed: false)
        case 5...7: return askMutated(&rng)
        default: return askValid(&rng)
        }
    }

    /// A guaranteed-malformed ask input (Property 2).
    static func askMalformed(_ rng: inout SeededRNG) -> AskCase {
        switch rng.int(in: 0...9) {
        case 0...1: return askRandomBytes(&rng, guaranteedMalformed: true)
        case 2...4: return askRandomJSON(&rng, guaranteedMalformed: true)
        default: return askMutated(&rng)
        }
    }

    /// A valid ask response with the response the validator must return (Property 3).
    static func askValid(_ rng: inout SeededRNG, style: AskStyle? = nil) -> AskCase {
        let tree = askValidTree(&rng, style: style)
        return AskCase(family: .valid, label: tree.label, bytes: tree.root.serialized(),
                       expectation: .valid(tree.expected))
    }

    /// The voice-reminder shape: a reminder action with a clarification (Requirement 7 and §12).
    static func askReminderStyle(_ rng: inout SeededRNG) -> AskCase {
        return askValid(&rng, style: .reminder)
    }

    // MARK: Ask: random bytes and random JSON

    static func askRandomBytes(_ rng: inout SeededRNG, guaranteedMalformed: Bool) -> AskCase {
        let sample = askValidTree(&rng, style: nil).root.serialized()
        let (label, bytes) = randomBytes(&rng, sample: sample, keys: askKeys, guaranteedMalformed: guaranteedMalformed)
        let expectation: AskExpectation
        if guaranteedMalformed || !(JSONValue.parse(bytes).map { hasAllKeys($0, askKeys) } ?? false) {
            expectation = .malformed(rawRequestId: Generators.rawRequestId(parsing: bytes))
        } else {
            expectation = .unclassified
        }
        return AskCase(family: .randomBytes, label: label, bytes: bytes, expectation: expectation)
    }

    static func askRandomJSON(_ rng: inout SeededRNG, guaranteedMalformed: Bool) -> AskCase {
        var (value, label) = randomJSONTree(&rng, keys: askKeys, base: askValidTree(&rng, style: nil).root)
        if guaranteedMalformed && hasAllKeys(value, askKeys) {
            let key = rng.pick(askKeys)
            value[key] = nil
            label += ", deleted \(key)"
        }
        let expectation: AskExpectation = hasAllKeys(value, askKeys)
            ? .unclassified
            : .malformed(rawRequestId: Generators.rawRequestId(of: value))
        return AskCase(family: .randomJSON, label: label, bytes: value.serialized(), expectation: expectation)
    }

    // MARK: Ask: mutated valid responses

    /// A valid ask response with one rule broken. Pass `kind` to force a mutation kind.
    static func askMutated(_ rng: inout SeededRNG, kind forced: AskMutation? = nil) -> AskCase {
        let base = askValidTree(&rng, style: nil)
        var root = base.root
        let kind = forced ?? rng.pick(AskMutation.allCases)
        let detail = applyAsk(kind, &root, &rng)
        addNoise(&root, &rng)
        var bytes = root.serialized()
        var rawId = Generators.rawRequestId(of: root)
        if kind == .brokenJSON {
            bytes = breakJSON(bytes, &rng)
            rawId = nil
        }
        return AskCase(family: .mutated, label: "\(base.label): \(kind.rawValue) \(detail)", bytes: bytes,
                       expectation: .malformed(rawRequestId: rawId))
    }

    /// Applies one mutation to a valid ask tree and describes it. The result fails a Requirement 7 rule.
    static func applyAsk(_ kind: AskMutation, _ root: inout JSONValue, _ rng: inout SeededRNG) -> String {
        switch kind {
        case .dropTopLevelKey:
            let key = rng.pick(askKeys)
            root[key] = nil
            return "dropped \(key)"

        case .wrongTopLevelType:
            let key = rng.pick(askKeys)
            let value: JSONValue
            switch key {
            case "requestId", "source": value = nonString(&rng)
            case "sentences": value = nonArray(&rng)
            default: value = nonObjectNonNull(&rng)      // action, needsClarification: null stays valid
            }
            root[key] = value
            return "\(key) = \(value.jsonText)"

        case .emptyRequestId:
            root["requestId"] = .string("")
            return "requestId \"\""

        case .badSource:
            let value = rng.pick(["Live", "FIXTURE", "", "demo", "mock", " live", "live ", "liv"])
            root["source"] = .string(value)
            return "source \"\(value)\""

        case .wrongSentenceItemType:
            let index = sentenceIndex(root, &rng)
            let value = nonString(&rng)
            root.setValue(value, at: [.key("sentences"), .index(index)])
            return "sentences[\(index)] = \(value.jsonText)"

        case .emptySentence:
            let index = sentenceIndex(root, &rng)
            root.setValue(.string(""), at: [.key("sentences"), .index(index)])
            return "sentences[\(index)] \"\""

        case .zeroSentences:
            root["sentences"] = .array([])
            return "sentences []"

        case .tooManySentences:
            let count = rng.int(in: 4...6)
            var items: [JSONValue] = []
            for _ in 0..<count { items.append(.string(cleanSentence(&rng, words: 1...25))) }
            root["sentences"] = .array(items)
            return "\(count) sentences"

        case .longSentence:
            let index = sentenceIndex(root, &rng)
            let words = rng.chance(1, in: 2) ? 26...26 : 27...40
            let text = cleanSentence(&rng, words: words)
            root.setValue(.string(text), at: [.key("sentences"), .index(index)])
            return "sentences[\(index)] with \(text.split(separator: " ").count) words"

        case .screenedSentence:
            let index = sentenceIndex(root, &rng)
            let text: String
            if rng.bool() {
                text = rng.pick(screenedSentences)
            } else {
                let token = rng.pick(screenedTokens)
                text = insert(token: token, into: cleanSentence(&rng, words: 1...20), &rng)
            }
            root.setValue(.string(text), at: [.key("sentences"), .index(index)])
            return "sentences[\(index)] \(Generators.short(text, limit: 40).debugDescription)"

        case .invalidAction:
            ensureAction(&root, &rng)
            return "action: " + breakAction(&root, &rng)

        case .invalidClarification:
            ensureAction(&root, &rng)
            ensureClarification(&root, &rng)
            return "needsClarification: " + breakClarification(&root, &rng)

        case .clarificationWithoutAction:
            ensureAction(&root, &rng)
            ensureClarification(&root, &rng)
            if rng.bool() {
                root["action"] = .null
                return "action null with a clarification"
            }
            root["action"] = obj([("type", .null), ("title", .string("Ignored"))])
            return "action with type null and a clarification"

        case .nonObjectRoot:
            let replacement = rng.pick([JSONValue.array([]), .array([root]), .string("hello"), .int(1), .bool(true), .null])
            root = replacement
            return "root \(Generators.short(replacement.jsonText, limit: 30))"

        case .brokenJSON:
            return "(bytes are broken after serialization)"
        }
    }

    // MARK: Ask: valid responses

    /// A valid ask response tree (every Requirement 7 rule holds) and the response it must parse to.
    static func askValidTree(_ rng: inout SeededRNG, style forced: AskStyle?) -> AskTree {
        let style: AskStyle
        if let forced = forced {
            style = forced
        } else {
            switch rng.int(in: 0...9) {
            case 0...2: style = .plain
            case 3...5: style = .actionOnly
            case 6: style = .actionWithClarification
            case 7...8: style = .reminder
            default: style = .typeNullAction
            }
        }

        let requestId = randomRequestId(&rng)
        let source: Source = rng.bool() ? .live : .fixture

        var sentences: [String] = []
        if style == .reminder && rng.chance(7, in: 10) {
            sentences = [AskFixtures.reminderQuestion]
        } else {
            let roll = rng.int(in: 0...9)
            let count = roll < 4 ? 1 : (roll < 7 ? 2 : 3)
            for _ in 0..<count { sentences.append(cleanSentence(&rng, words: validWordRange(&rng))) }
        }

        var actionJSON: JSONValue = .null
        var clarificationJSON: JSONValue = .null
        var action: ActionItem?
        var clarification: NeedsClarification?

        switch style {
        case .plain:
            break
        case .actionOnly:
            let built = validActionTree(&rng, reminderStyle: false)
            actionJSON = built.json
            action = built.item
        case .actionWithClarification:
            let built = validActionTree(&rng, reminderStyle: false)
            actionJSON = built.json
            action = built.item
            let clar = validClarificationTree(&rng, reminder: false)
            clarificationJSON = clar.json
            clarification = clar.value
        case .reminder:
            let built = validActionTree(&rng, reminderStyle: true)
            actionJSON = built.json
            action = built.item
            let clar = validClarificationTree(&rng, reminder: true)
            clarificationJSON = clar.json
            clarification = clar.value
        case .typeNullAction:
            var members: [JSONMember] = [JSONMember(key: "type", value: .null)]
            for key in actionObjectKeys.dropFirst() where rng.bool() {
                members.append(JSONMember(key: key, value: Generators.randomJSON(&rng, depth: 2)))
            }
            actionJSON = .object(members)      // `type: null` is "no action", whatever the other keys hold
        }

        var root = obj([
            ("requestId", .string(requestId)),
            ("source", .string(source.rawValue)),
            ("sentences", .array(sentences.map { JSONValue.string($0) })),
            ("action", actionJSON),
            ("needsClarification", clarificationJSON)
        ])
        addNoise(&root, &rng)
        let expected = AskResponse(requestId: requestId, source: source, sentences: sentences,
                                   action: action, needsClarification: clarification)
        return AskTree(root: root, expected: expected, label: "valid ask \(style.rawValue), \(sentences.count) sentence(s)")
    }

    /// 1 to 25 words, weighted toward the 1 and 25 word boundaries.
    static func validWordRange(_ rng: inout SeededRNG) -> ClosedRange<Int> {
        switch rng.int(in: 0...5) {
        case 0: return 25...25
        case 1: return 1...1
        default: return 1...25
        }
    }

    /// A valid `action` object (§5.1) and the ActionItem it parses to. `reminderStyle` is the §12 shape:
    /// a daily reminder with `start`, `times`, and `days` null.
    static func validActionTree(_ rng: inout SeededRNG, reminderStyle: Bool) -> (json: JSONValue, item: ActionItem) {
        let title = validTitle(&rng)
        if reminderStyle {
            let item = ActionItem(type: .reminder, title: title, start: nil, recurrence: .daily, times: nil, days: nil)
            let json = obj([("type", .string("reminder")), ("title", .string(title)), ("start", .null),
                            ("recurrence", .string("daily")), ("times", .null), ("days", .null)])
            return (json, item)
        }
        let type: ActionType = rng.bool() ? .reminder : .event

        var start: String?
        if rng.bool() { start = Generators.isoDateTime(&rng) }

        var recurrence: Recurrence?
        switch rng.int(in: 0...3) {
        case 0: recurrence = nil
        case 1: recurrence = .daily
        case 2: recurrence = .weekly
        default: recurrence = Recurrence.none
        }

        var times: [String]?
        switch rng.int(in: 0...3) {
        case 0: times = nil
        case 1: times = []
        default:
            var list: [String] = []
            for _ in 0..<rng.int(in: 1...3) {
                let hour = rng.int(in: 0...23)
                let minute = rng.int(in: 0...59)
                list.append(String(format: "%02ld:%02ld", hour, minute))
            }
            times = list
        }

        var days: [Weekday]?
        switch rng.int(in: 0...3) {
        case 0: days = nil
        case 1: days = []
        default:
            let all: [Weekday] = [.mon, .tue, .wed, .thu, .fri, .sat, .sun]
            var list: [Weekday] = []
            for _ in 0..<rng.int(in: 1...7) { list.append(rng.pick(all)) }
            days = list
        }

        let item = ActionItem(type: type, title: title, start: start, recurrence: recurrence, times: times, days: days)
        let json = obj([
            ("type", .string(type.rawValue)),
            ("title", .string(title)),
            ("start", start.map { JSONValue.string($0) } ?? .null),
            ("recurrence", recurrence.map { JSONValue.string($0.rawValue) } ?? .null),
            ("times", times.map { list in JSONValue.array(list.map { JSONValue.string($0) }) } ?? .null),
            ("days", days.map { list in JSONValue.array(list.map { JSONValue.string($0.rawValue) }) } ?? .null)
        ])
        return (json, item)
    }

    /// A valid `needsClarification` object (§5.2). `reminder` gives the 8:00 AM / 8:00 PM pair.
    static func validClarificationTree(_ rng: inout SeededRNG, reminder: Bool) -> (json: JSONValue, value: NeedsClarification) {
        var options: [ClarificationOption] = []
        if reminder {
            options = [ClarificationOption(label: "8:00 AM", start: Generators.isoDateTime(&rng)),
                       ClarificationOption(label: "8:00 PM", start: Generators.isoDateTime(&rng))]
        } else {
            for _ in 0..<rng.int(in: 1...3) {
                let label = rng.pick(optionLabels)
                options.append(ClarificationOption(label: label, start: Generators.isoDateTime(&rng)))
            }
        }
        let items = options.map { obj([("label", JSONValue.string($0.label)), ("start", JSONValue.string($0.start))]) }
        let json = obj([("field", .string("start")), ("reason", .string("ambiguous-ampm")), ("options", .array(items))])
        return (json, NeedsClarification(options: options))
    }

    /// 1 to 60 Characters, weighted toward both ends.
    static func validTitle(_ rng: inout SeededRNG) -> String {
        if rng.chance(1, in: 3) { return rng.pick(titleSamples) }
        let length: Int
        switch rng.int(in: 0...3) {
        case 0: length = 1
        case 1: length = 60
        default: length = rng.int(in: 1...60)
        }
        var text = rng.pick(cleanWords)
        while text.count < length { text += " " + rng.pick(cleanWords) }
        return String(text.prefix(length))
    }

    static func randomRequestId(_ rng: inout SeededRNG) -> String {
        if rng.chance(1, in: 8) { return rng.pick(["r", " ", "请求-ü", "req_fixture_ask_reminder"]) }
        var s = "req_"
        for _ in 0..<rng.int(in: 4...16) { s += rng.pick(["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "a", "b", "c", "d", "e", "f"]) }
        return s
    }

    // MARK: Ask: breaking pieces of a valid tree

    /// Makes `action` a valid, present action (type not null) so an action rule can be broken.
    static func ensureAction(_ root: inout JSONValue, _ rng: inout SeededRNG) {
        if let action = root["action"], action.isObject, let type = action["type"], type != .null { return }
        root["action"] = validActionTree(&rng, reminderStyle: false).json
    }

    static func ensureClarification(_ root: inout JSONValue, _ rng: inout SeededRNG) {
        if let clarification = root["needsClarification"], clarification.isObject { return }
        root["needsClarification"] = validClarificationTree(&rng, reminder: false).json
    }

    /// Breaks one Requirement 7 action rule on a present, valid action.
    static func breakAction(_ root: inout JSONValue, _ rng: inout SeededRNG) -> String {
        func set(_ key: String, _ value: JSONValue?) {
            root.setValue(value, at: [.key("action"), .key(key)])
        }
        switch rng.int(in: 0...8) {
        case 0:
            let key = rng.pick(actionObjectKeys)
            set(key, nil)
            return "dropped \(key)"
        case 1:
            let title = rng.pick([JSONValue.string(""), .string(String(repeating: "a", count: 61 + rng.int(in: 0...10))), .int(5), .bool(true)])
            set("title", title)
            return "title \(Generators.short(title.jsonText, limit: 30))"
        case 2:
            let type = rng.pick([JSONValue.string("alarm"), .string("Reminder"), .string(""), .int(1), .bool(true), .array([])])
            set("type", type)
            return "type \(type.jsonText)"
        case 3:
            let start = rng.pick([JSONValue.string("tomorrow"), .string(""), .string("2030-01-01"), .string("2030-01-01T08:00:00"),
                                  .string("08:00"), .string("2030-01-01T08:00:00+0900"), .int(5), .bool(true), .array([])])
            set("start", start)
            return "start \(start.jsonText)"
        case 4:
            let recurrence = rng.pick([JSONValue.string("monthly"), .string("Daily"), .string(""), .int(1), .bool(false), .array([])])
            set("recurrence", recurrence)
            return "recurrence \(recurrence.jsonText)"
        case 5:
            let times = rng.pick([JSONValue.string("08:00"), .int(800), .bool(true), .object([]),
                                  .array([.string("24:00")]), .array([.string("8:00")]), .array([.string("12:60")]),
                                  .array([.string("08:00:00")]), .array([.string("0800")]), .array([.int(800)]),
                                  .array([.null]), .array([.string("08:00"), .string("25:00")]),
                                  .array([.string("٠٨:٠٠")])])
            set("times", times)
            return "times \(times.jsonText)"
        case 6:
            let days = rng.pick([JSONValue.string("mon"), .int(1), .bool(true), .object([]),
                                 .array([.string("monday")]), .array([.string("Mon")]), .array([.int(1)]),
                                 .array([.null]), .array([.string("mon"), .string("xyz")]), .array([.string("")])])
            set("days", days)
            return "days \(days.jsonText)"
        case 7:
            root["action"] = obj([("type", .string("reminder")), ("title", .string("Only two keys"))])
            return "only type and title"
        default:
            root["action"] = nonObjectNonNull(&rng)
            return "not an object"
        }
    }

    /// Breaks one Requirement 7 clarification rule on a present, valid clarification.
    static func breakClarification(_ root: inout JSONValue, _ rng: inout SeededRNG) -> String {
        func set(_ path: [PathStep], _ value: JSONValue?) {
            root.setValue(value, at: [.key("needsClarification")] + path)
        }
        let optionCount = root["needsClarification"]?["options"]?.arrayValue?.count ?? 1
        let index = rng.int(in: 0...max(optionCount - 1, 0))
        switch rng.int(in: 0...5) {
        case 0:
            let field = rng.pick([JSONValue.string("end"), .string("Start"), .string(""), .int(1), .null])
            set([.key("field")], field)
            return "field \(field.jsonText)"
        case 1:
            let reason = rng.pick([JSONValue.string("ambiguous-date"), .string(""), .string("AMBIGUOUS-AMPM"), .int(1), .null])
            set([.key("reason")], reason)
            return "reason \(reason.jsonText)"
        case 2:
            let options = rng.pick([JSONValue.array([]), .string("x"), .null, .object([]), .int(2)])
            set([.key("options")], options)
            return "options \(options.jsonText)"
        case 3:
            let key = rng.pick(clarificationObjectKeys)
            set([.key(key)], nil)
            return "dropped \(key)"
        case 4:
            let path: [PathStep] = [.key("options"), .index(index)]
            switch rng.int(in: 0...6) {
            case 0:
                set(path + [.key("label")], nil)
                return "option \(index) without label"
            case 1:
                set(path + [.key("label")], .string(""))
                return "option \(index) label \"\""
            case 2:
                let label = nonString(&rng)
                set(path + [.key("label")], label)
                return "option \(index) label \(label.jsonText)"
            case 3:
                set(path + [.key("start")], nil)
                return "option \(index) without start"
            case 4:
                let start = rng.pick([JSONValue.string("2030-01-01T08:00:00"), .string("8 AM"), .string(""), .int(8)])
                set(path + [.key("start")], start)
                return "option \(index) start \(start.jsonText)"
            case 5:
                set(path, .string("8:00 AM"))
                return "option \(index) is a string"
            default:
                set(path, .null)
                return "option \(index) is null"
            }
        default:
            root["needsClarification"] = nonObjectNonNull(&rng)
            return "not an object"
        }
    }

    // MARK: Write: top-level entry points

    /// Any write input (Property 4).
    static func writeAny(_ rng: inout SeededRNG) -> WriteCase {
        switch rng.int(in: 0...9) {
        case 0...1: return writeRandomBytes(&rng, guaranteedMalformed: false)
        case 2...4: return writeRandomJSON(&rng, guaranteedMalformed: false)
        case 5...7: return writeMutated(&rng)
        default: return writeValid(&rng)
        }
    }

    /// A guaranteed-malformed write input (Property 5, first half).
    static func writeMalformed(_ rng: inout SeededRNG) -> WriteCase {
        switch rng.int(in: 0...9) {
        case 0...1: return writeRandomBytes(&rng, guaranteedMalformed: true)
        case 2...4: return writeRandomJSON(&rng, guaranteedMalformed: true)
        default: return writeMutated(&rng)
        }
    }

    /// A valid write response with the response the validator must return (Property 5, second half).
    static func writeValid(_ rng: inout SeededRNG) -> WriteCase {
        let tree = writeValidTree(&rng)
        return WriteCase(family: .valid, label: tree.label, bytes: tree.root.serialized(),
                         expectation: .valid(tree.expected))
    }

    static func writeRandomBytes(_ rng: inout SeededRNG, guaranteedMalformed: Bool) -> WriteCase {
        let sample = writeValidTree(&rng).root.serialized()
        let (label, bytes) = randomBytes(&rng, sample: sample, keys: writeKeys, guaranteedMalformed: guaranteedMalformed)
        let expectation: WriteExpectation
        if guaranteedMalformed || !(JSONValue.parse(bytes).map { hasAllKeys($0, writeKeys) } ?? false) {
            expectation = .malformed
        } else {
            expectation = .unclassified
        }
        return WriteCase(family: .randomBytes, label: label, bytes: bytes, expectation: expectation)
    }

    static func writeRandomJSON(_ rng: inout SeededRNG, guaranteedMalformed: Bool) -> WriteCase {
        var (value, label) = randomJSONTree(&rng, keys: writeKeys, base: writeValidTree(&rng).root)
        if guaranteedMalformed && hasAllKeys(value, writeKeys) {
            let key = rng.pick(writeKeys)
            value[key] = nil
            label += ", deleted \(key)"
        }
        let expectation: WriteExpectation = hasAllKeys(value, writeKeys) ? .unclassified : .malformed
        return WriteCase(family: .randomJSON, label: label, bytes: value.serialized(), expectation: expectation)
    }

    // MARK: Write: mutated valid responses

    static func writeMutated(_ rng: inout SeededRNG, kind forced: WriteMutation? = nil) -> WriteCase {
        let base = writeValidTree(&rng)
        var root = base.root
        let kind = forced ?? rng.pick(WriteMutation.allCases)
        let detail = applyWrite(kind, &root, &rng)
        addNoise(&root, &rng)
        var bytes = root.serialized()
        if kind == .brokenJSON { bytes = breakJSON(bytes, &rng) }
        return WriteCase(family: .mutated, label: "\(base.label): \(kind.rawValue) \(detail)", bytes: bytes,
                         expectation: .malformed)
    }

    /// Applies one mutation to a valid write tree and describes it. The result fails a Requirement 11 rule.
    static func applyWrite(_ kind: WriteMutation, _ root: inout JSONValue, _ rng: inout SeededRNG) -> String {
        switch kind {
        case .dropKey:
            let key = rng.pick(writeKeys)
            root[key] = nil
            return "dropped \(key)"

        case .wrongTypeRequestId:
            let value = nonString(&rng)
            root["requestId"] = value
            return "requestId = \(value.jsonText)"

        case .wrongTypeSource:
            let value = nonString(&rng)
            root["source"] = value
            return "source = \(value.jsonText)"

        case .wrongTypeResult:
            let value = rng.pick([JSONValue.null, .bool(true), .int(7), .double(1.5), .array([.string("text")]),
                                  .array([]), .object([]), .object([JSONMember(key: "text", value: .string("hello"))])])
            root["result"] = value
            return "result = \(Generators.short(value.jsonText, limit: 30))"

        case .emptyRequestId:
            root["requestId"] = .string("")
            return "requestId \"\""

        case .badSource:
            let value = rng.pick(["Live", "FIXTURE", "", "demo", "mock", " live", "live ", "liv"])
            root["source"] = .string(value)
            return "source \"\(value)\""

        case .emptyResult:
            root["result"] = .string("")
            return "result \"\""

        case .whitespaceResult:
            // Every entry is in CharacterSet.whitespacesAndNewlines, the set the validator trims.
            let unit = rng.pick([" ", "\n", "\t", "\r\n", "\n\n", " \n \t ", "\u{00A0}", "\u{2003}", "\u{3000}"])
            let text = String(repeating: unit, count: rng.int(in: 1...20))
            root["result"] = .string(text)
            return "result of \(text.utf16.count) whitespace units"

        case .tooLongResult:
            let units = rng.chance(1, in: 3) ? 6001 : 6001 + rng.int(in: 0...200)
            root["result"] = .string(resultText(&rng, utf16Units: units))
            return "result of \(units) UTF-16 units"

        case .nonObjectRoot:
            let replacement = rng.pick([JSONValue.array([]), .array([root]), .string("hello"), .int(1), .bool(true), .null])
            root = replacement
            return "root \(Generators.short(replacement.jsonText, limit: 30))"

        case .brokenJSON:
            return "(bytes are broken after serialization)"
        }
    }

    // MARK: Write: valid responses

    /// A valid write response tree and the response it must parse to. `result` is 1 to 6,000 UTF-16
    /// code units (weighted toward 1 and 6,000), may start or end with whitespace, and mixes words,
    /// URLs, Markdown characters, newlines, and emoji.
    static func writeValidTree(_ rng: inout SeededRNG) -> WriteTree {
        let requestId = randomRequestId(&rng)
        let source: Source = rng.bool() ? .live : .fixture

        let units: Int
        switch rng.int(in: 0...5) {
        case 0: units = rng.pick([1, 2, 3, 5999, 6000])
        case 1, 2: units = rng.int(in: 1...6000)
        default: units = rng.int(in: 1...200)
        }
        var core = units
        var prefix = ""
        var suffix = ""
        if rng.chance(1, in: 4) {
            prefix = rng.pick(["", " ", "\n", "\n\n", "  "])
            suffix = rng.pick(["", " ", "\n", "\n\n", "  "])
        }
        let wrapUnits = prefix.utf16.count + suffix.utf16.count
        if units - wrapUnits >= 1 {
            core = units - wrapUnits
        } else {
            prefix = ""
            suffix = ""
        }
        let result = prefix + resultText(&rng, utf16Units: core) + suffix

        let root = obj([
            ("requestId", .string(requestId)),
            ("source", .string(source.rawValue)),
            ("result", .string(result))
        ])
        var noisy = root
        addNoise(&noisy, &rng)
        return WriteTree(root: noisy,
                         expected: WriteResponse(requestId: requestId, source: source, result: result),
                         label: "valid write, \(result.utf16.count) UTF-16 units")
    }

    static let resultWords = ["Hello", "Dear", "Professor", "please", "the", "meeting", "tomorrow", "Thanks",
                              "regards", "Maya", "7726", "ReportFraud.ftc.gov", "unsafe", "safe"]

    static let resultPieces: [String] = [
        " ", " the ", "\n", "\n\n", "\r\n", "\t", " https://example.com/path?q=1&r=2 ", " http://example.org ",
        " www.example.com/a/b ", " **bold** ", " `code` ", "\n# Heading\n", "\n- item\n", "\n> quote\n",
        " [link](https://a.example) ", " __u__ ", " | a | b | ", " 😀 ", " 👍🏽 ", " 👨‍👩‍👧 ", " é ", " e\u{301} ",
        " 中文 ", " \"quoted\" ", " \\ ", " safe "
    ]

    /// Text of exactly `units` UTF-16 code units that starts with a letter, so it is never whitespace-only.
    /// A surrogate pair is never split; a short remainder is padded with "x".
    static func resultText(_ rng: inout SeededRNG, utf16Units units: Int) -> String {
        var text = rng.pick(resultWords)
        var count = text.utf16.count
        while count < units {
            let piece = rng.chance(1, in: 2) ? " " + rng.pick(resultWords) : rng.pick(resultPieces)
            text += piece
            count += piece.utf16.count
        }
        var scalars = String.UnicodeScalarView()
        var used = 0
        for scalar in text.unicodeScalars {
            let width = scalar.utf16.count
            if used + width > units { break }
            scalars.append(scalar)
            used += width
        }
        var result = String(scalars)
        if used < units { result += String(repeating: "x", count: units - used) }
        return result
    }

    // MARK: Shared: random bytes and random JSON

    /// Byte sequences: empty, uniform random, JSON-token soup, a strict prefix of a valid response, and
    /// (only when not `guaranteedMalformed`) the valid response with trailing garbage or as UTF-16.
    /// A guaranteed-malformed result never parses to an object that has all of `keys`.
    static func randomBytes(_ rng: inout SeededRNG, sample: Data, keys: [String],
                            guaranteedMalformed: Bool) -> (String, Data) {
        let modes = guaranteedMalformed ? 4 : 6
        let label: String
        var bytes: Data
        switch rng.int(in: 0...(modes - 1)) {
        case 0:
            label = "empty"
            bytes = Data()
        case 1:
            var raw = [UInt8]()
            for _ in 0..<rng.int(in: 1...256) { raw.append(rng.byte()) }
            label = "uniform bytes"
            bytes = Data(raw)
        case 2:
            var text = ""
            for _ in 0..<rng.int(in: 1...40) { text += rng.pick(Generators.byteSoupTokens) }
            label = "token soup"
            bytes = Data(text.utf8)
        case 3:
            let cut = rng.int(in: 0...max(sample.count - 1, 0))
            label = "valid prefix \(cut)/\(sample.count)"
            bytes = Data(sample.prefix(cut))
        case 4:
            label = "valid with trailing garbage"
            bytes = sample
            bytes.append(contentsOf: Array(rng.pick(["}", "x", ",", "]]", "{}"]).utf8))
        default:
            label = "valid as UTF-16"
            bytes = (String(data: sample, encoding: .utf8) ?? "").data(using: .utf16) ?? Data()
        }
        if guaranteedMalformed, let parsed = JSONValue.parse(bytes), hasAllKeys(parsed, keys) {
            return ("empty (replaced a complete-looking input)", Data())
        }
        return (label, bytes)
    }

    /// A random JSON tree: a top-level scalar, a top-level array, a random object, or a valid response
    /// whose values are each replaced by random JSON with probability 1/3.
    static func randomJSONTree(_ rng: inout SeededRNG, keys: [String], base: JSONValue) -> (JSONValue, String) {
        switch rng.int(in: 0...3) {
        case 0:
            return (Generators.randomJSON(&rng, depth: 4), "top-level value")
        case 1:
            return (.array(Generators.randomArrayItems(&rng, depth: 1)), "top-level array")
        case 2:
            return (randomObject(&rng, keys: keys), "random object")
        default:
            var value = base
            for key in keys where rng.chance(1, in: 3) {
                value[key] = Generators.randomJSON(&rng, depth: 1)
            }
            return (value, "response-shaped object")
        }
    }

    static func randomObject(_ rng: inout SeededRNG, keys: [String]) -> JSONValue {
        let pool = keys + actionObjectKeys + clarificationObjectKeys + noiseKeys
        var members: [JSONMember] = []
        for _ in 0..<rng.int(in: 0...6) {
            let key = rng.chance(3, in: 4) ? rng.pick(pool) : Generators.randomString(&rng)
            if members.contains(where: { $0.key == key }) { continue }
            members.append(JSONMember(key: key, value: Generators.randomJSON(&rng, depth: 1)))
        }
        return .object(members)
    }

    // MARK: Shared: helpers

    static func hasAllKeys(_ value: JSONValue, _ keys: [String]) -> Bool {
        return value.isObject && keys.allSatisfy { value[$0] != nil }
    }

    static func obj(_ pairs: [(String, JSONValue)]) -> JSONValue {
        return .object(pairs.map { JSONMember(key: $0.0, value: $0.1) })
    }

    /// Adds 0 to 2 undocumented top-level keys (ignored by both validators) and shuffles member order.
    static func addNoise(_ root: inout JSONValue, _ rng: inout SeededRNG) {
        guard case .object = root else { return }
        for _ in 0..<rng.int(in: 0...2) {
            let key = rng.pick(noiseKeys)
            if root[key] != nil { continue }
            root[key] = Generators.randomJSON(&rng, depth: 2)
        }
        if case .object(let members) = root, rng.bool() {
            root = .object(rng.shuffle(members))
        }
    }

    /// Bytes that are not valid JSON: the closing brace removed, a leading junk byte, or a strict prefix.
    static func breakJSON(_ bytes: Data, _ rng: inout SeededRNG) -> Data {
        switch rng.int(in: 0...2) {
        case 0: return Data(bytes.dropLast())
        case 1: return Data("x".utf8) + bytes
        default: return Data(bytes.prefix(rng.int(in: 0...max(bytes.count - 1, 0))))
        }
    }

    static func sentenceIndex(_ root: JSONValue, _ rng: inout SeededRNG) -> Int {
        let count = root["sentences"]?.arrayValue?.count ?? 1
        return rng.int(in: 0...max(count - 1, 0))
    }

    /// `words` clean words joined by single spaces, plus a terminator. Word_Count equals the word count.
    static func cleanSentence(_ rng: inout SeededRNG, words range: ClosedRange<Int>) -> String {
        let count = rng.int(in: range)
        var parts: [String] = []
        for _ in 0..<count { parts.append(rng.pick(cleanWords)) }
        let terminator = rng.pick([".", "!", "?", ""])
        return parts.joined(separator: " ") + terminator
    }

    /// Inserts `token` as a separate whitespace-delimited word at a random position.
    static func insert(token: String, into text: String, _ rng: inout SeededRNG) -> String {
        var tokens = text.split(separator: " ").map(String.init)
        tokens.insert(token, at: rng.int(in: 0...tokens.count))
        return tokens.joined(separator: " ")
    }

    static func nonString(_ rng: inout SeededRNG) -> JSONValue {
        switch rng.int(in: 0...5) {
        case 0: return .null
        case 1: return .bool(rng.bool())
        case 2: return .int(Generators.randomInt(&rng))
        case 3: return .double(Generators.randomDouble(&rng))
        case 4: return .array([.string("a")])
        default: return .object([JSONMember(key: "k", value: .string("v"))])
        }
    }

    /// Not an array: null, bool, number, string, or object.
    static func nonArray(_ rng: inout SeededRNG) -> JSONValue {
        switch rng.int(in: 0...5) {
        case 0: return .null
        case 1: return .bool(rng.bool())
        case 2: return .int(Generators.randomInt(&rng))
        case 3: return .double(Generators.randomDouble(&rng))
        case 4: return .string("A single sentence.")
        default: return .object([JSONMember(key: "k", value: .string("v"))])
        }
    }

    /// Not an object and not null (a null `action` or `needsClarification` is valid).
    static func nonObjectNonNull(_ rng: inout SeededRNG) -> JSONValue {
        switch rng.int(in: 0...5) {
        case 0: return .bool(rng.bool())
        case 1: return .int(Generators.randomInt(&rng))
        case 2: return .double(Generators.randomDouble(&rng))
        case 3: return .string("reminder")
        case 4: return .array([])
        default: return .array([.object([JSONMember(key: "type", value: .string("reminder"))])])
        }
    }
}
