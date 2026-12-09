import XCTest
@testable import Search

/// Settings › Appearance › Motion › Snappier space switches (#2216): off by
/// default with nothing written until turned on, tighter spring for click/key
/// switches (`speed == nil`), and trackpad swipes (`speed != nil`) unchanged.
@MainActor
final class SnappySpacesTests: XCTestCase {
    private var savedKey: Any?
    private var savedSnappy = false

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        super.setUp()
        savedKey = Store.settings.object(forKey: SwipeGlide.snappyKey)
        savedSnappy = SwipeGlide.snappy
        Store.settings.removeObject(forKey: SwipeGlide.snappyKey)
        SwipeGlide.snappy = false
    }

    override func tearDown() {
        Store.settings.set(savedKey, forKey: SwipeGlide.snappyKey)
        SwipeGlide.snappy = savedSnappy
        super.tearDown()
    }

    func testOffByDefaultAndFindableInMotionSettings() {
        let prefs = Preferences()
        XCTAssertFalse(prefs.snappySpaces)
        XCTAssertFalse(SwipeGlide.snappy)
        XCTAssertNil(Store.settings.object(forKey: SwipeGlide.snappyKey), "nothing written until turned on")

        let row = SettingsIndex.item("motion.snappySpaces")
        XCTAssertEqual(row?.keys, [SwipeGlide.snappyKey])
        XCTAssertEqual(row?.group, "motion")
        XCTAssertEqual(row?.page, .appearance)
        XCTAssertEqual(row?.within, "motion.extras")
        XCTAssertEqual(row?.advanced, true)
        XCTAssertLessThanOrEqual(row?.detail.count ?? 999, 90)
        for query in ["snappy spaces", "space spring", "motion"] {
            XCTAssertTrue(SettingsIndex.find(query).contains { $0.id == "motion.snappySpaces" }, query)
        }

        XCTAssertTrue(SettingsIndex.apply("motion.snappySpaces", true, to: prefs))
        XCTAssertTrue(prefs.snappySpaces)
        XCTAssertTrue(SwipeGlide.snappy)
        XCTAssertTrue(Preferences().snappySpaces)

        prefs.snappySpaces = false
        XCTAssertFalse(SwipeGlide.snappy)
    }

    func testSpringUsesSnappierParametersOnlyWithoutFingerSpeed() {
        let distance = 220.0

        // Default off: click/key uses pull = 34, kick = -0.5 * w * x0.
        let defaultClick = SwipeGlide.spring(x0: distance, speed: nil, snappy: false)
        XCTAssertEqual(defaultClick.w, 34, accuracy: 1e-9)
        XCTAssertEqual(defaultClick.v0, -0.5 * 34 * distance, accuracy: 1e-9)

        // Snappy on: click/key uses pull = 42, kick = -0.8 * w * x0.
        let snappyClick = SwipeGlide.spring(x0: distance, speed: nil, snappy: true)
        XCTAssertEqual(snappyClick.w, 42, accuracy: 1e-9)
        XCTAssertEqual(snappyClick.v0, -0.8 * 42 * distance, accuracy: 1e-9)

        // Trackpad swipe (speed != nil): identical whether snappy is on or off.
        let swipeOff = SwipeGlide.spring(x0: distance, speed: -900, snappy: false)
        let swipeOn = SwipeGlide.spring(x0: distance, speed: -900, snappy: true)
        XCTAssertEqual(swipeOn.w, swipeOff.w, accuracy: 1e-9)
        XCTAssertEqual(swipeOn.v0, swipeOff.v0, accuracy: 1e-9)
        XCTAssertEqual(swipeOn.w, 34, accuracy: 1e-9)
        XCTAssertEqual(swipeOn.v0, -900, accuracy: 1e-9)
    }

    func testSnappySpringClosesFasterWithoutOvershoot() {
        let distance = 220.0
        // At 40 ms and 80 ms, snappy spring is closer to target than default.
        for t in [0.04, 0.08, 0.12] {
            let normal = SwipeGlide.offset(at: t, x0: distance, speed: nil, snappy: false)
            let snappy = SwipeGlide.offset(at: t, x0: distance, speed: nil, snappy: true)
            XCTAssertGreaterThanOrEqual(snappy, 0, "must never overshoot past 0 at t=\(t)")
            XCTAssertLessThan(snappy, normal, "snappy spring should settle faster at t=\(t)")
        }
        // Negative direction also settles faster and never overshoots past 0.
        for t in [0.04, 0.08, 0.12] {
            let normal = SwipeGlide.offset(at: t, x0: -distance, speed: nil, snappy: false)
            let snappy = SwipeGlide.offset(at: t, x0: -distance, speed: nil, snappy: true)
            XCTAssertLessThanOrEqual(snappy, 0, "must never overshoot past 0 at t=\(t)")
            XCTAssertGreaterThan(snappy, normal, "snappy spring should settle faster for negative x0 at t=\(t)")
        }
    }
}
