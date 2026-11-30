import AppKit
import Foundation
import XCTest
@testable import Search

/// Granular history clearing ranges (The last hour, Today, Today and
/// yesterday, All history — #1835): clears visits and archived tabs at or
/// after the cutoff while keeping older visits intact.
@MainActor
final class ClearHistorySpanTests: XCTestCase {
    private var browsers: [Browser] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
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
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 15, minute: 0)))

        let thirtyMinAgo = now.addingTimeInterval(-1800)          // 14:30 today (inside last hour)
        let earlierToday = now.addingTimeInterval(-3 * 3600)      // 12:00 today (outside last hour, inside today)
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 18, minute: 0)))
        let threeDaysAgo = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 10, minute: 0)))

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
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 15, minute: 30)))

        XCTAssertEqual(History.Span.lastHour.cutoff(now: now, calendar: calendar), now.addingTimeInterval(-3600))
        XCTAssertEqual(History.Span.today.cutoff(now: now, calendar: calendar),
                       calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 0, minute: 0)))
        XCTAssertEqual(History.Span.todayAndYesterday.cutoff(now: now, calendar: calendar),
                       calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 0, minute: 0)))
        XCTAssertNil(History.Span.all.cutoff(now: now, calendar: calendar))
    }
}
