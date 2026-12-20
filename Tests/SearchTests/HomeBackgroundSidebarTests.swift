import AppKit
import XCTest
@testable import Search

/// Home background behind the sidebar or tab strip (Settings › Themes, #1807):
/// off by default; when turned on with an active theme on a blank tab, paints
/// seamlessly across the window behind translucent chrome, and steps aside on
/// web pages, internal pages, Split View, or glass.
@MainActor
final class HomeBackgroundSidebarTests: XCTestCase {
    private var browsers: [Browser] = []
    private var restorePrefs: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for browser in browsers {
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        restorePrefs?()
        if let activationPolicy {
            NSApp.setActivationPolicy(activationPolicy)
        }
        browsers.removeAll()
        try await super.tearDown()
    }

    func testOffByDefaultAndActiveOnlyOnBlankTabsWithATheme() {
        let browser = makeBrowser()
        let prefs = browser.prefs

        // Off by default even with a theme chosen.
        prefs.homeTheme = .gradient
        XCTAssertFalse(prefs.homeThemeBehindSidebar, "new switch must be off by default")
        XCTAssertFalse(browser.homeBehindChrome)

        // Turning it on with an active theme on a blank tab activates full-window chrome.
        prefs.homeThemeBehindSidebar = true
        XCTAssertTrue(browser.active?.isBlank == true)
        XCTAssertTrue(browser.homeBehindChrome)

        // Turning the Home theme off disables it immediately.
        prefs.homeTheme = .off
        XCTAssertFalse(browser.homeBehindChrome)
        prefs.homeTheme = .gradient
        XCTAssertTrue(browser.homeBehindChrome)

        // Navigating to a web page turns it off so pages keep opaque chrome.
        browser.active?.restore(url: URL(string: "https://example.com")!, title: "Example")
        XCTAssertFalse(browser.homeBehindChrome)

        // Opening a fresh blank tab brings it back.
        browser.newTab()
        XCTAssertTrue(browser.active?.isBlank == true)
        XCTAssertTrue(browser.homeBehindChrome)

        // Opening an internal page (e.g. Settings) turns it off.
        browser.tuning = true
        XCTAssertFalse(browser.homeBehindChrome)
    }

    func testStepsAsideUnderGlassAndSplitView() throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        prefs.homeTheme = .solid
        prefs.homeThemeBehindSidebar = true
        XCTAssertTrue(browser.homeBehindChrome)

        // Glass owns the window ground, so Home behind chrome yields to it.
        prefs.glass = true
        XCTAssertFalse(browser.homeBehindChrome)
        prefs.glass = false
        XCTAssertTrue(browser.homeBehindChrome)

        // Split View lets each pane paint its own BlankWall inside its card.
        prefs.splitView = true
        let first = browser.tabs[0]
        first.restore(url: URL(string: "https://example.com")!, title: "Example")
        browser.newTab()
        let second = try XCTUnwrap(browser.tabs.last)
        XCTAssertTrue(second.isBlank)
        browser.pair(second, with: first, onLeft: false)
        browser.focusPane(second)
        XCTAssertNotNil(browser.activeSplit)
        XCTAssertTrue(browser.active?.isBlank == true)
        XCTAssertFalse(browser.homeBehindChrome)
    }

    func testFindASettingFindsHomeThemeBySidebarAndTranslucent() {
        for query in ["sidebar", "behind", "translucent"] {
            let hits = SettingsIndex.find(query)
            XCTAssertTrue(
                hits.contains { $0.id == "home.theme" },
                "Find a setting should surface home.theme for '\(query)'"
            )
        }
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let keys = ["home.theme", "home.theme.image", "home.theme.behindSidebar", "window.glass", "tabs.split"]
        let savedObjects = keys.map { ($0, Store.settings.object(forKey: $0)) }
        let previous = (
            prefs.homeTheme,
            prefs.homeThemeImage,
            prefs.homeThemeBehindSidebar,
            prefs.glass,
            prefs.splitView
        )
        restorePrefs = {
            (
                prefs.homeTheme,
                prefs.homeThemeImage,
                prefs.homeThemeBehindSidebar,
                prefs.glass,
                prefs.splitView
            ) = previous
            for (key, value) in savedObjects {
                if let value {
                    Store.settings.set(value, forKey: key)
                } else {
                    Store.settings.removeObject(forKey: key)
                }
            }
        }
        prefs.homeTheme = .off
        prefs.homeThemeBehindSidebar = false
        prefs.glass = false
        prefs.splitView = false
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        return browser
    }
}
