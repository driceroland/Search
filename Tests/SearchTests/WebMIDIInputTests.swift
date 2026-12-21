import XCTest
import WebKit
@testable import Search

@MainActor final class WebMIDIInputTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testPage() async throws {
        _ = NSApplication.shared
        let tab = Tab(bench: true)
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
        let state = try await web.evaluateJavaScript("[typeof navigator.requestMIDIAccess, typeof window.webkit?.messageHandlers?.searchMIDI]")
        XCTAssertEqual(state as? [String], ["function", "undefined"])
        let denial = try await web.callAsyncJavaScript("try { await navigator.requestMIDIAccess(); return 'allowed' } catch(e) { return e.name }", contentWorld: .page)
        XCTAssertEqual(denial as? String, "NotAllowedError") // no visible window
    }
}
