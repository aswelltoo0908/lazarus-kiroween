import Foundation
import XCTest
@testable import LazarusKit

// Feature: voice-assistant, Property 7: History stays ordered and capped
//
// For any sequence of 0-12 successful exchanges recorded with `record(userText:assistantSentences:)`,
// after each record: at most 6 items, every `text` at most 1,000 UTF-16 code units, the last two
// items are the user item then the assistant item (each Clipped_Text with limit 1,000, the
// assistant sentences joined by single spaces), and the earlier items are the most recent previous
// items in original oldest-first order. A plain array reference model supplies the expected items.
//
// Validates: Requirements 6.4, 6.6
final class HistoryPropertyTests: XCTestCase {
    private static let propertyName = "Feature: voice-assistant, Property 7: History stays ordered and capped"

    private struct Exchange: CustomStringConvertible {
        let userText: String
        let sentences: [String]

        var description: String {
            let user = "user(\(userText.utf16.count) units)"
            let assistant = sentences.map { "\($0.utf16.count)" }.joined(separator: "+")
            return "\(user) / sentences(\(assistant) units)"
        }
    }

    private struct Scenario: CustomStringConvertible {
        let exchanges: [Exchange]
        var description: String {
            return "[" + exchanges.map { $0.description }.joined(separator: "; ") + "]"
        }
    }

    private static let asciiPool: [String] = Array(
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .,;:!?'\"-_/@#()").map { String($0) }
    private static let emojiPool: [String] = [
        "\u{1F600}", "\u{1F44D}\u{1F3FD}", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", "\u{1F1FA}\u{1F1F8}",
        "e\u{301}", "\u{4E2D}", "\u{1F4AC}"
    ]
    private static let whitespacePool: [String] = [" ", "  ", "\n", "\t", " \n "]

    private static func randomText(_ rng: inout SeededRNG) -> String {
        let length: Int
        switch rng.index(4) {
        case 0: length = rng.int(in: 0...5)
        case 1: length = rng.int(in: 6...80)
        case 2: length = rng.int(in: 400...900)
        default: length = rng.int(in: 1001...1600)   // over 1,000 UTF-16 units once emoji count 2+
        }
        let emojiHeavy = rng.chance(1, in: 3)
        var text = ""
        for _ in 0..<length {
            if emojiHeavy && rng.chance(1, in: 2) {
                text += rng.pick(emojiPool)
            } else if rng.chance(1, in: 40) {
                text += rng.pick(emojiPool)
            } else {
                text += rng.pick(asciiPool)
            }
        }
        if rng.chance(1, in: 5) { text = rng.pick(whitespacePool) + text }
        if rng.chance(1, in: 5) { text += rng.pick(whitespacePool) }
        return text
    }

    private static func randomScenario(_ rng: inout SeededRNG) -> Scenario {
        let count = rng.int(in: 0...12)
        var exchanges: [Exchange] = []
        for _ in 0..<count {
            let sentenceCount = rng.int(in: 1...3)
            var sentences: [String] = []
            for _ in 0..<sentenceCount { sentences.append(randomText(&rng)) }
            exchanges.append(Exchange(userText: randomText(&rng), sentences: sentences))
        }
        return Scenario(exchanges: exchanges)
    }

    func testHistoryStaysOrderedAndCapped() {
        var totalRecords = 0
        var cappedRecords = 0
        var clippedItems = 0

        runProperty(name: HistoryPropertyTests.propertyName, cases: 1000) { c in
            let scenario = HistoryPropertyTests.randomScenario(&c.rng)
            c.record(input: scenario)

            var history = History()
            c.expect(history.items.isEmpty, "a new History is not empty")
            var reference: [(role: HistoryItem.Role, text: String)] = []

            for (step, exchange) in scenario.exchanges.enumerated() {
                history.record(userText: exchange.userText, assistantSentences: exchange.sentences)
                totalRecords += 1

                // Reference model: append the two clipped items, keep the newest six.
                let expectedUser = ClippedText.clip(exchange.userText, limit: 1000)
                let expectedAssistant = ClippedText.clip(exchange.sentences.joined(separator: " "), limit: 1000)
                reference.append((.user, expectedUser))
                reference.append((.assistant, expectedAssistant))
                if reference.count > 6 { reference = Array(reference.suffix(6)) }
                if reference.count == 6 { cappedRecords += 1 }

                let items = history.items
                c.expect(items.count <= 6, "step \(step): \(items.count) items, expected at most 6")
                for (i, item) in items.enumerated() {
                    c.expect(item.text.utf16.count <= 1000,
                             "step \(step): item \(i) has \(item.text.utf16.count) UTF-16 units")
                    if item.text.utf16.count >= 990 { clippedItems += 1 }
                }
                c.expect(items.count >= 2, "step \(step): fewer than 2 items after a record")
                if items.count >= 2 {
                    let user = items[items.count - 2]
                    let assistant = items[items.count - 1]
                    c.expect(user.role == .user, "step \(step): second-to-last role is \(user.role.rawValue)")
                    c.expect(assistant.role == .assistant, "step \(step): last role is \(assistant.role.rawValue)")
                    c.expect(user.text == expectedUser, "step \(step): user text differs from Clipped_Text")
                    c.expect(assistant.text == expectedAssistant,
                             "step \(step): assistant text differs from the clipped, space-joined sentences")
                }
                c.expect(items.map { $0.role } == reference.map { $0.role } && items.map { $0.text } == reference.map { $0.text },
                         "step \(step): items differ from the reference model (\(items.count) vs \(reference.count))")
            }
        }

        XCTAssertGreaterThan(totalRecords, 0, "no exchanges were generated")
        XCTAssertGreaterThan(cappedRecords, 0, "History never reached the 6-item cap")
        XCTAssertGreaterThan(clippedItems, 0, "no item came near the 1,000-unit limit")
        print("[PBT] \(HistoryPropertyTests.propertyName): \(totalRecords) records, "
            + "\(cappedRecords) at the cap, \(clippedItems) items of 990+ units")
    }
}
