// Token_Store: holds the Device_Token and the optional Judge_Invite_Code and returns the bearer
// token to send (docs/api-contract.md v1, §2; visual-intelligence Requirement 2).
// Selection logic only. Persistence goes through `TokenStorage`; the Keychain implementation
// (`KeychainTokenStorage`, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly) lives in `Platform/`.
// Token values are never logged or put in a URL (2.7). Examples use synthetic values only,
// such as `LAZARUS-JUDGE-TEST-0000`.
import Foundation

/// The two stored secrets.
public enum TokenKey: CaseIterable {
    case device
    case judge

    /// Stable account name for the Keychain item. Do not rename: changing it orphans stored tokens.
    public var account: String {
        switch self {
        case .device: return "device-token"
        case .judge: return "judge-invite-code"
        }
    }
}

/// Persistence for `TokenStore`. Class-bound so a single storage instance is shared by every
/// copy of the `TokenStore` struct.
public protocol TokenStorage: AnyObject {
    func string(for key: TokenKey) -> String?
    func set(_ value: String, for key: TokenKey)
    func remove(_ key: TokenKey)
}

public struct TokenStore {

    /// The §2 Judge_Invite_Code pattern, copied verbatim from the contract.
    static let judgeCodePattern = "^LAZARUS-JUDGE-[A-Z0-9-]{8,40}$"

    private let storage: TokenStorage
    private let makeDeviceToken: () -> String

    /// `makeDeviceToken` must return a Device_Token (tests may inject a fixed synthetic one).
    public init(storage: TokenStorage, makeDeviceToken: @escaping () -> String = DeviceToken.make) {
        self.storage = storage
        self.makeDeviceToken = makeDeviceToken
    }

    /// Returns the stored Device_Token, creating and persisting one if none is stored (2.1/2.2).
    /// A stored value that does not match the Device_Token pattern is not a Device_Token (the
    /// server would answer `401` forever), so it is replaced with a new one.
    @discardableResult
    public func ensureDeviceToken() -> String {
        if let stored = storage.string(for: .device), DeviceToken.isValid(stored) {
            return stored
        }
        let token = makeDeviceToken()
        storage.set(token, for: .device)
        return token
    }

    /// The Judge_Invite_Code if one is stored (2.5), else the Device_Token (2.6).
    /// Never empty: creates and persists a Device_Token if none is stored yet.
    public func bearerToken() -> String {
        if let code = storedJudgeCode() {
            return code
        }
        return ensureDeviceToken()
    }

    /// Trims leading and trailing whitespace and newlines, then stores the code if it matches the
    /// Judge_Invite_Code pattern (2.3). Returns false and leaves storage unchanged otherwise (2.4).
    @discardableResult
    public func saveJudgeCode(_ raw: String) -> Bool {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TokenStore.isValidJudgeCode(code) else {
            return false
        }
        storage.set(code, for: .judge)
        return true
    }

    /// Deletes the Judge_Invite_Code; `bearerToken()` then returns the Device_Token (2.6).
    public func clearJudgeCode() {
        storage.remove(.judge)
    }

    /// True while a Judge_Invite_Code is stored. Selects the 401 message (10.8/10.9).
    public var hasJudgeCode: Bool {
        return storedJudgeCode() != nil
    }

    /// True when `s` matches the Judge_Invite_Code pattern over its whole length. No trimming;
    /// `saveJudgeCode` trims before calling this.
    public static func isValidJudgeCode(_ s: String) -> Bool {
        return TokenPattern.matchesWholeString(s, pattern: judgeCodePattern)
    }

    /// The stored judge value, only if it is a Judge_Invite_Code. `saveJudgeCode` is the only
    /// writer and validates first, so this filter only matters for a damaged stored value.
    private func storedJudgeCode() -> String? {
        guard let code = storage.string(for: .judge), TokenStore.isValidJudgeCode(code) else {
            return nil
        }
        return code
    }
}
