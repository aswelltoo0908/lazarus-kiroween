// V6 Unified Omnibar `/v1/turn` request builder, defensive JSON parser, and offline fixture engine.
// Strict iOS 12.0 Foundation subset: URLSession via APIClient, JSONSerialization, no iOS 13+ APIs.
import Foundation

public enum TurnReplyKind: String, Equatable {
    case photo
    case writing
    case answer
}

public struct TurnObservation: Equatable {
    public let kind: Kind
    public let title: String
    public let keyPoints: [String]
    public let sentences: [String]
    public let risk: Risk?

    public init(kind: Kind,
                title: String,
                keyPoints: [String],
                sentences: [String],
                risk: Risk?) {
        self.kind = kind
        self.title = title
        self.keyPoints = keyPoints
        self.sentences = sentences
        self.risk = risk
    }
}

public struct TurnSuccess: Equatable {
    public let requestId: String
    public let source: Source
    public let kind: TurnReplyKind
    // Writing reply
    public let writingResult: String?
    // Photo / Answer reply
    public let photoObservation: TurnObservation?
    public let contextObservation: TurnObservation?
    public let sentences: [String]
    public let action: ActionItem?
    public let needsClarification: NeedsClarification?
    // Raw opaque JSON dictionary serialized back to `/v1/turn` on the next turn
    public let rawContextJSON: Data

    public var spokenText: String {
        if kind == .writing, let res = writingResult {
            return res
        }
        return sentences.joined(separator: " ")
    }
}

public enum TurnServiceResult {
    case success(TurnSuccess)
    case failure(message: String, retryable: Bool, statusOffline: Bool, statusDegraded: Bool)
}

public final class TurnService {

    private let apiClient: APIClient
    private let tokenStore: TokenStore

    public init(apiClient: APIClient, tokenStore: TokenStore) {
        self.apiClient = apiClient
        self.tokenStore = tokenStore
    }

    public var hasJudgeCode: Bool {
        return tokenStore.hasJudgeCode
    }

    /// Sends a unified turn in `.live` mode (`POST <baseURL>/v1/turn`) or resolves locally in `.fixture` mode.
    public func sendTurn(text: String,
                         imageJPEG: Data?,
                         presetKey: String?,
                         hint: String?,
                         targetLanguage: String?,
                         contextData: Data?,
                         mode: AppMode,
                         scenario: FixtureScenario,
                         baseURL: URL?,
                         now: Date = Date(),
                         timeZone: TimeZone = .current,
                         completion: @escaping (TurnServiceResult) -> Void) {
        let trimmedText = ClippedText.clip(text.trimmingCharacters(in: .whitespacesAndNewlines), limit: 4000)

        guard mode == .live, let url = baseURL else {
            let simulated = TurnService.makeOfflineTurn(
                text: trimmedText,
                hasImage: imageJPEG != nil,
                presetKey: presetKey,
                hint: hint,
                targetLanguage: targetLanguage,
                contextData: contextData,
                scenario: scenario,
                now: now,
                timeZone: timeZone
            )
            DispatchQueue.main.async {
                completion(.success(simulated))
            }
            return
        }

        var payload: [String: Any] = [
            "text": trimmedText,
            "locale": "en-US",
            "clientNow": APIClient.clientNowString(now, timeZone: timeZone),
            "timeZone": timeZone.identifier
        ]
        if let jpeg = imageJPEG {
            payload["imageBase64"] = jpeg.base64EncodedString()
        }
        if let hint = hint, !hint.isEmpty {
            payload["hint"] = hint
            if hint == "translate", let target = targetLanguage?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty {
                payload["target"] = ClippedText.clip(target, limit: 60)
            }
        } else {
            payload["hint"] = NSNull()
        }

        if let contextData = contextData,
           let ctxObj = (try? JSONSerialization.jsonObject(with: contextData, options: [])) as? [String: Any] {
            payload["context"] = ctxObj
        } else {
            payload["context"] = NSNull()
        }

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            DispatchQueue.main.async {
                completion(.failure(message: Copy.genericError, retryable: false, statusOffline: false, statusDegraded: false))
            }
            return
        }

        let token = tokenStore.bearerToken()
        apiClient.turn(baseURL: url, bodyData: bodyData, bearerToken: token) { [weak self] outcome in
            guard let self = self else { return }
            switch outcome {
            case .success(let data):
                if let parsed = TurnService.parseTurnResponse(data) {
                    completion(.success(parsed))
                } else {
                    completion(.failure(message: "The response was incomplete.", retryable: true, statusOffline: false, statusDegraded: false))
                }
            default:
                let hasJudge = self.tokenStore.hasJudgeCode
                let presentation = ResultPresentation.failure(for: outcome, hasJudgeCode: hasJudge)
                let msg = presentation?.message ?? "Could not send your message."
                var isRetryable = false
                var isOffline = false
                var isDegraded = false
                switch outcome {
                case .retryable(let kind):
                    isRetryable = true
                    isOffline = (kind == .network)
                    isDegraded = (kind == .server)
                case .rateLimited:
                    isRetryable = true
                default:
                    break
                }
                completion(.failure(message: msg, retryable: isRetryable, statusOffline: isOffline, statusDegraded: isDegraded))
            }
        }
    }

    // MARK: - Context Mutation Helpers (IOS-OMNIBAR-PROMPT §3 & §4)

    /// Clears `context.action` and `context.actionDate` after EventKit finishes saving on device.
    public static func clearingSavedAction(in contextData: Data?) -> Data? {
        guard let data = contextData,
              var obj = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
            return contextData
        }
        obj["action"] = NSNull()
        obj["actionDate"] = NSNull()
        return try? JSONSerialization.data(withJSONObject: obj, options: [])
    }

    /// Updates `context.action` and `context.actionDate` when the user taps an inline AM/PM clarification chip.
    public static func applyingClarificationChoice(_ option: ClarificationOption,
                                                   to currentAction: ActionItem,
                                                   in contextData: Data?,
                                                   timeZone: TimeZone = .current) -> (updatedAction: ActionItem, updatedContext: Data?, actionDate: String?) {
        var newTimes = currentAction.times
        var resolvedDate: String?
        if let parsedDate = ActionParser.parseISO8601(option.start) {
            let dayFmt = DateFormatter()
            dayFmt.calendar = Calendar(identifier: .gregorian)
            dayFmt.locale = Locale(identifier: "en_US_POSIX")
            dayFmt.timeZone = timeZone
            dayFmt.dateFormat = "yyyy-MM-dd"
            resolvedDate = dayFmt.string(from: parsedDate)

            if let rec = currentAction.recurrence, rec != .none {
                let hmFmt = DateFormatter()
                hmFmt.calendar = Calendar(identifier: .gregorian)
                hmFmt.locale = Locale(identifier: "en_US_POSIX")
                hmFmt.timeZone = timeZone
                hmFmt.dateFormat = "HH:mm"
                newTimes = [hmFmt.string(from: parsedDate)]
            }
        }

        let updatedAction = ActionItem(
            type: currentAction.type,
            title: currentAction.title,
            start: option.start,
            recurrence: currentAction.recurrence,
            times: newTimes,
            days: currentAction.days
        )

        guard let data = contextData,
              var obj = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
            return (updatedAction, contextData, resolvedDate)
        }
        obj["action"] = encodeActionJSON(updatedAction)
        if let resolvedDate = resolvedDate {
            obj["actionDate"] = resolvedDate
        }
        let newData = try? JSONSerialization.data(withJSONObject: obj, options: [])
        return (updatedAction, newData, resolvedDate)
    }

    public static func actionDateString(in contextData: Data?) -> String? {
        guard let data = contextData,
              let obj = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any],
              let day = ActionParser.string(obj["actionDate"]), !day.isEmpty else {
            return nil
        }
        return day
    }

    public static func parseISO8601(_ s: String) -> Date? {
        return ActionParser.parseISO8601(s)
    }

    // MARK: - Response Parser

    public static func parseTurnResponse(_ data: Data) -> TurnSuccess? {
        guard let root = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any],
              let kindStr = ActionParser.string(root["kind"]),
              let kind = TurnReplyKind(rawValue: kindStr),
              let replyObj = root["reply"] as? [String: Any],
              let contextObj = root["context"] as? [String: Any],
              let rawContextData = try? JSONSerialization.data(withJSONObject: contextObj, options: []) else {
            return nil
        }

        let requestId = ActionParser.string(root["requestId"]) ?? ("req_" + UUID().uuidString)
        let sourceStr = ActionParser.string(root["source"]) ?? "live"
        let source = Source(rawValue: sourceStr) ?? .live
        let contextPhoto = parseObservation(contextObj["photo"] as? [String: Any])

        switch kind {
        case .writing:
            guard let resultText = ActionParser.string(replyObj["result"]),
                  !resultText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return TurnSuccess(
                requestId: requestId,
                source: source,
                kind: .writing,
                writingResult: resultText,
                photoObservation: nil,
                contextObservation: contextPhoto,
                sentences: [],
                action: nil,
                needsClarification: nil,
                rawContextJSON: rawContextData
            )

        case .photo:
            guard let obs = parseObservation(replyObj) else { return nil }
            let action = parseOptionalAction(replyObj["action"])
            let clarification = parseOptionalClarification(replyObj["needsClarification"])
            return TurnSuccess(
                requestId: requestId,
                source: source,
                kind: .photo,
                writingResult: nil,
                photoObservation: obs,
                contextObservation: contextPhoto ?? obs,
                sentences: obs.sentences,
                action: action,
                needsClarification: clarification,
                rawContextJSON: rawContextData
            )

        case .answer:
            guard let rawSentences = replyObj["sentences"] as? [Any], !rawSentences.isEmpty else {
                return nil
            }
            var sentences: [String] = []
            for item in rawSentences {
                if let s = ActionParser.string(item), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    sentences.append(s)
                }
            }
            guard !sentences.isEmpty else { return nil }
            let action = parseOptionalAction(replyObj["action"])
            let clarification = parseOptionalClarification(replyObj["needsClarification"])
            return TurnSuccess(
                requestId: requestId,
                source: source,
                kind: .answer,
                writingResult: nil,
                photoObservation: nil,
                contextObservation: contextPhoto,
                sentences: sentences,
                action: action,
                needsClarification: clarification,
                rawContextJSON: rawContextData
            )
        }
    }

    private static func parseObservation(_ dict: [String: Any]?) -> TurnObservation? {
        guard let dict = dict,
              let kindStr = ActionParser.string(dict["kind"]),
              let kind = Kind(rawValue: kindStr),
              let title = ActionParser.string(dict["title"]) else {
            return nil
        }
        let keyPoints = (dict["keyPoints"] as? [Any])?.compactMap { ActionParser.string($0) } ?? []
        let sentences = (dict["sentences"] as? [Any])?.compactMap { ActionParser.string($0) } ?? []
        var risk: Risk?
        if let riskObj = dict["risk"] as? [String: Any],
           let lvlStr = ActionParser.string(riskObj["level"]),
           let lvl = RiskLevel(rawValue: lvlStr),
           let catStr = ActionParser.string(riskObj["category"]),
           let cat = RiskCategory(rawValue: catStr),
           let advice = ActionParser.string(riskObj["advice"]) {
            risk = Risk(level: lvl, category: cat, advice: advice)
        }
        return TurnObservation(kind: kind, title: title, keyPoints: keyPoints, sentences: sentences, risk: risk)
    }

    private static func parseOptionalAction(_ raw: Any?) -> ActionItem? {
        guard let raw = raw else { return nil }
        if case .action(let item) = ActionParser.parseAction(raw) {
            return item
        }
        return nil
    }

    private static func parseOptionalClarification(_ raw: Any?) -> NeedsClarification? {
        guard let raw = raw else { return nil }
        if case .clarification(let clar) = ActionParser.parseClarification(raw) {
            return clar
        }
        return nil
    }

    private static func encodeActionJSON(_ action: ActionItem) -> [String: Any] {
        return [
            "type": action.type.rawValue,
            "title": action.title,
            "start": action.start ?? NSNull(),
            "recurrence": action.recurrence?.rawValue ?? NSNull(),
            "times": action.times ?? NSNull(),
            "days": action.days?.map { $0.rawValue } ?? NSNull()
        ]
    }

    // MARK: - Offline V6 Fixture Mirror (matches backend/src/mock-turn.ts)

    private static func makeOfflineTurn(text: String,
                                        hasImage: Bool,
                                        presetKey: String?,
                                        hint: String?,
                                        targetLanguage: String?,
                                        contextData: Data?,
                                        scenario: FixtureScenario,
                                        now: Date,
                                        timeZone: TimeZone) -> TurnSuccess {
        var ctxObj: [String: Any] = [
            "history": [],
            "photo": NSNull(),
            "draft": NSNull(),
            "action": NSNull(),
            "actionDate": NSNull()
        ]
        if let data = contextData,
           let parsed = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] {
            ctxObj = parsed
        }

        let lower = text.lowercased()
        let reqId = "req_fixture_" + UUID().uuidString.prefix(8)

        if hasImage {
            let obs = fixtureObservation(for: presetKey, scenario: scenario)
            ctxObj["photo"] = [
                "kind": obs.kind.rawValue,
                "title": obs.title,
                "keyPoints": obs.keyPoints,
                "sentences": obs.sentences,
                "risk": obs.risk.map { ["level": $0.level.rawValue, "category": $0.category.rawValue, "advice": $0.advice] } ?? NSNull()
            ]
            appendHistory(&ctxObj, user: text.isEmpty ? "[Attached photo]" : text, assistant: ([obs.title] + obs.sentences).joined(separator: " "))
            let ctxData = (try? JSONSerialization.data(withJSONObject: ctxObj, options: [])) ?? Data()
            return TurnSuccess(
                requestId: String(reqId),
                source: .fixture,
                kind: .photo,
                writingResult: nil,
                photoObservation: obs,
                contextObservation: obs,
                sentences: obs.sentences,
                action: nil,
                needsClarification: nil,
                rawContextJSON: ctxData
            )
        }

        let savedPhoto = parseObservation(ctxObj["photo"] as? [String: Any])

        // Follow-up email draft from lecture sheet
        if (lower.contains("email") || lower.contains("professor") || lower.contains("draft")) && savedPhoto?.kind == .flyer {
            let draft = "Dear Professor,\n\nCould you clarify what you expect in the annotations for the two sources in our field report? I want to make sure I include the right information.\n\nThank you."
            ctxObj["draft"] = draft
            appendHistory(&ctxObj, user: text, assistant: draft)
            let ctxData = (try? JSONSerialization.data(withJSONObject: ctxObj, options: [])) ?? Data()
            return TurnSuccess(requestId: String(reqId), source: .fixture, kind: .writing, writingResult: draft, photoObservation: nil, contextObservation: savedPhoto, sentences: [], action: nil, needsClarification: nil, rawContextJSON: ctxData)
        }

        if (lower.contains("shorten") || lower.contains("shorter") || lower.contains("concise")),
           let prevDraft = ActionParser.string(ctxObj["draft"]), !prevDraft.isEmpty {
            let shorter = "Dear Professor,\n\nWhat should the annotations for our two sources include?\n\nThank you."
            ctxObj["draft"] = shorter
            appendHistory(&ctxObj, user: text, assistant: shorter)
            let ctxData = (try? JSONSerialization.data(withJSONObject: ctxObj, options: [])) ?? Data()
            return TurnSuccess(requestId: String(reqId), source: .fixture, kind: .writing, writingResult: shorter, photoObservation: nil, contextObservation: savedPhoto, sentences: [], action: nil, needsClarification: nil, rawContextJSON: ctxData)
        }

        // Writing mode / translate
        if hint == "translate" || lower.contains("translate") {
            let lang = (targetLanguage ?? "").lowercased()
            let translated = lang.contains("spanish") ? "La biblioteca cierra a las cinco." : "La biblioth\u{00E8}que ferme \u{00E0} cinq heures."
            ctxObj["draft"] = translated
            appendHistory(&ctxObj, user: text, assistant: translated)
            let ctxData = (try? JSONSerialization.data(withJSONObject: ctxObj, options: [])) ?? Data()
            return TurnSuccess(requestId: String(reqId), source: .fixture, kind: .writing, writingResult: translated, photoObservation: nil, contextObservation: savedPhoto, sentences: [], action: nil, needsClarification: nil, rawContextJSON: ctxData)
        }

        if let hint = hint, ["tone", "rewrite", "summarize"].contains(hint) {
            let polished = "Dear Professor,\n\nCould I please have a short extension on the assignment? I appreciate your time and consideration.\n\nThank you."
            ctxObj["draft"] = polished
            appendHistory(&ctxObj, user: text, assistant: polished)
            let ctxData = (try? JSONSerialization.data(withJSONObject: ctxObj, options: [])) ?? Data()
            return TurnSuccess(requestId: String(reqId), source: .fixture, kind: .writing, writingResult: polished, photoObservation: nil, contextObservation: savedPhoto, sentences: [], action: nil, needsClarification: nil, rawContextJSON: ctxData)
        }

        // Calendar event
        if lower.contains("calendar") || lower.contains("schedule") {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = timeZone
            let baseDay = cal.date(byAdding: .day, value: 1, to: now) ?? now
            var comps = cal.dateComponents([.year, .month, .day], from: baseDay)
            comps.hour = 15; comps.minute = 0; comps.second = 0
            let startDate = cal.date(from: comps) ?? baseDay
            let startISO = APIClient.clientNowString(startDate, timeZone: timeZone)
            let dayFmt = DateFormatter()
            dayFmt.calendar = cal; dayFmt.locale = Locale(identifier: "en_US_POSIX"); dayFmt.timeZone = timeZone
            dayFmt.dateFormat = "yyyy-MM-dd"
            let dayStr = dayFmt.string(from: startDate)

            let item = ActionItem(type: .event, title: "Team study session", start: startISO, recurrence: Recurrence.none, times: nil, days: nil)
            ctxObj["action"] = encodeActionJSON(item)
            ctxObj["actionDate"] = dayStr
            let sents = ["Your calendar event draft is ready to review."]
            appendHistory(&ctxObj, user: text, assistant: sents[0])
            let ctxData = (try? JSONSerialization.data(withJSONObject: ctxObj, options: [])) ?? Data()
            return TurnSuccess(requestId: String(reqId), source: .fixture, kind: .answer, writingResult: nil, photoObservation: nil, contextObservation: savedPhoto, sentences: sents, action: item, needsClarification: nil, rawContextJSON: ctxData)
        }

        // Ambiguous 8:00 AM/PM reminder guard
        if lower.contains("remind") || hint == "reminder" {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = timeZone
            let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now
            var amComps = cal.dateComponents([.year, .month, .day], from: tomorrow)
            amComps.hour = 8; amComps.minute = 0; amComps.second = 0
            var pmComps = amComps
            pmComps.hour = 20
            let amISO = APIClient.clientNowString(cal.date(from: amComps) ?? tomorrow, timeZone: timeZone)
            let pmISO = APIClient.clientNowString(cal.date(from: pmComps) ?? tomorrow, timeZone: timeZone)

            let title = savedPhoto?.kind == .bill ? "Pay utility bill" : "Daily reminder"
            let item = ActionItem(type: .reminder, title: title, start: nil, recurrence: .daily, times: nil, days: nil)
            let clar = NeedsClarification(options: [
                ClarificationOption(label: "8:00 AM", start: amISO),
                ClarificationOption(label: "8:00 PM", start: pmISO)
            ])
            ctxObj["action"] = encodeActionJSON(item)
            ctxObj["actionDate"] = NSNull()
            let sents = ["Do you mean 8:00 in the morning or in the evening?"]
            appendHistory(&ctxObj, user: text, assistant: sents[0])
            let ctxData = (try? JSONSerialization.data(withJSONObject: ctxObj, options: [])) ?? Data()
            return TurnSuccess(requestId: String(reqId), source: .fixture, kind: .answer, writingResult: nil, photoObservation: nil, contextObservation: savedPhoto, sentences: sents, action: item, needsClarification: clar, rawContextJSON: ctxData)
        }

        let replyLine: String
        if lower.contains("1 gb") || lower.contains("low memory") {
            replyLine = "Even a small photo file can expand into millions of pixels and use up an older phone's memory."
        } else if lower.contains("how does lazarus avoid that") {
            replyLine = "Lazarus sends a smaller JPEG and asks the server to analyze it, so the phone does less work."
        } else {
            replyLine = "Offline mode uses sample conversations. Switch to Live Backend in Settings to ask open-ended questions."
        }
        appendHistory(&ctxObj, user: text, assistant: replyLine)
        let ctxData = (try? JSONSerialization.data(withJSONObject: ctxObj, options: [])) ?? Data()
        return TurnSuccess(requestId: String(reqId), source: .fixture, kind: .answer, writingResult: nil, photoObservation: nil, contextObservation: savedPhoto, sentences: [replyLine], action: nil, needsClarification: nil, rawContextJSON: ctxData)
    }

    private static func fixtureObservation(for presetKey: String?, scenario: FixtureScenario) -> TurnObservation {
        switch presetKey {
        case "lecture"?:
            return TurnObservation(
                kind: .flyer,
                title: "Field Report Submission Sheet",
                keyPoints: [
                    "Submit a two-page PDF on Canvas by Friday at 5:00 PM.",
                    "Include two annotated sources from peer-reviewed readings.",
                    "Late submissions lose 10% per day without prior approval."
                ],
                sentences: ["Submit your two-page field report PDF with two annotated sources on Canvas by Friday at 5 PM."],
                risk: Risk(level: .low, category: .other, advice: "Standard course handout with no payment or login links.")
            )
        case "bill"?:
            return TurnObservation(
                kind: .bill,
                title: "Metro Electric Utility Statement",
                keyPoints: [
                    "Amount due: $84.50",
                    "Due date: December 18, 2026",
                    "Account ending in 4419"
                ],
                sentences: ["Your Metro Electric balance of $84.50 is due on December 18, 2026."],
                risk: Risk(level: .low, category: .other, advice: "Pay only through your verified utility account or phone number on your card.")
            )
        case "menu"?:
            return parseFixtureData(Fixtures.foreignMenu)
        case "pill"?:
            return parseFixtureData(Fixtures.amoxicillin)
        case "usps"?:
            return parseFixtureData(Fixtures.uspsScam)
        default:
            switch scenario {
            case .amoxicillin:
                return parseFixtureData(Fixtures.amoxicillin)
            case .foreignMenu:
                return parseFixtureData(Fixtures.foreignMenu)
            default:
                return parseFixtureData(Fixtures.uspsScam)
            }
        }
    }

    private static func parseFixtureData(_ data: Data) -> TurnObservation {
        if let dict = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any],
           let obs = parseObservation(dict) {
            return obs
        }
        return TurnObservation(
            kind: .message,
            title: "Text claiming to be from USPS",
            keyPoints: ["Says a package is held for an unpaid fee", "Asks you to tap a link to pay"],
            sentences: ["This text shows common signs of a delivery scam. Forward it to 7726."],
            risk: Risk(level: .high, category: .delivery, advice: "Forward the text to 7726, then report it at ReportFraud.ftc.gov.")
        )
    }

    private static func appendHistory(_ ctxObj: inout [String: Any], user: String, assistant: String) {
        var items = (ctxObj["history"] as? [[String: Any]]) ?? []
        items.append(["role": "user", "text": String(user.prefix(1000))])
        items.append(["role": "assistant", "text": String(assistant.prefix(1000))])
        if items.count > 6 {
            items = Array(items.suffix(6))
        }
        ctxObj["history"] = items
    }
}
