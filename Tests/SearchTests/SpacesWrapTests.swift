import AppKit
import XCTest
@testable import Search

/// Wrap spaces at the ends: off by default the New Space card still comes
/// past the last; on, the spaces go round (#2271, idea 449).
@MainActor
final class SpacesWrapTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testRingGapGoesTheShortWayWhenWrapping() {
        XCTAssertEqual(Browser.ringGap(3, count: 4, wraps: true), -1)
        XCTAssertEqual(Browser.ringGap(-3, count: 4, wraps: true), 1)
        XCTAssertEqual(Browser.ringGap(1, count: 2, wraps: true), 1, "two spaces: the other is next")
        XCTAssertEqual(Browser.ringGap(3, count: 4, wraps: false), 3)
        XCTAssertEqual(Browser.ringGap(5, count: 1, wraps: true), 5)
    }

    func testTwoSpacesDrawTheOtherOnBothSidesWhenWrapping() {
        let a = UUID(), b = UUID()
        let plain = SideBar.mapPages([a, b], wraps: false, at: 0) { $0 }
        XCTAssertEqual(plain.map(\.slot), [0, 1])
        let round = SideBar.mapPages([a, b], wraps: true, at: 0) { $0 == 0 ? 0 : 1 }
        XCTAssertEqual(round.map(\.slot), [0, 1, -1], "the other ready either way")
        XCTAssertEqual(round.map(\.index), [0, 1, 1])
    }

    func testWrapIsOffUnlessAskedFor() {
        withSpaces(2) { browser in
            XCTAssertFalse(browser.prefs.wrapSpaces)
            XCTAssertFalse(browser.spacesWrap)
            XCTAssertTrue(browser.drawsPage(after: 1), "past the last still draws the New Space card")
            browser.prefs.wrapSpaces = true
            XCTAssertTrue(browser.spacesWrap)
            XCTAssertFalse(browser.drawsPage(after: 1), "no card while they go round")
            XCTAssertEqual(browser.spaceIndex(1, step: 1), 0)
            XCTAssertEqual(browser.spaceIndex(0, step: -1), 1)
            browser.cardComing = true
            XCTAssertFalse(browser.spacesWrap, "card on its way stops the loop")
            browser.cardComing = false
            browser.makingSpace = true
            XCTAssertFalse(browser.spacesWrap)
            browser.makingSpace = false
        }
    }

    func testOneSpaceStillOpensTheCard() {
        withSpaces(1) { browser in
            browser.prefs.wrapSpaces = true
            XCTAssertFalse(browser.spacesWrap, "nothing to go round")
            XCTAssertTrue(browser.drawsPage(after: 0))
        }
    }

    private func withSpaces(_ count: Int, _ body: (Browser) -> Void) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let oldUsesSpaces = browser.prefs.usesSpaces
        let oldWrap = browser.prefs.wrapSpaces
        let oldSpaces = browser.spaces
        defer {
            browser.closeAll()
            browser.prefs.usesSpaces = oldUsesSpaces
            browser.prefs.wrapSpaces = oldWrap
            browser.spaces = oldSpaces
            browser.makingSpace = false
            browser.cardComing = false
        }
        browser.prefs.usesSpaces = true
        browser.prefs.wrapSpaces = false
        while browser.spaces.count < count {
            browser.addSpace(named: "Wrap \(browser.spaces.count)")
        }
        while browser.spaces.count > count {
            browser.deleteSpace(browser.spaces.last!.id)
        }
        body(browser)
    }
}
