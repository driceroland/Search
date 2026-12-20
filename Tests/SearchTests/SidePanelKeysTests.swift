import AppKit
import WebKit
import XCTest
@testable import Search

/// The side panel's page takes the keys only from a hand, never by itself as
/// its page loads: that took them from the tab beside it (idea 1432).
@MainActor
final class SidePanelKeysTests: XCTestCase {
    private func stage() -> (NSWindow, NSTextView, WKWebView) {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        // The tab's page, with the keys.
        let tab = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        let panel = WKWebView(frame: NSRect(x: 420, y: 0, width: 380, height: 600))
        root.addSubview(tab)
        root.addSubview(panel)
        window.contentView = root
        XCTAssertTrue(window.makeFirstResponder(tab))
        return (window, tab, panel)
    }

    private func load(_ web: WKWebView) {
        let done = expectation(description: "loaded")
        final class Watch: NSObject, WKNavigationDelegate {
            let done: XCTestExpectation
            init(_ done: XCTestExpectation) {
                self.done = done
            }
            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
                done.fulfill()
            }
        }
        let watch = Watch(done)
        web.navigationDelegate = watch
        web.loadHTMLString(
            "<textarea autofocus></textarea><script>document.querySelector('textarea').focus()</script>",
            baseURL: URL(string: "https://panel.example/")
        )
        wait(for: [done], timeout: 20)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        web.navigationDelegate = nil
    }

    func testAPanelPageLoadingLeavesTheTabItsKeys() {
        let (window, tab, panel) = stage()
        defer {
            window.contentView = nil
            window.close()
        }
        SidePanelPages.leaveKeys(panel)
        load(panel)
        XCTAssertTrue(window.firstResponder === tab, "the tab keeps the keys as the panel's page arrives")
        // A click or Tab still gives them to the panel: AppKit's own move.
        XCTAssertTrue(window.makeFirstResponder(panel))
        XCTAssertTrue(window.firstResponder === panel)
    }

    func testWithoutItWebKitTakesThem() throws {
        let (window, tab, panel) = stage()
        defer {
            window.contentView = nil
            window.close()
        }
        load(panel)
        // What the switch is there for; if WebKit no longer asks, the test
        // above proves nothing and says so here.
        try XCTSkipIf(window.firstResponder === tab, "WebKit no longer takes the keys as a page loads")
        XCTAssertTrue(window.firstResponder === panel)
    }
}
