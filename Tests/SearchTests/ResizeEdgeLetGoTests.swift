import AppKit
import XCTest
@testable import Search

/// The column's edge pill shows only under the pointer or while held: let go
/// with the pointer elsewhere (a pull that ended off the edge sends no exit),
/// the edge asks where the pointer is and puts the pill out.
@MainActor
final class ResizeEdgeLetGoTests: XCTestCase {
    func testLetGoAwayFromTheEdgePutsTheHoverOut() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        let view = ResizeEdgeCursor.EdgeCursorView(frame: NSRect(x: 100, y: 0, width: 12, height: 200))
        window.contentView?.addSubview(view)
        var states: [Bool] = []
        view.hover = { states.append($0) }

        view.resync(pointer: NSPoint(x: 105, y: 50))
        XCTAssertTrue(view.inside, "on the edge")
        view.resync(pointer: NSPoint(x: 105, y: 50))
        XCTAssertEqual(states, [true], "no repeat while still on it")
        view.resync(pointer: NSPoint(x: 40, y: 50))
        XCTAssertFalse(view.inside, "let go well away from it")
        XCTAssertEqual(states, [true, false])
    }
}

/// The edge moving away from a pointer that stays still (the folded column
/// sliding back) sends no exit: the edge keeps asking where the pointer is
/// while it counts as on it, and puts the pill out when it is hidden.
@MainActor
final class ResizeEdgeMovedAwayTests: XCTestCase {
    func testHiddenEdgePutsTheHoverOut() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        let view = ResizeEdgeCursor.EdgeCursorView(frame: NSRect(x: 100, y: 0, width: 12, height: 200))
        window.contentView?.addSubview(view)
        var states: [Bool] = []
        view.hover = { states.append($0) }
        view.resync(pointer: NSPoint(x: 105, y: 50))
        XCTAssertTrue(view.inside)
        view.isHidden = true
        XCTAssertFalse(view.inside, "a hidden edge is not under the pointer")
        XCTAssertEqual(states, [true, false])
    }

    func testEdgeTakenOutOfTheWindowPutsTheHoverOut() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        let view = ResizeEdgeCursor.EdgeCursorView(frame: NSRect(x: 100, y: 0, width: 12, height: 200))
        window.contentView?.addSubview(view)
        view.resync(pointer: NSPoint(x: 105, y: 50))
        XCTAssertTrue(view.inside)
        view.removeFromSuperview()
        XCTAssertFalse(view.inside, "out of the window, nothing is on it")
    }
}
