import Foundation
import XCTest
@testable import LazarusKit

// Fixed valid-response checks (Requirements 6.4, 6.15, 15.10; docs/api-contract.md v1 §12).
// These are example assertions, not properties: the §12 USPS example and the three valid
// Fixture_Scenario responses must pass the Response_Validator with every field unchanged, also
// when an undocumented key is added. A validator that rejects every input fails here, which
// guards Properties 1 and 2 against passing vacuously.
//
// Expected values are read from the fixture bytes with JSONSerialization in this file, not from
// the validator, so the comparison is independent of the code under test. FixtureTests.swift
// holds the hand-written literal expectations for the same fixtures.
final class ValidFixtureTests: XCTestCase {

    private static let generatedId = "req_test_valid_fixture"
    private let validator = ResponseValidator(newId: { ValidFixtureTests.generatedId })

    private static let documentedKeys = [
        "requestId", "source", "kind", "title", "keyPoints",
        "sentences", "action", "needsClarification", "risk"
    ]

    private let validFixtures: [(name: String, bytes: Data)] = [
        ("uspsExample", Fixtures.uspsExample),
        ("uspsScam", Fixtures.uspsScam),
        ("amoxicillin", Fixtures.amoxicillin),
        ("foreignMenu", Fixtures.foreignMenu)
    ]

    // MARK: - Tests

    /// 6.15, 15.10: each valid fixture validates with every field equal to its raw JSON value.
    func testValidFixturesPassWithEveryFieldUnchanged() {
        for fixture in validFixtures {
            guard let raw = rawObject(fixture.bytes, name: fixture.name) else { continue }
            let result = validator.validate(bytes: fixture.bytes, source: .fixture)
            assertNotUnknownResult(result, raw: raw, name: fixture.name)
            assertMatchesRaw(result, raw: raw, name: fixture.name)
        }
    }

    /// 6.4, 15.10: adding an undocumented top-level key changes nothing.
    func testValidFixturesWithUndocumentedKeyPassUnchanged() {
        for fixture in validFixtures {
            let name = fixture.name + " + extraDebug"
            guard var raw = rawObject(fixture.bytes, name: fixture.name) else { continue }
            XCTAssertNil(raw["extraDebug"], "\(fixture.name) already has extraDebug")
            raw["extraDebug"] = ["x": 1]
            guard let modified = try? JSONSerialization.data(withJSONObject: raw, options: []) else {
                XCTFail("\(name): could not serialize the modified object")
                continue
            }
            let result = validator.validate(bytes: modified, source: .fixture)
            assertNotUnknownResult(result, raw: raw, name: name)
            assertMatchesRaw(result, raw: raw, name: name)
            XCTAssertEqual(result, validator.validate(bytes: fixture.bytes, source: .fixture),
                           "\(name) differs from the unmodified fixture")
        }
    }

    // MARK: - Raw JSON helpers

    private func rawObject(_ data: Data,
                           name: String,
                           file: StaticString = #filePath,
                           line: UInt = #line) -> [String: Any]? {
        guard let parsed = try? JSONSerialization.jsonObject(with: data, options: []),
              let object = parsed as? [String: Any] else {
            XCTFail("\(name): fixture bytes are not a JSON object", file: file, line: line)
            return nil
        }
        for key in ValidFixtureTests.documentedKeys where object[key] == nil {
            XCTFail("\(name): fixture is missing documented key \(key)", file: file, line: line)
        }
        return object
    }

    /// A JSON string, or nil for JSON null. Fails the test for any other value.
    private func nullableString(_ value: Any?,
                                _ label: String,
                                file: StaticString,
                                line: UInt) -> String? {
        if value is NSNull { return nil }
        guard let s = value as? String else {
            XCTFail("\(label): raw value is neither a string nor null", file: file, line: line)
            return nil
        }
        return s
    }

    /// A JSON array of strings, or nil for JSON null. Fails the test for any other value.
    private func nullableStrings(_ value: Any?,
                                 _ label: String,
                                 file: StaticString,
                                 line: UInt) -> [String]? {
        if value is NSNull { return nil }
        guard let items = value as? [String] else {
            XCTFail("\(label): raw value is neither a string array nor null", file: file, line: line)
            return nil
        }
        return items
    }

    // MARK: - Assertions

    /// Fails when `result` equals the Unknown_Result the validator would return for this raw object.
    private func assertNotUnknownResult(_ result: ExplainResponse,
                                        raw: [String: Any],
                                        name: String,
                                        file: StaticString = #filePath,
                                        line: UInt = #line) {
        let unknown = UnknownResult.make(source: .fixture,
                                         rawRequestId: raw["requestId"] as? String,
                                         newId: { ValidFixtureTests.generatedId })
        XCTAssertNotEqual(result, unknown, "\(name) was rejected as the Unknown_Result", file: file, line: line)
    }

    private func assertMatchesRaw(_ result: ExplainResponse,
                                  raw: [String: Any],
                                  name: String,
                                  file: StaticString = #filePath,
                                  line: UInt = #line) {
        XCTAssertEqual(result.requestId, raw["requestId"] as? String, "\(name) requestId", file: file, line: line)
        XCTAssertEqual(result.source.rawValue, raw["source"] as? String, "\(name) source", file: file, line: line)
        XCTAssertEqual(result.kind.rawValue, raw["kind"] as? String, "\(name) kind", file: file, line: line)
        XCTAssertEqual(result.title, raw["title"] as? String, "\(name) title", file: file, line: line)
        XCTAssertEqual(result.keyPoints, raw["keyPoints"] as? [String], "\(name) keyPoints", file: file, line: line)
        XCTAssertEqual(result.sentences, raw["sentences"] as? [String], "\(name) sentences", file: file, line: line)
        assertRisk(result.risk, raw: raw["risk"], name: name, file: file, line: line)
        assertAction(result.action, raw: raw["action"], name: name, file: file, line: line)
        assertClarification(result.needsClarification, raw: raw["needsClarification"],
                            name: name, file: file, line: line)
    }

    private func assertRisk(_ risk: Risk?,
                            raw: Any?,
                            name: String,
                            file: StaticString,
                            line: UInt) {
        if raw is NSNull {
            XCTAssertNil(risk, "\(name) risk should be null", file: file, line: line)
            return
        }
        guard let fields = raw as? [String: Any] else {
            XCTFail("\(name): raw risk is neither an object nor null", file: file, line: line)
            return
        }
        guard let risk = risk else {
            XCTFail("\(name) risk is missing", file: file, line: line)
            return
        }
        XCTAssertEqual(risk.level.rawValue, fields["level"] as? String, "\(name) risk.level", file: file, line: line)
        XCTAssertEqual(risk.category.rawValue, fields["category"] as? String,
                       "\(name) risk.category", file: file, line: line)
        XCTAssertEqual(risk.advice, fields["advice"] as? String, "\(name) risk.advice", file: file, line: line)
    }

    private func assertAction(_ action: ActionItem?,
                              raw: Any?,
                              name: String,
                              file: StaticString,
                              line: UInt) {
        if raw is NSNull {
            XCTAssertNil(action, "\(name) action should be absent", file: file, line: line)
            return
        }
        guard let fields = raw as? [String: Any] else {
            XCTFail("\(name): raw action is neither an object nor null", file: file, line: line)
            return
        }
        // An object whose `type` is null is an absent action (7.1).
        if fields["type"] is NSNull {
            XCTAssertNil(action, "\(name) action with null type should be absent", file: file, line: line)
            return
        }
        guard let action = action else {
            XCTFail("\(name) action is missing", file: file, line: line)
            return
        }
        let label = "\(name) action"
        XCTAssertEqual(action.type.rawValue, fields["type"] as? String, "\(label).type", file: file, line: line)
        XCTAssertEqual(action.title, fields["title"] as? String, "\(label).title", file: file, line: line)
        XCTAssertEqual(action.start, nullableString(fields["start"], "\(label).start", file: file, line: line),
                       "\(label).start", file: file, line: line)
        XCTAssertEqual(action.recurrence?.rawValue,
                       nullableString(fields["recurrence"], "\(label).recurrence", file: file, line: line),
                       "\(label).recurrence", file: file, line: line)
        XCTAssertEqual(action.times, nullableStrings(fields["times"], "\(label).times", file: file, line: line),
                       "\(label).times", file: file, line: line)
        XCTAssertEqual(action.days?.map { $0.rawValue },
                       nullableStrings(fields["days"], "\(label).days", file: file, line: line),
                       "\(label).days", file: file, line: line)
    }

    private func assertClarification(_ clarification: NeedsClarification?,
                                     raw: Any?,
                                     name: String,
                                     file: StaticString,
                                     line: UInt) {
        if raw is NSNull {
            XCTAssertNil(clarification, "\(name) needsClarification should be null", file: file, line: line)
            return
        }
        guard let fields = raw as? [String: Any],
              let rawOptions = fields["options"] as? [[String: Any]] else {
            XCTFail("\(name): raw needsClarification is not an object with options", file: file, line: line)
            return
        }
        guard let clarification = clarification else {
            XCTFail("\(name) needsClarification is missing", file: file, line: line)
            return
        }
        XCTAssertEqual(clarification.options.map { $0.label },
                       rawOptions.map { $0["label"] as? String ?? "" },
                       "\(name) needsClarification labels", file: file, line: line)
        XCTAssertEqual(clarification.options.map { $0.start },
                       rawOptions.map { $0["start"] as? String ?? "" },
                       "\(name) needsClarification starts", file: file, line: line)
    }
}
