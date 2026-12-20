import AppKit
import XCTest
@testable import Search

@MainActor
final class TabSelectionTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testCommandTogglesAndShiftSelectsVisibleRange() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = makeBrowser()
        let tabs = browser.shownTabs
        XCTAssertEqual(tabs.count, 4)

        browser.extendTabSelection(to: tabs[0], modifiers: .command)
        browser.extendTabSelection(to: tabs[2], modifiers: .command)
        XCTAssertEqual(browser.selectedTabIDs, Set([tabs[0].id, tabs[2].id, tabs[3].id]))
        XCTAssertEqual(
            browser.selectedTabLinks,
            ["https://one.example/", "https://three.example/", "https://four.example/"]
        )

        browser.extendTabSelection(to: tabs[1], modifiers: .shift)
        XCTAssertEqual(browser.selectedTabIDs, Set([tabs[1].id, tabs[2].id]))
        XCTAssertEqual(browser.selectedTabLinks, ["https://two.example/", "https://three.example/"])

        browser.extendTabSelection(to: tabs[2], modifiers: .command)
        XCTAssertEqual(browser.selectedTabIDs, [tabs[1].id])
        browser.clearTabSelection()
        XCTAssertTrue(browser.selectedTabIDs.isEmpty)
    }

    func testCopyAddressUsesMultipleSelectedTabsOnlyWhenEnabled() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = prefs.copiesSelectedTabAddresses
        let board = NSPasteboard.withUniqueName()
        defer {
            prefs.copiesSelectedTabAddresses = saved
            board.releaseGlobally()
        }
        let tabs = browser.shownTabs
        browser.extendTabSelection(to: tabs[2], modifiers: .command)
        browser.extendTabSelection(to: tabs[3], modifiers: .command)
        browser.extendTabSelection(to: tabs[0], modifiers: .command)

        prefs.copiesSelectedTabAddresses = false
        browser.copyAddress(to: board)
        XCTAssertEqual(board.string(forType: .string), "https://four.example/")

        prefs.copiesSelectedTabAddresses = true
        browser.copyAddress(to: board)
        XCTAssertEqual(board.string(forType: .string), "https://one.example/\nhttps://three.example/")

        browser.copyAddress(of: tabs[1], to: board)
        XCTAssertEqual(board.string(forType: .string), "https://two.example/")
        browser.copySelectedTabLinks(to: board)
        XCTAssertEqual(board.string(forType: .string), "https://one.example/\nhttps://three.example/")

        browser.clearTabSelection()
        browser.extendTabSelection(to: tabs[1], modifiers: .shift)
        browser.copyAddress(to: board)
        XCTAssertEqual(
            board.string(forType: .string),
            "https://two.example/\nhttps://three.example/\nhttps://four.example/"
        )

        browser.extendTabSelection(to: tabs[2], modifiers: .command)
        browser.extendTabSelection(to: tabs[3], modifiers: .command)
        browser.copyAddress(to: board)
        XCTAssertEqual(board.string(forType: .string), "https://four.example/")
    }

    func testCopyAddressFallsBackWhenSelectedTabsHaveFewerThanTwoAddresses() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = (prefs.copiesSelectedTabAddresses, prefs.newTabEveryTime)
        let board = NSPasteboard.withUniqueName()
        defer {
            prefs.copiesSelectedTabAddresses = saved.0
            prefs.newTabEveryTime = saved.1
            board.releaseGlobally()
        }
        prefs.copiesSelectedTabAddresses = true
        prefs.newTabEveryTime = true
        let tabs = browser.shownTabs
        let front = tabs[3]
        let firstBlank = browser.newTab()
        let secondBlank = browser.newTab()
        browser.select(front)

        browser.extendTabSelection(to: firstBlank, modifiers: .command)
        browser.extendTabSelection(to: secondBlank, modifiers: .command)
        browser.extendTabSelection(to: front, modifiers: .command)
        XCTAssertEqual(browser.visibleSelectedTabCount, 2)
        XCTAssertEqual(browser.selectedTabLinkCount, 0)
        browser.copyAddress(to: board)
        XCTAssertEqual(board.string(forType: .string), "https://four.example/")

        browser.extendTabSelection(to: secondBlank, modifiers: .command)
        browser.extendTabSelection(to: tabs[0], modifiers: .command)
        XCTAssertEqual(browser.visibleSelectedTabCount, 2)
        XCTAssertEqual(browser.selectedTabLinkCount, 1)
        browser.copyAddress(to: board)
        XCTAssertEqual(board.string(forType: .string), "https://four.example/")

        browser.extendTabSelection(to: tabs[1], modifiers: .command)
        browser.copyAddress(to: board)
        XCTAssertEqual(board.string(forType: .string), "https://one.example/\nhttps://two.example/")
    }

    /// Tab › Pin Tab and Pin Tab as Row, with several picked, pin
    /// them all, as their right-click menu does; alone, the tab in front (#1692).
    func testPinTargetsAreThePickedTabsWithTheOneInFront() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = makeBrowser()
        let tabs = browser.shownTabs
        browser.select(tabs[3])
        XCTAssertEqual(browser.pinTargets().map(\.id), [tabs[3].id])
        browser.extendTabSelection(to: tabs[1], modifiers: .shift)
        XCTAssertEqual(Set(browser.pinTargets().map(\.id)), Set([tabs[1].id, tabs[2].id, tabs[3].id]))
        for each in browser.pinTargets() {
            browser.pin(each, listed: true)
        }
        XCTAssertTrue([tabs[1], tabs[2], tabs[3]].allSatisfy { $0.pin != nil && $0.listed })
        XCTAssertNil(tabs[0].pin)
    }

    func testBothSplitHalvesCanBeSelectedAndRangesIncludeBoth() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = makeBrowser()
        let tabs = browser.shownTabs
        browser.prefs.splitView = true
        browser.pair(tabs[1], with: tabs[0], onLeft: false)
        browser.select(tabs[3])
        browser.extendTabSelection(to: tabs[0], modifiers: .command)
        browser.extendTabSelection(to: tabs[1], modifiers: .command)
        XCTAssertEqual(browser.selectedTabIDs, Set([tabs[0].id, tabs[1].id, tabs[3].id]))
        XCTAssertEqual(
            browser.selectedTabLinks,
            ["https://one.example/", "https://two.example/", "https://four.example/"]
        )

        browser.clearTabSelection()
        browser.extendTabSelection(to: tabs[0], modifiers: .shift)
        XCTAssertEqual(browser.selectedTabIDs, Set(tabs.map(\.id)))
        XCTAssertEqual(browser.visibleSelectedTabCount, 4)
        XCTAssertEqual(browser.selectedTabLinks.count, 4)
    }

    func testDraggingAPickedTabCarriesThePickedTabsTogether() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = makeBrowser()
        let tabs = browser.shownTabs
        // ⌘-click starts with the tab on screen picked; four goes back out.
        browser.extendTabSelection(to: tabs[0], modifiers: .command)
        browser.extendTabSelection(to: tabs[3], modifiers: .command)
        browser.extendTabSelection(to: tabs[2], modifiers: .command)
        XCTAssertEqual(browser.selectedTabIDs, Set([tabs[0].id, tabs[2].id]))
        XCTAssertTrue(browser.isPickedAmongOthers(tabs[0]))
        XCTAssertFalse(browser.isPickedAmongOthers(tabs[1]))

        browser.moveDisplayedTab(tabs[0], to: 3)
        XCTAssertEqual(browser.shownTabs.map(\.title), ["two", "four", "one", "three"])
        XCTAssertEqual(browser.selectedTabIDs, Set([tabs[0].id, tabs[2].id]))

        // Dropped on one of its own, the block lands beside the nearest tab
        // that stays put.
        browser.moveDisplayedTab(tabs[2], to: 0)
        XCTAssertEqual(browser.shownTabs.map(\.title), ["one", "three", "two", "four"])
    }

    func testDraggingAnUnpickedTabCarriesItAlone() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = makeBrowser()
        let tabs = browser.shownTabs
        browser.extendTabSelection(to: tabs[1], modifiers: .command)
        browser.extendTabSelection(to: tabs[2], modifiers: .command)
        XCTAssertEqual(browser.selectedTabIDs, Set([tabs[1].id, tabs[2].id, tabs[3].id]))

        browser.moveDisplayedTab(tabs[0], to: 2)
        XCTAssertEqual(browser.shownTabs.map(\.title), ["two", "three", "one", "four"])
    }

    func testCloseOtherTabsKeepsEveryPickedTabAndItsPair() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = makeBrowser()
        let tabs = browser.shownTabs
        browser.prefs.splitView = true
        browser.pair(tabs[1], with: tabs[0], onLeft: false)
        browser.select(tabs[2])
        browser.extendTabSelection(to: tabs[0], modifiers: .command)
        browser.extendTabSelection(to: tabs[2], modifiers: .command)
        browser.extendTabSelection(to: tabs[3], modifiers: .command)
        XCTAssertEqual(browser.pickedTabs.map(\.title), ["one", "four"])

        browser.closeOthers(but: browser.pickedTabs)
        XCTAssertEqual(browser.tabs.map(\.title), ["one", "two", "four"])
        XCTAssertEqual(browser.activeID, tabs[0].id)
    }

    private func makeBrowser() -> Browser {
        let browser = Browser(record: WindowRecord())
        // One session serves every suite in the process, so a Browser opens
        // with whatever tabs the last test left (see CloseTabsBelowTests).
        browser.closeAll()
        let prefs = browser.prefs
        let saved = (prefs.usesTabGroups, prefs.splitView)
        addTeardownBlock { @MainActor in
            browser.closeAll()
            prefs.usesTabGroups = saved.0
            prefs.splitView = saved.1
        }
        prefs.usesTabGroups = false
        for word in ["one", "two", "three", "four"] {
            if browser.tabs.last?.isBlank != true {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "https://\(word).example/")!, title: word)
        }
        return browser
    }
}
