import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class SpeedChangesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOnlyAPageMadeWhileOnGivesUpTheLargeAudioBuffer() throws {
        let original = SpeedChanges.smooth
        defer { SpeedChanges.smooth = original }

        let untouched = WKPreferences()
        guard let webKits = SpeedChanges.largeBuffer(untouched) else {
            throw XCTSkip("WebKit has no audio buffer preference")
        }
        SpeedChanges.smooth = false
        SpeedChanges.apply(to: untouched)
        XCTAssertEqual(SpeedChanges.largeBuffer(untouched), webKits)

        SpeedChanges.smooth = true
        let preferences = WKPreferences()
        SpeedChanges.apply(to: preferences)
        XCTAssertEqual(SpeedChanges.largeBuffer(preferences), false)
    }

    /// Any speed keeps a video off exactly 1 on every site while on; off,
    /// only on YouTube, as before (Tests/live_rate.py runs the script).
    func testOnlyAPageMadeWhileOnStaysOffOneOnEverySite() {
        let original = SpeedChanges.smooth
        defer { SpeedChanges.smooth = original }
        for on in [false, true] {
            SpeedChanges.smooth = on
            let tab = Search.Tab(bench: true)
            let scripts = tab.web.configuration.userContentController.userScripts.map(\.source)
            XCTAssertTrue(scripts.contains(LiveRate.script(everySite: on)))
            XCTAssertFalse(scripts.contains(LiveRate.script(everySite: !on)))
            tab.close()
        }
    }

    func testSitsUnderAutoPlay() {
        XCTAssertEqual(SettingsIndex.item(SpeedChanges.key)?.within, "media.click")
    }
}
