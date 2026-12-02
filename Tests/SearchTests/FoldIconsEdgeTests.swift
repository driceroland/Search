import AppKit
import XCTest
@testable import Search

/// Idea 1604: with ⌘S making the column icons only and Only ⌘S brings the
/// folded column back off, the pointer at the window's edge did nothing: the
/// column was icons, not folded, and only a folded column was watched. Now
/// the edge opens the icons with their titles over the page, which stays
/// where the icons leave it, and they go back to icons once the pointer
/// leaves. With both switches off, ⌘S folds the column and the edge brings
/// it out, as before.
@MainActor
final class FoldIconsEdgeTests: XCTestCase {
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

    private func set(foldsToIcons: Bool, staysPut: Bool) -> (Preferences, Browser) {
        let prefs = Shared.prefs
        let previous = (prefs.tabsLayout, prefs.sideHides, prefs.foldsToIcons, prefs.narrowsToIcons,
                        prefs.iconsTurnedByFold, prefs.foldStaysPut)
        restore = {
            prefs.iconsOpened = false
            prefs.foldsToIcons = false
            (prefs.tabsLayout, prefs.sideHides, prefs.narrowsToIcons) = (previous.0, previous.1, previous.3)
            prefs.iconsTurnedByFold = previous.4
            prefs.foldsToIcons = previous.2
            prefs.foldStaysPut = previous.5
        }
        prefs.foldsToIcons = false
        prefs.iconsTurnedByFold = false
        prefs.narrowsToIcons = false
        prefs.sideHides = false
        prefs.tabsLayout = .left
        prefs.foldsToIcons = foldsToIcons
        prefs.foldStaysPut = staysPut
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        self.browser = browser
        browser.folded = false
        return (prefs, browser)
    }

    func testIconsByCommandSOpenFromTheEdge() {
        let (prefs, browser) = set(foldsToIcons: true, staysPut: false)
        XCTAssertFalse(prefs.edgeOpensIcons, "titles: nothing to open")
        browser.toggleFold()
        XCTAssertTrue(prefs.iconColumn)
        XCTAssertFalse(browser.folded, "⌘S made icons, it didn't fold")
        XCTAssertTrue(prefs.edgeOpensIcons, "the edge opens them")
        let icons = prefs.columnWidth
        prefs.iconsOpened = true
        XCTAssertFalse(prefs.iconColumn, "opened, the column has its titles")
        XCTAssertGreaterThan(prefs.columnWidth, icons)
        XCTAssertEqual(prefs.laidColumnWidth, icons, "the page stays where the icons leave it")
    }

    func testCommandSWhileOpenGivesTheTitlesForGood() {
        let (prefs, browser) = set(foldsToIcons: true, staysPut: false)
        browser.toggleFold()
        prefs.iconsOpened = true
        browser.toggleFold()
        XCTAssertFalse(prefs.iconsOpened)
        XCTAssertFalse(prefs.sideIcons)
        XCTAssertEqual(prefs.laidColumnWidth, prefs.columnWidth, "the page beside the titles again")
    }

    func testOnlyCommandSKeepsTheIconsShut() {
        let (prefs, browser) = set(foldsToIcons: true, staysPut: true)
        browser.toggleFold()
        XCTAssertTrue(prefs.iconColumn)
        XCTAssertFalse(prefs.edgeOpensIcons)
    }

    func testIconsChosenInSettingsAreNotOpened() {
        let (prefs, _) = set(foldsToIcons: true, staysPut: false)
        prefs.tabsLayout = .icons
        XCTAssertFalse(prefs.edgeOpensIcons, "a layout chosen, not ⌘S's")
    }

    func testBothOffFoldsAndTheEdgeIsWatched() {
        let (prefs, browser) = set(foldsToIcons: false, staysPut: false)
        browser.toggleFold()
        let folded = expectation(description: "folded")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { folded.fulfill() }
        wait(for: [folded], timeout: 2)
        XCTAssertTrue(browser.folded, "⌘S folds the column away")
        XCTAssertFalse(prefs.edgeOpensIcons)
        XCTAssertTrue(Fold.edgeWatched(sidebar: prefs.sidebar, hides: prefs.sideHides,
                                       staysPut: prefs.foldStaysPut, peeking: browser.peeking))
    }

    func testTheEdgeOpensAndThePointerOverTheColumnKeepsIt() {
        // Shut: only the edge itself, and not with the button held.
        XCTAssertTrue(Fold.iconsOpen(opened: false, over: true, distance: 2, width: 52, pressed: 0, holding: false))
        XCTAssertFalse(Fold.iconsOpen(opened: false, over: true, distance: 30, width: 52, pressed: 0, holding: false),
                       "over the icons, not at the edge: they stay icons")
        XCTAssertFalse(Fold.iconsOpen(opened: false, over: true, distance: 2, width: 52, pressed: 1, holding: false))
        XCTAssertFalse(Fold.iconsOpen(opened: false, over: false, distance: 2, width: 52, pressed: 0, holding: false))
        // Open: as long as the pointer is over the titles' width.
        XCTAssertTrue(Fold.iconsOpen(opened: true, over: true, distance: 200, width: 240, pressed: 0, holding: false))
        XCTAssertFalse(Fold.iconsOpen(opened: true, over: true, distance: 260, width: 240, pressed: 0, holding: false))
        XCTAssertFalse(Fold.iconsOpen(opened: true, over: false, distance: 100, width: 240, pressed: 0, holding: false))
        XCTAssertTrue(Fold.iconsOpen(opened: true, over: false, distance: 400, width: 240, pressed: 0, holding: true),
                      "a popover of the column's holds it")
    }
}
