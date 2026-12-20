import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import Search

/// The page left on a tab switch lets go of the keys first (Secure Event
/// Input, #1911): the page switched to must still get them, and an empty
/// tab's field. ⌘1–⌘9, ⌃Tab and a click on a tab (`select`). Headless: a
/// window off screen, never shown.
@MainActor
final class TabSwitchFocusTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testKeysFollowTheTabSwitchedTo() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        defer { NSApp.setActivationPolicy(policy) }

        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        defer { browser.closeAll() }
        let first = browser.tabs[0]
        first.restore(url: URL(string: "about:blank#first")!, title: "First")
        _ = first.web
        let second = browser.newTab()
        second.restore(url: URL(string: "about:blank#second")!, title: "Second")
        _ = second.web
        let empty = browser.newTab()
        XCTAssertTrue(empty.isBlank)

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

        func settle() async throws {
            try await Task.sleep(for: .milliseconds(600))
        }
        func number(_ tab: Search.Tab) -> Int? {
            browser.tabShortcutTargets.firstIndex { $0.tab === tab }
        }
        func controlTab(to tab: Search.Tab) {
            browser.switchTabs(backwards: false)
            browser.commitTabSwitch(picking: tab.id)
        }
        func pageHasTheKeys(_ tab: Search.Tab) -> Bool {
            guard let web = tab.built, let responder = window.firstResponder as? NSView else {
                return false
            }
            return responder === web || responder.isDescendant(of: web)
        }
        func fieldHasTheKeys() -> Bool {
            guard let editor = window.firstResponder as? NSTextView else {
                return false
            }
            return editor.delegate is AddressField.Field
        }
        func what() -> String {
            String(describing: window.firstResponder)
        }

        browser.select(first)
        try await settle()
        window.makeFirstResponder(first.built)
        XCTAssertTrue(pageHasTheKeys(first), "start: \(what())")

        // ⌘2 to a page tab.
        let secondNumber = try XCTUnwrap(number(second))
        browser.select(index: secondNumber)
        try await settle()
        XCTAssertTrue(browser.active === second)
        XCTAssertTrue(pageHasTheKeys(second), "after ⌘\(secondNumber + 1): \(what())")
        XCTAssertFalse(pageHasTheKeys(first))

        // ⌃Tab back to the first page.
        controlTab(to: first)
        try await settle()
        XCTAssertTrue(browser.active === first)
        XCTAssertTrue(pageHasTheKeys(first), "after ⌃Tab to a page: \(what())")

        // ⌘N to the empty tab: its field has the keys.
        let emptyNumber = try XCTUnwrap(number(empty))
        browser.select(index: emptyNumber)
        try await settle()
        XCTAssertTrue(browser.active === empty)
        XCTAssertTrue(fieldHasTheKeys(), "after ⌘\(emptyNumber + 1) to the empty tab: \(what())")

        // ⌃Tab from the empty tab to a page.
        controlTab(to: second)
        try await settle()
        XCTAssertTrue(browser.active === second)
        XCTAssertTrue(pageHasTheKeys(second), "after ⌃Tab from the empty tab: \(what())")

        // ⌃Tab to the empty tab.
        controlTab(to: empty)
        try await settle()
        XCTAssertTrue(browser.active === empty)
        XCTAssertTrue(fieldHasTheKeys(), "after ⌃Tab to the empty tab: \(what())")

        // A click on a tab in the row.
        browser.select(first)
        try await settle()
        XCTAssertTrue(pageHasTheKeys(first), "after a click on a page tab: \(what())")
        browser.select(second)
        try await settle()
        XCTAssertTrue(pageHasTheKeys(second), "after a click on another page tab: \(what())")
        XCTAssertFalse(pageHasTheKeys(first))

        XCTAssertTrue(NSApp.windows.allSatisfy { !$0.isVisible }, "no window was shown")
    }
}
