import AppKit
import XCTest
@testable import Search

/// An empty space's blank tab is made when the swipe first draws it, and
/// frontBlank takes that same tab when the space lands (#2222).
@MainActor
final class BlankAheadTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testAnEmptySpaceComesInOnTheBlankTabItOpensOn() {
        withSpaces(2) { browser in
            let other = browser.spaces[1].id
            browser.parked[other] = Parked(tabs: [], active: nil)
            let drawn = browser.arrivingRow(other)
            XCTAssertEqual(
                drawn.tabs.first { $0.id == drawn.active }?.isBlank,
                true,
                "drawn with the row it lands with"
            )
            XCTAssertEqual(browser.arrivingRow(other).active, drawn.active, "the same tab each time it is drawn")
            browser.switchSpace(to: other)
            XCTAssertEqual(browser.activeID, drawn.active, "landed on the tab that was drawn")
            XCTAssertNil(browser.blanksAhead[other])
        }
    }

    func testForgettingASpaceDiscardsOnlyItsUnclaimedPreview() {
        withSpaces(3) { browser in
            let removed = browser.spaces[1].id, kept = browser.spaces[2].id
            for id in [removed, kept] {
                browser.parked[id] = Parked(tabs: [], active: nil)
                _ = browser.arrivingRow(id)
                browser.mapScrolled[id] = 42
            }
            let preview = browser.blanksAhead[kept]
            XCTAssertNotNil(browser.blanksAhead[removed])
            browser.forget(space: removed)
            XCTAssertNil(browser.blanksAhead[removed])
            XCTAssertNil(browser.mapScrolled[removed])
            XCTAssertTrue(browser.blanksAhead[kept] === preview)
            XCTAssertEqual(browser.mapScrolled[kept], 42)
        }
    }

    func testARowWithATabInFrontIsDrawnAsItIs() {
        withSpaces(2) { browser in
            let other = browser.spaces[1].id
            let tab = Tab()
            defer { tab.close() }
            browser.parked[other] = Parked(tabs: [tab], active: tab.id)
            let drawn = browser.arrivingRow(other)
            XCTAssertEqual(drawn.tabs.map(\.id), [tab.id])
            XCTAssertEqual(drawn.active, tab.id)
            XCTAssertNil(browser.blanksAhead[other])
        }
    }

    func testSettingsWaitsForTheRowsToStopBeforeDrawing() {
        withSpaces(2) { browser in
            let home = browser.spaceID
            let other = browser.spaces[1].id
            browser.active?.setAddressOptimistically(URL(string: "https://example.org")!)
            let settings = Tab()
            settings.show(InternalPage(.settings))
            browser.parked[other] = Parked(tabs: [settings], active: settings.id)
            let start = browser.aheadDrawn.value
            browser.showAhead(other)
            XCTAssertTrue(browser.pageAhead === settings)
            XCTAssertEqual(browser.aheadDrawn.value, start, "no New Tab fade halfway to Settings")
            XCTAssertEqual(browser.spaceID, home)
        }
    }

    func testWebToBlankDrawsBeforeActivationAndBackOnReversal() {
        withSpaces(2) { browser in
            let other = browser.spaces[1].id
            let web = browser.active
            web?.setAddressOptimistically(URL(string: "https://example.org")!)
            browser.parked[other] = Parked(tabs: [], active: nil)
            let start = browser.aheadDrawn.value
            browser.showAhead(other)
            XCTAssertEqual(browser.pageAhead?.isBlank, true)
            XCTAssertEqual(browser.aheadDrawn.value, start + 1)
            XCTAssertTrue(browser.active === web)
            XCTAssertFalse(browser.fieldShowing)
            browser.showAhead(other)
            XCTAssertEqual(browser.aheadDrawn.value, start + 1)
            browser.showAhead(browser.spaceID)
            XCTAssertNil(browser.pageAhead)
            XCTAssertEqual(browser.aheadDrawn.value, start + 2)
            XCTAssertTrue(browser.active === web)
        }
    }

    func testBlankToWebAndOnToAnotherBlankBeforeLanding() {
        withSpaces(3) { browser in
            let blank = browser.active
            let web = Tab()
            web.setAddressOptimistically(URL(string: "https://example.org")!)
            // A failed page still draws as a web tab, without revive() starting
            // a WebKit load that outlives this synchronous test.
            web.failure = "Offline"
            let other = browser.spaces[1].id
            let last = browser.spaces[2].id
            browser.parked[other] = Parked(tabs: [web], active: web.id)
            browser.parked[last] = Parked(tabs: [], active: nil)
            let start = browser.aheadDrawn.value
            browser.showAhead(other)
            XCTAssertTrue(browser.pageAhead === web)
            XCTAssertNil(web.built)
            XCTAssertEqual(browser.aheadDrawn.value, start + 1)
            browser.showAhead(last)
            XCTAssertNil(browser.pageAhead)
            XCTAssertTrue(browser.active === blank)
            XCTAssertEqual(browser.aheadDrawn.value, start + 2)
        }
    }

    func testABlankPageForABlankPageLeavesTheOneOnScreen() {
        withSpaces(2) { browser in
            let other = browser.spaces[1].id
            browser.parked[other] = Parked(tabs: [], active: nil)
            XCTAssertEqual(browser.active?.isBlank, true)
            let start = browser.aheadDrawn.value
            browser.showAhead(other)
            XCTAssertEqual(browser.aheadDrawn.value, start)
            XCTAssertNil(browser.pageAhead, "drawn the same, its field with it")
        }
    }

    private func withSpaces(_ count: Int, _ body: (Browser) -> Void) {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        defer { NSApp.setActivationPolicy(policy) }
        let browser = Browser(record: WindowRecord())
        let oldUsesSpaces = browser.prefs.usesSpaces
        let oldSpaces = browser.spaces
        defer {
            // Unclaimed previews live outside the parked rows closed by closeAll().
            for tab in browser.blanksAhead.values {
                tab.close()
            }
            browser.closeAll()
            browser.prefs.usesSpaces = oldUsesSpaces
            browser.spaces = oldSpaces
        }
        browser.prefs.usesSpaces = true
        let first = browser.spaceID
        browser.spaces = [Space(id: first, name: "First", colour: 1)]
            + (1..<max(1, count)).map { Space(id: UUID(), name: "Space \($0)", colour: 2) }
        browser.closeAll()
        browser.showRow([], active: nil, blank: true)
        body(browser)
    }
}
