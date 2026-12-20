import AppKit
import WebKit
import XCTest
@testable import Search

/// A tab on screen whose page process keeps dying. It used to be loaded
/// again every time, for ever — the page "refreshing itself" until Search
/// was quit. Now: twice, then it says so, and Try again brings it back.
@MainActor
final class CrashLoopTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testAPageThatKeepsDyingStopsReloadingAndTryAgainBringsItBack() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let server = try LocalPageServer([
            "/": .init(type: "text/html; charset=utf-8", body: "<!doctype html><title>Alive</title><p>alive</p>"),
        ])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = try XCTUnwrap(browser.active)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = tab.web
        tab.go(to: server.url("/"))
        try await until("the page loads") { await self.alive(tab.web) }

        for round in 1...2 {
            kill(tab.web)
            try await until("death \(round) is met with a reload") { await self.alive(tab.web) }
            XCTAssertNil(tab.failure)
        }

        kill(tab.web)
        try await until("the third death in a minute is left to say so") { tab.failure != nil }
        XCTAssertEqual(tab.failure, "This page kept crashing.")
        // Past loadAndVerify's own second look: nothing loads it behind the message.
        try await Task.sleep(nanoseconds: 2_000_000_000)
        let revived = await alive(tab.web)
        XCTAssertFalse(revived, "the page is not asked for again behind the message")
        XCTAssertNotNil(tab.failure)

        tab.reload()
        XCTAssertNil(tab.failure)
        try await until("Try again brings the page back") { await self.alive(tab.web) }
    }

    /// The half of a Split View pair that isn't focused is still on screen.
    /// Its page dying used to leave it white, marked for a reload "when
    /// shown", while you looked right at it.
    func testThePairsOtherHalfComesStraightBack() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let server = try LocalPageServer([
            "/": .init(type: "text/html; charset=utf-8", body: "<!doctype html><title>Alive</title><p>alive</p>"),
        ])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let splitView = browser.prefs.splitView
        browser.prefs.splitView = true
        defer { browser.prefs.splitView = splitView }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let stage = NSView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = stage
        // Two new tabs, each loaded before the next is asked for, since ⌘T
        // reuses a blank one. The tab the window opened on may be the last
        // test's, brought back with a wake still due for its old address.
        var halves: [Search.Tab] = []
        for x in [0, 400] {
            browser.newTab()
            let tab = try XCTUnwrap(browser.active)
            tab.web.frame = NSRect(x: x, y: 0, width: 400, height: 600)
            stage.addSubview(tab.web)
            tab.go(to: server.url("/"))
            try await until("the page at x \(x) loads") { await self.alive(tab.web) }
            halves.append(tab)
        }
        let (left, right) = (halves[0], halves[1])
        XCTAssertNotEqual(left.id, right.id)
        browser.pair(right, with: left, onLeft: false)
        browser.select(left)
        XCTAssertEqual(browser.activeID, left.id)
        XCTAssertEqual(browser.visibleTabIDs, [left.id, right.id])

        kill(right.web)
        try await until("the unfocused half is loaded again") { await self.alive(right.web) }
        XCTAssertFalse(right.stale)
        XCTAssertNil(right.failure)
    }

    /// A small window's page isn't one of the window's tabs. Its page dying
    /// went unnoticed, and the window stayed white for good.
    func testASmallWindowsPageComesBackAndThenSaysSo() async throws {
        let (server, browser) = try start()
        defer {
            server.stop()
            browser.closeAll()
        }
        LittleWindow.show(server.url("/"), for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.all.last)
        defer { little.close() }
        try await keepsDyingThenSaysSo(little.tab)
    }

    /// A peek's page, the same: back by itself, then Try again.
    func testAPeeksPageComesBackAndThenSaysSo() async throws {
        let (server, browser) = try start()
        defer {
            server.stop()
            browser.closeAll()
        }
        let source = browser.benchOpen(server.url("/"))
        browser.peek(server.url("/"), from: source)
        let peek = try XCTUnwrap(browser.peekTab)
        defer { browser.closePeek() }
        try await keepsDyingThenSaysSo(peek)
    }

    /// A small window whose browser window closed is kept by another one:
    /// its page's crashes are that one's to hear, or nobody heard them.
    func testASmallWindowMovedToAnotherWindowStillComesBack() async throws {
        let (server, leaving) = try start()
        let heir = Browser(record: WindowRecord())
        defer {
            server.stop()
            leaving.closeAll()
            heir.closeAll()
        }
        LittleWindow.show(server.url("/"), for: leaving, front: false)
        let little = try XCTUnwrap(LittleWindow.all.last)
        defer { little.close() }
        LittleWindow.rehome(from: leaving, to: heir)
        XCTAssertTrue(little.tab.web.navigationDelegate === heir)
        try await keepsDyingThenSaysSo(little.tab)
    }

    /// A peek kept with its tab, hidden behind another: out of sight it isn't
    /// loaded again (nor heard); it is the moment it's in front again.
    func testAHiddenPeekLoadsAgainWhenShown() async throws {
        let (server, browser) = try start()
        defer {
            server.stop()
            browser.closeAll()
        }
        let peekStays = browser.prefs.peekStays
        browser.prefs.peekStays = true
        defer { browser.prefs.peekStays = peekStays }
        let source = browser.benchOpen(server.url("/"))
        browser.peek(server.url("/"), from: source)
        let peek = try XCTUnwrap(browser.peekTab)
        defer { browser.closePeek() }
        let window = hold(peek.web)
        defer { window.close() }
        try await until("the peek loads") { await self.alive(peek.web) }

        browser.newTab()
        XCTAssertFalse(browser.peekInFront)
        kill(peek.web)
        try await until("the hidden peek is marked to load again") { peek.stale }
        let revived = await alive(peek.web)
        XCTAssertFalse(revived, "not loaded again out of sight")

        browser.select(source)
        XCTAssertTrue(browser.peekInFront)
        try await until("in front again, the peek loads") { await self.alive(peek.web) }
        XCTAssertNil(peek.failure)
    }

    /// A question a background page asked, held for when you go to it, goes
    /// with the page: shown later, it would come up over the page reloaded.
    func testAHeldQuestionGoesWithItsPage() async throws {
        let (server, browser) = try start()
        defer {
            server.stop()
            browser.closeAll()
        }
        browser.newTab()
        let behind = try XCTUnwrap(browser.active)
        let window = hold(behind.web)
        defer { window.close() }
        behind.go(to: server.url("/"))
        try await until("the page loads") { await self.alive(behind.web) }
        browser.newTab()
        XCTAssertNotEqual(browser.activeID, behind.id)

        behind.web.evaluateJavaScript("setTimeout(() => confirm('still there?'), 0); true") { _, _ in }
        try await until("the question is held") { browser.heldDialogs[behind.id]?.isEmpty == false }
        kill(behind.web)
        try await until("the dead page's question is dropped") { browser.heldDialogs[behind.id] == nil }
    }

    /// A tab in a space you've left: its page dying is noted, and it loads
    /// again when you come back, as a tab behind another in this space does.
    func testATabInAnotherSpaceLoadsAgainWhenShown() async throws {
        let (server, browser) = try start()
        defer {
            server.stop()
            browser.closeAll()
        }
        let usesSpaces = browser.prefs.usesSpaces
        browser.prefs.usesSpaces = true
        defer { browser.prefs.usesSpaces = usesSpaces }
        let home = browser.spaceID
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        let window = hold(tab.web)
        defer { window.close() }
        tab.go(to: server.url("/"))
        try await until("the page loads") { await self.alive(tab.web) }

        browser.addSpace(named: "Elsewhere \(UUID().uuidString.prefix(4))")
        let elsewhere = browser.spaceID
        // Never the home space deleted, should making one not go there.
        guard elsewhere != home else {
            return XCTFail("addSpace didn't go to the new space")
        }
        defer {
            browser.switchSpace(to: home)
            browser.deleteSpace(elsewhere)
        }
        XCTAssertTrue(browser.parkedTabs.contains { $0 === tab })

        kill(tab.web)
        try await until("the parked tab is marked to load again") { tab.stale }
        XCTAssertNil(tab.failure)

        browser.switchSpace(to: home)
        browser.select(tab)
        try await until("back in its space, the page loads again") { await self.alive(tab.web) }
    }

    /// What the fix leans on: WebKit hands the reason to the private
    /// callback, and doesn't call the public one as well.
    func testWebKitSaysWhyThroughThePrivateCallback() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        XCTAssertTrue(
            Browser(record: WindowRecord())
                .responds(to: NSSelectorFromString("_webView:webContentProcessDidTerminateWithReason:"))
        )

        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let witness = Witness()
        web.navigationDelegate = witness
        web.loadHTMLString("<title>Alive</title>", baseURL: nil)
        try await until("the page loads") { await self.alive(web) }
        kill(web)
        try await until("WebKit says the process went") { !witness.heard.isEmpty }
        XCTAssertEqual(witness.heard, ["reason \(PageEnd.crash.rawValue)"])
    }

    // MARK: - plumbing

    private func start() throws -> (LocalPageServer, Browser) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let server = try LocalPageServer([
            "/": .init(type: "text/html; charset=utf-8", body: "<!doctype html><title>Alive</title><p>alive</p>"),
        ])
        return (server, Browser(record: WindowRecord()))
    }

    /// A window, never shown, for a page to draw in: WebKit holds back a
    /// page that isn't in one.
    private func hold(_ web: WKWebView) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = web
        return window
    }

    /// An on-screen page's whole story: twice back by itself, the third
    /// death in a minute left to say so, Try again bringing it back.
    private func keepsDyingThenSaysSo(_ tab: Search.Tab) async throws {
        // A small window's page is already in its own window; leave it there.
        let window = tab.web.window == nil ? hold(tab.web) : nil
        defer { window?.close() }
        try await until("the page loads") { await self.alive(tab.web) }
        for round in 1...2 {
            kill(tab.web)
            try await until("death \(round) is met with a reload") { await self.alive(tab.web) }
            XCTAssertNil(tab.failure)
        }
        kill(tab.web)
        try await until("the third death in a minute is left to say so") { tab.failure != nil }
        XCTAssertEqual(tab.failure, "This page kept crashing.")
        tab.reload()
        XCTAssertNil(tab.failure)
        try await until("Try again brings the page back") { await self.alive(tab.web) }
    }

    private final class Witness: NSObject, WKNavigationDelegate {
        var heard: [String] = []
        @objc(_webView:webContentProcessDidTerminateWithReason:)
        func webView(_ webView: WKWebView, webContentProcessDidTerminateWithReason reason: Int) {
            heard.append("reason \(reason)")
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            heard.append("public")
        }
    }

    /// The page's process killed outright, as a crash or the system's
    /// memory killer ends it. (`_killWebContentProcess` won't do: WebKit
    /// ends the process quietly then, and tells its delegate nothing.)
    private func kill(_ web: WKWebView) {
        guard let pid = web.value(forKey: "_webProcessIdentifier") as? Int32, pid > 0 else {
            return XCTFail("no process behind the page")
        }
        XCTAssertEqual(Darwin.kill(pid, SIGKILL), 0)
    }

    /// A live page answers. A dead one's answer is an error — or, with no
    /// process behind the page at all, no answer, so a second is the limit.
    private func alive(_ web: WKWebView) async -> Bool {
        await withCheckedContinuation { continuation in
            var answered = false
            let answer = { (live: Bool) in
                guard !answered else {
                    return
                }
                answered = true
                continuation.resume(returning: live)
            }
            web.evaluateJavaScript("document.title") { value, error in
                answer(error == nil && (value as? String) == "Alive")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { answer(false) }
        }
    }

    private func until(_ what: String, timeout: TimeInterval = 15, _ check: () async -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if await check() {
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("timed out waiting: \(what)")
        throw CancellationError()
    }
}
