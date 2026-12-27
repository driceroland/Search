import AppKit
import WebKit
import XCTest
@testable import Search

/// Settings › Browsing › Pages › Highlight only the words you select
/// (SnugSelection.swift, #2849): the highlight ends with the words, not at
/// the edge of the page, and what it can't paint as well as WebKit is left
/// to WebKit. No window is shown, so the grey of a window that isn't in
/// front is the one painted.
@MainActor
final class SnugSelectionTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// The issue's own page: a paragraph and a list, selected from the first
    /// word to the middle of the fourth line.
    private static let list = """
    <p id=a>Here is a random set of bullet points:</p>
    <ul><li id=one>Check server logs</li><li>Update dependencies</li><li>Verify edge cases</li>\
    <li id=b>Clear browser cache</li><li>Test keyboard</li></ul>
    """
    private static let acrossTheList = "getSelection().setBaseAndExtent(id('a').firstChild, 0, id('b').firstChild, 5)"

    // MARK: - what is painted

    func testTheHighlightEndsWithTheWords() async throws {
        for snug in [false, true] {
            let page = try await Page(Self.list, snug: snug)
            try await page.select(Self.acrossTheList)
            let picture = try await page.picture()
            let line = try await page.box("one")
            // Past the words, on the first line of the list: a bar, or the page.
            XCTAssertEqual(picture.isPage(x: line.maxX - 20, y: line.midY), snug, "beside the words, snug: \(snug)")
            // Just inside the line, before its first letter's stem.
            XCTAssertFalse(picture.isPage(x: line.minX + 1, y: line.minY + 4), "the words themselves, snug: \(snug)")
        }
    }

    func testItIsPaintedInWebKitsOwnColour() async throws {
        for scheme in ["light", "dark"] {
            var colours: [NSColor] = []
            for snug in [false, true] {
                let page = try await Page("<style>:root{color-scheme:\(scheme)}</style>" + Self.list, snug: snug)
                try await page.select(Self.acrossTheList)
                let line = try await page.box("one")
                colours.append(try await page.picture().colour(x: line.minX + 1, y: line.minY + 4))
            }
            XCTAssertTrue(Picture.same(colours[0], colours[1]), "\(scheme): \(colours)")
        }
    }

    /// Dark pages darkens every sheet of a page, but not this one, which has
    /// a colour for a dark page already.
    func testDarkPagesLeavesItsColourAlone() async throws {
        let page = try await Page(Self.list, snug: true)
        try await page.select(Self.acrossTheList)
        let marked = try await page.ask("return document.adoptedStyleSheets.filter(s => s.__searchOwn).length") as? Int
        XCTAssertEqual(marked, 1)
        XCTAssertTrue(DuskColours.engine.contains("!s.__searchOwn"))
        let seen = try await page.web.evaluateJavaScript("document.adoptedStyleSheets.filter(s => s.__searchOwn).length") as? Int
        XCTAssertEqual(seen, 0, "the mark is Search's, not the page's to read")
    }

    // MARK: - what is highlighted, and what is left to WebKit

    func testWhatCannotBeSelectedIsLeftOut() async throws {
        let page = try await Page("<p id=a>Before <span style='-webkit-user-select:none'>not this</span> after</p>", snug: true)
        for (from, to) in [("firstChild, 0", "lastChild, 4"), ("lastChild, 4", "firstChild, 0")] {
            let (f, t) = (from.replacingOccurrences(of: "f", with: "id('a').f", options: .anchored).replacingOccurrences(of: "l", with: "id('a').l", options: .anchored),
                          to.replacingOccurrences(of: "f", with: "id('a').f", options: .anchored).replacingOccurrences(of: "l", with: "id('a').l", options: .anchored))
            try await page.select("getSelection().setBaseAndExtent(\(f), \(t))")
            let state = try await page.state()
            XCTAssertEqual(state.words, ["Before ", " aft"])
            XCTAssertTrue(state.clear)
        }
    }

    func testWebKitPaintsWhereTheWordsWouldLookUnselected() async throws {
        let html = Self.list + """
        <p id=own class=own>A colour of its own</p><style>.own::selection { background: #a33 }</style>
        <p id=write contenteditable>Writing</p><input id=field value=words><x-words id=host></x-words>
        <script>customElements.define('x-words', class extends HTMLElement {
          constructor() { super(); this.attachShadow({ mode: 'open' }).innerHTML = '<p>In a tree of its own</p>'; }
        });</script>
        """
        let page = try await Page(html, snug: true)
        let cases = [
            "a site's own colour": "getSelection().setBaseAndExtent(id('own').firstChild, 0, id('own').firstChild, 6)",
            "one that runs into it": "getSelection().setBaseAndExtent(id('a').firstChild, 0, id('own').firstChild, 6)",
            "editable text": "getSelection().setBaseAndExtent(id('write').firstChild, 0, id('write').firstChild, 4)",
            "a field": "id('field').focus(); id('field').select()",
            "a shadow root": "const t = id('host').shadowRoot.firstChild.firstChild; getSelection().setBaseAndExtent(t, 0, t, 4)",
            "into a shadow root": "const t = id('host').shadowRoot.firstChild.firstChild; getSelection().setBaseAndExtent(id('a').firstChild, 0, t, 4)",
        ]
        for (name, js) in cases {
            // From a selection it paints itself, as that is when WebKit's is clear.
            try await page.select("if (document.activeElement) document.activeElement.blur(); " + Self.acrossTheList)
            var state = try await page.state()
            XCTAssertTrue(state.clear && !state.words.isEmpty, "before \(name)")
            try await page.select(js)
            state = try await page.state()
            let selected = try await page.ask("return String(getSelection())") as? String ?? ""
            XCTAssertFalse(state.clear, "\(name): \(selected)")
            XCTAssertEqual(state.words, [], "\(name): \(selected)")
        }
    }

    func testNothingSelectedPaintsNothing() async throws {
        let page = try await Page(Self.list, snug: true)
        var state = try await page.state()
        XCTAssertEqual(state.sheets, 0, "a page nothing was selected on has nothing of it")
        try await page.select(Self.acrossTheList)
        try await page.select("getSelection().collapse(id('a').firstChild, 1)")
        state = try await page.state()
        XCTAssertEqual(state.words, [])
        XCTAssertEqual(state.sheets, 1, "one sheet, left there")
    }

    /// A page that sets its sheets again takes this one out: the next
    /// change of the selection puts it back.
    func testAPageThatSetsItsSheetsAgain() async throws {
        let page = try await Page(Self.list, snug: true)
        try await page.select(Self.acrossTheList)
        _ = try await page.web.evaluateJavaScript("document.adoptedStyleSheets = []; CSS.highlights.clear(); 0")
        try await page.select("getSelection().setBaseAndExtent(id('a').firstChild, 0, id('one').firstChild, 5)")
        let state = try await page.state()
        XCTAssertTrue(state.clear)
        XCTAssertEqual(state.words.count, 1)
    }

    // MARK: - the setting

    func testOffUnlessTurnedOnAndFoundInSettings() throws {
        let saved = Store.settings.object(forKey: SnugSelection.key)
        defer {
            Store.settings.set(saved, forKey: SnugSelection.key)
            _ = Preferences()
        }
        Store.settings.removeObject(forKey: SnugSelection.key)
        XCTAssertFalse(Preferences().snugSelection || SnugSelection.on)
        Preferences().snugSelection = true
        XCTAssertTrue(SnugSelection.on, "at once")
        SnugSelection.on = false
        XCTAssertTrue(Preferences().snugSelection && SnugSelection.on, "after a relaunch")

        let row = try XCTUnwrap(SettingsIndex.item(SnugSelection.key))
        XCTAssertEqual(row.group, "pages")
        XCTAssertEqual(row.within, "pages.extras")
        XCTAssertTrue(row.advanced)
        for words in ["selection", "bullet list", "highlight only the words"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == SnugSelection.key }, words)
        }
    }

    func testTurnedOffAndOnOverAPageAlreadyUp() async throws {
        let page = try await Page(Self.list, snug: true)
        try await page.select(Self.acrossTheList)
        _ = try await page.web.evaluateJavaScript(SnugSelection.off + "0", contentWorld: Web.world)
        var state = try await page.state()
        XCTAssertFalse(state.clear)
        XCTAssertEqual(state.words, [])
        _ = try await page.web.evaluateJavaScript(SnugSelection.script + "0", contentWorld: Web.world)
        state = try await page.state()
        XCTAssertTrue(state.clear && state.words.count == 1, "the selection still there is taken up again")
    }

    // MARK: - the page

    private struct Picture {
        let bitmap: NSBitmapImageRep
        let scale: CGFloat

        func colour(x: CGFloat, y: CGFloat) -> NSColor {
            bitmap.colorAt(x: Int(x * scale), y: Int(y * scale)) ?? .clear
        }

        /// The page's own ground: its bottom right corner, where nothing is.
        func isPage(x: CGFloat, y: CGFloat) -> Bool {
            Self.same(colour(x: x, y: y), bitmap.colorAt(x: bitmap.pixelsWide - 4, y: bitmap.pixelsHigh - 4) ?? .clear)
        }

        static func same(_ a: NSColor, _ b: NSColor) -> Bool {
            abs(a.redComponent - b.redComponent) < 0.02 && abs(a.greenComponent - b.greenComponent) < 0.02
                && abs(a.blueComponent - b.blueComponent) < 0.02
        }
    }

    @MainActor
    private final class Page {
        let web: WKWebView
        private let loaded = Loaded()

        init(_ html: String, snug: Bool) async throws {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            config.preferences.inactiveSchedulingPolicy = .none
            if snug {
                config.userContentController.addUserScript(
                    WKUserScript(source: SnugSelection.script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Web.world))
            }
            web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 420), configuration: config)
            web.navigationDelegate = loaded
            web.loadHTMLString("<!doctype html><meta charset=utf-8><style>body{font:15px/20px -apple-system;margin:20px}</style>" + html,
                               baseURL: URL(string: "https://example.test/"))
            for _ in 0..<200 where !loaded.done { try await Task.sleep(nanoseconds: 50_000_000) }
            XCTAssertTrue(loaded.done, "the page loaded")
        }

        func ask(_ body: String) async throws -> Any? {
            try await web.callAsyncJavaScript("const id = i => document.getElementById(i); " + body, arguments: [:], in: nil, contentWorld: Web.world)
        }

        /// Selects, and waits for the page to have heard of it.
        func select(_ js: String) async throws {
            _ = try await ask("{ \(js); } await new Promise(done => setTimeout(done, 60)); return 0")
        }

        /// The runs highlighted, whether WebKit's own selection is clear, and
        /// how many sheets of Search's the page holds.
        func state() async throws -> (words: [String], clear: Bool, sheets: Int) {
            let said = try await ask("""
            const mine = document.adoptedStyleSheets.filter(s => s.__searchOwn);
            const words = ['search-selection', 'search-selection-quiet'].flatMap(n => [...(CSS.highlights.get(n) ?? [])].map(String));
            return { words, clear: mine.some(s => !s.disabled), sheets: mine.length };
            """) as? [String: Any]
            return (said?["words"] as? [String] ?? ["?"], said?["clear"] as? Bool ?? false, said?["sheets"] as? Int ?? -1)
        }

        func box(_ id: String) async throws -> NSRect {
            let sides = try await ask("const r = id('\(id)').getBoundingClientRect(); return [r.x, r.y, r.width, r.height]") as? [Double] ?? []
            return try XCTUnwrap(sides.count == 4 ? NSRect(x: sides[0], y: sides[1], width: sides[2], height: sides[3]) : nil)
        }

        func picture() async throws -> Picture {
            // Given a configuration: without one, WebKit leaves the selection out.
            let image = try await web.takeSnapshot(configuration: WKSnapshotConfiguration())
            let bitmap = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            return Picture(bitmap: bitmap, scale: CGFloat(bitmap.pixelsWide) / web.frame.width)
        }

        private final class Loaded: NSObject, WKNavigationDelegate {
            var done = false
            func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done = true }
        }
    }
}
