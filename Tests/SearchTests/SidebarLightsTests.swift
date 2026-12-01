import XCTest
@testable import Search

/// The traffic lights set elsewhere with Sidebar sizing (experimental):
/// where they always were while it is off, its two sliders while it is on,
/// and the column's first row giving the doors after them the same room.
@MainActor
final class SidebarLightsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheLightsMoveOnlyWithSidebarSizingOn() {
        let prefs = Shared.prefs
        let previous = (prefs.tabsLayout, prefs.sidebarSizing)
        defer {
            (prefs.tabsLayout, prefs.sidebarSizing) = previous
            prefs.resetSidebarSizes()
        }
        prefs.tabsLayout = .left
        prefs.sidebarSizing = false
        prefs.setSidebarSize(40, for: .lightsLeft)
        prefs.setSidebarSize(30, for: .lightsTop)
        XCTAssertEqual(Lights.centre, CGPoint(x: Lights.homeX, y: Metrics.strip / 2), "off: where they always were")
        XCTAssertEqual(Lights.shift, 0)

        prefs.sidebarSizing = true
        XCTAssertEqual(Lights.centre, CGPoint(x: 40, y: 30))
        XCTAssertEqual(Lights.shift, 40 - Lights.homeX)
        let width: CGFloat = 320
        XCTAssertEqual(SideBar.lights(width, fullScreen: false, fold: false, prefs: prefs), Metrics.sideLights + Lights.shift,
                       "the doors after them keep their room")

        prefs.setSidebarSize(500, for: .lightsLeft)
        XCTAssertEqual(Lights.centre.x, SidebarMeasure.lightsLeft.range.upperBound, "held to its range")
    }
}
