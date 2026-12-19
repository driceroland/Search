import XCTest
@testable import Search

/// Pinned square size and corners (#2524): Compact and Rounded match today.
@MainActor
final class PinLookTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testDefaultsMatchToday() {
        let saved = (
            Store.settings.object(forKey: Preferences.pinCornerKey),
            Store.settings.object(forKey: Preferences.pinSizeKey)
        )
        defer {
            Store.settings.set(saved.0, forKey: Preferences.pinCornerKey)
            Store.settings.set(saved.1, forKey: Preferences.pinSizeKey)
        }
        Store.settings.removeObject(forKey: Preferences.pinCornerKey)
        Store.settings.removeObject(forKey: Preferences.pinSizeKey)
        let prefs = Preferences()
        XCTAssertEqual(prefs.pinCorner, .rounded)
        XCTAssertEqual(prefs.pinSize, .compact)
        XCTAssertEqual(PinCorner.rounded.ratio, 9 / 34)
        XCTAssertEqual(PinSize.compact.wide, 1)
    }

    func testLargeFitsFewerPerRow() {
        let room: CGFloat = 176
        let square: CGFloat = 34
        let compact = SideBar.pinCells(8, room: room, square: square, wide: PinSize.compact.wide)
        let large = SideBar.pinCells(8, room: room, square: square, wide: PinSize.large.wide)
        XCTAssertEqual(compact.count, 8)
        XCTAssertEqual(large.count, 8)
        let compactWidth = compact.map(\.width).min() ?? 0
        let largeWidth = large.map(\.width).min() ?? 0
        XCTAssertGreaterThan(largeWidth, compactWidth, "Large tiles are wider")
        let compactFirst = compact.filter { $0.minY == compact[0].minY }.count
        let largeFirst = large.filter { $0.minY == large[0].minY }.count
        XCTAssertLessThanOrEqual(largeFirst, compactFirst, "Large fits fewer in the first row")
    }

    func testCornerRatiosWidenFromSharpToRound() {
        XCTAssertLessThan(PinCorner.sharp.ratio, PinCorner.boxy.ratio)
        XCTAssertLessThan(PinCorner.boxy.ratio, PinCorner.rounded.ratio)
        XCTAssertLessThan(PinCorner.rounded.ratio, PinCorner.round.ratio)
    }

    func testSettingsRowsAreFindable() {
        for (words, id) in [
            ("zen tiles", "pins.size"),
            ("pin corners", "pins.corner"),
            ("essentials", "pins.size"),
            ("boxy", "pins.corner"),
        ] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == id }, words)
        }
        let prefs = Preferences()
        prefs.sidebar = true
        prefs.sideIcons = false
        XCTAssertTrue(SettingsIndex.applies(SettingsIndex.item("pins.size")!, prefs))
        prefs.sidebar = false
        XCTAssertFalse(SettingsIndex.applies(SettingsIndex.item("pins.size")!, prefs))
    }
}
