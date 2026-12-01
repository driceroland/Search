import AppKit
import XCTest
@testable import Search

/// With the app in the background, the pointer over the window's buttons
/// has macOS light them up; the grey circles drawn over them stepped aside
/// for nothing, and covered the lit buttons (#1838).
final class RestingLightsTests: XCTestCase {
    private let spots = [
        CGRect(x: 7, y: 6, width: 14, height: 14),
        CGRect(x: 27, y: 6, width: 14, height: 14),
        CGRect(x: 47, y: 6, width: 14, height: 14),
    ]

    func testTheCirclesStepAsideForThePointerOverTheButtons() {
        XCTAssertFalse(RestingLights.drawn(spots: spots, pointer: NSPoint(x: 14, y: 13)))
        XCTAssertFalse(RestingLights.drawn(spots: spots, pointer: NSPoint(x: 54, y: 13)))
        // Between two of them: macOS lights the three together.
        XCTAssertFalse(RestingLights.drawn(spots: spots, pointer: NSPoint(x: 24, y: 13)))
    }

    func testTheyStayWithThePointerAnywhereElse() {
        XCTAssertTrue(RestingLights.drawn(spots: spots, pointer: NSPoint(x: 120, y: 13)))
        XCTAssertTrue(RestingLights.drawn(spots: spots, pointer: NSPoint(x: 14, y: 40)))
        XCTAssertTrue(RestingLights.drawn(spots: spots, pointer: nil))
        XCTAssertTrue(RestingLights.drawn(spots: [], pointer: NSPoint(x: 14, y: 13)))
    }
}
