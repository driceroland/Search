import AppKit
import XCTest
@testable import Search

@MainActor
final class CloseTabsBelowTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testClosesOnlyTabsBelowBackgroundTabAndRemembersThem() {
        withBrowser { browser, tabs in
            browser.select(tabs[3])
            browser.closeTabsBelow(tabs[1])
            XCTAssertEqual(browser.tabs.map(\.id), tabs.prefix(2).map(\.id))
            XCTAssertEqual(browser.activeID, tabs[1].id)
            XCTAssertEqual(Set(browser.ghosts.map(\.title)), Set(["Tab 3", "Tab 4"]))
            XCTAssertEqual(browser.recentlyClosed.count, 1)
            XCTAssertEqual(browser.reopenTitle, "Reopen 2 Closed Tabs")

            browser.reopen()
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs.compactMap(\.address))
            XCTAssertEqual(browser.active?.address, tabs[3].address)
            XCTAssertTrue(browser.ghosts.isEmpty)
        }
    }

    func testPreservesFocusAboveAndDoesNothingAtEndOrForMissingTab() {
        withBrowser { browser, tabs in
            browser.select(tabs[0])
            XCTAssertTrue(browser.tabsBelow(tabs[3]).isEmpty)
            browser.closeTabsBelow(tabs[3])
            XCTAssertEqual(browser.tabs.count, 4)
            XCTAssertTrue(browser.recentlyClosed.isEmpty)
            browser.closeTabsBelow(tabs[1])
            XCTAssertEqual(browser.activeID, tabs[0].id)
            XCTAssertTrue(browser.tabsBelow(tabs[2]).isEmpty)
            browser.closeTabsBelow(tabs[2])
            XCTAssertEqual(browser.tabs.map(\.id), tabs.prefix(2).map(\.id))
            browser.reopen()
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs.compactMap(\.address))
            XCTAssertEqual(browser.activeID, tabs[0].id)
        }
    }

    func testClosesTabsAboveAsOneStepAndKeepsPinsAndTheSplit() {
        withBrowser(count: 5) { browser, tabs in
            browser.select(tabs[0])
            XCTAssertTrue(browser.tabsAbove(tabs[0]).isEmpty)
            browser.closeTabsAbove(tabs[0])
            XCTAssertEqual(browser.tabs.count, 5)
            browser.closeTabsAbove(tabs[2])
            XCTAssertEqual(browser.tabs.map(\.id), tabs.suffix(3).map(\.id))
            XCTAssertEqual(browser.activeID, tabs[2].id)
            XCTAssertEqual(browser.reopenTitle, "Reopen 2 Closed Tabs")
            browser.reopen()
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs.compactMap(\.address))
        }
        withBrowser(count: 4) { browser, tabs in
            browser.pin(tabs[0])
            defer { browser.unpin(tabs[0]) }
            browser.prefs.splitView = true
            browser.pair(tabs[2], with: tabs[3], onLeft: false)
            browser.closeTabsAbove(tabs[3])
            XCTAssertEqual(Set(browser.tabs.map(\.id)), Set([tabs[0].id, tabs[2].id, tabs[3].id]))
            XCTAssertNotNil(tabs[0].pin)
        }
    }

    func testCloseAboveAndBelowAreCommandsForTheTabInFront() {
        withBrowser { browser, tabs in
            browser.select(tabs[1])
            Command.all.first { $0.id == "tabs.closeBelow" }?.run(browser)
            XCTAssertEqual(browser.tabs.map(\.id), tabs.prefix(2).map(\.id))
            Command.all.first { $0.id == "tabs.closeAbove" }?.run(browser)
            XCTAssertEqual(browser.tabs.map(\.id), [tabs[1].id])
            XCTAssertNil(Command.all.first { $0.id == "tabs.closeAbove" }?.defaultKey)
        }
    }

    func testPinsStayWhenClosingBelowFirstTab() {
        withBrowser { browser, tabs in
            browser.pin(tabs[0])
            browser.pin(tabs[1])
            defer {
                browser.unpin(tabs[0])
                browser.unpin(tabs[1])
            }
            browser.closeTabsBelow(tabs[0])
            XCTAssertEqual(browser.tabs.map(\.id), tabs.prefix(2).map(\.id))
            XCTAssertNotNil(tabs[1].pin)
        }
    }

    func testKeepsBothPagesWhenInvokedFromEitherSplitHalf() {
        for half in 0...1 {
            withBrowser { browser, tabs in
                browser.prefs.splitView = true
                browser.pair(tabs[1], with: tabs[0], onLeft: false)
                browser.closeTabsBelow(tabs[half])
                XCTAssertEqual(browser.tabs.map(\.id), tabs.prefix(2).map(\.id))
                XCTAssertNotNil(browser.split(for: tabs[0]))
            }
        }
    }

    func testClosesFoldedGroupsBelowInTheirDisplayOrder() {
        withBrowser { browser, tabs in
            browser.prefs.usesTabGroups = true
            let below = browser.addTabGroup(containing: tabs[0])
            browser.move(tabs[1], toGroup: below)
            let above = browser.addTabGroup(containing: tabs[2])
            browser.moveTabGroup(above, to: 0)
            browser.select(tabs[3])
            browser.toggleTabGroup(below)
            XCTAssertFalse(browser.shownTabs.contains { $0.id == tabs[0].id })
            browser.closeTabsBelow(tabs[2])
            XCTAssertEqual(browser.tabs.map(\.id), [tabs[2].id])
            XCTAssertEqual(browser.tabGroups.map(\.id), [above])

            browser.reopen()
            XCTAssertEqual(browser.tabGroups.map(\.id), [above, below])
            XCTAssertEqual(browser.tabs(in: below).compactMap(\.address), tabs.prefix(2).compactMap(\.address))
            XCTAssertEqual(
                browser.tabs.compactMap(\.address),
                [tabs[2], tabs[0], tabs[1], tabs[3]].compactMap(\.address)
            )
        }
    }

    func testRecentlyClosedRestoresWholeBatchWithoutReopeningOtherActions() throws {
        try withBrowser(count: 6) { browser, tabs in
            browser.close(tabs[5])
            browser.closeTabsBelow(tabs[1])
            browser.close(tabs[0])

            XCTAssertEqual(browser.recentlyClosed.count, 3)
            XCTAssertEqual(
                browser.recentlyClosed.map { browser.closedTitle(for: $0) },
                ["Tab 1", "3 Closed Tabs", "Tab 6"]
            )
            let entry = try XCTUnwrap(browser.recentlyClosed.first { $0.batch != nil })
            browser.reopen(entry)
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs[1...4].compactMap(\.address))
            XCTAssertEqual(browser.active?.address, tabs[4].address)
            XCTAssertEqual(Set(browser.ghosts.map(\.title)), Set(["Tab 1", "Tab 6"]))
        }
    }

    func testBatchLargerThanHistoryLimitReopensEveryTab() {
        withBrowser(count: 16) { browser, tabs in
            browser.select(tabs[0])
            browser.closeTabsBelow(tabs[0])
            XCTAssertEqual(browser.ghosts.count, 15)
            XCTAssertEqual(browser.recentlyClosed.count, 1)
            XCTAssertEqual(browser.reopenTitle, "Reopen 15 Closed Tabs")
            browser.reopen()
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs.compactMap(\.address))
            XCTAssertEqual(browser.activeID, tabs[0].id)
        }
    }

    func testReopeningRestoresSplitBelowClickedTab() throws {
        try withBrowser { browser, tabs in
            browser.prefs.splitView = true
            browser.pair(tabs[3], with: tabs[2], onLeft: false)
            browser.select(tabs[0])
            browser.closeTabsBelow(tabs[1])
            browser.reopen()
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs.compactMap(\.address))
            let pair = try XCTUnwrap(browser.split(for: browser.tabs[2]))
            XCTAssertEqual(pair.tabs, Array(browser.tabs.suffix(2)).map(\.id))
            XCTAssertEqual(browser.activeID, tabs[0].id)
        }
    }

    func testReopeningRestoresMultipleGroupsAndPartiallyClosedGroup() {
        withBrowser(count: 6) { browser, tabs in
            browser.prefs.usesTabGroups = true
            let first = browser.addTabGroup(containing: tabs[0])
            browser.move(tabs[1], toGroup: first)
            let second = browser.addTabGroup(containing: tabs[2])
            browser.move(tabs[3], toGroup: second)
            let third = browser.addTabGroup(containing: tabs[4])
            browser.renameTabGroup(second, to: "Research")
            browser.select(tabs[0])
            browser.closeTabsBelow(tabs[0])
            XCTAssertEqual(browser.reopenTitle, "Reopen 5 Closed Tabs")
            browser.reopen()
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs.compactMap(\.address))
            XCTAssertEqual(browser.tabGroups.map(\.id), [first, second, third])
            XCTAssertEqual(browser.tabGroups[1].name, "Research")
            XCTAssertEqual(browser.tabs.map(\.groupID), [first, first, second, second, third, nil])
        }
    }

    func testCloseOtherTabsIsOneStepAndBringsItsGroupsBack() {
        withBrowser(count: 5) { browser, tabs in
            browser.prefs.usesTabGroups = true
            let work = browser.addTabGroup(containing: tabs[0])
            browser.move(tabs[1], toGroup: work)
            let reading = browser.addTabGroup(containing: tabs[2])
            browser.move(tabs[3], toGroup: reading)
            browser.select(tabs[4])

            browser.closeOthers(but: tabs[4])
            XCTAssertEqual(browser.tabs.map(\.id), [tabs[4].id])
            XCTAssertTrue(browser.tabGroups.isEmpty)
            XCTAssertEqual(browser.recentlyClosed.count, 1)
            XCTAssertEqual(browser.reopenTitle, "Reopen 4 Closed Tabs")

            browser.reopen()
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs.compactMap(\.address))
            XCTAssertEqual(browser.tabGroups.map(\.id), [work, reading])
            XCTAssertEqual(browser.tabs.map(\.groupID), [work, work, reading, reading, nil])
            XCTAssertEqual(browser.activeID, tabs[4].id)
            XCTAssertTrue(browser.ghosts.isEmpty)
        }
    }

    func testCloseOtherPickedTabsIsOneStep() {
        withBrowser(count: 5) { browser, tabs in
            let keep = [tabs[1], tabs[3]]
            browser.select(tabs[1])
            browser.closeOthers(but: keep)
            XCTAssertEqual(browser.tabs.map(\.id), keep.map(\.id))
            XCTAssertEqual(browser.recentlyClosed.count, 1)
            XCTAssertEqual(browser.reopenTitle, "Reopen 3 Closed Tabs")

            browser.reopen()
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs.compactMap(\.address))
        }
    }

    func testClearAndCloseGroupKeepTheirBatchLabelsAndHistoryActions() throws {
        try withBrowser { browser, tabs in
            browser.prefs.usesTabGroups = true
            let group = browser.addTabGroup(containing: tabs[0])
            browser.move(tabs[1], toGroup: group)
            browser.select(tabs[0])
            browser.clearTabs()
            XCTAssertEqual(browser.reopenTitle, "Reopen 2 Cleared Tabs")
            browser.closeTabGroup(group)
            XCTAssertEqual(browser.reopenTitle, "Reopen Closed Group")
            XCTAssertEqual(
                browser.recentlyClosed.map { browser.closedTitle(for: $0) },
                ["Closed Group", "2 Cleared Tabs"]
            )
            browser.reopen(try XCTUnwrap(browser.recentlyClosed.first))
            XCTAssertEqual(
                browser.tabs.filter { !$0.isBlank }.compactMap(\.address),
                tabs.prefix(2).compactMap(\.address)
            )
            XCTAssertEqual(browser.recentlyClosed.count, 1)
            browser.reopen()
            XCTAssertEqual(browser.tabs.filter { !$0.isBlank }.compactMap(\.address), tabs.compactMap(\.address))
            XCTAssertEqual(browser.tabs(in: group).count, 2)
            XCTAssertTrue(browser.ghosts.isEmpty)
        }
    }

    func testCancellingDocumentReviewKeepsGroupAndItsMembers() throws {
        try withBrowser { browser, tabs in
            browser.prefs.usesTabGroups = true
            let group = browser.addTabGroup(containing: tabs[0])
            browser.move(tabs[1], toGroup: group)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            let documents = try tabs.prefix(2).enumerated().map { index, tab in
                let url = folder.appendingPathComponent("note-\(index).md")
                try Data("saved".utf8).write(to: url)
                let document = try MarkdownDocument(url: url)
                tab.takeMarkdown(document, editor: nil)
                document.text = "pending \(index)"
                return document
            }
            defer { documents.forEach { $0.discardChanges() } }
            browser.select(tabs[2])

            let cancel: @convention(block) (NSAlert) -> Int = { alert in
                if alert.informativeText.contains(documents[0].url.path) {
                    XCTAssertEqual(browser.activeID, tabs[0].id)
                    return NSApplication.ModalResponse.alertThirdButtonReturn.rawValue
                }
                XCTAssertTrue(alert.informativeText.contains(documents[1].url.path))
                XCTAssertEqual(browser.activeID, tabs[1].id)
                return NSApplication.ModalResponse.alertSecondButtonReturn.rawValue
            }
            let method = try XCTUnwrap(class_getInstanceMethod(NSAlert.self, #selector(NSAlert.runModal)))
            let reply = imp_implementationWithBlock(cancel)
            let original = method_setImplementation(method, reply)
            defer {
                method_setImplementation(method, original)
                imp_removeBlock(reply)
            }

            browser.closeTabGroup(group)
            XCTAssertEqual(browser.tabs(in: group).map(\.id), tabs.prefix(2).map(\.id))
            XCTAssertEqual(documents.map(\.text), ["pending 0", "pending 1"])
            XCTAssertTrue(documents.allSatisfy(\.isDirty))
            XCTAssertTrue(browser.recentlyClosed.isEmpty)
        }
    }

    func testClearTakesEveryLooseTabUnlessTurnedOn() {
        TestWorld.enter()
        let key = "tabs.clearKeepsFront", was = Store.settings.object(forKey: key)
        Store.settings.removeObject(forKey: key)
        XCTAssertFalse(Preferences().clearKeepsFront, "off unless turned on")
        Store.settings.set(was, forKey: key)
        withBrowser(count: 4) { browser, tabs in
            browser.select(tabs[1])
            browser.extendTabSelection(to: tabs[2], modifiers: .command)
            XCTAssertEqual(browser.selectedTabIDs, Set([tabs[1].id, tabs[2].id]))
            browser.clearTabs()
            XCTAssertEqual(browser.tabs.count, 1)
            XCTAssertTrue(browser.tabs[0].isBlank, "off: one click clears the tab on screen too")
        }
    }

    func testClearKeepsActiveLooseTabOnFirstClickAndClearsItOnSecond() {
        withBrowser(count: 4) { browser, tabs in
            browser.prefs.clearKeepsFront = true
            browser.select(tabs[1])
            let active = tabs[1]

            // First click: clears the 3 background loose tabs and keeps the active tab open (#1976).
            browser.clearTabs()
            XCTAssertEqual(browser.tabs.map(\.id), [active.id])
            XCTAssertEqual(browser.activeID, active.id)
            XCTAssertEqual(browser.reopenTitle, "Reopen 3 Cleared Tabs")

            // ⇧⌘T brings all 3 cleared tabs back while keeping the active tab in front.
            browser.reopen()
            XCTAssertEqual(browser.tabs.compactMap(\.address), tabs.compactMap(\.address))
            XCTAssertEqual(browser.activeID, active.id)

            // First click clears background tabs; second click clears the remaining active tab too.
            browser.clearTabs()
            XCTAssertEqual(browser.tabs.map(\.id), [active.id])
            browser.clearTabs()
            XCTAssertEqual(browser.tabs.count, 1)
            XCTAssertTrue(browser.tabs[0].isBlank, "Second Clear closes the remaining active tab into a blank tab")
            XCTAssertFalse(browser.tabs.contains { $0.id == active.id })
        }
    }

    func testClearKeepsCommandPickedTabsOnFirstClickAndClearsThemOnSecond() {
        withBrowser(count: 5) { browser, tabs in
            browser.prefs.clearKeepsFront = true
            browser.select(tabs[1])
            browser.extendTabSelection(to: tabs[3], modifiers: .command)
            browser.extendTabSelection(to: tabs[4], modifiers: .command)
            let kept = [tabs[1].id, tabs[3].id, tabs[4].id]
            XCTAssertEqual(browser.selectedTabIDs, Set(kept))

            browser.clearTabs()
            XCTAssertEqual(browser.tabs.map(\.id), kept)
            XCTAssertEqual(browser.activeID, tabs[1].id)
            XCTAssertEqual(browser.selectedTabIDs, Set(kept))
            XCTAssertEqual(browser.reopenTitle, "Reopen 2 Cleared Tabs")

            browser.clearTabs()
            XCTAssertEqual(browser.tabs.count, 1)
            XCTAssertTrue(browser.tabs[0].isBlank)
            XCTAssertEqual(browser.reopenTitle, "Reopen 3 Cleared Tabs")
        }
    }

    func testClearKeepsShiftPickedRangeBesideTheActiveSplit() {
        withBrowser(count: 5) { browser, tabs in
            browser.prefs.splitView = true
            browser.prefs.clearKeepsFront = true
            browser.pair(tabs[1], with: tabs[2], onLeft: true)
            browser.select(tabs[2])
            browser.extendTabSelection(to: tabs[3], modifiers: .shift)
            XCTAssertEqual(browser.selectedTabIDs, Set([tabs[2].id, tabs[3].id]))

            browser.clearTabs()
            XCTAssertEqual(browser.tabs.map(\.id), [tabs[1].id, tabs[2].id, tabs[3].id])
            XCTAssertEqual(browser.visibleTabIDs, Set([tabs[1].id, tabs[2].id]))
            XCTAssertEqual(browser.reopenTitle, "Reopen 2 Cleared Tabs")
        }
    }

    func testClearKeepsActiveSplitPairOnFirstClickAndClearsItOnSecond() {
        withBrowser(count: 4) { browser, tabs in
            browser.prefs.splitView = true
            browser.prefs.clearKeepsFront = true
            browser.pair(tabs[2], with: tabs[1], onLeft: false)
            browser.select(tabs[1])

            // First click keeps both halves of the active Split View pair.
            browser.clearTabs()
            XCTAssertEqual(Set(browser.tabs.map(\.id)), Set([tabs[1].id, tabs[2].id]))
            XCTAssertEqual(browser.reopenTitle, "Reopen 2 Cleared Tabs")

            // Second click clears both halves of the active pair too.
            browser.clearTabs()
            XCTAssertEqual(browser.tabs.count, 1)
            XCTAssertTrue(browser.tabs[0].isBlank)
        }
    }

    private func withBrowser(count: Int = 4, _ body: (Browser, [Tab]) throws -> Void) rethrows {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.usesTabGroups, prefs.splitView, prefs.clearKeepsFront)
        defer {
            browser.closeAll()
            prefs.usesTabGroups = saved.0
            prefs.splitView = saved.1
            prefs.clearKeepsFront = saved.2
        }
        prefs.usesTabGroups = false
        prefs.splitView = false
        prefs.clearKeepsFront = false
        for number in 1...count {
            if number > 1 {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(number)")!, title: "Tab \(number)")
        }
        try body(browser, browser.tabs)
    }
}
