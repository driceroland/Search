import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class OmniboxTransitionTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testFloatingFieldReopensAndDismissesWithAndWithoutSplitView() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.floatingNewTab, prefs.splitView, prefs.sidebar)
        defer {
            browser.closeAll()
            prefs.floatingNewTab = saved.0
            prefs.splitView = saved.1
            prefs.sidebar = saved.2
        }
        prefs.floatingNewTab = true
        prefs.sidebar = false
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.go(to: URL(string: "about:blank")!)
        // The empty fixture has no non-empty WebKit frame to reveal it.
        tab.web.showFirstFrame()

        for splitView in [false, true] {
            prefs.splitView = splitView
            let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
                                  styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ContentView(browser: browser))
            window.orderFrontRegardless()
            defer {
                ContentView.forget(browser)
                window.contentView = nil
                window.close()
            }
            try await Task.sleep(for: .milliseconds(400))
            let count = browser.tabs.count
            for _ in 0..<2 {
                browser.launch()
                try await Task.sleep(for: .milliseconds(600))
                XCTAssertTrue(browser.launching)
                XCTAssertEqual(browser.tabs.count, count)
                XCTAssertEqual(browser.activeID, tab.id)
                let content = try XCTUnwrap(window.contentView)
                let field = try XCTUnwrap(addressField(in: content))
                let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
                XCTAssertTrue(window.firstResponder === editor)

                browser.dismiss()
                try await Task.sleep(for: .milliseconds(400))
                XCTAssertFalse(browser.launching)
                XCTAssertNil(addressField(in: content))
                XCTAssertTrue(window.firstResponder === tab.web)
                let point = tab.web.convert(NSPoint(x: tab.web.bounds.midX, y: tab.web.bounds.midY), to: content.superview)
                let hit = content.hitTest(point)
                XCTAssertTrue(hit === tab.web || hit?.isDescendant(of: tab.web) == true,
                              "The mounted, empty omnibox must not intercept page clicks (split: \(splitView))")
            }
        }
    }

    func testBlankFieldUsesTheWindowCenterWhenRequested() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.fieldOnWindow, prefs.splitView, prefs.sidebar, prefs.sidePosition, prefs.cards)
        defer {
            browser.closeAll()
            (prefs.fieldOnWindow, prefs.splitView, prefs.sidebar, prefs.sidePosition, prefs.cards) = saved
        }
        prefs.fieldOnWindow = false
        prefs.splitView = true
        prefs.sidebar = true
        prefs.cards = false
        browser.folded = false
        browser.newTab()

        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1200, height: 800),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: ContentView(browser: browser))
        window.contentView = content
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
        }

        func fieldFrame() throws -> CGRect {
            let field = try XCTUnwrap(addressField(in: content))
            return field.convert(field.bounds, to: content)
        }

        for side in [SidebarPosition.left, .right] {
            prefs.sidePosition = side
            prefs.fieldOnWindow = false
            try await Task.sleep(for: .milliseconds(450))
            let pageField = try fieldFrame()
            let offset = (side == .left ? prefs.columnWidth : -prefs.columnWidth) / 2
            XCTAssertEqual(pageField.midX, content.bounds.midX + offset, accuracy: 2)

            prefs.fieldOnWindow = true
            try await Task.sleep(for: .milliseconds(450))
            let windowField = try fieldFrame()
            XCTAssertEqual(windowField.midX, content.bounds.midX, accuracy: 2)
            XCTAssertEqual(windowField.midY, pageField.midY, accuracy: 2)
        }

        browser.newTab()
        try await Task.sleep(for: .milliseconds(400))
        let field = try XCTUnwrap(addressField(in: content))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertTrue(window.firstResponder === editor)
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                characters: "q", charactersIgnoringModifiers: "q", isARepeat: false, keyCode: 12))
        editor.keyDown(with: key)
        XCTAssertEqual(browser.typed, "q")

        let page = try XCTUnwrap(browser.active)
        page.go(to: try XCTUnwrap(URL(string: "about:blank")))
        browser.startSplit()
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertTrue(browser.active?.isBlank == true && browser.activeSplit != nil)
        let left = page.web.convert(page.web.bounds, to: content)
        let right = try fieldFrame()
        XCTAssertGreaterThan(right.midX, content.bounds.midX + 30)
        XCTAssertEqual(right.midX, (left.maxX + content.bounds.maxX - prefs.columnWidth) / 2, accuracy: 8)
    }

    func testBlankSidebarInsetMathAndNarrowWindowClearance() async throws {
        // Wide window: full-window centering leaves plenty of room beside the sidebar.
        XCTAssertEqual(Omnibox.blankSidebarInset(windowWidth: 1200, sidebarWidth: 220), 0)
        // Narrow window (e.g. 752 pt with 220 pt sidebar): shifts clear of the sidebar.
        XCTAssertEqual(Omnibox.blankSidebarInset(windowWidth: 752, sidebarWidth: 220), 220)
        // No sidebar visible: no inset.
        XCTAssertEqual(Omnibox.blankSidebarInset(windowWidth: 752, sidebarWidth: 0), 0)

        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.fieldOnWindow, prefs.splitView, prefs.sidebar, prefs.sidePosition, prefs.cards)
        defer {
            browser.closeAll()
            (prefs.fieldOnWindow, prefs.splitView, prefs.sidebar, prefs.sidePosition, prefs.cards) = saved
        }
        prefs.sidebar = true
        prefs.cards = false
        browser.folded = false
        browser.newTab()

        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 700, height: 600),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: ContentView(browser: browser))
        window.contentView = content
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
        }

        let sidebarWidth = prefs.laidColumnWidth
        for splitView in [true, false] {
            prefs.splitView = splitView
            for fieldOnWindow in [true, false] {
                prefs.fieldOnWindow = fieldOnWindow
                for side in [SidebarPosition.left, .right] {
                    prefs.sidePosition = side
                    try await Task.sleep(for: .milliseconds(350))
                    let field = try XCTUnwrap(addressField(in: content))
                    let frame = field.convert(field.bounds, to: content)
                    if side == .left {
                        XCTAssertGreaterThanOrEqual(frame.minX, sidebarWidth,
                                                    "Field overlapped left sidebar (split: \(splitView), windowCenter: \(fieldOnWindow))")
                        XCTAssertLessThanOrEqual(frame.maxX, content.bounds.maxX)
                    } else {
                        XCTAssertLessThanOrEqual(frame.maxX, content.bounds.maxX - sidebarWidth,
                                                 "Field overlapped right sidebar (split: \(splitView), windowCenter: \(fieldOnWindow))")
                        XCTAssertGreaterThanOrEqual(frame.minX, 0)
                    }
                }
            }
        }
    }

    private func addressField(in view: NSView) -> AddressField.Field? {
        if let field = view as? AddressField.Field { return field }
        return view.subviews.compactMap { addressField(in: $0) }.first
    }
}
