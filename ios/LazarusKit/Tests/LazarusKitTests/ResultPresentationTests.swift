// Unit tests for Copy and ResultPresentation (task 7.2).
// Requirements 7.11, 7.12, 8.6, 9.1, 9.4, 9.5, 10.1–10.10, 11.2, 14.4.
// Expected strings are typed from requirements.md, not read from Copy, so copy drift fails here.
import Foundation
import XCTest
@testable import LazarusKit

final class ResultPresentationTests: XCTestCase {

    private let highReportLine = "If this came as a text, forward it to 7726, then report it at ReportFraud.ftc.gov."
    private let lowNote = "Low risk is not a guarantee."

    // MARK: - Helpers

    private func risk(_ level: RiskLevel, advice: String = "Do not tap the link in the message.") -> Risk {
        return Risk(level: level, category: .delivery, advice: advice)
    }

    private func action(type: ActionType = .reminder,
                        title: String = "Take Amoxicillin 500 mg",
                        recurrence: Recurrence?,
                        times: [String]?) -> ActionItem {
        return ActionItem(type: type, title: title, start: nil, recurrence: recurrence, times: times, days: nil)
    }

    private func response(sentences: [String], risk: Risk?) -> ExplainResponse {
        return ExplainResponse(requestId: "req_test_1",
                               source: .fixture,
                               kind: .message,
                               title: "Fake delivery text",
                               keyPoints: ["Asks you to pay a fee"],
                               sentences: sentences,
                               action: nil,
                               needsClarification: nil,
                               risk: risk)
    }

    private var allOutcomes: [APIOutcome] {
        return [.success(Data()), .retryable(.network), .retryable(.server),
                .rateLimited(retryAfter: 30), .rateLimited(retryAfter: nil),
                .quotaExceeded, .globalCapReached, .payloadTooLarge, .unauthorized, .genericError]
    }

    // MARK: - Privacy_Copy (3.1, 12.2)

    func testPrivacyCopyExactText() {
        XCTAssertEqual(Copy.privacy,
                       "Lazarus only reads or uploads when you tap. Our server never stores your text or photos.")
    }

    // MARK: - Risk labels (9.1)

    func testRiskLabelForEachLevel() {
        XCTAssertEqual(ResultPresentation.riskLabel(.high), "High risk")
        XCTAssertEqual(ResultPresentation.riskLabel(.medium), "Medium risk")
        XCTAssertEqual(ResultPresentation.riskLabel(.low), "Low risk")
        XCTAssertEqual(ResultPresentation.riskLabel(.unknown), "Unknown")
    }

    // MARK: - Extra banner line (9.4, 9.5)

    func testHighAdviceLacking7726GetsReportLine() {
        let r = risk(.high, advice: "Report it at ReportFraud.ftc.gov.")
        XCTAssertEqual(ResultPresentation.riskExtraLine(for: r), highReportLine)
    }

    func testHighAdviceLackingReportFraudGetsReportLine() {
        let r = risk(.high, advice: "Forward the text to 7726.")
        XCTAssertEqual(ResultPresentation.riskExtraLine(for: r), highReportLine)
    }

    func testHighAdviceLackingBothGetsReportLine() {
        let r = risk(.high, advice: "Do not tap the link in the message.")
        XCTAssertEqual(ResultPresentation.riskExtraLine(for: r), highReportLine)
    }

    func testHighAdviceWithBothHasNoExtraLine() {
        let r = risk(.high, advice: "Forward the text to 7726. Report it at ReportFraud.ftc.gov.")
        XCTAssertNil(ResultPresentation.riskExtraLine(for: r))
    }

    func testMediumAndUnknownHaveNoExtraLine() {
        XCTAssertNil(ResultPresentation.riskExtraLine(for: risk(.medium)))
        XCTAssertNil(ResultPresentation.riskExtraLine(for: risk(.unknown)))
    }

    func testLowGetsNotAGuaranteeLine() {
        XCTAssertEqual(ResultPresentation.riskExtraLine(for: risk(.low)), lowNote)
        let withBoth = risk(.low, advice: "Forward the text to 7726. Report it at ReportFraud.ftc.gov.")
        XCTAssertEqual(ResultPresentation.riskExtraLine(for: withBoth), lowNote)
    }

    // MARK: - Action summary (7.11)

    func testActionSummaryRequirementExample() {
        let a = action(recurrence: .daily, times: nil)
        XCTAssertEqual(ResultPresentation.actionSummary(a),
                       "Suggested reminder: Take Amoxicillin 500 mg, daily, times not printed")
    }

    func testActionSummaryEventPrefix() {
        let a = action(type: .event, title: "Pharmacy pickup", recurrence: Recurrence.none, times: ["14:30"])
        XCTAssertEqual(ResultPresentation.actionSummary(a), "Suggested event: Pharmacy pickup, one time, 14:30")
    }

    func testActionSummaryEachRecurrence() {
        XCTAssertEqual(ResultPresentation.actionSummary(action(recurrence: .daily, times: ["08:00"])),
                       "Suggested reminder: Take Amoxicillin 500 mg, daily, 08:00")
        XCTAssertEqual(ResultPresentation.actionSummary(action(recurrence: .weekly, times: ["08:00"])),
                       "Suggested reminder: Take Amoxicillin 500 mg, weekly, 08:00")
        XCTAssertEqual(ResultPresentation.actionSummary(action(recurrence: Recurrence.none, times: ["08:00"])),
                       "Suggested reminder: Take Amoxicillin 500 mg, one time, 08:00")
        XCTAssertEqual(ResultPresentation.actionSummary(action(recurrence: nil, times: ["08:00"])),
                       "Suggested reminder: Take Amoxicillin 500 mg, repeat not printed, 08:00")
    }

    func testActionSummaryTimesJoinedWithAnd() {
        XCTAssertEqual(ResultPresentation.actionSummary(action(recurrence: .daily, times: ["08:00", "20:00"])),
                       "Suggested reminder: Take Amoxicillin 500 mg, daily, 08:00 and 20:00")
        XCTAssertEqual(ResultPresentation.actionSummary(action(recurrence: .daily,
                                                               times: ["08:00", "14:00", "20:00"])),
                       "Suggested reminder: Take Amoxicillin 500 mg, daily, 08:00 and 14:00 and 20:00")
    }

    func testActionSummaryNilAndEmptyTimesAreNotPrinted() {
        XCTAssertEqual(ResultPresentation.actionSummary(action(recurrence: nil, times: nil)),
                       "Suggested reminder: Take Amoxicillin 500 mg, repeat not printed, times not printed")
        XCTAssertEqual(ResultPresentation.actionSummary(action(recurrence: .daily, times: [])),
                       "Suggested reminder: Take Amoxicillin 500 mg, daily, times not printed")
    }

    // MARK: - Clarification (7.12)

    func testClarificationRequirementExample() {
        let c = NeedsClarification(options: [
            ClarificationOption(label: "8:00 AM", start: "2026-12-03T08:00:00-05:00"),
            ClarificationOption(label: "8:00 PM", start: "2026-12-03T20:00:00-05:00")
        ])
        XCTAssertEqual(ResultPresentation.clarificationText(c), "Time not clear: 8:00 AM or 8:00 PM")
    }

    func testClarificationSingleOption() {
        let c = NeedsClarification(options: [ClarificationOption(label: "8:00 AM", start: "2026-12-03T08:00:00Z")])
        XCTAssertEqual(ResultPresentation.clarificationText(c), "Time not clear: 8:00 AM")
    }

    // MARK: - Utterances (11.2)

    func testUtterancesHighWithExtraLineThenSentencesInOrder() {
        let r = risk(.high, advice: "Do not tap the link in the message.")
        let resp = response(sentences: ["First sentence.", "Second sentence.", "Third sentence."], risk: r)
        XCTAssertEqual(ResultPresentation.utterances(for: resp),
                       ["High risk", highReportLine, "First sentence.", "Second sentence.", "Third sentence."])
    }

    func testUtterancesHighWithBothInAdviceHasNoExtraLine() {
        let r = risk(.high, advice: "Forward the text to 7726. Report it at ReportFraud.ftc.gov.")
        let resp = response(sentences: ["First sentence.", "Second sentence."], risk: r)
        XCTAssertEqual(ResultPresentation.utterances(for: resp),
                       ["High risk", "First sentence.", "Second sentence."])
    }

    func testUtterancesLowIncludesNote() {
        let resp = response(sentences: ["Only sentence."], risk: risk(.low))
        XCTAssertEqual(ResultPresentation.utterances(for: resp), ["Low risk", lowNote, "Only sentence."])
    }

    func testUtterancesMediumHasLabelOnlyThenSentences() {
        let resp = response(sentences: ["Only sentence."], risk: risk(.medium))
        XCTAssertEqual(ResultPresentation.utterances(for: resp), ["Medium risk", "Only sentence."])
    }

    func testUtterancesWithoutRiskAreOnlySentences() {
        let resp = response(sentences: ["First sentence.", "Second sentence."], risk: nil)
        XCTAssertEqual(ResultPresentation.utterances(for: resp), ["First sentence.", "Second sentence."])
    }

    func testUtterancesDoNotSpeakAdvice() {
        let advice = "Do not tap the link in the message."
        let resp = response(sentences: ["Only sentence."], risk: risk(.high, advice: advice))
        XCTAssertFalse(ResultPresentation.utterances(for: resp).contains(advice))
    }

    // MARK: - Failure table (10.1–10.10)

    private func assertFailure(_ outcome: APIOutcome,
                               hasJudgeCode: Bool,
                               message: String,
                               retry: Bool,
                               disabled: Int?,
                               chooseAgain: Bool,
                               file: StaticString = #file,
                               line: UInt = #line) {
        guard let f = ResultPresentation.failure(for: outcome, hasJudgeCode: hasJudgeCode) else {
            XCTFail("Expected a failure presentation for \(outcome)", file: file, line: line)
            return
        }
        XCTAssertEqual(f.message, message, file: file, line: line)
        XCTAssertEqual(f.offersRetry, retry, file: file, line: line)
        XCTAssertEqual(f.retryDisabledSeconds, disabled, file: file, line: line)
        XCTAssertEqual(f.offersChooseAgain, chooseAgain, file: file, line: line)
    }

    func testSuccessIsNotAFailure() {
        XCTAssertNil(ResultPresentation.failure(for: .success(Data()), hasJudgeCode: false))
        XCTAssertNil(ResultPresentation.failure(for: .success(Data("{}".utf8)), hasJudgeCode: true))
    }

    func testOutcomeMessageTable() {
        for judge in [false, true] {
            assertFailure(.retryable(.network), hasJudgeCode: judge,
                          message: "Could not reach Lazarus. Check your connection and tap Retry.",
                          retry: true, disabled: nil, chooseAgain: false)
            assertFailure(.retryable(.server), hasJudgeCode: judge,
                          message: "Lazarus is having trouble right now. Tap Retry to try again.",
                          retry: true, disabled: nil, chooseAgain: false)
            assertFailure(.rateLimited(retryAfter: 30), hasJudgeCode: judge,
                          message: "Too many checks in a short time. Please wait, then tap Retry.",
                          retry: true, disabled: 30, chooseAgain: false)
            assertFailure(.rateLimited(retryAfter: nil), hasJudgeCode: judge,
                          message: "Too many checks in a short time. Please wait, then tap Retry.",
                          retry: true, disabled: nil, chooseAgain: false)
            assertFailure(.quotaExceeded, hasJudgeCode: judge,
                          message: "You have reached today's limit. Please try again tomorrow.",
                          retry: false, disabled: nil, chooseAgain: false)
            assertFailure(.globalCapReached, hasJudgeCode: judge,
                          message: "Lazarus is busy today. Please try again tomorrow.",
                          retry: false, disabled: nil, chooseAgain: false)
            assertFailure(.payloadTooLarge, hasJudgeCode: judge,
                          message: "This image is too large. Please try another one.",
                          retry: false, disabled: nil, chooseAgain: true)
            assertFailure(.genericError, hasJudgeCode: judge,
                          message: "Something went wrong. Please try again later.",
                          retry: false, disabled: nil, chooseAgain: false)
        }
    }

    func testUnauthorizedDependsOnJudgeCode() {
        assertFailure(.unauthorized, hasJudgeCode: true,
                      message: "This invite code is not valid. Check it in Settings.",
                      retry: false, disabled: nil, chooseAgain: false)
        assertFailure(.unauthorized, hasJudgeCode: false,
                      message: "Something went wrong. Please try again later.",
                      retry: false, disabled: nil, chooseAgain: false)
    }

    func testRateLimitedZeroSecondsIsKept() {
        assertFailure(.rateLimited(retryAfter: 0), hasJudgeCode: false,
                      message: "Too many checks in a short time. Please wait, then tap Retry.",
                      retry: true, disabled: 0, chooseAgain: false)
    }

    // MARK: - Image preparation presets (4.5, 4.6)

    func testPhotoPreparationPresets() {
        XCTAssertEqual(FailurePresentation.photoNotPrepared,
                       FailurePresentation(message: "This photo could not be prepared. Please try another one.",
                                           offersRetry: false, retryDisabledSeconds: nil, offersChooseAgain: true))
        XCTAssertEqual(FailurePresentation.photoNotRead,
                       FailurePresentation(message: "This photo could not be read. Please try another one.",
                                           offersRetry: false, retryDisabledSeconds: nil, offersChooseAgain: true))
    }

    // MARK: - Forbidden words (8.6, 14.4)

    private func assertNoForbiddenWords(_ strings: [String], file: StaticString = #file, line: UInt = #line) {
        for s in strings {
            XCTAssertFalse(TextRules.containsWholeWordSafe(s), "Contains whole word safe: \(s)", file: file, line: line)
            XCTAssertNil(s.range(of: "apple", options: .caseInsensitive), "Contains Apple: \(s)", file: file, line: line)
            XCTAssertNil(s.range(of: "siri", options: .caseInsensitive), "Contains Siri: \(s)", file: file, line: line)
        }
    }

    func testCopyFixedStringsHaveNoForbiddenWords() {
        XCTAssertFalse(Copy.allFixedStrings.isEmpty)
        assertNoForbiddenWords(Copy.allFixedStrings)
        assertNoForbiddenWords([Copy.healthConnected(apiVersion: "1.0.0")])
    }

    func testPresentationOutputsHaveNoForbiddenWords() {
        var outputs: [String] = []
        let levels: [RiskLevel] = [.high, .medium, .low, .unknown]
        for level in levels {
            outputs.append(ResultPresentation.riskLabel(level))
            if let extra = ResultPresentation.riskExtraLine(for: risk(level)) {
                outputs.append(extra)
            }
        }
        let recurrences: [Recurrence?] = [.daily, .weekly, Recurrence.none, nil]
        let timesValues: [[String]?] = [nil, [], ["08:00"], ["08:00", "20:00"]]
        for type in [ActionType.reminder, ActionType.event] {
            for rec in recurrences {
                for times in timesValues {
                    outputs.append(ResultPresentation.actionSummary(action(type: type, recurrence: rec, times: times)))
                }
            }
        }
        outputs.append(ResultPresentation.clarificationText(NeedsClarification(options: [
            ClarificationOption(label: "8:00 AM", start: "2026-12-03T08:00:00Z"),
            ClarificationOption(label: "8:00 PM", start: "2026-12-03T20:00:00Z")
        ])))
        for outcome in allOutcomes {
            for judge in [false, true] {
                if let f = ResultPresentation.failure(for: outcome, hasJudgeCode: judge) {
                    outputs.append(f.message)
                }
            }
        }
        outputs.append(FailurePresentation.photoNotPrepared.message)
        outputs.append(FailurePresentation.photoNotRead.message)
        assertNoForbiddenWords(outputs)
    }

    // The checker itself must catch the forbidden words, so the checks above are meaningful.
    func testForbiddenWordCheckDetectsViolations() {
        XCTAssertTrue(TextRules.containsWholeWordSafe("This link is safe."))
        XCTAssertFalse(TextRules.containsWholeWordSafe("This link is unsafe."))
        XCTAssertNotNil("Ask Siri".range(of: "siri", options: .caseInsensitive))
        XCTAssertNotNil("APPLE ID".range(of: "apple", options: .caseInsensitive))
    }
}
