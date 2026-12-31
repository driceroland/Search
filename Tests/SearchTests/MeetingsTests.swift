import EventKit
import SwiftUI
import XCTest
@testable import Search

/// The meeting countdown on a calendar pin (#2711): which event is "next",
/// how it reads, which sites count as calendars, and that the clock
/// runs only while it is on with a square to show it. Made-up events only:
/// the Mac's Calendar is never read or asked for.
final class MeetingsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let now = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func event(title: String = "Team sync", start: TimeInterval, length: TimeInterval = 30 * 60,
                       allDay: Bool = false, declined: Bool = false, cancelled: Bool = false,
                       free: Bool = false, feed: Bool = false, calendar: String = "work") -> Meetings.Event {
        Meetings.Event(title: title, start: now + start, end: now + start + length, allDay: allDay,
                       declined: declined, cancelled: cancelled, free: free, feed: feed, calendar: calendar)
    }

    private func next(_ events: [Meetings.Event]) -> Meetings.Next? {
        Meetings.next(in: events, now: now)
    }

    // MARK: next(in:now:)

    func testNoEventsIsNil() {
        XCTAssertNil(next([]))
    }

    func testEachExcludedKindIsDropped() {
        XCTAssertNil(next([event(start: 5 * 60, allDay: true)]))
        XCTAssertNil(next([event(start: 5 * 60, declined: true)]))
        XCTAssertNil(next([event(start: 5 * 60, cancelled: true)]))
        XCTAssertNil(next([event(start: 5 * 60, free: true)]))
        XCTAssertNil(next([event(start: 5 * 60, feed: true)]))
        // Running ones are dropped the same way.
        XCTAssertNil(next([event(start: -60, declined: true)]))
        XCTAssertNil(next([event(start: -60, allDay: true)]))
    }

    func testDroppedEventDoesNotHideAKeptOne() {
        let result = next([event(title: "Skip", start: 60, declined: true), event(title: "Keep", start: 5 * 60)])
        XCTAssertEqual(result?.label, "Keep, in 5 min")
    }

    func testSixteenMinutesAheadIsNil() {
        XCTAssertNil(next([event(start: 16 * 60)]))
    }

    func testFifteenMinutesAheadReadsFifteen() {
        XCTAssertEqual(next([event(start: 15 * 60)]),
                       Meetings.Next(badge: "15m", label: "Team sync, in 15 min", running: false))
    }

    func testRoundsUp() {
        XCTAssertEqual(next([event(start: 4 * 60 + 30)])?.badge, "5m")
        XCTAssertEqual(next([event(start: 20)])?.badge, "1m")
        XCTAssertEqual(next([event(start: 60)])?.badge, "1m")
    }

    func testRunningReadsNow() {
        XCTAssertEqual(next([event(start: -10 * 60)]),
                       Meetings.Next(badge: "now", label: "Team sync, now", running: true))
    }

    func testStartingThisInstantIsRunning() {
        XCTAssertEqual(next([event(start: 0)])?.running, true)
    }

    func testEndedEventIsNil() {
        XCTAssertNil(next([event(start: -40 * 60, length: 30 * 60)]))
        XCTAssertNil(next([event(start: -30 * 60, length: 30 * 60)]))
    }

    func testNowIsCappedTwoHoursAfterStart() {
        let long = 6 * 60 * 60.0
        XCTAssertEqual(next([event(start: -(2 * 60 * 60 - 1), length: long)])?.badge, "now")
        XCTAssertNil(next([event(start: -(2 * 60 * 60), length: long)]))
        XCTAssertNil(next([event(start: -(2 * 60 * 60 + 1), length: long)]))
    }

    func testUpcomingBeatsRunning() {
        let result = next([event(title: "Block", start: -60 * 60, length: 4 * 60 * 60),
                           event(title: "Call", start: 10 * 60)])
        XCTAssertEqual(result, Meetings.Next(badge: "10m", label: "Call, in 10 min", running: false))
    }

    func testSoonestUpcomingWins() {
        let result = next([event(title: "Later", start: 12 * 60), event(title: "Sooner", start: 3 * 60)])
        XCTAssertEqual(result?.label, "Sooner, in 3 min")
    }

    func testRunningThatStartedLastWins() {
        let result = next([event(title: "Older", start: -50 * 60, length: 90 * 60),
                           event(title: "Newer", start: -5 * 60)])
        XCTAssertEqual(result?.label, "Newer, now")
    }

    func testLabels() {
        XCTAssertEqual(next([event(title: "Standup", start: 5 * 60)])?.label, "Standup, in 5 min")
        XCTAssertEqual(next([event(title: "Standup", start: -60)])?.label, "Standup, now")
    }

    func testEmptyTitleReadsEvent() {
        XCTAssertEqual(next([event(title: "", start: 5 * 60)])?.label, "Event, in 5 min")
        XCTAssertEqual(next([event(title: "  \n ", start: -60)])?.label, "Event, now")
    }

    func testTitleIsTrimmed() {
        XCTAssertEqual(next([event(title: "  Review \n", start: 5 * 60)])?.label, "Review, in 5 min")
    }

    // MARK: skipping calendars

    func testSkippingOneCalendarKeepsAnothersEvent() {
        let events = [event(title: "Dinner", start: 2 * 60, calendar: "family"),
                      event(title: "Standup", start: 10 * 60, calendar: "work")]
        XCTAssertEqual(Meetings.next(in: events, now: now, skipping: ["family"])?.label, "Standup, in 10 min")
    }

    func testSkippingEveryCalendarIsNil() {
        let events = [event(start: 2 * 60, calendar: "family"), event(start: 10 * 60, calendar: "work")]
        XCTAssertNil(Meetings.next(in: events, now: now, skipping: ["family", "work"]))
    }

    func testEmptySkipSetChangesNothing() {
        let events = [event(title: "Dinner", start: 2 * 60, calendar: "family"),
                      event(title: "Standup", start: 10 * 60, calendar: "work")]
        XCTAssertEqual(Meetings.next(in: events, now: now, skipping: []), Meetings.next(in: events, now: now))
        XCTAssertEqual(Meetings.next(in: events, now: now)?.label, "Dinner, in 2 min")
    }

    // MARK: isCalendar

    private func calendar(_ string: String?) -> Bool {
        Meetings.isCalendar(string.flatMap { URL(string: $0) })
    }

    func testCalendarSitesMatch() {
        XCTAssertTrue(calendar("https://calendar.google.com"))
        XCTAssertTrue(calendar("https://calendar.google.com/calendar/u/0/r"))
        XCTAssertTrue(calendar("https://CALENDAR.Google.com/"))
        XCTAssertTrue(calendar("https://calendar.notion.so/"))
        XCTAssertTrue(calendar("https://calendar.notion.com/"))
        XCTAssertTrue(calendar("https://outlook.live.com/calendar/0/view/week"))
        XCTAssertTrue(calendar("https://outlook.office.com/calendar"))
        XCTAssertTrue(calendar("https://outlook.office365.com/calendar/view/day"))
    }

    func testOutlookMailIsNotACalendar() {
        XCTAssertFalse(calendar("https://outlook.live.com/mail/0/"))
        XCTAssertFalse(calendar("https://outlook.office.com/"))
        XCTAssertFalse(calendar("https://outlook.office.com/mail"))
    }

    func testLookalikeHostsAndPathsDoNotMatch() {
        XCTAssertFalse(calendar("https://calendar.google.com.evil.com/"))
        XCTAssertFalse(calendar("https://evil.com/calendar.google.com"))
        XCTAssertFalse(calendar("https://evil.com/calendar.notion.so/"))
        XCTAssertFalse(calendar("https://calendar.notion.com.evil.com/"))
        XCTAssertFalse(calendar("https://notcalendar.google.com/"))
        XCTAssertFalse(calendar("https://google.com/calendar"))
        XCTAssertFalse(calendar("https://www.notion.so/"))
        XCTAssertFalse(calendar("https://evil.com/?u=outlook.live.com/calendar"))
        XCTAssertFalse(calendar("https://outlook.live.com.evil.com/calendar"))
    }

    func testNoURLIsNotACalendar() {
        XCTAssertFalse(Meetings.isCalendar(nil))
        XCTAssertFalse(calendar("about:blank"))
        XCTAssertFalse(calendar("file:///calendar"))
    }

    func testOnlyAWebAddressIsACalendar() {
        XCTAssertFalse(calendar("ftp://calendar.google.com/"))
        XCTAssertFalse(calendar("chrome-extension://calendar.google.com/"))
        XCTAssertFalse(calendar("https://calendar.google.com@evil.com/"))
        XCTAssertFalse(calendar("https://outlook.live.com/calendarfake"))
        XCTAssertTrue(calendar("https://outlook.live.com/calendar/"))
    }

    // MARK: MeetingClock

    /// Made-up events in place of the Mac's Calendar.
    private final class Made: MeetingSource, @unchecked Sendable {
        var events: [Meetings.Event] = []
        var reads = 0
        var holdsStore = false
        func drop() { holdsStore = false }
        func read(around now: Date, _ done: @escaping @Sendable ([Meetings.Event]?) -> Void) {
            reads += 1
            holdsStore = true
            done(events)
        }
        func calendars(_ done: @escaping @Sendable ([Meetings.CalendarInfo]) -> Void) { done([]) }
    }

    private func made() -> Made {
        let made = Made()
        made.events = [Meetings.Event(title: "Made up", start: Date() - 60, end: Date() + 3600, allDay: false, declined: false,
                                      cancelled: false, free: false, feed: false, calendar: "work")]
        return made
    }

    @MainActor
    private func settle(_ seconds: TimeInterval = 0.1) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    @MainActor
    func testClockTurnedOffHoldsNothing() {
        let clock = MeetingClock()
        XCTAssertFalse(clock.holdsStore)
        XCTAssertFalse(clock.watching)
        XCTAssertNil(clock.next)
        clock.run(false)
        XCTAssertFalse(clock.holdsStore)
        XCTAssertFalse(clock.watching)
        XCTAssertNil(clock.next)
    }

    @MainActor
    func testReadsOnlyWithTheSettingOnAndASquareThere() async throws {
        let source = made()
        let clock = MeetingClock(reader: source, grace: 0.05)
        let square = MeetingViewer()
        clock.run(true)
        XCTAssertFalse(clock.watching, "on, but no calendar is pinned")
        XCTAssertEqual(source.reads, 0)
        clock.run(false)
        clock.watch(square)
        XCTAssertFalse(clock.watching, "a calendar pin, but off")
        XCTAssertEqual(source.reads, 0)
        clock.run(true)
        XCTAssertTrue(clock.watching)
        try await settle()
        XCTAssertEqual(clock.next?.label, "Made up, now")
    }

    @MainActor
    func testTurnedOffAfterOnLetsGoOfEverything() async throws {
        let source = made()
        let clock = MeetingClock(reader: source, grace: 0.05)
        let square = MeetingViewer()
        clock.watch(square)
        clock.run(true)
        try await settle()
        XCTAssertNotNil(clock.next)
        XCTAssertTrue(clock.holdsStore)
        clock.run(false)
        XCTAssertFalse(clock.watching)
        XCTAssertFalse(clock.holdsStore)
        XCTAssertNil(clock.next)
        let reads = source.reads
        NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil)
        try await settle(1.2)
        XCTAssertEqual(source.reads, reads, "nothing is heard while off")
    }

    @MainActor
    func testTheLastSquareGoneStopsIt() async throws {
        let source = made()
        let clock = MeetingClock(reader: source, grace: 0.05)
        let first = MeetingViewer(), second = MeetingViewer()
        clock.watch(first)
        clock.watch(second)
        clock.run(true)
        clock.leave(first)
        try await settle()
        XCTAssertTrue(clock.watching, "one is still there")
        clock.leave(second)
        clock.watch(first)
        try await settle()
        XCTAssertTrue(clock.watching, "a square made again at once keeps it going")
        clock.leave(first)
        try await settle()
        XCTAssertFalse(clock.watching)
        XCTAssertFalse(clock.holdsStore)
        XCTAssertNil(clock.next)
    }

    @MainActor
    func testABurstOfChangesIsOneRead() async throws {
        let source = made()
        let clock = MeetingClock(reader: source, grace: 0.05)
        let square = MeetingViewer()
        clock.watch(square)
        clock.run(true)
        try await settle()
        let before = source.reads
        for _ in 0..<20 { NotificationCenter.default.post(name: .EKEventStoreChanged, object: nil) }
        try await settle(1.3)
        // One for the burst; a minute turning meanwhile may add its own.
        XCTAssertGreaterThan(source.reads, before)
        XCTAssertLessThanOrEqual(source.reads, before + 2)
        withExtendedLifetime(square) {}
    }

    /// The badge itself says it is there, and that it went.
    @MainActor
    func testTheBadgeRunsTheClockWhileItIsDrawn() async throws {
        let source = made()
        let clock = MeetingClock(reader: source, grace: 0.05)
        clock.run(true)
        let host = NSHostingView(rootView: AnyView(Color.clear.frame(width: 34, height: 34)
            .modifier(MeetingBadge(clock: clock, fits: true, unread: nil, icon: 16, ring: nil))))
        host.frame = NSRect(x: 0, y: 0, width: 34, height: 34)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await settle(0.3)
        XCTAssertTrue(clock.watching)
        host.rootView = AnyView(Color.clear)
        host.layoutSubtreeIfNeeded()
        try await settle(0.3)
        XCTAssertFalse(clock.watching)
    }

    // MARK: Where the choice goes

    /// Neither another Mac nor a settings file can turn it on.
    @MainActor
    func testTheChoiceStaysOnThisMac() throws {
        let prefs = Preferences()
        XCTAssertFalse(prefs.showsMeetingCountdown, "off unless turned on")
        defer { ["pins.meetings", "pins.meetings.skip"].forEach(Store.settings.removeObject) }
        prefs.skippedMeetingCalendars = ["made-up-calendar"]
        prefs.showsMeetingCountdown = true
        XCTAssertFalse(MeetingClock.shared.watching, "no square, nothing runs")
        XCTAssertFalse(MeetingClock.shared.holdsStore)
        XCTAssertFalse(SyncSettings.known.contains { $0.hasPrefix("pins.meetings") })
        XCTAssertFalse(SyncSettings.items(prefs).keys.contains { $0.contains("meetings") })
        let layout = String(decoding: try JSONEncoder().encode(SettingsTransfer.Layout.capture(prefs)), as: UTF8.self)
        XCTAssertFalse(layout.localizedCaseInsensitiveContains("meeting"))
        XCTAssertFalse(layout.contains("made-up-calendar"))
        prefs.showsMeetingCountdown = false
    }
}
