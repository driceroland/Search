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
            XCTAssertEqual(drawn.tabs.first { $0.id == drawn.active }?.isBlank, true, "drawn with the row it lands with")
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

    func testABlankPageForABlankPageLeavesTheOneOnScreen() {
        withSpaces(2) { browser in
            let other = browser.spaces[1].id
            browser.parked[other] = Parked(tabs: [], active: nil)
            XCTAssertEqual(browser.active?.isBlank, true)
            browser.showAhead(other)
            XCTAssertNil(browser.pageAhead, "drawn the same, its field with it")
        }
    }

    private func withSpaces(_ count: Int, _ body: (Browser) -> Void) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let oldUsesSpaces = browser.prefs.usesSpaces
        let oldSpaces = browser.spaces
        defer {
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
