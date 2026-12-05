import XCTest
@testable import Search

/// Settings › Themes › Arc-style sidebar and Grain: both off unless turned on,
/// and off they draw the column exactly as before.
@MainActor
final class ArcLookTests: XCTestCase {
    private var saved: [(String, Any?)] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        super.setUp()
        saved = [ArcLook.key, Grain.windowKey].map { ($0, Store.settings.object(forKey: $0)) }
        for (key, _) in saved { Store.settings.removeObject(forKey: key) }
    }

    override func tearDown() {
        for (key, value) in saved {
            if let value { Store.settings.set(value, forKey: key) } else { Store.settings.removeObject(forKey: key) }
        }
        super.tearDown()
    }

    func testOffByDefaultKeepsTheClassicSizes() {
        XCTAssertFalse(ArcLook.on)
        XCTAssertEqual(ArcLook.door, 26)
        XCTAssertEqual(ArcLook.doorSymbol, 11)
        XCTAssertEqual(SideBar.square(roomy: false), 34)
        XCTAssertEqual(SideBar.square(roomy: true), 44)
        XCTAssertEqual(Metrics.helm, 3 * 26 + 2 * 2 + 8)
        XCTAssertEqual(Metrics.concentric(), 10)
        XCTAssertEqual(ArcLook.cap(30, 18), 30, "nothing is capped while off")
    }

    func testOnTakesArcsSizes() {
        Store.settings.set(true, forKey: ArcLook.key)
        XCTAssertTrue(ArcLook.on)
        XCTAssertEqual(ArcLook.door, 28)
        XCTAssertEqual(SideBar.square(roomy: false), 46)
        XCTAssertEqual(SideBar.square(roomy: true), 52)
        XCTAssertEqual(ArcLook.cap(30, 18), 18)
        XCTAssertGreaterThanOrEqual(Metrics.concentric(), 6)
    }

    func testGrainIsOffAtNoughtAndItsAmountIsKeptInRange() throws {
        XCTAssertEqual(Grain.opacity(0), 0)
        XCTAssertEqual(Grain.opacity(2), Grain.most)
        let json = ##"{"colours":["#3DAA3F","#4CCB7A"],"grain":true,"grainAmount":4}"##
        let gradient = try JSONDecoder().decode(SpaceGradient.self, from: Data(json.utf8))
        XCTAssertEqual(gradient.grainAmount, 1)
        let plain = try JSONDecoder().decode(SpaceGradient.self, from: Data(##"{"colours":["#3DAA3F","#4CCB7A"]}"##.utf8))
        XCTAssertNil(plain.grainAmount, "a gradient saved before keeps the classic grain")
    }

    func testSettingsFindsBoth() {
        let found = SettingsIndex.find("arc").map(\.id) + SettingsIndex.find("grain").map(\.id)
        XCTAssertTrue(found.contains("home.theme"))
    }
}
