import AppKit
import SearchPluginAPI
import SwiftUI
import WebKit
import XCTest
@testable import Search

/// With a developer tools package loaded, ⌘T from a page gives the new
/// tab's field the keys, after the tools were opened and closed, and ⌘L
/// gives them again (#1962). The stage used to be made again at every
/// switch between a page and an empty tab, the field twice, and the one
/// left standing was never the one asked: no keys until Search quit.
/// Headless: a window off screen, never shown, no package installed (a
/// stand-in takes the loaded one's place).
@MainActor
final class DevToolsStageFocusTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testNewTabFieldHasTheKeysAfterTheToolsWereOpenedAndClosed() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        defer { NSApp.setActivationPolicy(policy) }
        let plugin = StandInPackage()
        DevToolsPackages.shared.standIn = plugin
        defer { DevToolsPackages.shared.standIn = nil }

        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        defer { browser.closeAll() }
        let page = browser.tabs[0]
        page.restore(url: URL(string: "about:blank#page")!, title: "Page")
        _ = page.web

        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        browser.window = window
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
        }
        try await Task.sleep(for: .milliseconds(400))

        // ⌥⌘I and ⌥⌘I again: the panel docked beside the page, then gone.
        plugin.dock = NSView()
        DevToolsPackages.shared.invalidate()
        try await Task.sleep(for: .milliseconds(300))
        plugin.dock = nil
        DevToolsPackages.shared.invalidate()
        try await Task.sleep(for: .milliseconds(300))

        for round in 1...2 {
            // ⌘T from a page.
            if round == 2 {
                browser.select(page)
                try await Task.sleep(for: .milliseconds(300))
                XCTAssertTrue(browser.active === page && page.built != nil, "back on the page")
            }
            browser.newTab()
            try await Task.sleep(for: .milliseconds(800))
            XCTAssertTrue(
                fieldHasTheKeys(window),
                "round \(round), after ⌘T: \(String(describing: window.firstResponder))"
            )

            // ⌘L on the empty tab, the keys gone elsewhere first.
            window.makeFirstResponder(nil)
            browser.giveFieldTheKeys()
            try await Task.sleep(for: .milliseconds(400))
            XCTAssertTrue(
                fieldHasTheKeys(window),
                "round \(round), after ⌘L: \(String(describing: window.firstResponder))"
            )
        }
        XCTAssertTrue(NSApp.windows.allSatisfy { !$0.isVisible }, "no window was shown")
    }

    private func fieldHasTheKeys(_ window: NSWindow) -> Bool {
        guard let editor = window.firstResponder as? NSTextView else {
            return false
        }
        return editor.delegate is AddressField.Field
    }
}

/// A package as Search sees one, doing nothing but put up a panel when told.
@MainActor
private final class StandInPackage: NSObject, SearchDevToolsPlugin {
    static var apiVersion: Int {
        SearchDevToolsAPI.version
    }
    override init() {}
    var dock: NSView?
    func start(host: SearchDevToolsHost) {}
    func shutdown() {}
    func menuItems() -> [[String: String]] {
        []
    }
    func open(_ item: String, webView: WKWebView) {}
    func close(webView: WKWebView) {}
    func isOpen(webView: WKWebView) -> Bool {
        dock != nil
    }
    func keyDown(_ event: NSEvent, webView: WKWebView) -> Bool {
        false
    }
    func inspect(at point: NSPoint, webView: WKWebView) -> Bool {
        false
    }
    func dockView(webView: WKWebView) -> NSView? {
        dock
    }
    func dockPlacement(webView: WKWebView) -> [String: Any]? {
        ["edge": "bottom", "size": 300]
    }
    func setDockSize(_ size: Double, webView: WKWebView) {}
    func barView(webView: WKWebView) -> NSView? {
        nil
    }
    func viewportSize(webView: WKWebView) -> NSValue? {
        nil
    }
    func scripts(webView: WKWebView) -> [WKUserScript] {
        []
    }
    func didReceiveResponse(_ response: URLResponse, webView: WKWebView) {}
    func tabWillUnload(webView: WKWebView) {}
    func perform(
        _ command: String,
        arguments: [String: Any],
        webView: WKWebView?,
        completion: @escaping ([String: Any]) -> Void
    ) {
        completion([:])
    }
}
