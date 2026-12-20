import AppKit
import XCTest
@testable import Search

/// A group's heading dragged and let go on the column, not on another
/// heading: it carries "search-group:<id>", which also loads as a URL, so
/// Browser.take opened it as a tab, and the group never moved. Now the
/// column takes it as the group it is (SideBar.takeDrop, which moves it with moveTabGroup), and take refuses
/// Search's own drags whichever way they load.
@MainActor
final class GroupHeadingDropTests: XCTestCase {
    private var browsers: [Browser] = []
    private var restorePreferences: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for browser in browsers { browser.closeAll() }
        restorePreferences?()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(100))
        try await super.tearDown()
    }

    func testAHeadingsDragIsReadBack() {
        let id = UUID()
        XCTAssertEqual(GroupHeadingShared.carried(GroupHeadingShared.carrying(id)), id)
        XCTAssertNil(GroupHeadingShared.carried("https://example.com/"))
        XCTAssertNil(GroupHeadingShared.carried("search-group:nope"))
    }

    /// What the heading carries is a URL to NSItemProvider as well as text:
    /// let go over the tabs, it opens nothing.
    func testAHeadingLetGoOverTheTabsOpensNoTab() async throws {
        let browser = makeBrowser()
        let group = try XCTUnwrap(browser.addTabGroup(containing: [browser.tabs[1]]))
        let provider = NSItemProvider(object: GroupHeadingShared.carrying(group) as NSString)
        XCTAssertTrue(provider.canLoadObject(ofClass: URL.self), "the case that slipped through")
        let before = browser.tabs.map(\.id)
        let groups = browser.tabGroups
        _ = browser.take([provider])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(browser.tabs.map(\.id), before, "no tab opened")
        XCTAssertEqual(browser.tabGroups, groups)
    }

    /// A link still opens.
    func testALinkLetGoOverTheTabsStillOpens() async throws {
        let browser = makeBrowser()
        let count = browser.tabs.count
        _ = browser.take([NSItemProvider(object: URL(string: "https://example.com/")! as NSURL)])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(browser.tabs.count, count + 1)
    }

    func testOwnDragsNeverOpenButLinksDo() {
        XCTAssertFalse(Browser.opens(URL(string: GroupHeadingShared.carrying(UUID()))!))
        XCTAssertFalse(Browser.opens(URL(string: "javascript:alert(1)")!))
        XCTAssertTrue(Browser.opens(URL(string: "https://example.com/")!))
    }

    private func makeBrowser() -> Browser {
        let prefs = Shared.prefs
        let previous = prefs.usesTabGroups
        restorePreferences = { prefs.usesTabGroups = previous }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.prefs.usesTabGroups = true
        for word in ["one", "two", "three", "four"] {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(word)")!, title: word)
        }
        return browser
    }
}
