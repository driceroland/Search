import XCTest
@testable import Search

/// Previous and Next Visited Tab: each press goes one tab further along the
/// trail, rather than back and forth between two as a quick ⌃Tab does.
final class TabJumpsTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    private func trail(_ ids: UUID...) -> TabJumps {
        var jumps = TabJumps()
        ids.forEach { jumps.visit($0) }
        return jumps
    }

    private func step(_ jumps: inout TabJumps, back: Bool, usable: (UUID) -> Bool = { _ in true }) -> UUID? {
        jumps.step(back: back, usable: usable)
    }

    func testBackGoesFurtherEachPressAndForwardComesAgain() {
        var jumps = trail(a, b, c, d)
        XCTAssertEqual(step(&jumps, back: true), c)
        XCTAssertEqual(step(&jumps, back: true), b)
        XCTAssertEqual(step(&jumps, back: true), a)
        XCTAssertNil(step(&jumps, back: true), "at the start: nowhere further")
        XCTAssertEqual(step(&jumps, back: false), b)
        XCTAssertEqual(step(&jumps, back: false), c)
        XCTAssertEqual(step(&jumps, back: false), d)
        XCTAssertNil(step(&jumps, back: false))
    }

    func testATabIsInTheTrailOnceWhereYouLastWereOnIt() {
        // A, B, A, B: back from B is A, and then nothing, not B again.
        var jumps = trail(a, b, a, b)
        XCTAssertEqual(jumps.trail, [a, b])
        XCTAssertEqual(step(&jumps, back: true), a)
        XCTAssertNil(step(&jumps, back: true))
    }

    func testGoingElsewhereAfterWalkingBackDropsTheStepsAhead() {
        var jumps = trail(a, b, c)
        _ = step(&jumps, back: true)
        _ = step(&jumps, back: true)
        jumps.visit(d)
        XCTAssertEqual(jumps.trail, [a, d])
        XCTAssertNil(step(&jumps, back: false))
        XCTAssertEqual(step(&jumps, back: true), a)
    }

    func testTabsOutOfReachArePassedOverButKept() {
        var jumps = trail(a, b, c, d)
        // B and C closed or in another space.
        XCTAssertEqual(step(&jumps, back: true, usable: { $0 != self.b && $0 != self.c }), a)
        XCTAssertEqual(jumps.trail, [a, b, c, d])
        XCTAssertEqual(step(&jumps, back: false, usable: { $0 != self.b }), c, "its space back: there again")
    }

    func testNothingToGoToLeavesTheTrailWhereItWas() {
        var jumps = trail(a, b)
        XCTAssertNil(step(&jumps, back: true, usable: { _ in false }))
        XCTAssertEqual(jumps.index, 1)
        XCTAssertEqual(step(&jumps, back: true), a)
    }

    func testBackAndForwardListsNearestFirst() {
        var jumps = trail(a, b, c, d)
        _ = step(&jumps, back: true)
        _ = step(&jumps, back: true)
        XCTAssertEqual(jumps.backList { _ in true }, [a])
        XCTAssertEqual(jumps.forwardList { _ in true }, [c, d])
        XCTAssertEqual(jumps.forwardList { $0 != c }, [d], "the unusable left out")
    }

    func testGoingToATabOfTheTrailKeepsTheStepsAhead() {
        var jumps = trail(a, b, c, d)
        XCTAssertTrue(jumps.go(to: a))
        jumps.visit(a)
        XCTAssertEqual(jumps.trail, [a, b, c, d])
        XCTAssertEqual(step(&jumps, back: false), b)
        XCTAssertFalse(jumps.go(to: UUID()))
        XCTAssertEqual(jumps.index, 1)
    }

    func testTheTrailIsKeptShort() {
        var jumps = TabJumps()
        for _ in 0..<(TabJumps.limit + 20) { jumps.visit(UUID()) }
        XCTAssertEqual(jumps.trail.count, TabJumps.limit)
        XCTAssertEqual(jumps.index, TabJumps.limit - 1)
    }
}

/// The commands on a real window: going to tabs, then walking back and on.
@MainActor
final class TabJumpsBrowserTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testPreviousVisitedTabWalksBackOneTabEachPress() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        for number in 1...4 {
            if number > 1 { browser.newTab() }
            browser.tabs.last?.restore(url: try XCTUnwrap(URL(string: "https://example.com/\(number)")), title: "Tab \(number)")
        }
        let tabs = browser.tabs
        for tab in [tabs[0], tabs[2], tabs[1], tabs[3]] { browser.select(tab) }

        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, tabs[1].id)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, tabs[2].id, "a second press goes further, not back again")
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, tabs[1].id)

        // Closed while walked past: skipped on the way back.
        browser.close(tabs[2])
        browser.select(tabs[1])
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, tabs[0].id)
    }
}

/// ⌘K before typing: six tabs in the order Previous and Next Visited Tab go
/// to them, the tab Previous Visited Tab goes to picked.
@MainActor
final class SummonTrailTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func pages(_ count: Int) throws -> Browser {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        for number in 1...count {
            if number > 1 { browser.newTab() }
            browser.tabs.last?.restore(url: try XCTUnwrap(URL(string: "https://example.com/\(number)")), title: "Tab \(number)")
        }
        return browser
    }

    func testBeforeWalkingBackItIsTheSixLookedAtLast() throws {
        let browser = try pages(8)
        defer { browser.closeAll() }
        let tabs = browser.tabs
        for tab in tabs { browser.select(tab) }
        browser.summon()
        XCTAssertEqual(browser.offers.compactMap(\.tab), tabs.dropLast().reversed().prefix(6).map(\.id))
        XCTAssertEqual(browser.picked, 0)
    }

    func testAfterWalkingBackTheStepsAheadAreAboveThePickedRow() throws {
        let browser = try pages(5)
        defer { browser.closeAll() }
        let tabs = browser.tabs
        for tab in tabs { browser.select(tab) }
        browser.jumpTab(back: true)
        browser.jumpTab(back: true)
        XCTAssertEqual(browser.activeID, tabs[2].id)
        browser.summon()
        XCTAssertEqual(browser.offers.compactMap(\.tab), [tabs[4], tabs[3], tabs[1], tabs[0]].map(\.id))
        XCTAssertEqual(browser.picked, 2, "the one Previous Visited Tab goes to")

        browser.take(browser.offers[3])
        XCTAssertEqual(browser.activeID, tabs[0].id)
        browser.jumpTab(back: false)
        XCTAssertEqual(browser.activeID, tabs[1].id, "the steps ahead are still there")

        browser.summon()
        browser.typed = "Tab 5"
        XCTAssertEqual(browser.offers.compactMap(\.tab), [tabs[4].id], "typing filters as before")
    }
}
