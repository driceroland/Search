import AppKit
import WebKit
import XCTest
@testable import Search

/// The last window closed: its tabs go to sleep one after another, not all
/// at once, and the window back stops the rest.
@MainActor
final class SleepShutOrderTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var browser: Browser!
    /// The four pages made here; the browser has its own blank tab too.
    private var pages: [Tab] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        browser = Browser(record: WindowRecord())
        browser.prefs.sleepsTabs = true
        browser.prefs.keepsSitesAwake = false
        for n in 0..<4 {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let tab = Tab(configuration: configuration)
            tab.setAddressOptimistically(URL(string: "https://site\(n).example/")!)
            _ = tab.web
            browser.prepare(tab)
            browser.insert(tab, at: browser.tabs.count)
            pages.append(tab)
            tab.web.loadHTMLString("<title>Page \(n)</title><p>\(n)</p>", baseURL: tab.address)
        }
        // Built and loaded, so each is pictured as it sleeps, as a real tab is.
        for _ in 0..<50 where browser.tabs.contains(where: { $0.loading || $0.web.isLoading }) {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    override func tearDown() {
        browser.shut = false
        browser.closeAll()
        browser = nil
    }

    func testOneAtATimeAndASecondCallAddsNothingTwice() async throws {
        browser.shut = true
        browser.sleepShut(again: false)
        let queued = try XCTUnwrap(browser.shutting, "going one at a time")
        // The browser's own blank tab comes first and may be the one going,
        // or have been passed over already: at most one page is under way.
        let going = pages.filter { page in !page.asleep && !queued.contains { $0 === page } }
        XCTAssertLessThanOrEqual(going.count, 1, "one page at most is being put to sleep, the rest wait their turn")
        XCTAssertGreaterThanOrEqual(queued.filter { tab in pages.contains { $0 === tab } }.count, pages.count - 1)
        XCTAssertEqual(pages.filter(\.asleep).count, 0, "none asleep in the same moment")
        browser.sleepShut(again: false)
        let again = try XCTUnwrap(browser.shutting)
        XCTAssertEqual(Set(again.map(ObjectIdentifier.init)).count, again.count, "a second call queues none twice")
        for _ in 0..<150 where browser.shutting != nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertNil(browser.shutting)
        XCTAssertEqual(pages.filter(\.asleep).count, pages.count, "in the end, every page asleep")
    }

    func testTheWindowBackStopsTheRest() async throws {
        browser.shut = true
        browser.sleepShut(again: false)
        XCTAssertNotNil(browser.shutting)
        browser.shut = false
        try await Task.sleep(for: .seconds(3.5))
        XCTAssertNil(browser.shutting, "stopped at the next turn, nothing more put to sleep")
    }
}
