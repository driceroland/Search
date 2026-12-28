import AppKit
import WebKit
import XCTest
@testable import Search

/// Settings › Tabs › Memory › Limit memory of open pages (#998): off unless
/// chosen; past the limit the tabs used longest ago sleep, over every window,
/// until the pages left are under it. What each process holds is made up
/// here, a hundred megabytes a page; the pages and their processes are real.
@MainActor
final class PageLimitTests: XCTestCase {
    private var browser: Browser!
    private var other: Browser!
    private var mine: Set<pid_t> = []
    private let notifying = SiteNotifications.key("https://notify.example")
    private let keys = [PageLimit.key, "sleep.limit", "tabs.sleep"]
    private var saved: [(String, Any?)] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        keys.forEach(Store.settings.removeObject(forKey:))
        browser = Browser(record: WindowRecord())
        other = Browser(record: WindowRecord())
        Browsers.register(browser)
        Browsers.register(other)
        browser.prefs.sleepsTabs = true
        browser.prefs.siteNotifications = true
        browser.prefs.keepsSitesAwake = false
        browser.prefs.awakeSites = []
        mine = []
    }

    override func tearDown() {
        browser.prefs.pageLimit = .off
        browser.prefs.sleepsTabs = true
        browser.prefs.keepsSitesAwake = false
        browser.prefs.awakeSites = []
        for window in [browser!, other!] {
            window.parked = [:]
            Browsers.discard(window)
        }
        browser = nil
        other = nil
        Store.settings.removeObject(forKey: notifying)
        for (key, value) in saved { Store.settings.set(value, forKey: key) }
    }

    // MARK: - which process goes next

    private let now = Date()

    /// A page of a hundred bytes unless said, used `minutes` ago.
    private func open(_ pid: pid_t, _ minutes: Double, bytes: UInt64 = 100, kept: Bool = false) -> PageLimit.Page {
        PageLimit.Page(pid: pid, bytes: bytes, touched: now.addingTimeInterval(-minutes * 60), kept: kept)
    }

    func testTheOneUsedLongestAgoGoesFirst() {
        let pages = [open(1, 20), open(2, 90), open(3, 40)]
        XCTAssertEqual(PageLimit.next(pages, over: 250, now: now), 2)
        XCTAssertEqual(PageLimit.next(pages, over: 250, tried: [2], now: now), 3, "one that wouldn't sleep is passed over")
        XCTAssertNil(PageLimit.next(pages, over: 250, tried: [1, 2, 3], now: now), "each is tried once a pass, so a pass ends")
    }

    func testNothingGoesOnceUnderTheLimit() {
        let pages = [open(1, 20), open(2, 90)]
        XCTAssertNil(PageLimit.next(pages, over: 200, now: now), "at the limit isn't past it")
        XCTAssertEqual(PageLimit.next(pages, over: 199, now: now), 2)
        XCTAssertNil(PageLimit.next([], over: 0, now: now))
    }

    func testAProcessCountsOnceHoweverManyPagesShareIt() {
        let pages = [open(1, 20), open(1, 30), open(1, 40), open(2, 10)]
        XCTAssertNil(PageLimit.next(pages, over: 200, now: now), "two processes of a hundred, not four pages of a hundred")
    }

    func testAPageUsedInTheLastFiveMinutesStays() {
        XCTAssertNil(PageLimit.next([open(1, 4.9)], over: 0, now: now))
        XCTAssertEqual(PageLimit.next([open(1, 5)], over: 0, now: now), 1)
    }

    func testAKeptPageStaysAndDoesNotStopTheRest() {
        let pages = [open(1, 90, bytes: 1000, kept: true), open(2, 20)]
        XCTAssertEqual(PageLimit.next(pages, over: 500, now: now), 2)
        XCTAssertNil(PageLimit.next([pages[0]], over: 500, now: now), "over the limit, with nothing left that may sleep")
    }

    /// Nothing comes back from a process until its last page has gone.
    func testASharedProcessGoesWholeOrNotAtAll() {
        XCTAssertEqual(PageLimit.next([open(1, 90), open(1, 60, kept: true), open(2, 20)], over: 100, now: now), 2,
                       "a page that stays keeps its process: putting the other to sleep would free nothing")
        XCTAssertEqual(PageLimit.next([open(1, 90), open(1, 2), open(2, 20)], over: 100, now: now), 2,
                       "so does one used just now")
        XCTAssertEqual(PageLimit.next([open(1, 90), open(1, 10), open(2, 20)], over: 100, now: now), 2,
                       "a process was last used when its last page was")
    }

    func testTheShareOfThisMacsMemory() {
        XCTAssertNil(PageLimit.off.bytes(of: 16_000))
        XCTAssertEqual(PageLimit.quarter.bytes(of: 16_000), 4_000)
        XCTAssertEqual(PageLimit.half.bytes(of: 16_000), 8_000)
    }

    // MARK: - a pass

    func testTheOldestSleepOverEveryWindowUntilUnder() async throws {
        let front = try await page(in: browser, 0)
        let recent = try await page(in: browser, 10)
        let oldest = try await page(in: other, 90)
        let older = try await page(in: browser, 40)
        let otherFront = try await page(in: other, 0)
        browser.activeID = front.id
        other.activeID = otherFront.id
        limit(350)
        await look()
        XCTAssertTrue(oldest.asleep, "the one used longest ago, in the other window")
        XCTAssertTrue(older.asleep, "then the next, in this one")
        XCTAssertFalse(recent.asleep, "three pages of a hundred are under 350")
        XCTAssertFalse(front.asleep)
        XCTAssertFalse(otherFront.asleep)
    }

    func testATabInASpaceYouArentInSleeps() async throws {
        let front = try await page(in: browser, 0)
        let away = try await page(in: browser, 90, parked: true)
        browser.activeID = front.id
        limit(100)
        await look()
        XCTAssertTrue(away.asleep, "parked in another space, its page holds as much as any")
        XCTAssertFalse(front.asleep)
    }

    /// A page busy for longer than sleepIdle would wait still goes to sleep
    /// once it answers, so the pass waits for it: the next tab gone meanwhile
    /// would have been one too many.
    func testABusyPageIsWaitedFor() async throws {
        let front = try await page(in: browser, 0)
        let slow = try await page(in: browser, 90)
        let next = try await page(in: browser, 40)
        let last = try await page(in: browser, 30)
        browser.activeID = front.id
        limit(350)
        try await block(slow, for: 6)
        await look()
        XCTAssertTrue(slow.asleep, "asleep once it answered")
        XCTAssertFalse(next.asleep, "three pages of a hundred are under 350")
        XCTAssertFalse(last.asleep)
    }

    func testAPageThatNeverAnswersHoldsUpNoLaterPass() async throws {
        let front = try await page(in: browser, 0)
        let stuck = try await page(in: browser, 90)
        let next = try await page(in: browser, 40)
        browser.activeID = front.id
        limit(200)
        try await block(stuck, for: 600)
        await look()
        XCTAssertFalse(stuck.asleep)
        XCTAssertTrue(next.asleep, "given up on after a while, the pass goes on to the one after it")
        let again = await PageLimit.look(weigh: weigh)
        XCTAssertTrue(again, "and the next pass runs")
    }

    /// The clock can be putting the same tab to sleep already. The view is
    /// held here, as WebKit may hold it, so its process stays a moment.
    func testATabTheClockIsPuttingToSleepIsWaitedFor() async throws {
        let front = try await page(in: browser, 0)
        let old = try await page(in: browser, 90)
        let next = try await page(in: browser, 40)
        browser.activeID = front.id
        limit(250)
        let held = old.web
        browser.sleep(old)
        await look()
        XCTAssertTrue(old.asleep)
        XCTAssertFalse(next.asleep, "the first one's memory was on its way back")
        withExtendedLifetime(held) {}
    }

    func testAPinInTheSpaceOnScreenSleepsInItsPlace() async throws {
        let pin = try await page(in: browser, 90)
        let after = try await page(in: browser, 0)
        pin.pin = "P"
        browser.activeID = after.id
        let place = browser.tabs.firstIndex { $0 === pin }
        XCTAssertEqual(browser.awake(because: pin), "pinned", "the clock leaves it alone, as before")
        limit(100)
        await look()
        XCTAssertTrue(pin.asleep)
        XCTAssertEqual(pin.pin, "P")
        XCTAssertEqual(browser.tabs.firstIndex { $0 === pin }, place)
        XCTAssertFalse(pin.showsSleepMoon, "nobody asked for it by hand, so nothing says it's done")
    }

    func testWhatStaysAwake() async throws {
        let shown = try await page(in: browser, 90)
        let shownThere = try await page(in: other, 90)
        let pin = try await page(in: browser, 90, "https://notify.example/inbox")
        let loud = try await page(in: browser, 90)
        let chosen = try await page(in: browser, 90, "https://chosen.example/")
        let recent = try await page(in: browser, 4)
        let paused = try await page(in: browser, 30)
        browser.activeID = shown.id
        other.activeID = shownThere.id
        pin.pin = "N"
        Store.settings.set(true, forKey: notifying)
        loud.noisy = true
        browser.prefs.keepsSitesAwake = true
        browser.prefs.awakeSites = ["chosen.example"]
        paused.lastHeard = Date().addingTimeInterval(-10 * 60)
        limit(1)
        await look()
        XCTAssertFalse(shown.asleep, "on screen")
        XCTAssertFalse(shownThere.asleep, "on screen in another window")
        XCTAssertFalse(pin.asleep, "a pin whose site may send notifications")
        XCTAssertFalse(loud.asleep, "playing sound")
        XCTAssertFalse(chosen.asleep, "a site chosen to stay awake")
        XCTAssertFalse(recent.asleep, "used in the last five minutes")
        XCTAssertTrue(paused.asleep, "a paused player doesn't get Later's two hours here")
    }

    /// A pop-up window's page is on screen for as long as it is open, and its
    /// tabs never slept on their own.
    func testAPopUpWindowsPageStays() async throws {
        let popup = try await page(in: other, 90)
        other.extensionPopup = "some-extension"
        limit(1)
        await look()
        XCTAssertFalse(popup.asleep)
    }

    func testAPageHoldingSomethingTypedIsPassedOver() async throws {
        let front = try await page(in: browser, 0)
        let typed = try await page(in: browser, 90)
        let next = try await page(in: browser, 40)
        let last = try await page(in: browser, 20)
        browser.activeID = front.id
        try await type(in: typed)
        limit(300)
        await look()
        XCTAssertFalse(typed.asleep, "what is typed isn't lost")
        XCTAssertTrue(next.asleep, "the pass goes on to the one after it")
        XCTAssertFalse(last.asleep, "and stops where it would have")
    }

    /// A page and the one a link in it opened share a process: something
    /// typed in either keeps both, or the other would sleep for nothing.
    func testPagesSharingAProcessGoTogether() async throws {
        let front = try await page(in: browser, 0)
        let opener = try await page(in: browser, 90)
        let opened = try await page(in: browser, 40, beside: opener)
        browser.activeID = front.id
        try await type(in: opened)
        limit(1)
        await look()
        XCTAssertFalse(opener.asleep, "asleep alone it would have freed nothing")
        XCTAssertFalse(opened.asleep)

        _ = try await opened.web.evaluateJavaScript("document.querySelector('textarea').value = ''; 1", contentWorld: .page)
        await look()
        XCTAssertTrue(opener.asleep)
        XCTAssertTrue(opened.asleep)
    }

    func testOffDoesNothing() async throws {
        let front = try await page(in: browser, 0)
        let old = try await page(in: browser, 90)
        browser.activeID = front.id
        Store.settings.set(1, forKey: "sleep.limit")
        var asked = 0
        let ran = await PageLimit.look { _ in asked += 1; return 100 << 20 }
        XCTAssertTrue(ran)
        XCTAssertEqual(asked, 0, "off, no process is even asked what it holds")
        XCTAssertFalse(old.asleep)

        limit(1)
        browser.prefs.sleepsTabs = false
        await look()
        XCTAssertFalse(old.asleep, "nor with Sleep tabs on Never")
        browser.prefs.sleepsTabs = true
        await look()
        XCTAssertTrue(old.asleep, "the same tab goes once both are on")
    }

    func testTwoWindowsRunOneCheck() async throws {
        XCTAssertNil(PageLimit.timer, "off, nothing ticks")
        limit(1)
        let timer = try XCTUnwrap(PageLimit.timer)
        browser.watchForSleep()
        other.watchForSleep()
        XCTAssertTrue(PageLimit.timer === timer, "one for the app, not one a window")

        let front = try await page(in: browser, 0)
        let old = try await page(in: browser, 90)
        browser.activeID = front.id
        let passes = [1, 2].map { _ in Task { await PageLimit.look(weigh: weigh) } }
        var ran: [Bool] = []
        for pass in passes { ran.append(await pass.value) }
        XCTAssertEqual(ran.filter { $0 }.count, 1, "a pass still going isn't joined by another")
        XCTAssertTrue(old.asleep)

        browser.prefs.pageLimit = .off
        XCTAssertNil(PageLimit.timer)
        XCTAssertFalse(timer.isValid, "turned off, it stops at once")
    }

    // MARK: - the setting

    func testOffByDefault() {
        XCTAssertEqual(Preferences().pageLimit, .off)
        XCTAssertNil(Store.settings.object(forKey: PageLimit.key), "nothing written for the default")
        XCTAssertNil(PageLimit.allowed)
        browser.prefs.pageLimit = .half
        XCTAssertEqual(Preferences().pageLimit, .half, "kept")
        XCTAssertEqual(PageLimit.allowed, ProcessInfo.processInfo.physicalMemory / 2)
    }

    func testFindable() throws {
        let row = try XCTUnwrap(SettingsIndex.item(PageLimit.key))
        XCTAssertEqual(row.within, "tabs.sleep", "a line of Sleep tabs, not a row of its own")
        XCTAssertEqual(row.group, "memory")
        for words in ["limit memory", "ram", "memory saver"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == PageLimit.key }, words)
        }
        XCTAssertTrue(SettingsIndex.applies(row, browser.prefs))
        browser.prefs.sleepsTabs = false
        XCTAssertFalse(SettingsIndex.applies(row, browser.prefs), "nothing to limit with Sleep tabs on Never")
    }

    // MARK: -

    private func limit(_ megabytes: Int) {
        Store.settings.set(megabytes, forKey: "sleep.limit")
        browser.prefs.pageLimit = .half
    }

    private func look() async { await PageLimit.look(weigh: weigh) }

    /// A hundred megabytes for each page made here, nothing for one an
    /// earlier test left behind.
    private func weigh(_ pid: pid_t) -> UInt64 { mine.contains(pid) ? 100 << 20 : 0 }

    /// A loaded page in a window's row, last looked at `minutes` ago.
    private func page(in window: Browser, _ minutes: Double, _ url: String = "https://plain.example/", beside opener: Tab? = nil,
                      parked: Bool = false) async throws -> Tab {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = opener?.web.configuration.websiteDataStore ?? .nonPersistent()
        // One pool for both, or macOS 26's WebKit refuses with an exception.
        if let opener {
            configuration.processPool = opener.web.configuration.processPool
            configuration.setValue(opener.web, forKey: "relatedWebView")
        }
        let tab = Tab(configuration: configuration)
        tab.setAddressOptimistically(URL(string: url)!)
        _ = tab.web
        window.prepare(tab)
        if parked { window.parked[UUID()] = Parked(tabs: [tab], active: nil) } else { window.insert(tab, at: window.tabs.count) }
        tab.web.loadHTMLString("<title>Loaded</title><textarea></textarea>", baseURL: tab.address)
        for _ in 0..<50 where tab.loading || tab.web.isLoading || tab.web.title != "Loaded" {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(200))
        tab.touch(at: Date().addingTimeInterval(-minutes * 60))
        let pid = try XCTUnwrap(WebProcess.id(of: tab.web))
        XCTAssertEqual(mine.insert(pid).inserted, opener == nil, "a process of its own, or its opener's")
        return tab
    }

    /// The page's scripts kept busy for so many seconds, starting now.
    private func block(_ tab: Tab, for seconds: Int) async throws {
        _ = try await tab.web.evaluateJavaScript(
            "setTimeout(() => { const from = Date.now(); while (Date.now() - from < \(seconds * 1000)) {} }, 0); 1", contentWorld: .page)
        try await Task.sleep(for: .milliseconds(200))
    }

    private func type(in tab: Tab) async throws {
        _ = try await tab.web.evaluateJavaScript(
            "const box = document.querySelector('textarea'); box.focus(); document.execCommand('insertText', false, 'draft'); box.value",
            contentWorld: .page)
        for _ in 0..<20 {
            let held = await withCheckedContinuation { c in tab.unsaved { c.resume(returning: $0) } }
            if held { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("the page never said it held something typed")
    }
}
