import AppKit
import XCTest
@testable import Search

/// The small window's line along its top is its title bar: a double-click
/// there fills the screen and back, as on any window's. The page's view took
/// the clicks the title bar would have had, and a double-click did nothing.
@MainActor
final class LittleTitleBarTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    /// What a press at `point` (the window's) lands on.
    private func hit(_ point: NSPoint, in window: NSWindow) -> NSView? {
        guard let frame = window.contentView?.superview else {
            return nil
        }
        return frame.hitTest(frame.convert(point, from: nil))
    }

    func testTheLineIsTitleBarAndOpenInIsNot() throws {
        let saved = Store.settings.object(forKey: "little.frame")
        defer { Store.settings.set(saved, forKey: "little.frame") }
        Store.settings.removeObject(forKey: "little.frame")
        let browser = Browser(record: WindowRecord())
        LittleWindow.show(try XCTUnwrap(URL(string: "about:blank")), for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.all.last)
        defer { little.close() }
        let window = try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))

        let size = try XCTUnwrap(window.contentView?.bounds.size)
        let line = size.height - 17
        // The middle of the line, where the site is named, and the empty run
        // beside it: title bar, which answers the double-click itself.
        for x in [size.width / 2, 120] {
            let view = hit(NSPoint(x: x, y: line), in: window)
            XCTAssertTrue(view is DragStrip.Strip, "x \(x): \(String(describing: view))")
        }
        // Open in, at the trailing end, is its own to press.
        XCTAssertFalse(hit(NSPoint(x: size.width - 40, y: line), in: window) is DragStrip.Strip)
        // The page below the line is the page's.
        XCTAssertFalse(hit(NSPoint(x: size.width / 2, y: size.height / 2), in: window) is DragStrip.Strip)
    }

    /// While the spaces menu under Open in's chevron is open, a click on the
    /// line closes it, as a click anywhere off it does: no strip to take it.
    func testNoStripWhileTheSpacesMenuIsOpen() throws {
        let browser = Browser(record: WindowRecord())
        LittleWindow.show(try XCTUnwrap(URL(string: "about:blank")), for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.all.last)
        defer { little.close() }
        let window = try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber))
        little.spaces.open = true
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))

        let size = try XCTUnwrap(window.contentView?.bounds.size)
        XCTAssertFalse(hit(NSPoint(x: size.width / 2, y: size.height - 17), in: window) is DragStrip.Strip)
    }
}
