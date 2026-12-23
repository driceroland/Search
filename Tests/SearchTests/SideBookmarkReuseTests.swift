import AppKit
import XCTest
@testable import Search

/// Go to a tab that has the bookmark (#2764): a sidebar bookmark selects the
/// tab of this space already on it. A redirect is loaded from a local server.
@MainActor
final class SideBookmarkReuseTests: XCTestCase {
    private var browser: Browser!
    private var saved = false
    private let marked = URL(string: "https://marked.example/")!
    private let other = URL(string: "https://other.example/")!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        browser = Browser(record: WindowRecord())
        saved = browser.prefs.sideBookmarksReuse
        browser.prefs.sideBookmarksReuse = true
        for tab in browser.tabs where tab.pin != nil { browser.unpin(tab) }
        browser.closeAll()
    }

    override func tearDown() {
        browser.prefs.sideBookmarksReuse = saved
        browser.closeAll()
        browser = nil
    }

    private func add(_ url: URL) -> Tab {
        let tab = Tab(configuration: Web.configuration(space: browser.spaceID))
        tab.setAddressOptimistically(url)
        browser.prepare(tab)
        browser.insert(tab, at: browser.tabs.count)
        return tab
    }

    func testGoesToTheTabOnTheBookmark() {
        let open = add(marked)
        browser.select(add(other))
        let count = browser.tabs.count

        browser.openSideBookmark(marked, behind: false)

        XCTAssertEqual(browser.activeID, open.id)
        XCTAssertEqual(browser.tabs.count, count)
    }

    func testStaysOnTheTabInFrontWhenTwoMatch() {
        _ = add(marked)
        let second = add(marked)
        browser.select(second)

        browser.openSideBookmark(marked, behind: false)

        XCTAssertEqual(browser.activeID, second.id)
    }

    func testOpensATabWhenNoneMatches() {
        browser.select(add(other))
        let count = browser.tabs.count

        browser.openSideBookmark(marked, behind: false)

        XCTAssertEqual(browser.tabs.count, count + 1)
    }

    func testCommandOpensAnotherTab() {
        browser.select(add(marked))
        let count = browser.tabs.count

        browser.openSideBookmark(marked, behind: true)

        XCTAssertEqual(browser.tabs.count, count + 1)
    }

    func testOffOpensAnotherTab() {
        browser.prefs.sideBookmarksReuse = false
        _ = add(marked)
        browser.select(add(other))
        let count = browser.tabs.count

        browser.openSideBookmark(marked, behind: false)

        XCTAssertEqual(browser.tabs.count, count + 1)
    }

    func testGoesToTheTabRedirectedFromTheBookmark() async throws {
        let server = try LocalPageServer([
            "/start": .init(status: "302 Found", type: "text/html", body: "", headers: ["Location": "/end"]),
            "/end": .init(type: "text/html", body: "<title>End</title>"),
        ])
        defer { server.stop() }
        let start = server.url("/start")
        let open = add(start)
        open.go(to: start)
        for _ in 0..<250 where open.committed != server.url("/end") {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(open.committed, server.url("/end"))
        browser.select(add(other))
        let count = browser.tabs.count

        browser.openSideBookmark(start, behind: false)

        XCTAssertEqual(browser.activeID, open.id)
        XCTAssertEqual(browser.tabs.count, count)
    }
}
