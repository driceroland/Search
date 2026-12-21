import XCTest
import WebKit
@testable import Search

final class GoogleRequestTests: XCTestCase {
    func testScopeAndEncoding() {
        for url in ["file:///tmp/page", "https://localhost/", "http://192.168.0.1/", "https://x.local", "https://[::1]/", "about:blank"] {
            XCTAssertFalse(GoogleTranslation.eligible(URL(string: url), privateTab: false))
        }
        let site = URL(string: "https://example.org")
        XCTAssertFalse(GoogleTranslation.eligible(site, privateTab: true))
        XCTAssertTrue(GoogleTranslation.eligible(site, privateTab: false))
        let request = GoogleTranslation.request(["C++ & 100%", "a=b"], from: "fr", to: "zh-Hant")
        XCTAssertEqual(request.url?.absoluteString, "https://translate.googleapis.com/translate_a/t?client=gtx&sl=fr&tl=zh-TW")
        XCTAssertEqual(String(data: request.httpBody!, encoding: .utf8), "q=C%2B%2B%20%26%20100%25&q=a%3Db")
    }
}

@MainActor final class GooglePageTranslationTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testPage() async throws {
        _ = NSApplication.shared
        let tab = Tab(bench: true)
        let web = tab.web
        web.loadHTMLString("""
        <html lang="fr"><body><p id="g">Bonjour le monde</p>
        <div hidden>Secret</div><input value="Secret"><span contenteditable>Secret</span>
        <script>window.fixtureReady = true</script></body></html>
        """, baseURL: URL(string: "https://example.org/"))
        for _ in 0..<200 {
            if (try? await web.evaluateJavaScript("window.fixtureReady")) as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        tab.didCommit()
        let prefs = Shared.prefs
        let original = (prefs.googleTranslate, prefs.googleAutoTranslate, prefs.translateTarget)
        defer {
            prefs.googleTranslate = original.0
            prefs.googleAutoTranslate = original.1
            prefs.translateTarget = original.2
            tab.translationGone(sleeping: false)
        }
        prefs.googleTranslate = true
        prefs.googleAutoTranslate = true
        prefs.translateTarget = "en"
        let data = try await web.callAsyncJavaScript(PageTranslator.script + "; return JSON.stringify(__searchTr.collect(true))", contentWorld: Web.world)
        XCTAssertFalse((data as? String ?? "").contains("Secret"))
        _ = try await web.callAsyncJavaScript(PageTranslator.restoreCall, contentWorld: Web.world)
        guard getenv("SEARCH_LIVE_TRANSLATE_TEST") != nil else { return }
        tab.translateIfWanted()
        for _ in 0..<300 where tab.translation?.phase != .done { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(tab.translator?.google == true)
        let greeting = try await web.evaluateJavaScript("document.querySelector('#g').textContent")
        XCTAssertEqual((greeting as? String)?.lowercased(), "hello world")
        _ = try await web.evaluateJavaScript("document.querySelector('#g').insertAdjacentHTML('afterend','<p id=new>Merci beaucoup</p>'); true")
        var added = ""
        for _ in 0..<150 {
            added = try await web.evaluateJavaScript("document.querySelector('#new').textContent") as? String ?? ""
            if added.lowercased().contains("thank") { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(added.lowercased().contains("thank"))
        tab.toggleTranslation()
        try await Task.sleep(for: .milliseconds(300))
        let restored = try await web.evaluateJavaScript("document.querySelector('#g').textContent")
        XCTAssertEqual(restored as? String, "Bonjour le monde")
    }
}
