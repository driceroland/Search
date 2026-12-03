import XCTest
@testable import Search

/// When a live pinned square stands on Liquid Glass rather than its own ground.
final class LiquidPinTests: XCTestCase {
    func testGlassOnPin() {
        XCTAssertTrue(LiquidTab.glassOnPin(liquid: true, colours: false))
        XCTAssertFalse(LiquidTab.glassOnPin(liquid: true, colours: true))
        XCTAssertFalse(LiquidTab.glassOnPin(liquid: false, colours: false))
        XCTAssertFalse(LiquidTab.glassOnPin(liquid: false, colours: true))
    }
}
