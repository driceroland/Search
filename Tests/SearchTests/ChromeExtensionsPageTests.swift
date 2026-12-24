import AppKit
import WebKit
import XCTest
@testable import Search

/// chrome://extensions, which an extension opens to send you to its own
/// settings there, is Settings › Extensions here.
final class ChromeExtensionsPageTests: XCTestCase {
    func testChromesExtensionsPageIsSettingsExtensions() throws {
        let extensions = InternalPage(.settings, SettingsPanel.Page.extensions.rawValue)
        let addresses = ["chrome://extensions", "chrome://extensions/",
                         "CHROME://Extensions/?id=bhfeceecialgilpedkoflminjgcjljll"]
        for address in addresses {
            XCTAssertEqual(InternalPage(url: try XCTUnwrap(URL(string: address))), extensions, address)
        }
        XCTAssertEqual(extensions.url.absoluteString, "search://settings/extensions")
        // Only that page: Chrome's others have no place here yet.
        XCTAssertNil(InternalPage(url: try XCTUnwrap(URL(string: "chrome://settings"))))
        XCTAssertNil(InternalPage(url: try XCTUnwrap(URL(string: "chrome://flags"))))
    }

    /// A script, a coding agent and the side panel are kept from it as from
    /// search://settings.
    @MainActor
    func testItOpensNoDoorSearchsOwnAddressDoesnt() throws {
        for address in ["chrome://extensions", "search://settings/extensions"] {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertFalse(AgentRules.mayLoad(url), address)
            XCTAssertNil(AgentRules.address(address), address)
            XCTAssertFalse(PanelSites.allowed(url), address)
        }
    }

    /// Nor does a web page get there by itself: sent by its own script, the
    /// tab stays on the page and no Settings opens.
    @MainActor
    func testAWebPageCantSendItsTabThere() async throws {
        TestWorld.enter()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        for address in ["chrome://extensions", "search://settings/extensions"] {
            let browser = Browser(record: WindowRecord())
            defer { browser.closeAll() }
            let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
            tab.web.loadHTMLString("<title>page</title>", baseURL: URL(string: "https://page.example/"))
            for _ in 0..<100 where tab.web.title != "page" { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(tab.web.title, "page")
            _ = try? await tab.web.evaluateJavaScript("location.href = '\(address)'; window.open('\(address)'); 1")
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertNil(tab.page, address)
            XCTAssertNil(browser.pageTab(.settings), address)
            XCTAssertEqual(tab.web.url?.absoluteString, "https://page.example/", address)
        }
    }
}
