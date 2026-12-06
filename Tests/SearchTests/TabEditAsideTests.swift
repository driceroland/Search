import AppKit
import XCTest
@testable import Search

/// ⌘Return in a tab's own address, typed into in the column, opens what
/// was typed in a new tab, as it does in ⌘L's field; the tab being edited
/// keeps its page (#2142). Return alone still goes there in the same tab.
@MainActor
final class TabEditAsideTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let home = URL(string: "https://one.example/")!
    private let there = URL(string: "https://two.example/")!

    private func browser() -> (Browser, Tab) {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let tab = browser.tabs[0]
        tab.restore(url: home, title: "One")
        return (browser, tab)
    }

    func testCommandReturnOpensANewTab() throws {
        let (browser, tab) = browser()
        defer { browser.closeAll() }
        browser.beginTabEdit(tab, card: false)
        XCTAssertEqual(browser.editingTab, tab.id)
        browser.commitTabEdit(address: there, aside: true)
        XCTAssertNil(browser.editingTab)
        XCTAssertEqual(browser.tabs.count, 2)
        XCTAssertEqual(tab.address, home, "the tab edited keeps its page")
        XCTAssertEqual(browser.activeID, tab.id, "the new one opens behind")
        let opened = try XCTUnwrap(browser.tabs.first { $0.id != tab.id })
        XCTAssertEqual(opened.address, there)
    }

    func testShiftCommandReturnGoesToIt() throws {
        let (browser, tab) = browser()
        defer { browser.closeAll() }
        browser.beginTabEdit(tab, card: false)
        browser.commitTabEdit(address: there, aside: true, front: true)
        let opened = try XCTUnwrap(browser.tabs.first { $0.id != tab.id })
        XCTAssertEqual(browser.activeID, opened.id)
    }

    func testReturnStaysInTheTab() {
        let (browser, tab) = browser()
        defer { browser.closeAll() }
        browser.beginTabEdit(tab, card: false)
        browser.commitTabEdit(address: there)
        XCTAssertEqual(browser.tabs.count, 1)
    }
}
