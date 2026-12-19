import AppKit
import XCTest
@testable import Search

/// #1882: with ⌘S making the column icons only (foldsToIcons), the switch
/// turned off while ⌘S has the column as icons left it that way, with no ⌘S
/// to bring the titles back. The switch going off now gives the column back
/// the layout chosen in Settings, and a layout chosen after ⌘S stays chosen.
@MainActor
final class FoldIconsSwitchTests: XCTestCase {
    private var browser: Browser?
    private var restore: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        browser?.closeAll()
        restore?()
        try await super.tearDown()
    }

    private func layout(_ tabs: TabsLayout) -> Preferences {
        let prefs = Shared.prefs
        let previous = (
            prefs.tabsLayout,
            prefs.sideHides,
            prefs.foldsToIcons,
            prefs.narrowsToIcons,
            prefs.iconsTurnedByFold
        )
        restore = {
            prefs.foldsToIcons = false
            (prefs.tabsLayout, prefs.sideHides, prefs.narrowsToIcons) = (previous.0, previous.1, previous.3)
            prefs.iconsTurnedByFold = previous.4
            prefs.foldsToIcons = previous.2
        }
        prefs.foldsToIcons = false
        prefs.iconsTurnedByFold = false
        prefs.narrowsToIcons = false
        prefs.sideHides = false
        prefs.tabsLayout = tabs
        prefs.foldsToIcons = true
        return prefs
    }

    private func window() -> Browser {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        self.browser = browser
        browser.folded = false
        return browser
    }

    func testTheSwitchTurnedOffGivesTheTitlesBack() {
        let prefs = layout(.left)
        let browser = window()
        browser.toggleFold()
        XCTAssertTrue(prefs.sideIcons, "⌘S makes the column icons only")
        prefs.foldsToIcons = false
        XCTAssertFalse(prefs.sideIcons, "the titles come back with the switch off")
        XCTAssertFalse(prefs.iconsTurnedByFold)
        XCTAssertEqual(prefs.tabsLayout, .left)
    }

    func testIconsChosenInSettingsStayIcons() {
        let prefs = layout(.icons)
        let browser = window()
        browser.toggleFold()
        XCTAssertFalse(prefs.sideIcons, "⌘S gives the titles back")
        prefs.foldsToIcons = false
        XCTAssertTrue(prefs.sideIcons, "the layout chosen, icons only, comes back")
        XCTAssertEqual(prefs.tabsLayout, .icons)
    }

    func testTwoPressesLeaveNothingToUndo() {
        let prefs = layout(.left)
        let browser = window()
        browser.toggleFold()
        browser.toggleFold()
        XCTAssertFalse(prefs.sideIcons)
        XCTAssertFalse(prefs.iconsTurnedByFold)
        prefs.foldsToIcons = false
        XCTAssertFalse(prefs.sideIcons)
    }

    func testALayoutChosenAfterTheTurnStaysChosen() {
        let prefs = layout(.left)
        let browser = window()
        browser.toggleFold()
        XCTAssertTrue(prefs.iconsTurnedByFold)
        prefs.tabsLayout = .right
        XCTAssertFalse(prefs.iconsTurnedByFold, "chosen in Settings: nothing of ⌘S's left")
        prefs.foldsToIcons = false
        XCTAssertEqual(prefs.tabsLayout, .right)
    }

    func testTheTurnIsKeptAcrossALaunch() {
        let prefs = layout(.left)
        let browser = window()
        browser.toggleFold()
        let next = Preferences()
        XCTAssertTrue(next.iconsTurnedByFold)
        XCTAssertTrue(next.sideIcons)
    }
}
