import XCTest
@testable import Search

/// Spoof Mode › Stay active (SpoofPresence): on as it comes, kept when
/// saved, read as on from settings saved before it existed, and carried
/// into the page's script.
@MainActor
final class SpoofStayActiveTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOnAsItComes() {
        XCTAssertTrue(SpoofSettings().stayActive)
    }

    func testSettingsSavedBeforeItExistedReadItAsOn() throws {
        var older = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpoofSettings())) as? [String: Any])
        older.removeValue(forKey: "stayActive")
        let decoded = try JSONDecoder().decode(SpoofSettings.self, from: JSONSerialization.data(withJSONObject: older))
        XCTAssertTrue(decoded.stayActive)
    }

    func testTurnedOffStaysOff() throws {
        var settings = SpoofSettings()
        settings.stayActive = false
        let decoded = try JSONDecoder().decode(SpoofSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertFalse(decoded.stayActive)
    }

    func testTheScriptCarriesIt() {
        var settings = SpoofSettings()
        XCTAssertTrue(SpoofMode.source(settings).contains(#""stayActive":true"#))
        settings.stayActive = false
        XCTAssertTrue(SpoofMode.source(settings).contains(#""stayActive":false"#))
    }

    func testFoundByTeams() {
        XCTAssertTrue(SettingsIndex.find("teams").contains { $0.id == "spoof.stayActive" })
    }
}
