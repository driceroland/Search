import AppKit
import WebKit
import XCTest
@testable import Search

/// A video in WebKit's full screen, its Space moved to a bigger screen: the
/// window grows and the page has to grow with it. Real full screen can't be
/// entered in a test run, so a view stands in for WebKit's own.
@MainActor
final class FullScreenPageFollowsWindowTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testThePageFollowsTheFullScreenWindowAndKeepsItsSizeOnTheWayBack() {
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 1512, height: 982))
        let page = PageView(frame: holder.bounds, configuration: WKWebViewConfiguration())
        holder.addSubview(page)
        XCTAssertEqual(page.autoresizingMask, [])

        page.followsFullScreenWindow(true)
        holder.setFrameSize(NSSize(width: 2560, height: 1080))
        XCTAssertEqual(page.frame, holder.bounds)

        // Asked twice, the mask from before is still the one put back.
        page.followsFullScreenWindow(true)
        page.followsFullScreenWindow(false)
        XCTAssertEqual(page.autoresizingMask, [])
        holder.setFrameSize(NSSize(width: 1512, height: 982))
        XCTAssertEqual(page.frame.size, NSSize(width: 2560, height: 1080))
    }
}
