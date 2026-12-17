import AppKit
import XCTest
@testable import Search

@MainActor
final class LooseRowTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testLooseRowsFollowGroupMembershipAndVisibility() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.usesTabGroups, prefs.splitView)
        defer {
            browser.closeAll()
            (prefs.usesTabGroups, prefs.splitView) = saved
        }
        prefs.usesTabGroups = true
        let group = TabGroup(id: UUID(), name: "Reading", collapsed: true)
        browser.tabGroups = [group]
        let tab = Tab(drawing: ())
        browser.insert(tab, at: browser.tabs.count)
        func check() {
            let expected = browser.displayedTabs.filter {
                $0.pin == nil && (!prefs.usesTabGroups || browser.group(of: $0) == nil)
            }
            XCTAssertEqual(browser.looseRow.map(\.id), expected.map(\.id))
        }
        check()
        tab.groupID = group.id
        check()
        prefs.usesTabGroups = false
        check()
        prefs.usesTabGroups = true
        tab.groupID = UUID()
        check()
        prefs.splitView = true
        let other = Tab(drawing: ())
        browser.insert(other, at: browser.tabs.count)
        browser.pair(other, with: tab, onLeft: false)
        XCTAssertNotNil(browser.split(for: other))
        check()
    }
}
