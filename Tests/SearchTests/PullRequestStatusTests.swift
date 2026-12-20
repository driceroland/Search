import SwiftUI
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
        for suffix in [
            "",
            "/",
            "/commits",
            "/files/",
            "/changes",
            "/checks",
            "/commits/031fd42128dadb663dc394d10e2788d057d1b79f",
            "?w=1#discussion",
        ] {
            XCTAssertEqual(PullRequestStatus.path(for: URL(string: base + suffix)), "/owner/repo/pull/42")
        }
        for url in [
            "http://github.com/a/b/pull/1",
            "https://github.com.example/a/b/pull/1",
            "https://github.com:8443/a/b/pull/1",
            "https://github.com/a/b/issues/42",
            "https://github.com/a/b",
            "https://github.com/login",
            "https://github.com/a/b/pull/new",
            "https://github.com/a/b/pull/0",
            base + ".diff",
            base + "/unrelated",
            "https://github.com/a/b%2Fpull/42",
            "https://github.com/a/b/pull//42",
        ] {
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
            (header("pullOpened"), .open),
            (header("draft"), .draft),
            (header("pullMerged"), .merged),
            (header("pullClosed"), .closed),
            (filesHeader, .merged),
            (header("approved"), nil),
            (header("pullMerged", path: "/other/Repo/pull/42"), nil),
            (filesHeader.replacingOccurrences(of: "/42/", with: "/43/"), nil),
            ("<form>Sign in</form>", nil),
            ("<article><span data-component='StateLabel' data-status='pullMerged'>Merged</span></article>", nil),
        ]
        for (html, expected) in cases {
            _ = try await web.callAsyncJavaScript(
                "document.body.innerHTML = html",
                arguments: ["html": html],
                in: nil,
                contentWorld: .page
            )
            let value = try await web.callAsyncJavaScript(
                PullRequestStatus.readHeader,
                arguments: ["path": "/owner/repo/pull/42"],
                in: nil,
                contentWorld: Web.world
            )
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
        _ = try await web.callAsyncJavaScript(
            "document.body.innerHTML = html",
            arguments: ["html": next],
            in: nil,
            contentWorld: .page
        )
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
            let value = try await web.callAsyncJavaScript(
                "return typeof window.__searchCancelPRRead === 'function'",
                arguments: [:],
                in: nil,
                contentWorld: Web.world
            )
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
        while !condition(), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    /// Render both sides of the fit boundary. At 200 pt the left split pane
    /// can show a badge at rest, but not beside its number *and* its cross.
    /// The pane width doesn't change when those controls appear.
    func testSplitNumberAndHoverCrossTakePrecedenceOverBadge() async throws {
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.showsPullRequestStatus, prefs.showsAddress)
        let splitSettings = (prefs.splitView, prefs.splitsOnDrop, prefs.splitsSideBySide)
        defer {
            browser.closeAll()
            (prefs.showsPullRequestStatus, prefs.showsAddress) = saved
            (prefs.splitView, prefs.splitsOnDrop, prefs.splitsSideBySide) = splitSettings
        }
        prefs.showsPullRequestStatus = true
        prefs.showsAddress = false
        let tab = try XCTUnwrap(browser.active)
        let url = try XCTUnwrap(URL(string: base))
        tab.web.loadSimulatedRequest(
            URLRequest(url: url),
            responseHTML: "<title>A long PR title in the left pane</title>" + header("pullMerged")
        )
        try await until { tab.pullRequestStatus == .merged }
        browser.newTab()
        var pages = [tab, try XCTUnwrap(browser.active)]

        struct Pair: View {
            @Namespace var pill
            let browser: Browser
            let pages: [Search.Tab]
            let width: CGFloat
            let held: Bool
            let hover: Bool
            let column: Bool

            var body: some View {
                SplitTabItem(
                    browser: browser,
                    prefs: browser.prefs,
                    pages: pages,
                    width: column ? nil : width,
                    height: 36,
                    live: true,
                    focusedID: pages[0].id,
                    interactive: true,
                    pill: pill,
                    hovered: hover ? pages[0].id : nil
                )
                .environment(\.tabShortcutNumbers, held ? [pages[0].id: 1] : [:])
                .frame(width: width)
                .background(Color.white)
            }
        }
        // The purple ink is unique to the fixture's merge mark. Inspect the
        // rendered left pane, not a reimplementation of the fit formula.
        func badge(width: CGFloat, held: Bool = false, hover: Bool = false, column: Bool = false) throws -> Bool {
            let pair = Pair(browser: browser, pages: pages, width: width, held: held, hover: hover, column: column)
            return try hasMergeInk(pair, width: width)
        }
        XCTAssertTrue(try badge(width: 200))
        XCTAssertFalse(try badge(width: 200, held: true, hover: true))
        XCTAssertTrue(try badge(width: 340, held: true, hover: true))
        tab.muted = true
        tab.blockedPopups = [BlockedPopup(url: url)]
        tab.translation = TranslationMark(from: "fr", to: "en", phase: .done)
        XCTAssertFalse(try badge(width: 340, held: true, hover: true))
        XCTAssertTrue(try badge(width: 480, held: true, hover: true))

        // In a one-line sidebar split the item receives *no* width hint.
        // Four panes share the column, even at its widest setting.
        (prefs.splitView, prefs.splitsOnDrop, prefs.splitsSideBySide) = (true, true, true)
        tab.muted = false
        tab.blockedPopups = []
        tab.translation = nil
        XCTAssertTrue(try badge(width: Metrics.sideMax, held: true, column: true))
        for _ in 0..<2 {
            browser.newTab()
            pages.append(try XCTUnwrap(browser.active))
        }
        XCTAssertFalse(try badge(width: Metrics.sideMax, held: true, column: true))
    }

    func testVisibleAddressMemoryAndSidebarCrossKeepTheirRoom() throws {
        let rest = try XCTUnwrap(AtRest.of(URL(string: base)))
        func badge(
            _ width: CGFloat,
            address: Bool = false,
            memory: String? = nil,
            clearance: CGFloat = 0
        ) throws -> Bool {
            let line = TitleAtRest(
                label: "A much longer underlying pull request title",
                rest: address ? rest : nil,
                shown: address,
                hovering: !address,
                size: 13,
                colour: .black,
                roomy: true,
                memory: memory,
                pullRequestStatus: .merged,
                badgeSpacing: 8,
                badgeClearance: clearance
            )
            return try hasMergeInk(line.frame(width: width, alignment: .leading), width: width)
        }
        XCTAssertTrue(try badge(65))
        XCTAssertFalse(try badge(65, address: true), "The whole domain comes before the badge")
        XCTAssertTrue(try badge(110, address: true), "The hidden long title must not crowd out the badge")
        XCTAssertFalse(try badge(65, memory: "1,250 MB"))
        XCTAssertTrue(try badge(110, memory: "1,250 MB"))
        XCTAssertFalse(try badge(75, clearance: 32), "Keep out of the sidebar close target and its fade")
        XCTAssertTrue(try badge(110, clearance: 32))
    }

    private func hasMergeInk(_ view: some View, width: CGFloat) throws -> Bool {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .aqua)
        host.frame = NSRect(x: 0, y: 0, width: width, height: 36)
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else {
                    continue
                }
                if c.alphaComponent > 0.5 && c.blueComponent - c.greenComponent > 0.25
                    && c.blueComponent - c.redComponent > 0.15 {
                    return true
                }
            }
        }
        return false
    }

    /// Compare coverage, not just tint: the old open mark had the right
    /// colour but a stroked chevron where the Octicon has a solid arrowhead.
    func testTabGlyphsMatchTheSmallOcticonsAtBothDisplayScales() async throws {
        let web = WKWebView()
        let icons: [(PullRequestStatus, String)] = [
            (.open, "git-pull-request"),
            (.draft, "git-pull-request-draft"),
            (.merged, "git-merge"),
            (.closed, "git-pull-request-closed"),
        ]
        for (state, name) in icons {
            let svg = try XCTUnwrap(Octicons.svg[state], name)
            for scale in [1, 2] {
                let pixels = 12 * scale
                let renderer = ImageRenderer(content: PullRequestSign(state: state))
                renderer.scale = CGFloat(scale)
                let image = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
                XCTAssertEqual(image.pixelsWide, pixels)
                XCTAssertEqual(image.pixelsHigh, pixels)
                if let folder = ProcessInfo.processInfo.environment["SEARCH_RENDER_DIR"] {
                    let path = URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(pixels).png")
                    try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: path)
                }

                let value = try await web.callAsyncJavaScript("""
                const canvas = document.createElement('canvas');
                canvas.width = canvas.height = pixels;
                const img = new Image();
                img.src = 'data:image/svg+xml,' + encodeURIComponent(svg.replace(
                  'width="16" height="16"', `width="${pixels}" height="${pixels}"`));
                await img.decode();
                const ctx = canvas.getContext('2d');
                ctx.drawImage(img, 0, 0);
                return Array.from(ctx.getImageData(0, 0, pixels, pixels).data.filter((_, i) => i % 4 === 3));
                """, arguments: ["svg": svg, "pixels": pixels], in: nil, contentWorld: .page)
                let expected = try XCTUnwrap(value as? [Int])
                XCTAssertEqual(expected.count, pixels * pixels)
                var common: CGFloat = 0, total: CGFloat = 0
                for (index, alpha) in expected.enumerated() {
                    let actual = try XCTUnwrap(image.colorAt(x: index % pixels, y: index / pixels)).alphaComponent
                    let reference = CGFloat(alpha) / 255
                    common += min(actual, reference)
                    total += max(actual, reference)
                }
                // Allow for native and WebKit edge antialiasing.
                XCTAssertGreaterThan(common / total, 0.90, "\(name) at \(scale)×")
            }
        }
    }
}
