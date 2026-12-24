import AppKit
import XCTest
@testable import Search

/// Words that found an open tab, ran a command or opened one of Search's own
/// pages have done what they were typed for: they don't come back in the
/// empty tab they were typed in, nor in ⌘T's next field (#2771). No window is
/// drawn, and nothing typed here leaves the Mac.
@MainActor
final class SpentWordsTests: XCTestCase {
    private var undo: [() -> Void] = []
    private var browser: Browser!
    private var home: Search.Tab!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        for on in [\Preferences.floatingNewTab, \.commandBar] { set(on, true) }
        for off in [\Preferences.addressLine, \.newTabsArePrivate, \.returnTakesTop, \.arcTabPopup,
                    \.engineSuggests, \.newTabEveryTime] {
            set(off, false)
        }
        set(\.engine, .custom)
        set(\.customEngine, "http://127.0.0.1:9/main?q=%s")
        browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        home = tab(URL(string: "http://127.0.0.1:9/page"))
        browser.showRow([home], active: home.id)
    }

    override func tearDown() async throws {
        // Search's own pages write the session at once: an empty row over it,
        // or the next suite's window opens these.
        let empty = tab()
        browser.showRow([empty], active: empty.id)
        browser.writeSession(now: true)
        browser.closeAll()
        browser = nil
        home = nil
        undo.reversed().forEach { $0() }
        undo = []
    }

    /// A preference for this test alone.
    private func set<Value>(_ path: ReferenceWritableKeyPath<Preferences, Value>, _ value: Value) {
        let was = Shared.prefs[keyPath: path]
        undo.append { Shared.prefs[keyPath: path] = was }
        Shared.prefs[keyPath: path] = value
    }

    private func tab(_ url: URL? = nil) -> Search.Tab {
        let tab = Search.Tab(configuration: Web.configuration(space: Spaces.current))
        if let url { tab.restore(url: url, title: "Kettlebell club") }
        return tab
    }

    /// An empty tab in front, beside the page.
    private func emptyInFront() -> Search.Tab {
        let empty = tab()
        browser.showRow([home, empty], active: empty.id)
        return empty
    }

    // MARK: - typed in an empty tab

    func testWordsThatFoundATabInTabSearchLeaveNoDraft() throws {
        let choices: [(String, () throws -> Void)] = [
            ("Return", { self.browser.submit() }),
            ("a click", { self.browser.take(try XCTUnwrap(self.browser.offers.first)) }),
        ]
        for (name, choose) in choices {
            let empty = emptyInFront()
            browser.summon()
            browser.typed = "kettle"
            try choose()
            XCTAssertEqual(browser.activeID, home.id, name)
            browser.select(empty)
            XCTAssertEqual(browser.typed, "", name)
        }
    }

    func testACommandLeavesNoDraftInItsEmptyTab() throws {
        let choices: [(String, () throws -> Void)] = [
            ("Return", { self.browser.submit() }),
            ("a click", { self.browser.take(try XCTUnwrap(self.browser.offers.first)) }),
        ]
        for words in ["new tab", "settings"] {
            for (name, choose) in choices {
                let empty = emptyInFront()
                browser.typed = words
                try choose()
                XCTAssertNotEqual(browser.activeID, empty.id, "\(words), \(name)")
                browser.select(empty)
                XCTAssertEqual(browser.typed, "", "\(words), \(name)")
            }
        }
    }

    // MARK: - typed in ⌘T's field

    func testAPageOfSearchsOwnLeavesNoWordsForTheNextNewTab() throws {
        let choices: [(String, () throws -> Void)] = [
            ("Return", { self.browser.submit() }),
            ("⌘Return", { self.browser.submit(aside: true) }),
            ("a click", { self.browser.take(try XCTUnwrap(self.browser.offers.first)) }),
        ]
        for words in ["history", "search://history"] {
            // ⌘Return takes the words alone, so "history" is a search there,
            // and the list has no row for an address like search://history.
            for (name, choose) in choices where name != (words == "history" ? "⌘Return" : "a click") {
                browser.select(home)
                browser.launch()
                browser.typed = words
                try choose()
                XCTAssertEqual(browser.active?.page?.kind, .history, "\(words), \(name)")
                browser.select(home)
                browser.launch()
                XCTAssertTrue(browser.launching)
                XCTAssertEqual(browser.typed, "", "\(words), \(name)")
                browser.typed = ""
                browser.dismiss()
            }
        }
    }

    /// Search's own pages open in a regular window from a private one, whose
    /// field had nobody to put it away.
    func testAPrivateWindowsFieldIsDoneWithTheWordsToo() {
        // The regular window, out of sight.
        let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 400, height: 300),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        browser.window = window
        Browsers.register(browser)
        let secret = Browser(record: WindowRecord(), privateWindow: true)
        defer {
            secret.closeAll()
            window.orderOut(nil)
            browser.window = nil
        }
        secret.welcoming = false
        let page = Search.Tab(shy: true)
        page.restore(url: URL(string: "http://127.0.0.1:9/secret")!, title: "Secret")
        let empty = Search.Tab(shy: true)
        for (name, aside) in [("Return", false), ("⌘Return", true)] {
            secret.showRow([page, empty], active: page.id)
            secret.launch()
            secret.typed = "search://history"
            secret.submit(aside: aside)
            XCTAssertEqual(browser.active?.page?.kind, .history, name)
            XCTAssertFalse(secret.launching, name)
            XCTAssertEqual(secret.typed, "", name)
            secret.launch()
            XCTAssertEqual(secret.typed, "", "\(name), the next ⌘T")
            secret.dismiss()
        }
        secret.select(empty)
        secret.typed = "search://history"
        secret.submit()
        XCTAssertEqual(secret.typed, "")
        secret.select(page)
        secret.select(empty)
        XCTAssertEqual(secret.typed, "", "back in the empty tab")
    }

    /// New Tab with New tabs are private on: the command's name isn't words
    /// for the private tab it opens.
    func testACommandsNameIsNotCarriedIntoTheTabItOpens() {
        set(\.newTabsArePrivate, true)
        browser.edit()
        browser.typed = "new tab"
        browser.take(.command(.menu("file.newTab")))
        XCTAssertEqual(browser.active?.shy, true)
        XCTAssertEqual(browser.typed, "")
        XCTAssertEqual(browser.active?.draft, "")
    }

    // MARK: - still kept

    func testWordsPutAwayComeBack() {
        browser.launch()
        browser.typed = "half typed"
        browser.dismiss()
        browser.launch()
        XCTAssertEqual(browser.typed, "half typed", "Escape")
        // ⌘, or ⌘Y pressed over them, not run by them.
        browser.show(InternalPage(.history))
        browser.select(home)
        browser.launch()
        XCTAssertEqual(browser.typed, "half typed", "another page brought up")
    }

    func testWordsOnAnEmptyTabWaitForIt() {
        let empty = emptyInFront()
        browser.typed = "half typed"
        browser.select(home)
        browser.select(empty)
        XCTAssertEqual(browser.typed, "half typed")
    }
}
