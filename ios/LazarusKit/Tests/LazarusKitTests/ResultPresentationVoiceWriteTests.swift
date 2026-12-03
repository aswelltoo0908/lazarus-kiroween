// Voice and Write failure presentation. Requirements 9.1, 9.2, 9.5 (voice-assistant).
import Foundation
import XCTest
@testable import LazarusKit

final class ResultPresentationVoiceWriteTests: XCTestCase {

    func testPayloadTooLargeIsGenericWithoutChooseAgain() {
        for context in [FailureContext.voice, .write] {
            let p = ResultPresentation.failure(for: .payloadTooLarge, hasJudgeCode: false, context: context)
            XCTAssertEqual(p?.message, "Something went wrong. Please try again later.")
            XCTAssertEqual(p?.offersChooseAgain, false)
            XCTAssertEqual(p?.offersRetry, false)
        }
    }

    func testImageContextKeepsSpec1Behavior() {
        let p = ResultPresentation.failure(for: .payloadTooLarge, hasJudgeCode: false, context: .image)
        XCTAssertEqual(p, ResultPresentation.failure(for: .payloadTooLarge, hasJudgeCode: false))
        XCTAssertEqual(p?.offersChooseAgain, true)
    }

    func testRateLimitedKeepsRetryAfterDisable() {
        let p = ResultPresentation.failure(for: .rateLimited(retryAfter: 7), hasJudgeCode: false, context: .voice)
        XCTAssertEqual(p?.offersRetry, true)
        XCTAssertEqual(p?.retryDisabledSeconds, 7)
    }

    func testRetryableAndSuccessMatchSpec1() {
        let p = ResultPresentation.failure(for: .retryable(.network), hasJudgeCode: false, context: .write)
        XCTAssertEqual(p, ResultPresentation.failure(for: .retryable(.network), hasJudgeCode: false))
        XCTAssertNil(ResultPresentation.failure(for: .success(Data()), hasJudgeCode: false, context: .voice))
    }
}
