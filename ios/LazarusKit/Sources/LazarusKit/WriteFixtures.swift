// Synthetic `POST /v1/write` response bodies for Fixture_Mode and the Kit_Package tests
// (docs/api-contract.md v1, §6.4 and §12; voice-assistant Requirement 17.8, 17.9, 17.11, 17.13).
// Every sentence here is synthetic. Every body carries `source: "fixture"`.
// Builders return response bytes so the same Write_Validator runs on them as on live bytes.
import Foundation

public enum WriteFixtures {

    /// The §12 blunt email `result`, unchanged.
    public static let bluntEmailResult = "Dear Professor,\n\nCould I ask for a short extension on the assignment? I am finding the current deadline hard to meet.\n\nI would be grateful for a reply when you have a moment.\n\nThank you."

    /// §12 blunt email response (`requestId` "req_ex4").
    public static let bluntEmail = encode(requestId: "req_ex4", result: bluntEmailResult)

    /// Generic Write_Fixture (17.8): `result` is `Copy.writeFixtureGenericResult`, two `\n\n`-separated paragraphs.
    public static let generic = encode(requestId: "req_fixture_write_generic", result: Copy.writeFixtureGenericResult)

    /// Malformed Write_Fixture: a JSON object that fails Write_Validator (`result` is a number).
    public static let malformed = Data("""
    { "requestId": "req_fixture_write_malformed", "source": "fixture", "result": 42 }
    """.utf8)

    private static func encode(requestId: String, result: String) -> Data {
        let object: [String: Any] = ["requestId": requestId, "source": "fixture", "result": result]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }
}
