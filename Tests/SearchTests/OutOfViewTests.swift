import AppKit
import XCTest
@testable import Search

/// Automatically pop out the playing video when… › I scroll down the page,
/// and › Another app covers the video (OutOfView.swift): how much of a video
/// can be seen, which windows count as covering it, and the switches.
@MainActor
final class OutOfViewTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    private let video = CGRect(x: 100, y: 500, width: 640, height: 360)

    func testAllOfItInSight() {
        XCTAssertEqual(OutOfView.seen(video, within: screen, screens: [screen], over: []), 1, accuracy: 0.001)
    }

    func testScrolledPartWayOutOfThePage() {
        // The page's part of the window ends a third of the way down the video.
        let page = CGRect(x: 0, y: 740, width: 1600, height: 260)
        XCTAssertEqual(OutOfView.seen(video, within: page, screens: [screen], over: []), 120.0 / 360, accuracy: 0.03)
        XCTAssertTrue(OutOfView.away(OutOfView.seen(video, within: page, screens: [screen], over: [])))
    }

    func testCoveredByWindowsThatOverlap() {
        // Two windows over the left of the video, over each other: 60% of it.
        let one = CGRect(x: 0, y: 0, width: 300, height: 1000)
        let two = CGRect(x: 200, y: 400, width: 284, height: 600)
        let seen = OutOfView.seen(video, within: screen, screens: [screen], over: [one, two])
        XCTAssertEqual(seen, 0.4, accuracy: 0.03)
        XCTAssertTrue(OutOfView.away(seen))
        // A window over a corner leaves most of it.
        let corner = CGRect(x: 600, y: 760, width: 400, height: 400)
        XCTAssertFalse(OutOfView.away(OutOfView.seen(video, within: screen, screens: [screen], over: [corner])))
    }

    func testOutAtFortyFivePercentHidden() {
        // The video's top scrolled out of the page by 44%, then by 46%: on
        // a grid of 24 rows, 10 rows out of sight (41.7%) and 11 (45.8%).
        func page(hiding rows: Double) -> CGRect {
            CGRect(x: 0, y: 0, width: 1600, height: video.maxY - rows * 15)
        }
        XCTAssertFalse(OutOfView.away(OutOfView.seen(video, within: page(hiding: 10), screens: [screen], over: [])))
        XCTAssertTrue(OutOfView.away(OutOfView.seen(video, within: page(hiding: 11), screens: [screen], over: [])))
        XCTAssertFalse(OutOfView.away(0.56))
        XCTAssertTrue(OutOfView.away(0.55))
        XCTAssertTrue(OutOfView.away(0))
    }

    func testOffEveryScreen() {
        let moved = video.offsetBy(dx: 1300, dy: 0)
        XCTAssertEqual(OutOfView.seen(moved, within: moved, screens: [screen], over: []), 200.0 / 640, accuracy: 0.03)
        XCTAssertEqual(OutOfView.seen(.zero, within: screen, screens: [screen], over: []), 0)
    }

    func testWhichWindowsCover() {
        func window(_ layer: Int, owner: String = "Notes", pid: Int = 1, alpha: Double = 1) -> [String: Any] {
            [kCGWindowLayer as String: layer, kCGWindowOwnerName as String: owner, kCGWindowOwnerPID as String: pid,
             kCGWindowAlpha as String: alpha,
             kCGWindowBounds as String: ["X": 10.0, "Y": 20.0, "Width": 300.0, "Height": 200.0]]
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        XCTAssertEqual(OutOfView.frame(window(0)), CGRect(x: 10, y: top - 220, width: 300, height: 200))
        XCTAssertNotNil(OutOfView.frame(window(3)), "another app's floating window covers too")
        XCTAssertNil(OutOfView.frame(window(Int(CGWindowLevelForKey(.dockWindow)))), "the Dock")
        XCTAssertNil(OutOfView.frame(window(25)), "the menu bar, notifications")
        XCTAssertNil(OutOfView.frame(window(0, alpha: 0)), "a window nobody can see")
        XCTAssertNil(OutOfView.frame(window(3, owner: "PIPAgent")), "picture in picture itself")
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        XCTAssertNil(OutOfView.frame(window(3, owner: "Search", pid: me)), "Search's own floating video")
        XCTAssertNotNil(OutOfView.frame(window(0, owner: "Search", pid: me)), "another Search window")
    }

    func testEachSwitchOnlyItsOwnCause() {
        typealias S = OutOfView.Sight
        let scrolled = S(seen: 0.3, inPage: 0.3, clear: 1)
        let covered = S(seen: 0.3, inPage: 1, clear: 0.3)
        let some = S(seen: 0.5, inPage: 0.75, clear: 0.75)   // a quarter each
        XCTAssertEqual(OutOfView.why(scrolled, scrolls: true, covers: false), .scrolled)
        XCTAssertNil(OutOfView.why(scrolled, scrolls: false, covers: true), "scrolled away is no window's doing")
        XCTAssertEqual(OutOfView.why(covered, scrolls: false, covers: true), .covered)
        XCTAssertNil(OutOfView.why(covered, scrolls: true, covers: false), "covered is not scrolled")
        XCTAssertEqual(OutOfView.why(scrolled, scrolls: true, covers: true), .scrolled)
        XCTAssertEqual(OutOfView.why(covered, scrolls: true, covers: true), .covered)
        XCTAssertEqual(OutOfView.why(some, scrolls: true, covers: true), .covered, "both on, what the two hide together")
        XCTAssertNil(OutOfView.why(some, scrolls: true, covers: false))
        XCTAssertNil(OutOfView.why(some, scrolls: false, covers: true))
        XCTAssertNil(OutOfView.why(scrolled, scrolls: false, covers: false))
    }

    /// Each switch alone, measured: what the other one is for doesn't count.
    func testEachSwitchMeasuresOnlyItsOwnCause() {
        let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let view = CGRect(x: 100, y: 100, width: 1000, height: 800)
        func why(_ video: CGRect, in view: CGRect = view, over: [CGRect] = [], scrolls: Bool, covers: Bool) -> OutOfView.Why? {
            OutOfView.why(OutOfView.sight(video, within: view, screens: [screen], over: over), scrolls: scrolls, covers: covers)
        }
        // Scrolled up two pages: its place is past the top of the screen.
        let gone = CGRect(x: 200, y: 2500, width: 640, height: 360)
        XCTAssertEqual(why(gone, scrolls: true, covers: false), .scrolled)
        XCTAssertNil(why(gone, scrolls: false, covers: true), "scrolled past the screen's edge, no window covers it")
        // A window over the place it was scrolled to, outside the page.
        let above = CGRect(x: 200, y: 910, width: 640, height: 80)
        XCTAssertNil(why(above, over: [above], scrolls: false, covers: true), "covered where it can't be seen anyway")

        // The window half past the screen's right edge, nothing scrolled.
        let edge = CGRect(x: 1100, y: 100, width: 1000, height: 800)
        let half = CGRect(x: 1280, y: 300, width: 640, height: 360)
        XCTAssertNil(why(half, in: edge, scrolls: true, covers: false), "the page wasn't scrolled")
        XCTAssertEqual(why(half, in: edge, scrolls: false, covers: true), .covered)

        // Another app's window over most of it.
        let inside = CGRect(x: 200, y: 300, width: 640, height: 360)
        XCTAssertEqual(why(inside, over: [inside.insetBy(dx: 40, dy: 20)], scrolls: false, covers: true), .covered)
        XCTAssertNil(why(inside, over: [inside.insetBy(dx: 40, dy: 20)], scrolls: true, covers: false))
        XCTAssertNil(why(inside, scrolls: true, covers: true))
    }

    /// A quarter scrolled away and a quarter covered: the two together take
    /// it out, and measured again where it was, they still do. Counting the
    /// window alone there sent it back and out again, over and over.
    func testWhatTookItOutKeepsItOut() {
        let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let view = CGRect(x: 100, y: 100, width: 1000, height: 800)
        let video = CGRect(x: 200, y: 630, width: 640, height: 360)
        let over = [CGRect(x: 200, y: 630, width: 640, height: 90)]
        let sight = OutOfView.sight(video, within: view, screens: [screen], over: over)
        XCTAssertEqual(sight.inPage, 0.75, accuracy: 0.001)
        XCTAssertEqual(sight.seen, 0.5, accuracy: 0.001)
        XCTAssertEqual(sight.clear, 0.75, accuracy: 0.001)
        XCTAssertEqual(OutOfView.why(sight, scrolls: true, covers: true), .covered)
        let uncovered = OutOfView.sight(video, within: view, screens: [screen], over: [])
        XCTAssertNil(OutOfView.why(uncovered, scrolls: true, covers: true), "and uncovered, it goes back")
    }

    func testScrollingASwitchOfItsOwnAndOffUnlessTurnedOn() {
        let keys = ["float.leave", "float.away", OutOfView.scrollKey, "float.style"]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer {
            for (key, value) in saved { Store.settings.set(value, forKey: key) }
            NativePiP.allowEverywhere()
        }
        keys.forEach(Store.settings.removeObject(forKey:))
        let prefs = Preferences()
        XCTAssertFalse(prefs.floatsScrolled)
        XCTAssertFalse(NativePiP.allowed, "Search's window chosen, and no page lets a video into picture in picture")

        // Switching apps, which counts a window covering it, takes no
        // picture in picture: covered, it goes where Settings says.
        prefs.floatOwn = .tabsOrApps
        XCTAssertFalse(NativePiP.allowed)

        prefs.floatOwn = .never
        prefs.floatsScrolled = true
        let read = Preferences()
        XCTAssertTrue(read.floatsScrolled)
        XCTAssertFalse(read.floatsOnLeave || read.floatsAway, "switching tabs and apps keep their own switches")
        XCTAssertTrue(NativePiP.allowed, "a video scrolled away goes into picture in picture")
        prefs.floatOwn = .tabsOrApps
        prefs.floatOwn = .never
        XCTAssertTrue(Preferences().floatsScrolled, "the others turned on and off leave it alone")
    }

    func testFindable() {
        for words in ["scroll", "covered", "pop out", "switch tabs"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "float.own" }, words)
        }
    }
}
