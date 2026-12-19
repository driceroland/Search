import Foundation
import XCTest
@testable import Search

/// A window closed while another stayed open: kept past the run that closed
/// it, so History can show "Multiple Tabs (N)" and bring it back — as its
/// own window, its tabs (pins included, pinned, never duplicated).
@MainActor
final class ClosedWindowsHistoryTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func row(_ urls: [String], pinned: [String] = []) -> Session.Shape {
        let tabs = urls.map { url in
            Session.Entry(url: url, title: url, pin: pinned.contains(url) ? "p" : nil)
        }
        return Session.Shape(tabs: tabs, active: 0)
    }

    private func record(space: UUID = Space.firstID, _ shape: Session.Shape) -> WindowRecord {
        var record = WindowRecord(space: space)
        record.rows[space.uuidString] = shape
        return record
    }

    func testRememberingSkipsAnEmptyWindow() {
        let profile = UUID()
        ClosedWindows.remember(record(row([])), profileID: profile)
        XCTAssertTrue(ClosedWindows.all(profileID: profile).isEmpty, "nothing to bring back for a window with no tabs")
    }

    func testClosedWindowCountsEveryTab() {
        let profile = UUID()
        ClosedWindows.remember(record(row(["https://a.example", "https://b.example"], pinned: ["https://a.example"])), profileID: profile)
        let entries = ClosedWindows.all(profileID: profile)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.tabCount, 2, "pinned and ordinary tabs both count toward Multiple Tabs (N)")
    }

    func testEntriesAreKeptSeparateByProfile() {
        let mine = UUID()
        let someoneElses = UUID()
        ClosedWindows.remember(record(row(["https://mine.example"])), profileID: mine)
        ClosedWindows.remember(record(row(["https://theirs.example"])), profileID: someoneElses)
        XCTAssertEqual(ClosedWindows.all(profileID: mine).map(\.record.rows[Space.firstID.uuidString]?.tabs.first?.url), ["https://mine.example"])
        XCTAssertEqual(ClosedWindows.all(profileID: someoneElses).map(\.record.rows[Space.firstID.uuidString]?.tabs.first?.url), ["https://theirs.example"])
    }

    func testNewestFirst() {
        let profile = UUID()
        ClosedWindows.remember(record(row(["https://first.example"])), profileID: profile)
        ClosedWindows.remember(record(row(["https://second.example"])), profileID: profile)
        let entries = ClosedWindows.all(profileID: profile)
        XCTAssertEqual(entries.map(\.tabCount), [1, 1])
        XCTAssertGreaterThanOrEqual(entries[0].closedAt.timeIntervalSince1970, entries[1].closedAt.timeIntervalSince1970)
    }

    /// The store side of restoring, with no window opened (`restore(_:)`
    /// itself is `take(_:)` plus `Browser(record:)` — see
    /// testRestoredWindowKeepsPinsAsPinsNotAsDuplicateTabs for that part).
    func testTakingAnEntryRemovesItFromHistory() {
        let profile = UUID()
        ClosedWindows.remember(record(row(["https://once.example"])), profileID: profile)
        guard let id = ClosedWindows.all(profileID: profile).first?.id else {
            return XCTFail("expected a closed window to take")
        }
        let taken = ClosedWindows.take(id)
        XCTAssertEqual(taken?.id, id)
        XCTAssertTrue(ClosedWindows.all(profileID: profile).isEmpty,
                      "taken once: not offered again by both History and ⇧⌘T")
        XCTAssertNil(ClosedWindows.take(id), "a second take finds nothing left to take")
    }

    func testClearingHistoryForgetsClosedWindowsOfItsSpaces() {
        let profile = UUID()
        let space = UUID()
        ClosedWindows.remember(record(space: space, row(["https://cleared.example"])), profileID: profile)
        ClosedWindows.remember(record(row(["https://elsewhere.example"])), profileID: profile)
        ClosedWindows.forgetClosed(spaces: [space], since: nil)
        let left = ClosedWindows.all(profileID: profile)
        XCTAssertEqual(left.map(\.record.space), [Space.firstID], "only the cleared space's closed window goes")
    }

    func testClearingATimeRangeLeavesOlderClosedWindows() {
        let profile = UUID()
        var old = record(row(["https://old.example"]))
        old.id = UUID()
        ClosedWindows.remember(old, profileID: profile)
        Thread.sleep(forTimeInterval: 0.02)
        let cutoff = Date()
        Thread.sleep(forTimeInterval: 0.02)
        var recent = record(row(["https://recent.example"]))
        recent.id = UUID()
        ClosedWindows.remember(recent, profileID: profile)
        ClosedWindows.forgetClosed(spaces: [Space.firstID], since: cutoff)
        let left = ClosedWindows.all(profileID: profile)
        XCTAssertEqual(left.count, 1)
        XCTAssertEqual(left.first?.record.rows[Space.firstID.uuidString]?.tabs.first?.url, "https://old.example")
    }

    /// Restoring goes through Browser(record:) — the same path a relaunch
    /// already uses — so a pinned tab comes back pinned, not as a second,
    /// ordinary tab beside it.
    func testRestoredWindowKeepsPinsAsPinsNotAsDuplicateTabs() {
        let profile = UUID()
        // Pins belong to the space. The session alone supplies them only
        // on first launch, before any other test has loaded pins.json.
        let owner = Browser(record: WindowRecord())
        let before = Pins.defs(Space.firstID)
        defer { Pins.set(Space.firstID, before, from: owner) }
        let pin = PinDef(id: UUID(), letter: "p", home: "https://pinned.example", title: "Pinned")
        Pins.set(Space.firstID, [pin], from: owner)
        var shape = row([pin.home, "https://ordinary.example"], pinned: [pin.home])
        shape.tabs[0].pinID = pin.id
        ClosedWindows.remember(record(shape), profileID: profile)
        guard let entry = ClosedWindows.all(profileID: profile).first else {
            return XCTFail("expected a closed window to restore")
        }
        let restored = Browser(record: entry.record)
        XCTAssertEqual(restored.tabs.filter { $0.address?.absoluteString == "https://pinned.example" }.count, 1,
                        "the pinned tab comes back once, pinned — not again as a plain tab")
        let restoredPin = restored.tabs.first { $0.address?.absoluteString == pin.home }
        XCTAssertEqual(restoredPin?.pin, pin.letter)
        XCTAssertEqual(restoredPin?.pinID, pin.id)
        XCTAssertTrue(restored.tabs.contains { $0.address?.absoluteString == "https://ordinary.example" })
    }
}
