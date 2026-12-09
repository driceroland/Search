import WebKit
import XCTest
@testable import Search

@MainActor
final class PullRequestStatusTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let base = "https://github.com/owner/Repo/pull/42"

    func testOnlyGitHubPullRequestViewsShareAnIdentity() {
        for suffix in ["", "/", "/commits", "/files/", "/changes", "/checks",
                       "/commits/031fd42128dadb663dc394d10e2788d057d1b79f", "?w=1#discussion"] {
            XCTAssertEqual(PullRequestStatus.path(for: URL(string: base + suffix)), "/owner/repo/pull/42")
        }
        for url in ["http://github.com/a/b/pull/1", "https://github.com.example/a/b/pull/1",
                    "https://github.com:8443/a/b/pull/1", "https://github.com/a/b/issues/42",
                    "https://github.com/a/b", "https://github.com/login", "https://github.com/a/b/pull/new",
                    "https://github.com/a/b/pull/0", base + ".diff", base + "/unrelated",
                    "https://github.com/a/b%2Fpull/42", "https://github.com/a/b/pull//42"] {
            XCTAssertNil(PullRequestStatus.path(for: URL(string: url)), url)
        }
    }

    private func header(_ status: String, path: String = "/owner/Repo/pull/42") -> String {
        """
        <div data-telemetry-action="pull_requests.header.region">
          <a data-telemetry-action="pull_requests.navigation.conversation" href="\(path)">Conversation</a>
          <div data-component="PageHeader.Description"><span data-component="StateLabel" data-status="\(status)"></span></div>
        </div>
        """
    }

    func testHeaderStatesAndUnknownPages() async throws {
        let web = WKWebView()
        let url = try XCTUnwrap(URL(string: base))
        web.loadSimulatedRequest(URLRequest(url: url), responseHTML: "<title>Merged</title><body></body>")
        try await until { web.url == url && !web.isLoading }
        let filesHeader = """
        <div id="pull-state" data-url="/owner/Repo/pull/42/partials/state">
          <span class="State" title="Status: Merged"></span>
        </div>
        """
        let cases: [(String, PullRequestStatus?)] = [
            (header("pullOpened"), .open), (header("draft"), .draft),
            (header("pullMerged"), .merged), (header("pullClosed"), .closed),
            (filesHeader, .merged), (header("approved"), nil),
            (header("pullMerged", path: "/other/Repo/pull/42"), nil),
            (filesHeader.replacingOccurrences(of: "/42/", with: "/43/"), nil),
            ("<form>Sign in</form>", nil),
            ("<article><span data-component='StateLabel' data-status='pullMerged'>Merged</span></article>", nil),
        ]
        for (html, expected) in cases {
            _ = try await web.callAsyncJavaScript("document.body.innerHTML = html", arguments: ["html": html],
                                                  in: nil, contentWorld: .page)
            let value = try await web.callAsyncJavaScript(PullRequestStatus.readHeader,
                                                          arguments: ["path": "/owner/repo/pull/42"],
                                                          in: nil, contentWorld: Web.world)
            XCTAssertEqual(value as? String, expected?.rawValue, html)
        }
    }

    func testInPageNavigationAndSwitchInvalidatePendingReads() async throws {
        let prefs = Shared.prefs
        let saved = prefs.showsPullRequestStatus
        let stored = Store.settings.object(forKey: "tabs.pullRequestStatus")
        prefs.showsPullRequestStatus = false
        defer {
            prefs.showsPullRequestStatus = saved
            Store.settings.set(stored, forKey: "tabs.pullRequestStatus")
        }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = try XCTUnwrap(browser.active)
        let web = tab.web
        let url = try XCTUnwrap(URL(string: base))
        web.loadSimulatedRequest(URLRequest(url: url), responseHTML: header("pullOpened"))
        try await until { tab.committed == url && !web.isLoading }
        XCTAssertNil(tab.pullRequestStatus)
        prefs.showsPullRequestStatus = true
        try await until { tab.pullRequestStatus == .open }

        // The old header still says open when the URL changes to another PR.
        _ = try await web.evaluateJavaScript("history.pushState({}, '', '43/commits')")
        try await until { tab.address?.path.hasSuffix("/43/commits") == true && tab.pullRequestStatus == nil }
        let next = header("draft", path: "/owner/Repo/pull/43")
        _ = try await web.callAsyncJavaScript("document.body.innerHTML = html", arguments: ["html": next],
                                              in: nil, contentWorld: .page)
        try await until { tab.pullRequestStatus == .draft }
        _ = try await web.evaluateJavaScript("history.pushState({}, '', 'files')")
        try await until { tab.address?.path.hasSuffix("/43/files") == true && tab.pullRequestStatus == .draft }

        // The tab's address goes away and comes back on the same main-actor
        // turn. hold() leaves the WebKit document in place, so even its URL
        // and header match when the outstanding read finally answers.
        let files = try XCTUnwrap(tab.address)
        tab.readPullRequestStatus(enabled: true)
        let issue = try XCTUnwrap(URL(string: "https://github.com/owner/Repo/issues/43"))
        tab.hold(issue)
        tab.hold(files)
        _ = try await web.evaluateJavaScript("document.readyState")
        XCTAssertNil(tab.pullRequestStatus)

        web.loadSimulatedRequest(URLRequest(url: issue), responseHTML: "<title>Issue</title>")
        try await until { tab.address == issue && tab.committed == issue && !web.isLoading }
        XCTAssertNil(tab.pullRequestStatus)

        web.loadSimulatedRequest(URLRequest(url: url), responseHTML: header("pullClosed"))
        try await until { tab.pullRequestStatus == .closed }
        web.loadSimulatedRequest(URLRequest(url: url), responseHTML: header("pullMerged"))
        try await until { tab.pullRequestStatus == .merged }
        tab.readPullRequestStatus(enabled: true)
        prefs.showsPullRequestStatus = false
        // Round-trip to the same process so the outstanding read has answered.
        _ = try await web.evaluateJavaScript("document.readyState")
        XCTAssertNil(tab.pullRequestStatus)

        // Turning the feature off must stop the DOM observer as well as hide
        // the badge. A headerless PR makes that work observable in WebKit.
        _ = try await web.evaluateJavaScript("document.body.replaceChildren()")
        func waitingForHeader() async throws -> Bool {
            let value = try await web.callAsyncJavaScript("return typeof window.__searchCancelPRRead === 'function'",
                                                          arguments: [:], in: nil, contentWorld: Web.world)
            return try XCTUnwrap(value as? Bool)
        }
        prefs.showsPullRequestStatus = true
        let waiting = try await waitingForHeader()
        XCTAssertTrue(waiting)
        prefs.showsPullRequestStatus = false
        let afterSwitch = try await waitingForHeader()
        XCTAssertFalse(afterSwitch)
        _ = try await web.evaluateJavaScript("history.pushState({}, '', '44')")
        try await until { tab.address?.path.hasSuffix("/pull/44") == true }
        let afterNavigation = try await waitingForHeader()
        XCTAssertFalse(afterNavigation)
    }

    private func until(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }
}
