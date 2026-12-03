// Device_Token: the anonymous bearer token the client creates on first launch
// (docs/api-contract.md v1, §2; visual-intelligence Requirement 2.1).
// Format: `^dev_[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`.
// Token values are never logged.
import Foundation

public enum DeviceToken {

    /// The §2 Device_Token pattern, copied verbatim from the contract.
    static let pattern = "^dev_[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"

    /// Returns a new Device_Token: `"dev_" + UUID().uuidString.lowercased()`.
    /// `UUID()` produces a random (version 4) UUID, so the result matches `pattern`.
    public static func make() -> String {
        return "dev_" + UUID().uuidString.lowercased()
    }

    /// True when `s` matches the §2 Device_Token pattern over its whole length.
    /// No trimming: a stored token with surrounding whitespace is not a Device_Token.
    public static func isValid(_ s: String) -> Bool {
        return TokenPattern.matchesWholeString(s, pattern: pattern)
    }
}

/// Full-string regex matching for the §2 token formats.
enum TokenPattern {

    /// True when `pattern` matches the entire string. The match range must equal the full
    /// UTF-16 range, so `$` matching before a trailing newline does not let `"…\n"` pass.
    static func matchesWholeString(_ s: String, pattern: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return false
        }
        let full = NSRange(location: 0, length: (s as NSString).length)
        guard let match = regex.firstMatch(in: s, options: [.anchored], range: full) else {
            return false
        }
        return match.range.location == full.location && match.range.length == full.length
    }
}
