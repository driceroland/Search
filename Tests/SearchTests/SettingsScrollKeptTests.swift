import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A Settings tab gone back to opens as far down as it was read (reported
/// by email): only the tab on screen is drawn, and it came back at the top
/// of its section. Headless: a window off screen, never shown.
@MainActor
final class SettingsScrollKeptTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// The scroll view SwiftUI draws Settings' section in: the tallest one.
    private func sectionScroll(in view: NSView) -> NSScrollView? {
        var found: [NSScrollView] = []
        func walk(_ view: NSView) {
            if let scroll = view as? NSScrollView { found.append(scroll) }
            view.subviews.forEach(walk)
        }
        walk(view)
        return found.max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
    }

    func testTheKeeperSaysWhereItWasAndGoesBackThere() async throws {
        _ = NSApplication.shared
        var said: CGFloat?
        func host(_ offset: CGFloat?) -> NSWindow {
            let content = ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<80) { Text("row \($0)").frame(height: 30) }
                }
                .frame(maxWidth: .infinity)
                .scrollKept(offset) { said = $0 }
            }
            .frame(width: 300, height: 400)
            let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 300, height: 400),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: content)
            window.contentView?.layoutSubtreeIfNeeded()
            return window
        }

        let first = host(nil)
        try await Task.sleep(for: .milliseconds(700))
        let scroll = try XCTUnwrap(sectionScroll(in: try XCTUnwrap(first.contentView)))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 500))
        scroll.reflectScrolledClipView(scroll.contentView)
        XCTAssertEqual(said ?? -1, 500, accuracy: 1)
        first.contentView = nil
        first.close()

        let second = host(500)
        defer { second.contentView = nil; second.close() }
        try await Task.sleep(for: .milliseconds(300))
        let again = try XCTUnwrap(sectionScroll(in: try XCTUnwrap(second.contentView)))
        XCTAssertEqual(again.contentView.bounds.origin.y, 500, accuracy: 1)
    }

    func testASettingsTabKeepsItsPlaceAcrossATabSwitch() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        defer { NSApp.setActivationPolicy(policy) }

        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        defer { browser.closeAll() }
        let page = browser.tabs[0]
        page.restore(url: URL(string: "about:blank#page")!, title: "Page")

        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 600),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
        }
        func settle() async throws { try await Task.sleep(for: .milliseconds(700)) }

        let settings = browser.show(InternalPage(.settings, SettingsPanel.Page.privacy.rawValue))
        try await settle()
        let scroll = try XCTUnwrap(sectionScroll(in: try XCTUnwrap(window.contentView)))
        let reach = (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height
        XCTAssertGreaterThan(reach, 200, "Privacy should be taller than the window")
        let down = min(reach, 600) - 20
        scroll.contentView.scroll(to: NSPoint(x: 0, y: down))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await Task.sleep(for: .milliseconds(100))
        let key = SettingsPanel.scrollKey(tab: settings.id, page: .privacy)
        XCTAssertEqual(browser.settingsScrolls[key] ?? -1, down, accuracy: 1)

        browser.select(page)
        try await settle()
        browser.select(settings)
        try await settle()

        let back = try XCTUnwrap(sectionScroll(in: try XCTUnwrap(window.contentView)))
        XCTAssertEqual(back.contentView.bounds.origin.y, down, accuracy: 1, "Settings came back at its top")
    }
}
