import AppKit
import WebKit
import XCTest
@testable import Search

/// Tabs › Put Tab to Sleep, and a key of your own for it (#1729, #1790): the
/// tab in front is left for the one looked at before, then let go; one
/// something keeps awake stays in front, and nothing moves.
@MainActor
final class SleepFrontTests: XCTestCase {
    private var browser: Browser!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        browser = Browser(record: WindowRecord())
        browser.prefs.keepsSitesAwake = false
        browser.prefs.awakeSites = []
    }

    override func tearDown() {
        browser.closeAll()
        browser.prefs.keepsSitesAwake = false
        browser.prefs.awakeSites = []
        browser = nil
    }

    func testTheCommandHasNoKeyUntilYouGiveOne() throws {
        let command = try XCTUnwrap(Command.named("tabs.sleep"))
        XCTAssertEqual(command.title, "Put Tab to Sleep")
        XCTAssertNil(command.defaultKey)
    }

    func testTheTabInFrontIsLeftThenPutToSleep() async throws {
        let before = page("https://example.com/before")
        let front = page("https://example.com/front")
        browser.select(before)
        browser.select(front)
        try await loaded(front)
        press()
        for _ in 0..<50 where !front.asleep {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(front.asleep, "let go once it was off screen")
        XCTAssertTrue(browser.active === before, "back on the tab looked at before")
        XCTAssertTrue(browser.tabs.contains { $0 === front }, "the row stays")
    }

    func testATabKeptAwakeStaysInFront() async throws {
        browser.prefs.keepsSitesAwake = true
        let before = page("https://example.com/before")
        let front = page("https://other.example/front")
        browser.select(before)
        browser.select(front)
        try await loaded(front)
        browser.keepAwake(true, for: front)
        XCTAssertEqual(browser.awake(because: front, onScreen: false), "kept awake for this site")
        press()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(front.asleep)
        XCTAssertTrue(browser.active === front, "nothing moves for a tab that stays awake")
    }

    /// A page that has finished loading: one still loading stays awake.
    private func loaded(_ tab: Tab) async throws {
        tab.web.loadHTMLString("<p>Front</p>", baseURL: tab.address)
        for _ in 0..<50 where tab.loading || tab.web.isLoading {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(browser.awake(because: tab, onScreen: false), "nothing but the screen keeps it awake")
    }

    private func press() {
        guard let command = Command.named("tabs.sleep") else {
            return XCTFail("no tabs.sleep command")
        }
        command.run(browser)
    }

    private func page(_ url: String) -> Tab {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        tab.setAddressOptimistically(URL(string: url)!)
        _ = tab.web
        browser.prepare(tab)
        browser.insert(tab, at: browser.tabs.count)
        return tab
    }
}
