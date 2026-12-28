import AppKit
import XCTest
@testable import Search

/// The opt-in settings for ⌘W, exercised through Close Tab.
@MainActor
final class CloseKeysTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var browser: Browser!
    private var profile: Profile!

    override func setUp() {
        _ = NSApplication.shared
        profile = Profiles.shared.add(named: "Close Keys")
        browser = Browser(record: WindowRecord(space: profile.home))
    }

    override func tearDown() {
        for key in ["tabs.closeWindowWithPage", "tabs.closeUnderField", "tabs.keepWindow", "tabs.closeGroupedTabs"] {
            Store.settings.removeObject(forKey: key)
        }
        browser.prefs.closesWindowWithLastPage = false
        browser.prefs.keepWindowAfterLast = false
        browser.prefs.closeUnderField = false
        browser.prefs.closesGroupedTabs = false
        browser.closeAll()
        browser = nil
        Profiles.shared.delete(profile.id)
        profile = nil
    }

    private func page(_ n: Int) -> Tab {
        let tab = Tab()
        tab.setAddressOptimistically(URL(string: "https://page\(n).example/tab")!)
        browser.insert(tab, at: browser.tabs.count)
        return tab
    }

    private func group(_ tabs: Tab...) -> UUID {
        let group = TabGroup(id: UUID(), name: "Work", collapsed: false)
        browser.tabGroups = [group]
        for tab in tabs { tab.groupID = group.id }
        return group.id
    }

    func testTheLastPageClosesTheWindowOnlyWhenAsked() {
        let only = page(0)
        for other in browser.tabs where other !== only { browser.close(other) }
        XCTAssertEqual(browser.tabs.count, 1)
        XCTAssertFalse(browser.prefs.closesWindowWithLastPage, "off unless asked for")
        XCTAssertFalse(browser.closesWindow(withPage: only))

        browser.prefs.closesWindowWithLastPage = true
        XCTAssertTrue(browser.closesWindow(withPage: only))

        // The other end of Keep the window: one on turns the other off.
        browser.prefs.keepWindowAfterLast = true
        XCTAssertFalse(browser.prefs.closesWindowWithLastPage)
        XCTAssertFalse(browser.closesWindow(withPage: only))
        browser.prefs.closesWindowWithLastPage = true
        XCTAssertFalse(browser.prefs.keepWindowAfterLast)

        // A pin beside it: nothing changes.
        let pin = Tab()
        pin.pin = "P"
        pin.home = URL(string: "https://pin.example")
        browser.insert(pin, at: 0)
        XCTAssertFalse(browser.closesWindow(withPage: only))
    }

    /// A space's empty tab, the window's only tab, stays when closed while
    /// the window shows other spaces: ⌘W there closed the window and every
    /// other space with it (#2470). One space, or spaces off: as before.
    func testASpacesLastEmptyTabStaysWhileOtherSpacesShow() {
        let oldUses = browser.prefs.usesSpaces
        let oldSpaces = browser.spaces
        defer {
            browser.prefs.usesSpaces = oldUses
            browser.spaces = oldSpaces
        }
        let first = browser.spaceID
        browser.prefs.usesSpaces = false
        browser.spaces = [Space(id: first, name: "First", colour: 1)]
        XCTAssertFalse(browser.keepsEmptyTab)

        browser.prefs.usesSpaces = true
        XCTAssertFalse(browser.keepsEmptyTab, "one space: the window goes as before")

        browser.spaces.append(Space(id: UUID(), name: "Second", colour: 2))
        XCTAssertTrue(browser.keepsEmptyTab)

        browser.prefs.usesSpaces = false
        XCTAssertFalse(browser.keepsEmptyTab, "spaces off: as before")
        browser.prefs.keepWindowAfterLast = true
        XCTAssertTrue(browser.keepsEmptyTab)
    }

    /// With Close the window with its last page, the new tab the last page
    /// leaves beside pins closes the window at the next ⌘W, other spaces or
    /// not: it stayed, and ⌘W did nothing more (reported by email).
    func testTheNewTabLeftBesidePinsClosesTheWindowWithTheLastPageSetting() {
        let oldUses = browser.prefs.usesSpaces
        let oldSpaces = browser.spaces
        let oldAfterLast = browser.prefs.newTabAfterLast
        defer {
            browser.prefs.usesSpaces = oldUses
            browser.spaces = oldSpaces
            browser.prefs.newTabAfterLast = oldAfterLast
        }
        browser.prefs.usesSpaces = true
        browser.prefs.newTabAfterLast = true
        browser.spaces = [Space(id: browser.spaceID, name: "First", colour: 1), Space(id: UUID(), name: "Second", colour: 2)]
        browser.prefs.closesWindowWithLastPage = true
        let only = page(1)
        let pin = Tab()
        pin.pin = "P"
        pin.home = URL(string: "https://pin.example")
        browser.insert(pin, at: 0)
        browser.select(only)

        browser.close(only)
        XCTAssertTrue(browser.active?.isBlank == true, "pins beside it: a new tab, as the setting says")
        XCTAssertFalse(browser.keepsEmptyTab, "and the next ⌘W closes the window")

        browser.prefs.closesWindowWithLastPage = false
        XCTAssertTrue(browser.keepsEmptyTab, "off: the spaces keep the window (#2470)")
    }

    func testCommandWUnderTheFieldClosesThePageOnlyWhenAsked() {
        let first = page(1)
        let second = page(2)
        browser.select(second)

        browser.editing = true
        browser.closeFront()
        XCTAssertFalse(browser.editing, "off: the field is put away first")
        XCTAssertTrue(browser.tabs.contains { $0 === second }, "off: the page stays")

        browser.prefs.closeUnderField = true
        browser.editing = true
        browser.closeFront()
        XCTAssertFalse(browser.editing)
        XCTAssertFalse(browser.tabs.contains { $0 === second }, "on: the page under the field goes with it")
        XCTAssertTrue(browser.tabs.contains { $0 === first })
    }

    func testCommandWOnAGroupedTabPutsItAwayByDefaultAndClosesItWhenAsked() {
        let tab = page(1)
        let groupID = group(tab)
        let address = tab.address
        browser.select(tab)

        XCTAssertFalse(browser.prefs.closesGroupedTabs)
        browser.closeFront()
        XCTAssertTrue(browser.tabs.contains { $0 === tab })
        XCTAssertTrue(tab.asleep)
        XCTAssertTrue(browser.recentlyClosed.isEmpty)

        browser.prefs.closesGroupedTabs = true
        let another = page(2)
        another.groupID = groupID
        let otherAddress = another.address
        browser.select(another)
        browser.closeFront()
        XCTAssertFalse(browser.tabs.contains { $0 === another })
        XCTAssertTrue(browser.tabs.contains { $0 === tab })
        XCTAssertEqual(browser.recentlyClosed.count, 1)

        browser.reopen()
        XCTAssertEqual(browser.tabs(in: groupID).map(\.address), [address, otherAddress])
    }

    func testCommandWClosesPickedGroupedTabsAsOneWhenAsked() {
        let first = page(1)
        let second = page(2)
        let groupID = group(first, second)
        let addresses = [first.address, second.address]
        browser.prefs.closesGroupedTabs = true
        browser.select(first)
        browser.extendTabSelection(to: second, modifiers: .command)

        browser.closeFront()
        XCTAssertTrue(browser.tabs(in: groupID).isEmpty)
        XCTAssertEqual(browser.recentlyClosed.count, 1)

        browser.reopen()
        XCTAssertEqual(browser.tabs(in: groupID).map(\.address), addresses)
    }

    func testClosingGroupedTabsStillAllowsPutAwayAndLeavesPinsAlone() {
        let tab = page(1)
        _ = group(tab)
        let pin = page(2)
        pin.pin = "Pin"
        browser.prefs.closesGroupedTabs = true

        browser.select(tab)
        XCTAssertTrue(browser.canPutAway(tab), "the row's Put Away is still available")
        browser.putAway(tab)
        XCTAssertTrue(tab.asleep)
        XCTAssertFalse(browser.canPutAway(tab))
        XCTAssertTrue(browser.tabs.contains { $0 === tab })

        browser.select(pin)
        browser.closeFront()
        XCTAssertTrue(pin.asleep)
        XCTAssertTrue(browser.tabs.contains { $0 === pin })
        XCTAssertTrue(browser.recentlyClosed.isEmpty)
    }
}
