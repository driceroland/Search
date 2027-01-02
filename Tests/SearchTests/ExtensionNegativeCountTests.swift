import WebKit
import XCTest
@testable import Search

/// An extension asking for a negative number of bookmarks or closed tabs gets
/// none. prefix() and suffix() stop the app on a negative length, and these
/// calls are answered in Search itself, so it took every window with it.
@available(macOS 15.4, *)
@MainActor
final class ExtensionNegativeCountTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testRecentBookmarks() async throws {
        try await withExtension { browser, context in
            for name in ["one", "two", "three"] {
                let url = try XCTUnwrap(URL(string: "https://\(name).negative-count.example/"))
                let added = try XCTUnwrap(browser.bookmarks.add(url, title: name))
                addTeardownBlock { @MainActor in browser.bookmarks.remove(added.id) }
            }
            let none = try await ask("bookmarks.getRecent", [-1], context)
            XCTAssertEqual(none.count, 0)
            let two = try await ask("bookmarks.getRecent", [2], context)
            XCTAssertEqual(two.map { $0["title"] as? String }, ["three", "two"], "a real count still works, newest first")
        }
    }

    func testRecentlyClosedTabs() async throws {
        try await withExtension { browser, context in
            for name in ["one", "two", "three"] {
                let url = try XCTUnwrap(URL(string: "https://\(name).negative-count.example/"))
                browser.newTab()
                let tab = try XCTUnwrap(browser.tabs.last)
                tab.restore(url: url, title: name)
                browser.close(tab)
            }
            XCTAssertEqual(browser.ghosts.count, 3)
            let none = try await ask("sessions.getRecentlyClosed", [["maxResults": -1]], context)
            XCTAssertEqual(none.count, 0)
            let two = try await ask("sessions.getRecentlyClosed", [["maxResults": 2]], context)
            XCTAssertEqual(two.map { ($0["tab"] as? [String: Any])?["url"] as? String },
                           ["https://three.negative-count.example/", "https://two.negative-count.example/"],
                           "a real count still works, last closed first")
        }
    }

    /// The list an extension's call is answered with, by way of the same
    /// entry its message comes in through.
    private func ask(_ api: String, _ args: [Any], _ context: WKWebExtensionContext) async throws -> [[String: Any]] {
        let reply = try await ExtensionShims.answer(["api": api, "args": args], from: context, owner: Extensions.shared)
        let body = try XCTUnwrap(reply as? [String: Any])
        return try XCTUnwrap(body["value"] as? [[String: Any]], "\(body)")
    }

    private func withExtension(_ body: (Browser, WKWebExtensionContext) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("negative-count-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let manifest: [String: Any] = ["manifest_version": 3, "name": "Counts", "version": "1",
                                       "permissions": ["bookmarks", "sessions"]]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        // The window in front is the one an extension's call is answered for.
        let front = Front.shared.browser
        Front.shared.set(browser)
        defer {
            Front.shared.set(front)
            browser.closeAll()
            browser.clearHistory()
        }
        try await body(browser, context)
    }
}
