import AppKit
import WebKit
import XCTest
@testable import Search

/// #1910: an agent's page in the room off every screen (PageRoom) counts
/// as seen, so its animation frames run and a UI that fades in shows; out
/// of the room it is as any page again. The room is the app's own window,
/// borderless and far off every screen, never key.
@MainActor
final class PageRoomSeenTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func visibility(_ web: WKWebView) async throws -> String {
        try await web.evaluateJavaScript("document.visibilityState") as? String ?? "?"
    }

    func testAPageInTheRoomIsSeenAndOutOfItIsNot() async throws {
        _ = NSApplication.shared
        let room = PageRoom.shared.made()
        let page = PageView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: WKWebViewConfiguration())
        room.contentView?.addSubview(page)
        defer { page.removeFromSuperview() }
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let inRoom = try await visibility(page)
        XCTAssertEqual(inRoom, "visible")
        page.removeFromSuperview()
        try await Task.sleep(nanoseconds: 1_000_000_000)
        let out = try await visibility(page)
        XCTAssertEqual(out, "hidden")
    }
}
