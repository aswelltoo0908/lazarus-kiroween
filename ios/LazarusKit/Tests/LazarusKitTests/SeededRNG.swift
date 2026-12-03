import Foundation
import XCTest

// Seeded pseudo-random generation and the property runner for the Property_Test_Suite
// (Requirement 15.3, 15.4, 15.8, 15.9).
//
// SeededRNG is a hand-written SplitMix64. It does not conform to `RandomNumberGenerator`, so the
// suite never routes through standard-library sampling (`randomElement`, `shuffled`, `random(in:)`)
// whose algorithms may change between toolchains. Every helper below is defined here, so a base
// seed replays the same cases on any Swift version.

struct SeededRNG {
    private(set) var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    /// SplitMix64 step (Steele, Lea, Flood 2014).
    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        return SeededRNG.mix(state)
    }

    /// The SplitMix64 output finalizer. Also used to derive per-case seeds.
    static func mix(_ value: UInt64) -> UInt64 {
        var z = value
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A uniformly distributed integer in `range` (modulo bias is negligible for test ranges).
    mutating func int(in range: ClosedRange<Int>) -> Int {
        let span = UInt64(bitPattern: Int64(range.upperBound &- range.lowerBound)) &+ 1
        if span == 0 {   // the full Int range
            return Int(truncatingIfNeeded: next())
        }
        return range.lowerBound &+ Int(truncatingIfNeeded: next() % span)
    }

    /// An index in `0..<count`. `count` must be at least 1.
    mutating func index(_ count: Int) -> Int {
        precondition(count > 0, "SeededRNG.index needs a non-empty range")
        return int(in: 0...(count - 1))
    }

    /// True with probability `numerator / denominator`.
    mutating func chance(_ numerator: Int, in denominator: Int) -> Bool {
        return int(in: 0...(denominator - 1)) < numerator
    }

    mutating func bool() -> Bool {
        return next() & 1 == 1
    }

    mutating func byte() -> UInt8 {
        return UInt8(truncatingIfNeeded: next())
    }

    /// A double in [0, 1).
    mutating func unit() -> Double {
        return Double(next() >> 11) / Double(UInt64(1) << 53)
    }

    /// One element of a non-empty array.
    mutating func pick<T>(_ items: [T]) -> T {
        return items[index(items.count)]
    }

    /// Fisher-Yates shuffle with this generator.
    mutating func shuffle<T>(_ items: [T]) -> [T] {
        var result = items
        var i = result.count - 1
        while i > 0 {
            let j = int(in: 0...i)
            result.swapAt(i, j)
            i -= 1
        }
        return result
    }
}

/// Base seed selection (Requirement 15.9) and per-case seed derivation.
enum PBTSeed {
    /// Used when `LAZARUS_PBT_SEED` is not set: the ASCII bytes of "LAZARUS1".
    static let defaultBase: UInt64 = 0x4C41_5A41_5255_5331

    static let environmentKey = "LAZARUS_PBT_SEED"

    enum Choice: Equatable {
        case seed(UInt64, fromEnvironment: Bool)
        case invalid(String)
    }

    /// The base seed from `LAZARUS_PBT_SEED` (decimal, or hexadecimal with a `0x` prefix) when it is
    /// set to a non-empty value, else `defaultBase`. An unparsable value is reported, not ignored.
    static func base(environment: [String: String] = ProcessInfo.processInfo.environment) -> Choice {
        guard let raw = environment[environmentKey] else { return .seed(defaultBase, fromEnvironment: false) }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return .seed(defaultBase, fromEnvironment: false) }
        if text.hasPrefix("0x") || text.hasPrefix("0X") {
            if let value = UInt64(text.dropFirst(2), radix: 16) { return .seed(value, fromEnvironment: true) }
        } else if let value = UInt64(text, radix: 10) {
            return .seed(value, fromEnvironment: true)
        }
        return .invalid(raw)
    }

    /// The seed of case `index` under `base`. Distinct indices give unrelated streams.
    static func caseSeed(base: UInt64, index: Int) -> UInt64 {
        let offset = UInt64(truncatingIfNeeded: index) &* 0x9E37_79B9_7F4A_7C15
        return SeededRNG.mix(SeededRNG.mix(base) ^ (offset &+ 0x632B_E59B_D9B4_E019))
    }
}

/// One case of a property run: its generator, its recorded input, and its failures.
final class PropertyCase {
    let baseSeed: UInt64
    let index: Int
    let caseSeed: UInt64
    var rng: SeededRNG
    private(set) var inputDescription = "(input not recorded)"
    private(set) var failures: [String] = []

    init(baseSeed: UInt64, index: Int) {
        self.baseSeed = baseSeed
        self.index = index
        self.caseSeed = PBTSeed.caseSeed(base: baseSeed, index: index)
        self.rng = SeededRNG(seed: caseSeed)
    }

    /// Records the generated input so a failure report can show it.
    func record(input: CustomStringConvertible) {
        inputDescription = input.description
    }

    func expect(_ condition: Bool, _ message: @autoclosure () -> String) {
        if !condition { failures.append(message()) }
    }

    func fail(_ message: String) {
        failures.append(message)
    }
}

/// Runs `body` for `cases` seeded cases (Requirement 15.4).
///
/// The base seed is printed before the first case, because a runtime trap ends the XCTest process
/// before any failure message can be written (Requirement 15.8). A failing case is reported with the
/// base seed, case index, case seed, recorded input, and failure messages; set `LAZARUS_PBT_SEED`
/// to the printed base seed to replay the same cases (Requirement 15.9).
func runProperty(name: String,
                 cases: Int = 1000,
                 environment: [String: String] = ProcessInfo.processInfo.environment,
                 file: StaticString = #filePath,
                 line: UInt = #line,
                 body: (PropertyCase) -> Void) {
    let baseSeed: UInt64
    let fromEnvironment: Bool
    switch PBTSeed.base(environment: environment) {
    case .seed(let value, let env):
        baseSeed = value
        fromEnvironment = env
    case .invalid(let raw):
        XCTFail("[PBT] \(name): \(PBTSeed.environmentKey)=\(raw) is not a decimal or 0x-hex UInt64",
                file: file, line: line)
        return
    }

    let origin = fromEnvironment ? "from \(PBTSeed.environmentKey)" : "default"
    print("[PBT] \(name): base seed \(baseSeed) (\(origin)), \(cases) cases. "
        + "Replay with \(PBTSeed.environmentKey)=\(baseSeed)")

    let maxReported = 3
    var failedCases = 0
    for index in 0..<cases {
        let propertyCase = PropertyCase(baseSeed: baseSeed, index: index)
        body(propertyCase)
        guard !propertyCase.failures.isEmpty else { continue }
        failedCases += 1
        if failedCases <= maxReported {
            let report = "[PBT] \(name) failed: base seed \(baseSeed), case index \(index) "
                + "(case seed \(propertyCase.caseSeed)). Replay with \(PBTSeed.environmentKey)=\(baseSeed)\n"
                + "input: \(propertyCase.inputDescription)\n"
                + propertyCase.failures.map { "- " + $0 }.joined(separator: "\n")
            print(report)
            XCTFail(report, file: file, line: line)
        }
    }
    if failedCases > maxReported {
        let summary = "[PBT] \(name): \(failedCases) of \(cases) cases failed "
            + "(first \(maxReported) reported), base seed \(baseSeed)"
        print(summary)
        XCTFail(summary, file: file, line: line)
    } else if failedCases == 0 {
        print("[PBT] \(name): \(cases) cases passed, base seed \(baseSeed)")
    }
}
