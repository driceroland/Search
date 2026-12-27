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

    func testSitsUnderAutoPlay() {
        XCTAssertEqual(SettingsIndex.item(SpeedChanges.key)?.within, "media.click")
    }
}
