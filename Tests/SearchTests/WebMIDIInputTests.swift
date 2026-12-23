import XCTest
import WebKit
@testable import Search

@MainActor final class WebMIDIInputTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func page(shy: Bool = false) async throws -> (Tab, WKWebView) {
        _ = NSApplication.shared
        let tab = Tab(shy: shy, bench: true)
        let web = tab.web
        web.loadHTMLString("""
        <html><body>
        <script>window.fixtureReady = true</script></body></html>
        """, baseURL: URL(string: "https://example.org/"))
        for _ in 0..<200 {
            if (try? await web.evaluateJavaScript("window.fixtureReady")) as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        tab.didCommit()
        return (tab, web)
    }

    private func exposed(_ web: WKWebView) async throws -> [String]? {
        try await web.evaluateJavaScript("""
        [typeof navigator.requestMIDIAccess, typeof window.MIDIAccess, typeof window.MIDIInput,
         typeof window.webkit?.messageHandlers?.searchMIDI]
        """) as? [String]
    }

    /// Off by default: pages see no Web MIDI at all, not even its constructors.
    func testOffByDefault() async throws {
        let saved = Store.settings.object(forKey: WebMIDI.key)
        defer { Store.settings.set(saved, forKey: WebMIDI.key); Shared.prefs.webMIDI = Store.settings.bool(forKey: WebMIDI.key) }
        Store.settings.removeObject(forKey: WebMIDI.key)
        XCTAssertFalse(Preferences().webMIDI)
        Shared.prefs.webMIDI = false
        let (_, web) = try await page()
        let state = try await exposed(web)
        XCTAssertEqual(state, ["undefined", "undefined", "undefined", "undefined"])
    }

    /// Never in a private tab, even with the setting on.
    func testNeverInPrivateTabs() async throws {
        let old = Shared.prefs.webMIDI
        defer { Shared.prefs.webMIDI = old }
        Shared.prefs.webMIDI = true
        XCTAssertFalse(WebMIDI.offered(shy: true))
        let (_, web) = try await page(shy: true)
        let state = try await exposed(web)
        XCTAssertEqual(state, ["undefined", "undefined", "undefined", "undefined"])
    }

    /// On: the page has it, the handler stays out of its world, and asking
    /// without a click or key press is refused before any sheet.
    func testOnNeedsAGesture() async throws {
        let old = Shared.prefs.webMIDI
        defer { Shared.prefs.webMIDI = old }
        Shared.prefs.webMIDI = true
        let (_, web) = try await page()
        let state = try await exposed(web)
        XCTAssertEqual(state, ["function", "function", "function", "undefined"])
        let denial = try await web.callAsyncJavaScript("try { await navigator.requestMIDIAccess(); return 'allowed' } catch(e) { return e.name }", contentWorld: .page)
        XCTAssertEqual(denial as? String, "NotAllowedError")
    }
}
