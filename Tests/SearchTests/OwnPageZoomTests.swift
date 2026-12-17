import AppKit
import XCTest
@testable import Search

@MainActor
final class OwnPageZoomTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testSpreadSettingsZoom() {
        let browser = make()
        defer { browser.closeAll() }
        browser.prefs.spreadPages = true
        browser.spacesSpread = true
        browser.spreadShows = .settings
        browser.zoom(by: 1.1)
        XCTAssertEqual(browser.spreadZoom, 1.1, accuracy: 0.01)
        browser.resetZoom()
        XCTAssertEqual(browser.spreadZoom, Tab.defaultZoom, accuracy: 0.01)
    }

    func testZoomOnSettingsDoesNotBuildWebView() {
        let browser = make()
        defer { browser.closeAll() }
        let tab = browser.show(InternalPage(.settings, SettingsPanel.Page.general.rawValue))
        XCTAssertNil(tab.built)

        tab.magnify(by: 1.1)
        XCTAssertEqual(tab.zoom, 1.1, accuracy: 0.01)
        XCTAssertNil(tab.built)

        tab.magnify(by: 1 / 1.1)
        XCTAssertEqual(tab.zoom, 1, accuracy: 0.01)

        tab.magnify(by: 1.1)
        tab.resetZoom()
        XCTAssertEqual(tab.zoom, Tab.defaultZoom, accuracy: 0.01)
        XCTAssertNil(tab.built)
    }

    private func make() -> Browser {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        return Browser(record: WindowRecord())
    }
}