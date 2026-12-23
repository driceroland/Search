import XCTest
@testable import Search

@MainActor
final class HistoryMultiSelectTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testForgetKeysRemovesOnlyThosePages() throws {
        let history = History(file: "history-multiselect-\(UUID().uuidString).json")
        let one = try XCTUnwrap(URL(string: "https://one.example/"))
        let two = try XCTUnwrap(URL(string: "https://two.example/"))
        let three = try XCTUnwrap(URL(string: "https://three.example/"))
        history.record(one, title: "One")
        history.record(two, title: "Two")
        history.record(three, title: "Three")
        XCTAssertEqual(history.everything().count, 3)

        let oneKey = History.identity(for: one)
        let twoKey = History.identity(for: two)
        history.forget(keys: [oneKey, twoKey])

        let keys = Set(history.everything().map(\.key))
        XCTAssertEqual(keys, [History.identity(for: three)])
    }

    func testShiftClickSelectsRange() {
        let order = ["a", "b", "c", "d"]
        var picked: Set<String> = ["b"]
        var anchor: String? = "b"
        HistoryPick.checkbox(order: order, key: "d", command: false, shift: true, picked: &picked, anchor: &anchor)
        XCTAssertEqual(picked, ["b", "c", "d"])
    }

    func testShiftRangeKeepsSelectionsOutsideTheSpan() {
        let order = ["a", "b", "c", "d", "e"]
        var picked: Set<String> = ["a", "c", "e"]
        var anchor: String? = "c"
        HistoryPick.checkbox(order: order, key: "e", command: false, shift: true, picked: &picked, anchor: &anchor)
        XCTAssertEqual(picked, ["a", "c", "d", "e"])
    }

    func testCommandClickTogglesWithoutClearingOthers() {
        let order = ["a", "b", "c"]
        var picked: Set<String> = ["a"]
        var anchor: String? = "a"
        HistoryPick.checkbox(order: order, key: "c", command: true, shift: false, picked: &picked, anchor: &anchor)
        XCTAssertEqual(picked, ["a", "c"])
        HistoryPick.checkbox(order: order, key: "c", command: true, shift: false, picked: &picked, anchor: &anchor)
        XCTAssertEqual(picked, ["a"])
    }

    func testForgetEmptyKeysIsNoOp() throws {
        let history = History(file: "history-multiselect-empty-\(UUID().uuidString).json")
        let page = try XCTUnwrap(URL(string: "https://kept.example/"))
        history.record(page, title: "Kept")
        history.forget(keys: [])
        XCTAssertEqual(history.everything().count, 1)
    }
}