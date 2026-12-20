import AppKit
import XCTest
@testable import Search

/// #1577: the last tab that isn't a pin closed, with only pins beside it,
/// leaves a new tab rather than taking you into a pin, as it comes, with
/// nothing set (Settings › Tabs › Leave a new tab when the last tab closes,
/// on since 26 Nov 2026). Turned off, a pin is picked, as before.
@MainActor
final class LastTabNewTabTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOnAsItComes() {
        let store = Store.settings
        let saved = store.object(forKey: "tabs.newAfterLast")
        defer {
            if let saved {
                store.set(saved, forKey: "tabs.newAfterLast")
            } else {
                store.removeObject(forKey: "tabs.newAfterLast")
            }
        }
        store.removeObject(forKey: "tabs.newAfterLast")
        XCTAssertTrue(Preferences().newTabAfterLast)
        store.set(false, forKey: "tabs.newAfterLast")
        XCTAssertFalse(Preferences().newTabAfterLast, "turned off, it stays off")
    }

    func testTheLastTabBesidePinsLeavesANewTab() throws {
        try withPinsAndOneTab(newTabAfterLast: true) { browser, pins, tab in
            browser.closeTab(tab)
            let now = try XCTUnwrap(browser.active)
            XCTAssertNil(now.pin, "not a pin")
            XCTAssertTrue(now.isBlank, "a new tab")
            XCTAssertEqual(browser.tabs.filter { $0.pin != nil }.map(\.id), pins.map(\.id), "the pins stay")
            XCTAssertFalse(browser.tabs.contains { $0.id == tab.id })
        }
    }

    func testFloatingFieldAfterLastCloseHasNoTileAndGoesAwayOnPickingAPin() throws {
        try withPinsAndOneTab(newTabAfterLast: true) { browser, pins, tab in
            let prefs = browser.prefs
            let saved = (prefs.floatingNewTab, prefs.usesTabGroups)
            defer { (prefs.floatingNewTab, prefs.usesTabGroups) = saved }
            prefs.floatingNewTab = true
            browser.closeTab(tab)
            let field = try XCTUnwrap(browser.active)
            XCTAssertTrue(browser.fieldShowing)
            for groups in [false, true] {
                prefs.usesTabGroups = groups
                XCTAssertTrue(browser.looseRow.isEmpty)
                XCTAssertEqual(browser.displayedTabs.map(\.id), pins.map(\.id))
                XCTAssertEqual(browser.shownTabs.map(\.id), pins.map(\.id))
                let row = Parked(tabs: browser.tabs, active: field.id, splits: [])
                XCTAssertTrue(row.drawn(groupsOn: groups, splitView: false).loose.isEmpty)
            }
            browser.select(pins[0], taking: true)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
            XCTAssertEqual(browser.activeID, pins[0].id)
            XCTAssertEqual(browser.tabs.map(\.id), pins.map(\.id))
        }
    }

    func testDraftLeftInFloatingFieldKeepsItsTab() throws {
        try withPinsAndOneTab(newTabAfterLast: true) { browser, pins, tab in
            let saved = browser.prefs.floatingNewTab
            defer { browser.prefs.floatingNewTab = saved }
            browser.prefs.floatingNewTab = true
            browser.closeTab(tab)
            let field = try XCTUnwrap(browser.active)
            browser.typed = "unfinished"
            browser.select(pins[0])
            XCTAssertEqual(browser.looseRow.map(\.id), [field.id])
            browser.select(field)
            XCTAssertEqual(browser.typed, "unfinished")
        }
    }

    func testLastPageFieldShowsATileWhenUsedOrWhenFloatingIsOff() throws {
        try withPinsAndOneTab(newTabAfterLast: true) { browser, _, tab in
            let saved = browser.prefs.floatingNewTab
            defer { browser.prefs.floatingNewTab = saved }
            browser.prefs.floatingNewTab = true
            browser.closeTab(tab)
            let field = try XCTUnwrap(browser.active)
            browser.prefs.floatingNewTab = false
            XCTAssertEqual(browser.looseRow.map(\.id), [field.id])
            browser.prefs.floatingNewTab = true
            field.setAddressOptimistically(try XCTUnwrap(URL(string: "https://example.com/next")))
            XCTAssertEqual(browser.looseRow.map(\.id), [field.id])
        }
    }

    /// ⌘T over a pin still open, then ⌘W: back to that pin, the window kept.
    /// The empty tab isn't a page, and closing it closed the window.
    func testAnEmptyTabBesideAnOpenPinGoesBackToIt() throws {
        try withPinsAndOneTab(newTabAfterLast: true) { browser, pins, tab in
            browser.closeTab(tab)
            let pin = pins[0]
            browser.select(pin)
            XCTAssertFalse(pin.asleep, "the pin is open")
            browser.newTab()
            let fresh = try XCTUnwrap(browser.active)
            XCTAssertTrue(fresh.isBlank)
            browser.closeTab(fresh)
            XCTAssertEqual(browser.active?.id, pin.id, "back to the open pin")
            XCTAssertFalse(browser.tabs.contains { $0.id == fresh.id }, "the empty tab is gone")
        }
    }

    /// ⌘T over a pin still open, a page, then ⌘W, with Closing a tab goes
    /// back to the one before: back to that pin, as any tab closed goes back
    /// (#1767). Without it, a new tab, as for the last tab beside pins (#537).
    func testAPageOpenedOverAnOpenPinGoesBackToItWhenAsked() throws {
        for goesBack in [true, false] {
            try withPinsAndOneTab(newTabAfterLast: true) { browser, pins, tab in
                let saved = browser.prefs.closeGoesBack
                defer { browser.prefs.closeGoesBack = saved }
                browser.prefs.closeGoesBack = goesBack
                browser.closeTab(tab)
                let pin = pins[0]
                browser.select(pin)
                XCTAssertFalse(pin.asleep, "the pin is open")
                browser.newTab()
                let page = try XCTUnwrap(browser.active)
                page.restore(url: URL(string: "https://example.com/page")!, title: "Page")
                XCTAssertFalse(page.isBlank)
                browser.closeTab(page)
                XCTAssertFalse(browser.tabs.contains { $0.id == page.id })
                if goesBack {
                    XCTAssertEqual(browser.active?.id, pin.id, "back to the pin it came from")
                } else {
                    XCTAssertNil(browser.active?.pin, "switch off: a new tab, not a pin")
                    XCTAssertEqual(browser.active?.isBlank, true)
                }
            }
        }
    }

    func testTurnedOffAPinIsPicked() throws {
        try withPinsAndOneTab(newTabAfterLast: false) { browser, pins, tab in
            browser.closeTab(tab)
            XCTAssertNotNil(browser.active?.pin, "a pin, as before")
        }
    }

    private func withPinsAndOneTab(newTabAfterLast: Bool, _ body: (Browser, [Tab], Tab) throws -> Void) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let store = Store.settings
        let saved = store.object(forKey: "tabs.newAfterLast")
        defer {
            for tab in browser.tabs where tab.pin != nil {
                browser.unpin(tab)
            }
            browser.closeAll()
            if let saved {
                store.set(saved, forKey: "tabs.newAfterLast")
            } else {
                store.removeObject(forKey: "tabs.newAfterLast")
            }
            prefs.newTabAfterLast = Preferences().newTabAfterLast
        }
        prefs.newTabAfterLast = newTabAfterLast
        for number in 1...3 {
            if number > 1 {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "https://example.com/\(number)")!, title: "Tab \(number)")
        }
        let tabs = browser.tabs
        browser.pin(tabs[0])
        browser.pin(tabs[1])
        let loose = try XCTUnwrap(browser.tabs.first { $0.pin == nil })
        browser.select(loose)
        // Every other tab that isn't a pin closed: this one is the last.
        for other in browser.tabs where other.pin == nil && other.id != loose.id {
            browser.close(other)
        }
        XCTAssertEqual(browser.tabs.filter { $0.pin == nil }.map(\.id), [loose.id])
        XCTAssertEqual(browser.active?.id, loose.id)
        try body(browser, browser.tabs.filter { $0.pin != nil }, loose)
    }
}
