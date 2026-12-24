import AppKit
import XCTest
@testable import Search

/// Another app's link goes to that app from each of the address field's
/// modes, and Close Tab and Paste and Go chosen in it act on what it was
/// raised for (#2771). No window is drawn, and nothing leaves the Mac.
@MainActor
final class FieldCommandTests: XCTestCase {
    private let page = URL(string: "http://127.0.0.1:9/page")!
    private let peeked = URL(string: "http://127.0.0.1:9/peeked")!
    private let pasted = URL(string: "http://127.0.0.1:9/pasted")!
    private let link = "vnc://host.example"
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
        for on in [\Preferences.floatingNewTab, \.usesTabGroups, \.commandBar] { set(on, true) }
        for off in [\Preferences.addressLine, \.newTabsArePrivate, \.returnTakesTop, \.engineSuggests,
                    \.newTabEveryTime, \.peekStays, \.closeUnderField, \.closesWindowWithLastPage] {
            set(off, false)
        }
        set(\.engine, .custom)
        set(\.customEngine, "http://127.0.0.1:9/main?q=%s")
        browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        begin()
    }

    override func tearDown() async throws {
        // Closing writes the session: an empty row over it, or the next
        // suite's window opens these pages.
        browser.closePeek()
        let empty = tab()
        browser.showRow([empty], active: empty.id)
        browser.writeSession(now: true)
        browser.closeAll()
        browser = nil
        home = nil
        Browser.handedOff = []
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

    private func begin() {
        browser.closePeek()
        home = tab(page)
        let other = tab(URL(string: "http://127.0.0.1:9/other"))
        browser.showRow([home, other], active: home.id)
        browser.typed = ""
        Browser.handedOff = []
    }

    /// Typed, found in the list, and clicked or taken with Return.
    private func choose(_ command: String, _ words: String, clicked: Bool) throws {
        browser.typed = words
        let at = try XCTUnwrap(browser.offers.firstIndex { $0.kind == .command(.menu(command)) }, "\(browser.offers.map(\.title))")
        if clicked {
            browser.take(browser.offers[at])
        } else {
            for _ in 0...at where browser.picked != at { browser.walk(1) }
            XCTAssertEqual(browser.picked, at)
            browser.submit()
        }
    }

    // MARK: - another app's link

    func testAnotherAppsLinkGoesToItFromEachMode() throws {
        try XCTSkipIf(Address.otherApp(from: link) == nil, "nothing opens vnc:// here")
        let ways: [(String, () -> Void, () -> Void)] = [
            ("⌘L", { self.browser.edit() }, { self.browser.submit() }),
            ("⌘T", { self.browser.launch() }, { self.browser.submit() }),
            ("⌘T, ⌘Return", { self.browser.launch() }, { self.browser.submit(aside: true) }),
            ("⌘T, ⇧⌘Return", { self.browser.launch() }, { self.browser.submit(aside: true, front: true) }),
            ("⌘K", { self.browser.summon() }, { self.browser.submit() }),
            ("⌘K, ⌘Return", { self.browser.summon() }, { self.browser.submit(aside: true) }),
            ("⌘K, clicked", { self.browser.summon() }, { self.browser.take(self.browser.offers[0]) }),
        ]
        for (name, raise, go) in ways {
            begin()
            raise()
            browser.typed = link
            go()
            XCTAssertEqual(Browser.handedOff, ["vnc: typed"], name)
            XCTAssertEqual(browser.tabs.count, 2, name)
            XCTAssertEqual(home.address, page, name)
            XCTAssertFalse(browser.fieldShowing, name)
            XCTAssertFalse(browser.summoning, name)
            browser.launch()
            XCTAssertEqual(browser.typed, "", "\(name): the link is used")
            browser.dismiss()
        }
    }

    func testTabSearchSaysTheLinkOpensInAnotherApp() throws {
        try XCTSkipIf(Address.otherApp(from: link) == nil, "nothing opens vnc:// here")
        browser.summon()
        browser.typed = link
        XCTAssertEqual(browser.offers.map(\.title), ["Open in another app"])
        XCTAssertEqual(browser.offers.map(\.url.absoluteString), [link])
    }

    func testAnotherAppsLinkInTabSearchLeavesAnEmptyTabItsWords() throws {
        try XCTSkipIf(Address.otherApp(from: link) == nil, "nothing opens vnc:// here")
        let empty = tab()
        browser.showRow([home, empty], active: empty.id)
        browser.typed = "unfinished"
        browser.summon()
        browser.typed = link
        browser.submit()
        XCTAssertEqual(Browser.handedOff, ["vnc: typed"])
        XCTAssertTrue(empty.isBlank)
        XCTAssertEqual(browser.typed, "unfinished")
    }

    // MARK: - Close Tab

    func testCloseTabClosesThePageUnderTheField() throws {
        for (name, raise) in [("⌘L", { $0.edit() }), ("⌘T", { $0.launch() })] as [(String, (Browser) -> Void)] {
            for clicked in [true, false] {
                begin()
                raise(browser)
                try choose("file.closeTab", "close tab", clicked: clicked)
                XCTAssertFalse(browser.tabs.contains { $0.id == home.id }, name)
                XCTAssertEqual(browser.tabs.count, 1, name)
                XCTAssertFalse(browser.fieldShowing, name)
                browser.launch()
                XCTAssertEqual(browser.typed, "", "\(name): the command is used")
                browser.dismiss()
            }
        }
    }

    func testCloseTabInAPeeksFieldClosesThePeek() throws {
        browser.peek(peeked, from: home)
        browser.edit()
        XCTAssertTrue(browser.editingPeek)
        try choose("file.closeTab", "close tab", clicked: true)
        XCTAssertNil(browser.peekTab)
        XCTAssertTrue(browser.tabs.contains { $0.id == home.id })
        XCTAssertFalse(browser.fieldShowing)
    }

    /// The key still puts the field away first.
    func testCommandWWithTheFieldUpLeavesThePage() {
        for raise in [{ $0.edit() }, { $0.launch() }, { $0.summon() }] as [(Browser) -> Void] {
            raise(browser)
            browser.closeFront()
            XCTAssertFalse(browser.fieldShowing)
            XCTAssertEqual(browser.tabs.count, 2)
        }
    }

    // MARK: - Paste and Go

    func testPasteAndGoGoesWhereTheFieldIsFor() throws {
        copy(pasted.absoluteString)
        for clicked in [true, false] {
            begin()
            browser.launch()
            try choose("tabs.pasteAndGo", "paste and go", clicked: clicked)
            XCTAssertEqual(home.address, page, "⌘T")
            XCTAssertEqual(browser.tabs.count, 3, "⌘T")
            XCTAssertEqual(browser.active?.address, pasted, "⌘T")

            begin()
            browser.edit()
            try choose("tabs.pasteAndGo", "paste and go", clicked: clicked)
            XCTAssertEqual(home.address, pasted, "⌘L")
            XCTAssertEqual(browser.tabs.count, 2, "⌘L")

            begin()
            browser.peek(peeked, from: home)
            let peek = try XCTUnwrap(browser.peekTab)
            browser.edit()
            try choose("tabs.pasteAndGo", "paste and go", clicked: clicked)
            XCTAssertEqual(peek.address, pasted, "a peek")
            XCTAssertEqual(home.address, page, "a peek")
            XCTAssertFalse(browser.fieldShowing)
        }
    }

    /// From the menu bar, with ⌘K up: a tab of its own, as Return there.
    func testPasteAndGoFromTheMenuOverTabSearch() {
        copy(pasted.absoluteString)
        browser.summon()
        browser.pasteAndGo()
        XCTAssertEqual(home.address, page)
        XCTAssertEqual(browser.active?.address, pasted)
        XCTAssertFalse(browser.summoning)
        XCTAssertFalse(browser.fieldShowing)
    }

    func testPasteAndGoToAnOwnPageLeavesTheEmptyTabItsWords() {
        copy("search://history")
        let empty = tab()
        browser.showRow([home, empty], active: empty.id)
        browser.typed = "unfinished"
        browser.summon()
        browser.typed = "kettle"
        browser.pasteAndGo()
        XCTAssertEqual(browser.active?.page?.kind, .history)
        XCTAssertTrue(empty.isBlank)
        browser.select(empty)
        XCTAssertEqual(browser.typed, "unfinished")
    }

    /// The clipboard is the person's own: all of it comes back.
    private func copy(_ words: String) {
        let saved = (NSPasteboard.general.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        undo.append {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects(saved)
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(words, forType: .string)
    }
}
