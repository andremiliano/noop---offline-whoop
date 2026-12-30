import XCTest
@testable import Strand

@MainActor
final class DebugExportTests: XCTestCase {
    func testSecretLookingSettingsAreRedacted() throws {
        let json = DebugExport.settingsJSON(["ai.apiKey": "sk-123", "sync.token": "t", "accent.color": "blue",
                                             "when": Date(timeIntervalSince1970: 0)])
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(obj["ai.apiKey"] as? String, "<redacted>")
        XCTAssertEqual(obj["sync.token"] as? String, "<redacted>")
        XCTAssertEqual(obj["accent.color"] as? String, "blue")
        XCTAssertNotNil(obj["when"] as? String)
        XCTAssertFalse(json.contains("sk-123"))
    }
}
