import Foundation
import XCTest
@testable import LazarusKit

final class APIModelsTests: XCTestCase {
    private func encodedObject(_ request: ExplainImageRequest) throws -> [String: Any] {
        let data = try JSONEncoder().encode(request)
        let object = try JSONSerialization.jsonObject(with: data, options: [])
        return try XCTUnwrap(object as? [String: Any])
    }

    // Requirement 5.1, 5.3: `question` is present as JSON null, not omitted.
    func testNilQuestionEncodesAsJSONNull() throws {
        let request = ExplainImageRequest(imageBase64: "/9j/AAAA",
                                          clientNow: "2026-12-02T21:15:00-05:00",
                                          timeZone: "America/New_York")
        let object = try encodedObject(request)

        XCTAssertEqual(Set(object.keys), ["imageBase64", "question", "locale", "clientNow", "timeZone"])
        XCTAssertTrue(object["question"] is NSNull)
        XCTAssertEqual(object["imageBase64"] as? String, "/9j/AAAA")
        XCTAssertEqual(object["locale"] as? String, "en-US")
        XCTAssertEqual(object["clientNow"] as? String, "2026-12-02T21:15:00-05:00")
        XCTAssertEqual(object["timeZone"] as? String, "America/New_York")
    }

    func testNonNilQuestionEncodesAsString() throws {
        let request = ExplainImageRequest(imageBase64: "/9j/AAAA",
                                          question: "Is this real?",
                                          clientNow: "2026-12-02T21:15:00Z",
                                          timeZone: "UTC")
        let object = try encodedObject(request)

        XCTAssertEqual(object["question"] as? String, "Is this real?")
    }
}
