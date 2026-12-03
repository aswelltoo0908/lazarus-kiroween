import Foundation
import XCTest
@testable import LazarusKit

// Feature: visual-intelligence, Property 2: Malformed or invalid input yields the exact Unknown_Result
//
// For any input that is not a JSON object, misses one of the nine documented keys, or fails a
// Requirement 6 or Requirement 7 rule, `ResponseValidator.validate(bytes:source:)` returns the
// Unknown_Result: every content field equals the docs/api-contract.md v1 §8 `/v1/explain-image`
// fallback, `source` equals the supplied mode, and `requestId` equals the raw non-empty string
// `requestId` or, failing that, the injected `newId()` value.
//
// The §8 strings are written out here as literals, so the property checks the validator against the
// contract rather than against `UnknownResult.make`.
//
// Validates: Requirements 6.2, 6.3, 6.5, 6.6, 6.7, 6.8, 6.9, 6.10, 6.11, 6.12, 6.13, 6.14, 15.5, 15.7
final class UnknownResultPropertyTests: XCTestCase {
    private static let propertyName =
        "Feature: visual-intelligence, Property 2: Malformed or invalid input yields the exact Unknown_Result"
    private static let injectedId = "req_injected_test"

    // §8 `/v1/explain-image` fallback content, copied from docs/api-contract.md v1.
    private static let fallbackKind = "unclear"
    private static let fallbackTitle = "Could not check this"
    private static let fallbackSentences = [
        "I could not check this clearly enough to give a result.",
        "If it asks for money or personal details, contact the sender through their official website or phone number."
    ]
    private static let fallbackRiskLevel = "unknown"
    private static let fallbackRiskCategory = "other"
    private static let fallbackAdvice =
        "If you are unsure, contact the sender through their official website or phone number."

    private let validator = ResponseValidator(newId: { UnknownResultPropertyTests.injectedId })

    func testInvalidInputYieldsExactUnknownResult() {
        var families: [GeneratedCase.Family: Int] = [:]
        var mutations: [MutationKind: Int] = [:]
        var rawIdCases = 0
        var injectedIdCases = 0

        runProperty(name: UnknownResultPropertyTests.propertyName, cases: 1000) { c in
            let generated = Generators.invalidInput(&c.rng)
            c.record(input: generated)
            families[generated.family, default: 0] += 1
            if let mutation = generated.mutation { mutations[mutation, default: 0] += 1 }

            // Generator contract: Property 2 only receives inputs that are guaranteed invalid.
            c.expect(generated.knownInvalid, "generator returned an input not marked knownInvalid")

            let expectedId = generated.expectedRawRequestId ?? UnknownResultPropertyTests.injectedId
            if generated.expectedRawRequestId == nil { injectedIdCases += 1 } else { rawIdCases += 1 }

            for source in [Source.live, Source.fixture] {
                let result = validator.validate(bytes: generated.bytes, source: source)
                UnknownResultPropertyTests.check(result, source: source, expectedId: expectedId, in: c)
            }
        }

        // Every family and every mutation kind took part, so the 1,000 cases cover 15.4 and 15.5.
        for family in [GeneratedCase.Family.randomBytes, .randomJSON, .mutatedFixture] {
            XCTAssertGreaterThan(families[family] ?? 0, 0, "no \(family.rawValue) cases were generated")
        }
        for kind in MutationKind.allCases {
            XCTAssertGreaterThan(mutations[kind] ?? 0, 0, "mutation \(kind.rawValue) was never generated")
        }
        // Both requestId branches were exercised.
        XCTAssertGreaterThan(rawIdCases, 0, "no case carried a raw non-empty requestId")
        XCTAssertGreaterThan(injectedIdCases, 0, "no case fell back to newId()")
        print("[PBT] \(UnknownResultPropertyTests.propertyName): families \(families.map { "\($0.key.rawValue)=\($0.value)" }.sorted()), "
            + "raw requestId \(rawIdCases), injected requestId \(injectedIdCases)")
    }

    private static func check(_ result: ExplainResponse, source: Source, expectedId: String, in c: PropertyCase) {
        let mode = source.rawValue
        c.expect(result.requestId == expectedId,
                 "[\(mode)] requestId \"\(result.requestId)\", expected \"\(expectedId)\"")
        c.expect(result.source == source, "[\(mode)] source \(result.source.rawValue), expected \(mode)")
        c.expect(result.kind.rawValue == fallbackKind, "[\(mode)] kind \(result.kind.rawValue), expected \(fallbackKind)")
        c.expect(result.title == fallbackTitle, "[\(mode)] title \"\(result.title)\", expected \"\(fallbackTitle)\"")
        c.expect(result.keyPoints.isEmpty, "[\(mode)] keyPoints \(result.keyPoints), expected []")
        c.expect(result.sentences == fallbackSentences, "[\(mode)] sentences \(result.sentences), expected the §8 pair")
        c.expect(result.action == nil, "[\(mode)] action is not nil: \(String(describing: result.action))")
        c.expect(result.needsClarification == nil,
                 "[\(mode)] needsClarification is not nil: \(String(describing: result.needsClarification))")
        if let risk = result.risk {
            c.expect(risk.level.rawValue == fallbackRiskLevel,
                     "[\(mode)] risk.level \(risk.level.rawValue), expected \(fallbackRiskLevel)")
            c.expect(risk.category.rawValue == fallbackRiskCategory,
                     "[\(mode)] risk.category \(risk.category.rawValue), expected \(fallbackRiskCategory)")
            c.expect(risk.advice == fallbackAdvice, "[\(mode)] risk.advice \"\(risk.advice)\", expected the §8 advice")
        } else {
            c.fail("[\(mode)] risk is nil, expected the §8 unknown/other risk")
        }
    }
}
