import Foundation
import WebKit

// A limit on the memory open pages hold together (#998).
//
// Sleep goes by the clock (see Sleep.swift), and the clock bounds nothing:
// a morning of heavy pages, or a space of pins, which never sleep while it is
// on screen, grew until macOS slowed everything down. With Settings › Tabs ›
// Limit memory of open pages on, Search looks once a minute at what its pages
// hold, over every window, and past the limit puts the tab used longest ago
// to sleep, then the next, until the others fit.
//
// It is one look for the whole app, not one a window, since the memory is one.
// What stays awake is what stays awake for Put to Sleep by hand: what is on
// screen in any window, sound, calls, downloads, anything typed, sites chosen
// to stay awake, pins whose site may notify. And a tab used in the last five
// minutes, so going back and forth never waits for a page. So this is no hard
// cap: a page on screen can hold more than the limit by itself.
//
// Pages can share a process, a link's with the page it was opened from, and
// macOS gets nothing back until the last of them goes. So it is processes
// that are counted and let go, whole or not at all.
//
// Counted by the page each tab shows. A tab gone on to another site can keep
// the page before it in a process of its own, for Back, and WebKit doesn't
// say which: that one isn't counted until its tab sleeps, and then both go.

/// How much of this Mac's memory open pages may hold, as chosen in Settings.
/// A share rather than a number: what is a lot depends on the Mac.
enum PageLimit: String, CaseIterable, Identifiable {
    case off, quarter, half

    nonisolated static let key = "tabs.sleep.limit"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .quarter: return "A quarter of this Mac\u{2019}s memory"
        case .half: return "Half of this Mac\u{2019}s memory"
        }
    }

    /// The share of `memory`, nil when there is no limit.
    nonisolated func bytes(of memory: UInt64) -> UInt64? {
        switch self {
        case .off: return nil
        case .quarter: return memory / 4
        case .half: return memory / 2
        }
    }

    /// The one chosen, Off until someone chooses.
    nonisolated static var chosen: PageLimit {
        Store.settings.string(forKey: key).flatMap(PageLimit.init) ?? .off
    }

    // MARK: - which process goes next

    /// An open page, as the limit sees it: its process, what that holds, when
    /// the page was last looked at, and whether something keeps it awake.
    struct Page {
        let pid: pid_t
        let bytes: UInt64
        let touched: Date
        let kept: Bool
    }

    /// Looked at within this long, a page stays whatever the total.
    nonisolated static let recent: TimeInterval = 5 * 60

    /// The process to let go of next: the one used longest ago of those whose
    /// every page may sleep. Nil once the pages fit in `limit`, or when none
    /// is left that may go. `tried`: those this pass has asked already.
    nonisolated static func next(_ pages: [Page], over limit: UInt64, tried: Set<pid_t> = [], now: Date = Date()) -> pid_t? {
        let processes = Dictionary(grouping: pages, by: \.pid)
        guard processes.values.reduce(0, { $0 + ($1.first?.bytes ?? 0) }) > limit else { return nil }
        // Used when the last of its pages was.
        let used = processes
            .filter { pid, pages in !tried.contains(pid) && !pages.contains(where: \.kept) }
            .compactMapValues { $0.map(\.touched).max() }
            .filter { now.timeIntervalSince($0.value) >= recent }
        return used.min { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }
}

// MARK: - the look

@MainActor
extension PageLimit {
    /// The one timer, there only while there is a limit.
    private(set) static var timer: Timer?
    /// A pass still going: each sleep takes a moment, and a slow page more.
    private static var looking = false

    /// The timer started or stopped, as Settings says now: called at launch,
    /// by each window, and when the choice changes.
    static func follow() {
        guard chosen != .off else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        let made = Timer(timeInterval: 60, repeats: true) { _ in
            Task { @MainActor in await look() }
        }
        made.tolerance = 15
        RunLoop.main.add(made, forMode: .common)
        timer = made
    }

    /// What open pages may hold now, nil for no limit; `sleep.limit`, in
    /// megabytes, stands in for the share chosen, for the bench and the tests.
    static var allowed: UInt64? {
        guard Shared.prefs.sleepsTabs, let share = chosen.bytes(of: ProcessInfo.processInfo.physicalMemory) else { return nil }
        let set = Store.settings.integer(forKey: "sleep.limit")
        return set > 0 ? UInt64(set) << 20 : share
    }

    /// One pass: while the pages hold more than the limit, the process used
    /// longest ago is let go, and the rest are measured again. Each is asked
    /// once, so a pass ends even when what stays awake is over by itself.
    /// False when another was still going.
    @discardableResult
    static func look(weigh: @MainActor (pid_t) -> UInt64 = { WebProcess.usage($0)?.ri_phys_footprint ?? 0 }) async -> Bool {
        guard !looking else { return false }
        looking = true
        defer { looking = false }
        var tried: Set<pid_t> = []
        // Read each time round: Settings may have changed meanwhile.
        while let allowed {
            guard let pid = next(open(weigh), over: allowed, tried: tried) else { break }
            tried.insert(pid)
            guard await sleep(pid) else { continue }
            // Its process ends a moment after its page goes, or two seconds
            // on when something still holds the view (Web.heldGrace). Measured
            // before that it still counts, and one tab more would sleep.
            for _ in 0..<30 where WebProcess.usage(pid) != nil { try? await Task.sleep(for: .milliseconds(100)) }
        }
        return true
    }

    /// Every page view open, small windows' and peeks' too. Only a tab of a
    /// window's rows may sleep; what isn't one keeps its process.
    private static func open(_ weigh: @MainActor (pid_t) -> UInt64) -> [Page] {
        let tabs = self.tabs
        return Web.pages.allObjects.compactMap { web in
            guard let pid = WebProcess.id(of: web) else { return nil }
            guard let (browser, tab) = tabs[ObjectIdentifier(web)] else {
                return Page(pid: pid, bytes: weigh(pid), touched: .distantFuture, kept: true)
            }
            return Page(pid: pid, bytes: weigh(pid), touched: tab.touched, kept: browser.awake(because: tab, byHand: true) != nil)
        }
    }

    /// The tabs holding a page, in every window and space, by its view. Not a
    /// pop-up window's: those never slept on their own.
    private static var tabs: [ObjectIdentifier: (browser: Browser, tab: Tab)] {
        var found: [ObjectIdentifier: (browser: Browser, tab: Tab)] = [:]
        for browser in Browsers.all where !browser.isPopup {
            for tab in browser.tabs + browser.parkedTabs {
                if let web = tab.built { found[ObjectIdentifier(web)] = (browser, tab) }
            }
        }
        return found
    }

    /// Every tab of a process put to sleep, the one used longest ago first;
    /// false as soon as one stays awake.
    private static func sleep(_ pid: pid_t) async -> Bool {
        let going = tabs.values
            .filter { $0.tab.built.flatMap(WebProcess.id) == pid }
            .sorted { $0.tab.touched < $1.tab.touched }
        // Something typed in one keeps them all, so that is asked before the
        // first goes: asleep beside it, the others would have freed nothing.
        if going.count > 1 {
            for (browser, tab) in going where !browser.savesByItself(tab) {
                guard await answer({ tab.unsaved($0) }) == false else { return false }
            }
        }
        for (browser, tab) in going {
            // Looked at since it was chosen: not left long enough any more.
            guard Date().timeIntervalSince(tab.touched) >= recent else { return false }
            // Longer than for a question: given up on too soon, a slow page
            // still slept once it answered, and by then the next one had too.
            _ = await answer(within: 15) { browser.sleep(tab, byHand: true, quiet: true, done: $0) }
            // The tab rather than the answer: the clock may have been putting
            // it to sleep already, and then the answer says something else.
            guard tab.asleep else { return false }
        }
        return true
    }

    /// What `ask` is answered, nil once a page has said nothing for `seconds`,
    /// so one that never answers doesn't hold up the rest for good.
    private static func answer<T>(within seconds: TimeInterval = 3, _ ask: (@escaping (T) -> Void) -> Void) async -> T? {
        await withCheckedContinuation { done in
            var said = false
            let once: (T?) -> Void = { answer in
                guard !said else { return }
                said = true
                done.resume(returning: answer)
            }
            ask { once($0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { once(nil) }
        }
    }
}
