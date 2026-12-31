import AppKit
import XCTest
@testable import Search

/// ⌘K finds an open tab by its address whatever the case of either: what is
/// typed was lowercased and the address was not, so "readme" never found a
/// page at /README unless its title said so too.
@MainActor
final class TabSearchAddressCaseTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testAddressInCapitalsIsFoundWhateverTheCaseTyped() throws {
        try withNotes { browser, notes in
            for words in ["readme", "README", "ReadMe"] {
                browser.typed = words
                let first = try XCTUnwrap(browser.offers.first, words)
                XCTAssertEqual(first.tab, notes.id, words)
                XCTAssertEqual(first.title, "127.0.0.1/README", "the row keeps the address's own case")
            }
        }
    }

    func testNameIsStillFoundWhateverTheCaseTyped() throws {
        try withNotes { browser, notes in
            for words in ["notes", "NOTES"] {
                browser.typed = words
                XCTAssertEqual(browser.offers.first?.tab, notes.id, words)
            }
            browser.typed = "elsewhere"
            XCTAssertFalse(browser.offers.contains { $0.tab != nil }, "neither its name nor its address")
        }
    }

    /// ⌘K raised over one page, with "Notes" at /README open behind it.
    private func withNotes(_ body: (Browser, Search.Tab) throws -> Void) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let saved = (prefs.engine, prefs.customEngine, prefs.engineSuggests)
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            (prefs.engine, prefs.customEngine, prefs.engineSuggests) = saved
        }
        // Nothing typed here may leave the Mac.
        prefs.engine = .custom
        prefs.customEngine = "http://127.0.0.1:9/?q=%s"
        prefs.engineSuggests = false
        browser.welcoming = false
        browser.newsShowing = false
        let tabs = try [("README", "Notes"), ("page", "Page")].map { path, title in
            let tab = Search.Tab(configuration: Web.configuration(space: Spaces.current))
            tab.restore(url: try XCTUnwrap(URL(string: "http://127.0.0.1:9/\(path)")), title: title)
            return tab
        }
        browser.showRow(tabs, active: tabs[1].id)
        browser.summon()
        try body(browser, tabs[0])
    }
}
