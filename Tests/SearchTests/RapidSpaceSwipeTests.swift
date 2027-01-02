import AppKit
import XCTest
@testable import Search

/// Fresh trackpad strokes through the event path, without showing a window.
/// Do not drain the run loop between strokes: the first slide is still in flight.
@MainActor
final class RapidSpaceSwipeTests: XCTestCase {
    override class func setUp() { TestWorld.enter(); super.setUp() }

    private let swipe = SpaceSwipe.shared

    private func withBrowser(sidebar: Bool, count: Int = 4, wrap: Bool = false,
                             reduced: Bool = false, side: SidebarPosition = .left,
                             library: Bool = false, _ body: (Browser) throws -> Void) throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord(space: Space.firstID))
        let prefs = browser.prefs
        let old = (prefs.usesSpaces, prefs.sidebar, prefs.wrapSpaces, prefs.profilesInOneWindow, prefs.sidePosition)
        let oldMotion = Motion.testReduceMotion
        let oldLibrary = (prefs.downloadsOpening, prefs.bookmarksOpening, prefs.historyOpening, prefs.sideIcons, prefs.narrowed)
        defer {
            SwipeGlide.stop()
            swipe.land(browser)
            Browsers.discard(browser)
            (prefs.usesSpaces, prefs.sidebar, prefs.wrapSpaces, prefs.profilesInOneWindow, prefs.sidePosition) = old
            (prefs.downloadsOpening, prefs.bookmarksOpening, prefs.historyOpening, prefs.sideIcons, prefs.narrowed) = oldLibrary
            Motion.testReduceMotion = oldMotion
        }
        prefs.usesSpaces = true
        prefs.sidebar = sidebar
        prefs.wrapSpaces = wrap
        prefs.profilesInOneWindow = false
        prefs.sidePosition = side
        prefs.sideIcons = false
        prefs.narrowed = false
        prefs.downloadsOpening = library ? .column : .tab
        prefs.bookmarksOpening = library ? .column : .tab
        prefs.historyOpening = library ? .column : .tab
        Motion.testReduceMotion = reduced
        browser.spaces = [Space.first()] + (1..<count).map { Space(id: UUID(), name: "Swipe \($0)", colour: 0) }
        Browsers.open(browser, frame: NSRect(x: 0, y: 0, width: 900, height: 700), foreground: false)
        swipe.start(for: browser)
        try body(browser)
    }

    @discardableResult
    private func send(_ browser: Browser, phase: Int64, along: Double = 0, aside: Double = 0,
                      momentum: Int64 = 0, overTabs: Bool = true) throws -> Bool {
        let (x, y) = browser.prefs.sidebar ? (along, aside) : (aside, along)
        let cg = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                       wheel1: Int32(y), wheel2: Int32(x), wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: y)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: x)
        let event = try XCTUnwrap(NSEvent(cgEvent: cg))
        XCTAssertEqual(event.scrollingDeltaX, x, accuracy: 0.01)
        XCTAssertEqual(event.scrollingDeltaY, y, accuracy: 0.01)
        let window = try XCTUnwrap(browser.window)
        let sideX = browser.prefs.sidePosition == .right ? window.frame.width - 40 : 40
        let point = !overTabs ? NSPoint(x: window.frame.width / 2, y: window.frame.height / 2)
            : browser.prefs.sidebar ? NSPoint(x: sideX, y: window.frame.height / 2)
            : NSPoint(x: window.frame.width / 2, y: window.frame.height - Metrics.strip / 2)
        return swipe.feed(event, in: window, at: point)
    }

    private func stroke(_ browser: Browser, _ points: [Double], cancel: Bool = false) throws {
        try send(browser, phase: 128)
        try send(browser, phase: 1)
        for p in points { XCTAssertTrue(try send(browser, phase: 2, along: p)) }
        XCTAssertTrue(try send(browser, phase: cancel ? 8 : 4))
    }

    private func shown(_ browser: Browser) -> Int? {
        browser.spaces.firstIndex { $0.id == (browser.spaceComing ?? browser.spaceID) }
    }

    private func settle(_ browser: Browser) {
        SwipeGlide.stop()
        swipe.land(browser)
    }

    func testIntentionalReversalAndRapidChainsInBothLayouts() throws {
        for (sidebar, side) in [(true, SidebarPosition.left), (true, .right), (false, .left)] {
            try withBrowser(sidebar: sidebar, side: side) { browser in
                try stroke(browser, [-25, -50, -75]); XCTAssertEqual(shown(browser), 1)
                XCTAssertFalse(SwipeGlide.idle)
                try stroke(browser, [10, 60, 80]); XCTAssertEqual(shown(browser), 0)
                try stroke(browser, [-80, -70]); XCTAssertEqual(shown(browser), 1)
                try stroke(browser, [-80, -70]); XCTAssertEqual(shown(browser), 2)
                try stroke(browser, [80, 70]); XCTAssertEqual(shown(browser), 1)
                try stroke(browser, [-80, -70]); XCTAssertEqual(shown(browser), 2)
                settle(browser)
                XCTAssertEqual(browser.spaceID, browser.spaces[2].id)
                XCTAssertEqual(browser.spaceSwipe, 0, accuracy: 0.01)
            }
        }
    }

    func testShortRecoilAndItsMomentumNeverReverse() throws {
        for sidebar in [true, false] {
            try withBrowser(sidebar: sidebar) { browser in
                try stroke(browser, [-80, -70]); XCTAssertEqual(shown(browser), 1)
                let offset = browser.spaceSwipe
                try stroke(browser, [10, 10]); XCTAssertEqual(shown(browser), 1)
                if sidebar { XCTAssertEqual(browser.spaceSwipe, offset, accuracy: 0.01) }
                for phase in [Int64(1), 2, 3] {
                    XCTAssertTrue(try send(browser, phase: 0, along: 120, momentum: phase))
                    XCTAssertEqual(shown(browser), 1)
                }
                settle(browser)
                XCTAssertEqual(browser.spaceID, browser.spaces[1].id)
            }
        }
    }

    func testReverseCancellationAndReducedMotion() throws {
        for sidebar in [true, false] {
            for reduced in [true, false] {
                try withBrowser(sidebar: sidebar, reduced: reduced) { browser in
                    try stroke(browser, [-80, -70]); XCTAssertEqual(shown(browser), 1)
                    try stroke(browser, [80, 70], cancel: true); XCTAssertEqual(shown(browser), 1)
                    try stroke(browser, [80, 70]); XCTAssertEqual(shown(browser), 0)
                    settle(browser)
                    XCTAssertEqual(browser.spaceID, browser.spaces[0].id)
                }
            }
        }
    }

    func testTwoSpacesWrapAndNoWrap() throws {
        for sidebar in [true, false] {
            for wrap in [true, false] {
                try withBrowser(sidebar: sidebar, count: 2, wrap: wrap) { browser in
                    try stroke(browser, [-80, -70]); XCTAssertEqual(shown(browser), 1)
                    try stroke(browser, [80, 70]); XCTAssertEqual(shown(browser), 0)
                    if wrap {
                        try stroke(browser, [80, 70]); XCTAssertEqual(shown(browser), 1)
                        try stroke(browser, [80, 70]); XCTAssertEqual(shown(browser), 0)
                    } else {
                        try stroke(browser, [80, 70]); XCTAssertEqual(shown(browser), 0)
                    }
                    settle(browser)
                    XCTAssertFalse(browser.makingSpace)
                    XCTAssertEqual(browser.spaceID, browser.spaces[0].id)
                }
            }
        }
    }

    func testLibraryPagesKeepQuickStepsAndDoNotTakeShortReturns() throws {
        try withBrowser(sidebar: true, count: 3, library: true) { browser in
            try stroke(browser, [-80, -70]); XCTAssertEqual(shown(browser), 1)
            try stroke(browser, [10, 60, 80]); XCTAssertEqual(shown(browser), 0)
            try stroke(browser, [80, 70]); XCTAssertEqual(browser.columnPage, .history)
            try stroke(browser, [-10, -10]); XCTAssertEqual(browser.columnPage, .history)
            XCTAssertTrue(try send(browser, phase: 0, along: -150, momentum: 1))
            XCTAssertEqual(browser.columnPage, .history)
            try stroke(browser, [-80, -70]); XCTAssertNil(browser.columnPage)
            XCTAssertEqual(shown(browser), 0)

            try stroke(browser, [80, 70]); XCTAssertEqual(browser.columnPage, .history)
            try stroke(browser, [80, 70]); XCTAssertEqual(browser.columnPage, .bookmarks)
            try stroke(browser, [80, 70]); XCTAssertEqual(browser.columnPage, .downloads)
            try stroke(browser, [-80, -70], cancel: true); XCTAssertEqual(browser.columnPage, .downloads)
            try stroke(browser, [-80, -70]); XCTAssertEqual(browser.columnPage, .bookmarks)
            try stroke(browser, [-80, -70]); XCTAssertEqual(browser.columnPage, .history)
            try stroke(browser, [-80, -70]); XCTAssertNil(browser.columnPage)
            try stroke(browser, [-80, -70]); XCTAssertEqual(shown(browser), 1)
            settle(browser)
            XCTAssertEqual(browser.spaceID, browser.spaces[1].id)
        }
        try withBrowser(sidebar: true, count: 3, wrap: true, library: true) { browser in
            try stroke(browser, [80, 70])
            XCTAssertEqual(shown(browser), 2)
            XCTAssertNil(browser.columnPage, "wrapping bypasses the library pages")
        }
    }

    /// The command path that the keyboard shortcuts and space menu share.
    func testSpaceCommandBetweenSwipesAndEscapeLandsTheShownSpace() throws {
        let oldGlides = SpaceSwipe.glidesHidden
        SpaceSwipe.glidesHidden = true
        defer { SpaceSwipe.glidesHidden = oldGlides }
        try withBrowser(sidebar: true) { browser in
            try stroke(browser, [-80, -70]); XCTAssertEqual(shown(browser), 1)
            browser.goToSpace(browser.spaces[2].id)
            XCTAssertEqual(shown(browser), 2)
            try stroke(browser, [10, 60, 80]); XCTAssertEqual(shown(browser), 1)
            let window = try XCTUnwrap(browser.window)
            let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                        timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil,
                                                        characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                        isARepeat: false, keyCode: 53))
            NSApp.sendEvent(escape)
            XCTAssertEqual(browser.spaceID, browser.spaces[1].id, "a key acts on the space already shown")
            XCTAssertNil(browser.spaceComing)
            try stroke(browser, [80, 70]); XCTAssertEqual(shown(browser), 0)
            settle(browser)
            XCTAssertEqual(browser.spaceID, browser.spaces[0].id)
        }
    }

    func testOriginalInputGuards() throws {
        for sidebar in [true, false] {
            try withBrowser(sidebar: sidebar) { browser in
                XCTAssertFalse(try send(browser, phase: 1, along: -150, overTabs: false))
                XCTAssertFalse(try send(browser, phase: 2, along: -150, overTabs: false))
                XCTAssertFalse(try send(browser, phase: 4, overTabs: false))
                XCTAssertFalse(try send(browser, phase: 1, aside: -60))
                XCTAssertFalse(try send(browser, phase: 2, along: -150, aside: -60))
                XCTAssertFalse(try send(browser, phase: 4))
                browser.spacesSpread = true
                XCTAssertFalse(try send(browser, phase: 1, along: -150))
                XCTAssertFalse(try send(browser, phase: 2, along: -150))
                XCTAssertFalse(try send(browser, phase: 4))
                browser.spacesSpread = false
                browser.folded = true
                XCTAssertFalse(try send(browser, phase: 1, along: -150))
                XCTAssertFalse(try send(browser, phase: 2, along: -150))
                XCTAssertFalse(try send(browser, phase: 4))
                browser.folded = false
                XCTAssertEqual(shown(browser), 0)
            }
        }
    }
}
