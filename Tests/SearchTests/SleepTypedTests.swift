import AppKit
import WebKit
import XCTest
@testable import Search

/// A tab holding something typed (idea 1654): Put to Sleep by hand asks
/// first rather than refusing, and sleeps it on yes; on its own a tab
/// holding something typed stays awake, unless it is a page that saves by
/// itself (Google Docs, Sheets, Slides) and the switch for those is on.
@MainActor
final class SleepTypedTests: XCTestCase {
    private var browser: Browser!
    private var answer: Bool?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        answer = Ask.testing
        browser = Browser(record: WindowRecord())
        browser.prefs.keepsSitesAwake = false
        browser.prefs.sleepsSelfSaving = false
    }

    override func tearDown() {
        browser.closeAll()
        browser.prefs.sleepsSelfSaving = false
        browser = nil
        Ask.testing = answer
    }

    func testOnlyGoogleDocsSheetsAndSlidesSaveByThemselves() {
        for yes in [
            "https://docs.google.com/document/d/abc/edit",
            "https://docs.google.com/spreadsheets/d/abc/edit#gid=0",
            "https://docs.google.com/presentation/d/abc/edit",
            "https://docs.google.com/a/example.com/document/d/abc/edit",
            "https://docs.google.com/document/u/1/d/abc/edit",
            "https://DOCS.google.com/document/d/abc",
        ] {
            XCTAssertTrue(Browser.savesByItself(URL(string: yes)), yes)
        }
        for no in [
            "https://docs.google.com/forms/d/abc/viewform",
            "https://docs.google.com/",
            "http://docs.google.com/document/d/abc",
            "https://drive.google.com/document/d/abc",
            "https://docs.google.com.example/document/d/abc",
            "https://example.com/document/d/abc",
        ] {
            XCTAssertFalse(Browser.savesByItself(URL(string: no)), no)
        }
        XCTAssertFalse(Browser.savesByItself(nil))
    }

    func testTheSwitchIsALineOfTheSleepRow() throws {
        let line = try XCTUnwrap(SettingsIndex.items.first { $0.id == "tabs.sleep.selfSaving" })
        XCTAssertEqual(line.within, "tabs.sleep")
    }

    /// On its own: something typed keeps the tab awake, the switch on or
    /// not, on any other site; with the switch on, a Google Doc sleeps.
    func testOnItsOwnOnlyAListedPageWithTheSwitchOnSleepsDespiteTyping() async throws {
        let other = try await typed("https://notes.example/edit")
        let doc = try await typed("https://docs.google.com/document/d/abc/edit")

        let off = await sleep(doc)
        XCTAssertEqual(off, "holding something typed", "off by default: typed text keeps it awake")
        XCTAssertNotNil(doc.built)

        browser.prefs.sleepsSelfSaving = true
        let elsewhere = await sleep(other)
        XCTAssertEqual(elsewhere, "holding something typed", "only the listed pages")
        XCTAssertNotNil(other.built)
        let on = await sleep(doc)
        XCTAssertEqual(on, "asleep")
        XCTAssertNil(doc.built)
    }

    /// The right-click Put to Sleep asks, and Cancel leaves it awake.
    func testPutToSleepByHandAsksAndCancelKeepsItAwake() async throws {
        let tab = try await typed("https://notes.example/edit")
        Ask.testing = false
        let no = await withCheckedContinuation { c in browser.sleepByHand(tab) { c.resume(returning: $0) } }
        XCTAssertEqual(no, "cancelled")
        XCTAssertNotNil(tab.built)
        XCTAssertFalse(tab.asleep)

        Ask.testing = true
        let yes = await withCheckedContinuation { c in browser.sleepByHand(tab) { c.resume(returning: $0) } }
        XCTAssertEqual(yes, "asleep", "asked rather than refused, and put to sleep on yes")
        XCTAssertNil(tab.built)
    }

    /// Tabs › Put Tab to Sleep on the tab in front: asks, stays in front on
    /// Cancel, and is left and put to sleep on yes.
    func testPutTabToSleepAsksForTheTabInFront() async throws {
        let before = page("https://example.com/before")
        let front = page("https://notes.example/front")
        browser.insert(before, at: browser.tabs.count)
        browser.insert(front, at: browser.tabs.count)
        browser.select(before)
        browser.select(front)
        try await load(front)
        try await type(in: front)

        Ask.testing = false
        Command.named("tabs.sleep")?.run(browser)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(front.asleep)
        XCTAssertTrue(browser.active === front, "Cancel: nothing moves")

        Ask.testing = true
        Command.named("tabs.sleep")?.run(browser)
        for _ in 0..<50 where !front.asleep {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(front.asleep, "put to sleep once answered yes")
        XCTAssertTrue(browser.active === before)
    }

    // MARK: -

    private func sleep(_ tab: Tab) async -> String {
        await withCheckedContinuation { c in browser.sleep(tab) { c.resume(returning: $0) } }
    }

    /// A tab off screen, loaded, with something typed in its box.
    private func typed(_ url: String) async throws -> Tab {
        let tab = page(url)
        try await load(tab)
        try await type(in: tab)
        return tab
    }

    private func page(_ url: String) -> Tab {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        tab.setAddressOptimistically(URL(string: url)!)
        _ = tab.web
        browser.prepare(tab)
        return tab
    }

    private func load(_ tab: Tab) async throws {
        tab.web.loadHTMLString("<title>Typed</title><textarea></textarea>", baseURL: tab.address)
        for _ in 0..<50 where tab.loading || tab.web.isLoading || tab.web.title != "Typed" {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(200))
    }

    private func type(in tab: Tab) async throws {
        _ = try await tab.web.evaluateJavaScript(
            "const box = document.querySelector('textarea'); box.focus(); document.execCommand('insertText', false, 'draft'); box.value",
            contentWorld: .page
        )
        for _ in 0..<20 {
            let held = await withCheckedContinuation { c in tab.unsaved { c.resume(returning: $0) } }
            if held {
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("the page never said it held something typed")
    }
}
