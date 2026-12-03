// Keychain persistence for Token_Store (visual-intelligence Requirement 2.1, 2.3).
// Generic-password items, one per `TokenKey.account`, written with
// kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly so they never sync or migrate to another device.
// Compiled only by the Xcode LazarusKit target (iOS 12.0), never by SwiftPM.
// Token values are never logged (2.7); this file does not log at all.
import Foundation
import Security

public final class KeychainTokenStorage: TokenStorage {

    /// Fixed rather than derived from the bundle identifier: free-account re-signing may rewrite
    /// the bundle identifier, and a changing service name would orphan stored tokens.
    public static let defaultService = "com.lazarus.app.tokens"

    private let service: String

    public init(service: String = KeychainTokenStorage.defaultService) {
        self.service = service
    }

    public func string(for key: TokenKey) -> String? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func set(_ value: String, for key: TokenKey) {
        let data = Data(value.utf8)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(baseQuery(for: key) as CFDictionary, attributes as CFDictionary)
        guard updateStatus == errSecItemNotFound else {
            return
        }

        var addQuery = baseQuery(for: key)
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecDuplicateItem {
            // Another writer added the item between the update and the add.
            _ = SecItemUpdate(baseQuery(for: key) as CFDictionary, attributes as CFDictionary)
        }
    }

    public func remove(_ key: TokenKey) {
        // errSecItemNotFound means there is nothing to delete; other failures are not recoverable here.
        _ = SecItemDelete(baseQuery(for: key) as CFDictionary)
    }

    private func baseQuery(for key: TokenKey) -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.account,
        ]
    }
}
