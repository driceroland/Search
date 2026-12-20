import AppKit
import WebKit
import XCTest
@testable import Search

/// Reload on a page whose process has stopped answering ends that process
/// and loads the page in a new one, as Safari's does; one that answers is
/// reloaded as before, in its own process (#2419: YouTube stuck until
/// Search was quit, reloading did nothing).
@MainActor
final class HungPageReloadTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        Web.responsiveInTest = nil
    }

    func testReloadOnAHungPageStartsANewProcess() async throws {
        try await withPage { tab in
            let first = try XCTUnwrap(self.process(tab))
            // Stuck for good, as a page in an endless loop is.
            tab.web.evaluateJavaScript("setTimeout(function () { for (;;) {} }, 0); true;", completionHandler: nil)
            try await Task.sleep(nanoseconds: 300_000_000)
            var asked = 0
            Web.responsiveInTest = { _ in
                asked += 1
                return false
            }
            tab.reload()
            XCTAssertEqual(asked, 1, "the reload asked whether the page answers")
            Web.responsiveInTest = nil
            // Asked nothing until the process is a new one: the stuck one
            // never answers.
            for _ in 0..<150 where self.process(tab) == nil || self.process(tab) == first {
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            XCTAssertNotEqual(self.process(tab), first, "the stuck process was ended")
            guard self.process(tab) != first else {
                return
            }
            try await self.waitFor { try await self.inPage(tab, "document.title") as? String == "loaded" }
            let now = self.process(tab)
            XCTAssertNotNil(now)
            XCTAssertNotEqual(now, first, "the page came back in a new process")
            let title = try await self.inPage(tab, "document.title") as? String
            XCTAssertEqual(title, "loaded")
        }
    }

    func testReloadOnAnAnsweringPageKeepsItsProcess() async throws {
        try await withPage { tab in
            let first = try XCTUnwrap(self.process(tab))
            _ = try await self.inPage(tab, "document.title = 'changed'; true;")
            Web.responsiveInTest = { _ in true }
            tab.reload()
            try await self.waitFor { try await self.inPage(tab, "document.title") as? String == "loaded" }
            XCTAssertEqual(self.process(tab), first, "a page that answers keeps its process")
        }
    }

    func testOnlyAPageThatStoppedAnsweringIsEnded() {
        let web = WKWebView()
        XCTAssertFalse(Web.endIfHung(web, responsive: { _ in false }), "a view with no process has nothing to end")
    }

    private func withPage(_ body: (Tab) async throws -> Void) async throws {
        let browser = Browser(record: WindowRecord())
        let owner = NSWindow(
            contentRect: NSRect(x: -30000, y: -30000, width: 400, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        owner.isReleasedWhenClosed = false
        browser.window = owner
        defer { owner.close() }
        let tab = browser.benchOpen(try XCTUnwrap(URL(string: "about:blank")))
        defer { tab.close() }
        browser.activeID = tab.id
        owner.contentView = tab.web
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            Shield.shared.whenReady { ready.resume() }
        }
        let server = try LocalPageServer(["/": .init(
            type: "text/html; charset=utf-8",
            body: "<title>loaded</title><p>hi</p>"
        )])
        defer { server.stop() }
        tab.go(to: server.url("/"))
        try await waitFor { try await self.inPage(tab, "document.title") as? String == "loaded" }
        try await body(tab)
    }

    private func process(_ tab: Tab) -> Int? {
        let id = tab.web.value(forKey: "_webProcessIdentifier") as? Int ?? 0
        return id > 0 ? id : nil
    }

    private func inPage(_ tab: Tab, _ script: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Any?, Error>) in
            tab.web.evaluateJavaScript(script) { result, error in
                if let error {
                    done.resume(throwing: error)
                } else {
                    done.resume(returning: result)
                }
            }
        }
    }

    private func waitFor(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<150 {
            if (try? await condition()) == true {
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }
}
