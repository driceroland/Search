import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import Search

/// Settings › Spaces & Pins › Advanced › Use the same tab across spaces, with
/// a video playing in a pin every space shows: its page is the same document
/// from space to space, never paused or loaded again, and a video that left
/// its page for the little window or for picture in picture comes back to it.
///
/// Nothing here is pressed or swiped: the spaces are taken and the pin put in
/// front as the app does it for a click or a swipe (switchSpace, select), so
/// nothing rests on where a row is drawn, how long a slide takes, or the Mac's
/// own settings. That a press on a pin selects it is SidebarPressTests'; which
/// tab each space holds, SharedPinsTests'; a swipe held midway in the real
/// app, Tests/pin_same_tab.py.
@MainActor
final class SharedPinReuseTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    /// The pin in front in both spaces, from one to the other and back: the
    /// page stays on its stage, plays on, and loads nothing. With Float a
    /// video when you leave its tab on, too: the video isn't leaving, it
    /// comes along.
    func testSharedPlayerPlaysOnFromSpaceToSpace() async throws {
        try await withSharedPlayer { scene in
            let (browser, window, pin, web) = (scene.browser, scene.window, scene.pin, scene.web)
            browser.switchSpace(to: scene.second)
            XCTAssertEqual(
                browser.activeID,
                scene.other,
                "The second space keeps its own tab in front; \(front(scene))"
            )
            XCTAssertTrue(browser.tabs.contains { $0 === pin }, "The page came along to the second space")
            browser.select(pin)
            XCTAssertTrue(browser.active === pin, front(scene))
            try await uncovered(pin)
            try await waitFor { web.superview is StageView && web.window === window }
            let stage = try XCTUnwrap(web.superview as? StageView, "The pin's page is on the window's stage")

            _ = try await web
                .evaluateJavaScript("window.pauses = 0; v.addEventListener('pause', () => window.pauses++); true")
            let before = try await web.evaluateJavaScript("v.currentTime") as? Double
            let time = try XCTUnwrap(before)
            XCTAssertGreaterThan(time, 0)
            browser.prefs.floatsOnLeave = true
            for space in [scene.first, scene.second, scene.first] {
                browser.switchSpace(to: space)
                XCTAssertEqual(browser.spaceID, space)
                XCTAssertTrue(browser.active === pin, "The pin is in front there as it was left; \(front(scene))")
                XCTAssertTrue(web.superview === stage && web.window === window, "Its page never leaves the stage")
                XCTAssertFalse(web.isHiddenOrHasHiddenAncestor, "…nor is hidden")
                XCTAssertNil(pin.cover, "…nor covered by a picture of itself")
                XCTAssertNil(browser.floating, "A video that comes along isn't floated")
                XCTAssertNil(browser.pictured)
            }
            // Played on, for long enough that a pause would have been told.
            try await waitFor { try await web.evaluateJavaScript("v.currentTime > \(time + 0.3)") as? Bool == true }
            let after = try await web.evaluateJavaScript("v.currentTime") as? Double
            XCTAssertGreaterThan(try XCTUnwrap(after), time, "The video played on")
            let pauses = try await web.evaluateJavaScript("window.pauses") as? Int
            XCTAssertEqual(pauses, 0, "…and was never paused")
            XCTAssertFalse(scene.loadedAgain(), "Nothing loads again when the space is switched or the pin picked")
            XCTAssertNil(browser.floating)
            XCTAssertNil(browser.pictured)
            let intact = try await web
                .evaluateJavaScript("marker === 73 && location.pathname === '/watch' && scrollY === 180 && !v.paused")
            XCTAssertEqual(intact as? Bool, true, "The same document, where it was scrolled to, still playing")
        }
    }

    /// Left playing for a space with another tab in front, the video floats;
    /// the pin picked there, it lands in the same page.
    func testSharedPlayerFloatsAndReturnsToItsPin() async throws {
        try await withSharedPlayer(floats: true) { scene in
            let (browser, pin, web) = (scene.browser, scene.pin, scene.web)
            pin.noisy = true
            browser.switchSpace(to: scene.second)
            XCTAssertEqual(browser.activeID, scene.other, front(scene))
            XCTAssertNotNil(browser.spaceFloat.pending)
            XCTAssertTrue(browser.sounding.contains(pin.id), "Still playing in the space just left")
            XCTAssertTrue(browser.players.isEmpty, "No sidebar flash while WebKit answers")
            try await waitFor { browser.floating == pin.id }
            XCTAssertEqual(browser.floating, pin.id, "The player floats while another tab is in front")
            XCTAssertFalse(browser.playerHolds.held(pin.id))
            XCTAssertTrue(browser.players.isEmpty)
            XCTAssertTrue(browser.tabs.contains { $0 === pin }, "The page came along to the second space")

            browser.select(pin)
            XCTAssertTrue(browser.active === pin, front(scene))
            try await waitFor { browser.floating == nil }
            XCTAssertNil(browser.floating, "Its pin picked, the video is back in its page")
            // Returning from the floater keeps a picture over the page until WebKit settles.
            try await uncovered(pin)
            XCTAssertFalse(scene.loadedAgain())
            try await waitFor { try await web.evaluateJavaScript("marker === 73 && !v.paused") as? Bool == true }
            let playing = try await web.evaluateJavaScript("marker === 73 && !v.paused")
            XCTAssertEqual(playing as? Bool, true, "The same document, still playing")
        }
    }

    /// The same with macOS's picture in picture: the video goes into it as
    /// its space is left, its page goes along to the next space, and back in
    /// the first, where the pin is in front, it is in its page again.
    func testPicturedPlayerComesBackWithItsSpace() async throws {
        try await withSharedPlayer(floats: true, style: .system) { scene in
            let (browser, pin, web) = (scene.browser, scene.pin, scene.web)
            // macOS's own picture in picture window stays shut: the video's
            // presentation changes as WebKit's would, and nothing more (as
            // FloatUnseenTests has it).
            _ = try await inPage(web, """
            Object.defineProperties(document.querySelector('video'), {
                webkitPresentationMode: {value: 'inline', writable: true},
                webkitSupportsPresentationMode: {value: function () { return true; }},
                webkitSetPresentationMode: {value: function (mode) { this.webkitPresentationMode = mode; }}
            }); true;
            """)
            pin.noisy = true
            browser.switchSpace(to: scene.second)
            XCTAssertEqual(browser.activeID, scene.other, front(scene))
            XCTAssertNotNil(browser.spaceFloat.pending)
            XCTAssertTrue(browser.sounding.contains(pin.id), "Still playing in the space just left")
            XCTAssertTrue(browser.players.isEmpty, "No sidebar flash while WebKit answers")
            try await waitFor { browser.pictured == pin.id }
            XCTAssertEqual(browser.pictured, pin.id, "Leaving its space sends the video into picture in picture")
            XCTAssertFalse(browser.playerHolds.held(pin.id))
            XCTAssertTrue(browser.players.isEmpty)
            XCTAssertTrue(browser.tabs.contains { $0 === pin }, "The page came along to the second space")

            browser.switchSpace(to: scene.first)
            XCTAssertTrue(
                browser.active === pin,
                "The first space still has the pin in front, with its page; \(front(scene))"
            )
            XCTAssertNil(browser.pictured)
            try await waitFor { try await self.presentation(web) == "inline" }
            let mode = try await presentation(web)
            XCTAssertEqual(mode, "inline", "The video is back in its page")
            XCTAssertFalse(scene.loadedAgain())
            let intact = try await web
                .evaluateJavaScript("marker === 73 && location.pathname === '/watch' && !v.paused")
            XCTAssertEqual(intact as? Bool, true)
        }
    }

    // MARK: - the scene

    private struct Scene {
        let browser: Browser
        let window: NSWindow
        /// The pin every space shows, in front in the first space.
        let pin: Search.Tab
        let web: PageView
        let first: UUID
        let second: UUID
        /// The tab the second space has in front: one of its own, with a page.
        let other: Search.Tab.ID
        /// Whether the pin's view began loading a document since it was pinned.
        let loadedAgain: () -> Bool
    }

    /// Two spaces signed in together, and in the first a pin every space
    /// shows, in front, playing a video, taken to /watch and scrolled down.
    /// `floats`: Settings › General › Float a video when you leave its tab.
    ///
    /// The window holds the stage and nothing else, off every screen, and
    /// WebKit is told not to mind (as FloatUnseenTests has it): left to work
    /// out for itself whether such a window can be seen, it answers one way
    /// on one Mac and another on the next. Every setting the scene stands on
    /// is set here and put back after, whatever the Mac or an earlier test
    /// left it at.
    private func withSharedPlayer(
        floats: Bool = false,
        style: FloatStyle = .search,
        _ body: (Scene) async throws -> Void
    ) async throws {
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        let prefs = browser.prefs
        let saved = (prefs.usesSpaces, prefs.sharesPins, prefs.pinsSameTab, prefs.floatsOnLeave, prefs.splitView)
        let player = (
            prefs.sidebar,
            prefs.showsPlayer,
            prefs.sideIcons,
            prefs.narrowed,
            prefs.iconsOpened,
            prefs.iconsTurnedByFold
        )
        prefs.sidebar = true
        prefs.showsPlayer = true
        prefs.sideIcons = false
        prefs.narrowed = false
        prefs.iconsOpened = false
        let floatStyle = prefs.floatStyle
        let floatPosition = Float.benchAway
        let hosts = Players.benchHosts
        let spaces = Set(browser.spaces.map(\.id))
        prefs.usesSpaces = true
        prefs.sharesPins = true
        prefs.pinsSameTab = true
        prefs.floatsOnLeave = floats
        prefs.splitView = false
        prefs.floatStyle = style
        Float.benchAway = NSPoint(x: -30000, y: -30000)
        Players.benchHosts.insert("shared-pin-reuse.invalid")
        let first = browser.spaceID
        let window = NSWindow(
            contentRect: NSRect(x: -30000, y: -30000, width: 900, height: 550),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer {
            if browser.floating != nil {
                browser.land(covering: false)
            }
            browser.unpicture()
            browser.switchSpace(to: first)
            for tab in browser.tabs where tab.everywhere {
                browser.unpin(tab)
            }
            browser.closeAll()
            window.contentView = nil
            window.close()
            for space in browser.spaces where !spaces.contains(space.id) {
                Spaces.known[space.id] = nil
            }
            Float.benchAway = floatPosition
            Players.benchHosts = hosts
            prefs.floatStyle = floatStyle
            (
                prefs.sidebar,
                prefs.showsPlayer,
                prefs.sideIcons,
                prefs.narrowed,
                prefs.iconsOpened,
                prefs.iconsTurnedByFold
            ) = player
            (prefs.usesSpaces, prefs.sharesPins, prefs.pinsSameTab, prefs.floatsOnLeave, prefs.splitView) = saved
        }

        // The second space, and in front there a tab of its own with a page:
        // an empty one is the address field's to open and to put away.
        let second = Space(id: UUID(), name: "Second", colour: 1, sharesSignIns: true)
        Spaces.known[second.id] = second
        browser.spaces.append(second)
        browser.switchSpace(to: second.id)
        XCTAssertEqual(browser.spaceID, second.id)
        let own = try XCTUnwrap(browser.active)
        own.restore(url: try XCTUnwrap(URL(string: "about:blank#other")), title: "other")
        let other = own.id
        browser.switchSpace(to: first)
        XCTAssertEqual(browser.spaceID, first)

        let pin = try XCTUnwrap(browser.active)
        let web = pin.web
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        if web.responds(to: occlusion) {
            typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(web.method(for: occlusion), to: Setter.self)(web, occlusion, false)
        }
        window.contentView = NSHostingView(rootView: SplitStage(browser: browser, aheadDrawn: browser.aheadDrawn))
        browser.window = window
        window.orderFrontRegardless()
        let home = try XCTUnwrap(URL(string: "https://shared-pin-reuse.invalid/home"))
        try await waitFor { !web.isLoading }
        web.loadHTMLString("""
        <style>body{height:4000px}video{width:640px;height:360px}</style><video muted playsinline></video>
        <script>
        const v = document.querySelector('video'), c = document.createElement('canvas');
        let n = 0;
        setInterval(() => { const g = c.getContext('2d'); g.fillStyle = n++ % 2 ? 'red' : 'blue';
                           g.fillRect(0, 0, 100, 100); }, 40);
        v.srcObject = c.captureStream(25); v.play();
        </script>
        """, baseURL: home)
        try await waitFor { try await web.evaluateJavaScript("v.currentTime > 0") as? Bool == true }
        let started = try await web.evaluateJavaScript("v.currentTime > 0") as? Bool
        // Not a failure of the same tab: on a Mac whose WebKit plays no
        // canvas's stream in a window off screen there is nothing to watch.
        try XCTSkipUnless(started == true, "WebKit didn't start the video in a window off screen")
        try await hearThenMute(web)
        browser.pin(pin)
        browser.shareEverywhere(pin)
        XCTAssertTrue(pin.everywhere, "The pin is one every space shows")
        XCTAssertEqual(pin.home, home)
        _ = try await web
            .evaluateJavaScript("history.pushState({}, '', '/watch'); window.marker = 73; scrollTo(0,180); true")
        var loadedAgain = false
        let navigation = web.observe(\.isLoading, options: [.new]) { _, change in
            if change.newValue == true {
                loadedAgain = true
            }
        }
        defer { navigation.invalidate() }
        try await body(Scene(
            browser: browser,
            window: window,
            pin: pin,
            web: web,
            first: first,
            second: second.id,
            other: other,
            loadedAgain: { loadedAgain }
        ))
    }

    /// What is in front, for a failure to say: two tab ids that differ tell
    /// nothing on a Mac that isn't yours.
    private func front(_ scene: Scene) -> String {
        let browser = scene.browser
        let tab = browser.activeID == scene.pin.id ? "the pin"
            : browser.activeID == scene.other ? "the second space's own tab"
            : browser.active.map { "another tab (\($0.pin != nil ? "a pin" : $0.isBlank ? "empty" : $0.title))" } ?? "nothing"
        let space = browser.spaceID == scene.second ? "second" : browser.spaceID == scene.first ? "first" : "another"
        let row = browser.tabs.map { $0 === scene.pin ? "PIN" : $0.pin != nil ? "pin" : $0.isBlank ? "empty" : "tab" }
        return "in front: \(tab), in the \(space) space; row \(row); floating: \(browser.floating != nil), "
            + "pictured: \(browser.pictured != nil)"
    }

    /// Up to a few seconds for something a page or WebKit answers in its own
    /// time. Asked again on an error too: a page still loading drops what it
    /// was asked.
    private func waitFor(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<150 {
            if (try? await condition()) == true {
                return
            }
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    /// The picture a page wears while it comes back, gone.
    private func uncovered(_ pin: Search.Tab) async throws {
        try await waitFor { pin.cover == nil }
        XCTAssertNil(pin.cover)
    }

    /// In Search's own world, where its scripts for the video run.
    private func inPage(_ web: WKWebView, _ script: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Any?, Error>) in
            web.evaluateJavaScript(script, in: nil, in: Web.world) { result in
                done.resume(with: result.map { $0 as Any? })
            }
        }
    }

    /// Heard, then muted by hand, as somebody watching does: a video floats
    /// out on its own only once it was heard and is big enough to watch
    /// (Isolate.real, idea 923), and one never heard stays in its tab. Its
    /// sound turned on while it plays (a script Search runs counts as the
    /// click a page needs), then off again once the page has noted it: the
    /// page notes it as the change of volume is told, and this, listening
    /// after it, hears of the same change right behind.
    private func hearThenMute(_ web: WKWebView) async throws {
        _ = try await inPage(web, """
        window.__testToldVolume = false;
        document.addEventListener('volumechange', function () { window.__testToldVolume = true; }, true);
        document.querySelector('video').muted = false; true;
        """)
        try await waitFor {
            try await self.inPage(
                web,
                "var v = document.querySelector('video'); !v.paused && !v.muted && window.__testToldVolume"
            ) as? Bool == true
        }
        _ = try await inPage(web, "document.querySelector('video').muted = true; true;")
        try await waitFor {
            try await self.inPage(web, "var v = document.querySelector('video'); !v.paused && v.muted") as? Bool == true
        }
        let heard = try await inPage(
            web,
            "var v = document.querySelector('video'); v.muted && window.__officeFloatHeard(v)"
        ) as? Bool
        XCTAssertEqual(heard, true, "The video was heard before it was muted")
    }

    private func presentation(_ web: WKWebView) async throws -> String? {
        try await inPage(web, "document.querySelector('video').webkitPresentationMode") as? String
    }
}
