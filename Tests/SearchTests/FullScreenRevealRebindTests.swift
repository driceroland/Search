import AppKit
import XCTest
@testable import Search

/// One full-screen reveal to a window (FullScreenReveal.of), rebound to
/// whichever browser a trade puts in it.
@MainActor
final class FullScreenRevealRebindTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOneRevealPerWindowRebound() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let a = Browser(record: WindowRecord()), b = Browser(record: WindowRecord())
        let first = FullScreenReveal.of(window, browser: a)
        first.entering()
        a.revealInset = 24
        let second = FullScreenReveal.of(window, browser: b)
        second.entering()
        XCTAssertTrue(first === second, "one reveal per window")
        XCTAssertEqual(window.titlebarAccessoryViewControllers.count, 1, "no second accessory")
        XCTAssertEqual(a.revealInset, 0, "the browser that left has no inset")
    }

    /// Two windows trading browsers: the one rebound last must not zero the
    /// browser the other window's reveal now follows.
    func testTradeKeepsTheInsetOfTheBrowserNowInTheOtherWindow() {
        func window() -> NSWindow {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                styleMask: [.titled, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            return window
        }
        let one = window(), two = window()
        let a = Browser(record: WindowRecord()), b = Browser(record: WindowRecord())
        _ = FullScreenReveal.of(one, browser: a)
        _ = FullScreenReveal.of(two, browser: b)
        _ = FullScreenReveal.of(one, browser: b)
        b.revealInset = 24
        _ = FullScreenReveal.of(two, browser: a)
        XCTAssertEqual(b.revealInset, 24, "b is followed in the other window now")
    }
}
