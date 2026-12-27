import AppKit
import XCTest
@testable import Search

/// #2835: tabs put away with ⌘S by mistake stayed away at every launch, with
/// nothing to say how to have them back.
@MainActor
final class FoldToldTests: XCTestCase {
    private var browser: Browser!
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let previous = (prefs.tabsLayout, prefs.sideHides)
        restore = { (prefs.tabsLayout, prefs.sideHides) = previous }
        prefs.tabsLayout = .top
        prefs.sideHides = false
        ShortcutStore.shared.resetAll()
        Store.settings.removeObject(forKey: "fold.told")
        browser = Browser(record: WindowRecord())
        browser.folded = false
    }

    override func tearDown() async throws {
        browser.closeAll()
        Store.settings.removeObject(forKey: "fold.told")
        restore?()
    }

    func testTheFirstFoldSaysWhatBringsTheTabsBackOnce() {
        browser.toggleFold()
        XCTAssertTrue(browser.folded)
        XCTAssertEqual(browser.announcement, "Tab bar hidden. ⌘S brings it back")
        browser.toggleFold()
        XCTAssertFalse(browser.folded)
        browser.announce("Something else")
        browser.toggleFold()
        XCTAssertEqual(browser.announcement, "Something else", "said once")
    }

    func testBringingThemOutSaysNothing() {
        browser.folded = true
        browser.toggleFold()
        XCTAssertFalse(browser.folded)
        XCTAssertNil(browser.announcement)
    }
}
