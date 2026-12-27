import AppKit
import JavaScriptCore
import XCTest
@testable import Search

/// A player's controls on the floating video (#2848).
@MainActor final class FloatPlayerTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    /// The smallest the window goes to, the size it opens at, and a big one.
    private let sizes = [NSSize(width: 260, height: 146), NSSize(width: 440, height: 247), NSSize(width: 1200, height: 674)]

    func testTheRowStaysClearOfTheEdgesAndTheOtherButtons() {
        for size in sizes {
            let bounds = NSRect(origin: .zero, size: size)
            for besideSkipAd in [false, true] {
                let row = FloatPlayer.row(in: bounds, besideSkipAd: besideSkipAd)
                let said = "\(size) \(besideSkipAd)"
                let parts = [row.speaker, row.volume, row.seek, row.clock]
                for (n, part) in parts.enumerated() {
                    for other in parts.dropFirst(n + 1) { XCTAssertFalse(part.intersects(other), said) }
                    // As Controls lays the three in the middle out.
                    let middle = bounds.midY - 25
                    XCTAssertFalse(part.intersects(NSRect(x: bounds.midX - 79, y: middle, width: 158, height: 50)), said)
                }
                // A press on one of them never takes hold of the window's edge.
                for part in [row.speaker, row.volume, row.seek] {
                    for x in [part.minX, part.midX, part.maxX - 1] {
                        for y in [part.minY, part.midY, part.maxY - 1] {
                            XCTAssertNil(Float.resizeHandle(at: NSPoint(x: x, y: y), in: bounds), said)
                        }
                    }
                }
                XCTAssertGreaterThan(row.seek.width, 40, said)
                // Skip Ad, where Controls puts it, with nothing under it.
                let skipAd = NSRect(x: bounds.width - 92, y: 14, width: 78, height: 28)
                if besideSkipAd { XCTAssertFalse(parts.contains { $0.intersects(skipAd) }, said) }
            }
        }
    }

    func testABarsHandleSitsUnderThePointerAndStopsAtItsEnds() {
        XCTAssertEqual(FloatTrack.fraction(at: 5, width: 110), 0)
        XCTAssertEqual(FloatTrack.fraction(at: 55, width: 110), 0.5)
        XCTAssertEqual(FloatTrack.fraction(at: 105, width: 110), 1)
        XCTAssertEqual(FloatTrack.fraction(at: -40, width: 110), 0)
        XCTAssertEqual(FloatTrack.fraction(at: 400, width: 110), 1)
        XCTAssertEqual(FloatTrack.fraction(at: 5, width: 0), 0)
    }

    /// The page's own scripts, on a video made up here.
    private func page() throws -> JSContext {
        let context = try XCTUnwrap(JSContext())
        context.exceptionHandler = { _, error in XCTFail(error?.toString() ?? "JavaScript error") }
        context.evaluateScript("""
        var video = { currentTime: 15, duration: 60, paused: false, muted: false, volume: 0.6,
                      pause: function () { this.paused = true; } };
        var document = { querySelector: function () { return video; } };
        """)
        return context
    }

    func testThePageIsReadAndToldWhatToDo() throws {
        let page = try page()
        func now() throws -> FloatPlayer.Playback {
            try XCTUnwrap(FloatPlayer.Playback(page.evaluateScript(Isolate.controls(skipAdHosts: []))?.toObject()))
        }
        var seen = try now()
        XCTAssertEqual(seen.through, 0.25)
        XCTAssertTrue(seen.playing)
        XCTAssertEqual(seen.timeline, MediaTimeline(15, 60))
        XCTAssertEqual(seen.volume, 0.6)

        page.evaluateScript(Isolate.seek(to: 42))
        XCTAssertEqual(try now().timeline?.position, 42)
        page.evaluateScript(Isolate.seek(to: 500))
        XCTAssertEqual(try now().timeline?.position, 60)

        // Muted, the page's own volume is kept for when it is heard again.
        page.evaluateScript(Isolate.volume(0.3))
        XCTAssertEqual(try now().volume, 0.3)
        page.evaluateScript(Isolate.volume(0))
        XCTAssertEqual(try now().volume, 0)
        page.evaluateScript(Isolate.mute(false))
        XCTAssertEqual(try now().volume, 0.3)
        page.evaluateScript(Isolate.mute(true))
        XCTAssertEqual(try now().volume, 0)
        page.evaluateScript("video.volume = 0")
        page.evaluateScript(Isolate.mute(false))
        XCTAssertEqual(try now().volume, 1)

        page.evaluateScript(Isolate.pause)
        XCTAssertFalse(try now().playing)

        // A live stream has no end: nothing to seek along, and still a volume.
        page.evaluateScript("video.duration = Infinity")
        seen = try now()
        XCTAssertNil(seen.timeline)
        XCTAssertEqual(seen.volume, 1)
        XCTAssertNil(FloatPlayer.Playback(nil))
    }

    func testOffUnlessTurnedOnAndOnlyForSearchsWindow() throws {
        let keys = [FloatPlayer.key, "float.style"]
        let saved = keys.map { Store.settings.object(forKey: $0) }
        let was = Float.player
        defer {
            for (key, value) in zip(keys, saved) { Store.settings.set(value, forKey: key) }
            Float.player = was
        }
        keys.forEach(Store.settings.removeObject)

        let prefs = Preferences()
        XCTAssertFalse(prefs.floatPlayer || Float.player)
        prefs.floatPlayer = true
        XCTAssertTrue(Float.player)
        XCTAssertTrue(Preferences().floatPlayer)

        let row = try XCTUnwrap(SettingsIndex.lines(of: "float.style").first { $0.id == FloatPlayer.key })
        for query in ["scrub", "volume", "picture in picture"] {
            XCTAssertTrue(SettingsIndex.find(query).contains { $0.id == row.id }, query)
        }
        XCTAssertTrue(SettingsIndex.applies(row, prefs))
        prefs.floatStyle = .system
        XCTAssertFalse(SettingsIndex.applies(row, prefs))
    }
}
