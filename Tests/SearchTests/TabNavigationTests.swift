import AppKit
import Combine
import WebKit
import XCTest
@testable import Search

/// A tab's load and Back/Forward are published on `tab.nav`, not on the tab:
/// on the tab, every load redrew every view watching it (#999).
@MainActor
final class TabNavigationTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        XCTAssertTrue(NSApp.windows.allSatisfy { !$0.isVisible }, "a window was shown")
    }

    func testTheTabDoesNotPublishLoadOrBackForward() throws {
        let browser = Browser(record: WindowRecord())
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        let stored = Set(Mirror(reflecting: tab).children.compactMap(\.label))
        XCTAssertTrue(stored.contains("_title"), "a published field shows as _name: \(stored.sorted())")
        XCTAssertTrue(stored.contains("nav"))
        for name in ["_loading", "_canGoBack", "_canGoForward"] {
            XCTAssertFalse(stored.contains(name), "\(name) is published on the tab again")
        }
    }

    func testNavFollowsTheLoadAndBackForward() async throws {
        let browser = Browser(record: WindowRecord())
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        try await waitUntil("about:blank opened") { tab.web.url?.absoluteString == "about:blank" && !tab.web.isLoading }

        var loads: [Bool] = []
        let watching = tab.nav.$loading.dropFirst().sink { loads.append($0) }
        defer { watching.cancel() }

        try await show("First page", in: tab, at: "https://example.invalid/first")
        XCTAssertEqual(loads.first, true, "nav never said the page was loading: \(loads)")
        XCTAssertEqual(loads.last, false, "nav still says loading: \(loads)")
        XCTAssertFalse(tab.loading)

        // A page loaded from a string leaves nothing behind it to go back
        // to; a step of the page's own history does.
        XCTAssertFalse(tab.nav.canGoBack)
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/second')")
        try await waitUntil("Back turned on") { tab.nav.canGoBack }
        XCTAssertEqual(tab.canGoBack, tab.nav.canGoBack)
        XCTAssertEqual(tab.canGoForward, tab.nav.canGoForward)
    }

    func testCommandClickBackAndForwardOpenHistoryInNewTab() async throws {
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        try await waitUntil("about:blank opened") { tab.web.url?.absoluteString == "about:blank" && !tab.web.isLoading }

        try await show("First", in: tab, at: "https://example.invalid/")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/first')")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/second')")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/third')")
        try await waitUntil("at third") { tab.web.url?.path == "/third" && tab.nav.canGoBack }

        // Step back once so both Back (/first) and Forward (/third) exist.
        tab.back()
        try await waitUntil("at second with both directions") {
            tab.web.url?.path == "/second" && tab.nav.canGoBack && tab.nav.canGoForward
        }
        XCTAssertEqual(tab.stepURL(back: true)?.path, "/first")
        XCTAssertEqual(tab.stepURL(back: false)?.path, "/third")

        let beforeCount = browser.tabs.count
        // ⌘-click Back opens /first in a new background tab and leaves `tab` active at /second.
        browser.backClick(from: tab, modifiers: .command)
        XCTAssertEqual(browser.tabs.count, beforeCount + 1)
        XCTAssertEqual(browser.activeID, tab.id, "⌘-click opens in background")
        XCTAssertEqual(tab.web.url?.path, "/second", "Current tab stays where it was")
        XCTAssertTrue(browser.tabs.contains { $0.id != tab.id && $0.address?.path == "/first" })

        // ⇧⌘-click Forward opens /third in a new foreground tab and leaves `tab` at /second.
        browser.forwardClick(from: tab, modifiers: [.command, .shift])
        XCTAssertEqual(browser.tabs.count, beforeCount + 2)
        let activeTab = try XCTUnwrap(browser.active)
        XCTAssertNotEqual(activeTab.id, tab.id, "⇧⌘-click opens in foreground")
        XCTAssertEqual(activeTab.address?.path, "/third")
        XCTAssertEqual(tab.web.url?.path, "/second")
    }

    func testCommandSwipeBackAndForwardOpenHistoryInNewTab() async throws {
        let browser = Browser(record: WindowRecord())
        defer {
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        let tab = browser.open(try XCTUnwrap(URL(string: "about:blank")), foreground: true)
        tab.web.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        try await waitUntil("about:blank opened") { tab.web.url?.absoluteString == "about:blank" && !tab.web.isLoading }

        try await show("One", in: tab, at: "https://example.invalid/")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/one')")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/two')")
        _ = try await tab.web.evaluateJavaScript("history.pushState({}, '', '/three')")
        try await waitUntil("at three") { tab.web.url?.path == "/three" && tab.nav.canGoBack }
        tab.back()
        try await waitUntil("at two") {
            tab.web.url?.path == "/two" && tab.nav.canGoBack && tab.nav.canGoForward
        }

        let startCount = browser.tabs.count
        // Plain swipe (no ⌘) does not open a new tab.
        XCTAssertFalse(tab.web.commitSwipeInNewTab(back: true, modifiers: []))
        XCTAssertEqual(browser.tabs.count, startCount)

        // ⌘+swipe back opens /one in a new background tab.
        XCTAssertTrue(tab.web.commitSwipeInNewTab(back: true, modifiers: .command))
        XCTAssertEqual(browser.tabs.count, startCount + 1)
        XCTAssertEqual(browser.activeID, tab.id)
        XCTAssertTrue(browser.tabs.contains { $0.id != tab.id && $0.address?.path == "/one" })

        // ⇧⌘+swipe forward opens /three in a new foreground tab.
        XCTAssertTrue(tab.web.commitSwipeInNewTab(back: false, modifiers: [.command, .shift]))
        XCTAssertEqual(browser.tabs.count, startCount + 2)
        XCTAssertEqual(browser.active?.address?.path, "/three")
        XCTAssertEqual(tab.web.url?.path, "/two")
    }

    private func wheel(_ page: PageView, _ phase: Int64, dx: Int32 = 0) throws {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                          wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0))
        let middle = page.convert(NSPoint(x: page.bounds.midX, y: page.bounds.midY), to: nil)
        event.location = CGPoint(x: middle.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - middle.y)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(dx))
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        page.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: event)))
    }

    func testPanWhileMagnifiedNeverShowsBack() async throws {
        try await withBusyPage { page, first in
            page.setMagnification(2, centeredAt: NSPoint(x: 350, y: 250))
            try await Task.sleep(for: .milliseconds(350))
            try await self.swipe(page, dx: -28, interval: 16)
            try await self.waitUntil("panned away from the edge") {
                ((try? await page.evaluateJavaScript("visualViewport.pageLeft") as? Double) ?? 0) > 80
            }
            try await Task.sleep(for: .milliseconds(500))
            let start = try await page.evaluateJavaScript("visualViewport.pageLeft") as? Double
            var showedBack = false
            page.onPull = { if $0 != nil { showedBack = true } }

            // A wheel answer delayed past the 180 ms fallback used to show
            // the disc even though the final check correctly refused Back.
            try await self.swipe(page, dx: 12, interval: 35, busy: 500)
            try await Task.sleep(for: .milliseconds(700))
            let end = try await page.evaluateJavaScript("visualViewport.pageLeft") as? Double
            XCTAssertGreaterThan(try XCTUnwrap(end), 0)
            XCTAssertLessThan(try XCTUnwrap(end), try XCTUnwrap(start))
            XCTAssertFalse(showedBack)
            XCTAssertEqual(page.backForwardList.backItem?.url, first)
        }
    }

    func testQuickBackAfterCommitWhileLoading() async throws {
        try await withBusyPage { page, first in
            XCTAssertTrue(page.isLoading)
            try await self.swipe(page, dx: 12, interval: 10, busy: 1300)
            XCTAssertEqual(page.url, first, "Back should start at lift, before the busy script finishes")
            try await self.waitUntil("back before the image arrives") { page.url == first && !page.isLoading }
        }
    }

    func testBackShowsThePageJustLeftOnlyOnceTheSwipeCommits() async throws {
        try await withBusyPage(visible: true) { page, first in
            try await self.waitUntil("previous page captured") { page.previousPicture?.picture != nil }
            let still = try XCTUnwrap(page.previousPicture?.picture)
            XCTAssertLessThanOrEqual(still.count, 512 * 1024)
            try self.wheel(page, 1)
            try self.wheel(page, 2, dx: 120)
            try self.wheel(page, 8) // cancelled
            XCTAssertNil(page.backPreview?.navigation)
            XCTAssertEqual(page.previousPicture?.picture, still)

            try await self.swipe(page, dx: 12, interval: 10, busy: 1300) {
                XCTAssertNil(page.backPreview?.navigation)
            }
            XCTAssertEqual(page.url, first)
            XCTAssertNotNil(page.backPreview?.navigation)
            XCTAssertNil(page.previousPicture?.picture)
            XCTAssertTrue(page.subviews.contains { ($0 as? NSImageView)?.image != nil && $0.frame == page.bounds })
            try await self.waitUntil("live page replaces the still") {
                !page.isLoading && page.backPreview == nil
            }
        }
    }

    func testThreeSwipesBeforeTheFirstBackCommits() async throws {
        try await withBusyPage(visible: true, history: ["/start", "/middle"]) { page, _ in
            try await self.waitUntil("last picture") { page.previousPicture?.picture != nil }
            let start = try XCTUnwrap(page.backForwardList.currentItem)
            let history = page.backForwardList.backList.reversed()
            XCTAssertEqual(history.count, 3)
            for (index, item) in history.enumerated() {
                let picture = try XCTUnwrap(page.picture(for: item))
                try await self.swipe(page, dx: 12, interval: 10, busy: index == 0 ? 1800 : 0)
                XCTAssertTrue(page.backForwardList.currentItem === start)
                XCTAssertEqual(page.url, item.url)
                XCTAssertTrue(page.backPreview === picture)
                XCTAssertNotNil(picture.navigation)
            }
            try await self.waitUntil("first page live") {
                page.backForwardList.currentItem === history.last && !page.isLoading && page.backPreview == nil
            }
            XCTAssertEqual(page.url?.path, "/start")
            XCTAssertEqual(page.backForwardList.forwardItem?.url.path, "/middle")
        }
    }

    func testBackStillCountsIfThePagePaintsBeforeLift() async throws {
        try await withBusyPage(visible: true, history: ["/start"]) { page, first in
            try await self.waitUntil("last picture") { page.previousPicture?.picture != nil }
            try await self.swipe(page, dx: 12, interval: 10, busy: 650)
            XCTAssertNotNil(page.backPreview)
            try await self.swipe(page, dx: 12, interval: 10) {
                try await self.waitUntil("live page under the fingers") {
                    page.backForwardList.currentItem?.url == first && !page.isLoading && page.backPreview == nil
                }
            }
            try await self.waitUntil("second Back completes") {
                page.url?.path == "/start" && !page.isLoading && page.backPreview == nil
            }
        }
    }

    func testAnotherBackAdvancesEvenWithoutPictures() async throws {
        try await withBusyPage(visible: true, history: ["/start"]) { page, first in
            BackPreview.discardAll()
            try await self.swipe(page, dx: 12, interval: 10, busy: 1600)
            XCTAssertNil(page.backPreview)
            XCTAssertEqual(page.url, first)
            try await self.swipe(page, dx: 12, interval: 10)
            XCTAssertEqual(page.url?.path, "/start")
            try await self.waitUntil("Back without pictures") { !page.isLoading && page.pendingBack == nil }
            XCTAssertEqual(page.backForwardList.currentItem?.url.path, "/start")
        }
    }

    func testCancelledSecondSwipeKeepsTheFirstBack() async throws {
        try await withBusyPage(visible: true, history: ["/start"]) { page, first in
            try await self.waitUntil("last picture") { page.previousPicture?.picture != nil }
            try await self.swipe(page, dx: 12, interval: 10, busy: 1300)
            let cover = try XCTUnwrap(page.backPreview)
            try self.wheel(page, 1)
            try self.wheel(page, 2, dx: 120)
            try self.wheel(page, 8)
            XCTAssertTrue(page.backPreview === cover)
            try await self.waitUntil("first Back completes") { !page.isLoading && page.backPreview == nil }
            XCTAssertEqual(page.url, first)
            XCTAssertNotNil(page.previousPicture?.picture)
            try await self.swipe(page, dx: 12, interval: 10)
            try await self.waitUntil("older page live") {
                page.url?.path == "/start" && !page.isLoading && page.backPreview == nil
            }
        }
    }

    func testBackNeverUsesAnotherEntryWithTheSameURL() async throws {
        try await withBusyPage(visible: true) { page, first in
            try await self.waitUntil("previous page captured") { page.previousPicture?.picture != nil }
            _ = try await page.evaluateJavaScript("history.pushState({}, '', '/first'); history.pushState({}, '', '/next')")
            try await self.waitUntil("matching address") { page.backForwardList.backItem?.url == first }
            try await self.swipe(page, dx: 12, interval: 10)
            XCTAssertNil(page.backPreview?.navigation)
            try await self.waitUntil("back in the same document") { page.url == first }
        }
    }

    private func withTwoPreviews(_ check: (Browser, StageView, PageView, Tab) async throws -> Void) async throws {
        try await withBusyPage(visible: true) { page, _ in
            let browser = try XCTUnwrap(page.navigationDelegate as? Browser)
            let original = try XCTUnwrap(browser.active)
            let stage = try XCTUnwrap(page.superview as? StageView)
            try await self.waitUntil("first tab captured") { page.previousPicture?.picture != nil }
            let gate = DispatchSemaphore(value: 0)
            let server = try LocalPageServer([
                "/other": .init(type: "text/html", body: "<h1>Other tab</h1>"),
                "/more": .init(type: "text/html", body: """
                    <!doctype html><style>html{overflow-x:hidden}</style><h1>More</h1><img src="/wait">
                    """),
                "/wait": .init(type: "image/png", body: "", beforeHeaders: gate)
            ])
            defer { gate.signal(); server.stop() }
            let tab = browser.open(server.url("/other"), foreground: true)
            let other = tab.web
            stage.show(other)
            try await self.waitUntil("other page painted") {
                other.documentIn && !other.unpainted && !other.isLoading && other.url == server.url("/other")
            }
            tab.go(to: server.url("/more"))
            try await self.waitUntil("second tab captured") {
                other.previousPicture?.picture != nil && other.documentIn && other.pendingPage == nil && server.requests.contains("/wait")
            }
            browser.select(original)
            stage.show(page)
            XCTAssertNotNil(page.previousPicture?.picture)
            XCTAssertNotNil(other.previousPicture?.picture)
            try await check(browser, stage, page, tab)
        }
    }

    func testReturningToATabCanStillShowItsOwnBackPreview() async throws {
        try await withTwoPreviews { browser, stage, page, tab in
            let other = tab.web
            let still = try XCTUnwrap(other.previousPicture?.picture)
            XCTAssertNotEqual(page.previousPicture?.picture, still)
            try await self.swipe(page, dx: 12, interval: 10, busy: 1300)
            XCTAssertEqual(page.url?.path, "/first")
            XCTAssertNotNil(page.backPreview?.navigation)
            browser.select(tab)
            stage.show(other)
            XCTAssertNil(page.backPreview)
            XCTAssertEqual(other.previousPicture?.picture, still)
            try await self.swipe(other, dx: 12, interval: 10, busy: 1300)
            XCTAssertEqual(other.url?.path, "/other")
            XCTAssertNotNil(other.backPreview?.navigation)
            try await self.waitUntil("other tab live") { !other.isLoading && other.backPreview == nil }
        }
    }

    func testSleepingATabReleasesOnlyItsOwnBackPreview() async throws {
        try await withTwoPreviews { _, _, page, tab in
            let other = tab.web
            tab.sleep(picture: nil)
            XCTAssertTrue(other.backPictures.isEmpty)
            XCTAssertNotNil(page.previousPicture?.picture)
            BackPreview.discardAll()
            XCTAssertTrue(page.backPictures.isEmpty)
        }
    }

    func testBackPreviewBudgetEvictsTheLeastRecentlyVisitedTab() async throws {
        try await withTwoPreviews { browser, stage, page, tab in
            let other = tab.web
            let first = try XCTUnwrap(page.previousPicture?.picture)
            let second = try XCTUnwrap(other.previousPicture?.picture)
            browser.select(tab) // The first tab was just visited again.
            stage.show(other)
            BackPreview.trim(to: first.count + second.count)
            XCTAssertEqual(other.previousPicture?.picture, second)
            BackPreview.trim(to: first.count + second.count - 1)
            XCTAssertTrue(other.backPictures.isEmpty)
            XCTAssertEqual(page.previousPicture?.picture, first)
            BackPreview.discardAll()
            XCTAssertTrue(page.backPictures.isEmpty)
        }
    }

    func testBackAtLiftWhileWaitingForAnImage() async throws {
        try await withBusyPage { page, first in
            try await self.swipe(page, dx: 12, interval: 10)
            XCTAssertEqual(page.url, first)
        }
    }

    func testWheelHandlerCanKeepASwipeDuringLoad() async throws {
        try await withBusyPage { page, first in
            _ = try await page.evaluateJavaScript("""
                window.addEventListener('wheel', event => event.preventDefault(), { passive: false })
                """)
            try await self.swipe(page, dx: 12, interval: 10, busy: 500)
            try await Task.sleep(for: .milliseconds(700))
            XCTAssertEqual(page.backForwardList.backItem?.url, first)
        }
    }

    func testLoadingWheelHandlerCanYieldToBack() async throws {
        try await withBusyPage { page, first in
            _ = try await page.evaluateJavaScript("window.addEventListener('wheel', () => {})")
            try await self.swipe(page, dx: 12, interval: 10)
            try await self.waitUntil("wheel yielded") { page.url == first }
        }
    }

    func testWheelHandlerAddedBeforeLiftCanKeepThePage() async throws {
        try await withBusyPage { page, first in
            try await self.swipe(page, dx: 12, interval: 10) {
                _ = try await page.evaluateJavaScript("""
                    window.addEventListener('wheel', event => event.preventDefault(), { passive: false })
                    """)
            }
            try await Task.sleep(for: .milliseconds(250))
            XCTAssertEqual(page.backForwardList.backItem?.url, first)
        }
    }

    func testNestedPanelCanHoldOverscrollWhileLoading() async throws {
        try await withBusyPage { page, first in
            _ = try await page.evaluateJavaScript("""
                document.body.insertAdjacentHTML('beforeend',
                  '<div style="position:fixed;inset:0;overscroll-behavior-x:contain"></div>')
                """)
            try await self.swipe(page, dx: 12, interval: 12)
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertEqual(page.backForwardList.backItem?.url, first)
        }
    }

    func testLoadingPageCanStillClaimALateSwipe() async throws {
        try await withBusyPage { page, first in
            _ = try await page.evaluateJavaScript("document.documentElement.style.overscrollBehaviorX = 'contain'")
            try await self.swipe(page, dx: 12, interval: 10, busy: 1300)
            try await Task.sleep(for: .milliseconds(1700))
            XCTAssertEqual(page.backForwardList.backItem?.url, first)
            XCTAssertTrue(page.isLoading)
        }
    }

    func testLateAnswerCannotGoBackFromANewerHistoryItem() async throws {
        try await withBusyPage { page, _ in
            // A wheel handler requires a reply. While waiting for it, the
            // document replaces the history target of the gesture.
            _ = try await page.evaluateJavaScript("window.addEventListener('wheel', () => {})")
            try await self.swipe(page, dx: 12, interval: 10, busy: 500)
            _ = try await page.evaluateJavaScript("history.pushState({}, '', '/newer')")
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertEqual(page.url?.path, "/newer")
        }
    }

    private func swipe(_ page: PageView, dx: Int32, interval: Int, busy: Int = 0,
                       beforeLift: () async throws -> Void = {}) async throws {
        if busy > 0 {
            // Occupy the WebContent process, not the app's event loop.
            _ = try await page.evaluateJavaScript("""
                setTimeout(() => {
                    const end = performance.now() + \(busy);
                    while (performance.now() < end) {}
                }, 0)
                """)
            try await Task.sleep(for: .milliseconds(35))
        }
        try wheel(page, 128)
        try wheel(page, 1)
        for _ in 0..<8 {
            try wheel(page, 2, dx: dx)
            try await Task.sleep(for: .milliseconds(interval))
        }
        try await beforeLift()
        try wheel(page, 4)
    }

    private func withBusyPage(visible: Bool = false, history: [String] = [],
                              _ check: (PageView, URL) async throws -> Void) async throws {
        let gate = DispatchSemaphore(value: 0)
        let server = try LocalPageServer([
            "/start": .init(type: "text/html", body: "<h1>Start</h1>"),
            "/middle": .init(type: "text/html", body: "<h1>Middle</h1>"),
            "/first": .init(type: "text/html", body: "<p>First</p>"),
            "/next": .init(type: "text/html", body: """
                <!doctype html><style>html{overflow-x:hidden}</style><h1>Next</h1><img src="/wait">
                """),
            "/wait": .init(type: "image/png", body: "", beforeHeaders: gate)
        ])
        let browser = Browser(record: WindowRecord())
        let testing = Swipe.testing
        let taps = PageView.swipeTaps
        Swipe.testing = true
        PageView.swipeTaps = false
        defer {
            gate.signal()
            browser.closeAll()
            server.stop()
            Swipe.testing = testing
            PageView.swipeTaps = taps
        }
        let tab = try XCTUnwrap(browser.active)
        let page = tab.web
        page.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        let window: NSWindow?
        if visible {
            let frame = page.frame.offsetBy(dx: -14000, dy: -14000)
            window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window?.isReleasedWhenClosed = false
            let stage = StageView(frame: page.frame)
            window?.contentView = stage
            stage.show(page)
            window?.orderFront(nil)
        } else { window = nil }
        defer { window?.close() }
        let first = server.url("/first")
        for (index, url) in (history.map { server.url($0) } + [first]).enumerated() {
            tab.go(to: url)
            try await waitUntil("page ready") {
                page.url == url && !page.isLoading && (!visible || (!page.unpainted && page.documentIn))
                    && (index == 0 || page.previousPicture?.picture != nil)
            }
        }
        tab.go(to: server.url("/next"))
        try await waitUntil("second page committed") {
            page.canGoBack && page.documentIn && page.pendingPage == nil && server.requests.contains("/wait")
        }
        try await check(page, first)
    }

    func testSwipeBackWhileWaitingForTheNextPage() async throws {
        let gate = DispatchSemaphore(value: 0)
        let server = try LocalPageServer([
            "/first": .init(type: "text/html", body: "<p>First</p>"),
            "/second": .init(type: "text/html", body: "<p>Second</p>"),
            "/third": .init(type: "text/html", body: "<p>Third</p>"),
            "/pending": .init(type: "text/html", body: "<p>Pending</p>", beforeHeaders: gate)
        ])
        let browser = Browser(record: WindowRecord())
        let testing = Swipe.testing
        let taps = PageView.swipeTaps
        Swipe.testing = true
        PageView.swipeTaps = false
        defer {
            browser.closeAll()
            server.stop()
            Swipe.testing = testing
            PageView.swipeTaps = taps
        }
        let tab = try XCTUnwrap(browser.active)
        let page = tab.web
        page.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        // No back item the first time. The second time, don't skip /second.
        // The third response can arrive while the page is answering the swipe.
        for path in ["/first", "/second", "/third"] {
            let respondAtLift = path == "/third"
            defer { if !respondAtLift { gate.signal() } }
            let url = server.url(path)
            tab.go(to: url)
            try await waitUntil(path) { page.url == url && !page.isLoading }
            let item = try XCTUnwrap(page.backForwardList.currentItem)
            XCTAssertEqual(page.canGoBack, path != "/first")
            let pending = server.url("/pending")
            let start = server.requests.count
            tab.go(to: pending)
            try await waitUntil("request before commit from " + path) {
                page.url == pending && page.pendingPage != nil && server.requests.dropFirst(start).contains("/pending")
            }
            try wheel(page, 1)
            for _ in 0..<6 { try wheel(page, 2, dx: 18) }
            try wheel(page, 4)
            if respondAtLift { gate.signal() }
            try await waitUntil("back at " + path) { !page.isLoading && page.url == url }
            XCTAssertTrue(page.backForwardList.currentItem === item)
            XCTAssertEqual(page.canGoBack, path != "/first")
        }
    }

    private func show(_ text: String, in tab: Search.Tab, at address: String) async throws {
        tab.web.loadHTMLString("<html><body><h1>\(text)</h1></body></html>", baseURL: URL(string: address))
        try await waitUntil("\"\(text)\" loaded") {
            guard !tab.web.isLoading, !tab.nav.loading else { return false }
            let body = try? await tab.web.evaluateJavaScript("document.body.innerText")
            return (body as? String)?.contains(text) == true
        }
    }

    private func waitUntil(_ what: String, _ done: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if await done() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("never: \(what)")
        throw NSError(domain: "TabNavigationTests", code: 1)
    }
}
