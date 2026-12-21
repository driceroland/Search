import AppKit
import XCTest
@testable import Search

/// Your own sites in View › Side Panel (#2681): kept from the menu with the
/// page you're on, under the offered ones; once per site, only the web,
/// never a private tab's; kept across launches; none until you keep one.
@MainActor
final class PanelOwnSitesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private let deepSeek = URL(string: "https://chat.deepseek.com/")!

    func testKeepingAddsOncePerSiteAndOnlyTheWeb() {
        var own = PanelSites.keeping(deepSeek, title: "DeepSeek", in: [])
        XCTAssertEqual(own, [PanelSites.Own(name: "DeepSeek", url: deepSeek)])
        own = PanelSites.keeping(URL(string: "https://chat.deepseek.com/a/chat/s/1")!, title: "A chat", in: own)
        XCTAssertEqual(own.count, 1, "the same site isn't kept twice")
        own = PanelSites.keeping(URL(string: "https://www.claude.ai/chats")!, title: "Claude", in: own)
        XCTAssertEqual(own.count, 1, "nor an offered one, www. or not")
        own = PanelSites.keeping(URL(string: "file:///Users/someone/notes.html")!, title: "Notes", in: own)
        XCTAssertEqual(own.count, 1, "only the web")
    }

    func testTheNameIsTheTitleElseTheSiteAndShort() {
        XCTAssertEqual(PanelSites.name(for: deepSeek, title: "  "), "chat.deepseek.com")
        XCTAssertEqual(PanelSites.name(for: URL(string: "https://www.example.com/")!, title: ""), "example.com")
        let long = PanelSites.name(for: deepSeek, title: String(repeating: "a", count: 80))
        XCTAssertEqual(long.count, 40)
        XCTAssertTrue(long.hasSuffix("…"))
    }

    func testKeptAcrossLaunchesAndNoneByDefault() {
        let prefs = Preferences()
        let saved = prefs.panelOwnSites
        defer { prefs.panelOwnSites = saved }
        prefs.panelOwnSites = []
        XCTAssertEqual(Preferences().panelOwnSites, [], "none until you keep one")
        prefs.panelOwnSites = [PanelSites.Own(name: "DeepSeek", url: deepSeek)]
        XCTAssertEqual(Preferences().panelOwnSites, [PanelSites.Own(name: "DeepSeek", url: deepSeek)])
    }

    func testKeepThisPageTakesTheTabInFrontButNeverAPrivateOne() throws {
        let browser = Browser(record: WindowRecord())
        let saved = browser.prefs.panelOwnSites
        defer {
            browser.prefs.panelOwnSites = saved
            browser.closeAll()
        }
        browser.prefs.panelOwnSites = []
        let tab = try XCTUnwrap(browser.active)
        tab.restore(url: deepSeek, title: "DeepSeek")
        XCTAssertTrue(browser.canKeepInPanel)
        browser.keepInPanel()
        XCTAssertEqual(browser.prefs.panelOwnSites.map(\.url), [deepSeek])
        XCTAssertFalse(browser.canKeepInPanel, "kept already")

        browser.removeFromPanel(browser.prefs.panelOwnSites[0])
        XCTAssertEqual(browser.prefs.panelOwnSites, [])

        let shy = browser.newShyTab()
        shy.restore(url: URL(string: "https://secret.example/")!, title: "Secret")
        XCTAssertTrue(browser.active === shy)
        XCTAssertFalse(browser.canKeepInPanel, "a private tab's page is never kept")
    }

    func testANameReadsAsOneLineAndTheAddressKeepsNoPassword() throws {
        let url = try XCTUnwrap(URL(string: "https://me:secret@example.org/inbox"))
        XCTAssertEqual(PanelSites.name(for: url, title: "Mail\n\u{202E}moc.elgoog\u{202C}  Inbox"), "Mail moc.elgoog Inbox")
        let kept = PanelSites.keeping(url, title: "Inbox", in: [])
        XCTAssertEqual(kept.first?.url.absoluteString, "https://example.org/inbox")
    }
}
