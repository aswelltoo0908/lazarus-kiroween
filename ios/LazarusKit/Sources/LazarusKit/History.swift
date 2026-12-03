// History and History_Item (voice-assistant Requirements 6.4, 6.6, 6.8).
// docs/api-contract.md v1 §6.2: the ask `history` is an array of at most 6
// `{ "role": "user" | "assistant", "text": string }` objects, oldest first, each `text` at most
// 1,000 characters, and `[]` for none. Six items means six messages, not six exchanges.
// Each `text` is a Clipped_Text (ClippedText.swift), so it fits the backend's UTF-16 measure.
// History is a plain value kept in memory by its owner. Nothing in this file touches disk,
// UserDefaults, or the Keychain, so History is empty after every app launch (6.8).
import Foundation

/// History_Item (§6.2). Encodes as exactly `{"role": "user" | "assistant", "text": string}`.
public struct HistoryItem: Encodable, Equatable {

    /// Encodes as its raw value, `"user"` or `"assistant"`.
    public enum Role: String, Encodable, Equatable {
        case user, assistant
    }

    public let role: Role
    /// Clipped_Text with limit `History.itemLimit`, applied by `init(role:text:)`.
    public let text: String

    public init(role: Role, text: String) {
        self.role = role
        self.text = ClippedText.clip(text, limit: History.itemLimit)
    }

    private enum CodingKeys: String, CodingKey {
        case role, text
    }
}

/// History: the Voice_Screen's in-memory History_Item list, oldest first, at most `maxItems` items.
public struct History: Equatable {

    /// Messages, not exchanges: three user and assistant pairs.
    public static let maxItems = 6
    /// UTF-16 code units per History_Item `text`.
    public static let itemLimit = 1000

    /// Oldest first, at most `maxItems` items. Empty, and so encoded as `[]` in a request body,
    /// until the first `record` (6.4).
    public private(set) var items: [HistoryItem] = []

    public init() {}

    /// Records one answered exchange (6.6): appends a "user" item with `userText`, then an
    /// "assistant" item with `assistantSentences` joined by single spaces, each clipped to
    /// `itemLimit`, then removes the oldest items until at most `maxItems` remain.
    /// Callers record only an Ask_Response other than the Ask_Unknown_Result (6.7).
    public mutating func record(userText: String, assistantSentences: [String]) {
        items.append(HistoryItem(role: .user, text: userText))
        items.append(HistoryItem(role: .assistant, text: assistantSentences.joined(separator: " ")))
        let excess = items.count - History.maxItems
        if excess > 0 {
            items.removeFirst(excess)
        }
    }
}
