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

    @MainActor
    func testSqueezedButtonsUseTheirDrawnCentresInBothDirections() {
        let spaces = (0..<5).map { Space(id: UUID(), name: "Space \($0)", colour: 0) }
        for width: CGFloat in [20, 22, 26] {
            let widths = Dictionary(uniqueKeysWithValues: spaces.map { ($0.id, width) })
            let sizes = SpaceButtons.sizes(for: spaces, current: spaces[0].id, dots: false, widths: widths)
            let across = 4 * (width + 2)
            XCTAssertEqual(SpaceButtons.target(from: 0, travel: across - 1, sizes: sizes), 3)
            XCTAssertEqual(SpaceButtons.target(from: 0, travel: across + 1, sizes: sizes), 4)
            XCTAssertEqual(SpaceButtons.target(from: 4, travel: -across - 1, sizes: sizes), 0)
        }
        let dots = SpaceButtons.sizes(for: spaces, current: spaces[0].id, dots: true, widths: [spaces[0].id: 21])
        XCTAssertEqual(dots, [21, 14, 14, 14, 14])
    }

    func testDotsAreNarrowerSteps() {
        // The space on screen (26) among dots (14, 2 apart): the next dot's
        // middle is 22 points on from its own.
        let sizes: [CGFloat] = [26, 14, 14, 14]
        XCTAssertEqual(SpaceButtons.target(from: 0, travel: 21, sizes: sizes), 0)
        XCTAssertEqual(SpaceButtons.target(from: 0, travel: 23, sizes: sizes), 1)
        XCTAssertEqual(SpaceButtons.target(from: 2, travel: -17, sizes: sizes), 1)
    }

    /// The foot makes room for a button per space and the + after them
    /// (#2305), and for none of them with the buttons off or no space.
    func testRoomForThePlusAfterTheSpaces() {
        XCTAssertEqual(SpaceButtons.slots(shown: true, spaces: 1), 2)
        XCTAssertEqual(SpaceButtons.slots(shown: true, spaces: 4), 5)
        XCTAssertEqual(SpaceButtons.slots(shown: false, spaces: 4), 0)
        XCTAssertEqual(SpaceButtons.slots(shown: true, spaces: 0), 0)
        // The + turned off (#2319): only the spaces' own buttons.
        XCTAssertEqual(SpaceButtons.slots(shown: true, spaces: 4, plus: false), 4)
        XCTAssertEqual(SpaceButtons.slots(shown: true, spaces: 1, plus: false), 1)
    }
}
