import AppKit
import XCTest
@testable import Search

/// `set URL of tab …` (Scripting.swift, Search.sdef; #2668): with Settings ›
/// Developer › Let scripts change a tab's address on, an http or https
/// address, or about:blank, goes in a browser window's tab; with it off, or
/// anything else, the tab stays where it was. Never a private tab or window,
/// nor a small window's page. Called directly, through key-value coding as
/// AppleScript's set command does: no Apple event is sent, so no running
/// Search is ever spoken to. Tests/script_sets_url.py loads real pages.
@MainActor
final class ScriptSetsAddressTests: XCTestCase {
    private var was = false

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        was = Shared.prefs.scriptsSetAddress
    }

    override func tearDown() async throws {
        Shared.prefs.scriptsSetAddress = was
    }

    /// A browser window, opened, with one page a script can see.
    private func window(private secret: Bool = false) throws -> (Browser, NSWindow, Tab) {
        let browser = Browser(record: WindowRecord(), privateWindow: secret)
        Browsers.open(browser, frame: nil)
        addTeardownBlock { @MainActor in Browsers.discard(browser) }
        let tab = browser.open(URL(string: "http://127.0.0.1:9/start")!, foreground: true)
        return (browser, try XCTUnwrap(browser.window), tab)
    }

    func testTheDictionaryLetsAScriptSetATabsURL() throws {
        try Self.loadDictionary()
        let tab = try XCTUnwrap(NSScriptClassDescription(for: ScriptTab.self))
        XCTAssertEqual(tab.key(withAppleEventCode: FourCharCode("pURL")), "url")
        // What each property says of itself in the dictionary.
        let sdef = try XMLDocument(contentsOf: Self.sdef)
        func access(_ name: String) throws -> String? {
            try sdef.nodes(forXPath: "//class[@name='tab']/property[@name='\(name)']/@access").first?.stringValue
        }
        XCTAssertEqual(try access("URL"), "rw")
        XCTAssertEqual(try access("name"), "r", "the title stays read-only")
    }

    func testOnlyHttpHttpsAndAboutBlank() {
        for text in ["http://example.com/", "https://example.com/a?b=c", "HTTPS://Example.com", "  https://example.com  ", "about:blank", "ABOUT:BLANK"] {
            XCTAssertNotNil(Scripting.address(text), text)
        }
        for text in ["javascript:alert(1)", "JavaScript:alert(1)", "file:///etc/hosts", "data:text/html,hi", "search://settings",
                     "search://history", "ftp://example.com/", "about:config", "about:blank#x", "https://", "http:///path",
                     "example.com", "", " "] {
            XCTAssertNil(Scripting.address(text), text)
        }
    }

    func testRefusedWhileTheSwitchIsOff() throws {
        let (_, window, tab) = try window()
        Shared.prefs.scriptsSetAddress = false
        let before = tab.address
        window.scriptTabs.last?.setValue("https://example.com/", forKey: "url")
        XCTAssertEqual(tab.address, before)
        XCTAssertNotNil(Scripting.refusal(tab, in: window, to: "https://example.com/"))
    }

    func testOnTheTabGoesThereAndAnythingElseLeavesItWhereItWas() throws {
        let (_, window, tab) = try window()
        Shared.prefs.scriptsSetAddress = true
        let shown = try XCTUnwrap(window.scriptTabs.last)
        for text in ["javascript:alert(1)", "file:///etc/hosts", "data:text/html,hi", "search://settings", "ftp://example.com/"] {
            let before = tab.address
            shown.setValue(text, forKey: "url")
            XCTAssertEqual(tab.address, before, text)
            XCTAssertEqual(Scripting.refusal(tab, in: window, to: text), "Only an http or https address, or about:blank.", text)
        }
        shown.setValue("http://127.0.0.1:9/next", forKey: "url")
        XCTAssertEqual(tab.address?.absoluteString, "http://127.0.0.1:9/next")
        shown.setValue("about:blank", forKey: "url")
        XCTAssertEqual(tab.address?.absoluteString, "about:blank")
    }

    func testNeverAPrivateTabOrWindow() throws {
        Shared.prefs.scriptsSetAddress = true
        let (browser, window, tab) = try window()
        // A private tab in the same window: not one a script can see.
        let secret = browser.open(URL(string: "http://127.0.0.1:9/secret")!, foreground: true, from: Tab(shy: true))
        XCTAssertTrue(secret.shy)
        XCTAssertFalse(window.scriptTabs.map(\.url).contains("http://127.0.0.1:9/secret"))
        XCTAssertNotNil(Scripting.go(secret, in: window, to: "https://example.com/"))
        XCTAssertEqual(secret.address?.absoluteString, "http://127.0.0.1:9/secret")
        XCTAssertNil(Scripting.refusal(tab, in: window, to: "https://example.com/"), "the plain one beside it still may")

        let (_, hidden, inside) = try self.window(private: true)
        XCTAssertTrue(inside.shy)
        XCTAssertNotNil(Scripting.go(inside, in: hidden, to: "https://example.com/"))
        XCTAssertEqual(inside.address?.absoluteString, "http://127.0.0.1:9/start")
    }

    func testNeverASmallWindowsPage() throws {
        Shared.prefs.scriptsSetAddress = true
        let browser = Browser(record: WindowRecord())
        let page = Tab()
        LittleWindow.show(page, for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.holding(page.id))
        defer { little.close() }
        let window = try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber))
        XCTAssertEqual(window.scriptTabs.count, 1, "a script sees it")
        let before = page.address
        window.scriptTabs.first?.setValue("https://example.com/", forKey: "url")
        XCTAssertEqual(page.address, before)
        XCTAssertEqual(Scripting.refusal(page, in: window, to: "https://example.com/"), "Only a browser window's tabs can be sent somewhere.")
    }

    /// Search.sdef, read by Cocoa scripting as it reads Search.app's, as
    /// ScriptProfilesTests loads it.
    private static func loadDictionary() throws {
        guard NSScriptClassDescription(for: ScriptTab.self) == nil else { return }
        let registry = NSScriptSuiteRegistry.shared()
        let load = NSSelectorFromString("_loadSuitesFromSDEFData:bundle:")
        guard registry.responds(to: load) else { throw XCTSkip("no sdef loader in this macOS") }
        registry.perform(load, with: try Data(contentsOf: sdef) as NSData, with: Bundle.main)
    }

    private static let sdef = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../Search.sdef").standardized
}

private extension FourCharCode {
    init(_ code: String) { self = code.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}
