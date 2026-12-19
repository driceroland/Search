import AppKit
import XCTest
@testable import Search

final class FloatResizeTests: XCTestCase {
    private let bounds = NSRect(x: 0, y: 0, width: 440, height: 247)

    func testAllFourCornersAndFourEdgesHitTest() {
        // Bottom corners catch well past the 14 pt corner radius.
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 18, y: 18), in: bounds), .bottomLeft)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 422, y: 18), in: bounds), .bottomRight)

        // Top corners catch outside the close (14..44) and return (396..426) buttons.
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 8, y: 239), in: bounds), .topLeft)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 20, y: 241), in: bounds), .topLeft)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 8, y: 226), in: bounds), .topLeft)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 432, y: 239), in: bounds), .topRight)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 420, y: 241), in: bounds), .topRight)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 432, y: 226), in: bounds), .topRight)

        // The close, minimize and return buttons' own squares are left alone.
        XCTAssertNil(Float.resizeHandle(at: NSPoint(x: 20, y: 220), in: bounds))
        XCTAssertNil(Float.resizeHandle(at: NSPoint(x: 65, y: 220), in: bounds))
        XCTAssertNil(Float.resizeHandle(at: NSPoint(x: 415, y: 220), in: bounds))

        // All four edges between the corners.
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 5, y: 120), in: bounds), .left)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 435, y: 120), in: bounds), .right)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 220, y: 5), in: bounds), .bottom)
        XCTAssertEqual(Float.resizeHandle(at: NSPoint(x: 220, y: 242), in: bounds), .top)

        // The middle moves the window instead of resizing it.
        XCTAssertNil(Float.resizeHandle(at: NSPoint(x: 220, y: 120), in: bounds))
        XCTAssertNil(Float.resizeHandle(at: NSPoint(x: -1, y: 10), in: bounds))
    }

    /// #2573: the corners' cursor came and went coming in from outside,
    /// since cursor rects only work in the key window and the floating
    /// window isn't key while you're in the browser. The tracking area sets
    /// the cursor too, whichever window has the keys.
    func testCursorFollowsThePointerWithoutTheKeys() {
        let options = Float.controlsTracking
        XCTAssertTrue(options.contains(.cursorUpdate))
        XCTAssertTrue(options.contains(.mouseMoved))
        XCTAssertTrue(options.contains(.activeAlways))
        XCTAssertEqual(Float.pointerHandle(at: NSPoint(x: 4, y: 4), in: bounds, docked: false), .bottomLeft)
        XCTAssertEqual(Float.pointerHandle(at: NSPoint(x: 436, y: 243), in: bounds, docked: false), .topRight)
        // The middle is the arrow, so a resize arrow left by macOS goes.
        XCTAssertNil(Float.pointerHandle(at: NSPoint(x: 220, y: 120), in: bounds, docked: false))
        // Docked, or too small for its corners: no resizing cursor at all.
        XCTAssertNil(Float.pointerHandle(at: NSPoint(x: 4, y: 4), in: bounds, docked: true))
        XCTAssertNil(Float.pointerHandle(
            at: NSPoint(x: 4, y: 4),
            in: NSRect(x: 0, y: 0, width: 50, height: 40),
            docked: false
        ))
    }

    func testDraggingStopsFlushAgainstTheScreensEdges() {
        let area = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let size = NSSize(width: 440, height: 247)
        func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            Float.kept(NSRect(origin: NSPoint(x: x, y: y), size: size), in: area)
        }
        // Inside, it goes where it is pulled.
        XCTAssertEqual(at(300, 200), NSPoint(x: 300, y: 200))
        // Past each side, it stops flush against it, and still slides along it.
        XCTAssertEqual(at(1200, 200), NSPoint(x: 1000, y: 200))
        XCTAssertEqual(at(-150, 300), NSPoint(x: 0, y: 300))
        XCTAssertEqual(at(300, 800), NSPoint(x: 300, y: 628))
        XCTAssertEqual(at(300, -90), NSPoint(x: 300, y: 0))
        // Into a corner, flush with both sides.
        XCTAssertEqual(at(2000, -400), NSPoint(x: 1000, y: 0))
        // Too big for the screen: its top left stays in view.
        let huge = Float.kept(NSRect(x: 50, y: 50, width: 1600, height: 1000), in: area)
        XCTAssertEqual(huge, NSPoint(x: 0, y: -125))
    }

    func testEachDisplayHasItsOwnEdgesAndTheDockIsNoWall() {
        // A display with its menu bar 30 tall and a Dock 77 tall along the
        // bottom, and a laptop to its right with a menu bar 32 tall.
        let main = Float.room(
            frame: NSRect(x: 0, y: 0, width: 1920, height: 1080),
            visible: NSRect(x: 0, y: 77, width: 1920, height: 973)
        )
        let laptop = Float.room(
            frame: NSRect(x: 1920, y: 0, width: 1512, height: 982),
            visible: NSRect(x: 1920, y: 0, width: 1512, height: 950)
        )
        XCTAssertEqual(main, NSRect(x: 6, y: 6, width: 1908, height: 1038))
        XCTAssertEqual(laptop, NSRect(x: 1926, y: 6, width: 1500, height: 938))

        let size = NSSize(width: 360, height: 202)
        // Down over the Dock, to the bottom of the screen, a margin in.
        XCTAssertEqual(Float.kept(NSRect(origin: NSPoint(x: 800, y: -40), size: size), in: main), NSPoint(x: 800, y: 6))
        // Under the menu bar.
        XCTAssertEqual(
            Float.kept(NSRect(origin: NSPoint(x: 800, y: 1000), size: size), in: main),
            NSPoint(x: 800, y: 842)
        )
        // The same place, held by whichever display the pointer is on.
        let moved = NSRect(origin: NSPoint(x: 1700, y: -30), size: size)
        XCTAssertEqual(Float.kept(moved, in: main), NSPoint(x: 1554, y: 6))
        XCTAssertEqual(Float.kept(moved, in: laptop), NSPoint(x: 1926, y: 6))
    }

    func testPulledPastAnEdgeItGivesLessAndLess() {
        XCTAssertEqual(Float.stretch(0), 0)
        let small = Float.stretch(10), more = Float.stretch(100), far = Float.stretch(10_000)
        XCTAssertGreaterThan(small, 0)
        XCTAssertLessThan(small, 10)
        XCTAssertLessThan(more - small, 90)
        XCTAssertLessThanOrEqual(far, 28)
        XCTAssertEqual(Float.stretch(-100), -more)
    }

    func testCornersPreserveAspectRatioAndAnchorOppositeCorner() {
        let was = NSRect(x: 200, y: 100, width: 400, height: 200)
        let ratio = was.height / was.width

        // Bottom-right: dragging right OR down grows, anchoring top-left.
        let brRight = Float.resizedFrame(
            from: was,
            by: CGVector(dx: 80, dy: 0),
            handle: .bottomRight,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(brRight.width, 480, accuracy: 0.01)
        XCTAssertEqual(brRight.height, 480 * ratio, accuracy: 0.01)
        XCTAssertEqual(brRight.minX, was.minX, accuracy: 0.01)
        XCTAssertEqual(brRight.maxY, was.maxY, accuracy: 0.01)

        let brDown = Float.resizedFrame(
            from: was,
            by: CGVector(dx: 0, dy: -40),
            handle: .bottomRight,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(brDown.width, 480, accuracy: 0.01)
        XCTAssertEqual(brDown.height, 240, accuracy: 0.01)
        XCTAssertEqual(brDown.minX, was.minX, accuracy: 0.01)
        XCTAssertEqual(brDown.maxY, was.maxY, accuracy: 0.01)

        // Bottom-left: dragging left grows, anchoring top-right.
        let bl = Float.resizedFrame(
            from: was,
            by: CGVector(dx: -80, dy: 0),
            handle: .bottomLeft,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(bl.width, 480, accuracy: 0.01)
        XCTAssertEqual(bl.maxX, was.maxX, accuracy: 0.01)
        XCTAssertEqual(bl.maxY, was.maxY, accuracy: 0.01)

        // Top-right: dragging up-right grows, anchoring bottom-left.
        let tr = Float.resizedFrame(
            from: was,
            by: CGVector(dx: 60, dy: 50),
            handle: .topRight,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(tr.width, 500, accuracy: 0.01)
        XCTAssertEqual(tr.height, 250, accuracy: 0.01)
        XCTAssertEqual(tr.minX, was.minX, accuracy: 0.01)
        XCTAssertEqual(tr.minY, was.minY, accuracy: 0.01)

        // Top-left: dragging up-left grows, anchoring bottom-right.
        let tl = Float.resizedFrame(
            from: was,
            by: CGVector(dx: -100, dy: 20),
            handle: .topLeft,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(tl.width, 500, accuracy: 0.01)
        XCTAssertEqual(tl.maxX, was.maxX, accuracy: 0.01)
        XCTAssertEqual(tl.minY, was.minY, accuracy: 0.01)

        // Shrinking straight inward along one axis also works 1:1.
        let shrink = Float.resizedFrame(
            from: was,
            by: CGVector(dx: -100, dy: 0),
            handle: .bottomRight,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(shrink.width, 300, accuracy: 0.01)
        XCTAssertEqual(shrink.minX, was.minX, accuracy: 0.01)
        XCTAssertEqual(shrink.maxY, was.maxY, accuracy: 0.01)
    }

    func testEdgesPreserveAspectRatioAndAnchorOppositeEdge() {
        let was = NSRect(x: 200, y: 100, width: 400, height: 200)

        let right = Float.resizedFrame(
            from: was,
            by: CGVector(dx: 100, dy: 30),
            handle: .right,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(right.width, 500, accuracy: 0.01)
        XCTAssertEqual(right.height, 250, accuracy: 0.01)
        XCTAssertEqual(right.minX, was.minX, accuracy: 0.01)
        XCTAssertEqual(right.midY, was.midY, accuracy: 0.01)

        let left = Float.resizedFrame(
            from: was,
            by: CGVector(dx: -100, dy: 0),
            handle: .left,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(left.width, 500, accuracy: 0.01)
        XCTAssertEqual(left.maxX, was.maxX, accuracy: 0.01)
        XCTAssertEqual(left.midY, was.midY, accuracy: 0.01)

        let top = Float.resizedFrame(
            from: was,
            by: CGVector(dx: 0, dy: 50),
            handle: .top,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(top.width, 500, accuracy: 0.01)
        XCTAssertEqual(top.height, 250, accuracy: 0.01)
        XCTAssertEqual(top.midX, was.midX, accuracy: 0.01)
        XCTAssertEqual(top.minY, was.minY, accuracy: 0.01)

        let bottom = Float.resizedFrame(
            from: was,
            by: CGVector(dx: 0, dy: -50),
            handle: .bottom,
            minWidth: 260,
            maxWidth: 1200
        )
        XCTAssertEqual(bottom.width, 500, accuracy: 0.01)
        XCTAssertEqual(bottom.height, 250, accuracy: 0.01)
        XCTAssertEqual(bottom.midX, was.midX, accuracy: 0.01)
        XCTAssertEqual(bottom.maxY, was.maxY, accuracy: 0.01)
    }

    func testResizeClampsToMinimumAndMaximumWidth() {
        let was = NSRect(x: 200, y: 100, width: 400, height: 200)
        let small = Float.resizedFrame(
            from: was,
            by: CGVector(dx: -300, dy: 0),
            handle: .bottomRight,
            minWidth: 260,
            maxWidth: 800
        )
        XCTAssertEqual(small.width, 260, accuracy: 0.01)
        XCTAssertEqual(small.height, 130, accuracy: 0.01)

        let large = Float.resizedFrame(
            from: was,
            by: CGVector(dx: -900, dy: 0),
            handle: .topLeft,
            minWidth: 260,
            maxWidth: 800
        )
        XCTAssertEqual(large.width, 800, accuracy: 0.01)
        XCTAssertEqual(large.height, 400, accuracy: 0.01)
        XCTAssertEqual(large.maxX, was.maxX, accuracy: 0.01)
        XCTAssertEqual(large.minY, was.minY, accuracy: 0.01)
    }

    @MainActor
    func testOffscreenFloatingPanelBuildsAndLaysOutWithResizeCursorRects() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let savedAway = Float.benchAway
        Float.benchAway = NSPoint(x: -25_000, y: -25_000)
        let floater = Float()
        defer {
            floater.drop()
            Float.benchAway = savedAway
        }
        floater.lift(NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 247)))
        XCTAssertTrue(floater.showing)
        let panel = NSApp.windows.first { "\(type(of: $0))" == "Panel" && $0.isVisible }
        XCTAssertNotNil(panel)
        let controls = panel?.contentView?.subviews.first { "\(type(of: $0))" == "Controls" }
        XCTAssertNotNil(controls)
        controls?.resetCursorRects()
    }
}
