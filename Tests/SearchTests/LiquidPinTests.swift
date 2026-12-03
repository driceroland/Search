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
}
