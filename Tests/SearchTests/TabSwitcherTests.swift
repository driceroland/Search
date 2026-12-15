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
