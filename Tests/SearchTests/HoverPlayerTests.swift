import SwiftUI
import WebKit
import XCTest
@testable import Search

@MainActor final class HoverPlayerTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    func testTimeline() throws {
        XCTAssertNil(MediaTimeline(0, .infinity))
        XCTAssertNil(MediaTimeline(.nan, 90))
        XCTAssertNil(MediaTimeline(0, 0))
        let sample = try XCTUnwrap(SpotifyBridge.timing("41500|200000"))
        XCTAssertEqual(sample.position, 41.5)
        XCTAssertEqual(sample.target(-0.5), 0)
        XCTAssertEqual(sample.target(0.8), 160)
        XCTAssertEqual(sample.target(2), 200)
        XCTAssertEqual(MediaTimeline.clock(3661), "1:01:01")
        XCTAssertTrue(SpotifyBridge.seekScript(12.25).contains("12250 / 1000"))
    }

    func testSpotifySeeking() async throws {
        var seeks: [Double] = []
        var source = SpotifySource.quiet
        source.running = { 42 }
        source.permission = { _, _ in .allowed }
        source.query = { .playing(SpotifyTrack(title: "Track", artist: "Artist")) }
        source.timeline = { MediaTimeline(15, 180) }
        source.seek = { seeks.append($0) }
        let player = SpotifyPlayer(source: source)
        player.seekFromRow(1)
        await player.refresh()
        let timing = await player.timingFromRow()
        XCTAssertEqual(timing?.duration, 180)
        player.seekFromRow(120)
        player.pauseFromRow()
        player.seekFromRow(21)
        player.seekFromRow(.nan)
        player.close()
        player.seekFromRow(80)
        XCTAssertEqual(seeks, [120, 21])
    }

    func testWebMediaControls() async throws {
        guard let fixture = ProcessInfo.processInfo.environment["SEARCH_SILENT_VIDEO"] else { throw XCTSkip("Supply a silent 30-second MP4") }
        _ = NSApplication.shared
        let tab = Tab(bench: true)
        let web = tab.web
        web.frame = NSRect(x: 0, y: 0, width: 500, height: 320)
        let window = NSWindow(contentRect: web.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = web
        defer { window.contentView = nil }
        let movie = try Data(contentsOf: URL(fileURLWithPath: fixture)).base64EncodedString()
        web.loadHTMLString("<video muted playsinline preload=auto src='data:video/mp4;base64,\(movie)'></video>",
                           baseURL: URL(string: "https://video.example/"))
        for _ in 0..<200 {
            if (try? await web.evaluateJavaScript("document.querySelector('video')?.readyState >= 2")) as? Bool == true { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        _ = try await web.callAsyncJavaScript("let v=document.querySelector('video'); v.muted=true; v.play().catch(()=>{}); return true", contentWorld: Web.world)
        let result = await WebPlayback.current(tab)
        let media = try XCTUnwrap(result)
        media.setVolume(0.42)
        let level = try await web.evaluateJavaScript("document.querySelector('video').volume") as? Double
        XCTAssertEqual(level ?? -1, 0.42, accuracy: 0.01)
        let time = try XCTUnwrap(media.timeline)
        XCTAssertEqual(time.duration, 30, accuracy: 0.3)
        _ = try await web.callAsyncJavaScript("return " + Player.still, contentWorld: Web.world)
        for expected in [24.0, 14.0, 4.5] {
            media.seek(expected)
            try await Task.sleep(for: .milliseconds(180))
            let current = await WebPlayback.current(tab)
            XCTAssertEqual(current?.timeline?.position ?? -1, expected, accuracy: 0.3)
        }
        _ = try await web.evaluateJavaScript("document.querySelector('video').remove(); true")
        let stale = try await web.callAsyncJavaScript(WebPlayback.move, arguments: ["token": media.token, "seconds": 20], contentWorld: Web.world)
        XCTAssertEqual(stale as? Bool, false)
    }

    func testCardLayout() async throws {
        _ = NSApplication.shared
        for appearanceName: NSAppearance.Name in [.aqua, .darkAqua] {
            for width: CGFloat in [135, 230, 320] {
                let card = PlaybackCard(title: "Probability Class 12 • Lesson 4", subtitle: "Study sessions",
                                        icon: nil, monogram: "Y", paused: false, timing: MediaTimeline(1180, 2045),
                                        dragging: .constant(false), open: {}, close: {}, play: {}, seek: { _ in }, volume: 0.9)
                let host = NSHostingView(rootView: card.frame(width: width))
                host.appearance = NSAppearance(named: appearanceName)
                let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: width, height: 68),
                                      styleMask: .borderless, backing: .buffered, defer: false)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(60))
                XCTAssertEqual(host.bounds.width, width, accuracy: 1)
                XCTAssertEqual(host.bounds.height, 68, accuracy: 1)
            }
        }
    }

    func testMotionReducedHonoursReduceAnimations() {
        let wasInstant = Motion.instant
        let wasTestReduce = Motion.testReduceMotion
        defer {
            Motion.instant = wasInstant
            Motion.testReduceMotion = wasTestReduce
        }
        Motion.testReduceMotion = false
        Motion.instant = false
        XCTAssertFalse(Motion.reduced)
        XCTAssertNotNil(Motion.glide)
        Motion.instant = true
        XCTAssertTrue(Motion.reduced)
        XCTAssertNil(Motion.glide)
        XCTAssertNil(Motion.quick)
    }
}
