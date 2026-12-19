import XCTest
@testable import Search

@MainActor
final class SessionSnapshotTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func page(_ title: String, group: TabGroup? = nil, privatePage: Bool = false) throws -> Tab {
        let tab = Tab(shy: privatePage)
        tab.restore(url: try XCTUnwrap(URL(string: "https://example.org/\(title)")), title: title)
        tab.groupID = group?.id
        return tab
    }

    func testOnlySavedPagesKeepGroupsAndGroupOrderIsPreserved() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let first = TabGroup(id: UUID(), name: "First", collapsed: true)
        let removed = TabGroup(id: UUID(), name: "Private", collapsed: false)
        let last = TabGroup(id: UUID(), name: "Last", collapsed: false)
        let pages = try [page("a", group: last), page("b", group: removed, privatePage: true), page("c", group: first)]
        defer { pages.forEach { $0.close() } }

        let shape = browser.session(pages, active: pages.last?.id, groups: [first, removed, last])
        XCTAssertEqual(shape.groups, [first, last])
        XCTAssertEqual(shape.tabs.map(\.title), ["a", "c"])
        XCTAssertEqual(shape.active, 1)
        XCTAssertNil(browser.session(pages, active: nil).groups)
        XCTAssertEqual(browser.session(pages, active: nil, groups: []).groups, [])
    }

    func testOnlyPagesVisibleInTheCurrentWindowAreTouched() throws {
        let browser = Browser(record: WindowRecord())
        let previous = browser.prefs.splitView
        defer {
            browser.closeAll()
            browser.prefs.splitView = previous
        }
        browser.prefs.splitView = true
        let pages = try [page("left"), page("right"), page("other")]
        let split = TabSplit(left: pages[0].id, right: pages[1].id)
        browser.showRow(pages, active: pages[1].id, splits: [split])
        let old = Date(timeIntervalSinceReferenceDate: 1234)
        for tab in pages { tab.touch(at: old) }
        let start = Date()
        let shape = browser.session(pages, active: pages[1].id, splits: [split])
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(shape.tabs[0].touched), start)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(shape.tabs[1].touched), start)
        XCTAssertEqual(shape.tabs[2].touched, old)
        XCTAssertEqual(shape.splits.first?.tabs, [0, 1])

        // Another space has a selected tab, but it isn't on screen.
        let parked = try page("parked")
        defer { parked.close() }
        parked.touch(at: old, looked: false)
        parked.pin = "p"
        let background = browser.session([parked], active: parked.id)
        XCTAssertEqual(background.tabs.first?.touched, old)
        XCTAssertEqual(background.tabs.first?.unseen, true)
    }
}
