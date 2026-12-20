import AppKit
import XCTest
@testable import Search

/// The peek into a folded tab group (FolderPeek.swift), as into a folded pin folder.
@MainActor
final class GroupPeekTests: XCTestCase {
    private var browsers: [Browser] = []
    private var restorePreferences: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for browser in browsers {
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: 0))
        }
        browsers.removeAll()
        FolderPeek.hide()
        restorePreferences?()
        try await super.tearDown()
    }

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.usesTabGroups, prefs.pinFolderPeek)
        restorePreferences = { (prefs.sidebar, prefs.usesTabGroups, prefs.pinFolderPeek) = previous }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.prefs.sidebar = true
        browser.prefs.usesTabGroups = true
        for word in ["one", "two", "three"] {
            if browser.tabs.last?.isBlank == false {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "https://\(word).example/")!, title: word)
        }
        return browser
    }

    func testLookedFirstOrders() {
        let (a, b, c, d, e) = (UUID(), UUID(), UUID(), UUID(), UUID())
        let t = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertEqual(
            PinTree.lookedFirst([(a, t), (b, nil), (c, t.addingTimeInterval(60)), (d, nil), (e, t)]),
            [c, a, e, b, d]
        )
    }

    func testAFoldedGroupPeeksWithTabsOnTop() throws {
        let browser = makeBrowser()
        browser.prefs.sidebar = false
        browser.prefs.pinFolderPeek = true
        let tabs = Array(browser.tabs.suffix(2))
        let group = browser.addTabGroup(containing: tabs[0])
        browser.editingGroupID = nil
        browser.move(tabs[1], toGroup: group)
        browser.toggleTabGroup(group)
        XCTAssertEqual(Set(browser.groupPeek(group).map(\.id)), Set(tabs.map(\.id)))
        XCTAssertEqual(FolderPeek.refusal(group, in: browser), "window not in front")
    }

    func testAFoldedGroupsPeek() throws {
        let browser = makeBrowser()
        let tabs = Array(browser.tabs.suffix(3))
        let (one, two, three) = (tabs[0], tabs[1], tabs[2])
        let group = browser.addTabGroup(containing: one)
        browser.editingGroupID = nil
        browser.move(two, toGroup: group)
        XCTAssertEqual(two.groupID, group)
        XCTAssertNil(three.groupID)
        let t = Date(timeIntervalSinceReferenceDate: 0)
        one.touch(at: t)
        two.touch(at: t.addingTimeInterval(60))
        three.touch(at: t.addingTimeInterval(120))

        browser.prefs.pinFolderPeek = false
        XCTAssertTrue(browser.groupPeek(group).isEmpty)
        XCTAssertEqual(FolderPeek.refusal(group, in: browser), "off")
        browser.prefs.pinFolderPeek = true
        XCTAssertTrue(browser.groupPeek(group).isEmpty, "open: nothing")
        XCTAssertEqual(FolderPeek.refusal(group, in: browser), "not a folded folder")

        browser.toggleTabGroup(group)
        XCTAssertFalse(
            browser.visibleTabIDs.contains(one.id) || browser.visibleTabIDs.contains(two.id),
            "none on screen, so touched decides"
        )
        XCTAssertEqual(
            browser.groupPeek(group).map(\.id),
            [two.id, one.id],
            "the group's own, not the third, the last touched first"
        )
        XCTAssertEqual(FolderPeek.listed(group, in: browser).count, 2)
        XCTAssertEqual(FolderPeek.refusal(group, in: browser), "window not in front")
    }

    func testRenamingAGroupRefuses() throws {
        let browser = makeBrowser()
        browser.prefs.pinFolderPeek = true
        let group = browser.addTabGroup(containing: try XCTUnwrap(browser.tabs.last))
        browser.toggleTabGroup(group)
        browser.editingGroupID = group
        XCTAssertEqual(FolderPeek.refusal(group, in: browser), "being renamed")
    }

    func testNoPeekForAGoneGroup() {
        let browser = makeBrowser()
        browser.prefs.pinFolderPeek = true
        XCTAssertEqual(FolderPeek.refusal(UUID(), in: browser), "not a folded folder")
    }
}
