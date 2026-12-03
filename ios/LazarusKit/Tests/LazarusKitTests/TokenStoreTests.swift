import Foundation
import XCTest
@testable import LazarusKit
// Unit tests for DeviceToken and TokenStore (docs/api-contract.md v1, §2; Requirement 2.1, 2.2,
// 2.4, 2.5, 2.6, 2.8). Storage is an in-memory `TokenStorage`; the Keychain implementation is not
// part of Kit_Package. Every judge code in this file is synthetic and starts with
// `LAZARUS-JUDGE-TEST` (2.8); `testAllValidJudgeCodesInThisFileAreSynthetic` checks that.

/// In-memory `TokenStorage`. Shared by reference, so a second `TokenStore` built on the same
/// instance simulates a relaunch that reads the same Keychain items.
private final class TokenStoreTestsStorage: TokenStorage {
    var values: [TokenKey: String] = [:]

    func string(for key: TokenKey) -> String? {
        return values[key]
    }

    func set(_ value: String, for key: TokenKey) {
        values[key] = value
    }

    func remove(_ key: TokenKey) {
        values[key] = nil
    }
}

final class TokenStoreTests: XCTestCase {
    // MARK: - Fixtures

    /// The §2 Device_Token pattern, copied from the contract independently of `DeviceToken.pattern`.
    private static let contractDevicePattern =
        "^dev_[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"

    /// Synthetic Device_Tokens that match the §2 pattern.
    private static let fixedDeviceToken = "dev_00000000-0000-4000-8000-000000000000"
    private static let otherDeviceToken = "dev_11111111-1111-4111-9111-111111111111"

    /// Synthetic valid Judge_Invite_Codes.
    private static let judgeCode = "LAZARUS-JUDGE-TEST-0000"
    private static let otherJudgeCode = "LAZARUS-JUDGE-TEST-1111"
    /// Suffix after `LAZARUS-JUDGE-` is "TEST-000": 8 characters (lower bound).
    private static let judgeCodeSuffix8 = "LAZARUS-JUDGE-TEST-000"
    /// Suffix after `LAZARUS-JUDGE-` is "TEST-" + 35 zeros: 40 characters (upper bound).
    private static let judgeCodeSuffix40 = "LAZARUS-JUDGE-TEST-" + String(repeating: "0", count: 35)

    /// Invalid inputs for `saveJudgeCode`, even after trimming.
    private static let invalidJudgeInputs: [(name: String, value: String)] = [
        ("lowercase", "LAZARUS-JUDGE-TEST-abcd"),
        ("suffix 7 chars", "LAZARUS-JUDGE-TEST-00"),
        ("suffix 41 chars", "LAZARUS-JUDGE-TEST-" + String(repeating: "0", count: 36)),
        ("wrong prefix", "LAZARUS-JURY-TEST-0000"),
        ("lowercase prefix", "lazarus-judge-TEST-0000"),
        ("inner space", "LAZARUS-JUDGE-TEST 0000"),
        ("empty", ""),
        ("whitespace only", "  \n\t "),
        ("trailing junk after newline", "LAZARUS-JUDGE-TEST-0000\nX"),
        ("underscore", "LAZARUS-JUDGE-TEST_0000")
    ]

    private var storage: TokenStoreTestsStorage!

    override func setUp() {
        super.setUp()
        storage = TokenStoreTestsStorage()
    }

    override func tearDown() {
        storage = nil
        super.tearDown()
    }

    private func makeStore(token: String = TokenStoreTests.fixedDeviceToken) -> TokenStore {
        return TokenStore(storage: storage, makeDeviceToken: { token })
    }

    private func matchesContractDevicePattern(_ s: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: TokenStoreTests.contractDevicePattern) else {
            XCTFail("contract pattern does not compile")
            return false
        }
        let full = NSRange(location: 0, length: (s as NSString).length)
        guard let match = regex.firstMatch(in: s, options: [], range: full) else {
            return false
        }
        return match.range.location == 0 && match.range.length == full.length
    }

    // MARK: - Repository hygiene (2.8)

    func testAllValidJudgeCodesInThisFileAreSynthetic() {
        let all = [
            TokenStoreTests.judgeCode,
            TokenStoreTests.otherJudgeCode,
            TokenStoreTests.judgeCodeSuffix8,
            TokenStoreTests.judgeCodeSuffix40
        ] + TokenStoreTests.invalidJudgeInputs.map { $0.value }
        for code in all {
            let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
            if TokenStore.isValidJudgeCode(trimmed) {
                XCTAssertTrue(trimmed.hasPrefix("LAZARUS-JUDGE-TEST"), "non-synthetic judge code: \(trimmed)")
            }
        }
        XCTAssertTrue(DeviceToken.isValid(TokenStoreTests.fixedDeviceToken))
        XCTAssertTrue(DeviceToken.isValid(TokenStoreTests.otherDeviceToken))
    }

    // MARK: - DeviceToken (2.1)

    func testMakeMatchesContractPatternAndIsUnique() {
        var seen = Set<String>()
        for _ in 0..<200 {
            let token = DeviceToken.make()
            XCTAssertTrue(matchesContractDevicePattern(token), "bad Device_Token format: \(token)")
            XCTAssertTrue(DeviceToken.isValid(token))
            seen.insert(token)
        }
        XCTAssertEqual(seen.count, 200)
    }

    func testDeviceTokenIsValidRejectsNonTokens() {
        XCTAssertFalse(DeviceToken.isValid(""))
        XCTAssertFalse(DeviceToken.isValid("dev_00000000-0000-4000-8000-00000000000"))
        XCTAssertFalse(DeviceToken.isValid("dev_00000000-0000-3000-8000-000000000000"))
        XCTAssertFalse(DeviceToken.isValid("dev_00000000-0000-4000-c000-000000000000"))
        XCTAssertFalse(DeviceToken.isValid("dev_ABCDEF00-0000-4000-8000-000000000000"))
        XCTAssertFalse(DeviceToken.isValid(TokenStoreTests.fixedDeviceToken + "\n"))
        XCTAssertFalse(DeviceToken.isValid(" " + TokenStoreTests.fixedDeviceToken))
    }

    // MARK: - Create vs reuse (2.1, 2.2)

    func testEnsureDeviceTokenCreatesOnceAndPersists() {
        var calls = 0
        let store = TokenStore(storage: storage, makeDeviceToken: {
            calls += 1
            return TokenStoreTests.fixedDeviceToken
        })
        XCTAssertNil(storage.values[.device])

        XCTAssertEqual(store.ensureDeviceToken(), TokenStoreTests.fixedDeviceToken)
        XCTAssertEqual(storage.values[.device], TokenStoreTests.fixedDeviceToken)
        XCTAssertEqual(store.ensureDeviceToken(), TokenStoreTests.fixedDeviceToken)

        // Relaunch: a new TokenStore on the same storage reuses the stored token.
        let relaunched = TokenStore(storage: storage, makeDeviceToken: {
            calls += 1
            return TokenStoreTests.otherDeviceToken
        })
        XCTAssertEqual(relaunched.ensureDeviceToken(), TokenStoreTests.fixedDeviceToken)
        XCTAssertEqual(relaunched.bearerToken(), TokenStoreTests.fixedDeviceToken)
        XCTAssertEqual(calls, 1)
        XCTAssertNil(storage.values[.judge])
    }

    func testDefaultFactoryCreatesValidTokenAndReusesIt() {
        let store = TokenStore(storage: storage)
        let first = store.ensureDeviceToken()
        XCTAssertTrue(matchesContractDevicePattern(first))
        XCTAssertEqual(TokenStore(storage: storage).ensureDeviceToken(), first)
    }

    func testCorruptStoredDeviceTokenIsReplaced() {
        storage.values[.device] = "dev_NOT-A-UUID"
        let store = makeStore()
        XCTAssertEqual(store.ensureDeviceToken(), TokenStoreTests.fixedDeviceToken)
        XCTAssertEqual(storage.values[.device], TokenStoreTests.fixedDeviceToken)
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.fixedDeviceToken)
    }

    // MARK: - Bearer selection (2.5, 2.6)

    func testBearerIsDeviceTokenWithoutJudgeCode() {
        let store = makeStore()
        XCTAssertFalse(store.hasJudgeCode)
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.fixedDeviceToken)
        XCTAssertEqual(storage.values[.device], TokenStoreTests.fixedDeviceToken)
    }

    func testValidJudgeCodeTakesPrecedence() {
        let store = makeStore()
        store.ensureDeviceToken()
        XCTAssertTrue(store.saveJudgeCode(TokenStoreTests.judgeCode))
        XCTAssertTrue(store.hasJudgeCode)
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.judgeCode)
        XCTAssertEqual(storage.values[.judge], TokenStoreTests.judgeCode)
        // The Device_Token is kept for later fallback.
        XCTAssertEqual(storage.values[.device], TokenStoreTests.fixedDeviceToken)
        // Persisted: a relaunched store still sends the judge code.
        XCTAssertEqual(makeStore(token: TokenStoreTests.otherDeviceToken).bearerToken(), TokenStoreTests.judgeCode)
    }

    func testSaveJudgeCodeTrimsWhitespaceAndNewlines() {
        let store = makeStore()
        XCTAssertTrue(store.saveJudgeCode("  \t" + TokenStoreTests.judgeCode + " \n"))
        XCTAssertEqual(storage.values[.judge], TokenStoreTests.judgeCode)
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.judgeCode)
        XCTAssertTrue(store.saveJudgeCode("\r\n" + TokenStoreTests.otherJudgeCode + "\r\n"))
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.otherJudgeCode)
    }

    func testIsValidJudgeCodeDoesNotTrim() {
        XCTAssertTrue(TokenStore.isValidJudgeCode(TokenStoreTests.judgeCode))
        XCTAssertFalse(TokenStore.isValidJudgeCode(TokenStoreTests.judgeCode + "\n"))
        XCTAssertFalse(TokenStore.isValidJudgeCode(" " + TokenStoreTests.judgeCode))
    }

    func testSuffixLengthBoundariesAccepted() {
        XCTAssertEqual(TokenStoreTests.judgeCodeSuffix8.count, "LAZARUS-JUDGE-".count + 8)
        XCTAssertEqual(TokenStoreTests.judgeCodeSuffix40.count, "LAZARUS-JUDGE-".count + 40)
        let store = makeStore()
        XCTAssertTrue(store.saveJudgeCode(TokenStoreTests.judgeCodeSuffix8))
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.judgeCodeSuffix8)
        XCTAssertTrue(store.saveJudgeCode(TokenStoreTests.judgeCodeSuffix40))
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.judgeCodeSuffix40)
    }

    // MARK: - Invalid codes keep the previous value (2.4)

    func testInvalidCodesKeepPreviousJudgeCode() {
        let store = makeStore()
        XCTAssertTrue(store.saveJudgeCode(TokenStoreTests.judgeCode))
        for input in TokenStoreTests.invalidJudgeInputs {
            XCTAssertFalse(store.saveJudgeCode(input.value), "accepted invalid code (\(input.name))")
            XCTAssertEqual(storage.values[.judge], TokenStoreTests.judgeCode, input.name)
            XCTAssertEqual(store.bearerToken(), TokenStoreTests.judgeCode, input.name)
            XCTAssertTrue(store.hasJudgeCode, input.name)
        }
    }

    func testInvalidCodesKeepNoneWhenNoneStored() {
        let store = makeStore()
        for input in TokenStoreTests.invalidJudgeInputs {
            XCTAssertFalse(store.saveJudgeCode(input.value), "accepted invalid code (\(input.name))")
            XCTAssertNil(storage.values[.judge], input.name)
            XCTAssertFalse(store.hasJudgeCode, input.name)
            XCTAssertEqual(store.bearerToken(), TokenStoreTests.fixedDeviceToken, input.name)
        }
    }

    // MARK: - Clear (2.6)

    func testClearFallsBackToSameDeviceToken() {
        let store = makeStore()
        let device = store.ensureDeviceToken()
        XCTAssertTrue(store.saveJudgeCode(TokenStoreTests.judgeCode))
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.judgeCode)

        store.clearJudgeCode()
        XCTAssertNil(storage.values[.judge])
        XCTAssertFalse(store.hasJudgeCode)
        XCTAssertEqual(store.bearerToken(), device)
        XCTAssertEqual(storage.values[.device], device)
    }

    func testClearWithoutJudgeCodeIsHarmless() {
        let store = makeStore()
        store.clearJudgeCode()
        XCTAssertFalse(store.hasJudgeCode)
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.fixedDeviceToken)
    }

    // MARK: - Damaged stored judge value

    func testCorruptStoredJudgeValueIsIgnoredNotDeleted() {
        let corrupt = "lazarus-judge-test-damaged"
        storage.values[.judge] = corrupt
        let store = makeStore()
        XCTAssertFalse(store.hasJudgeCode)
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.fixedDeviceToken)
        XCTAssertEqual(storage.values[.judge], corrupt)
        // A valid save overwrites it.
        XCTAssertTrue(store.saveJudgeCode(TokenStoreTests.judgeCode))
        XCTAssertEqual(store.bearerToken(), TokenStoreTests.judgeCode)
    }
}
