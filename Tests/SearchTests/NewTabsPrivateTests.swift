import AppKit
import XCTest
@testable import Search

/// Settings › Tabs › New tabs are private (#1889): ⌘T, the + button and a
/// double-click on the row open a private tab; the blank tab left when the
/// last one closes stays a regular one. No window is shown.
@MainActor
final class NewTabsPrivateTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func window(floating: Bool = false) throws -> (Browser, () -> Void) {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let before = (prefs.newTabsArePrivate, prefs.privateTabsInSeparateWindow, prefs.floatingNewTab)
        prefs.newTabsArePrivate = true
        prefs.privateTabsInSeparateWindow = false
        prefs.floatingNewTab = floating
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        return (browser, {
            browser.closeAll()
            (prefs.newTabsArePrivate, prefs.privateTabsInSeparateWindow, prefs.floatingNewTab) = before
        })
    }

    func testTheSettingIsOffByDefault() {
        Store.settings.removeObject(forKey: "tabs.newPrivate")
        XCTAssertFalse(Preferences().newTabsArePrivate)
    }

    func testCommandTOpensAPrivateTab() throws {
        let (browser, done) = try window()
        defer { done() }
        browser.launch()
        XCTAssertEqual(browser.active?.shy, true)
        XCTAssertEqual(browser.newTabByHand().shy, true)
    }

    func testTheFloatingFieldGivesWayToAPrivateTab() throws {
        let (browser, done) = try window(floating: true)
        defer { done() }
        browser.newTab()
        browser.active?.go(to: URL(string: "about:blank")!)
        XCTAssertEqual(browser.active?.shy, false)
        browser.launch()
        XCTAssertFalse(browser.launching, "Return there would make a regular tab")
        XCTAssertEqual(browser.active?.shy, true)
    }

    func testCommandTOnARegularBlankLeavesOneBlank() throws {
        let (browser, done) = try window()
        defer { done() }
        browser.newTab()
        browser.launch()
        let loose = browser.tabs.filter { $0.pin == nil }
        XCTAssertEqual(loose.map(\.shy), [true])
    }

    func testCommandTTakesTheWordsTypedInCommandL() throws {
        let (browser, done) = try window()
        defer { done() }
        browser.newTab()
        browser.active?.go(to: URL(string: "about:blank")!)
        browser.edit()
        browser.typed = "weather berlin"
        browser.launch()
        XCTAssertEqual(browser.active?.shy, true)
        XCTAssertEqual(browser.typed, "weather berlin")
    }

    func testNewTabInGroupStaysRegularAndSingle() throws {
        let (browser, done) = try window(floating: true)
        defer { done() }
        let before = browser.prefs.usesTabGroups
        defer { browser.prefs.usesTabGroups = before }
        browser.prefs.usesTabGroups = true
        let page = browser.newTab()
        page.go(to: URL(string: "about:blank")!)
        let group = browser.addTabGroup(containing: page)
        let count = browser.tabs.count
        browser.newTab(inGroup: group)
        XCTAssertTrue(browser.launching, "the field comes up for the group, as with the setting off")
        XCTAssertEqual(browser.tabs.count, count, "no private tab beside it")
    }

    func testOffCommandTStaysRegular() throws {
        let (browser, done) = try window()
        defer { done() }
        browser.prefs.newTabsArePrivate = false
        browser.launch()
        XCTAssertEqual(browser.active?.shy, false)
    }

    func testTheBlankLeftByClosingStaysRegular() throws {
        let (browser, done) = try window()
        defer { done() }
        XCTAssertEqual(browser.newTab().shy, false)
    }

    func testANewWindowsEmptyTabMakesWayForAPrivateOne() throws {
        let (browser, done) = try window()
        defer { done() }
        browser.newTab()
        XCTAssertTrue(browser.tabs.filter { $0.pin == nil }.allSatisfy { !$0.shy && $0.isBlank })
        browser.beginPrivate()
        let loose = browser.tabs.filter { $0.pin == nil }
        XCTAssertEqual(loose.count, 1)
        XCTAssertEqual(loose.first?.shy, true)
        XCTAssertEqual(browser.active?.id, loose.first?.id)
    }
}
