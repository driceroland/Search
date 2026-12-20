import AppKit
import XCTest
@testable import Search

/// #2627: a window that leaves its pins out (Pinless.swift). The pins stay in
/// its row; only drawing, the number keys and the menus pass them by.
@MainActor
final class PinlessWindowTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffAsItComesAndNoMenuItemUntilTurnedOn() throws {
        try withPinsAndOneTab { browser, _, _ in
            let prefs = browser.prefs
            let saved = prefs.tabsOutPinless
            defer { prefs.tabsOutPinless = saved }
            prefs.tabsOutPinless = false
            Store.settings.removeObject(forKey: "tabs.outPinless")
            XCTAssertFalse(Preferences().tabsOutPinless, "off unless turned on")
            XCTAssertFalse(browser.offersPinless, "nobody who never turned it on sees Hide Pins")
            XCTAssertFalse(
                browser.newWindowRecord().pinless == true,
                "a dragged-out window keeps its pins with the switch off"
            )
            prefs.tabsOutPinless = true
            XCTAssertTrue(browser.offersPinless)
            XCTAssertEqual(browser.newWindowRecord().pinless, true)
        }
    }

    func testHiddenPinsLeaveTheDrawnRowAndTheNumberKeys() throws {
        try withPinsAndOneTab { browser, pins, loose in
            XCTAssertFalse(browser.squarePins.isEmpty && browser.listedPins.isEmpty, "pins shown to start with")
            browser.pinless = true
            XCTAssertTrue(browser.hidesPins)
            XCTAssertTrue(browser.squarePins.isEmpty)
            XCTAssertTrue(browser.listedPins.isEmpty)
            XCTAssertTrue(browser.drawnTabs.contains { $0.id == loose.id })
            XCTAssertFalse(browser.drawnTabs.contains { $0.pin != nil }, "no pin in the drawn row")
            XCTAssertFalse(browser.tabShortcutTargets.contains { $0.tab.pin != nil }, "⌘1–⌘9 pass over them")
            XCTAssertEqual(browser.tabs.filter { $0.pin != nil }.map(\.id), pins.map(\.id), "the row still holds them")
            XCTAssertTrue(browser.offersPinless, "Show Pins is offered in a window without them")
            browser.pinless = false
            XCTAssertFalse(browser.squarePins.isEmpty && browser.listedPins.isEmpty, "back again")
        }
    }

    func testAPinInFrontGivesWayWhenPinsGo() throws {
        try withPinsAndOneTab { browser, pins, loose in
            browser.select(pins[0])
            XCTAssertEqual(browser.activeID, pins[0].id)
            browser.pinless = true
            XCTAssertEqual(browser.activeID, loose.id, "the open tab looked at last")
        }
    }

    func testTheWindowRecordKeepsTheChoice() throws {
        var record = WindowRecord()
        record.pinless = true
        let data = try JSONEncoder().encode(record)
        XCTAssertEqual(try JSONDecoder().decode(WindowRecord.self, from: data).pinless, true)
        let old = try JSONEncoder().encode(WindowRecord())
        XCTAssertNil(try JSONDecoder().decode(WindowRecord.self, from: old).pinless, "a line written before it: shown")
    }

    private func withPinsAndOneTab(_ body: (Browser, [Tab], Tab) throws -> Void) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer {
            browser.pinless = false
            for tab in browser.tabs where tab.pin != nil {
                browser.unpin(tab)
            }
            browser.closeAll()
        }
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
        try body(browser, browser.tabs.filter { $0.pin != nil }, loose)
    }
}
