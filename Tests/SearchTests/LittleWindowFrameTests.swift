import AppKit
import XCTest
@testable import Search

@MainActor
final class LittleWindowFrameTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func preview(for browser: Browser) throws -> (LittleWindow, NSWindow) {
        LittleWindow.show(try XCTUnwrap(URL(string: "about:blank")), for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.all.last)
        let window = try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber))
        return (little, window)
    }

    /// Over another app in full screen, and never full screen or in Split
    /// View itself (idea 1557).
    func testOpensOverFullScreenAppsAndStaysOutOfSplitView() throws {
        let browser = Browser(record: WindowRecord())
        let (little, window) = try preview(for: browser)
        defer { little.close() }
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenDisallowsTiling))
        XCTAssertFalse(window.collectionBehavior.contains(.fullScreenPrimary))
        XCTAssertFalse(window.collectionBehavior.contains(.canJoinAllSpaces))
        // Ordered in, it joins the desktop on screen.
        let joining = OneWindow.joiningActiveSpace(LittleWindow.behavior)
        XCTAssertTrue(joining.contains(.moveToActiveSpace))
        XCTAssertTrue(joining.contains(.fullScreenAuxiliary))
    }

    /// Over another app in full screen it is a panel that leaves that app in
    /// front, with the keys all the same; anywhere else a plain window
    /// (reported by email: it still switched desktops in 1.0.30).
    func testOverAFullScreenAppItIsAPanelThatDoesNotActivate() throws {
        let panel = try XCTUnwrap(LittleWindow.make(overFullScreen: true) as? NSPanel)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.styleMask.isSuperset(of: [.titled, .closable, .resizable, .miniaturizable]))
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.canBecomeMain)
        XCTAssertFalse(panel.hidesOnDeactivate, "it stays when another app is clicked")
        XCTAssertFalse(panel.becomesKeyOnlyIfNeeded)
        let plain = LittleWindow.make(overFullScreen: false)
        XCTAssertFalse(plain is NSPanel)
        XCTAssertFalse(plain.styleMask.contains(.nonactivatingPanel))
    }

    /// What counts as an app in full screen: its window over the whole of a
    /// screen, but for the strip beside a notch.
    func testAFullScreenWindowFillsItsScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let fills = { StayBehind.fillsScreen($0, screen: screen, notch: $1) }
        XCTAssertTrue(fills(screen, 0))
        XCTAssertTrue(fills(CGRect(x: 0, y: 32, width: 1512, height: 950), 32))
        XCTAssertFalse(fills(CGRect(x: 0, y: 25, width: 1512, height: 957), 0), "under the menu bar")
        XCTAssertFalse(fills(CGRect(x: 0, y: 0, width: 756, height: 982), 0), "half of it")
        XCTAssertFalse(fills(CGRect(x: 0, y: 32, width: 1512, height: 880), 32), "above the Dock")
        let second = CGRect(x: 1512, y: -200, width: 1920, height: 1080)
        XCTAssertTrue(StayBehind.fillsScreen(second, screen: second, notch: 0))
    }

    /// Made active a moment after it is ordered in, it still comes to the
    /// desktop on screen rather than sliding you to another one: the move
    /// to the active desktop is its own, not only the order-in's, so
    /// onActiveSpace has nothing to take back once the window is placed
    /// (reported by email: a link from an app in full screen switched
    /// desktops).
    func testMadeActiveItMovesToTheDesktopOnScreenRatherThanSwitching() throws {
        let browser = Browser(record: WindowRecord())
        let (little, window) = try preview(for: browser)
        defer { little.close() }
        XCTAssertTrue(window.collectionBehavior.contains(.moveToActiveSpace))
        XCTAssertFalse(window.collectionBehavior.contains(.stationary))
        XCTAssertEqual(OneWindow.joiningActiveSpace(LittleWindow.behavior), LittleWindow.behavior)
        // What onActiveSpace puts back once macOS has placed it keeps the move.
        OneWindow.onActiveSpace(window, after: nil) {}
        let restored = expectation(description: "put back")
        DispatchQueue.main.async { restored.fulfill() }
        wait(for: [restored], timeout: 1)
        XCTAssertTrue(window.collectionBehavior.contains(.moveToActiveSpace))
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenAuxiliary))
    }

    /// Closed, a small window opened over another app for a link hands the
    /// front back to that app, rather than leave the Mac to bring the
    /// browser's window over it (reported by email) — unless the browser
    /// was used meanwhile, another small window is still on screen, or it
    /// isn't the window in use.
    func testClosingHandsTheFrontBackToTheAppItCameOver() throws {
        let own = ProcessInfo.processInfo.processIdentifier
        XCTAssertEqual(LittleWindow.handBack(cameOver: 4242, own: own, inUse: true, othersShown: false), 4242)
        XCTAssertNil(LittleWindow.handBack(cameOver: nil, own: own, inUse: true, othersShown: false))
        XCTAssertNil(LittleWindow.handBack(cameOver: 4242, own: own, inUse: false, othersShown: false))
        XCTAssertNil(LittleWindow.handBack(cameOver: 4242, own: own, inUse: true, othersShown: true))
        XCTAssertNil(LittleWindow.handBack(cameOver: own, own: own, inUse: true, othersShown: false))

        // Its button closes it: the app it came over is handed the front.
        let browser = Browser(record: WindowRecord())
        let (little, _) = try preview(for: browser)
        little.came(over: 4242)
        little.close()
        XCTAssertEqual(LittleWindow.handedBack, 4242)
        XCTAssertFalse(LittleWindow.all.contains { $0 === little })
    }

    func testClosingAfterTheBrowserWasUsedLeavesSearchInFront() throws {
        let browser = Browser(record: WindowRecord())
        let (little, _) = try preview(for: browser)
        defer { little.close() }
        let now = ProcessInfo.processInfo.systemUptime
        little.came(over: 4343, at: now)
        // The browser's window made key as the small window comes in: kept.
        LittleWindow.browserWindowBecameKey(now: now + 0.2)
        XCTAssertEqual(little.cameOver, 4343)
        // Made key later, by the person going to it: closing leaves Search be.
        LittleWindow.browserWindowBecameKey(now: now + StayBehind.window + 1)
        XCTAssertNil(little.cameOver)
        XCTAssertNil(LittleWindow.handBack(cameOver: little.cameOver, own: ProcessInfo.processInfo.processIdentifier,
                                           inUse: true, othersShown: false))
    }

    /// Brought forward alone (idea 1675): the app's activation brought
    /// every window of it, a browser window over the app the link came
    /// from, which seemed gone.
    func testComesForwardWithoutTheBrowsersWindows() {
        XCTAssertFalse(Links.aloneActivation.contains(.activateAllWindows))
    }

    func testExternalLinkReusesASmallWindowOnlyWhenEnabled() throws {
        let server = try LocalPageServer(["/": .init(type: "text/html", body: "<title>Link</title>")])
        defer { server.stop() }
        let url = server.url("/")
        let browser = Browser(record: WindowRecord())
        let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        browser.window = window
        Browsers.register(browser)
        defer { Browsers.discard(browser); browser.window = nil }

        let prefs = browser.prefs
        let saved = (prefs.linksFindTabs, prefs.littleLinks, prefs.asksSpaceForLinks)
        defer { (prefs.linksFindTabs, prefs.littleLinks, prefs.asksSpaceForLinks) = saved }
        prefs.linksFindTabs = true
        prefs.asksSpaceForLinks = false

        let blank = browser.newTab()
        let matchingTab = browser.open(url, foreground: false)
        LittleWindow.show(url, for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.all.last)
        defer { little.close() }

        prefs.littleLinks = false
        Links.arrived(url)
        XCTAssertEqual(browser.activeID, matchingTab.id)
        XCTAssertNotEqual(LittleWindow.fronted, little.tab.id)

        browser.select(blank)
        prefs.littleLinks = true
        Links.arrived(url)
        XCTAssertEqual(browser.activeID, blank.id)
        XCTAssertEqual(LittleWindow.fronted, little.tab.id)
    }

    /// The browser's windows go back under the front window of the app
    /// the link came from (idea 1834): its plain window, not a menu bar
    /// item or a panel of it above, nor another app's.
    func testTheWindowToStayBehindIsTheAppsFrontPlainWindow() {
        let key = (pid: kCGWindowOwnerPID as String, layer: kCGWindowLayer as String, number: kCGWindowNumber as String)
        let list: [[String: Any]] = [
            [key.pid: NSNumber(value: 50), key.layer: NSNumber(value: 25), key.number: NSNumber(value: 1)],
            [key.pid: NSNumber(value: 77), key.layer: NSNumber(value: 0), key.number: NSNumber(value: 2)],
            [key.pid: NSNumber(value: 50), key.layer: NSNumber(value: 0), key.number: NSNumber(value: 3)],
            [key.pid: NSNumber(value: 50), key.layer: NSNumber(value: 0), key.number: NSNumber(value: 4)],
        ]
        XCTAssertEqual(StayBehind.frontWindow(of: 50, in: list), 3)
        XCTAssertEqual(StayBehind.frontWindow(of: 77, in: list), 2)
        XCTAssertNil(StayBehind.frontWindow(of: 99, in: list))
    }

    func testPreviewRemembersItsSizeAndPositionAfterClosing() throws {
        let saved = Store.settings.object(forKey: "little.frame")
        defer { Store.settings.set(saved, forKey: "little.frame") }
        Store.settings.removeObject(forKey: "little.frame")
        let browser = Browser(record: WindowRecord())
        let (first, window) = try preview(for: browser)
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let wanted = NSRect(x: screen.minX + 40, y: screen.minY + 50, width: 620, height: 460)
        window.setFrame(wanted, display: false)
        first.close()

        let (second, reopened) = try preview(for: browser)
        defer { second.close() }
        XCTAssertEqual(reopened.frame, wanted)
    }

    func testPreviewRestoresSavedFrameAndRejectsAnUnavailableScreen() throws {
        let saved = Store.settings.object(forKey: "little.frame")
        defer { Store.settings.set(saved, forKey: "little.frame") }
        let browser = Browser(record: WindowRecord())
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let wanted = NSRect(x: screen.minX + 60, y: screen.minY + 70, width: 650, height: 480)
        Store.settings.set(NSStringFromRect(wanted), forKey: "little.frame")
        let (first, restored) = try preview(for: browser)
        XCTAssertEqual(restored.frame, wanted)
        first.close()

        for frame in [NSRect(x: -30000, y: -30000, width: 650, height: 480),
                      NSRect(x: 60, y: 70, width: 10, height: 10)] {
            Store.settings.set(NSStringFromRect(frame), forKey: "little.frame")
            let (little, window) = try preview(for: browser)
            XCTAssertEqual(window.frame.size, NSSize(width: 900, height: 640))
            XCTAssertTrue(screen.intersects(window.frame))
            little.close()
        }
    }

    /// With no place kept, a new one goes toward the right of the screen,
    /// inside its visible frame, clear of the Dock (idea 1446).
    func testANewOneOpensTowardTheRightAndOnScreen() {
        // A Dock on the left and the menu bar: the visible frame starts in.
        let visible = NSRect(x: 80, y: 0, width: 1840, height: 1055)
        let frame = LittleWindow.aside(NSSize(width: 900, height: 640), in: visible)
        XCTAssertEqual(frame.size, NSSize(width: 900, height: 640))
        XCTAssertTrue(visible.contains(frame))
        XCTAssertEqual(frame.maxX, visible.maxX - 24)
        XCTAssertGreaterThan(frame.midX, visible.midX)
        // A little above the middle, as center() puts a window.
        XCTAssertGreaterThanOrEqual(frame.midY, visible.midY)

        // A second screen to the left, below the first, with a Dock at the foot.
        let side = NSRect(x: -1440, y: -300, width: 1440, height: 830)
        let there = LittleWindow.aside(NSSize(width: 900, height: 640), in: side)
        XCTAssertTrue(side.contains(there))
        XCTAssertEqual(there.maxX, side.maxX - 24)

        // A screen smaller than the window: it shrinks to fit, all of it seen.
        let small = NSRect(x: 0, y: 70, width: 800, height: 500)
        let fitted = LittleWindow.aside(NSSize(width: 900, height: 640), in: small)
        XCTAssertTrue(small.contains(fitted))
        XCTAssertEqual(fitted.size, NSSize(width: 752, height: 452))
    }

    /// A real one, never shown, with no place kept: on the right of a screen.
    func testPreviewWithNoKeptPlaceOpensOnTheRight() throws {
        let saved = Store.settings.object(forKey: "little.frame")
        defer { Store.settings.set(saved, forKey: "little.frame") }
        Store.settings.removeObject(forKey: "little.frame")
        let (little, window) = try preview(for: Browser(record: WindowRecord()))
        defer { little.close() }
        let screen = try XCTUnwrap(NSScreen.screens.first { $0.visibleFrame.contains(window.frame) })
        XCTAssertGreaterThan(window.frame.midX, screen.visibleFrame.midX)
    }

    func testPreviewSavesResizeBeforeItCloses() throws {
        let saved = Store.settings.object(forKey: "little.frame")
        defer { Store.settings.set(saved, forKey: "little.frame") }
        let browser = Browser(record: WindowRecord())
        let (little, window) = try preview(for: browser)
        defer { little.close() }
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let wanted = NSRect(x: screen.minX + 80, y: screen.minY + 90, width: 700, height: 500)
        window.setFrame(wanted, display: false)
        little.windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification, object: window))
        XCTAssertEqual(Store.settings.string(forKey: "little.frame"), NSStringFromRect(wanted))
        let (second, reopened) = try preview(for: browser)
        defer { second.close() }
        XCTAssertEqual(reopened.frame, wanted)
    }
}
