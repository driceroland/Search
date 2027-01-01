import WebKit
import XCTest
@testable import Search

/// Settings › Auto-play, Safari's three choices (#2161): stored as the two
/// keys it always had, `media.click` for Never and `media.sound` for Allow
/// All, so the old switch turned on reads as Never and nothing moves for
/// anyone who never touched it.
@MainActor
final class AutoplayChoiceTests: XCTestCase {
    private let keys = [Preferences.waitsKey, Preferences.soundKey, Preferences.smoothSpeedKey]
    private var saved: [String: Any] = [:]

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        super.setUp()
        for key in keys { saved[key] = Store.settings.object(forKey: key) }
    }

    override func tearDown() {
        for key in keys {
            if let value = saved[key] { Store.settings.set(value, forKey: key) } else { Store.settings.removeObject(forKey: key) }
        }
        super.tearDown()
    }

    func testDefaultIsStopMediaWithSound() {
        keys.forEach { Store.settings.removeObject(forKey: $0) }
        let prefs = Preferences()
        XCTAssertEqual(prefs.autoplay, .muted)
        XCTAssertEqual(Web.playback, .audio)
    }

    func testOldSwitchOnReadsAsNever() {
        Store.settings.removeObject(forKey: Preferences.soundKey)
        Store.settings.set(true, forKey: Preferences.waitsKey)
        XCTAssertEqual(Preferences().autoplay, .never)
        XCTAssertEqual(Web.playback, .all)
    }

    func testEachChoiceIsKeptAndSaysWhatWaits() {
        let prefs = Preferences()
        let expected: [(AutoplayChoice, WKAudiovisualMediaTypes)] = [(.all, []), (.never, .all), (.muted, .audio)]
        for (choice, waits) in expected {
            prefs.autoplay = choice
            XCTAssertEqual(Preferences().autoplay, choice)
            XCTAssertEqual(Web.playback, waits, choice.title)
            XCTAssertTrue(SettingsIndex.apply("media.click", choice.rawValue, to: prefs))
            XCTAssertEqual(prefs.autoplay, choice)
        }
    }

    func testSmoothSpeedIsOptInAndTurnsOffLowPowerBuffer() throws {
        let get = NSSelectorFromString("_lowPowerVideoAudioBufferSizeEnabled")
        let set = NSSelectorFromString("_setLowPowerVideoAudioBufferSizeEnabled:")
        guard WKPreferences().responds(to: get), WKPreferences().responds(to: set) else {
            throw XCTSkip("This WebKit has no low-power video buffer preference")
        }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        let lowPower = { (p: WKPreferences) in unsafeBitCast(p.method(for: get), to: Getter.self)(p, get) }
        let withLowPower = { (on: Bool) -> WKPreferences in
            let p = WKPreferences()
            unsafeBitCast(p.method(for: set), to: Setter.self)(p, set, on)
            return p
        }
        Store.settings.removeObject(forKey: Preferences.smoothSpeedKey)
        let buffered = withLowPower(true)
        let quiet = withLowPower(false)

        Web.smoothSpeed(buffered)
        Web.smoothSpeed(quiet)
        XCTAssertFalse(Preferences().smoothSpeed)
        XCTAssertTrue(lowPower(buffered))
        XCTAssertFalse(lowPower(quiet))

        XCTAssertTrue(SettingsIndex.apply(Preferences.smoothSpeedKey, true, to: Preferences()))
        Web.smoothSpeed(buffered)
        Web.smoothSpeed(quiet)
        XCTAssertFalse(lowPower(buffered))
        XCTAssertFalse(lowPower(quiet))

        XCTAssertTrue(SettingsIndex.apply(Preferences.smoothSpeedKey, false, to: Preferences()))
        Web.smoothSpeed(buffered)
        Web.smoothSpeed(quiet)
        XCTAssertTrue(lowPower(buffered))
        XCTAssertFalse(lowPower(quiet))
    }
}
