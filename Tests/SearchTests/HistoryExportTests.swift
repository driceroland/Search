import Foundation
import XCTest
@testable import Search

/// File › Export History…, the Export… beside Clear…, and their way back:
/// the history file written as Safari's export holds one, read again by the
/// same reader Bring Things Over uses (see HistoryExport.swift). Made-up
/// pages only.
@MainActor
final class HistoryExportTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// A History on a file of its own, emptied and removed with the test.
    private func fresh() -> History {
        History(file: "history-export-\(UUID().uuidString).json")
    }

    private func site(_ path: String = "") -> URL {
        URL(string: "https://example.com/" + path)!
    }

    private func page(_ entries: [[String: Any]], _ url: String) -> [String: Any]? {
        entries.first { $0["url"] as? String == url }
    }

    func testTheFileIsSafarisShapeWithOneEntryPerPage() throws {
        let history = fresh()
        defer { history.retire() }
        let first = Date(timeIntervalSince1970: 1_700_000_000)
        history.record(site(), title: "Example", at: first)
        // A deep page credits its front door too, as the field's completion
        // wants: both are pages you have been to.
        history.record(site("docs"), title: "Docs", at: first.addingTimeInterval(60))
        history.record(site("docs"), title: "Docs again", at: first.addingTimeInterval(120))

        let top = try XCTUnwrap(JSONSerialization.jsonObject(with: HistoryExport.data([history])) as? [String: Any])
        let metadata = try XCTUnwrap(top["metadata"] as? [String: Any])
        XCTAssertEqual(metadata["data_type"] as? String, "history")
        let entries = try XCTUnwrap(top["history"] as? [[String: Any]])
        XCTAssertEqual(entries.count, 2, "the page, and its site's front door")

        let docs = try XCTUnwrap(page(entries, "https://example.com/docs"))
        XCTAssertEqual(docs["title"] as? String, "Docs again", "the title last seen")
        XCTAssertEqual((docs["visits_count"] as? NSNumber)?.intValue, 2)
        XCTAssertEqual(
            (docs["time_usec"] as? NSNumber)?.doubleValue,
            (first.addingTimeInterval(120).timeIntervalSince1970 * 1_000_000).rounded(),
            "microseconds since 1970, as Safari's file counts"
        )

        let home = try XCTUnwrap(page(entries, "https://example.com/"))
        XCTAssertEqual(home["title"] as? String, "Example")
        XCTAssertEqual((home["visits_count"] as? NSNumber)?.intValue, 3, "twice recorded, once credited")
    }

    func testWhatGoesOutComesBackIn() throws {
        let history = fresh()
        defer { history.retire() }
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        history.record(URL(string: "https://round.example/")!, title: "Round & \"Trip\" <ok>", at: when)

        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("history-export-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(try HistoryExport.write([history], to: file), 1)

        let found = try ImportFile.read(file)
        let place = try XCTUnwrap(found.places.first)
        XCTAssertEqual(place.url, URL(string: "https://round.example/")!)
        XCTAssertEqual(place.title, "Round & \"Trip\" <ok>", "the title, quotes and all")
        XCTAssertEqual(place.count, 1)
        XCTAssertEqual(place.last.timeIntervalSince1970, when.timeIntervalSince1970, accuracy: 1.0 / 1_000_000)
    }

    func testAPageSeenInTwoHistoriesIsKeptOnceAtItsLatestAndMostVisits() throws {
        let shared = fresh(), apart = fresh()
        defer {
            shared.retire()
            apart.retire()
        }
        let early = Date(timeIntervalSince1970: 1_700_000_000)
        let late = early.addingTimeInterval(3_600)
        shared.record(site(), title: "First", at: early)
        shared.record(site(), title: "Second", at: early.addingTimeInterval(60))
        apart.record(site(), title: "Later", at: late)

        let entries = HistoryExport.entries([shared, apart])
        XCTAssertEqual(entries.count, 1, "one line for the one page")
        XCTAssertEqual(entries[0].title, "Later", "the latest visit names it")
        XCTAssertEqual(entries[0].visitsCount, 2, "the larger count, not their sum")
        XCTAssertEqual(entries[0].timeUsec, HistoryExport.microseconds(late))
    }

    func testNothingKeptIsStillAFileBringThingsOverReads() throws {
        let history = fresh()
        defer { history.retire() }
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("history-export-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(try HistoryExport.write([history], to: file), 0)
        XCTAssertTrue(try ImportFile.read(file).places.isEmpty)
    }

    func testADateOutOfReachIsHeldAtTheEdgeNotATrap() {
        XCTAssertEqual(HistoryExport.microseconds(Date(timeIntervalSince1970: 1e300)), Int64(9.2e18))
        XCTAssertEqual(HistoryExport.microseconds(Date(timeIntervalSince1970: -1e300)), Int64(-9.2e18))
        XCTAssertEqual(HistoryExport.microseconds(Date(timeIntervalSince1970: .nan)), 0)
        XCTAssertEqual(HistoryExport.microseconds(Date(timeIntervalSince1970: 1)), 1_000_000)
    }

    func testTheFileIsNamedForItsProfileOnlyWhenThereAreSeveral() {
        let work = Profile(id: UUID(), name: "Work", home: UUID())
        XCTAssertEqual(Browser.historyFileName(work, several: false), "Search History.json")
        XCTAssertEqual(Browser.historyFileName(work, several: true), "Search History (Work).json")
        let odd = Profile(id: UUID(), name: "a/b:c", home: UUID())
        XCTAssertEqual(
            Browser.historyFileName(odd, several: true),
            "Search History (a-b-c).json",
            "a slash or colon in the name never reads as a folder"
        )
    }

    func testANameAndPasswordInAnAddressNeverGoOut() throws {
        let history = fresh()
        defer { history.retire() }
        history.record(
            URL(string: "https://user:secret@example.com/in")!,
            title: "In",
            at: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let text = try XCTUnwrap(String(data: HistoryExport.data([history]), encoding: .utf8))
        XCTAssertFalse(text.contains("secret"))
        XCTAssertFalse(text.contains("user@"))
        XCTAssertTrue(text.contains("https://example.com/in"))
    }
}
