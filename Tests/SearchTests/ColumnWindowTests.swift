import XCTest
@testable import Search

@MainActor
final class ColumnWindowTests: XCTestCase {
    func testReversingWithinOneRoomReusesTheSameRows() {
        var window = SideBar.drawingWindow(at: 8, previous: nil)
        for top in 9...14 { window = SideBar.drawingWindow(at: top, previous: window) }
        XCTAssertEqual(window, 7..<22)
        for top in (8...14).reversed() {
            XCTAssertEqual(SideBar.drawingWindow(at: top, previous: window), window)
        }
    }

    func testContinuingPastOneRoomReleasesTheFarEdge() {
        XCTAssertEqual(SideBar.drawingWindow(at: 15, previous: 7..<22), 8..<23)
        XCTAssertEqual(SideBar.drawingWindow(at: 7, previous: 7..<22), 6..<21)
        XCTAssertEqual(SideBar.drawingWindow(at: -1, previous: -1..<8), -2..<8)
    }

    func testJumpingDrawsOnlyTheDestinationAndItsNeighbours() {
        XCTAssertEqual(SideBar.drawingWindow(at: 90, previous: -1..<14), 89..<98)
        XCTAssertEqual(SideBar.drawingWindow(at: 0, previous: 79..<94), -1..<8)
        XCTAssertEqual(SideBar.drawingWindow(at: 12, previous: nil), 11..<20)
    }

    func testTheWholeViewportAndOneStepEitherSideStayInTheWindow() {
        var previous: Range<Int>?
        for top in Array(-2...120) + Array((0...120).reversed()) + [30, 31, 30, 70, 3, 2] {
            let window = SideBar.drawingWindow(at: top, previous: previous)
            XCTAssertTrue(window.contains(top - 1))
            XCTAssertTrue(window.contains(top + 7))
            XCTAssertLessThanOrEqual(window.count, 15)
            previous = window
        }
    }
}
