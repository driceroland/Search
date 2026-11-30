import AppKit
import XCTest
@testable import Search

/// Settings › Tabs › Next Tab, Previous Tab and ⌘1–9 leave out pinned tabs
/// (#1832): off, the pins come first as before; on, only regular tabs.
@MainActor
final class TabKeysPinsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testKeysLeaveOutPinsOnlyWhenAsked() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let pinsBefore = Pins.defs(browser.spaceID)
        for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
        defer {
            Pins.set(browser.spaceID, pinsBefore, from: browser)
            browser.prefs.tabKeysLeaveOutPins = false
            Store.settings.removeObject(forKey: "tabs.keysLeaveOutPins")
            browser.closeAll()
        }
        let pins = (0..<2).map { n -> Tab in
            let tab = Tab()
            tab.pin = "P\(n)"
            tab.home = URL(string: "https://pin\(n).example")
            return tab
        }
        let loose = (0..<3).map { n -> Tab in
            let tab = Tab()
            tab.setAddressOptimistically(URL(string: "https://tab\(n).example")!)
            return tab
        }
        for tab in pins + loose { browser.insert(tab, at: browser.tabs.count) }
        let mine = Set((pins + loose).map(\.id))
        for tab in browser.tabs where !mine.contains(tab.id) { browser.close(tab) }
        XCTAssertEqual(browser.tabs.map(\.id), (pins + loose).map(\.id), "only this test's tabs")

        XCTAssertFalse(browser.prefs.tabKeysLeaveOutPins, "off unless asked for")
        XCTAssertEqual(browser.tabShortcutTargets.first?.id, pins[0].id, "off: ⌘1 is the first pin, as before")

        browser.prefs.tabKeysLeaveOutPins = true
        XCTAssertEqual(browser.tabShortcutTargets.map(\.id), loose.map(\.id), "on: ⌘1–9 count regular tabs only")
        browser.select(index: 0)
        XCTAssertEqual(browser.activeID, loose[0].id)

        browser.step(1)
        XCTAssertEqual(browser.activeID, loose[1].id)
        browser.select(loose[2])
        browser.step(1)
        XCTAssertEqual(browser.activeID, loose[0].id, "Next Tab wraps past the pins")
        browser.step(-1)
        XCTAssertEqual(browser.activeID, loose[2].id, "Previous Tab wraps past the pins")

        browser.select(pins[1])
        browser.step(1)
        XCTAssertEqual(browser.activeID, loose[0].id, "from a pin, Next Tab is the first regular tab")
        browser.select(pins[0])
        browser.step(-1)
        XCTAssertEqual(browser.activeID, loose[2].id, "from a pin, Previous Tab is the last")
    }
}
