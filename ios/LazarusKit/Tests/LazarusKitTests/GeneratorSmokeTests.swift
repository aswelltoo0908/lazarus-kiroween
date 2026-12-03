import Foundation
import XCTest
@testable import LazarusKit

// Guards for the Property_Test_Suite infrastructure (SeededRNG.swift, Generators.swift):
// determinism for a given seed, seed selection, valid bases, and that every mutation kind
// really produces the exact Unknown_Result. A wrong catalogue entry would otherwise show up as a
// false Property 2 failure, or a too-weak validator could hide behind a generator that never
// produces what it claims.
final class GeneratorSmokeTests: XCTestCase {
    private static let generatedId = "req_generated"
    private let validator = ResponseValidator(newId: { GeneratorSmokeTests.generatedId })

    // MARK: - SeededRNG and seeds

    func testSeededRNGIsDeterministic() {
        var a = SeededRNG(seed: 42)
        var b = SeededRNG(seed: 42)
        var c = SeededRNG(seed: 43)
        var sameAsC = 0
        for _ in 0..<100 {
            let value = a.next()
            XCTAssertEqual(value, b.next())
            if value == c.next() { sameAsC += 1 }
        }
        XCTAssertEqual(sameAsC, 0)

        // SplitMix64 reference output for seed 0 (first value of the published algorithm).
        var zero = SeededRNG(seed: 0)
        XCTAssertEqual(zero.next(), 0xE220_A839_7B1D_CDAF)
    }

    func testIntInRangeStaysInBounds() {
        var rng = SeededRNG(seed: 7)
        var seen = Set<Int>()
        for _ in 0..<2000 {
            let value = rng.int(in: -3...3)
            XCTAssertTrue((-3...3).contains(value))
            seen.insert(value)
        }
        XCTAssertEqual(seen.count, 7)
        _ = rng.int(in: Int.min...Int.max)   // the full range does not trap
    }

    func testCaseSeedsAreDistinct() {
        let seeds = (0..<1000).map { PBTSeed.caseSeed(base: PBTSeed.defaultBase, index: $0) }
        XCTAssertEqual(Set(seeds).count, 1000)
    }

    func testBaseSeedSelection() {
        XCTAssertEqual(PBTSeed.base(environment: [:]), .seed(PBTSeed.defaultBase, fromEnvironment: false))
        XCTAssertEqual(PBTSeed.base(environment: ["LAZARUS_PBT_SEED": ""]),
                       .seed(PBTSeed.defaultBase, fromEnvironment: false))
        XCTAssertEqual(PBTSeed.base(environment: ["LAZARUS_PBT_SEED": "12345"]), .seed(12345, fromEnvironment: true))
        XCTAssertEqual(PBTSeed.base(environment: ["LAZARUS_PBT_SEED": " 0x1F\n"]), .seed(31, fromEnvironment: true))
        XCTAssertEqual(PBTSeed.base(environment: ["LAZARUS_PBT_SEED": "abc"]), .invalid("abc"))
    }

    func testRunPropertyUsesEnvironmentSeedAndCaseCount() {
        var indices: [Int] = []
        runProperty(name: "smoke", cases: 25, environment: ["LAZARUS_PBT_SEED": "99"]) { propertyCase in
            XCTAssertEqual(propertyCase.baseSeed, 99)
            XCTAssertEqual(propertyCase.caseSeed, PBTSeed.caseSeed(base: 99, index: propertyCase.index))
            indices.append(propertyCase.index)
        }
        XCTAssertEqual(indices, Array(0..<25))
    }

    // MARK: - Generator determinism

    func testGeneratorsAreDeterministicForASeed() {
        for index in 0..<100 {
            let seed = PBTSeed.caseSeed(base: 2026, index: index)
            var r1 = SeededRNG(seed: seed)
            var r2 = SeededRNG(seed: seed)
            let a1 = Generators.anyInput(&r1), a2 = Generators.anyInput(&r2)
            XCTAssertEqual(a1.bytes, a2.bytes)
            XCTAssertEqual(a1.label, a2.label)
            let i1 = Generators.invalidInput(&r1), i2 = Generators.invalidInput(&r2)
            XCTAssertEqual(i1.bytes, i2.bytes)
            XCTAssertEqual(i1.expectedRawRequestId, i2.expectedRawRequestId)
            let v1 = Generators.validResponse(&r1), v2 = Generators.validResponse(&r2)
            XCTAssertEqual(v1.bytes, v2.bytes)
            XCTAssertEqual(v1.expected, v2.expected)
        }
    }

    // MARK: - Valid bases and valid responses

    func testValidBasesPassTheValidatorUnchanged() {
        XCTAssertEqual(Generators.validBases.count, 6)
        for base in Generators.validBases {
            let result = validator.validate(bytes: base.value.serialized(), source: .live)
            XCTAssertEqual(result.requestId, base.value["requestId"]?.stringValue, base.name)
            XCTAssertEqual(result.title, base.value["title"]?.stringValue, base.name)
            XCTAssertEqual(result.source, .fixture, base.name)
            XCTAssertNotEqual(result.kind, .unclear, base.name)
        }
    }

    func testValidResponsesAreAcceptedUnchanged() {
        var sawAction = false, sawClarification = false, sawRisk = false
        for index in 0..<300 {
            var rng = SeededRNG(seed: PBTSeed.caseSeed(base: 5, index: index))
            let valid = Generators.validResponse(&rng)
            let result = validator.validate(bytes: valid.bytes, source: .live)
            XCTAssertEqual(result, valid.expected, "seed index \(index): \(valid)")
            sawAction = sawAction || valid.expected.action != nil
            sawClarification = sawClarification || valid.expected.needsClarification != nil
            sawRisk = sawRisk || valid.expected.risk != nil
        }
        XCTAssertTrue(sawAction && sawClarification && sawRisk)
    }

    // MARK: - Mutation catalogue

    /// Every mutation kind, applied to every base, yields the exact Unknown_Result with the expected requestId.
    func testEveryMutationKindYieldsTheUnknownResult() {
        for kind in MutationKind.allCases {
            for base in Generators.validBases {
                for index in 0..<40 {
                    var rng = SeededRNG(seed: PBTSeed.caseSeed(base: 11, index: index))
                    var root = base.value
                    Generators.addNoise(&root, &rng)
                    let detail = Generators.mutate(&root, kind: kind, rng: &rng)
                    let bytes = root.serialized()
                    let expectedRaw = Generators.rawRequestId(of: root)
                    for source in [Source.live, Source.fixture] {
                        let result = validator.validate(bytes: bytes, source: source)
                        let expected = UnknownResult.make(source: source, rawRequestId: expectedRaw,
                                                          newId: { GeneratorSmokeTests.generatedId })
                        XCTAssertEqual(result, expected,
                                       "\(base.name) \(kind.rawValue) \(detail) [index \(index)]: \(root.jsonText)")
                    }
                }
            }
        }
    }

    func testEveryMutationKindHasAnEditForEveryBase() {
        for kind in MutationKind.allCases {
            for base in Generators.validBases {
                XCTAssertFalse(Generators.candidateEdits(kind: kind, root: base.value).isEmpty,
                               "\(kind.rawValue) on \(base.name)")
            }
        }
    }

    /// Known-invalid inputs from all three families yield the exact Unknown_Result.
    func testInvalidInputsYieldTheUnknownResult() {
        var families = Set<String>()
        for index in 0..<400 {
            var rng = SeededRNG(seed: PBTSeed.caseSeed(base: 23, index: index))
            let input = Generators.invalidInput(&rng)
            families.insert(input.family.rawValue)
            XCTAssertTrue(input.knownInvalid, input.description)
            let result = validator.validate(bytes: input.bytes, source: .fixture)
            let expected = UnknownResult.make(source: .fixture, rawRequestId: input.expectedRawRequestId,
                                              newId: { GeneratorSmokeTests.generatedId })
            XCTAssertEqual(result, expected, input.description)
        }
        XCTAssertEqual(families.count, 3)
    }

    /// Random JSON containers serialize to bytes JSONSerialization parses, and the tree-derived
    /// requestId expectation matches the parsed bytes.
    func testRandomJSONSerializationParses() {
        for index in 0..<400 {
            var rng = SeededRNG(seed: PBTSeed.caseSeed(base: 31, index: index))
            let input = Generators.randomJSONCase(&rng, guaranteedInvalid: false)
            guard let first = input.bytes.first, first == UInt8(ascii: "{") || first == UInt8(ascii: "[") else {
                continue
            }
            XCTAssertNotNil(try? JSONSerialization.jsonObject(with: input.bytes, options: []), input.description)
            XCTAssertEqual(input.expectedRawRequestId, Generators.rawRequestId(parsing: input.bytes), input.description)
        }
    }
}
