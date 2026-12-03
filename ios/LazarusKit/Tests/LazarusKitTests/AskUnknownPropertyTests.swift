import Foundation
import XCTest
@testable import LazarusKit

// Feature: voice-assistant, Property 2: Malformed ask input yields the exact Ask_Unknown_Result
//
// For any input that is not a JSON object, misses one of the five documented keys, or fails a
// Requirement 7 rule, `AskValidator.validate(bytes:source:)` returns `.unknown` with
// sentences == ["Sorry, I could not answer that. Please try asking again."], no action, no
// needsClarification, the caller's source, and a requestId equal to the raw non-empty string
// `requestId` or, failing that, the injected `newId()` value.
//
// Validates: Requirements 7.2, 7.4, 7.5, 7.6, 7.7, 7.8, 19.3
final class AskUnknownPropertyTests: XCTestCase {
    private static let propertyName =
        "Feature: voice-assistant, Property 2: Malformed ask input yields the exact Ask_Unknown_Result"
    private static let injectedId = "req_injected_ask_test"
    private static let literalSentence = "Sorry, I could not answer that. Please try asking again."

    private let validator = AskValidator(newId: { AskUnknownPropertyTests.injectedId })

    func testMalformedAskInputYieldsExactAskUnknownResult() {
        var families: [AskWriteFamily: Int] = [:]
        var rawIdCases = 0
        var injectedIdCases = 0

        runProperty(name: AskUnknownPropertyTests.propertyName, cases: 1000) { c in
            let generated = AskWriteGenerators.askMalformed(&c.rng)
            c.record(input: generated)
            families[generated.family, default: 0] += 1

            c.expect(generated.isMalformed, "generator returned an input not marked malformed")

            let expectedId = generated.expectedRawRequestId ?? AskUnknownPropertyTests.injectedId
            if generated.expectedRawRequestId == nil { injectedIdCases += 1 } else { rawIdCases += 1 }

            for source in [Source.live, Source.fixture] {
                let mode = source.rawValue
                switch self.validator.validate(bytes: generated.bytes, source: source) {
                case .ok(let response):
                    c.fail("[\(mode)] expected .unknown, got .ok(\(response))")
                case .unknown(let response):
                    c.expect(response.sentences == [Copy.askUnknownSentence],
                             "[\(mode)] sentences \(response.sentences), expected [Copy.askUnknownSentence]")
                    c.expect(response.sentences == [AskUnknownPropertyTests.literalSentence],
                             "[\(mode)] sentences \(response.sentences), expected the literal sentence")
                    c.expect(response.action == nil, "[\(mode)] action is not nil")
                    c.expect(response.needsClarification == nil, "[\(mode)] needsClarification is not nil")
                    c.expect(response.source == source, "[\(mode)] source \(response.source.rawValue)")
                    c.expect(response.requestId == expectedId,
                             "[\(mode)] requestId \"\(response.requestId)\", expected \"\(expectedId)\"")
                }
            }
        }

        for family in [AskWriteFamily.randomBytes, .randomJSON, .mutated] {
            XCTAssertGreaterThan(families[family] ?? 0, 0, "no \(family.rawValue) cases were generated")
        }
        XCTAssertGreaterThan(rawIdCases, 0, "no case carried a raw non-empty requestId")
        XCTAssertGreaterThan(injectedIdCases, 0, "no case fell back to newId()")
        print("[PBT] \(AskUnknownPropertyTests.propertyName): families \(families.map { "\($0.key.rawValue)=\($0.value)" }.sorted()), "
            + "raw requestId \(rawIdCases), injected requestId \(injectedIdCases)")
    }
}
