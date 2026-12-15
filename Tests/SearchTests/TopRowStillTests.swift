import XCTest
@testable import Search

/// Two fingers going where there is no space (before the first, with no
/// wrapping): the column gives a quarter of the way, as a page at its end;
/// the bar across the top doesn't move, where a quarter took the whole row
/// of tabs up or down out of it (reported: "you can scroll tabs vertically").
/// The probe: `python3 Tests/top_row_vertical.py`.
final class TopRowStillTests: XCTestCase {
    func testTheBarGivesNothingWhereThereIsNoSpace() {
        XCTAssertEqual(SpaceSwipe.blockedGive(120, sidebar: false), 0)
        XCTAssertEqual(SpaceSwipe.blockedGive(-120, sidebar: false), 0)
    }

    func testTheColumnStillGivesAQuarter() {
        XCTAssertEqual(SpaceSwipe.blockedGive(120, sidebar: true), 30)
        XCTAssertEqual(SpaceSwipe.blockedGive(-40, sidebar: true), -10)
    }
}
