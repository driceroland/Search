import XCTest
@testable import Search

/// ⌘ and a mouse wheel's notch zoom the page with the switch on (#2451).
final class WheelZoomTests: XCTestCase {
    private func notch(
        command: Bool = true,
        others: Bool = false,
        precise: Bool = false,
        phased: Bool = false,
        deltaY: CGFloat = 1
    ) -> WheelZoom.Notch {
        WheelZoom.Notch(command: command, otherModifiers: others, precise: precise, phased: phased, deltaY: deltaY)
    }

    func testCommandAndANotchZoomOnlyWithTheSwitchOn() throws {
        XCTAssertNil(WheelZoom.factor(notch(), on: false), "off: the page's")
        XCTAssertEqual(try XCTUnwrap(WheelZoom.factor(notch(deltaY: 1), on: true)), 1.1, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(WheelZoom.factor(notch(deltaY: -3), on: true)), 1 / 1.1, accuracy: 0.0001)
    }

    func testOnlyAPlainWheelWithCommandAlone() {
        XCTAssertNil(WheelZoom.factor(notch(command: false), on: true), "no ⌘: a scroll")
        XCTAssertNil(WheelZoom.factor(notch(others: true), on: true), "⌘ with another key: the page's")
        XCTAssertNil(WheelZoom.factor(notch(precise: true), on: true), "a trackpad pinches instead")
        XCTAssertNil(WheelZoom.factor(notch(phased: true), on: true), "a gesture, not a notch")
        XCTAssertNil(WheelZoom.factor(notch(deltaY: 0), on: true), "sideways")
    }
}
