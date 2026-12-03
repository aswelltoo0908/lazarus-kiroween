import Foundation
import XCTest
@testable import LazarusKit
// Feature: voice-assistant, Property 4: Write_Validator is total and never traps
//
// For any sequence of bytes (random bytes, random JSON values, mutated valid /v1/write responses, or
// valid responses), `WriteValidator.validate(bytes:source:)` returns a WriteValidationResult (.ok or
// .unknown) without a runtime trap, for both caller sources.
//
// A trap ends the XCTest process; `runProperty` prints the base seed first so the run can be replayed
// with LAZARUS_PBT_SEED.
//
// **Validates: Requirements 11.6, 19.3**
final class WriteTotalityPropertyTests: XCTestCase {
    private static let propertyName = "Feature: voice-assistant, Property 4: Write_Validator is total and never traps"
    private let validator = WriteValidator()

    func testWriteValidatorIsTotal() {
        runProperty(name: WriteTotalityPropertyTests.propertyName, cases: 1000) { c in
            let input = AskWriteGenerators.writeAny(&c.rng)
            c.record(input: input)
            for source in [Source.live, Source.fixture] {
                switch validator.validate(bytes: input.bytes, source: source) {
                case .ok(let response):
                    c.expect(!response.requestId.isEmpty, "ok requestId is empty")
                    c.expect(!response.result.isEmpty, "ok result is empty")
                case .unknown:
                    break
                }
            }
        }
    }
}
