import Foundation
import XCTest
@testable import LazarusKit

// Feature: visual-intelligence, Property 3: Valid responses are accepted unchanged
//
// For any response that satisfies every Requirement 6 and Requirement 7 rule,
// `ResponseValidator.validate(bytes:source:)` returns an `ExplainResponse` whose fields all equal the
// generated values, with nothing dropped, reordered, or rewritten. Undocumented keys are ignored.
//
// **Validates: Requirements 6.4, 6.15**
final class ValidResponsePropertyTests: XCTestCase {
    private static let generatedId = "req_generated"
    private let validator = ResponseValidator(newId: { ValidResponsePropertyTests.generatedId })

    static let propertyName = "Feature: visual-intelligence, Property 3: Valid responses are accepted unchanged"
    static let caseCount = 1000

    func testValidResponsesAreAcceptedUnchanged() {
        var coverage = Coverage()
        runProperty(name: ValidResponsePropertyTests.propertyName, cases: ValidResponsePropertyTests.caseCount) { c in
            let valid = Generators.validResponse(&c.rng)
            c.record(input: valid)
            coverage.observe(valid)

            // The caller-supplied source only matters for the Unknown_Result; a valid response keeps
            // its own `source` either way.
            for source in [Source.live, Source.fixture] {
                let result = validator.validate(bytes: valid.bytes, source: source)
                if result != valid.expected {
                    c.fail("validate(source: .\(source.rawValue)) changed fields: "
                        + ValidResponsePropertyTests.differences(result, valid.expected).joined(separator: "; "))
                }
            }
        }

        // The generator must reach every documented shape, or the property proves less than it claims.
        let missing = coverage.missing()
        XCTAssertTrue(missing.isEmpty, "[PBT] \(ValidResponsePropertyTests.propertyName): generator never produced "
            + missing.joined(separator: ", "))
    }

    // MARK: - Failure detail

    static func differences(_ actual: ExplainResponse, _ expected: ExplainResponse) -> [String] {
        var out: [String] = []
        func check<T: Equatable>(_ name: String, _ a: T, _ e: T) {
            if a != e { out.append("\(name): got \(a), expected \(e)") }
        }
        check("requestId", actual.requestId, expected.requestId)
        check("source", actual.source, expected.source)
        check("kind", actual.kind, expected.kind)
        check("title", actual.title, expected.title)
        check("keyPoints", actual.keyPoints, expected.keyPoints)
        check("sentences", actual.sentences, expected.sentences)
        check("action", String(describing: actual.action), String(describing: expected.action))
        check("needsClarification", String(describing: actual.needsClarification),
              String(describing: expected.needsClarification))
        check("risk", String(describing: actual.risk), String(describing: expected.risk))
        return out
    }
}

/// Which generated shapes and boundaries the run reached. Measured from the generated values and the
/// generated JSON, independently of the validator and TextRules.
private struct Coverage {
    var kinds = Set<String>()
    var levels = Set<String>()
    var categories = Set<String>()
    var messageWithoutRisk = 0
    var nonMessageNullRisk = false
    var nonMessageWithRisk = false
    var actionNull = false
    var actionTypeNull = false
    var actionPresent = false
    var actionFieldNull = Set<String>()
    var actionFieldSet = Set<String>()
    var clarificationNull = false
    var clarificationPresent = false
    var titleLengths = Set<Int>()
    var actionTitleLengths = Set<Int>()
    var keyPointCounts = Set<Int>()
    var maxKeyPointWords = 0
    var sentenceCounts = Set<Int>()
    var maxSentenceWords = 0
    var adviceSentenceCounts = Set<Int>()
    var reportFraud = false
    var shortCode = false
    var undocumentedKeys = false
    var sources = Set<String>()

    static func words(_ s: String) -> Int {
        return s.split(whereSeparator: { $0 == " " }).count
    }

    mutating func observe(_ valid: ValidCase) {
        let e = valid.expected
        sources.insert(e.source.rawValue)
        kinds.insert(e.kind.rawValue)
        titleLengths.insert(e.title.count)
        keyPointCounts.insert(e.keyPoints.count)
        sentenceCounts.insert(e.sentences.count)
        for k in e.keyPoints { maxKeyPointWords = max(maxKeyPointWords, Coverage.words(k)) }
        for s in e.sentences { maxSentenceWords = max(maxSentenceWords, Coverage.words(s)) }

        var texts = [e.title] + e.keyPoints + e.sentences
        if let risk = e.risk {
            levels.insert(risk.level.rawValue)
            categories.insert(risk.category.rawValue)
            // The generator joins advice sentences ending in "." with one space; no vocabulary word
            // contains ". ", so this counts its sentences.
            adviceSentenceCounts.insert(risk.advice.components(separatedBy: ". ").count)
            texts.append(risk.advice)
            if e.kind != .message { nonMessageWithRisk = true }
        } else {
            if e.kind == .message { messageWithoutRisk += 1 } else { nonMessageNullRisk = true }
        }
        if texts.contains(where: { $0.contains("ReportFraud.ftc.gov") }) { reportFraud = true }
        if texts.contains(where: { $0.contains("7726") }) { shortCode = true }

        if e.needsClarification == nil {
            clarificationNull = true
        } else {
            clarificationPresent = true
        }

        let root = JSONValue.parse(valid.bytes)
        if let action = e.action {
            actionPresent = true
            actionTitleLengths.insert(action.title.count)
            mark("start", action.start != nil)
            mark("recurrence", action.recurrence != nil)
            mark("times", action.times != nil)
            mark("days", action.days != nil)
        } else if root?["action"] == JSONValue.null {
            actionNull = true
        } else if root?["action"]?["type"] == JSONValue.null {
            actionTypeNull = true
        }
        let documented = Set(Generators.documentedKeys)
        if let keys = root?.memberKeys, keys.contains(where: { !documented.contains($0) }) {
            undocumentedKeys = true
        }
    }

    private mutating func mark(_ field: String, _ isSet: Bool) {
        if isSet { actionFieldSet.insert(field) } else { actionFieldNull.insert(field) }
    }

    func missing() -> [String] {
        var out: [String] = []
        func need(_ ok: Bool, _ what: String) { if !ok { out.append(what) } }
        need(sources == ["live", "fixture"], "both sources")
        need(kinds.count == Generators.kinds.count, "every kind (saw \(kinds.sorted()))")
        need(levels.count == Generators.riskLevels.count, "every risk level (saw \(levels.sorted()))")
        need(categories.count == Generators.riskCategories.count && categories.contains("payment-app"),
             "every risk category incl. payment-app (saw \(categories.sorted()))")
        need(messageWithoutRisk == 0, "a message always with risk (\(messageWithoutRisk) without)")
        need(nonMessageNullRisk, "risk null for a non-message kind")
        need(nonMessageWithRisk, "risk object for a non-message kind")
        need(actionNull, "action null")
        need(actionTypeNull, "action with type null")
        need(actionPresent, "a present action")
        let actionFields: Set<String> = ["start", "recurrence", "times", "days"]
        need(actionFieldNull == actionFields, "each optional action field null (saw \(actionFieldNull.sorted()))")
        need(actionFieldSet == actionFields, "each optional action field set (saw \(actionFieldSet.sorted()))")
        need(clarificationNull && clarificationPresent, "clarification null and present")
        need(titleLengths.contains(1) && titleLengths.contains(60), "title of 1 and of 60 characters")
        need(actionTitleLengths.contains(1) && actionTitleLengths.contains(60),
             "action.title of 1 and of 60 characters")
        need(keyPointCounts == [0, 1, 2, 3], "0 to 3 keyPoints (saw \(keyPointCounts.sorted()))")
        need(maxKeyPointWords == 11, "a keyPoint of 11 words (max \(maxKeyPointWords))")
        need(sentenceCounts == [1, 2, 3], "1 to 3 sentences (saw \(sentenceCounts.sorted()))")
        need(maxSentenceWords == 25, "a sentence of 25 words (max \(maxSentenceWords))")
        need(adviceSentenceCounts == [1, 2], "advice of 1 and 2 sentences (saw \(adviceSentenceCounts.sorted()))")
        need(reportFraud, "ReportFraud.ftc.gov text")
        need(shortCode, "7726 text")
        need(undocumentedKeys, "undocumented keys")
        return out
    }
}
