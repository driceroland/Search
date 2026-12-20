import AppKit
import XCTest
@testable import Search

/// Sharing a tab's link (or several picked tabs' links) via macOS's native
/// Share sheet from the tab right-click menu, site card, or File › Share… (#1833).
@MainActor
final class TabShareTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        Browser.presentShare = nil
        for browser in browsers {
            browser.window = nil
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        for window in windows {
            window.close()
        }
        if let activationPolicy {
            NSApp.setActivationPolicy(activationPolicy)
        }
        browsers.removeAll()
        windows.removeAll()
        try await super.tearDown()
    }

    func testShareActiveAndBackgroundTabWithoutSwitchingSelection() {
        let browser = makeBrowser()
        let first = browser.tabs[0]
        first.restore(url: URL(string: "https://example.com/first")!, title: "First")
        browser.newTab()
        let second = browser.tabs[1]
        second.restore(url: URL(string: "https://example.com/second")!, title: "Second")
        browser.select(second)

        var presented: [[URL]] = []
        Browser.presentShare = { urls, _, _, _ in presented.append(urls) }

        // Default shares the active tab.
        browser.share()
        XCTAssertEqual(presented, [[URL(string: "https://example.com/second")!]])

        // Sharing a background tab sends its URL without changing the active tab.
        browser.share(first, atPointer: true)
        XCTAssertEqual(presented.last, [URL(string: "https://example.com/first")!])
        XCTAssertEqual(browser.activeID, second.id, "sharing a background tab must not switch active tab")
    }

    func testShareMultiplePickedTabsSkipsBlankAndInternalTabs() {
        let browser = makeBrowser()
        let web1 = browser.tabs[0]
        web1.restore(url: URL(string: "https://example.com/one")!, title: "One")
        browser.newTab()
        let web2 = browser.tabs[1]
        web2.restore(url: URL(string: "https://example.com/two")!, title: "Two")
        browser.newTab()
        let blank = browser.tabs[2]

        var presented: [[URL]] = []
        Browser.presentShare = { urls, _, _, _ in presented.append(urls) }

        browser.share(blank)
        XCTAssertTrue(presented.isEmpty, "a blank tab has no address to share")

        browser.share([web1, blank, web2], atPointer: true)
        XCTAssertEqual(presented, [[URL(string: "https://example.com/one")!, URL(string: "https://example.com/two")!]])
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 640, height: 420),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        browser.window = window
        windows.append(window)
        browsers.append(browser)
        return browser
    }
}
