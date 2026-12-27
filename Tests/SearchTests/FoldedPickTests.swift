import AppKit
import XCTest
@testable import Search

/// A pick moves only the live ground, unless a folded group is left or
/// entered: its row comes or goes, and the rows glide (Browser.foldedPicks).
@MainActor
final class FoldedPickTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOnlyAFoldedGroupMovesTheRows() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let saved = browser.prefs.usesTabGroups
        defer { browser.closeAll(); browser.prefs.usesTabGroups = saved }
        browser.prefs.usesTabGroups = true
        browser.closeAll()
        for n in 0..<4 {
            if browser.tabs.last?.isBlank != true { browser.newTab() }
            browser.tabs.last?.restore(url: try XCTUnwrap(URL(string: "https://example.invalid/\(n)")), title: "tab \(n)")
        }
        let tabs = browser.tabs
        let group = browser.addTabGroup(containing: tabs[1])
        browser.editingGroupID = nil

        browser.select(tabs[2])
        var before = browser.foldedPicks
        browser.select(tabs[3])
        browser.select(tabs[1])
        XCTAssertEqual(browser.foldedPicks, before, "nothing folded: no row comes or goes")

        browser.toggleTabGroup(group)
        XCTAssertEqual(browser.foldedPicks, before, "folding by hand is as it was")
        browser.select(tabs[2])
        XCTAssertGreaterThan(browser.foldedPicks, before, "the folded group's row goes")

        before = browser.foldedPicks
        browser.select(tabs[3])
        XCTAssertEqual(browser.foldedPicks, before, "between two loose tabs, still nothing")
        browser.select(tabs[1])
        XCTAssertGreaterThan(browser.foldedPicks, before, "the group opens for the tab picked in it")
        XCTAssertFalse(try XCTUnwrap(browser.tabGroups.first { $0.id == group }).collapsed)
    }
}
