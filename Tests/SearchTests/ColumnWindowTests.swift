import XCTest
@testable import Search

@MainActor
final class ColumnWindowTests: XCTestCase {
    func testReversingWithinTheLastRoomReusesTheSameRows() {
        var bands = SideBar.windowBands(at: 8, previous: nil)
        for step in 9...14 { bands = SideBar.windowBands(at: step, previous: bands) }
        XCTAssertEqual(bands, 8...14)
        for step in (8...14).reversed() {
            XCTAssertEqual(SideBar.windowBands(at: step, previous: bands), bands)
        }
    }

    func testContinuingPastOneRoomReleasesTheFarEdge() {
        XCTAssertEqual(SideBar.windowBands(at: 15, previous: 8...14), 9...15)
        XCTAssertEqual(SideBar.windowBands(at: 7, previous: 8...14), 7...13)
        XCTAssertEqual(SideBar.windowBands(at: -1, previous: 0...0), -1...0)
    }

    func testJumpingDoesNotDrawTheBandsInBetween() {
        XCTAssertEqual(SideBar.windowBands(at: 90, previous: 0...6), 90...90)
        XCTAssertEqual(SideBar.windowBands(at: 0, previous: 80...86), 0...0)
        XCTAssertEqual(SideBar.windowBands(at: 12, previous: nil), 12...12)
    }
}
