import XCTest
@testable import Search

/// Glass tuning (experimental): stored only where it differs, read back
/// within its ranges, and counted only while its switch is on.
@MainActor
final class GlassTuneTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let keys = [GlassTune.settingsKey, GlassTune.onKey]

    func testTheDefaultStoresNothing() {
        XCTAssertTrue(GlassTune.standard.stored.isEmpty)
        XCTAssertTrue(GlassTune.standard.isStandard)
    }

    func testReadBackAsWritten() {
        defer { keys.forEach(Store.settings.removeObject) }
        let prefs = Preferences()
        prefs.glassTune.blur = 1.5
        prefs.glassTune.saturation = 0
        prefs.glassTune.brightness = -0.4
        prefs.glassTune.tint = "#FF0080"
        XCTAssertEqual(GlassTune.read(Store.settings), prefs.glassTune)
    }

    func testOutOfRangeIsHeldAndNonsenseLeftOut() {
        defer { keys.forEach(Store.settings.removeObject) }
        var tune = GlassTune()
        tune[.blur] = 9
        tune[.brightness] = -9
        XCTAssertEqual(tune.blur, 2)
        XCTAssertEqual(tune.brightness, -1)
        Store.settings.set(["blur": 7.0, "tint": "nope", "saturation": 0.5], forKey: GlassTune.settingsKey)
        let read = GlassTune.read(Store.settings)
        XCTAssertEqual(read.blur, 1)
        XCTAssertEqual(read.saturation, 0.5)
        XCTAssertEqual(read.tint, GlassTune.standard.tint)
    }

    func testCountsOnlyWhileOn() {
        defer { keys.forEach(Store.settings.removeObject) }
        let prefs = Preferences()
        prefs.glassTune.tintAmount = 0.7
        XCTAssertFalse(prefs.glassTuning)
        XCTAssertEqual(prefs.activeGlassTune, .standard)
        prefs.glassTuning = true
        XCTAssertEqual(prefs.activeGlassTune.tintAmount, 0.7)
        prefs.glassTuning = false
        XCTAssertEqual(prefs.glassTune.tintAmount, 0.7, "kept for when it is on again")
    }

    func testHex() {
        XCTAssertEqual(GlassTune.colour(hex: "#3B82F6").flatMap(GlassTune.hex), "#3B82F6")
        XCTAssertNil(GlassTune.colour(hex: "#12345"))
    }
}
