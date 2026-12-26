import AppKit
import WebKit
import XCTest
@testable import Search

/// Writing in a page Darken pages has darkened (#2769). WebKit copies the
/// writing's colour onto it when two lines are joined, a list is made or
/// something is pasted, and the colour it found was Search's light one: an
/// email written in a darkened Gmail went out near white, unreadable on the
/// reader's white page. A test world of its own, a page never on screen.
@MainActor
final class DuskWritingTests: XCTestCase {
    private var web: WKWebView!
    private var window: NSWindow!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), configuration: configuration)
        window = NSWindow(contentRect: web.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = web
    }

    override func tearDown() async throws {
        window.contentView = nil
        window.close()
        web = nil
        window = nil
    }

    /// A light page with a box to write in, darkened in its own colours.
    private func open(_ css: String) async throws {
        web.loadHTMLString("""
        <!doctype html><style>body { background: #fff; font: 14px Arial } \(css)</style>
        <p>Inbox</p><div id=e class=box contenteditable></div>
        """, baseURL: URL(string: "https://mail.example/"))
        try await until("document.readyState === 'complete' && !!document.getElementById('e')")
        guard try await js("CSS.supports('color', 'oklch(from red l c h)')") as? Bool == true else {
            throw XCTSkip("no relative colours in this WebKit: the filter, which changes no colour, does the darkening")
        }
        _ = try await js(Dusk.shared.forced(for: "mail.example", true) + "; true")
        try await until("document.adoptedStyleSheets.length > 1 && document.adoptedStyleSheets.some(s => !s.disabled && s.cssRules.length > 2)")
        let ink = try await js("getComputedStyle(document.getElementById('e')).color") as? String
        XCTAssertNotEqual(ink, "rgb(34, 34, 34)", "the writing is light while it is written")
    }

    private func js(_ script: String) async throws -> Any? { try await web.evaluateJavaScript(script) }

    private func until(_ condition: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<200 {
            if try await js(condition) as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("never: \(condition)", file: file, line: line)
        throw CancellationError()
    }

    /// The box's markup after `edit`, from the same four lines each time.
    private func after(_ edit: String) async throws -> String {
        let left = try await js("""
        (function () {
          var e = document.getElementById('e'), s = getSelection();
          document.activeElement.blur();
          e.innerHTML = 'one<div>two</div><blockquote style="color:#0000ff">three</blockquote><div>four</div>';
          e.focus();
          \(edit);
          return e.innerHTML;
        })()
        """)
        return try XCTUnwrap(left as? String)
    }

    private let join = "s.collapse(e.children[0].firstChild, 0); document.execCommand('delete')"

    func testJoiningLinesLeavesNoColourOfOurs() async throws {
        try await open(".box { color: #222 }")
        let joined = try await after(join)
        XCTAssertTrue(joined.hasPrefix("one<span>two</span>") || joined.hasPrefix("onetwo"), joined)
        XCTAssertFalse(joined.contains("oklch"), joined)
        XCTAssertTrue(joined.contains("color:#0000ff"), "a colour chosen by the writer stays: \(joined)")
    }

    /// A box that names no colour gets the dark scheme's, plain white.
    func testABoxWithNoColourOfItsOwnIsNotWrittenWhite() async throws {
        try await open("")
        let joined = try await after(join)
        XCTAssertFalse(joined.contains("255, 255, 255") || joined.contains("oklch"), joined)
        let list = try await after("s.selectAllChildren(e); document.execCommand('insertUnorderedList')")
        XCTAssertFalse(list.contains("255, 255, 255") || list.contains("oklch"), list)
    }

    /// Moved into a coloured quote, the line keeps the site's own colour.
    func testALineJoinedToAQuoteKeepsTheSitesColour() async throws {
        try await open(".box { color: #222 }")
        let joined = try await after("s.collapse(e.children[2].firstChild, 0); document.execCommand('delete')")
        XCTAssertTrue(joined.contains("rgb(34, 34, 34)"), joined)
        XCTAssertFalse(joined.contains("oklch"), joined)
    }

    func testAColourPickedStaysAndSoDoesTheTextsOwn() async throws {
        try await open(".box { color: #222 }")
        let red = try await after("document.execCommand('styleWithCSS', false, true); s.selectAllChildren(e.children[0]); document.execCommand('foreColor', false, '#ff0000')")
        XCTAssertTrue(red.contains("rgb(255, 0, 0)"), red)
        // Named before the edit, in whatever way: the page's.
        let theirs = try await after("""
        e.innerHTML = 'one<div>two</div><p style="color: oklch(0.9 0 0)">x</p>';
          e.focus(); e.dispatchEvent(new InputEvent('beforeinput', { bubbles: true })); \(join)
        """)
        XCTAssertTrue(theirs.contains("oklch(0.9 0 0)"), theirs)
        XCTAssertEqual(theirs.components(separatedBy: "oklch").count, 2, theirs)
    }

    /// A coloured word deleted, WebKit gives its colour to what is typed
    /// next, as <font color>, or as a style where the page asks for those.
    func testWhatIsTypedForADeletedWordHasTheWordsOwnColour() async throws {
        try await open(".box { color: #222 } .named { color: #080 }")
        let words = ["<font id=w color='#cc0000'>red</font>", "<font id=w color=cc0000>red</font>", "<b id=w style='color:#cc0000'>red</b>"]
        for word in words {
            for css in [false, true] {
                let typed = try await typed(over: word, css: css)
                XCTAssertTrue(typed.contains("color: rgb(204, 0, 0)"), "\(word): \(typed)")
                XCTAssertFalse(typed.contains("oklch"), "\(word): \(typed)")
            }
        }
        // Coloured by a rule of the page's, which no reader has: the mail's own.
        let named = try await typed(over: "<b id=w class=named>green</b>", css: false)
        XCTAssertTrue(named.contains("new"), named)
        XCTAssertFalse(named.contains("oklch"), named)
    }

    /// The box's markup once `word` is deleted and another typed, the word
    /// first given the time to be darkened.
    private func typed(over word: String, css: Bool) async throws -> String {
        _ = try await js("""
        (function () {
          var e = document.getElementById('e');
          document.activeElement.blur();
          e.innerHTML = "<div>One \(word) two</div>";
        })(); true
        """)
        try await until("getComputedStyle(document.getElementById('w')).color.indexOf('oklch(') === 0")
        let left = try await js("""
        (function () {
          var e = document.getElementById('e');
          e.focus();
          document.execCommand('styleWithCSS', false, \(css));
          getSelection().selectAllChildren(document.getElementById('w'));
          document.execCommand('delete');
          document.execCommand('insertText', false, 'new');
          return e.innerHTML.replace(/--office-dusk[^;]*;/g, '');
        })()
        """)
        return try XCTUnwrap(left as? String)
    }

    func testUndoStillWorks() async throws {
        try await open(".box { color: #222 }")
        let undone = try await after(join + "; document.execCommand('undo')")
        XCTAssertTrue(undone.contains("one<div>two</div>"), undone)
    }
}
