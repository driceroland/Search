import AppKit
import Combine
import Foundation
import XCTest
@testable import Search

/// History clearing removes visits and archived tabs at or after the
/// cutoff while keeping older visits intact (#1835).
@MainActor
final class ClearHistorySpanTests: XCTestCase {
    private var browsers: [Browser] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testRangeDeletionPublishesOnceAndKeepsOlderPagesOnTheSameHost() throws {
        let history = History(file: "history-range-\(UUID()).json")
        defer { history.retire() }
        history.settleLoad()
        let cutoff = Date()
        let old = try XCTUnwrap(URL(string: "https://kept.example/old"))
        history.take(old, title: "Old", count: 1, last: cutoff.addingTimeInterval(-1))
        for host in ["kept", "other", "third"] {
            let url = try XCTUnwrap(URL(string: "https://\(host).example/new"))
            history.take(url, title: "New", count: 1, last: cutoff)
        }
        _ = history.recent()
        var updates = 0
        let subscription = history.objectWillChange.sink { updates += 1 }
        defer { subscription.cancel() }
        history.forget(since: cutoff)
        XCTAssertEqual(updates, 1)
        XCTAssertEqual(history.everything().map(\.url), [old])
        XCTAssertEqual(history.recent().map(\.url), [old])
        history.forget(since: cutoff)
        XCTAssertEqual(updates, 1)
    }

    override func tearDown() async throws {
        for browser in browsers {
            browser.clearHistory()
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        browsers.removeAll()
        try await super.tearDown()
    }

    func testClearHistoryRangesRemoveOnlyMatchingVisitsAndArchivedTabs() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.clearHistory()

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // Fixed reference point: 2026-11-30 15:00:00 UTC.
        let now = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 11,
            day: 30,
            hour: 15,
            minute: 0
        )))

        let thirtyMinAgo = now.addingTimeInterval(-1800) // 14:30 today (inside last hour)
        let earlierToday = now.addingTimeInterval(-3 * 3600) // 12:00 today (outside last hour, inside today)
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 11,
            day: 29,
            hour: 18,
            minute: 0
        )))
        let threeDaysAgo = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 11,
            day: 27,
            hour: 10,
            minute: 0
        )))

        let recentURL = URL(string: "https://recent.example/")!
        let todayURL = URL(string: "https://today.example/")!
        let yesterdayURL = URL(string: "https://yesterday.example/")!
        let olderURL = URL(string: "https://older.example/")!

        browser.history.record(olderURL, title: "Older", at: threeDaysAgo)
        browser.history.record(yesterdayURL, title: "Yesterday", at: yesterday)
        browser.history.record(todayURL, title: "Today", at: earlierToday)
        browser.history.record(recentURL, title: "Recent", at: thirtyMinAgo)

        browser.archive.add(olderURL, title: "Older", at: threeDaysAgo)
        browser.archive.add(yesterdayURL, title: "Yesterday", at: yesterday)
        browser.archive.add(todayURL, title: "Today", at: earlierToday)
        browser.archive.add(recentURL, title: "Recent", at: thirtyMinAgo)

        XCTAssertEqual(browser.history.everything().count, 4)

        // 1. Clear "The last hour" — only 14:30 goes.
        browser.clearHistory(span: .lastHour, now: now, calendar: calendar)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [todayURL, yesterdayURL, olderURL])
        XCTAssertEqual(Set(browser.archive.listed(now: now).map(\.url)), [todayURL, yesterdayURL, olderURL])

        // 2. Clear "Today" — 12:00 today goes, yesterday and 3 days ago stay.
        browser.clearHistory(span: .today, now: now, calendar: calendar)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [yesterdayURL, olderURL])
        XCTAssertEqual(Set(browser.archive.listed(now: now).map(\.url)), [yesterdayURL, olderURL])

        // 3. Clear "Today and yesterday" — yesterday goes, 3 days ago stays.
        browser.clearHistory(span: .todayAndYesterday, now: now, calendar: calendar)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [olderURL])
        XCTAssertEqual(Set(browser.archive.listed(now: now).map(\.url)), [olderURL])

        // 4. Clear "All history" — everything goes.
        browser.clearHistory(span: .all, now: now, calendar: calendar)
        XCTAssertTrue(browser.history.everything().isEmpty)
        XCTAssertTrue(browser.archive.listed(now: now).isEmpty)
    }

    func testSpanCutoffsMatchSafariSemantics() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 11,
            day: 30,
            hour: 15,
            minute: 30
        )))

        XCTAssertEqual(History.Span.lastHour.cutoff(now: now, calendar: calendar), now.addingTimeInterval(-3600))
        XCTAssertEqual(
            History.Span.today.cutoff(now: now, calendar: calendar),
            calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 0, minute: 0))
        )
        XCTAssertEqual(
            History.Span.todayAndYesterday.cutoff(now: now, calendar: calendar),
            calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 0, minute: 0))
        )
        XCTAssertNil(History.Span.all.cutoff(now: now, calendar: calendar))
    }

    func testSpanTitlesMatchMenuOrder() {
        XCTAssertEqual(History.Span.allCases.map(\.title), [
            "The last hour",
            "Today",
            "Today and yesterday",
            "Last 24 hours",
            "Last 7 days",
            "Last 30 days",
            "All history",
            "Custom…",
        ])
    }

    func testDayWeekAndMonthCutoffsAcrossDaylightSavingTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        // The clock advanced on March 8, between both calendar cutoffs and now.
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 15)))
        let weekAgo = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 2, hour: 15)))
        let monthAgo = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: 7, hour: 15)))

        XCTAssertEqual(History.Span.lastDay.cutoff(now: now, calendar: calendar), now.addingTimeInterval(-86_400))
        XCTAssertEqual(History.Span.lastWeek.cutoff(now: now, calendar: calendar), weekAgo)
        XCTAssertEqual(History.Span.lastMonth.cutoff(now: now, calendar: calendar), monthAgo)
    }

    func testCustomRangeClearsFromTheChosenStart() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.clearHistory()
        let now = Date(timeIntervalSince1970: 1_796_049_000)
        let start = now.addingTimeInterval(-3600)
        let older = try XCTUnwrap(URL(string: "https://older.example/"))
        let atStart = try XCTUnwrap(URL(string: "https://at-start.example/"))
        let recent = try XCTUnwrap(URL(string: "https://recent.example/"))
        browser.history.record(older, title: "Older", at: start.addingTimeInterval(-1))
        browser.history.record(atStart, title: "At start", at: start)
        browser.history.record(recent, title: "Recent", at: now)

        browser.clearHistory(span: .custom, since: start, now: now)

        XCTAssertEqual(browser.history.everything().map(\.url), [older])
    }

    func testFutureOrMissingCustomStartClearsNothing() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.clearHistory()
        let now = Date(timeIntervalSince1970: 1_796_049_000)
        let future = now.addingTimeInterval(60)
        let recent = try XCTUnwrap(URL(string: "https://recent.example/"))
        let clockAhead = try XCTUnwrap(URL(string: "https://clock-ahead.example/"))
        browser.history.record(recent, title: "Recent", at: now)
        browser.history.record(clockAhead, title: "Clock ahead", at: future)

        browser.clearHistory(span: .custom, since: future, now: now)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [recent, clockAhead])

        browser.clearHistory(span: .custom, now: now)
        XCTAssertEqual(Set(browser.history.everything().map(\.url)), [recent, clockAhead])
    }

    /// A partial clear takes the Backups day folders from the cutoff's day
    /// on, and latest/ and shrunk/, which may hold rows from any time since;
    /// older days stay.
    func testPartialClearTakesBackupsFromTheCutoffsDayOn() throws {
        let files = FileManager.default
        try? files.removeItem(at: Backups.folder)
        defer { try? files.removeItem(at: Backups.folder) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 15)))
        for sub in ["2026-11-27", "2026-11-28", "2026-11-29", "2026-11-30", "latest", "shrunk", "deleted"] {
            let dir = Backups.folder.appendingPathComponent(sub, isDirectory: true)
            try files.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data("[]".utf8).write(to: dir.appendingPathComponent("windows.json"))
        }
        let cutoff = try XCTUnwrap(History.Span.todayAndYesterday.cutoff(now: now, calendar: calendar))
        Backups.wipe(since: cutoff, calendar: calendar)
        let left = try files.contentsOfDirectory(atPath: Backups.folder.path).sorted()
        XCTAssertEqual(left, ["2026-11-27", "2026-11-28", "deleted"])

        Backups.wipe(since: now.addingTimeInterval(-3600), calendar: calendar)
        XCTAssertEqual(
            try files.contentsOfDirectory(atPath: Backups.folder.path).sorted(),
            ["2026-11-27", "2026-11-28", "deleted"]
        )
    }

    /// Clearing the last hour through the browser takes today's copies too.
    func testClearingTheLastHourTakesTodaysBackups() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        let files = FileManager.default
        let today = Backups.folder.appendingPathComponent(Backups.day(of: Date()), isDirectory: true)
        let old = Backups.folder.appendingPathComponent("2001-01-01", isDirectory: true)
        let latest = Backups.folder.appendingPathComponent("latest", isDirectory: true)
        for dir in [today, old, latest] {
            try files.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        defer { try? files.removeItem(at: old) }
        browser.clearHistory(span: .lastHour)
        XCTAssertFalse(files.fileExists(atPath: today.path))
        XCTAssertFalse(files.fileExists(atPath: latest.path))
        XCTAssertTrue(files.fileExists(atPath: old.path))
    }

    /// A partial clear forgets where the files fetched since the cutoff came
    /// from; older downloads keep their address. All history forgets every one.
    func testPartialClearForgetsOnlyRecentDownloadAddresses() throws {
        let loot = Loot.of(Profile.personalID)
        loot.forgetAll()
        defer { loot.forgetAll() }
        let now = Date()
        loot.add(Keep(
            name: "old.zip",
            from: "old.example",
            path: "/tmp/span-old.zip",
            date: now.addingTimeInterval(-3 * 3600),
            address: "https://old.example/old.zip"
        ))
        loot.add(Keep(
            name: "new.zip",
            from: "new.example",
            path: "/tmp/span-new.zip",
            date: now.addingTimeInterval(-600),
            address: "https://new.example/new.zip"
        ))
        loot.forgetAddresses(since: now.addingTimeInterval(-3600))
        let by = Dictionary(uniqueKeysWithValues: loot.kept.map { ($0.name, $0.address) })
        XCTAssertEqual(by["old.zip"] ?? nil, "https://old.example/old.zip")
        XCTAssertNil(by["new.zip"] ?? nil)
        loot.forgetAddresses()
        XCTAssertTrue(loot.kept.allSatisfy { $0.address == nil })
    }
}
