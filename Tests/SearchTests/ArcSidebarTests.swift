import XCTest
@testable import Search

/// Checks the Arc-inspired sidebar preference, Settings entry, and wide pin grid sizing.
@MainActor
final class ArcSidebarTests: XCTestCase {
    private var previousArcSidebar: Any?

    override class func setUp() {
        TestWorld.enter()
    }

    override func setUp() {
        super.setUp()
        previousArcSidebar = Store.settings.object(forKey: Preferences.arcSidebarKey)
        Store.settings.removeObject(forKey: Preferences.arcSidebarKey)
    }

    override func tearDown() {
        if let previousArcSidebar {
            Store.settings.set(previousArcSidebar, forKey: Preferences.arcSidebarKey)
        } else {
            Store.settings.removeObject(forKey: Preferences.arcSidebarKey)
        }
        super.tearDown()
    }

    func testArcSidebarDefaultsOffAndPersistsToggle() {
        let prefs = Preferences()
        XCTAssertFalse(prefs.arcSidebar)
        XCTAssertFalse(prefs.usesArcSidebar)

        prefs.arcSidebar = true
        XCTAssertTrue(Store.settings.bool(forKey: Preferences.arcSidebarKey))

        let reloaded = Preferences()
        XCTAssertTrue(reloaded.arcSidebar)
    }

    func testArcSidebarSettingsItemExistsWithinLimits() {
        let item = SettingsIndex.items.first { $0.id == Preferences.arcSidebarKey }
        XCTAssertNotNil(item)
        XCTAssertEqual(item?.group, "window")
        XCTAssertEqual(item?.within, "window.column")
        XCTAssertEqual(item?.advanced, true)
        XCTAssertLessThanOrEqual(item?.detail.count ?? Int.max, 90)
    }

    func testArcPinGridWideTilesLayoutCleanly() {
        let cells = SideBar.pinCells(4, room: 230, square: 46, gap: 7, wide: 1.35)
        XCTAssertEqual(cells.count, 4)
        XCTAssertGreaterThan(cells[0].width, 46)
        XCTAssertEqual(cells[0].height, 46, accuracy: 0.5)
        // Three columns fit across 230pt at 46*1.35 (~62.1pt) + 7pt gaps, leaving row 2 for the 4th tile.
        XCTAssertGreaterThan(cells[3].minY, cells[0].maxY)
    }
}
