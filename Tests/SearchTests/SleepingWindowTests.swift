import WebKit
import XCTest
@testable import Search

@MainActor
final class SleepingWindowTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testSleepInAnotherWindowPreservesStorageAndInnerScroll() async throws {
        _ = NSApplication.shared
        let first = Browser(record: WindowRecord())
        let second = Browser(record: WindowRecord())
        defer {
            first.closeAll()
            second.closeAll()
        }

        func sleep(in browser: Browser, name: String, empty: Bool = false) async throws -> Tab {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let tab = Tab(configuration: config)
            let url = try XCTUnwrap(URL(string: "https://sleep.example/" + name))
            tab.setAddressOptimistically(url)
            browser.insert(tab, at: browser.tabs.count)
            let web = tab.web
            web.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
            web.loadHTMLString("""
            <!doctype html><title>Ready</title>
            <div id="panel" style="width:740px;height:530px;overflow:auto"><div style="height:1800px"></div></div>
            """, baseURL: url)
            let deadline = Date().addingTimeInterval(5)
            while (web.title != "Ready" || web.isLoading || tab.loading) && Date() < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            if !empty {
                _ = try await web.evaluateJavaScript("""
                sessionStorage.setItem('step', location.pathname);
                document.querySelector('#panel').scrollTop = 410;
                """)
            }
            let reason = await withCheckedContinuation { c in browser.sleep(tab) { c.resume(returning: $0) } }
            XCTAssertEqual(reason, "asleep")
            return tab
        }

        let a = try await sleep(in: first, name: "one")
        let b = try await sleep(in: second, name: "two")
        let empty = try await sleep(in: first, name: "empty", empty: true)
        XCTAssertNil(KeptSession.script(for: empty))
        XCTAssertNil(KeptPlace.script(for: empty))
        for (tab, path) in [(a, "/one"), (b, "/two")] {
            XCTAssertTrue(try XCTUnwrap(KeptSession.script(for: tab)).contains(path))
            XCTAssertTrue(try XCTUnwrap(KeptPlace.script(for: tab)).contains("410"))
        }
    }

    /// Moved to a space with sign-ins of its own, a sleeping tab wakes
    /// with nothing of the old space's session storage or scroll.
    func testMovedToAnotherSpacesSignInsKeepsNothingOfTheOld() {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(configuration: configuration)
        tab.setAddressOptimistically(URL(string: "https://sleep.example/moved")!)
        tab.sleepingSession = #"["https://sleep.example",[["token","old space"]]]"#
        tab.sleepingPlace = ##"["https://sleep.example/moved","#panel","",410,0]"##
        XCTAssertNotNil(KeptSession.script(for: tab))
        tab.rehome(in: UUID())
        XCTAssertNil(KeptSession.script(for: tab))
        XCTAssertNil(KeptPlace.script(for: tab))
    }
}
