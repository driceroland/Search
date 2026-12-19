import AppKit
import XCTest
@testable import Search

/// The window's glass: its blur must follow the view's size at once.
@MainActor
final class GlassPanesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testWholeBlurFollowsTheViewsSize() throws {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: 0, width: 1000, height: 700),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let glass = GlassPanes(frame: .zero)
        window.contentView?.addSubview(glass)

        glass.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        glass.layoutSubtreeIfNeeded()
        var r = GlassPanes.report(window)[0]
        XCTAssertEqual(r["hole"] as? [Double], [])
        XCTAssertEqual((r["panes"] as? [[Double]])?.first, [0, 0, 800, 600], "blur whole at once, not 0.3 s later")

        glass.frame.size = NSSize(width: 1000, height: 700)
        glass.layoutSubtreeIfNeeded()
        r = GlassPanes.report(window)[0]
        XCTAssertEqual((r["panes"] as? [[Double]])?.first, [0, 0, 1000, 700])
    }
}
