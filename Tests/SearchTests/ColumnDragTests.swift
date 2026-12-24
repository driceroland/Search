import AppKit
import Combine
import SwiftUI
import XCTest
@testable import Search

/// The column's edge and the side panel's handle, pulled: what they move
/// follows the pointer, and the setting is written once, when it is let go.
/// Written on every step, each one was a write to the settings and a change
/// heard by every window and everything in it.
@MainActor
final class ColumnDragTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?
    private var bag: Set<AnyCancellable> = []
    private var published = 0
    private var heard = 0
    private var written = 0

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        bag.removeAll()
        for window in windows { window.contentView = nil; window.close() }
        for browser in browsers { browser.closeAll() }
        restorePreferences?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        windows.removeAll()
        browsers.removeAll()
        try await settle()
        try await super.tearDown()
    }

    func testArcWidthTapsOnlyOnEnteringTheStop() {
        var taps = 0
        var detent = SideBar.ArcWidthDetent(start: 216)
        func pull(_ wanted: CGFloat) -> CGFloat {
            detent.width(wanted) { taps += 1 }
        }
        XCTAssertEqual(pull(227), 228)
        XCTAssertEqual(pull(230), 232)
        XCTAssertTrue(detent.accented)
        XCTAssertEqual(pull(232), 232)
        XCTAssertEqual(pull(234), 232)
        XCTAssertEqual(taps, 1)
        XCTAssertEqual(pull(235), 232 + 4.0 / 3, accuracy: 0.0001)
        XCTAssertFalse(detent.accented)
        XCTAssertEqual(pull(234), 232)
        XCTAssertFalse(detent.accented, "A little wavering does not trigger a second accent")
        XCTAssertEqual(taps, 1)
        XCTAssertEqual(pull(236), 232 + 8.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(pull(234), 232)
        XCTAssertTrue(detent.accented)
        XCTAssertEqual(taps, 2)
        XCTAssertEqual(pull(230), 232)
        XCTAssertEqual(pull(229), 232 - 4.0 / 3, accuracy: 0.0001)
        XCTAssertFalse(detent.accented)
        XCTAssertEqual(taps, 2)
        XCTAssertEqual(pull(227), 228)
        XCTAssertEqual(pull(230), 232)
        XCTAssertEqual(taps, 3, "A fresh approach gives another tap")
    }

    func testArcWidthLeavingAnAlreadyCorrectWidthDoesNotAccent() {
        for direction: CGFloat in [-1, 1] {
            var detent = SideBar.ArcWidthDetent(start: Metrics.side)
            var previous = Metrics.side
            var taps = 0
            for quarter in 0...160 {
                let distance = CGFloat(quarter) / 4
                let wanted = Metrics.side + direction * distance
                let width = detent.width(wanted) { taps += 1 }
                let step = direction * (width - previous)
                XCTAssertGreaterThanOrEqual(step, -0.0001)
                XCTAssertLessThanOrEqual(step, 1.0 / 3 + 0.0001, "The continuous shoulder bounds the pull")
                XCTAssertFalse(detent.accented, "Picking up the already aligned edge and leaving never accents")
                if distance <= 2 {
                    XCTAssertEqual(width, Metrics.side)
                } else if distance >= 8 {
                    XCTAssertEqual(width, wanted)
                }
                previous = width
            }
            XCTAssertEqual(taps, 0)
            XCTAssertEqual(detent.width(Metrics.side + direction * 2) { taps += 1 }, Metrics.side)
            XCTAssertTrue(detent.accented)
            XCTAssertEqual(taps, 1, "Only the new entry accents")
        }
    }

    func testArcWidthCoalescedEventsAndReversalsStayContinuous() {
        var detent = SideBar.ArcWidthDetent(start: Metrics.side)
        var taps = 0
        var previousRaw = Metrics.side
        var previousWidth = previousRaw
        // The same positional curve applies forwards, backwards and across
        // the stop. A fast input event can skip the band altogether.
        for raw: CGFloat in [233, 234, 239, 236, 234, 233, 228, 230, 229,
                              231, 220, 244, 234, 230, 224, 232] {
            let width = detent.width(raw) { taps += 1 }
            XCTAssertLessThanOrEqual(abs(width - previousWidth),
                                     abs(raw - previousRaw) * (4.0 / 3) + 0.0001)
            previousRaw = raw
            previousWidth = width
        }
        XCTAssertEqual(taps, 4)
    }

    func testArcWidthPickingUpASavedShoulderDoesNotJump() {
        for sign: CGFloat in [-1, 1] {
            for quarter in 1...31 {
                let start = Metrics.side + sign * CGFloat(quarter) / 4
                for direction: CGFloat in [-1, 1] {
                    var detent = SideBar.ArcWidthDetent(start: start)
                    var previous = detent.width(start) { XCTFail("No accent at pickup") }
                    XCTAssertEqual(previous, start, accuracy: 0.0001)
                    for step in 1...60 {
                        let wanted = start + direction * CGFloat(step) / 4
                        let next = detent.width(wanted) {}
                        let distance = direction * (next - previous)
                        XCTAssertGreaterThanOrEqual(distance, -0.0001)
                        XCTAssertLessThanOrEqual(distance, 1.0 / 3 + 0.0001)
                        previous = next
                    }
                }
            }
        }
    }

    func testArcEdgeAccentAnimatesEntryOnlyAndRespectsReduceMotion() {
        let saved = (Motion.instant, Motion.testReduceMotion)
        defer { (Motion.instant, Motion.testReduceMotion) = saved }
        Motion.instant = false
        Motion.testReduceMotion = false
        let entering = SideBar.arcEdgeFeedback(aligned: true)
        let leaving = SideBar.arcEdgeFeedback(aligned: false)
        XCTAssertEqual(entering.width, 2)
        XCTAssertEqual(entering.opacity, 0.8)
        XCTAssertNotNil(entering.animation)
        XCTAssertEqual(leaving.width, 1)
        XCTAssertEqual(leaving.opacity, 0.4)
        XCTAssertNil(leaving.animation, "No second animation on leaving the stop")
        Motion.testReduceMotion = true
        XCTAssertNil(SideBar.arcEdgeFeedback(aligned: true).animation)
        Motion.testReduceMotion = false
        Motion.instant = true
        XCTAssertNil(SideBar.arcEdgeFeedback(aligned: true).animation)
    }

    func testArcEdgeRevealMovesOnlyVerticallyAndRespectsReduceMotion() {
        let saved = (Motion.instant, Motion.testReduceMotion)
        defer { (Motion.instant, Motion.testReduceMotion) = saved }
        Motion.instant = false
        Motion.testReduceMotion = false
        XCTAssertNotNil(SideBar.arcEdgeLengthAnimation)
        let rect = CGRect(x: 0, y: 8, width: 2, height: 584)
        for progress: CGFloat in [0, 0.25, 0.5, 0.75, 1] {
            let path = SideBar.ArcEdgeReveal(progress: progress).path(in: rect).boundingRect
            XCTAssertEqual(path.height, 40 + (584 - 40) * progress, accuracy: 0.001)
            XCTAssertEqual(path.midY, rect.midY, accuracy: 0.001)
            XCTAssertEqual(path.width, 2, accuracy: 0.001)
            XCTAssertEqual(path.midX, rect.midX, accuracy: 0.001)
        }
        Motion.testReduceMotion = true
        XCTAssertNil(SideBar.arcEdgeLengthAnimation)
        Motion.testReduceMotion = false
        Motion.instant = true
        XCTAssertNil(SideBar.arcEdgeLengthAnimation)
    }

    /// The actual AppKit window: the marker reveals from the middle while
    /// the width immediately follows a coalesced drag. Letting go early
    /// must return to the idle pill rather than restarting the reveal.
    func testArcEdgeRevealTracksCoalescedInputAndRelease() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize, prefs.look, prefs.cards,
                     Motion.instant, Motion.testReduceMotion)
        defer { (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize, prefs.look, prefs.cards,
                 Motion.instant, Motion.testReduceMotion) = saved }
        prefs.arcSidebar = true
        prefs.pinSize = .compact
        prefs.sidePosition = .left
        prefs.look = .dark
        prefs.cards = true
        Motion.instant = false
        for reduced in [false, true] {
            Motion.testReduceMotion = reduced
            let start: CGFloat = 260
            prefs.sideWidth = start
            let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
            window.appearance = NSAppearance(named: .darkAqua)
            browser.window = window
            try await settle()
            func point(_ travel: CGFloat) -> NSPoint {
                NSPoint(x: start - 3 + travel, y: 300)
            }
            func hover(_ around: CGFloat) throws {
                let cursor = try XCTUnwrap(edgeCursor(in: window, around: around))
                let frame = cursor.convert(cursor.bounds, to: nil)
                cursor.resync(pointer: NSPoint(x: frame.midX, y: frame.midY))
                XCTAssertTrue(cursor.inside)
            }
            let tag = reduced ? "reduced" : "normal"
            try hover(start)
            try await Task.sleep(for: .milliseconds(30))
            let idle = try markerSize(in: window, around: start, save: "reveal-\(tag)-idle")
            XCTAssertEqual(idle.height, Grip.lit, accuracy: 2)
            try await send(.leftMouseDown, at: point(0), in: window)
            let anchor = ProcessInfo.processInfo.systemUptime
            try sendNow(.leftMouseDragged, at: point(4), in: window)
            var heights: [CGFloat] = []
            for frame in 0..<12 {
                if frame == 1 { try sendNow(.leftMouseDragged, at: point(16), in: window) }
                if frame == 2 { try sendNow(.leftMouseDragged, at: point(22), in: window) }
                try await Task.sleep(for: .milliseconds(12))
                let travel: CGFloat = frame == 0 ? 4 : frame == 1 ? 16 : 22
                let shot = try markerSize(in: window, around: start + travel,
                                          save: [0, 1, 2, 5, 11].contains(frame) ? "reveal-\(tag)-held-\(frame)" : nil)
                heights.append(shot.height)
                XCTAssertEqual(shot.centre, idle.centre + travel, accuracy: 1.5,
                               "Only the visual length animates, not its x position")
                XCTAssertEqual(shot.width, 1, accuracy: 0.5)
                XCTAssertLessThanOrEqual(shot.peak, 0.62)
            }
            print("arc reveal \(tag), \(Int((ProcessInfo.processInfo.systemUptime - anchor) * 1000))ms: \(heights)")
            XCTAssertEqual(heights.last ?? 0, 584, accuracy: 2)
            XCTAssertEqual(try XCTUnwrap(browser.columnRows).width, start + 22 - 20, accuracy: 1)
            if reduced {
                XCTAssertTrue(heights.allSatisfy { $0 >= 582 }, "Reduce Motion reveals instantly")
            } else {
                XCTAssertTrue(heights.contains { $0 > Grip.lit + 3 && $0 < 580 },
                              "At least one actual frame has an intermediate length")
                for (earlier, later) in zip(heights, heights.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(later, earlier - 1, "The reveal never restarts as the hand moves")
                }
            }
            try sendNow(.leftMouseUp, at: point(22), in: window)
            // AppKit's hidden window has no physical pointer. Supply one
            // inside its actual tracking rectangle on release.
            try await Task.sleep(for: .milliseconds(18))
            try hover(start + 22)
            try await settle()
            try hover(start + 22)
            try await Task.sleep(for: .milliseconds(20))
            let released = try markerSize(in: window, around: start + 22, save: "reveal-\(tag)-released")
            XCTAssertEqual(released.height, Grip.lit, accuracy: 2)
            XCTAssertEqual(released.centre, idle.centre + 22, accuracy: 1.5)
            XCTAssertEqual(released.width, 1, accuracy: 0.5)
            XCTAssertEqual(prefs.sideWidth, start + 22, accuracy: 1)
            // Pick the edge up again and let go before the 110ms reveal
            // could finish. No delayed growth or extra preference write.
            try await send(.leftMouseDown, at: point(22), in: window)
            try sendNow(.leftMouseDragged, at: point(26), in: window)
            try await Task.sleep(for: .milliseconds(16))
            try sendNow(.leftMouseUp, at: point(26), in: window)
            try await Task.sleep(for: .milliseconds(18))
            try hover(start + 26)
            try await settle()
            try hover(start + 26)
            try await Task.sleep(for: .milliseconds(20))
            let quickRelease = try markerSize(in: window, around: start + 26, save: "reveal-\(tag)-quick-release")
            XCTAssertEqual(quickRelease.height, Grip.lit, accuracy: 2)
            XCTAssertEqual(quickRelease.centre, idle.centre + 26, accuracy: 1.5)
            XCTAssertEqual(quickRelease.width, 1, accuracy: 0.5)
            XCTAssertEqual(prefs.sideWidth, start + 26, accuracy: 1)
            window.contentView = nil
        }
    }

    private func markerSize(in window: NSWindow, around: CGFloat, save: String? = nil) throws
        -> (centre: CGFloat, width: CGFloat, height: CGFloat, peak: CGFloat) {
        let view = try XCTUnwrap(window.contentView)
        view.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / view.bounds.width
        let y = rep.pixelsHigh / 2
        let lo = max(0, Int((around - 18) * scale))
        let hi = min(rep.pixelsWide - 1, Int((around + 18) * scale))
        // Reading the neutral greys directly from the RGBA bitmap avoids
        // allocating an NSColor for every pixel of a 600pt long stroke.
        // Fall back to the standard conversion for other bitmap formats.
        let stride = rep.samplesPerPixel
        let first = rep.hasAlpha && rep.bitmapFormat.contains(.alphaFirst) ? 1 : 0
        let bytes = rep.bitsPerSample == 8 && !rep.isPlanar && stride >= 3
            && rep.bitsPerPixel == stride * 8 ? rep.bitmapData : nil
        func luma(_ x: Int, _ y: Int) -> CGFloat {
            if let bytes {
                let i = y * rep.bytesPerRow + x * stride + first
                return CGFloat(Int(bytes[i]) + Int(bytes[i + 1]) + Int(bytes[i + 2])) / 765
            }
            guard let colour = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return 0 }
            return (colour.redComponent + colour.greenComponent + colour.blueComponent) / 3
        }
        let x = try XCTUnwrap((lo...hi).max(by: { luma($0, y) < luma($1, y) }))
        let peak = luma(x, y)
        XCTAssertGreaterThan(peak, 0.27, "The neutral marker is visible")
        var left = x, right = x, low = y, high = y
        while left > lo && luma(left - 1, y) > 0.27 { left -= 1 }
        while right < hi && luma(right + 1, y) > 0.27 { right += 1 }
        while low > 0 && luma(x, low - 1) > 0.27 { low -= 1 }
        while high < rep.pixelsHigh - 1 && luma(x, high + 1) > 0.27 { high += 1 }
        if let save, let folder = ProcessInfo.processInfo.environment["SEARCH_ARC_EDGE_FRAME_SHOTS"] {
            try rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent(save + ".png"))
        }
        return (CGFloat(left + right + 1) / (2 * scale), CGFloat(right - left + 1) / scale,
                CGFloat(high - low + 1) / scale, peak)
    }

    func testArcEdgeSnapsOnEitherSideAndSavesOnRelease() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize)
        defer { (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize) = saved }
        prefs.arcSidebar = true
        for side in [SidebarPosition.left, .right] {
            prefs.sidePosition = side
            prefs.pinSize = .compact
            prefs.sideWidth = 212
            let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
            browser.window = window
            try await settle()
            func point(_ width: CGFloat) -> NSPoint {
                NSPoint(x: side == .left ? width - 3 : 1000 - width + 3, y: 300)
            }
            try await send(.leftMouseDown, at: point(212), in: window)
            for x in [220, 226, 230, 233] {
                try await send(.leftMouseDragged, at: point(CGFloat(x)), in: window)
            }
            // The page is clipped while held. Its frame reaches beyond
            // the right edge until release (ContentView.make(room:after:)).
            XCTAssertEqual(try XCTUnwrap(browser.columnRows).width, 212, accuracy: 1)
            XCTAssertEqual(prefs.sideWidth, 212)
            try await send(.leftMouseUp, at: point(233), in: window)
            try await settle()
            XCTAssertEqual(prefs.sideWidth, 232)
            let page = try XCTUnwrap(pageFrame(in: window))
            XCTAssertEqual(side == .left ? page.minX : 1000 - page.maxX, 232, accuracy: 1)
            window.contentView = nil
        }
    }

    func testArcEdgeLeavesAndReentersStopWhileHeldOnEitherSide() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize)
        defer { (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize) = saved }
        prefs.arcSidebar = true
        prefs.pinSize = .compact
        for side in [SidebarPosition.left, .right] {
            prefs.sidePosition = side
            prefs.sideWidth = 212
            let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
            browser.window = window
            try await settle()
            func point(_ width: CGFloat) -> NSPoint {
                NSPoint(x: side == .left ? width - 3 : 1000 - width + 3, y: 300)
            }
            try await send(.leftMouseDown, at: point(212), in: window)
            let steps: [(CGFloat, CGFloat)] = [(220, 220), (230, 232), (234, 232),
                                               (235, 232 + 4.0 / 3), (236, 232 + 8.0 / 3),
                                               (234, 232), (229, 232 - 4.0 / 3),
                                               (230, 232), (229, 232 - 4.0 / 3)]
            for (index, step) in steps.enumerated() {
                try await send(.leftMouseDragged, at: point(step.0), in: window)
                try await settle()
                XCTAssertEqual(try XCTUnwrap(browser.columnRows).width, step.1 - 20, accuracy: 1,
                               "\(side.rawValue), hand at \(step.0)")
                XCTAssertEqual(prefs.sideWidth, 212, "Nothing saved while held")
                if [1, 3, 4, 6].contains(index) {
                    try edgePicture(window, name: "arc-edge-\(side.rawValue)-\(index)")
                }
            }
            try await send(.leftMouseUp, at: point(229), in: window)
            try await settle()
            XCTAssertEqual(prefs.sideWidth, 232 - 4.0 / 3, accuracy: 0.1)
            let page = try XCTUnwrap(pageFrame(in: window))
            XCTAssertEqual(side == .left ? page.minX : 1000 - page.maxX, prefs.sideWidth, accuracy: 1)
            try edgePicture(window, name: "arc-edge-\(side.rawValue)-released")
            window.contentView = nil
        }
    }

    /// The held marker is sampled during an exit, not only after the
    /// animations have settled. The cursor's tracking area also changes
    /// hover as the snapped edge moves away from the pointer.
    func testArcEdgeDoesNotWidenWhileLeavingStop() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize, prefs.look, prefs.cards,
                     Motion.instant, Motion.testReduceMotion)
        defer { (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize, prefs.look, prefs.cards,
                 Motion.instant, Motion.testReduceMotion) = saved }
        prefs.arcSidebar = true
        prefs.pinSize = .compact
        prefs.look = .dark
        prefs.cards = true
        Motion.instant = false
        Motion.testReduceMotion = false
        for side in [SidebarPosition.left, .right] {
            prefs.sidePosition = side
            prefs.sideWidth = 212
            let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
            window.appearance = NSAppearance(named: .darkAqua)
            browser.window = window
            try await settle()
            func point(_ width: CGFloat) -> NSPoint {
                NSPoint(x: side == .left ? width - 3 : 1000 - width + 3, y: 300)
            }
            try await send(.leftMouseDown, at: point(212), in: window)
            try await send(.leftMouseDragged, at: point(230), in: window)
            try await settle()
            let around = side == .left ? CGFloat(232) : CGFloat(768)
            let passages: [(CGFloat, CGFloat, CGFloat)] = [(230, 234, 1), (234, 230, -1)]
            var pointer: CGFloat = 212
            for (approach, threshold, direction) in passages {
                try await send(.leftMouseDragged, at: point(approach), in: window)
                try await send(.leftMouseDragged, at: point(threshold), in: window)
                try await settle()
                let stop = try inkAtEdge(in: window, around: around)
                let strong = try XCTUnwrap(stop.runs.max(by: { $0.peak < $1.peak }))
                XCTAssertGreaterThan(strong.peak, 0.65, "The stop has its 2pt accent")
                XCTAssertGreaterThanOrEqual(strong.width, 1.5)
                let cursor = try XCTUnwrap(edgeCursor(in: window, around: around))
                let cursorFrame = cursor.convert(cursor.bounds, to: nil)
                cursor.resync(pointer: NSPoint(x: cursorFrame.midX, y: cursorFrame.midY))
                XCTAssertTrue(cursor.inside, "The edge is hovered before leaving")
                // Match a hand easing out of the stop in 1pt steps. The
                // previous fixed widths alone didn't catch an 8pt position
                // jump when the raw drag released the detent.
                var previousCentre = strong.centre
                for step in 1...8 {
                    pointer = threshold + direction * CGFloat(step)
                    try sendNow(.leftMouseDragged, at: point(pointer), in: window)
                    if step == 1 {
                        cursor.resync(pointer: NSPoint(x: side == .left ? 0 : 1000, y: 300))
                        XCTAssertFalse(cursor.inside)
                    }
                    var marker: EdgeInkRun?
                    for frame in 0..<4 {
                        try await Task.sleep(for: .milliseconds(12))
                        let name = (step == 1 || step == 8) && frame == 3
                            ? "leave-\(side.rawValue)-\(Int(threshold))-step\(step)" : nil
                        let shot = try inkAtEdge(in: window, around: around, save: name)
                        let line = try XCTUnwrap(shot.runs.max(by: { $0.peak < $1.peak }))
                        // Ignore the old frame before the first drag is
                        // rendered; the first changed frame must be quiet.
                        if step == 1, abs(line.centre - strong.centre) <= 0.25, line.peak > 0.62 {
                            continue
                        }
                        marker = line
                        for run in shot.runs {
                            XCTAssertLessThanOrEqual(run.width, max(1.5, 2 / shot.scale),
                                                     "\(side.rawValue), step \(step), frame \(frame)")
                            XCTAssertLessThanOrEqual(run.peak, 0.62, "No exit accent or hover grip")
                            XCTAssertLessThanOrEqual(abs(run.centre - previousCentre), 2.5,
                                                     "The held edge must follow a 1pt pull")
                            XCTAssertLessThanOrEqual(abs(run.centre - strong.centre), CGFloat(step) * 1.5 + 1,
                                                     "The first rendered departure follows the hand")
                        }
                    }
                    previousCentre = try XCTUnwrap(marker, "A new quiet line renders each step").centre
                }
                XCTAssertGreaterThan(abs(previousCentre - strong.centre), 8)
            }
            let heldWidth = try XCTUnwrap(browser.columnRows).width + 20
            try await send(.leftMouseUp, at: point(pointer), in: window)
            try await settle()
            XCTAssertEqual(prefs.sideWidth, heldWidth, accuracy: 1, "Letting go must not repay the rest at once")
            window.contentView = nil
        }
    }

    /// Reproduce the user's departure from a width that is already correct,
    /// not merely a stop entered in the same gesture. Keep the tracking
    /// area hovered on release, and send a coalesced movement too.
    func testArcEdgeFreshGrabAndMouseUpNeverPulseOnEitherSide() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize, prefs.look, prefs.cards,
                     Motion.instant, Motion.testReduceMotion)
        defer { (prefs.arcSidebar, prefs.sidePosition, prefs.pinSize, prefs.look, prefs.cards,
                 Motion.instant, Motion.testReduceMotion) = saved }
        prefs.arcSidebar = true
        prefs.pinSize = .compact
        prefs.look = .dark
        prefs.cards = true
        Motion.instant = false
        Motion.testReduceMotion = false
        for side in [SidebarPosition.left, .right] {
            prefs.sidePosition = side
            for direction: CGFloat in [-1, 1] {
                prefs.sideWidth = Metrics.side
                let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
                window.appearance = NSAppearance(named: .darkAqua)
                browser.window = window
                try await settle()
                let around = side == .left ? Metrics.side : 1000 - Metrics.side
                func point(_ travel: CGFloat) -> NSPoint {
                    let width = Metrics.side + direction * travel
                    return NSPoint(x: side == .left ? width - 3 : 1000 - width + 3, y: 300)
                }
                func hover(_ on: Bool = true) throws {
                    let cursor = try XCTUnwrap(edgeCursor(in: window, around: around))
                    let frame = cursor.convert(cursor.bounds, to: nil)
                    cursor.resync(pointer: NSPoint(x: on ? frame.midX : 0, y: frame.midY))
                    XCTAssertEqual(cursor.inside, on)
                }
                func neutral(_ name: String, requireInk: Bool = true) throws -> EdgeInkShot {
                    let shot = try inkAtEdge(in: window, around: around, save: name)
                    if requireInk { XCTAssertFalse(shot.runs.isEmpty, name) }
                    for run in shot.runs {
                        XCTAssertLessThanOrEqual(run.width, max(1.5, 2 / shot.scale), name)
                        XCTAssertLessThanOrEqual(run.peak, 0.62, name)
                    }
                    return shot
                }
                try hover()
                try await send(.leftMouseDown, at: point(0), in: window)
                let tag = "\(side.rawValue)-\(Int(direction))"
                // 1pt and 2pt remain in the magnetic band. There must not
                // be any accent on those frames while departing an idle stop.
                var previousCentre: CGFloat?
                var previousTravel: CGFloat = 0
                for travel: CGFloat in [1, 2, 8, 12, 8, 4] {
                    try sendNow(.leftMouseDragged, at: point(travel), in: window)
                    for frame in 0..<4 {
                        try await Task.sleep(for: .milliseconds(16))
                        let shot = try neutral("fresh-\(tag)-\(Int(travel))-\(frame)", requireInk: frame == 3)
                        if frame == 3 {
                            let centre = try XCTUnwrap(shot.runs.max(by: { $0.peak < $1.peak })).centre
                            if let previousCentre {
                                let change = travel - previousTravel
                                let movement = (centre - previousCentre) * (side == .left ? 1 : -1) * direction
                                XCTAssertGreaterThanOrEqual(movement * (change < 0 ? -1 : 1), -1)
                                XCTAssertLessThanOrEqual(abs(movement), abs(change) * 4 / 3 + 1,
                                                         "Coalesced movement cannot jump past the hand")
                            }
                            previousCentre = centre
                        }
                    }
                    previousTravel = travel
                }
                // A distinct approach now enters the stop, so the one
                // accent is allowed, and then the exit is quiet again.
                try await send(.leftMouseDragged, at: point(2), in: window)
                try await settle()
                let entry = try inkAtEdge(in: window, around: around, save: "fresh-\(tag)-reentry")
                XCTAssertTrue(entry.runs.contains { $0.width >= 1.5 && $0.peak > 0.65 })
                try await send(.leftMouseDragged, at: point(6), in: window)
                try await settle()
                try hover()
                let beforeRelease = try neutral("fresh-\(tag)-before-release")
                let heldCentre = try XCTUnwrap(beforeRelease.runs.max(by: { $0.peak < $1.peak })).centre
                let held = try XCTUnwrap(browser.columnRows).width + 20
                try sendNow(.leftMouseUp, at: point(6), in: window)
                // TestWorld's pointer is outside its hidden window. Supply
                // a point in the actual edge tracking area to model a real
                // pointer that stays over the handle after button-up.
                for frame in 0..<8 {
                    try await Task.sleep(for: .milliseconds(16))
                    try hover()
                    let shot = try neutral("fresh-\(tag)-mouse-up-\(frame)", requireInk: frame > 1)
                    if let line = shot.runs.max(by: { $0.peak < $1.peak }) {
                        XCTAssertEqual(line.centre, heldCentre, accuracy: 1, "Mouse-up keeps the drawn line in place")
                    }
                }
                XCTAssertEqual(prefs.sideWidth, held, accuracy: 1)
                try hover(false)
                try await settle()
                _ = try neutral("fresh-\(tag)-after-hover", requireInk: false)
                window.contentView = nil
            }
        }
    }

    private struct EdgeInkRun { let centre, width, peak: CGFloat }
    private struct EdgeInkShot { let runs: [EdgeInkRun]; let scale: CGFloat }

    /// The neutral dark window has no other bright ink at these three
    /// heights, so any wider/brighter strip is the held marker or grip.
    private func inkAtEdge(in window: NSWindow, around: CGFloat, save: String? = nil) throws -> EdgeInkShot {
        let view = try XCTUnwrap(window.contentView)
        view.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        if let save, let folder = ProcessInfo.processInfo.environment["SEARCH_ARC_EDGE_FRAME_SHOTS"] {
            try rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent(save + ".png"))
        }
        let scale = CGFloat(rep.pixelsWide) / view.bounds.width
        let lo = max(0, Int((around - 24) * scale))
        let hi = min(rep.pixelsWide, Int((around + 24) * scale))
        var runs: [EdgeInkRun] = []
        for fraction: CGFloat in [0.35, 0.5, 0.65] {
            let y = Int(CGFloat(rep.pixelsHigh) * fraction)
            var start: Int?
            var peak: CGFloat = 0
            for x in lo...hi {
                let colour = x < hi ? rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) : nil
                let luma = colour.map { ($0.redComponent + $0.greenComponent + $0.blueComponent) / 3 } ?? 0
                if luma > 0.27 {
                    if start == nil { start = x }
                    peak = max(peak, luma)
                } else if let first = start {
                    runs.append(EdgeInkRun(centre: CGFloat(first + x) / (2 * scale),
                                           width: CGFloat(x - first) / scale, peak: peak))
                    start = nil
                    peak = 0
                }
            }
        }
        return EdgeInkShot(runs: runs, scale: scale)
    }

    private func edgeCursor(in window: NSWindow, around: CGFloat) -> ResizeEdgeCursor.EdgeCursorView? {
        func find(_ view: NSView) -> ResizeEdgeCursor.EdgeCursorView? {
            if let edge = view as? ResizeEdgeCursor.EdgeCursorView,
               abs(edge.convert(edge.bounds, to: nil).midX - around) < 24 { return edge }
            for child in view.subviews {
                if let edge = find(child) { return edge }
            }
            return nil
        }
        return window.contentView.flatMap(find)
    }

    /// Optional neutral pictures through the production drag view.
    private func edgePicture(_ window: NSWindow, name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["SEARCH_ARC_EDGE_SHOTS"],
              let view = window.contentView else { return }
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }

    func testCompactArcFavouritesWrapWithNavigation() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        let saved = (prefs.arcSidebar, prefs.pinSize, prefs.addressPlace, prefs.extensionsAtTop,
                     prefs.hidesBack, prefs.hidesForward, prefs.hidesReload)
        defer {
            (prefs.arcSidebar, prefs.pinSize, prefs.addressPlace, prefs.extensionsAtTop,
             prefs.hidesBack, prefs.hidesForward, prefs.hidesReload) = saved
        }
        prefs.arcSidebar = true
        prefs.pinSize = .compact
        prefs.addressPlace = .side
        prefs.extensionsAtTop = false
        (prefs.hidesBack, prefs.hidesForward, prefs.hidesReload) = (false, false, false)
        var favourites: [Search.Tab] = []
        defer { for tab in favourites { browser.unpin(tab) } }
        for i in 0..<5 {
            browser.newTab()
            let tab = try XCTUnwrap(browser.tabs.last)
            tab.restore(url: try XCTUnwrap(URL(string: "about:blank#pin\(i)")), title: "Pin \(i)")
            browser.pin(tab)
            favourites.append(tab)
        }
        browser.newTab()
        let row = try XCTUnwrap(browser.active)
        row.restore(url: try XCTUnwrap(URL(string: "about:blank#row")), title: "Row")
        prefs.sideWidth = 176
        let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
        browser.window = window
        try await settle()
        func point(_ width: CGFloat) -> NSPoint {
            NSPoint(x: prefs.sidePosition == .left ? width - 3 : 1000 - width + 3, y: 300)
        }
        let start = try XCTUnwrap(SideBar.liveRows[row.id]).minY
        try await send(.leftMouseDown, at: point(176), in: window)
        // The tab below the five favourites should move by both rows at once.
        for width: CGFloat in [175, 173, 175, 176] {
            try await send(.leftMouseDragged, at: point(width), in: window)
            try await settle()
            let offset = try XCTUnwrap(SideBar.liveRows[row.id]).minY - start
            XCTAssertEqual(offset, width < 176 ? SideBar.helmRow + 55 : 0, accuracy: 1, "width \(width)")
        }
        try await send(.leftMouseUp, at: point(176), in: window)
    }

    func testColumnEdgeWritesItsWidthOnceAndThePageFollowsIt() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        prefs.sideWidth = Metrics.side
        let window = makeWindow(root: ContentView(browser: browser), width: 1000, height: 600)
        browser.window = window
        try await settle()
        let start = prefs.sideWidth
        XCTAssertEqual(try XCTUnwrap(pageFrame(in: window)).minX, start, accuracy: 1, "The page starts where the column ends")
        count(browser)

        let y = window.frame.height / 2
        let grab = NSPoint(x: start - 3, y: y)
        let steps = 12
        try await send(.leftMouseDown, at: grab, in: window)
        for step in 1...steps {
            try await send(.leftMouseDragged, at: NSPoint(x: grab.x + CGFloat(step) * 4, y: y), in: window)
        }
        let moved = CGFloat(steps) * 4
        let held = try XCTUnwrap(pageFrame(in: window))
        print("column edge, \(steps) steps held: \(published) settings published, \(heard) window changes, \(written) defaults written")
        XCTAssertEqual(held.minX, start + moved, accuracy: 1, "The page follows the edge while it is held")
        XCTAssertEqual(published, 0, "Nothing about the settings is published while the edge is held")
        XCTAssertEqual(heard, 0, "Nor is the window told")
        XCTAssertEqual(prefs.sideWidth, start, "The setting waits for the edge to be let go")

        try await send(.leftMouseUp, at: NSPoint(x: grab.x + moved, y: y), in: window)
        try await settle()
        XCTAssertEqual(prefs.sideWidth, start + moved, accuracy: 1, "Let go, the width is kept")
        XCTAssertEqual(published, 1, "and published once")
        XCTAssertEqual(try XCTUnwrap(pageFrame(in: window)).minX, start + moved, accuracy: 1,
                       "The page stays where the edge was let go")
    }

    func testSidePanelHandleWritesItsWidthOnce() async throws {
        let browser = makeBrowser()
        let prefs = browser.prefs
        prefs.sidePanelWidth = Preferences.sidePanelStart
        let start = prefs.sidePanelWidth
        var live: [CGFloat?] = []
        let panel = SidePanelBeside(browser: browser, prefs: prefs, onLeft: false, card: true, width: start,
                                    onDrag: { live.append($0) })
        let window = makeWindow(root: panel, width: Metrics.cardGap + start, height: 500)
        try await settle()
        count(browser)

        // The handle is the card's gap, on the panel's left: pulled left, the
        // panel is wider.
        let grab = NSPoint(x: Metrics.cardGap / 2, y: 250)
        let steps = 10
        try await send(.leftMouseDown, at: grab, in: window)
        for step in 1...steps {
            try await send(.leftMouseDragged, at: NSPoint(x: grab.x - CGFloat(step) * 4, y: 250), in: window)
        }
        let moved = CGFloat(steps) * 4
        print("side panel handle, \(steps) steps held: \(published) settings published, \(heard) window changes, \(written) defaults written")
        XCTAssertEqual(live.last ?? nil, start + moved, "The width as drawn follows the handle")
        XCTAssertEqual(published, 0, "Nothing about the settings is published while the handle is held")
        XCTAssertEqual(prefs.sidePanelWidth, start, "The setting waits for the handle to be let go")

        try await send(.leftMouseUp, at: NSPoint(x: grab.x - moved, y: 250), in: window)
        try await settle()
        XCTAssertEqual(prefs.sidePanelWidth, start + moved, "Let go, the width is kept")
        XCTAssertEqual(published, 1, "and published once")
        XCTAssertNil(live.last ?? nil, "and the window goes back to the setting")
    }

    // MARK: - helpers

    private func makeBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.splitView, prefs.sideWidth, prefs.sideHides, prefs.sidePanelWidth)
        restorePreferences = {
            (prefs.sidebar, prefs.splitView, prefs.sideWidth, prefs.sideHides, prefs.sidePanelWidth) = previous
        }
        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.prefs.sidebar = true
        browser.prefs.splitView = false
        browser.prefs.sideHides = false
        browser.folded = false
        // The welcome would lie over the whole window.
        browser.welcoming = false
        // A tab with somewhere to be: a blank one stands the address field
        // over the page.
        browser.tabs.last?.restore(url: URL(string: "about:blank#one")!, title: "one")
        return browser
    }

    private func count(_ browser: Browser) {
        published = 0
        heard = 0
        written = 0
        browser.prefs.objectWillChange.sink { [weak self] in self?.published += 1 }.store(in: &bag)
        browser.objectWillChange.sink { [weak self] in self?.heard += 1 }.store(in: &bag)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .sink { [weak self] _ in self?.written += 1 }.store(in: &bag)
    }

    private func makeWindow<V: View>(root: V, width: CGFloat, height: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root)
        window.orderFrontRegardless()
        windows.append(window)
        return window
    }

    /// Where the page's stage is, in the window.
    private func pageFrame(in window: NSWindow) -> CGRect? {
        func find(_ view: NSView) -> NSView? {
            if view is StageView { return view }
            for sub in view.subviews { if let found = find(sub) { return found } }
            return nil
        }
        window.contentView?.layoutSubtreeIfNeeded()
        guard let root = window.contentView, let stage = find(root) else { return nil }
        return stage.convert(stage.bounds, to: nil)
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) async throws {
        try sendNow(type, at: point, in: window)
        try await Task.sleep(for: .milliseconds(20))
    }

    private func sendNow(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: type == .leftMouseUp ? 0 : 1
        ))
        window.sendEvent(event)
    }
}
