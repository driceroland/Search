import XCTest
@testable import Search

/// Listed pins as tiles (#2529): one Settings switch, off unless turned on;
/// loose listed pins as a bare grid when folders are empty; pin folders stay
/// rows.
@MainActor
final class ListedPinsTilesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefault() {
        let key = Preferences.listedPinsTilesKey
        let saved = Store.settings.object(forKey: key)
        defer { Store.settings.set(saved, forKey: key) }
        Store.settings.removeObject(forKey: key)
        let prefs = Preferences()
        XCTAssertFalse(prefs.listedPinsTiles)
        XCTAssertNil(Store.settings.object(forKey: key), "nothing written for the default")
        prefs.listedPinsTiles = true
        XCTAssertTrue(Preferences().listedPinsTiles, "turned on, it stays on")
    }

    func testShowsOnlyWithPinnedRows() {
        let prefs = Preferences()
        let before = (prefs.sidebar, prefs.listsPins, prefs.listedPinsTiles)
        defer { (prefs.sidebar, prefs.listsPins, prefs.listedPinsTiles) = before }
        prefs.sidebar = true
        prefs.listsPins = true
        prefs.listedPinsTiles = true
        XCTAssertTrue(prefs.showsListedPinTiles)
        prefs.listsPins = false
        XCTAssertFalse(prefs.showsListedPinTiles, "Pinned rows off: no tiles")
    }

    func testItsRowInSettings() throws {
        let item = try XCTUnwrap(SettingsIndex.item("pins.listedTiles"))
        XCTAssertEqual(item.keys, [Preferences.listedPinsTilesKey])
        XCTAssertEqual(item.parent, "pins.list")
        for words in ["zen essentials", "bare tile", "listed pins"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "pins.listedTiles" }, words)
        }
        let prefs = Preferences()
        let before = (prefs.sidebar, prefs.listsPins)
        defer { (prefs.sidebar, prefs.listsPins) = before }
        (prefs.sidebar, prefs.listsPins) = (true, true)
        XCTAssertTrue(SettingsIndex.applies(item, prefs))
        prefs.listsPins = false
        XCTAssertFalse(SettingsIndex.applies(item, prefs))
        XCTAssertEqual(SettingsIndex.needs(item, prefs), "Only with Pinned rows on")
    }

    /// Several rows share one size; a short last row stays left-aligned
    /// (uniform), unlike the top squares that spread a single row.
    func testListedCellsAreUniform() {
        let room: CGFloat = 200
        let square = SideBar.listedSquare(34)
        let cells = SideBar.pinCells(5, room: room, square: square, uniform: true)
        XCTAssertEqual(cells.count, 5)
        let widths = Set(cells.map(\.width))
        XCTAssertEqual(widths.count, 1, "every cell the same width")
        XCTAssertLessThan(
            cells[3].minX,
            cells[0].minX + cells[0].width,
            "second row starts at the left, not stretched"
        )
        let spread = SideBar.pinCells(2, room: room, square: 34, uniform: false)
        XCTAssertGreaterThan(
            spread[0].width,
            cells[0].width,
            "a single non-uniform row still spreads"
        )
    }

    func testGridSlotPicksNearestListedCell() {
        let cells = SideBar.pinCells(4, room: 200, square: SideBar.listedSquare(34), uniform: true)
        let first = cells[0]
        XCTAssertEqual(PinDrop.gridSlot(CGPoint(x: first.midX, y: first.midY), cells: cells), 0)
        let last = cells[3]
        XCTAssertEqual(PinDrop.gridSlot(CGPoint(x: last.midX, y: last.midY), cells: cells), 3)
    }
}
