// Write_Request and Write_Response models for `POST /v1/write` (docs/api-contract.md v1 §6.4;
// voice-assistant Requirements 10.1–10.3 and 11.2–11.5).
// Write_Operation, Tone, and Target_Language are closed sets. Each value pairs its wire value with
// its display name from Copy, and `allCases` lists the values in the order the Write_Screen shows them.
// The Write_Validator turns raw `/v1/write` bytes into a WriteValidationResult.
// "Whitespace" means `CharacterSet.whitespacesAndNewlines` in this file, as in ClippedText.swift.
import Foundation

/// Write_Operation: the Write_Request `op` value (§6.4). `allCases` order: Rewrite, Summarize,
/// Translate, Change Tone.
public enum WriteOperation: String, CaseIterable {
    case rewrite, summarize, translate, tone

    /// "Rewrite" is selected by default (10.1).
    public static let defaultOperation: WriteOperation = .rewrite

    /// The label shown in the Write_Operation choice.
    public var displayName: String {
        switch self {
        case .rewrite: return Copy.rewrite
        case .summarize: return Copy.summarize
        case .translate: return Copy.translate
        case .tone: return Copy.changeTone
        }
    }

    /// True for Rewrite and Change Tone: the Write_Screen shows the Tone choice (10.2) and the
    /// Write_Request carries the selected `tone` (11.3).
    public var usesTone: Bool {
        switch self {
        case .rewrite, .tone: return true
        case .summarize, .translate: return false
        }
    }

    /// True for Translate only: the Write_Screen shows the Target_Language choice (10.3) and the
    /// Write_Request carries the selected `target` tag (11.4).
    public var usesTargetLanguage: Bool {
        switch self {
        case .translate: return true
        case .rewrite, .summarize, .tone: return false
        }
    }
}

/// Tone: the Write_Request `tone` value for Rewrite and Change Tone (§6.4). `allCases` order:
/// Polite, Formal, Friendly, Concise.
public enum Tone: String, CaseIterable {
    case polite, formal, friendly, concise

    /// "Polite" is selected by default (10.2).
    public static let defaultTone: Tone = .polite

    /// The label shown in the Tone choice.
    public var displayName: String {
        switch self {
        case .polite: return Copy.tonePolite
        case .formal: return Copy.toneFormal
        case .friendly: return Copy.toneFriendly
        case .concise: return Copy.toneConcise
        }
    }
}

/// Target_Language: a translation target, shown by its English name and sent as its BCP 47 tag
/// (§6.4). The seven constants below are the only values; `allCases` lists them with English first.
public struct TargetLanguage: Equatable, CaseIterable {
    /// The BCP 47 tag sent as the Write_Request `target` for Translate (11.4).
    public let tag: String
    /// The English name shown in the Target_Language choice.
    public let displayName: String

    private init(tag: String, displayName: String) {
        self.tag = tag
        self.displayName = displayName
    }

    public static let english = TargetLanguage(tag: "en-US", displayName: Copy.languageEnglish)
    public static let spanish = TargetLanguage(tag: "es", displayName: Copy.languageSpanish)
    public static let chineseSimplified = TargetLanguage(tag: "zh-Hans", displayName: Copy.languageChineseSimplified)
    public static let tagalog = TargetLanguage(tag: "tl", displayName: Copy.languageTagalog)
    public static let vietnamese = TargetLanguage(tag: "vi", displayName: Copy.languageVietnamese)
    public static let korean = TargetLanguage(tag: "ko", displayName: Copy.languageKorean)
    public static let french = TargetLanguage(tag: "fr", displayName: Copy.languageFrench)

    /// Every Target_Language in the order the Write_Screen shows them, English first.
    public static let allCases: [TargetLanguage] = [
        .english, .spanish, .chineseSimplified, .tagalog, .vietnamese, .korean, .french
    ]

    /// English (`en-US`) is selected by default (10.3), matching the §6.4 `target` default.
    public static let defaultLanguage: TargetLanguage = .english
}

/// Body of `POST /v1/write` (§6.4) with exactly the keys `text`, `op`, `tone`, `target`, and
/// `locale`. `tone` and `target` are encoded as JSON `null` when nil instead of being omitted,
/// and there is no `clientNow` or `timeZone` key (11.5).
public struct WriteRequest: Encodable, Equatable {
    /// The input trimmed of leading and trailing whitespace (11.2).
    public let text: String
    /// The Write_Operation raw value (11.2).
    public let op: String
    /// The selected Tone raw value for "rewrite" and "tone"; nil for "summarize" and "translate" (11.3).
    public let tone: String?
    /// The selected Target_Language tag for "translate"; nil for every other operation (11.4).
    public let target: String?
    /// `"en-US"` (11.2, §3).
    public let locale: String

    /// The Write_Request for the Write_Screen selection (11.2–11.4). The screen passes its current
    /// Tone and Target_Language even while their choice is hidden; `op` decides which are sent.
    /// The screen rejects empty or over-long text before calling this (10.5, 10.6), so `text` is
    /// only trimmed here, never clipped. Outside LazarusKit this is the only way to build a request.
    public static func make(op: WriteOperation, tone: Tone, target: TargetLanguage, text: String) -> WriteRequest {
        return WriteRequest(text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                            op: op.rawValue,
                            tone: op.usesTone ? tone.rawValue : nil,
                            target: op.usesTargetLanguage ? target.tag : nil,
                            locale: "en-US")
    }

    private enum CodingKeys: String, CodingKey {
        case text, op, tone, target, locale
    }

    // Synthesized Encodable uses encodeIfPresent for optionals, which would omit `tone` and `target`.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(text, forKey: .text)
        try container.encode(op, forKey: .op)
        if let tone = tone {
            try container.encode(tone, forKey: .tone)
        } else {
            try container.encodeNil(forKey: .tone)
        }
        if let target = target {
            try container.encode(target, forKey: .target)
        } else {
            try container.encodeNil(forKey: .target)
        }
        try container.encode(locale, forKey: .locale)
    }
}

/// A validated Write_Response (§6.4). `result` is kept exactly as received, including any URL text
/// or Markdown characters that come from the user's own text (11.9).
public struct WriteResponse: Equatable {
    public let requestId: String
    public let source: Source
    /// Plain text with paragraphs separated by `\n\n` (§6.4, 12.1).
    public let result: String

    public init(requestId: String, source: Source, result: String) {
        self.requestId = requestId
        self.source = source
        self.result = result
    }
}

/// What the Write_Validator returns for raw `/v1/write` bytes (11.6).
public enum WriteValidationResult: Equatable {
    /// A validated Write_Response with every field value unchanged (11.9, 11.10).
    case ok(WriteResponse)
    /// The Write_Unknown_Result: the Write_Result_Card shows `Copy.writeUnknownMessage` with a Retry
    /// control and no Copy control (12.7). `/v1/write` has no server fallback text (§8), so this case
    /// carries no response.
    case unknown
}
