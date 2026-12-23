import XCTest
@testable import Search

@MainActor
final class GroupWindowTests: XCTestCase {
    func testSmallerGroupsStayTogetherAsTheWindowGrows() {
        XCTAssertTrue(SideBar.GroupWindow.needed(height: 3000, room: 500))
        XCTAssertFalse(SideBar.GroupWindow.needed(height: 3000, room: 900))
        let all = SideBar.GroupWindow(steps: [30, 58, 30], top: 100, gap: 2, bands: [])
        XCTAssertEqual(all.slots.map(\.index), [0, 1, 2])
        XCTAssertEqual(all.slots.map(\.above), [0, 0, 0])
    }

    func testSplitRowsAndTheGapBetweenBandsKeepTheirPlaces() {
        // Tops are 100, 130, 188, 218, 248 and 306. Only part of the
        // split at 130 is in sight. The active row is in the other band.
        let drawn = SideBar.GroupWindow(steps: [30, 58, 30, 30, 58, 30], top: 100, gap: 2,
                                        bands: [(180, 191), (270, 300)])
        XCTAssertEqual(drawn.slots.map(\.index), [1, 2, 4])
        XCTAssertEqual(drawn.slots.map(\.above), [30, 0, 30])
        XCTAssertEqual(drawn.bottom(gap: 2, ghost: false), 30)
    }

    func testHeadingAloneStillReservesTheHeightAndAPinCanLandAtTheEnd() {
        let drawn = SideBar.GroupWindow(steps: [30, 58, 30], top: 100, gap: 2, bands: [(0, 90)])
        XCTAssertTrue(drawn.slots.isEmpty)
        XCTAssertEqual(drawn.bottom(gap: 2, ghost: false), 116)
        XCTAssertEqual(drawn.trailing, 118)
        XCTAssertEqual(drawn.bottom(gap: 2, ghost: true), 0)
    }

    func testOverlappingBandsKeepOneCopyAndADragKeepsItsOriginalIndex() {
        let drawn = SideBar.GroupWindow(steps: Array(repeating: 30, count: 100), top: 0, gap: 2,
                                        bands: [(125, 172), (152, 205)], held: 90)
        XCTAssertEqual(drawn.slots.map(\.index), [4, 5, 6, 90])
        XCTAssertEqual(drawn.slots.map(\.above), [120, 0, 0, 2490])
        XCTAssertEqual(drawn.bottom(gap: 2, ghost: false), 270)
    }
}
