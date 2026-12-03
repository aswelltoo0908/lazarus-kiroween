import Foundation
import XCTest
@testable import LazarusKit
// Feature: voice-assistant, Property 1: Ask_Validator is total and never traps
//
// For any sequence of bytes (random bytes, random JSON values, mutated valid /v1/ask responses, or
// valid responses), `AskValidator.validate(bytes:source:)` returns an AskValidationResult without a
// runtime trap, for both caller sources.
//
// A trap ends the XCTest process; `runProperty` prints the base seed first so the run can be replayed
// with LAZARUS_PBT_SEED.
//
// **Validates: Requirements 7.1, 19.3**
final class AskTotalityPropertyTests: XCTestCase {
    private static let propertyName = "Feature: voice-assistant, Property 1: Ask_Validator is total and never traps"
    private static let generatedId = "req_client_generated"
    private let validator = AskValidator(newId: { AskTotalityPropertyTests.generatedId })

    func testAskValidatorIsTotal() {
        runProperty(name: AskTotalityPropertyTests.propertyName, cases: 1000) { c in
            let input = AskWriteGenerators.askAny(&c.rng)
            c.record(input: input)
            for source in [Source.live, Source.fixture] {
                let result = validator.validate(bytes: input.bytes, source: source)
                switch result {
                case .ok(let response):
                    c.expect(!response.requestId.isEmpty, "ok requestId is empty")
                    c.expect(!response.sentences.isEmpty, "ok response has no sentences")
                case .unknown(let response):
                    c.expect(!response.requestId.isEmpty, "unknown requestId is empty")
                    c.expect(response.source == source,
                             "unknown source \(response.source) != caller source \(source)")
                }
            }
        }
    }
}
