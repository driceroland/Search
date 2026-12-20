import AppKit
import XCTest
@testable import Search

/// ⌘⇧C copies the peek while it is over the page (#2062), and a tab's
/// right-click Copy Address copies that tab without bringing it forward
/// (#2061).
@MainActor
final class CopyAddressTabTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testCopyAddressFollowsPeekAndLeavesOtherTabsWhereTheyAre() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let origin = try LocalDownloadServer(size: 0)
        let destination = try LocalDownloadServer(size: 0)
        defer {
            origin.stop()
            destination.stop()
        }
        let board = NSPasteboard(name: NSPasteboard.Name("CopyAddressTabTests-\(getpid())"))
        defer { board.releaseGlobally() }
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closePeek()
            browser.closeAll()
        }
        let tab = browser.benchOpen(origin.url("page"))
        let other = browser.benchOpen(origin.url("other"))
        browser.activeID = tab.id
        try await waitForAddress(tab)
        try await waitForAddress(other)

        // A tab's right-click menu: that tab's address, the one in front kept.
        browser.copyAddress(of: other, to: board)
        XCTAssertEqual(board.string(forType: .string), origin.url("other").absoluteString)
        XCTAssertEqual(browser.activeID, tab.id)

        browser.copyAddress(to: board)
        XCTAssertEqual(board.string(forType: .string), origin.url("page").absoluteString)

        // A peek over the page: its address, not the page's under it.
        browser.peek(destination.url("page"), from: tab)
        let peek = try XCTUnwrap(browser.peekTab)
        try await waitForAddress(peek)
        XCTAssertTrue(browser.tabInFront === peek)
        browser.copyAddress(to: board)
        XCTAssertEqual(board.string(forType: .string), destination.url("page").absoluteString)
        XCTAssertEqual(browser.activeID, tab.id)

        browser.closePeek()
        browser.copyAddress(to: board)
        XCTAssertEqual(board.string(forType: .string), origin.url("page").absoluteString)
    }

    private func waitForAddress(_ tab: Search.Tab) async throws {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if tab.address != nil, !tab.loading {
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("The tab never got its address")
        throw NSError(domain: "CopyAddressTabTests", code: 1)
    }
}
