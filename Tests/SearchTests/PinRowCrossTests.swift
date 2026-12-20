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

    func testCloseTabDisabledOnAlreadyAsleepPins() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let savedGoHome = browser.prefs.pinsGoHome
        let savedPeek = browser.prefs.pinsPeek
        browser.prefs.pinsGoHome = false
        browser.prefs.pinsPeek = false
        defer {
            for tab in browser.tabs where tab.pin != nil {
                browser.unpin(tab)
            }
            browser.prefs.pinsGoHome = savedGoHome
            browser.prefs.pinsPeek = savedPeek
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }

        browser.tabs.last?.restore(url: URL(string: "https://one.example/")!, title: "One")
        browser.newTab()
        browser.tabs.last?.restore(url: URL(string: "https://two.example/")!, title: "Two")
        let loose = browser.tabs[0], pin = browser.tabs[1]
        loose.wake()
        pin.wake()
        browser.pin(pin, listed: true)

        // Awake pin and loose tabs (even asleep) can be closed.
        XCTAssertTrue(browser.canClose(loose))
        XCTAssertTrue(browser.canClose(pin))
        loose.rest()
        XCTAssertTrue(loose.asleep)
        XCTAssertTrue(browser.canClose(loose), "Closing an asleep loose tab deletes it")

        // Putting the pin down leaves nothing left for Close Tab to do (#1914).
        browser.close(pin)
        XCTAssertTrue(pin.asleep)
        XCTAssertFalse(browser.canClose(pin), "Close Tab is disabled on an already-asleep pin")

        // If pinsGoHome is on and an asleep pin wandered off its pinned address,
        // Close Tab still has work to do (resetting it home) until it is back home.
        browser.prefs.pinsGoHome = true
        pin.setAddressOptimistically(URL(string: "https://two.example/article")!)
        XCTAssertTrue(pin.asleep)
        XCTAssertTrue(browser.canClose(pin))
        browser.close(pin)
        XCTAssertFalse(browser.canClose(pin), "Once back at its pinned address, Close Tab disables again")
    }

    func testCloseTabRespectsPinnedSplitPartnerState() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let savedSplit = browser.prefs.splitView
        let savedGoHome = browser.prefs.pinsGoHome
        let savedPeek = browser.prefs.pinsPeek
        browser.prefs.splitView = true
        browser.prefs.pinsGoHome = false
        browser.prefs.pinsPeek = false
        defer {
            for tab in browser.tabs where tab.pin != nil {
                browser.unpin(tab)
            }
            browser.prefs.splitView = savedSplit
            browser.prefs.pinsGoHome = savedGoHome
            browser.prefs.pinsPeek = savedPeek
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }

        browser.tabs.last?.restore(url: URL(string: "https://left.example/")!, title: "Left")
        browser.newTab()
        browser.tabs.last?.restore(url: URL(string: "https://right.example/")!, title: "Right")
        browser.newTab()
        browser.tabs.last?.restore(url: URL(string: "https://other.example/")!, title: "Other")
        let left = browser.tabs[0], right = browser.tabs[1]
        _ = left.web
        _ = right.web
        browser.pair(left, with: right, onLeft: false)
        browser.pin(left)
        XCTAssertNotNil(browser.pinnedPair(of: left))

        // If one side of a pinned pair is asleep while the partner is awake,
        // Close Tab still puts the awake partner down.
        left.rest()
        XCTAssertTrue(left.asleep)
        XCTAssertFalse(right.asleep)
        XCTAssertTrue(browser.canClose(left))
        XCTAssertTrue(browser.canClose(right))

        // Once the whole pair is put down, Close Tab disables on both sides.
        browser.close(left)
        XCTAssertTrue(left.asleep)
        XCTAssertTrue(right.asleep)
        XCTAssertFalse(browser.canClose(left))
        XCTAssertFalse(browser.canClose(right))
    }
}
