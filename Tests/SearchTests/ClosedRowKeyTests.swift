import AppKit
import XCTest
@testable import Search

@MainActor
final class ClosedRowKeyTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testClosingLooseTabsDropsTheirKeysButKeepsTheOtherRows() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let first = try XCTUnwrap(browser.active)
        let key = browser.rowKey(first)
        let url = try XCTUnwrap(URL(string: "about:blank#row"))
        for _ in 0..<8 {
            let tab = browser.open(url, foreground: true)
            XCTAssertNotEqual(browser.rowKey(tab), key)
            browser.close(tab)
            XCTAssertNil(browser.rowKeys[tab.id])
        }
        XCTAssertEqual(browser.rowKey(first), key)
    }
}
