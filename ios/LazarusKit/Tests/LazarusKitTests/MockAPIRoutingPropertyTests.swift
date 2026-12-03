import Foundation
import XCTest
@testable import LazarusKit

// Feature: voice-assistant, Property 9: Mock_API routes ask and write requests by keyword
//
// For any ask text with "remind" (any casing) and a standalone digit 8 (not next to another digit),
// MockAPI.askOutcome returns the voice-reminder Ask_Fixture, titled "Take my pills" when the text
// contains "pill" and "Daily reminder" otherwise. Any other text gets the generic Ask_Fixture. For a
// rewrite or tone write request, text containing "extension" gets the blunt-email Write_Fixture; every
// other request gets the generic Write_Fixture. Every fixture has source "fixture" and validates (.ok).
//
// Validates: Requirements 17.4, 17.6, 17.7, 17.8, 17.11
final class MockAPIRoutingPropertyTests: XCTestCase {
    static let propertyName = "Feature: voice-assistant, Property 9: Mock_API routes ask and write requests by keyword"

    private static let fillers = [
        "", " ", "Please ", "at ", "every day", "the doctor", "call mom", "🙂", "💊", "🔔 ", "x", "-", ",",
        "1", "0", "5", "18", "80", "88", "108", "81", "8x", "x8", "8am", "8 pm", "at 8", "at 18", "at 80",
        "8:00", "2 8 3", "Hello", "tomorrow", "ASCII !?#", "\n", "12345", "remin", "pil", "exten", "ex tension"
    ]
    private static let eights = ["8", "8am", " 8 ", "at 8", "(8)", "8:30", "x8y", "at 8pm", "8."]
    private static let nearMisses = ["18", "80", "88", "108", "8 8" /* standalone, kept for contrast */, "x18", "80s", "818"]
    private static let zoneIDs = ["UTC", "America/New_York", "Asia/Kolkata", "Pacific/Auckland", "Asia/Shanghai"]

    private func randomCase(_ word: String, _ rng: inout SeededRNG) -> String {
        return String(word.map { ch -> Character in
            rng.bool() ? Character(String(ch).uppercased()) : Character(String(ch).lowercased())
        })
    }

    private func filler(_ rng: inout SeededRNG) -> String {
        var parts: [String] = []
        for _ in 0..<rng.int(in: 0...4) { parts.append(rng.pick(MockAPIRoutingPropertyTests.fillers)) }
        return parts.joined()
    }

    /// Shuffles pieces together, separated by random single spaces or nothing.
    private func compose(_ pieces: [String], _ rng: inout SeededRNG) -> String {
        var text = ""
        for piece in rng.shuffle(pieces) {
            text += filler(&rng) + (rng.bool() ? " " : "") + piece + (rng.bool() ? " " : "")
        }
        return text + filler(&rng)
    }

    private static let standaloneEight = try! NSRegularExpression(pattern: "(?<![0-9])8(?![0-9])")

    private func hasStandaloneEight(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return standaloneEightMatch(text, range)
    }
    private func standaloneEightMatch(_ text: String, _ range: NSRange) -> Bool {
        return MockAPIRoutingPropertyTests.standaloneEight.firstMatch(in: text, options: [], range: range) != nil
    }
    private func has(_ text: String, _ word: String) -> Bool {
        return text.range(of: word, options: .caseInsensitive) != nil
    }

    private func generateAskText(_ rng: inout SeededRNG) -> String {
        var pieces: [String] = []
        let style = rng.index(6)
        if style != 0 { pieces.append(randomCase("remind", &rng) + (rng.bool() ? "" : "er")) }
        switch rng.index(4) {
        case 0: pieces.append(rng.pick(MockAPIRoutingPropertyTests.eights))
        case 1: pieces.append(rng.pick(MockAPIRoutingPropertyTests.nearMisses))
        default: break
        }
        if rng.chance(1, in: 2) { pieces.append(randomCase("pill", &rng) + (rng.bool() ? "s" : "")) }
        return compose(pieces, &rng)
    }

    func testAskRoutingByKeyword() {
        let mock = MockAPI()
        let validator = AskValidator()
        let scenarios: [FixtureScenario] = [.uspsScam, .amoxicillin, .foreignMenu]
        var sawPills = false, sawDaily = false, sawGeneric = false, sawNearMissGeneric = false
        runProperty(name: MockAPIRoutingPropertyTests.propertyName + " (ask)", cases: 1500) { c in
            let text = self.generateAskText(&c.rng)
            let scenario = c.rng.pick(scenarios)
            let zone = TimeZone(identifier: c.rng.pick(MockAPIRoutingPropertyTests.zoneIDs)) ?? .current
            let now = Date(timeIntervalSince1970: TimeInterval(c.rng.int(in: 1_600_000_000...1_900_000_000)))
            c.record(input: "scenario \(scenario), text \(String(reflecting: text))")

            let remind = self.has(text, "remind")
            let eight = self.hasStandaloneEight(text)
            let pill = self.has(text, "pill")
            guard case .success(let bytes) = mock.askOutcome(for: scenario, text: text, now: now, timeZone: zone) else {
                c.fail("expected .success bytes")
                return
            }
            guard case .ok(let response) = validator.validate(bytes: bytes, source: .live) else {
                c.fail("fixture did not validate as .ok")
                return
            }
            c.expect(response.source == .fixture, "source is \(response.source)")
            if remind && eight {
                c.expect(response.requestId == AskFixtures.reminderRequestId, "requestId \(response.requestId)")
                let expectedTitle = pill ? "Take my pills" : "Daily reminder"
                c.expect(response.action?.title == expectedTitle,
                         "title \(String(describing: response.action?.title)), expected \(expectedTitle)")
                c.expect(response.needsClarification != nil, "reminder fixture should ask for clarification")
                if pill { sawPills = true } else { sawDaily = true }
            } else {
                c.expect(response.requestId == AskFixtures.genericRequestId, "requestId \(response.requestId)")
                c.expect(response.action == nil, "generic fixture has no action")
                c.expect(response.needsClarification == nil, "generic fixture has no clarification")
                sawGeneric = true
                if remind && !eight { sawNearMissGeneric = true }
            }
        }
        XCTAssertTrue(sawPills && sawDaily && sawGeneric && sawNearMissGeneric,
                      "generator coverage: pills \(sawPills), daily \(sawDaily), generic \(sawGeneric), nearMiss \(sawNearMissGeneric)")
    }

    func testWriteRoutingByKeyword() {
        let mock = MockAPI()
        let validator = WriteValidator()
        let scenarios: [FixtureScenario] = [.uspsScam, .amoxicillin, .foreignMenu]
        var sawBlunt = false, sawGenericRewrite = false, sawGenericOtherOp = false
        runProperty(name: MockAPIRoutingPropertyTests.propertyName + " (write)", cases: 1500) { c in
            var pieces: [String] = []
            if c.rng.chance(1, in: 2) { pieces.append(self.randomCase("extension", &c.rng)) }
            if c.rng.chance(1, in: 4) { pieces.append(self.randomCase("remind", &c.rng) + " 8") }
            pieces.append(self.filler(&c.rng))
            let text = "A" + self.compose(pieces, &c.rng)   // non-blank so trimming keeps it non-empty
            let op = c.rng.pick(WriteOperation.allCases)
            let request = WriteRequest.make(op: op, tone: c.rng.pick(Tone.allCases),
                                            target: c.rng.pick(TargetLanguage.allCases), text: text)
            let scenario = c.rng.pick(scenarios)
            c.record(input: "scenario \(scenario), op \(op.rawValue), text \(String(reflecting: text))")

            guard case .success(let bytes) = mock.writeOutcome(for: scenario, request: request) else {
                c.fail("expected .success bytes")
                return
            }
            guard case .ok(let response) = validator.validate(bytes: bytes, source: .live) else {
                c.fail("fixture did not validate as .ok")
                return
            }
            c.expect(response.source == .fixture, "source is \(response.source)")
            let isRewriteOrTone = op == .rewrite || op == .tone
            if isRewriteOrTone && self.has(text, "extension") {
                c.expect(response.requestId == "req_ex4", "requestId \(response.requestId)")
                c.expect(response.result == WriteFixtures.bluntEmailResult, "blunt-email result expected")
                sawBlunt = true
            } else {
                c.expect(response.requestId == "req_fixture_write_generic", "requestId \(response.requestId)")
                c.expect(response.result == Copy.writeFixtureGenericResult, "generic result expected")
                if isRewriteOrTone { sawGenericRewrite = true } else if self.has(text, "extension") { sawGenericOtherOp = true }
            }
        }
        XCTAssertTrue(sawBlunt && sawGenericRewrite && sawGenericOtherOp,
                      "generator coverage: blunt \(sawBlunt), generic \(sawGenericRewrite), otherOp \(sawGenericOtherOp)")
    }
}
