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
        var picking = false
        HistoryPick.click(
            order: order,
            key: "d",
            command: false,
            shift: true,
            picking: &picking,
            picked: &picked,
            anchor: &anchor
        )
        XCTAssertTrue(picking)
        XCTAssertEqual(picked, ["b", "c", "d"])
    }

    func testCommandClickTogglesWithoutClearingOthers() {
        let order = ["a", "b", "c"]
        var picked: Set<String> = ["a"]
        var anchor: String? = "a"
        var picking = true
        HistoryPick.click(
            order: order,
            key: "c",
            command: true,
            shift: false,
            picking: &picking,
            picked: &picked,
            anchor: &anchor
        )
        XCTAssertEqual(picked, ["a", "c"])
        HistoryPick.click(
            order: order,
            key: "c",
            command: true,
            shift: false,
            picking: &picking,
            picked: &picked,
            anchor: &anchor
        )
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
