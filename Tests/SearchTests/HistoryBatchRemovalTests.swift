import Combine
import XCTest
@testable import Search

@MainActor
final class HistoryBatchRemovalTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testSelectionPublishesOnceAndKeepsOtherPagesOnTheSameHost() throws {
        let history = History(file: "history-selection-\(UUID()).json")
        defer { history.retire() }
        history.settleLoad()
        let kept = try XCTUnwrap(URL(string: "https://shared.example/keep"))
        let removed = try XCTUnwrap(URL(string: "https://shared.example/remove"))
        let other = try XCTUnwrap(URL(string: "https://other.example/"))
        for url in [kept, removed, other] {
            history.take(url, title: url.lastPathComponent, count: 1, last: Date())
        }
        _ = history.recent()
        var updates = 0
        let subscription = history.objectWillChange.sink { updates += 1 }
        defer { subscription.cancel() }

        let keys = Set([removed, other].map { History.identity(for: $0) })
        history.forget(keys: keys)
        XCTAssertEqual(updates, 1)
        XCTAssertEqual(history.everything().map(\.url), [kept])
        XCTAssertEqual(history.recent().map(\.url), [kept])
        XCTAssertFalse(history.suggestions(for: "other.example").contains { $0.url == other })
        XCTAssertTrue(history.suggestions(for: "shared.example").contains { $0.url == kept })

        history.forget(keys: keys)
        XCTAssertEqual(updates, 1)
    }

    func testSelectionMadeBeforeLoadingIsAppliedToTheSavedVisits() throws {
        let removed = try XCTUnwrap(URL(string: "https://old.example/"))
        let kept = try XCTUnwrap(URL(string: "https://kept.example/"))
        let data = try JSONSerialization.data(withJSONObject: [removed, kept].map { url in
            ["url": url.absoluteString, "key": History.identity(for: url), "title": "Saved",
             "count": 1, "last": Date().timeIntervalSinceReferenceDate] as [String: Any]
        })
        let history = History(file: "history-selection-\(UUID()).json", read: { _ in data })
        defer { history.retire() }
        history.forget(keys: [History.identity(for: removed), "missing"])
        history.settleLoad()
        XCTAssertEqual(history.everything().map(\.url), [kept])
    }
}
