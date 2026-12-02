import XCTest
import WebKit
@testable import Search

/// Spoof Mode › Stay active (SpoofPresence): opt-in, kept when saved,
/// and carried into the page's script.
@MainActor
final class SpoofStayActiveTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefault() {
        XCTAssertFalse(SpoofSettings().stayActive)
    }

    func testSettingsSavedBeforeItExistedReadItAsOff() throws {
        var older = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpoofSettings())) as? [String: Any])
        older.removeValue(forKey: "stayActive")
        let decoded = try JSONDecoder().decode(SpoofSettings.self, from: JSONSerialization.data(withJSONObject: older))
        XCTAssertFalse(decoded.stayActive)
    }

    func testTurningItOnSurvivesSaving() throws {
        var settings = SpoofSettings()
        settings.stayActive = true
        let decoded = try JSONDecoder().decode(SpoofSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertTrue(decoded.stayActive)
    }

    func testTheScriptCarriesIt() {
        var settings = SpoofSettings()
        XCTAssertTrue(SpoofMode.source(settings).contains(#""stayActive":false"#))
        settings.stayActive = true
        XCTAssertTrue(SpoofMode.source(settings).contains(#""stayActive":true"#))
    }

    func testScriptCacheTracksNudgeInterval() throws {
        let url = try XCTUnwrap(URL(string: "https://spoof-presence.example"))
        let store = SpoofStore.shared
        let originalInterval = SpoofPresence.scriptEvery
        store.set(true, for: url)
        defer {
            SpoofPresence.scriptEvery = originalInterval
            store.set(false, for: url)
        }

        SpoofPresence.scriptEvery = 400
        let first = try XCTUnwrap(store.script(for: url, sharedDisplay: nil))
        XCTAssertTrue(first.contains(#""nudgeEvery":400"#))
        XCTAssertEqual(store.script(for: url, sharedDisplay: nil), first)

        SpoofPresence.scriptEvery = 600
        let updated = try XCTUnwrap(store.script(for: url, sharedDisplay: nil))
        XCTAssertTrue(updated.contains(#""nudgeEvery":600"#))
    }

    func testFoundByTeams() {
        XCTAssertTrue(SettingsIndex.find("teams").contains { $0.id == "spoof.stayActive" })
    }

    func testSchedulingIsRestoredOnlyAfterTheLastActivityEnds() {
        let preferences = WKPreferences()
        preferences.inactiveSchedulingPolicy = .throttle
        let presence = InactiveSchedulingActivity(preferences: preferences)
        let sharing = WindowCaptureActivity(preferences: preferences)
        defer { presence.end(); sharing.end() }

        XCTAssertEqual(preferences.inactiveSchedulingPolicy, .none)
        XCTAssertEqual(InactiveSchedulingActivity.originalPolicy(for: preferences), .throttle)
        presence.end()
        XCTAssertEqual(preferences.inactiveSchedulingPolicy, .none)
        sharing.end()
        XCTAssertEqual(preferences.inactiveSchedulingPolicy, .throttle)
    }
}
