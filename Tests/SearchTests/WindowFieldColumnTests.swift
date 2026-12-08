import XCTest
@testable import Search

/// The field in the middle of the window, in a window too narrow to centre
/// it there without running over the column out beside it, is centred on
/// the page beside the column instead (#2254).
final class WindowFieldColumnTests: XCTestCase {
    func testFieldWidthFitsItsRoom() {
        XCTAssertEqual(Omnibox.width(in: 1400), Metrics.fieldWidth)
        XCTAssertEqual(Omnibox.width(in: 400), 372)
        XCTAssertEqual(Omnibox.width(in: 10), 0)
    }

    func testWideWindowCentresOnTheWindow() {
        // 1400 wide: the field's 560 leaves 420 either side, past a 260 column.
        XCTAssertTrue(Omnibox.clearsColumn(window: 1400, column: 260))
    }

    func testNarrowWindowKeepsBesideTheColumn() {
        // 752 wide, as in the report: centred on the window the field's left
        // edge is at 96, well inside a 260 column.
        XCTAssertFalse(Omnibox.clearsColumn(window: 752, column: 260))
        // The narrowest window that still centres it there, and one point less.
        let edge = Metrics.fieldWidth + 2 * (260 + 14)
        XCTAssertTrue(Omnibox.clearsColumn(window: edge, column: 260))
        XCTAssertFalse(Omnibox.clearsColumn(window: edge - 1, column: 260))
    }

    func testNoColumnAlwaysClears() {
        XCTAssertTrue(Omnibox.clearsColumn(window: 300, column: 0))
    }
}
