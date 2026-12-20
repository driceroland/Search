import AppKit
import XCTest
@testable import Search

/// Reload Page (⌘R, the Reload button) reloads the tabs picked with ⇧- or
/// ⌘-click, without going to them (#2282). With nothing picked, or for
/// Reload Page From Origin, it is the tab in front, as before.
@MainActor
final class ReloadSelectedTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func withBrowser(_ body: (Browser, [Tab]) throws -> Void) rethrows {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let saved = browser.prefs.usesTabGroups
        defer {
            browser.closeAll()
            browser.prefs.usesTabGroups = saved
        }
        browser.prefs.usesTabGroups = false
        for number in 1...4 {
            if number > 1 {
                browser.newTab()
            }
            browser.tabs.last?.restore(url: URL(string: "about:blank#\(number)")!, title: "Tab \(number)")
        }
        try body(browser, browser.tabs)
    }

    func testNothingPickedIsTheTabInFront() {
        withBrowser { browser, tabs in
            browser.select(tabs[1])
            XCTAssertEqual(browser.reloadTargets().map(\.id), [tabs[1].id])
        }
    }

    func testARangePickedIsReloadedWhole() {
        withBrowser { browser, tabs in
            browser.select(tabs[1])
            browser.extendTabSelection(to: tabs[3], modifiers: .shift)
            XCTAssertEqual(browser.reloadTargets().map(\.id), [tabs[1].id, tabs[2].id, tabs[3].id])
            XCTAssertEqual(browser.activeID, tabs[1].id, "the tab in front stays in front")
            XCTAssertEqual(
                browser.reloadTargets(fromOrigin: true).map(\.id),
                [tabs[1].id],
                "from origin: the tab in front only"
            )
        }
    }

    func testOnlyWhatIsPickedEvenWithoutTheTabInFront() {
        withBrowser { browser, tabs in
            browser.select(tabs[0])
            browser.extendTabSelection(to: tabs[2], modifiers: .command)
            browser.extendTabSelection(to: tabs[3], modifiers: .command)
            browser.extendTabSelection(to: tabs[0], modifiers: .command)
            let picked = Set(browser.pickedTabs.map(\.id))
            XCTAssertEqual(Set(browser.reloadTargets().map(\.id)), picked)
            XCTAssertFalse(picked.isEmpty)
        }
    }
}
