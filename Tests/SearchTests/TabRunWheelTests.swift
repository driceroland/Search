import AppKit
import XCTest
@testable import Search

/// A mouse's wheel up or down over the run of tabs across the top, when it
/// holds more than it shows, moves it sideways (idea 1702): before, the
/// run's scroll view only went sideways and let the wheel by, and a tab
/// opened past the right edge was out of a mouse's reach.
@MainActor
final class TabRunWheelTests: XCTestCase {
    private func sideways(
        dx: CGFloat = 0,
        dy: CGFloat,
        precise: Bool = false,
        phase: NSEvent.Phase = [],
        sidebar: Bool = false,
        overflowing: Bool = true,
        overRun: Bool = true
    ) -> Bool {
        WheelSteps.sideways(
            dx: dx,
            dy: dy,
            precise: precise,
            phase: phase,
            momentum: [],
            sidebar: sidebar,
            overflowing: overflowing,
            overRun: overRun
        )
    }

    func testAWheelOverAFullRunMovesItSideways() {
        XCTAssertTrue(sideways(dy: -1))
        XCTAssertTrue(sideways(dy: 3))
        // A wheel its driver smooths into points, with no phase.
        XCTAssertTrue(sideways(dy: -4, precise: true))
    }

    func testEverythingElseStaysAsItWas() {
        // The run fits: the wheel brings spaces, as before.
        XCTAssertFalse(sideways(dy: -1, overflowing: false))
        // Past the run: the dot, the plus, the empty bar.
        XCTAssertFalse(sideways(dy: -1, overRun: false))
        // The column: its tabs scroll up and down already.
        XCTAssertFalse(sideways(dy: -1, sidebar: true))
        // A trackpad's stroke, with its phase, stays a stroke.
        XCTAssertFalse(sideways(dy: -6, precise: true, phase: .changed))
        XCTAssertFalse(sideways(dy: -6, precise: true, phase: .began))
        // Already sideways (Shift, a tilt wheel): the run's own.
        XCTAssertFalse(sideways(dx: -3, dy: 0))
        XCTAssertFalse(sideways(dx: -3, dy: 1))
    }

    func testHowFarTheRunMoves() {
        // A notch down moves on to the right, a notch up back.
        XCTAssertEqual(WheelSteps.runShift(dy: -1, precise: false), WheelSteps.notch)
        XCTAssertEqual(WheelSteps.runShift(dy: 2, precise: false), -2 * WheelSteps.notch)
        // A smoothed wheel by its points.
        XCTAssertEqual(WheelSteps.runShift(dy: -7, precise: true), 7)
        // Held between the run's ends.
        XCTAssertEqual(WheelSteps.runOrigin(at: 10, by: -50, content: 1000, shown: 200), 0)
        XCTAssertEqual(WheelSteps.runOrigin(at: 790, by: 50, content: 1000, shown: 200), 800)
        XCTAssertEqual(WheelSteps.runOrigin(at: 100, by: 24, content: 1000, shown: 200), 124)
    }

    func testTheRunsScrollViewMoves() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 100),
            styleMask: [.borderless],
            backing: .buffered,
            defer: true
        )
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        window.contentView = content
        let scroller = NSScrollView(frame: NSRect(x: 50, y: 30, width: 200, height: 30))
        scroller.hasHorizontalScroller = false
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 30))
        scroller.documentView = document
        content.addSubview(scroller)

        let found = try XCTUnwrap(SpaceSwipe.scrollView(at: NSPoint(x: 100, y: 45), in: content))
        XCTAssertTrue(found === scroller)
        XCTAssertNil(SpaceSwipe.scrollView(at: NSPoint(x: 300, y: 45), in: content))

        let before = scroller.contentView.bounds.origin.x
        SpaceSwipe.shift(found, by: WheelSteps.runShift(dy: -3, precise: false))
        XCTAssertEqual(scroller.contentView.bounds.origin.x, before + 3 * WheelSteps.notch)
        SpaceSwipe.shift(found, by: 5000)
        XCTAssertEqual(scroller.contentView.bounds.origin.x, 800)

        // One that fits isn't one to move.
        document.frame.size.width = 150
        XCTAssertNil(SpaceSwipe.scrollView(at: NSPoint(x: 100, y: 45), in: content))
    }
}
