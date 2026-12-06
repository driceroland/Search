import XCTest
@testable import Search

/// When a live pinned square stands on Liquid Glass rather than its own ground.
final class LiquidPinTests: XCTestCase {
    func testGlassOnPin() {
        XCTAssertTrue(LiquidTab.glassOnPin(liquid: true, pins: true, colours: false))
        XCTAssertFalse(LiquidTab.glassOnPin(liquid: true, pins: true, colours: true))
        XCTAssertFalse(LiquidTab.glassOnPin(liquid: true, pins: false, colours: false))
        XCTAssertFalse(LiquidTab.glassOnPin(liquid: false, pins: true, colours: false))
        XCTAssertFalse(LiquidTab.glassOnPin(liquid: false, pins: false, colours: true))
    }

    /// The glass reaches past the room only across the way the rows scroll:
    /// a tab as wide as the column kept its rim whole at both ends (#2125),
    /// and a tab scrolled away still takes its glass with it.
    func testGlassSpillsOnlyAcrossTheScroll() {
        XCTAssertEqual(LiquidTab.reach(.horizontal), .horizontal, "the column scrolls up and down")
        XCTAssertEqual(LiquidTab.reach(.vertical), .vertical, "the top row scrolls sideways")
        XCTAssertEqual(LiquidTab.reach([.horizontal, .vertical]), .all, "the pins don't scroll")
        XCTAssertEqual(LiquidTab.reach([]), [])
        XCTAssertGreaterThan(LiquidTab.spill, 1, "past the rim")
        XCTAssertLessThan(LiquidTab.spill, 10, "inside the column's margin")
    }
}
