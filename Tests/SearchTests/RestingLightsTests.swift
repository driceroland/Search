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

    /// #2800: before macOS 26 a button's frame is taller than the circle in
    /// it, and filled whole it showed as a grey ring around the lit button.
    func testTheCircleIsTheButtonsNotItsFrames() {
        XCTAssertEqual(RestingLights.disc(in: CGRect(x: 7, y: 6, width: 14, height: 16)),
                       CGRect(x: 8, y: 8, width: 12, height: 12))
        XCTAssertEqual(RestingLights.disc(in: spots[0]), spots[0], "macOS 26: the circle fills its frame")
    }

    /// #2484: the tracking area's enter and exit decide, not the window's
    /// last reading of the pointer, which can be stale with the app behind;
    /// coming back from hidden starts afresh.
    @MainActor
    func testTheTrackingAreasWordDecides() throws {
        let lights = RestingLights(frame: NSRect(x: 0, y: 0, width: 80, height: 28))
        lights.spots = spots
        let enter = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                                         windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        let exit = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0,
                                                        windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        XCTAssertFalse(lights.over)
        lights.mouseEntered(with: enter)
        XCTAssertTrue(lights.over)
        lights.mouseExited(with: exit)
        XCTAssertFalse(lights.over)
        lights.mouseEntered(with: enter)
        lights.viewDidUnhide()
        XCTAssertFalse(lights.over)
    }
}
