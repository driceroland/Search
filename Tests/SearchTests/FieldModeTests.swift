import AppKit
import XCTest
@testable import Search

/// ⌘T's and ⌘K's field goes with what it was raised over: the tab that comes
/// in front has its own, and ⌘K outlasts only the peek under it (#2771). No
/// window is drawn, and nothing typed here leaves the Mac.
@MainActor
final class FieldModeTests: XCTestCase {
    private let page = URL(string: "http://127.0.0.1:9/page")!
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
        for on in [\Preferences.floatingNewTab, \.usesSpaces, \.searchesSites] { set(on, true) }
        for off in [\Preferences.addressLine, \.newTabsArePrivate, \.returnTakesTop, \.engineSuggests,
                    \.newTabEveryTime, \.closesWindowWithLastPage, \.peekStays] {
            set(off, false)
        }
        set(\.engine, .custom)
        set(\.customEngine, "http://127.0.0.1:9/main?q=%s")
        browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        home = tab(page)
        browser.showRow([home], active: home.id)
    }

    override func tearDown() async throws {
        // Closing and spaces write the session: an empty row over it, or the
        // next suite's window opens these pages.
        browser.closePeek()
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
        if let url { tab.restore(url: url, title: "Page") }
        return tab
    }

    private var fields: [(String, () -> Void)] {
        [
            ("⌘T", { self.browser.launch() }),
            ("⌘K", { self.browser.summon() }),
            ("⌘L", { self.browser.edit() }),
        ]
    }

    /// ⌘K, K, and with ⌘ still down a tab comes in front: it stays there.
    func testAWalkEndsWithATabThatComesInFront() throws {
        let elsewhere = URL(string: "http://127.0.0.1:9/elsewhere")!
        let ways: [(String, () throws -> Void)] = [
            ("⇧⌘T", { self.browser.reopen(try XCTUnwrap(self.browser.ghosts.last)) }),
            ("a page opened", { self.browser.open(elsewhere, foreground: true) }),
            ("a private page", { self.browser.openShy(elsewhere) }),
        ]
        for (name, come) in ways {
            let other = tab(URL(string: "http://127.0.0.1:9/other")), gone = tab(elsewhere)
            browser.showRow([home, other, gone], active: gone.id)
            browser.close(gone)
            browser.select(home)
            browser.summon()
            browser.stepSummon()
            try come()
            let front = browser.activeID
            XCTAssertNotEqual(front, home.id, name)
            XCTAssertFalse(browser.summoning, name)
            browser.landSummon()
            XCTAssertEqual(browser.activeID, front, name)
        }
    }

    /// The empty tab in front has its own field, with nothing in it.
    private func hasItsOwnField(_ message: String, line: UInt = #line) {
        XCTAssertEqual(browser.active?.isBlank, true, message, line: line)
        XCTAssertEqual(browser.fieldMode, .blank, message, line: line)
        XCTAssertFalse(browser.launching, message, line: line)
        XCTAssertFalse(browser.summoning, message, line: line)
        XCTAssertNil(browser.siteChip, message, line: line)
        XCTAssertEqual(browser.typed, "", message, line: line)
        XCTAssertTrue(browser.fieldShowing, message, line: line)
    }

    func testAnotherSpacesEmptyTabHasItsOwnField() {
        let first = browser.spaceID
        browser.addSpace(named: "Second")
        let second = browser.spaceID
        XCTAssertNotEqual(first, second)
        defer {
            browser.switchSpace(to: first)
            browser.deleteSpace(second)
        }
        for (name, raise) in fields {
            browser.switchSpace(to: first)
            browser.select(home)
            raise()
            browser.siteChip = SearchSite(name: "Site", host: "site.example", template: "http://127.0.0.1:9/site?q=%s")
            browser.typed = "otters"
            browser.switchSpace(to: second)
            hasItsOwnField(name)
            // And over the page gone back to, none.
            browser.summon()
            browser.switchSpace(to: first)
            XCTAssertEqual(browser.activeID, home.id, name)
            XCTAssertFalse(browser.fieldShowing, name)
            XCTAssertFalse(browser.summoning, name)
        }
    }

    /// The new tab left in place of the last page, alone or beside a pin.
    func testTheTabTheLastPageLeavesHasItsOwnField() throws {
        for pinned in [false, true] {
            for (name, raise) in fields {
                let last = tab(page)
                let pin = tab(URL(string: "http://127.0.0.1:9/pin"))
                browser.showRow(pinned ? [pin, last] : [last], active: last.id)
                if pinned { browser.pin(pin) }
                browser.select(last)
                raise()
                browser.typed = "otters"
                browser.close(last)
                hasItsOwnField("\(name), beside a pin: \(pinned)")
                if pinned { browser.unpin(pin) }
            }
        }
    }

    func testTabSearchOutlastsThePeekUnderIt() throws {
        browser.peek(URL(string: "http://127.0.0.1:9/peeked")!, from: home)
        XCTAssertNotNil(browser.peekTab)
        browser.edit()
        XCTAssertTrue(browser.editingPeek)
        browser.summon()
        browser.typed = "otters"
        browser.closePeek()
        XCTAssertTrue(browser.summoning)
        XCTAssertTrue(browser.editing)
        XCTAssertEqual(browser.typed, "otters")
    }

    func testThePeeksOwnFieldStillGoesWithIt() {
        browser.peek(URL(string: "http://127.0.0.1:9/peeked")!, from: home)
        browser.edit()
        browser.closePeek()
        XCTAssertFalse(browser.editing)
    }

    /// ⌘K, K, then another key, ⌘ held all along: letting go of it opens
    /// nothing, now or after the next ⌘K.
    func testAWalkEndsWithTheKeyThatReplacesTabSearch() {
        let other = tab(URL(string: "http://127.0.0.1:9/other"))
        let third = tab(URL(string: "http://127.0.0.1:9/third"))
        browser.showRow([home, other, third], active: home.id)
        for (name, raise) in fields where name != "⌘K" {
            browser.select(home)
            browser.summon()
            browser.stepSummon()
            raise()
            browser.landSummon()
            XCTAssertEqual(browser.tabs.map(\.id), [home.id, other.id, third.id], name)
            XCTAssertEqual(browser.activeID, home.id, name)
            XCTAssertTrue(browser.editing, name)
            browser.summon()
            browser.landSummon()
            XCTAssertTrue(browser.summoning, "\(name), then ⌘K with no walk")
            XCTAssertEqual(browser.activeID, home.id, name)
        }
        browser.stepSummon()
        browser.landSummon()
        XCTAssertNotEqual(browser.activeID, home.id, "a walk still lands")
        XCTAssertFalse(browser.summoning)
    }
}
