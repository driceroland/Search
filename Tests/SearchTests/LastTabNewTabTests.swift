import AppKit
import XCTest
@testable import Search

/// Closing the last regular tab selects a pin by default, or clears the
/// window. An earlier choice to leave a new tab beside pins still applies.
@MainActor
final class LastTabNewTabTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffAsItComes() {
        let store = Store.settings
        let saved = store.object(forKey: "tabs.newAfterLast")
        defer { if let saved { store.set(saved, forKey: "tabs.newAfterLast") } else { store.removeObject(forKey: "tabs.newAfterLast") } }
        store.removeObject(forKey: "tabs.newAfterLast")
        XCTAssertFalse(Preferences().newTabAfterLast)
        store.set(true, forKey: "tabs.newAfterLast")
        XCTAssertTrue(Preferences().newTabAfterLast, "turned on, it stays on")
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

    func testLastViewedPinIsPicked() throws {
        try withPinsAndOneTab(newTabAfterLast: false) { browser, pins, tab in
            let pin = pins[0]
            pin.touch(at: Date().addingTimeInterval(-1))
            pins[1].touch(at: Date().addingTimeInterval(-2))
            browser.closeTab(tab)
            XCTAssertEqual(browser.active?.id, pin.id)
            XCTAssertFalse(pin.asleep)
            XCTAssertFalse(browser.tabs.contains { $0.pin == nil }, "no new tab")
        }
    }

    /// A blank tab beside pins all put down: to a pin, not closing the window.
    func testAnEmptyTabBesideSleepingPinsGoesToAPin() throws {
        try withPinsAndOneTab(newTabAfterLast: false) { browser, pins, tab in
            for pin in pins { pin.rest() }
            browser.newTab()
            let fresh = try XCTUnwrap(browser.active)
            XCTAssertTrue(fresh.isBlank)
            browser.closeTab(tab)
            browser.select(fresh)
            browser.closeTab(fresh)
            XCTAssertNotNil(browser.active?.pin, "a pin, woken")
            XCTAssertFalse(browser.tabs.contains { $0.pin == nil }, "no new tab")
        }
    }

    /// The last open pin put down with nothing else open: the window empty,
    /// the pins still there, rather than a new tab or another pin (the bounce).
    func testThePinPutDownLastLeavesTheWindowEmpty() throws {
        try withPinsAndOneTab(newTabAfterLast: false) { browser, pins, tab in
            browser.closeTab(tab)
            let pin = try XCTUnwrap(browser.active)
            XCTAssertNotNil(pin.pin)
            for other in pins where other.id != pin.id { other.rest() }
            browser.closeTab(pin)
            XCTAssertNil(browser.active, "nothing in front")
            XCTAssertEqual(browser.tabs.filter { $0.pin != nil }.count, pins.count, "the pins stay")
            XCTAssertFalse(browser.tabs.contains { $0.pin == nil }, "no new tab")
            browser.pinsChanged(in: browser.spaceID)
            XCTAssertNil(browser.active)
            let address = try XCTUnwrap(URL(string: "about:blank#new"))
            browser.submit(address: address)
            XCTAssertEqual(browser.active?.address, address)
            XCTAssertNil(browser.active?.pin)
            XCTAssertTrue(pin.asleep)
        }
    }

    func testProgrammaticCloseLeavesSleepingPinsAlone() throws {
        try withPinsAndOneTab(newTabAfterLast: false) { browser, pins, tab in
            XCTAssertTrue(pins.allSatisfy(\.asleep))
            browser.close(tab, wakingPins: false)
            XCTAssertNil(browser.active)
            XCTAssertEqual(browser.tabs.map(\.id), pins.map(\.id))
            XCTAssertTrue(pins.allSatisfy(\.asleep))
        }
    }

    func testPageCloseReturnsOnlyToAnAwakePinnedOpener() throws {
        for awake in [false, true] {
            try withPinsAndOneTab(newTabAfterLast: false) { browser, pins, tab in
                let opener = pins[0]
                if awake {
                    browser.select(opener)
                    browser.select(tab)
                }
                tab.opener = opener.id
                browser.webViewDidClose(tab.web)
                XCTAssertFalse(browser.tabs.contains { $0 === tab })
                XCTAssertEqual(browser.activeID, awake ? opener.id : nil)
                XCTAssertEqual(opener.asleep, !awake)
            }
        }
    }

    func testTabSwitchingSelectsABackgroundTabFromAnEmptyWindow() throws {
        try withPinsAndOneTab(newTabAfterLast: false) { browser, _, tab in
            let prefs = browser.prefs
            let saved = prefs.tabKeysLeaveOutPins
            defer { prefs.tabKeysLeaveOutPins = saved }
            prefs.tabKeysLeaveOutPins = false
            browser.close(tab, wakingPins: false)
            let address = try XCTUnwrap(URL(string: "about:blank#background"))
            let background = browser.open(address, foreground: false)
            XCTAssertNil(browser.active)
            browser.step(1)
            XCTAssertTrue(browser.active === background)
            browser.activeID = nil
            browser.step(-1)
            XCTAssertTrue(browser.active === background)
            browser.activeID = nil
            browser.switchTabs(backwards: false)
            XCTAssertTrue(browser.active === background)
        }
    }

    func testTakingSuggestionWithNoActiveTabOpensItInFront() throws {
        try withPinsAndOneTab(newTabAfterLast: false) { browser, pins, tab in
            browser.close(tab, wakingPins: false)
            let address = try XCTUnwrap(URL(string: "about:blank#suggestion"))
            browser.take(Suggestion(key: "suggestion", title: "Suggestion", url: address, kind: .visited))
            XCTAssertEqual(browser.active?.address, address)
            XCTAssertNil(browser.active?.pin)
            XCTAssertTrue(pins.allSatisfy(\.asleep))
        }
    }

    /// The window's only tab, a page, with no pin: the window left empty.
    func testTheOnlyPageClosedLeavesTheWindowEmpty() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        try withTabs(pins: 0, newTabAfterLast: false) { browser, _, tab in
            let saved = browser.prefs.closesWindowWithLastPage
            defer { browser.prefs.closesWindowWithLastPage = saved }
            browser.prefs.closesWindowWithLastPage = false
            browser.closeFront()
            XCTAssertTrue(browser.tabs.isEmpty)
            XCTAssertNil(browser.active)
            browser.launch()
            XCTAssertEqual(browser.tabs.count, 1)
            XCTAssertEqual(browser.active?.isBlank, true)
        }
    }

    private func withPinsAndOneTab(newTabAfterLast: Bool, _ body: (Browser, [Tab], Tab) throws -> Void) throws {
        try withTabs(pins: 2, newTabAfterLast: newTabAfterLast, body)
    }

    private func withTabs(pins count: Int, newTabAfterLast: Bool, _ body: (Browser, [Tab], Tab) throws -> Void) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let store = Store.settings
        let saved = store.object(forKey: "tabs.newAfterLast")
        let previousPreference = prefs.newTabAfterLast
        let previousPins = Pins.defs(browser.spaceID)
        let previousRow = browser.readRow(browser.spaceID)
        defer {
            browser.closeAll()
            Pins.set(browser.spaceID, previousPins, from: browser)
            browser.writeRow(browser.spaceID, previousRow, now: true)
            prefs.newTabAfterLast = previousPreference
            store.set(saved, forKey: "tabs.newAfterLast")
        }
        prefs.newTabAfterLast = newTabAfterLast
        for tab in browser.tabs { tab.close() }
        let pins = try (0..<count).map { index in
            let address = try XCTUnwrap(URL(string: "about:blank#pin-\(index)"))
            let tab = Tab()
            tab.restore(url: address, title: "Pin \(index)")
            tab.pin = "\(index)"
            tab.home = address
            return tab
        }
        let loose = Tab()
        loose.restore(url: try XCTUnwrap(URL(string: "about:blank#tab")), title: "Tab")
        browser.showRow(pins + [loose], active: loose.id)
        try body(browser, pins, loose)
    }
}
