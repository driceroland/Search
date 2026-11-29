import AppKit
import XCTest
@testable import Search

/// ⌘T and ⌘K come up over the page after the address line was clicked
/// into (#1374). The click marks the field as the line's (inlineEdit), and
/// nothing put that mark away: the next ⌘T came up in the line instead of
/// floating, and with Always show the address bar turned off, nowhere.
@MainActor
final class AddressLineLaunchTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func page() throws -> (Browser, () -> Void) {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let before = (prefs.floatingNewTab, prefs.addressLine)
        prefs.floatingNewTab = true
        prefs.addressLine = true
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.go(to: URL(string: "about:blank")!)
        XCTAssertFalse(browser.fieldShowing)
        return (browser, {
            browser.closeAll()
            (prefs.floatingNewTab, prefs.addressLine) = before
        })
    }

    /// The line's field, as a click on it raises it (AddressLine).
    private func clickLine(_ browser: Browser) {
        browser.edit()
        browser.inlineEdit = true
        XCTAssertTrue(browser.editingInline)
    }

    func testCommandTFloatsAfterTheLineWasClicked() throws {
        let (browser, done) = try page()
        defer { done() }
        clickLine(browser)
        // Put away (Escape, a click on the page), then ⌘T.
        browser.editing = false
        XCTAssertFalse(browser.inlineEdit, "the field put away is no longer the line's")
        browser.launch()
        XCTAssertTrue(browser.launching)
        XCTAssertFalse(browser.editingInline, "⌘T's field floats over the page")

        // With the line turned off, ⌘T still brings its field.
        browser.launch()
        XCTAssertFalse(browser.launching)
        browser.prefs.addressLine = false
        browser.launch()
        XCTAssertTrue(browser.launching)
        XCTAssertFalse(browser.editingInline)
    }

    func testCommandTAndKFromTheLinesFieldFloat() throws {
        let (browser, done) = try page()
        defer { done() }
        clickLine(browser)
        browser.launch()
        XCTAssertTrue(browser.launching)
        XCTAssertFalse(browser.editingInline)

        browser.editing = false
        clickLine(browser)
        browser.summon()
        XCTAssertTrue(browser.editing)
        XCTAssertFalse(browser.editingInline, "⌘K's switcher floats over the page")
    }

    // MARK: - ⌘L goes to the bar on screen (idea 1435)

    /// A window with the bar in `place`, on a new tab's blank page.
    private func blank(sidebar: Bool, place: AddressPlace = .side, line: Bool = true) throws -> (Browser, () -> Void) {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let before = (prefs.sidebar, prefs.addressLine, prefs.addressPlace, prefs.sideIcons)
        prefs.sidebar = sidebar
        prefs.addressLine = line
        prefs.addressPlace = place
        prefs.sideIcons = false
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        browser.newTab()
        XCTAssertEqual(browser.active?.isBlank, true)
        XCTAssertFalse(browser.editing, "a new tab's own field, not ⌘L's")
        return (browser, {
            browser.closeAll()
            (prefs.sidebar, prefs.addressLine, prefs.addressPlace, prefs.sideIcons) = before
        })
    }

    func testCommandLOnANewTabGoesToTheBarAcrossTheTop() throws {
        let (browser, done) = try blank(sidebar: false)
        defer { done() }
        XCTAssertTrue(browser.addressLineInSight)
        browser.edit()
        XCTAssertTrue(browser.editingInline, "⌘L types in the bar before the tabs, not the tab's field")
        // Escape: the tab's own field in the middle is back.
        browser.dismiss()
        XCTAssertFalse(browser.editing)
        XCTAssertFalse(browser.inlineEdit)
        XCTAssertTrue(browser.fieldShowing)

        // On a page, too, and ⌘L again puts it away.
        browser.active?.go(to: URL(string: "about:blank")!)
        browser.edit()
        XCTAssertTrue(browser.editingInline)
        browser.edit()
        XCTAssertFalse(browser.editing)

        // Folded away (⌘S), the bar is out of sight: the field over the page.
        browser.folded = true
        browser.edit()
        XCTAssertTrue(browser.editing)
        XCTAssertFalse(browser.editingInline)
    }

    func testCommandLGoesToTheRowAboveThePage() throws {
        let (browser, done) = try blank(sidebar: true, place: .page)
        defer { done() }
        XCTAssertTrue(browser.prefs.toolbar)
        browser.edit()
        XCTAssertTrue(browser.editingInline)
        browser.dismiss()
        XCTAssertFalse(browser.editing)
        // The row stays with the column folded away.
        browser.folded = true
        browser.edit()
        XCTAssertTrue(browser.editingInline)
    }

    func testCommandLGoesToTheBarAtTheTopOfTheColumn() throws {
        let (browser, done) = try blank(sidebar: true, place: .side)
        defer { done() }
        browser.edit()
        XCTAssertTrue(browser.editingInline)
        browser.dismiss()
        // A column of icons has no bar, nor a folded one.
        browser.prefs.sideIcons = true
        XCTAssertFalse(browser.addressLineInSight)
        browser.prefs.sideIcons = false
        browser.folded = true
        XCTAssertFalse(browser.addressLineInSight)
        browser.edit()
        XCTAssertTrue(browser.editing)
        XCTAssertFalse(browser.editingInline)
    }

    func testCommandLWithoutTheBarKeepsItsField() throws {
        let (browser, done) = try blank(sidebar: false, line: false)
        defer { done() }
        XCTAssertFalse(browser.addressLineInSight)
        browser.edit()
        XCTAssertTrue(browser.editing)
        XCTAssertFalse(browser.editingInline)
    }

    func testCommandTStaysInTheNewTabsField() throws {
        let (browser, done) = try blank(sidebar: false)
        defer { done() }
        browser.active?.go(to: URL(string: "about:blank")!)
        browser.newTab()
        XCTAssertEqual(browser.active?.isBlank, true)
        XCTAssertFalse(browser.editingInline, "⌘T's tab keeps its own field")
    }
}
