import AppKit
import XCTest
@testable import Search

/// A pinned row's cross can delete the pin (idea 1453), off unless turned
/// on: with it off, the minus puts the pin down and keeps it, as in Arc,
/// and a pin already put down has no mark (#1050).
@MainActor
final class PinRowCrossTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOffByDefault() {
        let saved = Store.settings.object(forKey: "pins.crossDeletes")
        defer { Store.settings.set(saved, forKey: "pins.crossDeletes") }
        Store.settings.removeObject(forKey: "pins.crossDeletes")
        XCTAssertFalse(Preferences().pinCrossDeletes)
        Preferences().pinCrossDeletes = true
        XCTAssertTrue(Preferences().pinCrossDeletes)
    }

    func testTheMarkUnderThePointer() {
        XCTAssertEqual(RowCross.symbol(pinned: false, deletes: false), "xmark")
        XCTAssertEqual(RowCross.symbol(pinned: false, deletes: true), "xmark")
        XCTAssertEqual(RowCross.symbol(pinned: true, deletes: false), "minus")
        XCTAssertEqual(RowCross.symbol(pinned: true, deletes: true), "xmark")
        XCTAssertTrue(RowCross.shows(pinned: false, asleep: true, deletes: false), "A loose tab always has its cross")
        XCTAssertTrue(RowCross.shows(pinned: true, asleep: false, deletes: false))
        XCTAssertFalse(RowCross.shows(pinned: true, asleep: true, deletes: false), "Nothing left to put down (#1050)")
        XCTAssertTrue(RowCross.shows(pinned: true, asleep: true, deletes: true), "Still something to delete")
    }

    func testDeletePinTakesItAwayAndReopenBringsItBack() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.tabs.last?.restore(url: URL(string: "about:blank#1")!, title: "One")
        browser.newTab()
        browser.tabs.last?.restore(url: URL(string: "about:blank#2")!, title: "Two")
        let kept = browser.tabs[0], gone = browser.tabs[1]
        browser.pin(gone, listed: true)
        XCTAssertNotNil(gone.pin)
        let count = browser.tabs.count
        browser.deletePin(gone)
        XCTAssertFalse(browser.tabs.contains { $0.id == gone.id }, "The pin and its page are gone")
        XCTAssertEqual(browser.tabs.count, count - 1)
        XCTAssertTrue(browser.tabs.contains { $0.id == kept.id })
        XCTAssertFalse(browser.tabs.contains { $0.pin != nil }, "No pin left behind")
        // The ghost ⇧⌘T takes, reopened by itself: a window another test
        // closed would come first through reopen().
        let ghost = try XCTUnwrap(browser.ghosts.last)
        XCTAssertEqual(ghost.url.absoluteString, "about:blank#2")
        browser.reopen(ghost)
        XCTAssertEqual(browser.tabs.count, count, "⇧⌘T brings the page back")
        let back = try XCTUnwrap(browser.tabs.first { $0.id == browser.activeID })
        XCTAssertNotEqual(back.id, kept.id)
        XCTAssertNil(back.pin, "As a tab, not a pin")
    }
}
