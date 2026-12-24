import AppKit
import XCTest
@testable import Search

/// A site picked in the address field with Tab searches that field's own
/// words. The other places that take words, a tab's own editor, Paste and Go
/// and the launcher, have no site in sight, and searched on it too, and ⌘K,
/// which finds open tabs, kept it (#2771).
@MainActor
final class PickedSiteTests: XCTestCase {
    private let page = URL(string: "http://127.0.0.1:9/page")!
    private let site = SearchSite(name: "Site", host: "site.example", template: "http://127.0.0.1:9/site?q=%s")
    private var undo: [() -> Void] = []
    private var browser: Browser!
    private var tab: Search.Tab!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        undo.append { NSApp.setActivationPolicy(policy) }
        set(\.searchesSites, true)
        set(\.engineSuggests, false)
        set(\.returnTakesTop, false)
        // Nothing typed here leaves the Mac.
        set(\.engine, .custom)
        set(\.customEngine, "http://127.0.0.1:9/main?q=%s")
        set(\.customSuggest, "http://127.0.0.1:9/suggest?q=%s")
        set(\.keywords, [Keyword(keyword: "zq", template: "http://127.0.0.1:9/shortcut?q=%s")])
        browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        tab = try XCTUnwrap(browser.tabs.first)
        tab.restore(url: page, title: "Page")
        browser.select(tab)
        // ⌘L, then a site picked with Tab.
        browser.edit()
        browser.siteChip = site
    }

    override func tearDown() async throws {
        browser.closeAll()
        browser = nil
        tab = nil
        undo.reversed().forEach { $0() }
        undo = []
    }

    /// What each field should make of what it is given, the site aside.
    private let usual = [
        ("otters", "http://127.0.0.1:9/main?q=otters"),
        ("zq otters", "http://127.0.0.1:9/shortcut?q=otters"),
        ("http://127.0.0.1:9/typed", "http://127.0.0.1:9/typed"),
    ]

    func testTheAddressFieldSearchesTheSite() {
        browser.typed = "otters"
        browser.submit()
        XCTAssertEqual(tab.address?.absoluteString, "http://127.0.0.1:9/site?q=otters")
    }

    func testATabsOwnEditorPassesOverTheSite() {
        // Return, and a click somewhere else.
        for end in [{ $0.commitTabEdit() }, { $0.finishTabEdit() }] as [(Browser) -> Void] {
            for (words, place) in usual {
                browser.siteChip = site
                browser.beginTabEdit(tab, card: false)
                browser.tabDraft = words
                end(browser)
                XCTAssertEqual(tab.address?.absoluteString, place)
            }
        }
    }

    func testPasteAndGoPassesOverTheSite() {
        keepClipboard()
        for (words, place) in usual {
            browser.edit()
            browser.siteChip = site
            copy(words)
            browser.pasteAndGo()
            XCTAssertEqual(tab.address?.absoluteString, place)
        }
    }

    func testPasteAndGoInASmallWindowPassesOverTheSite() throws {
        keepClipboard()
        let aside = Search.Tab()
        aside.restore(url: page, title: "Aside")
        LittleWindow.show(aside, for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.holding(aside.id))
        defer { little.close() }
        for (words, place) in usual {
            copy(words)
            little.run("tabs.pasteAndGo")
            XCTAssertEqual(aside.address?.absoluteString, place)
        }
        XCTAssertEqual(browser.siteChip, site, "the field in the window keeps it")
    }

    func testTheLauncherPassesOverTheSite() {
        set(\.launcher, true)
        set(\.launcherLittle, false)
        set(\.bench, true)
        let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        let previous = Front.shared.browser
        Front.shared.set(browser)
        let launcher = Launcher()
        defer {
            launcher.dismiss(keeping: false)
            Front.shared.set(previous)
            window.close()
        }
        for (words, place) in usual {
            browser.edit()
            browser.siteChip = site
            launcher.show()
            launcher.type(words)
            launcher.submit()
            XCTAssertEqual(browser.active?.address?.absoluteString, place)
        }
    }

    // MARK: - ⌘K

    func testTabSearchLetsGoOfTheSite() {
        browser.typed = "otters"
        browser.summon()
        XCTAssertNil(browser.siteChip)
        XCTAssertEqual(browser.typed, "otters")
        XCTAssertEqual(browser.offers.map(\.url.absoluteString), ["http://127.0.0.1:9/main?q=otters"])
        browser.submit()
        XCTAssertEqual(browser.active?.address?.absoluteString, "http://127.0.0.1:9/main?q=otters")
        XCTAssertEqual(tab.address, page)
    }

    /// Escape took the site out and left the field up, for this page now.
    func testTabSearchRaisedOverASiteIsPutAwayAtOnce() {
        for words in ["", "otters"] {
            browser.edit()
            browser.siteChip = site
            browser.typed = words
            browser.summon()
            browser.dismiss()
            XCTAssertFalse(browser.summoning, words)
            XCTAssertFalse(browser.fieldShowing, words)
            XCTAssertEqual(browser.typed, "", words)
        }
    }

    func testASiteOfferedBeforeTabSearchIsNotATabAwayInIt() {
        browser.siteChip = nil
        browser.typed = "reddit"
        XCTAssertNotNil(browser.typing.siteOffer)
        browser.summon()
        XCTAssertNil(browser.typing.siteOffer)
        XCTAssertFalse(browser.lockSiteOffer())
        XCTAssertNil(browser.siteChip)
        XCTAssertEqual(browser.typed, "reddit")
        // The words back in ⌘L, and the site with them.
        browser.edit()
        XCTAssertNotNil(browser.typing.siteOffer)
    }

    // MARK: - set up

    /// A preference for this test alone.
    private func set<Value>(_ path: ReferenceWritableKeyPath<Preferences, Value>, _ value: Value) {
        let saved = Shared.prefs[keyPath: path]
        undo.append { Shared.prefs[keyPath: path] = saved }
        Shared.prefs[keyPath: path] = value
    }

    /// The clipboard is the person's own: all of it comes back, not its text alone.
    private func keepClipboard() {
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
    }

    private func copy(_ words: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(words, forType: .string)
    }
}
