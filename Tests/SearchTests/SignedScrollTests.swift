import WebKit
import XCTest
@testable import Search

@MainActor
final class SignedScrollTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testSignedOffsetsWaitForThePanelToGrow() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        for (layout, axis, offset) in [("flex-direction:column-reverse", "scrollTop", -400),
                                       ("direction:rtl", "scrollLeft", -400),
                                       ("flex-direction:column", "scrollTop", 400)] {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let tab = Tab(configuration: config)
            let url = try XCTUnwrap(URL(string: "https://scroll.example/"))
            tab.setAddressOptimistically(url)
            browser.insert(tab, at: browser.tabs.count)
            let web = tab.web
            web.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
            web.loadHTMLString("""
                <!doctype html><title>Ready</title>
                <div id="panel" style="display:flex;width:740px;height:530px;overflow:auto;\(layout)">
                  <div id="content" style="flex:none;width:2400px;height:2400px"></div>
                </div>
                """, baseURL: url)
            let deadline = Date().addingTimeInterval(5)
            while (web.title != "Ready" || web.isLoading || tab.loading) && Date() < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            let position = "document.querySelector('#panel').\(axis)"
            let before = try await web.evaluateJavaScript("\(position) = \(offset); \(position)")
            XCTAssertEqual(before as? Int, offset, layout)
            let result = await withCheckedContinuation { c in browser.sleep(tab) { c.resume(returning: $0) } }
            XCTAssertEqual(result, "asleep")
            let restore = try XCTUnwrap(KeptPlace.script(for: tab), layout)
            let next = WKWebView(frame: web.frame, configuration: WKWebViewConfiguration())
            next.loadHTMLString("""
                <!doctype html><title>Waking</title>
                <div id="panel" style="display:flex;width:740px;height:530px;overflow:auto;\(layout)">
                  <div id="content" style="flex:none;width:800px;height:600px"></div>
                </div>
                """, baseURL: url)
            let loaded = Date().addingTimeInterval(5)
            while (next.title != "Waking" || next.isLoading) && Date() < loaded {
                try await Task.sleep(for: .milliseconds(20))
            }
            _ = try await next.evaluateJavaScript(restore)
            try await Task.sleep(for: .milliseconds(350))
            let early = try await next.evaluateJavaScript(position)
            XCTAssertEqual(early as? Int, 0, layout)
            _ = try await next.evaluateJavaScript("document.querySelector('#content').style.cssText = 'flex:none;width:2400px;height:2400px'")
            let end = Date().addingTimeInterval(4)
            var actual: Int?
            repeat {
                try await Task.sleep(for: .milliseconds(100))
                actual = try await next.evaluateJavaScript(position) as? Int
            } while actual != offset && Date() < end
            XCTAssertEqual(actual, offset, layout)
        }
    }
}
