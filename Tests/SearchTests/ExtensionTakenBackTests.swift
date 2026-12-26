import AppKit
import WebKit
import XCTest
@testable import Search

/// A script an extension registered and took back isn't in the pages made
/// after (ExtensionTakenBack), with WebKit's own controller and
/// chrome.scripting, and no website: what a page holds is read before it
/// loads anything.
@available(macOS 15.4, *)
@MainActor
final class ExtensionTakenBackTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var folder: URL!
    private var controller: WKWebExtensionController!
    private var context: WKWebExtensionContext!
    private var page: WKWebView!
    private let pages = WKUserContentController()
    private let takenBack = ExtensionTakenBack()

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("taken-back-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = ["manifest_version": 3, "name": "Taken back", "version": "1",
                                       "permissions": ["scripting"], "host_permissions": ["*://*/*"],
                                       "content_scripts": [["matches": ["*://*/*"], "js": ["own.js"]]]]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        for (name, text) in ["own.js": "'own'", "a.js": "'a'", "b.js": "'b'", "c.css": "html{color:red}", "page.html": "<!doctype html><p>"] {
            try Data(text.utf8).write(to: folder.appendingPathComponent(name))
        }
        let found = try await WKWebExtension(resourceBaseURL: folder)
        XCTAssertTrue(ExtensionTakenBack.registers(found))
        controller = WKWebExtensionController(configuration: .nonPersistent())
        context = WKWebExtensionContext(for: found)
        context.setPermissionStatus(.grantedExplicitly, for: .scripting)
        context.setPermissionStatus(.grantedExplicitly, for: try WKWebExtension.MatchPattern(string: "*://*/*"))
        // Every page here is on a store kept in memory, which WebKit counts as private.
        context.hasAccessToPrivateData = true
        takenBack.keep(pages, for: controller, store: .nonPersistent())
        try controller.load(context)
        page = WKWebView(frame: .zero, configuration: try XCTUnwrap(context.webViewConfiguration))
        page.load(URLRequest(url: context.baseURL.appendingPathComponent("page.html")))
        for _ in 0..<200 where await (try? page.evaluateJavaScript("typeof chrome.scripting.registerContentScripts") as? String) != "function" {
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    override func tearDown() async throws {
        try? controller.unload(context)
        page = nil
        takenBack.drop()
        try? FileManager.default.removeItem(at: folder)
    }

    private func run(_ js: String) async throws {
        _ = try await page.callAsyncJavaScript("const s = chrome.scripting; \(js); return 1", contentWorld: .page)
    }

    /// What a new page holds: every file by its text, styles counted.
    private func fresh(clearing: Bool = true, with own: WKUserScript? = nil) -> (scripts: [String], sheets: Int) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.webExtensionController = controller
        if let own { configuration.userContentController.addUserScript(own) }
        let had = HeldScripts(configuration.userContentController)
        let web = WKWebView(frame: .zero, configuration: configuration)
        if clearing { takenBack.clear(web.configuration.userContentController, had: had) }
        let held = HeldScripts(web.configuration.userContentController)
        return (held.scripts.map(\.source).sorted(), held.sheets.count)
    }

    private let register = "await s.registerContentScripts([{ id: 'a', js: ['a.js'], css: ['c.css'], matches: ['*://*/*'] }])"

    func testAScriptTakenBackIsInNoNewPage() async throws {
        XCTAssertEqual(fresh().scripts, ["'own'"])
        try await run(register)
        XCTAssertEqual(fresh().scripts, ["'a'", "'own'"])
        XCTAssertEqual(fresh().sheets, 1)
        try await run("await s.unregisterContentScripts(); for (let i = 0; i < 4; i++) { \(register); await s.unregisterContentScripts(); }")
        // What WebKit fills a page with, said for whoever reads the log: the
        // day it is one script and no style, this file can go.
        let left = fresh(clearing: false)
        print("WebKit alone after five cycles: \(left.scripts.count) scripts, \(left.sheets) styles")
        XCTAssertEqual(fresh().scripts, ["'own'"])
        XCTAssertEqual(fresh().sheets, 0)
        // Registered once more: there, once.
        try await run(register)
        XCTAssertEqual(fresh().scripts, ["'a'", "'own'"])
        XCTAssertEqual(fresh().sheets, 1)
    }

    func testAnUpdateLeavesOnlyTheLastVersion() async throws {
        try await run(register)
        try await run("for (const f of ['b.js', 'a.js', 'b.js']) await s.updateContentScripts([{ id: 'a', js: [f] }])")
        XCTAssertEqual(fresh().scripts, ["'b'", "'own'"])
        XCTAssertEqual(fresh().sheets, 1)
    }

    func testSearchsOwnScriptsStayAndOneOfTwoCanGo() async throws {
        try await run("await s.registerContentScripts([{ id: 'a', js: ['a.js'], matches: ['*://*/*'] }, { id: 'b', js: ['b.js'], matches: ['*://*/*'] }]); await s.unregisterContentScripts({ ids: ['a'] })")
        let own = WKUserScript(source: "'search'", injectionTime: .atDocumentStart, forMainFrameOnly: true)
        XCTAssertEqual(fresh(with: own).scripts, ["'b'", "'own'", "'search'"])
    }

    /// The view asked is never loaded: no process of its own.
    func testTheKeptViewHasNoProcess() async throws {
        try await run(register)
        XCTAssertEqual(takenBack.process, 0)
    }
}
