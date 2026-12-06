import XCTest
@testable import Search

/// Where a space's button dragged along the row lands (#1758): its centre
/// past another's centre takes that one's place.
final class SpaceButtonsDragTests: XCTestCase {
    private let even: [CGFloat] = [26, 26, 26, 26]

    func testStaysPutUntilPastTheNextCentre() {
        XCTAssertEqual(SpaceButtons.target(from: 0, travel: 0, sizes: even), 0)
        XCTAssertEqual(SpaceButtons.target(from: 0, travel: 27, sizes: even), 0)
        XCTAssertEqual(SpaceButtons.target(from: 0, travel: 29, sizes: even), 1)
    }

    func testGoesBothWaysAndStopsAtTheEnds() {
        XCTAssertEqual(SpaceButtons.target(from: 0, travel: 500, sizes: even), 3)
        XCTAssertEqual(SpaceButtons.target(from: 3, travel: -29, sizes: even), 2)
        XCTAssertEqual(SpaceButtons.target(from: 3, travel: -500, sizes: even), 0)
    }

    func testDotsAreNarrowerSteps() {
        // The space on screen (26) among dots (14, 2 apart): the next dot's
        // middle is 22 points on from its own.
        let sizes: [CGFloat] = [26, 14, 14, 14]
        XCTAssertEqual(SpaceButtons.target(from: 0, travel: 21, sizes: sizes), 0)
        XCTAssertEqual(SpaceButtons.target(from: 0, travel: 23, sizes: sizes), 1)
        XCTAssertEqual(SpaceButtons.target(from: 2, travel: -17, sizes: sizes), 1)
    }
}
