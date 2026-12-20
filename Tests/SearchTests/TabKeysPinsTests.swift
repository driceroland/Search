import AppKit
import XCTest
@testable import Search

/// Which pins count for Next Tab, Previous Tab and ⌘1–9 (#1832, #1963).
@MainActor
final class TabKeysPinsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testPinChoicesShareNumberingAndCycling() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let pinsBefore = Pins.defs(browser.spaceID)
        let oldPrefs = (prefs.tabKeyPins, prefs.sidebar, prefs.listsPins, prefs.showsTabShortcuts)
        let keys = [TabKeyPins.key, "sidebar", "pins.list", "tabs.shortcuts"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        for tab in browser.tabs where tab.pin != nil {
            browser.unpin(tab)
        }
        defer {
            Pins.set(browser.spaceID, pinsBefore, from: browser)
            browser.closeAll()
            prefs.tabKeyPins = oldPrefs.0
            prefs.sidebar = oldPrefs.1
            prefs.listsPins = oldPrefs.2
            prefs.showsTabShortcuts = oldPrefs.3
            for (key, value) in saved {
                Store.settings.set(value, forKey: key)
            }
        }
        prefs.sidebar = true
        prefs.listsPins = true
        prefs.showsTabShortcuts = true
        let pins = (0..<3).map { n -> Tab in
            let tab = Tab()
            tab.pin = "P\(n)"
            tab.home = URL(string: "https://pin\(n).example")
            tab.listed = n != 0
            if n == 2 {
                tab.pinFolder = UUID()
            }
            return tab
        }
        let loose = (0..<3).map { n -> Tab in
            let tab = Tab()
            tab.setAddressOptimistically(URL(string: "https://tab\(n).example")!)
            return tab
        }
        for tab in pins + loose {
            browser.insert(tab, at: browser.tabs.count)
        }
        let mine = Set((pins + loose).map(\.id))
        for tab in browser.tabs where !mine.contains(tab.id) {
            browser.close(tab)
        }
        XCTAssertEqual(browser.tabs.map(\.id), (pins + loose).map(\.id), "only this test's tabs")

        prefs.tabKeyPins = .all
        XCTAssertEqual(browser.tabShortcutTargets.map(\.id), (pins + loose).map(\.id))

        prefs.tabKeyPins = .squares
        XCTAssertEqual(browser.tabShortcutTargets.map(\.id), ([pins[0]] + loose).map(\.id))
        browser.commandHeld = true
        XCTAssertEqual(browser.tabShortcutNumbers[pins[0].id], 1)
        XCTAssertNil(browser.tabShortcutNumbers[pins[1].id])
        XCTAssertNil(browser.tabShortcutNumbers[pins[2].id])
        XCTAssertEqual(browser.tabShortcutNumbers[loose[0].id], 2)

        browser.select(loose[0])
        browser.select(index: 0)
        XCTAssertEqual(browser.activeID, pins[0].id)
        browser.step(1)
        XCTAssertEqual(browser.activeID, loose[0].id, "Next Tab passes both pinned rows")
        browser.select(pins[2])
        browser.step(-1)
        XCTAssertEqual(browser.activeID, pins[0].id, "Previous Tab passes the pinned row outside the folder")
        browser.step(-1)
        XCTAssertEqual(browser.activeID, loose[2].id, "Previous Tab wraps past the first pinned square")

        prefs.listsPins = false
        XCTAssertEqual(
            browser.tabShortcutTargets.map(\.id),
            (pins + loose).map(\.id),
            "with pinned rows off, every pin is drawn as a square"
        )
        prefs.listsPins = true

        prefs.tabKeyPins = .none
        XCTAssertEqual(browser.tabShortcutTargets.map(\.id), loose.map(\.id))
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

    func testPreviousPinShortcutPreferenceCarriesOver() {
        let store = Store.settings
        let keys = [TabKeyPins.key, TabKeyPins.legacyKey]
        let saved = keys.map { ($0, store.object(forKey: $0)) }
        defer {
            for (key, value) in saved {
                store.set(value, forKey: key)
            }
        }
        keys.forEach(store.removeObject(forKey:))

        XCTAssertEqual(Preferences().tabKeyPins, .all)
        XCTAssertNil(store.object(forKey: TabKeyPins.key), "reading defaults does not write a preference")
        store.set(false, forKey: TabKeyPins.legacyKey)
        XCTAssertEqual(Preferences().tabKeyPins, .all)
        store.set(true, forKey: TabKeyPins.legacyKey)
        XCTAssertEqual(Preferences().tabKeyPins, .none)

        let prefs = Preferences()
        prefs.tabKeyPins = .squares
        XCTAssertEqual(Preferences().tabKeyPins, .squares, "a new choice takes priority over the old switch")
    }
}
