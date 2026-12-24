import AppKit
import XCTest
@testable import Search

@MainActor
final class TabSwitcherTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTenDistinctCardsRespectBackAndBehindPreference() {
        let switcher = TabSwitcher()
        defer { switcher.reset() }
        let back = Tab(bench: true)
        defer { back.close() }
        let ids = (0..<100).map { _ in UUID() }
        let row = [ids[0], ids[0], back.id] + ids
        switcher.left(back, alive: Set(row), current: ids[0])
        switcher.openedBehind(ids[99])
        switcher.openedBehind(UUID()) // No longer in the row.
        let rest = Array(ids[1...7])
        XCTAssertEqual(switcher.ordered(row: row, current: ids[0], behindFirst: false),
                       [ids[0], back.id, ids[99]] + rest)
        XCTAssertEqual(switcher.ordered(row: row, current: ids[0], behindFirst: true),
                       [ids[0], ids[99], back.id] + rest)
        XCTAssertEqual(switcher.ordered(row: [], current: nil, behindFirst: true), [])
    }

    func testResetCancelsDelayedRevealAndDiscardsPictures() async throws {
        let switcher = TabSwitcher()
        let first = UUID(), second = UUID()
        let address = try XCTUnwrap(URL(string: "https://example.test"))
        switcher.step(row: [first, second], current: first, backwards: false)
        switcher.step(row: [first, second], current: first, backwards: false)
        switcher.cachePreview(NSImage(size: NSSize(width: 1, height: 1)), for: first, address: address)
        XCTAssertNotNil(switcher.preview(for: first, address: address))

        switcher.reset()
        XCTAssertNil(switcher.preview(for: first, address: address))
        // A result arriving after reset cannot repopulate the cache.
        switcher.cachePreview(NSImage(size: NSSize(width: 1, height: 1)), for: first, address: address)
        XCTAssertNil(switcher.preview(for: first, address: address))

        switcher.step(row: [first, second], current: first, backwards: false)
        switcher.reset()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(switcher.visible)
        XCTAssertFalse(switcher.active)
        XCTAssertNil(switcher.selectedID)
    }

    private func pages(_ count: Int) throws -> [Tab] {
        try (0..<count).map { index in
            let tab = Tab()
            tab.setAddressOptimistically(try XCTUnwrap(URL(string: "https://example.test/\(index)")))
            return tab
        }
    }

    func testClosingABackgroundTabDropsItsPictureWithoutAnotherSwitch() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let first = try XCTUnwrap(browser.active)
        let tabs = try pages(2)
        let switcher = browser.tabSwitcher
        let image = NSImage(size: NSSize(width: 8, height: 8))
        for tab in tabs {
            browser.prepare(tab)
            browser.insert(tab, at: browser.tabs.count)
            switcher.left(tab, alive: Set(browser.tabs.map(\.id)), current: first.id)
            switcher.cachePreview(image, for: tab.id, address: try XCTUnwrap(tab.address))
        }
        let address = try XCTUnwrap(tabs[0].address)
        XCTAssertNotNil(switcher.preview(for: tabs[0].id, address: address))
        browser.close(tabs[0])
        XCTAssertEqual(browser.activeID, first.id)
        XCTAssertNil(switcher.preview(for: tabs[0].id, address: address))
        XCTAssertNotNil(switcher.preview(for: tabs[1].id, address: tabs[1].address))
    }

    func testForgettingAPageDropsQueuedAndLatePictures() throws {
        let tabs = try pages(3)
        defer { tabs.forEach { $0.close() } }
        var requests: [Tab.ID] = []
        var finish: ((NSImage?) -> Void)?
        let switcher = TabSwitcher { tab, done in
            requests.append(tab.id)
            finish = done
        }
        defer { switcher.reset() }
        let row = tabs.map(\.id)
        for tab in tabs.prefix(2) { switcher.left(tab, alive: Set(row), current: row.last) }
        switcher.step(row: row, current: row[2], backwards: false)
        XCTAssertEqual(requests, [row[1]])
        switcher.forget(row[0])
        switcher.forget(row[1])
        finish?(NSImage(size: NSSize(width: 8, height: 8)))
        XCTAssertEqual(requests, [row[1]])
        XCTAssertNil(switcher.preview(for: row[1], address: tabs[1].address))
    }

    func testBurstOnlyPicturesTheLastTenOneAtATime() throws {
        let tabs = try pages(14)
        let row = tabs.map(\.id)
        var requests: [Tab.ID] = []
        var completions: [(NSImage?) -> Void] = []
        let switcher = TabSwitcher { tab, done in
            requests.append(tab.id)
            completions.append(done)
        }
        for tab in tabs.dropLast() { switcher.left(tab, alive: Set(row), current: row.last) }
        XCTAssertTrue(requests.isEmpty)
        // Opening the switcher brings the pending picture forward.
        switcher.step(row: row, current: tabs[13].id, backwards: false)
        for id in row.dropLast().reversed().prefix(10) {
            XCTAssertEqual(requests.last, id)
            XCTAssertEqual(completions.count, 1)
            let finish = try XCTUnwrap(completions.popLast())
            finish(nil)
        }
        XCTAssertEqual(requests.count, 10)
        XCTAssertTrue(completions.isEmpty)
        switcher.reset()
    }

    func testReturningAndResettingDropOldPictures() throws {
        let tabs = try pages(3)
        let row = tabs.map(\.id)
        var requests: [Tab.ID] = []
        var finish: ((NSImage?) -> Void)?
        let switcher = TabSwitcher { tab, done in
            requests.append(tab.id)
            finish = done
        }
        switcher.left(tabs[0], alive: Set(row), current: row[1])
        switcher.left(tabs[1], alive: Set(row), current: row[0])
        switcher.step(row: row, current: row[0], backwards: false)
        XCTAssertEqual(requests, [row[1]])
        finish?(nil)
        XCTAssertEqual(requests, [row[1]])
        switcher.cancel()

        switcher.left(tabs[0], alive: Set(row), current: row[1])
        switcher.left(tabs[1], alive: Set(row), current: row[2])
        switcher.step(row: row, current: row[2], backwards: false)
        switcher.reset()
        finish?(NSImage(size: NSSize(width: 1, height: 1)))
        XCTAssertEqual(requests, [row[1], row[1]])
        XCTAssertNil(switcher.preview(for: tabs[1]))
    }

    func testASlowPageDoesNotBlockOtherPicturesOrAdvanceTwice() async throws {
        let tabs = try pages(4)
        let row = tabs.map(\.id)
        let second = expectation(description: "next page gets its turn")
        var completions: [(NSImage?) -> Void] = []
        let switcher = TabSwitcher { _, done in
            completions.append(done)
            if completions.count == 2 { second.fulfill() }
        }
        defer { switcher.reset() }
        for tab in tabs.dropLast() { switcher.left(tab, alive: Set(row), current: row.last) }
        switcher.step(row: row, current: row[3], backwards: false)
        await fulfillment(of: [second], timeout: 2)
        guard completions.count == 2 else { return XCTFail("Expected two pending pictures") }
        completions[0](nil)
        XCTAssertEqual(completions.count, 2)
        completions[1](nil)
        XCTAssertEqual(completions.count, 3)
    }

    func testManyOrdinaryLeavesStillFillControlTabGrid() throws {
        let tabs = try pages(12)
        let row = tabs.map(\.id)
        let switcher = TabSwitcher()
        defer { switcher.reset() }
        let current = tabs[11]
        for tab in tabs.dropLast() {
            switcher.left(tab, alive: Set(row), current: current.id)
        }
        switcher.step(row: row, current: current.id, backwards: false)
        XCTAssertTrue(switcher.active)
        XCTAssertEqual(switcher.candidates.count, 10)
    }

    func testOrdinaryLeaveDoesNotWarmPicturesInTheBackground() async throws {
        let tabs = try pages(3)
        var requests: [Tab.ID] = []
        let switcher = TabSwitcher { tab, done in
            requests.append(tab.id)
            done(nil)
        }
        defer { switcher.reset() }
        let row = tabs.map(\.id)
        switcher.left(tabs[0], alive: Set(row), current: row[1])
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(requests, [])
        switcher.step(row: row, current: row[1], backwards: false)
        XCTAssertFalse(requests.isEmpty)
    }

    func testWaitingForAPictureDoesNotKeepAClosedTabAlive() throws {
        let switcher = TabSwitcher()
        weak var closed: Tab?
        try autoreleasepool {
            let tab = try XCTUnwrap(pages(1).first)
            closed = tab
            switcher.left(tab, alive: [tab.id])
        }
        XCTAssertNil(closed)
        switcher.reset()
    }
}
