import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import Search

@MainActor
final class TabOverviewThumbnailTests: XCTestCase {
    private var browser: Browser!
    private var windows: [NSWindow] = []
    private var activationPolicy: NSApplication.ActivationPolicy!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        browser = Browser(record: WindowRecord())
        browser.closeAll()
    }

    override func tearDown() {
        browser.closeAll()
        browser = nil
        for window in windows {
            if let web = window.contentView as? WKWebView {
                web.setCameraCaptureState(.none, completionHandler: nil)
                web.setMicrophoneCaptureState(.none, completionHandler: nil)
            }
            window.close()
        }
        windows = []
        NSApp.setActivationPolicy(activationPolicy)
    }

    func testCaptureNeverWakesSleepingOrPendingTab() {
        let sleeping = Search.Tab(configuration: Web.configuration(shy: true))
        let url = URL(string: "https://example.com/article")!
        sleeping.restore(url: url, title: "Example Article")
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)
        XCTAssertFalse(sleeping.canCaptureOverviewSnapshot)

        let expectation = expectation(description: "completion runs immediately")
        var captured: NSImage? = NSImage(size: NSSize(width: 1, height: 1))
        sleeping.captureOverviewSnapshotIfNeeded { image in
            captured = image
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 1)

        XCTAssertNil(captured)
        XCTAssertNil(sleeping.built)
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.overviewThumbnail)
    }

    func testFallbackProvidesIconMonogramTitleAndDomainForSleepingTab() {
        let sleeping = Search.Tab(configuration: Web.configuration())
        let url = URL(string: "https://www.example.com/docs")!
        sleeping.restore(url: url, title: "Docs Page")
        let icon = NSImage(size: NSSize(width: 16, height: 16))
        sleeping.icon = icon

        let fallback = sleeping.overviewFallback
        XCTAssertTrue(fallback.icon === icon)
        XCTAssertEqual(fallback.monogram, "E")
        XCTAssertEqual(fallback.title, "Docs Page")
        XCTAssertEqual(fallback.domain, "example.com")
    }

    func testFallbackViewRendersWithoutThumbnail() {
        let sleeping = Search.Tab(configuration: Web.configuration())
        sleeping.restore(url: URL(string: "https://news.ycombinator.com")!, title: "Hacker News")

        let host = NSHostingView(rootView: TabOverviewThumbnail(tab: sleeping).frame(width: 240, height: 160))
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
        XCTAssertNil(sleeping.overviewThumbnail)
        XCTAssertNil(sleeping.built)
    }

    func testSkipsBlankInternalPrivateAndProtectedStates() throws {
        let blank = Search.Tab(configuration: Web.configuration())
        XCTAssertFalse(blank.canCaptureOverviewSnapshot)

        let internalTab = Search.Tab(configuration: Web.configuration())
        internalTab.show(InternalPage(.settings))
        XCTAssertFalse(internalTab.canCaptureOverviewSnapshot)

        let privateTab = Search.Tab(shy: true, configuration: Web.configuration(shy: true))
        let web = privateTab.web
        web.frame = NSRect(x: 0, y: 0, width: 640, height: 480)
        privateTab.setAddressOptimistically(URL(string: "https://example.com")!)
        XCTAssertFalse(privateTab.canCaptureOverviewSnapshot)
    }

    func testCaptureCachesDownscaledThumbnailAndInvalidatesOnNavigation() async throws {
        let tab = try await makeLoadedTab(title: "Loaded Page", html: "<body style='background:#224488;color:#fff'><h1>Hello</h1></body>")
        XCTAssertTrue(tab.canCaptureOverviewSnapshot)

        let image = await capture(tab)
        let cached = try XCTUnwrap(image)
        XCTAssertTrue(tab.overviewThumbnail === cached)
        let cg = try XCTUnwrap(cached.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertLessThanOrEqual(cg.width, Int(Search.Tab.overviewThumbnailWidth))
        XCTAssertGreaterThan(cg.width, 0)

        // Protected states prevent capturing.
        tab.recording = true
        XCTAssertFalse(tab.canCaptureOverviewSnapshot)
        tab.recording = false

        tab.floating = true
        XCTAssertFalse(tab.canCaptureOverviewSnapshot)
        tab.floating = false

        tab.immersed = true
        XCTAssertFalse(tab.canCaptureOverviewSnapshot)
        tab.immersed = false

        tab.failure = "Failed"
        XCTAssertFalse(tab.canCaptureOverviewSnapshot)
        tab.failure = nil

        // Sleeping preserves overviewThumbnail; navigating to another page clears it.
        let snapshotData = await snapshot(tab)
        tab.sleep(picture: snapshotData)
        XCTAssertTrue(tab.asleep)
        XCTAssertNil(tab.built)
        XCTAssertNotNil(tab.overviewThumbnail)

        tab.go(to: URL(string: "https://example.com/next")!)
        XCTAssertNil(tab.overviewThumbnail)
    }

    func testSleepPopulatesOverviewThumbnailFromPictureWhenUncached() async throws {
        let tab = try await makeLoadedTab(title: "Sleep Thumbnail", html: "<body style='background:#336633'>Sleep</body>")
        XCTAssertNil(tab.overviewThumbnail)

        let data = await snapshot(tab)
        XCTAssertNotNil(data)
        tab.sleep(picture: data)
        XCTAssertTrue(tab.asleep)

        try await waitUntil("overviewThumbnail populated from sleep picture") { tab.overviewThumbnail != nil }
        let cached = try XCTUnwrap(tab.overviewThumbnail)
        let cg = try XCTUnwrap(cached.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertLessThanOrEqual(cg.width, Int(Search.Tab.overviewThumbnailWidth))
    }

    func testSwitchingTabsCapturesOutgoingTabWithoutWakingSleepingNeighbor() async throws {
        let first = try await makeLoadedTab(title: "First Tab", html: "<body style='background:#882222'>First</body>")
        browser.prepare(first)
        browser.insert(first, at: browser.tabs.count)

        let sleeping = Search.Tab(configuration: Web.configuration())
        sleeping.restore(url: URL(string: "https://example.com/sleeping")!, title: "Sleeping")
        browser.prepare(sleeping)
        browser.insert(sleeping, at: browser.tabs.count)

        let third = try await makeLoadedTab(title: "Third Tab", html: "<body style='background:#222288'>Third</body>")
        browser.prepare(third)
        browser.insert(third, at: browser.tabs.count)

        browser.select(first)
        XCTAssertNil(first.overviewThumbnail)

        browser.select(third)
        try await waitUntil("outgoing tab thumbnail cached on switch") { first.overviewThumbnail != nil }
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)
        XCTAssertNil(sleeping.overviewThumbnail)

        // Active stage snapshot captures up to 960 px and populates <= 720 px grid thumbnail;
        // clearing stage snapshot frees the stage bitmap while preserving the 720 px thumbnail.
        let stageShot = await withCheckedContinuation { continuation in
            third.captureOverviewStageSnapshotIfNeeded(force: true) { image in
                continuation.resume(returning: image)
            }
        }
        let stageCG = try XCTUnwrap(stageShot?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(Int(Search.Tab.overviewThumbnailWidth), 720)
        XCTAssertGreaterThan(stageCG.width, Int(Search.Tab.overviewThumbnailWidth))
        XCTAssertLessThanOrEqual(stageCG.width, Int(Search.Tab.overviewStageWidth))

        let gridCG = try XCTUnwrap(third.overviewThumbnail?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertLessThanOrEqual(gridCG.width, Int(Search.Tab.overviewThumbnailWidth))

        third.clearStageSnapshot()
        XCTAssertNil(third.overviewStageSnapshot)
        XCTAssertNotNil(third.overviewThumbnail)
    }

    func testThumbnailCacheEvictsOldestBeyondCountLimitAcrossManyTabs() async throws {
        let baseTab = try await makeLoadedTab(title: "Cache Seed", html: "<body style='background:#335577'>Cache</body>")
        let rawData = await snapshot(baseTab)
        let data = try XCTUnwrap(rawData)
        var sleepingTabs: [Search.Tab] = []
        let total = Search.Tab.overviewCacheCountLimit + 8
        for idx in 0..<total {
            let tab = Search.Tab(configuration: Web.configuration())
            tab.web.frame = NSRect(x: 0, y: 0, width: 480, height: 320)
            tab.setAddressOptimistically(URL(string: "https://example.com/item-\(idx)")!)
            tab.sleep(picture: data)
            sleepingTabs.append(tab)
        }
        try await waitUntil("last cached tab thumbnail populated") { sleepingTabs.last?.overviewThumbnail != nil }
        try await Task.sleep(for: .milliseconds(100))
        let populated = sleepingTabs.filter { $0.overviewThumbnail != nil }.count
        XCTAssertGreaterThan(populated, 0)
        XCTAssertLessThanOrEqual(populated, Search.Tab.overviewCacheCountLimit)
    }

    func testOpenTabOverviewHydratesClearedThumbnailFromSavedPictureWithoutWaking() async throws {
        let sleeping = try await makeLoadedTab(title: "Saved Picture", html: "<body style='background:#224466'>Saved</body>")
        let data = await snapshot(sleeping)
        XCTAssertNotNil(data)
        sleeping.sleep(picture: data)
        try await waitUntil("initial sleep thumbnail populated") { sleeping.overviewThumbnail != nil }
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)

        // Simulate overviewThumbnail having been cleared while saved `picture` remains on disk/in-memory.
        sleeping.clearOverviewThumbnail()
        XCTAssertNil(sleeping.overviewThumbnail)
        XCTAssertNotNil(sleeping.keptPicture)

        browser.prepare(sleeping)
        browser.insert(sleeping, at: 0)
        browser.openTabOverview(captureSnapshots: false)

        try await waitUntil("overviewThumbnail re-hydrated from saved picture without waking") {
            sleeping.overviewThumbnail != nil
        }
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)
    }

    private func makeLoadedTab(title: String, html: String) async throws -> Search.Tab {
        let tab = Search.Tab(configuration: Web.configuration())
        let web = tab.web
        web.navigationDelegate = browser
        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 960, height: 640),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = web
        window.orderBack(nil)
        windows.append(window)

        let url = URL(string: "https://example.com/\(title.replacingOccurrences(of: " ", with: "-").lowercased())")!
        tab.setAddressOptimistically(url)
        web.loadHTMLString("<title>\(title)</title>\(html)", baseURL: url)
        try await waitUntil("load \(title)") { !web.isLoading && web.title == title && tab.painted }
        return tab
    }

    private func capture(_ tab: Search.Tab) async -> NSImage? {
        await withCheckedContinuation { continuation in
            tab.captureOverviewSnapshotIfNeeded(force: true) { image in
                continuation.resume(returning: image)
            }
        }
    }

    private func snapshot(_ tab: Search.Tab) async -> Data? {
        await withCheckedContinuation { continuation in
            tab.snapshot { data in
                continuation.resume(returning: data)
            }
        }
    }

    private func waitUntil(_ description: String, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Timed out: \(description)")
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }
}
