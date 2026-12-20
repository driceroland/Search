import AppKit
import XCTest
@testable import Search

/// ⌘T on a new tab with words typed in it keeps them and opens another
/// (#1945); Settings › Tabs › ⌘T always opens another tab (idea 1638); and
/// Settings › Keyboard & Mouse › Escape stops a page that is loading (#1950;
/// idea 1636). No window is shown.
@MainActor
final class NewTabAndEscapeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func window(everyTime: Bool = false, escapeStops: Bool = false) -> (Browser, () -> Void) {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let before = (prefs.newTabEveryTime, prefs.escapeStopsLoading, prefs.floatingNewTab, prefs.newTabsArePrivate)
        prefs.newTabEveryTime = everyTime
        prefs.escapeStopsLoading = escapeStops
        prefs.floatingNewTab = false
        prefs.newTabsArePrivate = false
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        return (browser, {
            browser.closeAll()
            (prefs.newTabEveryTime, prefs.escapeStopsLoading, prefs.floatingNewTab, prefs.newTabsArePrivate) = before
        })
    }

    private var blanks: (Browser) -> [Tab] {
        { $0.tabs.filter { $0.pin == nil && $0.isBlank } }
    }

    func testBothSwitchesAreOffByDefault() {
        Store.settings.removeObject(forKey: "tabs.newEveryTime")
        Store.settings.removeObject(forKey: "keys.escapeStops")
        let prefs = Preferences()
        XCTAssertFalse(prefs.newTabEveryTime)
        XCTAssertFalse(prefs.escapeStopsLoading)
    }

    func testCommandTOnAnEmptyNewTabStaysThere() {
        let (browser, done) = window()
        defer { done() }
        let first = browser.newTab()
        browser.launch()
        browser.launch()
        XCTAssertEqual(blanks(browser).count, 1, "no row of empty tabs")
        XCTAssertEqual(browser.activeID, first.id)
    }

    func testWordsTypedInANewTabStayAndCommandTOpensAnother() {
        let (browser, done) = window()
        defer { done() }
        let first = browser.newTab()
        browser.typed = "weather in hel"
        browser.launch()
        XCTAssertNotEqual(browser.activeID, first.id, "⌘T opened another tab")
        XCTAssertEqual(blanks(browser).count, 2)
        XCTAssertEqual(browser.typed, "", "the new one is empty")
        XCTAssertEqual(first.draft, "weather in hel", "what was typed was not cleared")
        // An empty one now: ⌘T again stays on it, as before.
        let second = browser.activeID
        browser.launch()
        XCTAssertEqual(browser.activeID, second)
        XCTAssertEqual(blanks(browser).count, 2)
        // Back on the first, the words are still there.
        browser.select(first)
        XCTAssertEqual(browser.typed, "weather in hel")
    }

    func testEveryTimeOpensAnotherTabBesideAnEmptyOne() {
        let (browser, done) = window(everyTime: true)
        defer { done() }
        // A window opens with an empty tab of its own: each ⌘T adds one
        // beside it, none is reused.
        let before = blanks(browser).count
        var seen = Set(blanks(browser).map(\.id))
        for _ in 0..<3 {
            browser.launch()
            XCTAssertTrue(seen.insert(browser.activeID ?? UUID()).inserted, "⌘T opened another tab")
        }
        XCTAssertEqual(blanks(browser).count, before + 3)
    }

    func testEscapeLeavesALoadingPageAloneUnlessAskedFor() throws {
        // A server that takes the connection and never answers: the page
        // stays loading until it is stopped.
        let server = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(server) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(server, $0, size) }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(Darwin.listen(server, 8), 0)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(server, $0, &size) }
        }
        let port = UInt16(bigEndian: address.sin_port)

        let (browser, done) = window()
        defer { done() }
        let tab = browser.newTab()
        tab.go(to: URL(string: "http://127.0.0.1:\(port)/hangs")!)
        let until = Date().addingTimeInterval(10)
        while !tab.loading, Date() < until {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        try XCTSkipUnless(tab.loading, "the page never started loading here")
        XCTAssertFalse(browser.escapeStops(), "off: Escape is the page's")
        Shared.prefs.escapeStopsLoading = true
        XCTAssertTrue(browser.escapeStops(), "on: Escape is taken to stop the page")
        // That the page really stops, through the key itself, is
        // Tests/escape_stops.py's: a windowless page here goes on loading.
    }
}
