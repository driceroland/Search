import AppKit
import XCTest
@testable import Search

/// A row clicked, ⇧Return and ⌘Return open the place where Return would from
/// the same field: the peek, the page in front, or a tab of its own (#2771).
/// No window is drawn, and nothing typed here leaves the Mac.
@MainActor
final class AddressChoiceTests: XCTestCase {
    private let page = URL(string: "http://127.0.0.1:9/page")!
    private let peeked = URL(string: "http://127.0.0.1:9/peeked")!
    private let visited = URL(string: "http://127.0.0.1:9/visited")!
    private let site = SearchSite(name: "Site", host: "site.example", template: "http://127.0.0.1:9/site?q=%s")
    private let shifted = "http://127.0.0.1:9/shift?q=otters"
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
        for on in [\Preferences.floatingNewTab, \.usesTabGroups, \.searchesSites] { set(on, true) }
        for off in [\Preferences.addressLine, \.newTabsArePrivate, \.returnTakesTop, \.engineSuggests,
                    \.newTabEveryTime, \.peekStays] {
            set(off, false)
        }
        set(\.engine, .custom)
        set(\.customEngine, "http://127.0.0.1:9/main?q=%s")
        set(\.customSuggest, "http://127.0.0.1:9/suggest?q=%s")
        set(\.shiftEngine, .custom)
        set(\.shiftCustom, "http://127.0.0.1:9/shift?q=%s")
        browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        home = tab(page)
        browser.showRow([home], active: home.id)
    }

    override func tearDown() async throws {
        // New Tab in Group and Search's own pages write the session at once:
        // an empty row over it, or the next suite's window opens these pages.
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

    /// An empty tab in front, beside the page.
    private func emptyInFront() -> Search.Tab {
        let empty = tab()
        browser.showRow([home, empty], active: empty.id)
        return empty
    }

    // MARK: - over a peek

    func testARowClickedOverAPeekChangesThePeek() throws {
        browser.peek(peeked, from: home)
        let peek = try XCTUnwrap(browser.peekTab)
        browser.edit()
        browser.typed = "visited"
        browser.take(Suggestion(key: "visited", title: "Visited", url: visited, kind: .visited))
        XCTAssertEqual(peek.address, visited)
        XCTAssertEqual(home.address, page, "the page under it stays")
        XCTAssertTrue(browser.peekInFront)
        XCTAssertFalse(browser.editing)
    }

    func testShiftReturnOverAPeekChangesThePeek() throws {
        browser.peek(peeked, from: home)
        let peek = try XCTUnwrap(browser.peekTab)
        browser.edit()
        browser.typed = "otters"
        XCTAssertTrue(browser.submitToShiftEngine())
        XCTAssertEqual(peek.address?.absoluteString, shifted)
        XCTAssertEqual(home.address, page, "the page under it stays")
        XCTAssertTrue(browser.peekInFront)
    }

    func testWordsFromTabSearchChangeThePeek() throws {
        browser.peek(peeked, from: home)
        let peek = try XCTUnwrap(browser.peekTab)
        browser.summon()
        browser.typed = visited.absoluteString
        browser.edit()
        XCTAssertEqual(browser.typed, visited.absoluteString)
        XCTAssertTrue(browser.editingPeek)
        browser.submit()
        XCTAssertEqual(peek.address, visited)
        XCTAssertEqual(home.address, page, "the page under it stays")
    }

    // MARK: - in ⌘K

    func testShiftReturnInTabSearchLeavesThePage() {
        browser.summon()
        browser.typed = "otters"
        XCTAssertTrue(browser.submitToShiftEngine())
        XCTAssertEqual(home.address, page)
        XCTAssertEqual(browser.tabs.count, 2)
        XCTAssertNotEqual(browser.activeID, home.id)
        XCTAssertEqual(browser.active?.address?.absoluteString, shifted)
    }

    func testShiftReturnInTabSearchOnAnEmptyTabSearchesThere() {
        let empty = emptyInFront()
        browser.summon()
        browser.typed = "otters"
        XCTAssertTrue(browser.submitToShiftEngine())
        XCTAssertEqual(browser.activeID, empty.id)
        XCTAssertEqual(browser.tabs.count, 2)
        XCTAssertEqual(empty.address?.absoluteString, shifted)
    }

    func testAnOwnPageClickedInTabSearchHasATabOfItsOwn() throws {
        let empty = emptyInFront()
        browser.summon()
        browser.typed = "search://history"
        browser.take(try XCTUnwrap(browser.offers.first))
        XCTAssertEqual(browser.active?.page?.kind, .history)
        XCTAssertNotEqual(browser.activeID, empty.id)
        XCTAssertTrue(browser.tabs.contains { $0.id == empty.id })
        XCTAssertTrue(empty.isBlank)
    }

    func testAnOwnPageClickedInTheFloatingFieldIsNotKeptForTheNext() throws {
        browser.launch()
        browser.typed = "search://history"
        browser.take(Suggestion(key: "search://history", title: "", url: URL(string: "search://history")!, kind: .known))
        XCTAssertEqual(browser.active?.page?.kind, .history)
        XCTAssertFalse(browser.fieldShowing)
        browser.launch()
        XCTAssertEqual(browser.typed, "")
    }

    // MARK: - ⌘Return with a site in ⌘T's field

    func testCommandReturnWithASiteOpensInFrontInNoGroup() throws {
        XCTAssertNotNil(browser.addTabGroup(containing: home))
        for front in [false, true] {
            browser.select(home)
            browser.launch()
            search(front: front)
            XCTAssertNotEqual(browser.activeID, home.id, "⇧: \(front)")
            XCTAssertEqual(browser.active?.address?.absoluteString, "http://127.0.0.1:9/site?q=otters", "⇧: \(front)")
            XCTAssertNil(browser.active?.groupID, "⇧: \(front)")
        }
    }

    func testCommandReturnWithASiteJoinsTheGroupTheFieldIsFor() throws {
        let group = try XCTUnwrap(browser.addTabGroup(containing: home))
        for front in [false, true] {
            // From a page in no group, so only the field can say which.
            let other = tab(page)
            browser.showRow([home, other], active: other.id)
            browser.newTab(inGroup: group)
            XCTAssertTrue(browser.launching)
            search(front: front)
            XCTAssertNotEqual(browser.activeID, other.id, "⇧: \(front)")
            XCTAssertEqual(browser.active?.address?.absoluteString, "http://127.0.0.1:9/site?q=otters", "⇧: \(front)")
            XCTAssertEqual(browser.active?.groupID, group, "⇧: \(front)")
        }
    }

    /// ⌘L's field is for the page in front: ⌘Return there still opens behind.
    func testCommandReturnWithASiteOverThePageStaysBehind() {
        browser.edit()
        search(front: false)
        XCTAssertEqual(browser.activeID, home.id)
        XCTAssertEqual(home.address, page)
        XCTAssertEqual(browser.tabs.count, 2)
    }

    private func search(front: Bool) {
        browser.siteChip = site
        browser.typed = "otters"
        browser.submit(aside: true, front: front)
    }
}
