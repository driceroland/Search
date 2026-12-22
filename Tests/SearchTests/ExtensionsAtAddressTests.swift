import XCTest
@testable import Search

final class ExtensionsAtAddressTests: XCTestCase {
    func testHowManyFitBesideTheAddress() {
        XCTAssertEqual(ExtensionsAtAddress.beside(width: 156), 0, "the narrowest column: none")
        XCTAssertEqual(ExtensionsAtAddress.beside(width: 220), 2)
        XCTAssertEqual(ExtensionsAtAddress.beside(width: 300), 5)
    }

    func testArcColumnMovesExtensionsToTheirOwnRowOnlyWhenNarrow() {
        XCTAssertEqual(ExtensionsAtAddress.beside(width: 176, arc: true), 2)
        XCTAssertLessThan(ExtensionsAtAddress.beside(width: 168, arc: true), 2)
        XCTAssertLessThan(ExtensionsAtAddress.beside(width: 151, arc: true), 2)
        XCTAssertLessThan(ExtensionsAtAddress.beside(width: 176), 2)
    }

    func testFiveColumnsAtMostAndFortyPointsAtLeast() {
        XCTAssertEqual(columns(10, width: 260), 5)
        XCTAssertEqual(columns(10, width: 600), 5, "never more than five")
        XCTAssertEqual(columns(10, width: 156), 3, "the narrowest column: three of 40 or more")
        XCTAssertTrue(ExtensionsAtAddress.cells(10, width: 156).allSatisfy { $0.width >= ExtensionsAtAddress.narrowest })
    }

    func testRowsAreEvenedOutAndEachFillsTheLine() {
        let cells = ExtensionsAtAddress.cells(7, width: 156)
        let rows = Dictionary(grouping: cells, by: \.minY).sorted { $0.key < $1.key }.map(\.value)
        XCTAssertEqual(rows.map(\.count), [3, 2, 2])
        for row in rows {
            XCTAssertEqual(row.map(\.minX).min() ?? -1, 0, accuracy: 0.01)
            XCTAssertEqual(row.map(\.maxX).max() ?? 0, 156, accuracy: 0.01)
        }
        XCTAssertEqual(rows[1][0].width, (156 - ExtensionsAtAddress.gap) / 2, accuracy: 0.01)
        XCTAssertEqual(rows[1][0].minY, ExtensionsAtAddress.height + ExtensionsAtAddress.gap)
    }

    /// The column of icons stacks the pinned ones one above the other, where
    /// it used to leave them out altogether (#2117).
    func testPinnedOnesStackDownTheColumnOfIcons() {
        let down = ExtensionSlot.cells(3, vertical: true)
        XCTAssertEqual(down.map(\.minX), [0, 0, 0])
        XCTAssertEqual(down.map(\.minY), [0, ExtensionSlot.step, 2 * ExtensionSlot.step])
        XCTAssertEqual(PinCarried.target(travel: CGSize(width: 0, height: ExtensionSlot.step), from: 0, cells: down), 1,
                       "carried down a step, it lands in the next cell")
        XCTAssertEqual(ExtensionSlot.cells(3).map(\.minY), [0, 0, 0], "the row is still a row")
    }

    /// At the foot of a narrowed column the pinned ones wrap to a second
    /// row instead of hiding: `room` to a row, the rest under them, no
    /// wider than the first row was.
    func testPinnedOnesWrapToASecondRowAtTheFoot() {
        let wrapped = ExtensionSlot.cells(4, perRow: 2)
        XCTAssertEqual(wrapped.map(\.minX), [0, ExtensionSlot.step, 0, ExtensionSlot.step])
        XCTAssertEqual(wrapped.map(\.minY), [0, 0, ExtensionSlot.step, ExtensionSlot.step])
        XCTAssertEqual(PinCarried.target(travel: CGSize(width: ExtensionSlot.step, height: 0), from: 0, cells: wrapped), 1,
                       "carried a step right, it lands in the next cell of the row")
        XCTAssertEqual(PinCarried.target(travel: CGSize(width: 0, height: ExtensionSlot.step), from: 0, cells: wrapped), 2,
                       "carried a step down, it lands in the cell under it")
        XCTAssertEqual(ExtensionSlot.cells(4, perRow: 0).map(\.minX), [0, 0, 0, 0], "no room across still stacks, never crashes")
    }

    func testNoneMakesNoCells() {
        XCTAssertEqual(ExtensionsAtAddress.cells(0, width: 240), [])
    }

    private func columns(_ count: Int, width: CGFloat) -> Int {
        ExtensionsAtAddress.cells(count, width: width).filter { $0.minY == 0 }.count
    }
}

@MainActor
final class ExtensionsAtAddressShownTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let keys = ["extensions.atAddress", "sidebar", "sidebar.icons", "sidebar.narrowIcons", "sidebar.narrowed",
                        "address.shown", "address.place"]
    private var saved: [(String, Any?)] = []

    override func setUp() async throws {
        saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
    }

    override func tearDown() async throws {
        for (key, value) in saved { Store.settings.set(value, forKey: key) }
    }

    func testOnlyWithTitlesDownTheSideAndTheAddressInTheColumn() throws {
        let item = try XCTUnwrap(SettingsIndex.item("extensions.atAddress"))
        let shown = laidOut()
        XCTAssertTrue(shown.extensionsAtAddressShown)
        XCTAssertTrue(SettingsIndex.applies(item, shown))

        let cases: [(String, (Preferences) -> Void)] = [
            ("icons only", { $0.sideIcons = true }),
            ("narrowed to icons", { $0.narrowsToIcons = true; $0.narrowed = true }),
            ("address above the page", { $0.addressPlace = .page }),
            ("no address", { $0.addressLine = false }),
            ("tabs across the top", { $0.sidebar = false }),
        ]
        for (name, change) in cases {
            let prefs = laidOut()
            change(prefs)
            XCTAssertFalse(prefs.extensionsAtAddressShown, name)
            XCTAssertFalse(SettingsIndex.applies(item, prefs), name)
        }

        let off = laidOut()
        off.extensionsAtAddress = false
        XCTAssertFalse(off.extensionsAtAddressShown)
        XCTAssertTrue(SettingsIndex.applies(item, off), "there to turn on")
    }

    private func laidOut() -> Preferences {
        let prefs = Preferences()
        prefs.extensionsAtAddress = true
        prefs.sidebar = true
        prefs.sideIcons = false
        prefs.narrowsToIcons = false
        prefs.narrowed = false
        prefs.addressLine = true
        prefs.addressPlace = .side
        return prefs
    }
}
