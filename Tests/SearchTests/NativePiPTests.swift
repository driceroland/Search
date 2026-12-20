import AppKit
import WebKit
import XCTest
@testable import Search

/// Settings › General › The floating video: Search's window unless picture
/// in picture is chosen, and the choice kept (idea 376). Entering picture
/// in picture puts a system window on screen, so that part is by eye.
@MainActor
final class NativePiPTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testSearchsWindowUnlessChosen() {
        let saved = Store.settings.object(forKey: "float.style")
        defer { Store.settings.set(saved, forKey: "float.style") }
        Store.settings.removeObject(forKey: "float.style")
        XCTAssertEqual(Preferences().floatStyle, .search)
        let prefs = Preferences()
        prefs.floatStyle = .system
        XCTAssertEqual(Preferences().floatStyle, .system)
        Store.settings.set("nonsense", forKey: "float.style")
        XCTAssertEqual(Preferences().floatStyle, .search)
    }

    func testScriptsAskOnlyForPictureInPicture() {
        let on = NativePiP.script(toggle: false)
        XCTAssertTrue(on.contains("var toggle = false"))
        XCTAssertTrue(NativePiP.script(toggle: true).contains("var toggle = true"))
        XCTAssertTrue(on.contains("webkitSetPresentationMode('picture-in-picture')"))
        XCTAssertFalse(on.contains("fullscreen"))
        XCTAssertTrue(NativePiP.off.contains("webkitSetPresentationMode('inline')"))
        XCTAssertTrue(MediaKeys.watch.contains("webkitPresentationMode === 'picture-in-picture'"))
    }

    func testWebKitPiPDelegateTracksStateKeepsTabAwakeAndExcludesPlayer() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let video = Tab(configuration: config)
        video.setAddressOptimistically(URL(string: "https://video.example/watch")!)
        let other = Tab(configuration: config)
        other.setAddressOptimistically(URL(string: "https://other.example/")!)
        let web = video.web
        _ = other.web
        browser.showRow([video, other], active: other.id)
        video.touch(at: .distantPast)

        // Quiet background tab with no PiP may sleep and close.
        XCTAssertNil(browser.awake(because: video))
        XCTAssertNil(browser.stays(because: video))

        // WebKit reports PiP started (e.g. from the page's own PiP button):
        // tab stays awake even when paused (noisy == false) and doesn't show in sidebar player.
        let prevOcclusion = NativePiP.occlusionDetectionEnabled(web)
        browser.webView(web, hasVideoInPictureInPictureDidChange: true)
        XCTAssertTrue(video.inPictureInPicture)
        XCTAssertTrue(web.inPictureInPicture)
        // Started by the page, not by Search: never `pictured`, so coming
        // back to the tab leaves it where the person put it.
        XCTAssertNil(browser.pictured)
        XCTAssertTrue(browser.hasPictureInPicture)
        // The tab itself left out, as when Search's own script answers "in"
        // after WebKit already reported it (finishSpaceFloat).
        XCTAssertFalse(browser.hasPictureInPicture(besides: video))
        XCTAssertTrue(browser.hasPictureInPicture(besides: other))
        XCTAssertEqual(browser.awake(because: video), "its video is out")
        XCTAssertEqual(browser.stays(because: video), "its video is out")
        if prevOcclusion {
            XCTAssertFalse(NativePiP.occlusionDetectionEnabled(web))
        }

        // Sidebar player excludes tabs in macOS PiP so its pause cannot suspend media playback.
        let oldShowsPlayer = browser.prefs.showsPlayer
        let oldSidebar = browser.prefs.sidebar
        defer {
            browser.prefs.showsPlayer = oldShowsPlayer
            browser.prefs.sidebar = oldSidebar
        }
        browser.prefs.showsPlayer = true
        browser.prefs.sidebar = true
        browser.heard(video, noisy: true, stilled: false)
        XCTAssertNil(browser.player)

        // WebKit reports PiP ended (e.g. user closed PiP with X):
        // state, pictured, occlusion detection, and sleep eligibility all clean up.
        browser.webView(web, hasVideoInPictureInPictureDidChange: false)
        XCTAssertFalse(video.inPictureInPicture)
        XCTAssertFalse(web.inPictureInPicture)
        XCTAssertNil(browser.pictured)
        XCTAssertFalse(browser.hasPictureInPicture)
        XCTAssertNil(browser.awake(because: video))
        XCTAssertEqual(NativePiP.occlusionDetectionEnabled(web), prevOcclusion)
    }

    private func paint(_ views: PageView...) async {
        for view in views {
            view.showFirstFrame()
        }
        for _ in 0..<100 where views.contains(where: \.unpainted) {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    func testStageViewHoldsBackgroundPiPPageUnseenUntilPiPEnds() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let window = NSWindow(
            contentRect: NSRect(x: -30000, y: -30000, width: 640, height: 360),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let stage = StageView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        window.contentView = stage

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let video = Tab(configuration: config)
        let other = Tab(configuration: config)
        defer {
            video.close()
            other.close()
        }
        let videoWeb = video.web
        let otherWeb = other.web

        // Start on video tab, enter PiP, then switch to other tab.
        stage.show(videoWeb)
        await paint(videoWeb, otherWeb)
        XCTAssertTrue(videoWeb.superview === stage)
        XCTAssertEqual(videoWeb.alphaValue, 1)

        video.setPictureInPicture(true)
        stage.show(otherWeb)

        // Video page stays attached to the window unseen so WebKit doesn't throttle/suspend it.
        XCTAssertTrue(videoWeb.superview === stage)
        XCTAssertEqual(videoWeb.alphaValue, 0)
        XCTAssertTrue(stage.holdsPictureInPicture(videoWeb))
        XCTAssertTrue(otherWeb.superview === stage)
        XCTAssertEqual(otherWeb.alphaValue, 1)

        // Hit testing reaches the active tab, never the held PiP page.
        let hit = stage.hitTest(NSPoint(x: 320, y: 180))
        XCTAssertTrue(hit != nil && (hit === otherWeb || hit!.isDescendant(of: otherWeb)))
        XCTAssertFalse(hit === videoWeb || (hit?.isDescendant(of: videoWeb) == true))

        // Exiting PiP immediately detaches the background view.
        video.setPictureInPicture(false)
        XCTAssertNil(videoWeb.superview)
        XCTAssertFalse(stage.holdsPictureInPicture(videoWeb))
    }

    func testStageViewLetGoTransitionsPartingPiPViewToHeld() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let window = NSWindow(
            contentRect: NSRect(x: -30000, y: -30000, width: 640, height: 360),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let stage = StageView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        window.contentView = stage

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let video = Tab(configuration: config)
        let other = Tab(configuration: config)
        defer {
            video.close()
            other.close()
        }
        let videoWeb = video.web
        let otherWeb = other.web

        // Simulates Browser.select switching tabs while Browser.picture evaluates JS.
        stage.show(videoWeb)
        await paint(videoWeb, otherWeb)
        stage.keep(videoWeb)
        stage.show(otherWeb)
        XCTAssertTrue(videoWeb.superview === stage)
        XCTAssertEqual(videoWeb.alphaValue, 0)

        // Script returns "in" -> expectPictureInPicture() before letGo().
        video.expectPictureInPicture()
        stage.letGo(videoWeb)
        XCTAssertTrue(videoWeb.superview === stage)
        XCTAssertEqual(videoWeb.alphaValue, 0)
        XCTAssertTrue(stage.holdsPictureInPicture(videoWeb))

        // Returning to the video tab restores visibility.
        stage.show(videoWeb)
        XCTAssertEqual(videoWeb.alphaValue, 1)
        XCTAssertFalse(stage.holdsPictureInPicture(videoWeb))
    }

    func testPausedPiPTabDoesNotHushOrSleepAndProcessTerminationClearsPiP() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let video = Tab(configuration: config)
        video.setAddressOptimistically(URL(string: "https://video.example/watch")!)
        let other = Tab(configuration: config)
        let web = video.web
        _ = other.web
        browser.showRow([video, other], active: other.id)

        browser.webView(web, hasVideoInPictureInPictureDidChange: true)
        XCTAssertTrue(video.inPictureInPicture)
        XCTAssertTrue(browser.hasPictureInPicture)

        // Simulating WebContent process termination clears stale PiP state.
        browser.webViewWebContentProcessDidTerminate(web)
        XCTAssertFalse(video.inPictureInPicture)
        XCTAssertNil(browser.pictured)
        XCTAssertFalse(browser.hasPictureInPicture)
    }

    private final class SpaceWindow: NSWindow {
        var fakeVisible = true
        var fakeOnActiveSpace = true
        var fakeMiniaturized = false
        var fakeOcclusion: NSWindow.OcclusionState = []

        override var isVisible: Bool {
            fakeVisible
        }
        override var isOnActiveSpace: Bool {
            fakeOnActiveSpace
        }
        override var isMiniaturized: Bool {
            fakeMiniaturized
        }
        override var occlusionState: NSWindow.OcclusionState {
            fakeOcclusion
        }
    }

    func testWindowAwayDetectsOtherSpaceAndMinimisedWindows() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let window = SpaceWindow(
            contentRect: NSRect(
                origin: NSScreen.screens.first?.frame.origin ?? .zero,
                size: NSSize(width: 640, height: 360)
            ),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        XCTAssertFalse(Browser.windowAway(nil))

        // Ordered-in window on the current Space: in sight.
        window.fakeVisible = true
        window.fakeOnActiveSpace = true
        window.fakeMiniaturized = false
        XCTAssertFalse(Browser.windowAway(window))

        // Ordered-in window on another Space (e.g. Display 1 Desktop 1 while user is on Desktop 2): away.
        window.fakeOnActiveSpace = false
        XCTAssertTrue(Browser.windowAway(window))

        // Minimised to the Dock: away even if Space flag is ignored.
        window.fakeOnActiveSpace = true
        window.fakeMiniaturized = true
        XCTAssertTrue(Browser.windowAway(window))

        // Hidden test/probe window (never ordered in): not treated as another Space.
        window.fakeVisible = false
        window.fakeOnActiveSpace = false
        window.fakeMiniaturized = false
        XCTAssertFalse(Browser.windowAway(window))
    }

    func testAppBackKeepsAutoPiPWhileWindowIsOnAnotherSpaceUntilItReturns() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let screen = NSScreen.screens.max(by: { $0.frame.maxX < $1.frame.maxX })
        let onScreen = NSRect(origin: screen?.frame.origin ?? .zero, size: NSSize(width: 640, height: 360))

        let browser = Browser(record: WindowRecord())
        let front = Front.shared.browser
        Front.shared.set(browser)
        let saved = (browser.prefs.floatStyle, browser.prefs.floatsAway)
        browser.prefs.floatStyle = .system
        browser.prefs.floatsAway = true

        let window = SpaceWindow(
            contentRect: onScreen,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        browser.window = window
        defer {
            browser.prefs.floatStyle = saved.0
            browser.prefs.floatsAway = saved.1
            Front.shared.set(front)
            browser.window = nil
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
            browser.closeAll()
            window.close()
        }

        // Window switched to another Space (occluded, visible on Desktop 1, not on active Space).
        window.fakeVisible = true
        window.fakeOnActiveSpace = false
        window.fakeOcclusion = []
        browser.appLeft()
        XCTAssertTrue(browser.liftedAway, "Leaving Search while window is on another Space marks auto-float active")

        // A multi-monitor focus shift briefly activates Search while the browser window is
        // still on Desktop 1: appBack must keep the auto-lifted video out.
        browser.appBack()
        XCTAssertTrue(browser.liftedAway, "appBack must not dismiss auto-PiP while the window is off the active Space")

        // Minimised window behaves the same way.
        window.fakeOnActiveSpace = true
        window.fakeMiniaturized = true
        browser.appBack()
        XCTAssertTrue(browser.liftedAway, "appBack must not dismiss auto-PiP while the window is minimised")

        // Inactive app returning to the Space should not land until Search is active.
        window.fakeMiniaturized = false
        window.fakeOnActiveSpace = true
        browser.windowReturned(appActive: false)
        XCTAssertTrue(browser.liftedAway)

        // Once the window is back on the active Space and Search is active, the video lands.
        browser.windowReturned(appActive: true)
        XCTAssertFalse(browser.liftedAway, "Auto-PiP returns once the browser window is back on the active Space")

        // AeroSpace parks its windows after the app loses focus. AppKit can
        // still report a visible window on the current Space at the screen edge.
        guard let screen else {
            return
        }
        window.fakeOcclusion = .visible
        browser.appLeft()
        XCTAssertFalse(browser.liftedAway)
        window.setFrameOrigin(NSPoint(x: screen.frame.maxX - 1, y: onScreen.minY))
        browser.windowMoved(appActive: false)
        XCTAssertTrue(browser.liftedAway, "Moving to the screen edge floats even without an occlusion change")
        browser.appBack()
        XCTAssertTrue(browser.liftedAway, "Activation alone does not return PiP to a parked window")

        window.fakeOcclusion = []
        window.setFrame(onScreen, display: false)
        browser.windowMoved(appActive: false)
        let other = Browser(record: WindowRecord())
        defer { other.closeAll() }
        Front.shared.set(other)
        browser.appBack()
        XCTAssertTrue(
            browser.liftedAway,
            "Activating Search through another window leaves PiP out while the source is covered"
        )
        browser.windowReturned(appActive: true)
        XCTAssertTrue(browser.liftedAway, "A return notification leaves PiP out while the source is covered")
        window.fakeOcclusion = .visible
        browser.windowVisibilityChanged(appActive: true)
        XCTAssertFalse(browser.liftedAway, "PiP returns when the restored window is visible")

        // The other Search window can take focus before the source moves.
        window.setFrameOrigin(NSPoint(x: screen.frame.maxX - 1, y: onScreen.minY))
        browser.windowMoved(appActive: true)
        XCTAssertTrue(browser.liftedAway, "Parking the source floats even when another Search window is active")
        window.setFrame(onScreen, display: false)
        browser.windowMoved(appActive: true)
        XCTAssertFalse(browser.liftedAway, "Returning the source to view lands PiP while Search remains active")
    }

    func testIframeFloatIsolationScriptAndSubframeWatch() {
        let js = Isolate.frameOn(url: "https://youtube.googleapis.com/embed/abc?q=\"1\"")
        XCTAssertTrue(js.contains("office-floating"))
        XCTAssertTrue(js.contains("data-office-float"))
        XCTAssertTrue(js.contains("\\\"1\\\""))
        XCTAssertTrue(Isolate.frameGone.contains("iframe[data-office-float]"))
        XCTAssertTrue(Isolate.videoArea(quietly: true).contains("__officeFloatOnly"))
        XCTAssertTrue(MediaKeys.watch.contains("pagehide"))
        XCTAssertTrue(Isolate.off.contains("v.tagName !== 'VIDEO'"))
    }
}
