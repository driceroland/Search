import AppKit
import WebKit
import XCTest
@testable import Search

/// Closing the last window stops the sound its tabs play, as Safari and
/// Chrome do (#1825): a video floated out of the window plays on, and
/// nothing is paused while a window is still open.
@MainActor
final class ShutHushTests: XCTestCase {
    private var browser: Browser!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        browser = Browser(record: WindowRecord())
    }

    override func tearDown() {
        browser.shut = false
        browser.closeAll()
        browser = nil
    }

    func testTheLastWindowClosedStopsItsSound() {
        let playing = page("https://example.com/video")
        let quiet = page("https://example.com/text")
        playing.noisy = true
        XCTAssertTrue(browser.hushShut().isEmpty, "nothing while the window is open")
        browser.shut = true
        XCTAssertEqual(browser.hushShut().map(\.id), [playing.id])
        XCTAssertFalse(browser.hushesOnShut(quiet))
    }

    func testAVideoFloatedOutPlaysOn() {
        let floated = page("https://example.com/video")
        floated.noisy = true
        floated.floating = true
        browser.shut = true
        XCTAssertTrue(browser.hushShut().isEmpty)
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
