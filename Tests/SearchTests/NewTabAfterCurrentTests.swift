import AppKit
import XCTest
@testable import Search

/// Settings › Tabs › New tab position › ⌘T opens after current too: off,
/// ⌘T's tab goes at the end as it always did; on, with After current, right
/// after the tab you're on, as a ⌘-clicked link does — after the pins from a
/// pin, after the split from a split, and never into a group. No window is
/// shown.
@MainActor
final class NewTabAfterCurrentTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func withBrowser(
        afterCurrent: Bool,
        place: NewTabPlace = .next,
        count: Int = 4,
        _ body: (Browser, [Tab]) throws -> Void
    ) rethrows {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let saved = (
            prefs.newTabAfterCurrent,
            prefs.newTabPlace,
            prefs.newTabEveryTime,
            prefs.floatingNewTab,
            prefs.newTabsArePrivate,
            prefs.usesTabGroups,
            prefs.splitView
        )
        prefs.newTabAfterCurrent = false
        prefs.newTabPlace = .next
        prefs.newTabEveryTime = false
        prefs.floatingNewTab = false
        prefs.newTabsArePrivate = false
        prefs.usesTabGroups = false
        prefs.splitView = false
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        defer {
            browser.closeAll()
            (
                prefs.newTabAfterCurrent,
                prefs.newTabPlace,
                prefs.newTabEveryTime,
                prefs.floatingNewTab,
                prefs.newTabsArePrivate,
                prefs.usesTabGroups,
                prefs.splitView
            ) = saved
        }
        for number in 1...count {
            if number > 1 {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(number)")!, title: "Tab \(number)")
        }
        prefs.newTabAfterCurrent = afterCurrent
        prefs.newTabPlace = place
        try body(browser, browser.tabs)
    }

    private func index(of id: Tab.ID?, in browser: Browser) -> Int? {
        browser.tabs.firstIndex { $0.id == id }
    }

    func testOffByDefault() {
        Store.settings.removeObject(forKey: "tabs.newAfterCurrent")
        XCTAssertFalse(Preferences().newTabAfterCurrent)
        let item = SettingsIndex.items.first { $0.id == "tabs.newAfterCurrent" }
        XCTAssertEqual(item?.within, "tabs.newPlace", "a line of New tab position, not a row of its own")
    }

    func testOffCommandTStillGoesAtTheEnd() {
        withBrowser(afterCurrent: false) { browser, tabs in
            browser.select(tabs[1])
            browser.launch()
            XCTAssertEqual(index(of: browser.activeID, in: browser), tabs.count, "at the end, as before")
        }
    }

    func testOnCommandTGoesRightAfterTheTabYouAreOn() {
        withBrowser(afterCurrent: true) { browser, tabs in
            browser.select(tabs[1])
            browser.launch()
            XCTAssertEqual(index(of: browser.activeID, in: browser), 2)
            XCTAssertEqual(browser.tabs.last?.id, tabs.last?.id)
        }
    }

    func testOnlyWithAfterCurrent() {
        withBrowser(afterCurrent: true, place: .end) { browser, tabs in
            browser.select(tabs[1])
            browser.launch()
            XCTAssertEqual(index(of: browser.activeID, in: browser), tabs.count, "Bottom stays the end")
        }
    }

    func testAnEmptyNewTabIsBroughtBesideTheTabYouAreOn() {
        withBrowser(afterCurrent: true) { browser, tabs in
            // An empty tab at the end, then back to the second tab: ⌘T goes
            // back to that empty one, brought right after it.
            browser.select(tabs[3])
            browser.prefs.newTabAfterCurrent = false
            let blank = browser.newTab()
            browser.prefs.newTabAfterCurrent = true
            XCTAssertEqual(browser.tabs.last?.id, blank.id)
            browser.select(tabs[1])
            browser.launch()
            XCTAssertEqual(browser.activeID, blank.id, "no second empty tab")
            XCTAssertEqual(index(of: blank.id, in: browser), 2)
            // ⌘T again on it: it stays where it is.
            browser.launch()
            XCTAssertEqual(index(of: blank.id, in: browser), 2)
            XCTAssertEqual(browser.tabs.filter(\.isBlank).count, 1)
        }
    }

    func testFromAPinItGoesFirstAfterThePins() {
        withBrowser(afterCurrent: true) { browser, tabs in
            let pin = Tab()
            pin.pin = "P"
            pin.home = URL(string: "https://pin.example")
            browser.insert(pin, at: 0)
            pin.restore(url: URL(string: "https://pin.example")!, title: "Pin")
            browser.select(pin)
            browser.launch()
            XCTAssertEqual(index(of: browser.activeID, in: browser), browser.pinnedCount)
            XCTAssertNil(browser.active?.pin)
        }
    }

    func testFromASplitItGoesAfterTheSplit() throws {
        try withBrowser(afterCurrent: true) { browser, tabs in
            browser.prefs.splitView = true
            browser.pair(tabs[1], with: tabs[0], onLeft: false)
            let pair = try XCTUnwrap(browser.split(for: tabs[0]))
            let last = try XCTUnwrap(browser.tabs.lastIndex { pair.contains($0.id) })
            browser.select(tabs[0])
            browser.launch()
            let new = try XCTUnwrap(index(of: browser.activeID, in: browser))
            XCTAssertEqual(new, last + 1, "after the split, not inside it")
            XCTAssertNil(browser.split(for: try XCTUnwrap(browser.active)))
            XCTAssertNotNil(browser.split(for: tabs[0]), "the split stays whole")
        }
    }

    func testFromAGroupedTabItStaysOutOfTheGroup() {
        withBrowser(afterCurrent: true) { browser, tabs in
            browser.prefs.usesTabGroups = true
            let group = browser.addTabGroup(containing: tabs[0])
            browser.move(tabs[1], toGroup: group)
            browser.select(tabs[0])
            let new = browser.newTab()
            XCTAssertNil(browser.group(of: new), "⌘T's tab is in no group")
            XCTAssertEqual(browser.tabs(in: group).map(\.id), [tabs[0].id, tabs[1].id])
        }
    }

    func testAPrivateNewTabFollowsItToo() {
        withBrowser(afterCurrent: true) { browser, tabs in
            browser.select(tabs[1])
            let shy = browser.newShyTab()
            guard browser.tabs.contains(where: { $0.id == shy.id }) else {
                return
            } // a private window of its own
            XCTAssertEqual(index(of: shy.id, in: browser), 2)
        }
    }
}
