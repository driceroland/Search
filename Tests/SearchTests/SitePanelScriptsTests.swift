import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class SitePanelScriptsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testPanelMatchesTheFinalPageAndDropsScriptsOnTheNextLoad() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let panels = SidePanelPages.shared
        let scripts = UserScripts.shared
        let wasOn = scripts.on
        let file = scripts.directory.appendingPathComponent("panel-\(UUID()).js")
        defer {
            panels.drop(in: browser)
            try? FileManager.default.removeItem(at: file)
            scripts.on = wasOn
            if wasOn {
                scripts.reload()
            }
        }
        try FileManager.default.createDirectory(at: scripts.directory, withIntermediateDirectories: true)
        try """
        // ==UserScript==
        // @match http://127.0.0.1/read/*
        // @exclude http://127.0.0.1/read/skip
        // @run-at document-start
        // ==/UserScript==
        document.documentElement.dataset.panel = 'yes';
        """.write(to: file, atomically: true, encoding: .utf8)
        scripts.on = true
        await scripts.reload().value

        let page = LocalPageServer.Page(type: "text/html", body: """
        <html><head><script>window.seen = document.documentElement.dataset.panel || 'no'</script></head></html>
        """)
        let server = try LocalPageServer([
            "/start": .init(status: "302 Found", type: "text/html", body: "", headers: ["Location": "/read/one"]),
            "/read/one": page,
            "/read/skip": page,
            "/read/two": page,
        ])
        defer { server.stop() }
        panels.loadSite(server.url("/start"), space: browser.spaceID, in: browser)
        let web = try XCTUnwrap(panels.web(in: browser))

        func check(_ path: String, _ expected: String) async throws {
            for _ in 0..<200 {
                if web.url == server.url(path), !web.isLoading {
                    let result = try await web.evaluateJavaScript("window.seen")
                    XCTAssertEqual(result as? String, expected, path)
                    return
                }
                try await Task.sleep(for: .milliseconds(25))
            }
            XCTFail("Panel did not finish loading \(path)")
        }
        try await check("/read/one", "yes")
        let controller = web.configuration.userContentController
        let other = WKUserScript(source: "void 0", injectionTime: .atDocumentStart, forMainFrameOnly: true)
        controller.addUserScript(other)
        web.load(URLRequest(url: server.url("/read/skip")))
        try await check("/read/skip", "no")
        web.load(URLRequest(url: server.url("/read/two")))
        try await check("/read/two", "yes")
        scripts.on = false
        web.load(URLRequest(url: server.url("/read/one")))
        try await check("/read/one", "no")
        XCTAssertTrue(controller.userScripts.contains { $0 === other })
    }
}
