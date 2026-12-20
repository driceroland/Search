import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class ScrollRelayTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testReadingSettingControlsAnAlreadyLoadedPage() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let saved = prefs.showsReading
        let stored = Store.settings.object(forKey: "tabs.reading")
        let browser = Browser(record: WindowRecord())
        let tab = Tab(bench: true)
        browser.prepare(tab)
        defer {
            tab.close()
            prefs.showsReading = saved
            Store.settings.set(stored, forKey: "tabs.reading")
        }

        prefs.showsReading = false
        tab.web.frame = CGRect(x: 0, y: 0, width: 600, height: 400)
        tab.web.loadHTMLString("<!doctype html><body style='height: 4000px'></body>", baseURL: nil)
        try await waitFor("initial page height") { (tab.screens ?? 0) > 1 }

        let height = try XCTUnwrap(tab.screens)
        _ = try await tab.web.callAsyncJavaScript(
            "document.body.style.height = '8000px';",
            arguments: [:],
            in: nil,
            contentWorld: Web.world
        )
        try await waitFor("the new page height while progress is off") { (tab.screens ?? 0) > height }

        try await scroll(tab, to: 500)
        XCTAssertEqual(tab.reading, 0)

        prefs.showsReading = true
        try await waitFor("position after enabling") { tab.reading > 0 }

        prefs.showsReading = false
        let stopped = tab.reading
        try await scroll(tab, to: 1000)
        XCTAssertEqual(tab.reading, stopped)

        prefs.showsReading = true
        try await waitFor("new position after re-enabling") { tab.reading > stopped }
    }

    private func scroll(_ tab: Tab, to y: Int) async throws {
        _ = try await tab.web.callAsyncJavaScript(
            "window.scrollTo(0, y); window.dispatchEvent(new Event('scroll'));",
            arguments: ["y": y],
            in: nil,
            contentWorld: Web.world
        )
        try await Task.sleep(for: .milliseconds(250))
    }

    private func waitFor(_ report: String, _ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() {
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("The page did not report \(report)")
    }
}
