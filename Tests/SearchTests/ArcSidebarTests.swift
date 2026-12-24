import XCTest
@testable import Search

/// Checks the Arc-inspired sidebar preference, Settings entry, and pin grid sizing.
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

    func testArcFavouritesKeepTheirColumnsOnAShortLastRow() {
        let cells = SideBar.arcPinCells(10, room: 212, size: .compact)
        XCTAssertEqual(cells.count, 10)
        for (i, cell) in cells.enumerated() {
            XCTAssertEqual(cell, CGRect(x: (i % 4) * 55, y: (i / 4) * 55, width: 47, height: 47))
        }
        XCTAssertEqual(SideBar.arcPinCells(4, room: 212, size: .compact), Array(cells.prefix(4)))
        for count in [5, 7, 8, 10, 11] {
            let partial = SideBar.arcPinCells(count, room: 212, size: .compact)
            XCTAssertTrue(partial.allSatisfy { $0.width == 47 && $0.height == 47 })
        }
        XCTAssertTrue(SideBar.arcPinCells(0, room: 212, size: .compact).isEmpty)
    }

    func testOneOrTwoFavouritesFillOnlyTheirSingleRow() {
        for room: CGFloat in [100, 151, 168, 176, 208, 212, 262] {
            for helm: Bool? in [nil, true, false] {
                XCTAssertEqual(SideBar.arcPinCells(1, room: room, size: .compact, helmBelow: helm),
                               [CGRect(x: 0, y: 0, width: room, height: 47)])
                let width = (room - 8) / 2
                XCTAssertEqual(SideBar.arcPinCells(2, room: room, size: .compact, helmBelow: helm),
                               [CGRect(x: 0, y: 0, width: width, height: 47),
                                CGRect(x: width + 8, y: 0, width: width, height: 47)])
            }
        }
        // Large tiles keep their chosen minimum width: a narrow column has
        // only one place, and the second still goes on the next row.
        XCTAssertEqual(SideBar.arcPinCells(2, room: 176, size: .large),
                       [CGRect(x: 0, y: 0, width: 176, height: 47),
                        CGRect(x: 0, y: 55, width: 176, height: 47)])
        XCTAssertEqual(SideBar.arcPinCells(2, room: 212, size: .large),
                       [CGRect(x: 0, y: 0, width: 102, height: 47),
                        CGRect(x: 110, y: 0, width: 102, height: 47)])
        XCTAssertEqual(SideBar.arcPinCells(1, room: 176, size: .large),
                       [CGRect(x: 0, y: 0, width: 176, height: 47)])
    }

    func testThePlaceOpenedForADragUsesTheNewRowsCells() {
        // With one favourite already there, the ghost and the favourite
        // share the row. With two there, a third opens a row of thirds.
        for count in [2, 3, 4, 5] {
            let cells = SideBar.arcPinCells(count, room: 212, size: .compact)
            for (index, cell) in cells.enumerated() {
                let centre = CGPoint(x: cell.midX, y: cell.midY)
                XCTAssertEqual(PinDrop.gridSlot(centre, cells: cells), index)
            }
        }
    }

    func testThreeSixAndNineUseFullRowsOfThreeWithoutGrowingTaller() {
        for count in [3, 6, 9] {
            let cells = SideBar.arcPinCells(count, room: 212, size: .compact)
            XCTAssertEqual(cells.count, count)
            for (i, cell) in cells.enumerated() {
                XCTAssertEqual(cell.width, 196.0 / 3, accuracy: 0.001)
                XCTAssertEqual(cell.height, 47)
                XCTAssertEqual(cell.minX, CGFloat(i % 3) * (196.0 / 3 + 8), accuracy: 0.001)
                XCTAssertEqual(cell.minY, CGFloat(i / 3) * 55)
            }
        }
    }

    func testFiveFavouritesAtNarrowWidths() {
        for (room, columns) in [(176, 3), (168, 3), (151, 2)] {
            let cells = SideBar.arcPinCells(5, room: CGFloat(room), size: .compact)
            XCTAssertEqual(cells[4].minX, cells[4 % columns].minX)
            XCTAssertEqual(cells[4].minY, CGFloat(4 / columns) * 55)
            XCTAssertTrue(cells.allSatisfy { $0.size == cells[0].size && $0.height == 47 })
        }
    }

    func testArcFavouritesAdaptToTheColumnAndRespectLarge() {
        for (room, columns) in [(151, 2), (168, 3), (176, 3), (207, 3), (208, 4), (262, 5)] {
            let cells = SideBar.arcPinCells(10, room: CGFloat(room), size: .compact)
            XCTAssertEqual(cells.prefix { $0.minY == 0 }.count, columns)
            XCTAssertEqual(cells[columns - 1].maxX, CGFloat(room), accuracy: 0.001)
            XCTAssertEqual(cells[columns].minY, cells[0].maxY + 8)
        }
        let large = SideBar.arcPinCells(10, room: 212, size: .large)
        XCTAssertEqual(large.prefix { $0.minY == 0 }.count, 2)
    }
}
