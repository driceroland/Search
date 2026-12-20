import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class TypedAddressHistoryTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOnlyTheTypedNavigationCanCreditItsSource() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = try XCTUnwrap(browser.active)
        let page = LocalPageServer.Page(type: "text/html", body: "<title>Done</title>")
        let target = try LocalPageServer(["/done": page])
        defer { target.stop() }
        let url = try XCTUnwrap(URL(
            string: target.url("/done").absoluteString
                .replacingOccurrences(of: "127.0.0.1", with: "localhost")
        ))
        let moved = LocalPageServer.Page(
            status: "302 Found",
            type: "text/html",
            body: "",
            headers: ["Location": url.absoluteString]
        )
        let server = try LocalPageServer(["/redirect": moved])
        defer { server.stop() }
        let root = try LocalPageServer(["/": moved])
        defer { root.stop() }
        let dead = try LocalPageServer([:])
        let failed = dead.url("/missing")
        dead.stop()
        let history = browser.history(of: tab)
        func recorded(_ address: URL) -> Bool {
            history.everything().contains { $0.url == address }
        }
        browser.submit(address: failed)
        try await wait { tab.failure != nil }
        tab.go(to: url)
        try await wait { recorded(url) }
        XCTAssertFalse(recorded(failed))
        browser.submit(address: server.url("/redirect"))
        try await wait { recorded(server.url("/redirect")) }
        XCTAssertEqual(tab.committed, url)
        // Typed as a bare host, which WebKit loads as ".../": still kept,
        // a visit more to the host it was typed by.
        let bare = root.url("")
        XCTAssertFalse(bare.absoluteString.hasSuffix("/"))
        func host() -> Int {
            history.visits(to: ["127.0.0.1"])["127.0.0.1"] ?? 0
        }
        let before = host()
        browser.submit(address: bare)
        try await wait { host() > before }
    }

    private func wait(until ready: () -> Bool) async throws {
        for _ in 0..<250 {
            if ready() {
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("The navigation did not settle")
    }
}
