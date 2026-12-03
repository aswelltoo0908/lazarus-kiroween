import Foundation
import XCTest
@testable import LazarusKit

// Feature: visual-intelligence, Property 1: The validator is total and never traps
//
// For any sequence of bytes (random bytes, random JSON values, or mutated valid fixtures),
// `ResponseValidator.validate(bytes:source:)`, including the ActionParser it calls, returns an
// ExplainResponse without a runtime trap. `ActionParser.parseAction` and `parseClarification`, called
// directly on random JSON values, always return.
//
// A trap ends the XCTest process; `runProperty` prints the base seed first so the run can be replayed
// with LAZARUS_PBT_SEED.
//
// **Validates: Requirements 6.1, 6.2, 7.1, 7.2, 7.3, 7.4, 7.5, 7.6, 7.7, 7.8, 7.9, 7.10, 15.3, 15.4, 15.6**
final class TotalityPropertyTests: XCTestCase {
    private static let propertyName = "Feature: visual-intelligence, Property 1: The validator is total and never traps"
    private static let generatedId = "req_client_generated"
    private let validator = ResponseValidator(newId: { TotalityPropertyTests.generatedId })

    func testValidatorAndActionParserAreTotal() {
        runProperty(name: TotalityPropertyTests.propertyName, cases: 1000) { c in
            let input = Generators.anyInput(&c.rng)
            c.record(input: input)

            // Response_Validator, called with both caller-supplied sources (6.1, 6.2, 15.6).
            var validated: [ExplainResponse] = []
            for source in [Source.live, Source.fixture] {
                let result = validator.validate(bytes: input.bytes, source: source)
                let unknown = UnknownResult.make(source: source,
                                                 rawRequestId: input.expectedRawRequestId,
                                                 newId: { TotalityPropertyTests.generatedId })
                if result == unknown { continue }
                if hasUnknownContent(result) {
                    // The fallback content with the wrong source or requestId.
                    c.expect(result.source == source,
                             "Unknown_Result source \(result.source) != caller source \(source)")
                    c.expect(result.requestId == unknown.requestId,
                             "Unknown_Result requestId \"\(result.requestId)\" != expected \"\(unknown.requestId)\"")
                    continue
                }
                checkValidatedInvariants(result, c)
                validated.append(result)
            }
            // A validated response takes its source from the payload, so both calls must agree.
            if validated.count == 2 {
                c.expect(validated[0] == validated[1],
                         "validated results differ between live and fixture callers: \(validated[0]) vs \(validated[1])")
            } else if validated.count == 1 {
                c.fail("input validated for one caller source and fell back for the other")
            }

            // ActionParser directly on random JSON values, plus a missing key (Swift nil) (7.1-7.10).
            let values = actionParserInputs(&c.rng, from: input)
            for value in values {
                let foundation: Any? = value.map { $0.foundationObject() }
                if case .action(let item) = ActionParser.parseAction(foundation) {
                    c.expect(item.title.count >= 1 && item.title.count <= 60,
                             "parseAction accepted title of \(item.title.count) characters")
                }
                if case .clarification(let value) = ActionParser.parseClarification(foundation) {
                    c.expect(!value.options.isEmpty, "parseClarification accepted empty options")
                }
            }
        }
    }

    // MARK: - Helpers

    /// True when every content field equals the §8 fallback (requestId and source not compared).
    private func hasUnknownContent(_ r: ExplainResponse) -> Bool {
        let u = UnknownResult.make(source: r.source, rawRequestId: r.requestId, newId: { r.requestId })
        return r.kind == u.kind && r.title == u.title && r.keyPoints == u.keyPoints
            && r.sentences == u.sentences && r.action == u.action
            && r.needsClarification == u.needsClarification && r.risk == u.risk
    }

    /// The invariants every validated (non-fallback) response must satisfy (Requirement 6).
    private func checkValidatedInvariants(_ r: ExplainResponse, _ c: PropertyCase) {
        c.expect(!r.requestId.isEmpty, "validated requestId is empty")
        c.expect(r.source == .live || r.source == .fixture, "validated source \(r.source)")
        c.expect(r.title.count >= 1 && r.title.count <= 60,
                 "validated title has \(r.title.count) characters")
        c.expect(r.keyPoints.count <= 3, "validated keyPoints count \(r.keyPoints.count)")
        c.expect(r.sentences.count >= 1 && r.sentences.count <= 3,
                 "validated sentences count \(r.sentences.count)")
        c.expect(r.kind != .message || r.risk != nil, "validated message kind without risk")
    }

    /// JSON values for direct ActionParser calls: the input's own `action` and `needsClarification`
    /// values when it parses as an object, random JSON values, near-miss action and clarification
    /// objects, and `nil` for a missing key.
    private func actionParserInputs(_ rng: inout SeededRNG, from input: GeneratedCase) -> [JSONValue?] {
        var values: [JSONValue?] = [nil]
        if let parsed = JSONValue.parse(input.bytes) {
            values.append(parsed["action"])
            values.append(parsed["needsClarification"])
        }
        values.append(Generators.randomJSON(&rng, depth: 0))
        values.append(Generators.randomObject(&rng, depth: 1))
        values.append(Generators.partialAction(&rng))
        values.append(Generators.partialClarification(&rng))
        return values
    }
}
