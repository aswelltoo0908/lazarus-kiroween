import Foundation
import XCTest
@testable import LazarusKit
// Feature: voice-assistant, Property 5: Write validation preserves valid results and rejects malformed ones
//
// For any input that is not a JSON object, misses requestId/source/result, has a non-string or
// non-live/fixture source, or has a result that is not a string, is empty after trimming, or is longer
// than 6,000 UTF-16 units, `WriteValidator.validate(bytes:source:)` returns `.unknown`. For any response
// satisfying every Requirement 11 rule it returns `.ok` with requestId and source equal to the input and
// `result` equal byte-for-byte (compared as UTF-8 bytes, because Swift == treats canonically equivalent
// strings as equal), including URL and Markdown characters.
//
// **Validates: Requirements 11.7, 11.8, 11.9, 11.10, 19.2**
final class WriteValidationPropertyTests: XCTestCase {
    private static let propertyName =
        "Feature: voice-assistant, Property 5: Write validation preserves valid results and rejects malformed ones"
    private let validator = WriteValidator()

    func testMalformedWriteInputYieldsUnknown() {
        runProperty(name: WriteValidationPropertyTests.propertyName + " (malformed)", cases: 1000) { c in
            let input = AskWriteGenerators.writeMalformed(&c.rng)
            c.record(input: input)
            c.expect(input.isMalformed, "generator returned an input not marked malformed")
            for source in [Source.live, Source.fixture] {
                if case .ok(let response) = validator.validate(bytes: input.bytes, source: source) {
                    c.fail("[\(source.rawValue)] expected .unknown, got .ok(\(response))")
                }
            }
        }
    }

    func testValidWriteInputPreservesResultByteForByte() {
        runProperty(name: WriteValidationPropertyTests.propertyName + " (valid)", cases: 1000) { c in
            let input = AskWriteGenerators.writeValid(&c.rng)
            c.record(input: input)
            guard let expected = input.expectedValid else {
                c.fail("generator returned an input not marked valid")
                return
            }
            for source in [Source.live, Source.fixture] {
                switch validator.validate(bytes: input.bytes, source: source) {
                case .ok(let response):
                    c.expect(Array(response.result.utf8) == Array(expected.result.utf8),
                             "[\(source.rawValue)] result bytes differ from input")
                    c.expect(response.requestId == expected.requestId,
                             "[\(source.rawValue)] requestId \(response.requestId)")
                    c.expect(response.source == expected.source,
                             "[\(source.rawValue)] source \(response.source.rawValue)")
                case .unknown:
                    c.fail("[\(source.rawValue)] expected .ok, got .unknown")
                }
            }
        }
    }

    func testBluntEmailAndGenericFixturesAreValid() {
        let cases: [(Data, String, String)] = [
            (WriteFixtures.bluntEmail, "req_ex4", WriteFixtures.bluntEmailResult),
            (WriteFixtures.generic, "req_fixture_write_generic", Copy.writeFixtureGenericResult)
        ]
        for (bytes, requestId, result) in cases {
            for source in [Source.live, Source.fixture] {
                guard case .ok(let response) = validator.validate(bytes: bytes, source: source) else {
                    XCTFail("fixture \(requestId) not valid for \(source.rawValue)")
                    continue
                }
                XCTAssertEqual(response.requestId, requestId)
                XCTAssertEqual(response.source, .fixture)
                XCTAssertEqual(Array(response.result.utf8), Array(result.utf8))
            }
        }
    }

    func testSection12BluntEmailExample() {
        let json = "{\"requestId\":\"req_ex4\",\"source\":\"live\",\"result\":\"Dear Professor,\\n\\nCould I ask for a short extension?\\n\\nThank you.\"}"
        guard case .ok(let response) = validator.validate(bytes: Data(json.utf8), source: .live) else {
            return XCTFail("expected .ok")
        }
        XCTAssertEqual(response.requestId, "req_ex4")
        XCTAssertEqual(response.source, .live)
        XCTAssertEqual(Array(response.result.utf8),
                       Array("Dear Professor,\n\nCould I ask for a short extension?\n\nThank you.".utf8))
    }
}
