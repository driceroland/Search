import AppKit
import EventKit

// The next meeting on a pinned calendar site's square, as Arc's favourites
// did: "5m" in the last 15 minutes before it, "now" while it runs (#2711).
// Off unless turned on in Settings › Spaces & Pins, which is when macOS asks
// whether Search may read Calendars.
//
// The events come from the Mac's Calendar, which already holds the Google,
// Exchange and iCloud accounts, never from the calendar page itself. They
// are read only to draw that badge: the next one is held in memory while
// Search runs, and nothing of them is stored or sent anywhere.

enum Meetings {
    /// One event as the badge needs it, copied off EventKit's object so it
    /// can leave the queue that read it.
    struct Event: Equatable {
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        let declined: Bool
        let cancelled: Bool
        let free: Bool
        /// From a birthdays or subscribed calendar: nothing to join.
        let feed: Bool
        /// Its calendar's identifier, for the calendars you chose to leave out.
        let calendar: String
    }

    /// One of the Mac's calendars, for choosing which count: its colour as
    /// sRGB parts, so the list draws the dot Calendar does.
    struct CalendarInfo: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let account: String
        let red: Double
        let green: Double
        let blue: Double
    }

    /// What a calendar pin shows: "5m" or "now" on the square, "Team sync,
    /// in 5 min" for the tooltip and VoiceOver.
    struct Next: Equatable {
        let badge: String
        let label: String
        let running: Bool
    }

    static let ahead: TimeInterval = 15 * 60
    /// A long block says "now" this long at most, then gives way.
    static let nowCap: TimeInterval = 2 * 60 * 60

    /// The soonest timed event starting within `ahead`; else the running one
    /// that started last. An upcoming call is what you can act on, and an
    /// all-afternoon block must not hide it. Events on a calendar in
    /// `skipping` don't count: a work pin need not show a family dinner.
    static func next(in events: [Event], now: Date, skipping: Set<String> = []) -> Next? {
        let kept = events.filter {
            !$0.allDay && !$0.declined && !$0.cancelled && !$0.free && !$0.feed && !skipping.contains($0.calendar)
        }
        func title(_ event: Event) -> String {
            let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? "Event" : title
        }
        if let soon = kept.filter({ $0.start > now && $0.start.timeIntervalSince(now) <= ahead }).min(by: { $0.start < $1.start }) {
            // Rounded up: 20 seconds to go still reads "1m", never "0m".
            let minutes = Int((soon.start.timeIntervalSince(now) / 60).rounded(.up))
            return Next(badge: "\(minutes)m", label: "\(title(soon)), in \(minutes) min", running: false)
        }
        if let running = kept.filter({ $0.start <= now && now < min($0.end, $0.start + nowCap) }).max(by: { $0.start < $1.start }) {
            return Next(badge: "now", label: "\(title(running)), now", running: true)
        }
        return nil
    }

    /// A calendar site, by the address the pin goes home to: the sites
    /// issue #2711 names, Outlook only on its calendar, not its mail.
    static func isCalendar(_ url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased() else { return false }
        switch host {
        case "calendar.google.com", "calendar.notion.so", "calendar.notion.com": return true
        case "outlook.live.com", "outlook.office.com", "outlook.office365.com": return url.path == "/calendar" || url.path.hasPrefix("/calendar/")
        default: return false
        }
    }

    /// Whether `tab` is a pin a meeting may be said on: the setting on, a
    /// calendar site, and nothing private about the tab or its window.
    @MainActor static func shows(on tab: Tab, in browser: Browser) -> Bool {
        browser.prefs.showsMeetingCountdown && !browser.privateWindow && !tab.shy && isCalendar(tab.home)
    }
}

/// Where the clock reads from: the Mac's Calendar, or a test's made-up events.
protocol MeetingSource: AnyObject, Sendable {
    var holdsStore: Bool { get }
    func drop()
    func read(around now: Date, _ done: @escaping @Sendable ([Meetings.Event]?) -> Void)
    func calendars(_ done: @escaping @Sendable ([Meetings.CalendarInfo]) -> Void)
}

/// One calendar square on screen (MeetingBadge). The clock keeps these
/// weakly, so one that goes without saying so doesn't hold it running.
@MainActor
final class MeetingViewer {
    nonisolated init() {}
}

/// Keeps `next` current while the setting is on and a calendar square is
/// there to show it: on a minute's tick, when
/// Calendar's events change, after the Mac wakes or its clock is set, and
/// when Search comes forward (access may have been granted in System
/// Settings meanwhile).
@MainActor
final class MeetingClock: ObservableObject {
    static let shared = MeetingClock()

    @Published private(set) var next: Meetings.Next?

    /// The calendars left out (Settings › Choose…); every other one counts,
    /// one added later too.
    var skipped: Set<String> = [] {
        didSet { if on && skipped != oldValue { refresh() } }
    }

    private let reader: any MeetingSource
    /// How long after the last square goes the clock stops: a change of
    /// space takes the squares away and makes them again.
    private let grace: TimeInterval
    /// The setting.
    private var enabled = false
    /// Running: the setting on, and a square to show it.
    private var on = false
    private let viewers = NSHashTable<MeetingViewer>.weakObjects()
    private var watches: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var tick: Timer?
    private var settle: DispatchWorkItem?

    /// Creates no store and watches nothing: that waits for `run(true)` and a square.
    init(reader: any MeetingSource = MeetingReader(), grace: TimeInterval = 1) {
        self.reader = reader
        self.grace = grace
    }

    deinit {
        tick?.invalidate()
        settle?.cancel()
        for watch in watches { watch.center.removeObserver(watch.token) }
    }

    /// Restricted counts as not allowed, as denied does.
    static var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// macOS's question, the first time; the answer it gave, after. A store
    /// of its own, thrown away, so `run(true)` starts on a fresh one that
    /// sees the access just granted.
    func ask() async -> Bool {
        if Self.allowed { return true }
        return await Task.detached(priority: .userInitiated) {
            (try? await EKEventStore().requestFullAccessToEvents()) ?? false
        }.value
    }

    /// The setting turned on or off.
    func run(_ enabled: Bool) {
        self.enabled = enabled
        settleOn()
    }

    /// A calendar square came.
    func watch(_ viewer: MeetingViewer) {
        viewers.add(viewer)
        settleOn()
    }

    /// A calendar square went.
    func leave(_ viewer: MeetingViewer) {
        viewers.remove(viewer)
        guard on, viewers.allObjects.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + grace) { [weak self] in
            MainActor.assumeIsolated { self?.settleOn() }
        }
    }

    /// Starts or stops, whichever the setting and the squares ask for.
    private func settleOn() {
        let wanted = enabled && !viewers.allObjects.isEmpty
        guard wanted != on else { return }
        on = wanted
        guard wanted else {
            stop()
            reader.drop()
            if next != nil { next = nil }
            return
        }
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        // Calendar sends a burst of these while it syncs: one read after it settles.
        watch(center, .EKEventStoreChanged) { $0.settleThenRefresh() }
        watch(workspace, NSWorkspace.didWakeNotification) { $0.restart() }
        watch(center, .NSSystemClockDidChange) { $0.restart() }
        watch(center, NSApplication.didBecomeActiveNotification) { $0.refresh() }
        restart()
    }

    var holdsStore: Bool { reader.holdsStore }

    /// The Mac's event calendars to choose from, by account then name;
    /// none without access. Never asks: the switch does that.
    func calendars() async -> [Meetings.CalendarInfo] {
        guard Self.allowed else { return [] }
        return await withCheckedContinuation { done in
            reader.calendars { done.resume(returning: $0) }
        }
    }
    var watching: Bool { !watches.isEmpty || tick != nil }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name, _ act: @escaping (MeetingClock) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                act(self)
            }
        }
        watches.append((center, token))
    }

    private func stop() {
        for watch in watches { watch.center.removeObserver(watch.token) }
        watches = []
        tick?.invalidate()
        tick = nil
        settle?.cancel()
        settle = nil
    }

    /// Reads now, and ticks on each minute from here: a countdown that
    /// changes half a minute late reads wrong. Again after a wake or a new
    /// clock, when the old tick no longer falls on the minute.
    private func restart() {
        tick?.invalidate()
        let now = Date()
        // Just past the minute, so a meeting starting on it already reads "now".
        let first = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60.5)
        let timer = Timer(fire: first, interval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        tick = timer
        refresh()
    }

    private func settleThenRefresh() {
        settle?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
        settle = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: item)
    }

    private func refresh() {
        // A square gone without a word (its window closed) stops it here.
        settleOn()
        guard on else { return }
        reader.read(around: Date()) { [weak self] events in
            Task { @MainActor in
                guard let self, self.on else { return }
                let next = events.flatMap { Meetings.next(in: $0, now: Date(), skipping: self.skipped) }
                // Every pin square on a calendar redraws on a change: none if none.
                if next != self.next { self.next = next }
            }
        }
    }
}

/// The calendar store and the one queue it is used on. EventKit answers
/// from another process, and the main thread must not wait on it. No store
/// while access is missing; a fresh one once it is back.
private final class MeetingReader: MeetingSource, @unchecked Sendable {
    // Unchecked: `store` is only ever touched on `queue`.
    private let queue = DispatchQueue(label: "com.officecommun.search.meetings", qos: .utility)
    private var store: EKEventStore?

    var holdsStore: Bool { queue.sync { store != nil } }

    func drop() { queue.async { self.store = nil } }

    /// The events from `nowCap` back (older ones can't show "now") to 15 minutes
    /// on; nil without access.
    func read(around now: Date, _ done: @escaping @Sendable ([Meetings.Event]?) -> Void) {
        queue.async {
            guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
                self.store = nil
                done(nil)
                return
            }
            let store = self.store ?? EKEventStore()
            self.store = store
            let span = store.predicateForEvents(withStart: now - Meetings.nowCap, end: now + Meetings.ahead, calendars: nil)
            done(store.events(matching: span).compactMap(Self.event))
        }
    }

    private static func event(_ event: EKEvent) -> Meetings.Event? {
        // Bridged as implicitly unwrapped: checked, never trusted.
        guard let start = event.startDate as Date?, let end = event.endDate as Date? else { return nil }
        let type = event.calendar?.type
        return Meetings.Event(
            title: event.title ?? "",
            start: start,
            end: end,
            allDay: event.isAllDay,
            declined: event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false,
            cancelled: event.status == .canceled,
            free: event.availability == .free,
            // Subscribed feeds (sports, holidays) would sit at "now"; a work ICS feed's meetings are skipped too.
            feed: type == .birthday || type == .subscription,
            calendar: event.calendar?.calendarIdentifier ?? ""
        )
    }

    /// Read on the queue like the events. While the clock is off there is
    /// no store to borrow, so one is made for this read and let go.
    func calendars(_ done: @escaping @Sendable ([Meetings.CalendarInfo]) -> Void) {
        queue.async {
            guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return done([]) }
            let store = self.store ?? EKEventStore()
            let srgb = CGColorSpace(name: CGColorSpace.sRGB)
            let list = store.calendars(for: .event)
                // Birthdays and subscribed feeds never count, so there is nothing to choose.
                .filter { $0.type != .birthday && $0.type != .subscription }
                .map { calendar -> Meetings.CalendarInfo in
                    // Grey when a calendar has no colour or it won't convert.
                    var rgb: [Double] = [0.5, 0.5, 0.5]
                    if let srgb, let parts = calendar.cgColor?.converted(to: srgb, intent: .defaultIntent, options: nil)?.components,
                       parts.count >= 3 {
                        rgb = parts.prefix(3).map(Double.init)
                    }
                    return Meetings.CalendarInfo(id: calendar.calendarIdentifier, title: calendar.title,
                                                 account: calendar.source?.title ?? "", red: rgb[0], green: rgb[1], blue: rgb[2])
                }
                .sorted {
                    let account = $0.account.localizedStandardCompare($1.account)
                    return account == .orderedSame
                        ? $0.title.localizedStandardCompare($1.title) == .orderedAscending
                        : account == .orderedAscending
                }
            done(list)
        }
    }
}
