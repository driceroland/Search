import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class GroundedMenuTests: XCTestCase {
    private var browser: Browser!
    private let off = "Disable Picture in Picture on This Site"
    private let on = "Enable Picture in Picture on This Site"

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        browser = Browser(record: WindowRecord())
        browser.prefs.floatsOnLeave = true
        Grounded.set(false, for: "example.com")
    }

    override func tearDown() {
        browser.closeAll()
        browser.prefs.floatsOnLeave = true
        browser.prefs.floatsAway = false
        Grounded.set(false, for: "example.com")
        browser = nil
    }

    private func tab(_ url: String, shy: Bool = false) -> Tab {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let tab = Tab(shy: shy, configuration: configuration)
        tab.setAddressOptimistically(URL(string: url)!)
        browser.prepare(tab)
        return tab
    }

    private func menu(_ identifiers: [String], on tab: Tab) throws -> NSMenu {
        let menu = NSMenu()
        for name in identifiers {
            let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            item.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifier" + name)
            menu.addItem(item)
        }
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        tab.web.willOpenMenu(menu, with: event)
        return menu
    }

    func testTogglesThisSiteOnlyAndBack() {
        let page = tab("https://example.com/watch")
        XCTAssertEqual(browser.groundTitle(page), off)
        browser.toggleGround(page)
        XCTAssertTrue(Grounded.holds("example.com"))
        XCTAssertEqual(browser.groundTitle(page), on)
        XCTAssertEqual(browser.groundTitle(tab("https://EXAMPLE.com/other")), on)
        XCTAssertEqual(browser.groundTitle(tab("https://example.org")), off)
        browser.toggleGround(page)
        XCTAssertFalse(Grounded.holds("example.com"))
        XCTAssertEqual(browser.groundTitle(page), off)
    }

    func testNoLineWhereNothingFloats() {
        XCTAssertNil(browser.groundTitle(tab("file:///example.html")))
        browser.prefs.floatsOnLeave = false
        browser.prefs.floatsAway = false
        XCTAssertNil(browser.groundTitle(tab("https://example.com")))
    }

    func testPrivateTabToggleStaysInMemoryAndRespectsSiteDefault() {
        let old = browser.prefs.noFloatInPrivate
        defer { browser.prefs.noFloatInPrivate = old }
        browser.prefs.noFloatInPrivate = false

        let shyA = tab("https://example.com/watch", shy: true)
        let shyB = tab("https://example.com/other", shy: true)
        let regular = tab("https://example.com/regular")

        XCTAssertEqual(browser.groundTitle(shyA), off)
        browser.toggleGround(shyA)
        XCTAssertTrue(Grounded.holds(shyA))
        XCTAssertEqual(browser.groundTitle(shyA), on)
        XCTAssertFalse(Grounded.holds("example.com"), "Private tab must not persist the hostname")
        XCTAssertFalse(Grounded.holds(shyB), "Private override stays on that tab only")
        XCTAssertEqual(browser.groundTitle(regular), off)

        // Case-insensitive match for the same host in the same private tab.
        shyA.setAddressOptimistically(URL(string: "https://EXAMPLE.com/next")!)
        XCTAssertTrue(Grounded.holds(shyA))
        // Different host in the same private tab is unaffected.
        shyA.setAddressOptimistically(URL(string: "https://example.org/watch")!)
        XCTAssertFalse(Grounded.holds(shyA))

        // Back to example.com: still disabled, can toggle back on.
        shyA.setAddressOptimistically(URL(string: "https://example.com/watch")!)
        browser.toggleGround(shyA)
        XCTAssertFalse(Grounded.holds(shyA))

        // Respects persisted normal-mode choice until overridden in memory.
        Grounded.set(true, for: "example.com")
        let shyC = tab("https://example.com/video", shy: true)
        XCTAssertTrue(Grounded.holds(shyC))
        XCTAssertEqual(browser.groundTitle(shyC), on)
        browser.toggleGround(shyC)
        XCTAssertFalse(Grounded.holds(shyC))
        XCTAssertTrue(Grounded.holds("example.com"), "Private override must not clear persisted choice")
    }

    func testNoFloatInPrivateBlocksAutoFloatAndHidesPerSiteToggle() {
        let prefs = Preferences()
        XCTAssertTrue(prefs.noFloatInPrivate, "Private tabs should block automatic floating by default")

        let old = browser.prefs.noFloatInPrivate
        defer { browser.prefs.noFloatInPrivate = old }
        browser.prefs.noFloatInPrivate = true

        let shy = tab("https://example.com/watch", shy: true)
        let regular = tab("https://example.com/watch")

        XCTAssertTrue(Grounded.holds(shy))
        XCTAssertNil(browser.groundTitle(shy))
        XCTAssertFalse(Grounded.holds(regular))
        XCTAssertEqual(browser.groundTitle(regular), off)
    }

    func testPageMenuItemSwitchesTheSite() throws {
        let page = tab("https://example.com")
        let shown = try menu(["GoBack", "Reload"], on: page)
        let index = try XCTUnwrap(shown.items.firstIndex { $0.title == off })
        shown.performActionForItem(at: index)
        XCTAssertTrue(Grounded.holds("example.com"))
        XCTAssertTrue(try menu(["ShowHideMediaControls"], on: page).items.contains { $0.title == on })
        XCTAssertFalse(try menu(["CopyLink"], on: page).items.contains { $0.title == on })
    }

    func testCrossWindowToggleGroundLandsVideoAndClosesAutoMeetPiP() async throws {
        NSApp.setActivationPolicy(.prohibited)
        let host = "grounded-cross.invalid"
        let meetHost = "meet-cross.invalid"
        let away = Float.benchAway
        let hosts = Players.benchHosts
        let oldOnLeave = browser.prefs.floatsOnLeave
        let oldAway = browser.prefs.floatsAway
        let oldStyle = browser.prefs.floatStyle
        let oldMeetOn = MeetPiP.on
        let oldTestHost = Store.settings.string(forKey: MeetPiP.testHostKey)
        Grounded.set(false, for: host)
        Grounded.set(false, for: meetHost)
        Players.benchHosts.insert(host)
        Float.benchAway = NSPoint(x: -30000, y: -30000)

        let windowA = Browser(record: WindowRecord())
        let windowB = Browser(record: WindowRecord())
        windowA.tucked = true
        windowB.tucked = true
        let nsA = offscreenWindow()
        let nsB = offscreenWindow()
        windowA.window = nsA
        windowB.window = nsB
        Browsers.register(windowA)
        Browsers.register(windowB)

        defer {
            windowA.land(covering: false)
            windowA.unpicture()
            MeetPiPWindow.all.forEach { $0.close() }
            Browsers.closing(nsA)
            Browsers.closing(nsB)
            nsA.close()
            nsB.close()
            Float.benchAway = away
            Players.benchHosts = hosts
            browser.prefs.floatsOnLeave = oldOnLeave
            browser.prefs.floatsAway = oldAway
            browser.prefs.floatStyle = oldStyle
            MeetPiP.on = oldMeetOn
            if let oldTestHost { Store.settings.set(oldTestHost, forKey: MeetPiP.testHostKey) }
            else { Store.settings.removeObject(forKey: MeetPiP.testHostKey) }
            Grounded.set(false, for: host)
            Grounded.set(false, for: meetHost)
        }

        windowA.prefs.floatStyle = .search
        let tabA = try await playingTab(in: windowA, owner: nsA, stage: nil, baseURL: "https://\(host)/watch")
        windowA.toggleFloat()
        try await waitFor { windowA.floating == tabA.id && windowA.floater.showing }
        XCTAssertEqual(windowA.floating, tabA.id)

        let tabB = tab("https://\(host)/other")
        windowB.showRow([tabB], active: tabB.id)
        windowB.toggleGround(tabB)
        XCTAssertTrue(Grounded.holds(host))
        XCTAssertNil(windowA.floating)
        XCTAssertFalse(windowA.floater.showing)

        // Cross-window auto MeetPiP closes while manual MeetPiP stays open.
        MeetPiP.on = true
        Store.settings.set(meetHost, forKey: MeetPiP.testHostKey)
        let callA = tab("https://\(meetHost)/call")
        windowA.showRow([callA], active: callA.id)
        let autoMeet = MeetPiPWindow(
            opener: callA, browser: windowA, configuration: WKWebViewConfiguration(),
            size: NSSize(width: 300, height: 220), host: meetHost, auto: true
        )
        let manualMeet = MeetPiPWindow(
            opener: callA, browser: windowA, configuration: WKWebViewConfiguration(),
            size: NSSize(width: 300, height: 220), host: meetHost, auto: false
        )
        let callB = tab("https://\(meetHost)/other")
        windowB.showRow([callB], active: callB.id)
        windowB.toggleGround(callB)
        XCTAssertTrue(Grounded.holds(meetHost))
        XCTAssertFalse(MeetPiPWindow.all.contains { $0 === autoMeet })
        XCTAssertTrue(MeetPiPWindow.all.contains { $0 === manualMeet })
    }

    func testGroundingMidFlightRefusesQuietSearchFloatWhileManualWorks() async throws {
        NSApp.setActivationPolicy(.prohibited)
        let host = "grounded-race-search.invalid"
        let away = Float.benchAway
        let hosts = Players.benchHosts
        let oldUsesSpaces = browser.prefs.usesSpaces
        let oldOnLeave = browser.prefs.floatsOnLeave
        let oldAway = browser.prefs.floatsAway
        let oldStyle = browser.prefs.floatStyle
        let oldSpaces = browser.spaces
        Grounded.set(false, for: host)
        Players.benchHosts.insert(host)
        Float.benchAway = NSPoint(x: -30000, y: -30000)

        let owner = offscreenWindow()
        let stage = StageView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        owner.contentView = stage
        browser.window = owner
        browser.prefs.usesSpaces = true
        browser.prefs.floatsOnLeave = true
        browser.prefs.floatsAway = false
        browser.prefs.floatStyle = .search
        let first = browser.spaceID
        let second = UUID()
        browser.spaces = [Space(id: first, name: "First", colour: 0), Space(id: second, name: "Second", colour: 1)]
        browser.closeAll()

        defer {
            if let pending = browser.spaceFloat.pending { browser.spaceFloat.finish(pending) }
            browser.land(covering: false)
            browser.closeAll()
            owner.close()
            Float.benchAway = away
            Players.benchHosts = hosts
            browser.prefs.usesSpaces = oldUsesSpaces
            browser.prefs.floatsOnLeave = oldOnLeave
            browser.prefs.floatsAway = oldAway
            browser.prefs.floatStyle = oldStyle
            browser.spaces = oldSpaces
            Grounded.set(false, for: host)
        }

        let videoTab = try await playingTab(in: browser, owner: owner, stage: stage, baseURL: "https://\(host)/")
        let other = Tab(configuration: Web.configuration(space: second))
        other.setAddressOptimistically(URL(string: "https://example.org/")!)
        browser.parked[second] = Parked(tabs: [other], active: other.id, splits: [], groups: [])

        // Ground immediately while async snapshot + Isolate.quietly are in flight.
        browser.switchSpace(to: second)
        stage.show(other.web)
        XCTAssertNotNil(browser.spaceFloat.pending)
        browser.toggleGround(videoTab)

        try await waitFor {
            guard browser.spaceFloat.pending == nil else { return false }
            return (try? await self.inPage(videoTab, "document.documentElement.classList.contains('office-floating')") as? Bool) == false
        }
        XCTAssertNil(browser.spaceFloat.pending)
        XCTAssertNil(browser.floating)
        XCTAssertFalse(browser.floater.showing)
        XCTAssertNil(videoTab.web.superview)
        let isolated = try await inPage(videoTab, "document.documentElement.classList.contains('office-floating')") as? Bool
        XCTAssertEqual(isolated, false)

        // Manual ⌘⇧P still floats on a grounded site.
        browser.switchSpace(to: first)
        stage.show(videoTab.web)
        browser.toggleFloat()
        try await waitFor { browser.floating == videoTab.id && browser.floater.showing }
        XCTAssertEqual(browser.floating, videoTab.id)
        XCTAssertTrue(browser.floater.showing)
    }

    func testGroundingMidFlightRefusesQuietSystemPiPWhileManualWorks() async throws {
        NSApp.setActivationPolicy(.prohibited)
        let host = "grounded-race-system.invalid"
        let hosts = Players.benchHosts
        let oldUsesSpaces = browser.prefs.usesSpaces
        let oldOnLeave = browser.prefs.floatsOnLeave
        let oldAway = browser.prefs.floatsAway
        let oldStyle = browser.prefs.floatStyle
        let oldSpaces = browser.spaces
        Grounded.set(false, for: host)
        Players.benchHosts.insert(host)

        let owner = offscreenWindow()
        let stage = StageView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        owner.contentView = stage
        browser.window = owner
        browser.prefs.usesSpaces = true
        browser.prefs.floatsOnLeave = true
        browser.prefs.floatsAway = false
        browser.prefs.floatStyle = .system
        let first = browser.spaceID
        let second = UUID()
        browser.spaces = [Space(id: first, name: "First", colour: 0), Space(id: second, name: "Second", colour: 1)]
        browser.closeAll()

        defer {
            if let pending = browser.spaceFloat.pending { browser.spaceFloat.finish(pending) }
            browser.unpicture()
            browser.closeAll()
            owner.close()
            Players.benchHosts = hosts
            browser.prefs.usesSpaces = oldUsesSpaces
            browser.prefs.floatsOnLeave = oldOnLeave
            browser.prefs.floatsAway = oldAway
            browser.prefs.floatStyle = oldStyle
            browser.spaces = oldSpaces
            Grounded.set(false, for: host)
        }

        let videoTab = try await playingTab(in: browser, owner: owner, stage: stage, baseURL: "https://\(host)/", systemPiP: true)
        let other = Tab(configuration: Web.configuration(space: second))
        other.setAddressOptimistically(URL(string: "https://example.org/")!)
        browser.parked[second] = Parked(tabs: [other], active: other.id, splits: [], groups: [])

        // Ground immediately while async NativePiP.script is in flight.
        browser.switchSpace(to: second)
        stage.show(other.web)
        XCTAssertNotNil(browser.spaceFloat.pending)
        browser.toggleGround(videoTab)

        try await waitFor {
            guard browser.spaceFloat.pending == nil else { return false }
            return (try? await self.inPage(videoTab, "document.querySelector('video').webkitPresentationMode") as? String) == "inline"
        }
        XCTAssertNil(browser.spaceFloat.pending)
        XCTAssertNil(browser.pictured)
        XCTAssertFalse(videoTab.inPictureInPicture)
        XCTAssertNil(videoTab.web.superview)
        let mode = try await inPage(videoTab, "document.querySelector('video').webkitPresentationMode") as? String
        XCTAssertEqual(mode, "inline")

        // Manual ⌘⇧P still enters system PiP on a grounded site.
        browser.switchSpace(to: first)
        try await waitFor { browser.spaceFloat.pending == nil }
        stage.show(videoTab.web)
        browser.toggleFloat()
        try await waitFor { browser.pictured == videoTab.id }
        XCTAssertEqual(browser.pictured, videoTab.id)
    }

    func testMeetPiPTakeRefusesAutoOpenWhenGroundedMidFlightWithoutBlockingPopup() async throws {
        NSApp.setActivationPolicy(.prohibited)
        let host = "meet-race.invalid"
        let oldMeetOn = MeetPiP.on
        let oldTestHost = Store.settings.string(forKey: MeetPiP.testHostKey)
        MeetPiP.on = true
        Store.settings.set(host, forKey: MeetPiP.testHostKey)
        Grounded.set(false, for: host)

        let owner = offscreenWindow()
        browser.window = owner
        defer {
            MeetPiPWindow.all.forEach { $0.close() }
            browser.closeAll()
            owner.close()
            MeetPiP.on = oldMeetOn
            if let oldTestHost { Store.settings.set(oldTestHost, forKey: MeetPiP.testHostKey) }
            else { Store.settings.removeObject(forKey: MeetPiP.testHostKey) }
            Grounded.set(false, for: host)
        }

        let call = browser.benchOpen(try XCTUnwrap(URL(string: "about:blank")))
        call.setAddressOptimistically(URL(string: "https://\(host)/call")!)
        call.arm(hiding: "")
        owner.contentView = call.web
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            Shield.shared.whenReady { ready.resume() }
        }
        try await waitFor { !call.web.isLoading }
        call.web.loadHTMLString("""
            <script>
              navigator.mediaSession.setActionHandler('enterpictureinpicture', function () {
                return documentPictureInPicture.requestWindow({ width: 300, height: 220 });
              });
            </script>
            """, baseURL: URL(string: "https://\(host)/call"))
        try await waitFor { call.meetPiPArmed }
        XCTAssertTrue(call.meetPiPArmed)

        // Simulate MeetPiP.switched having armed meetPiPAuto just before Grounded turned on.
        let beforeTabs = browser.tabs.count
        call.meetPiPAuto = ProcessInfo.processInfo.systemUptime
        Grounded.set(true, for: host)
        call.web.evaluateInSearch(MeetPiP.enter)
        try await waitFor { call.meetPiPAuto == nil }
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertTrue(MeetPiPWindow.all.isEmpty)
        XCTAssertEqual(browser.tabs.count, beforeTabs)
        XCTAssertTrue(call.blockedPopups.isEmpty)

        // Manual in-page click (switched == false) still opens MeetPiPWindow when grounded.
        call.popupGesture.record(origin: "https://\(host):0", kind: "click", mainFrame: true)
        call.web.evaluateJavaScript("documentPictureInPicture.requestWindow({ width: 300, height: 220 }); true;", in: nil, in: .page)
        try await waitFor { !MeetPiPWindow.all.isEmpty }
        XCTAssertEqual(MeetPiPWindow.all.count, 1)
        XCTAssertEqual(MeetPiPWindow.all.first?.auto, false)
    }

    private func offscreenWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -30000, y: -30000, width: 640, height: 360),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }

    private func playingTab(
        in browser: Browser, owner: NSWindow, stage: StageView?, baseURL: String, systemPiP: Bool = false
    ) async throws -> Tab {
        let tab = browser.benchOpen(try XCTUnwrap(URL(string: "about:blank")))
        browser.activeID = tab.id
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        if tab.web.responds(to: occlusion) {
            typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(tab.web.method(for: occlusion), to: Setter.self)(tab.web, occlusion, false)
        }
        if let stage {
            stage.show(tab.web)
            tab.web.showFirstFrame()
        } else {
            owner.contentView = tab.web
        }
        owner.orderFrontRegardless()
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            Shield.shared.whenReady { ready.resume() }
        }
        try await waitFor { !tab.web.isLoading }
        tab.web.loadHTMLString("""
            <canvas width=64 height=36></canvas>
            <video muted playsinline style='width:320px;height:180px'></video>
            <script>
              var canvas = document.querySelector('canvas'), paint = canvas.getContext('2d'), n = 0;
              setInterval(function () {
                paint.fillStyle = 'hsl(' + (n++ * 7 % 360) + ', 80%, 50%)';
                paint.fillRect(0, 0, 64, 36);
              }, 33);
              var video = document.querySelector('video');
              video.srcObject = canvas.captureStream(30);
              video.play();
            </script>
            """, baseURL: URL(string: baseURL))
        try await waitFor { (try? await self.inPage(tab, "document.querySelector('video').paused") as? Bool) == false }
        _ = try await inPage(tab, """
            var sound = new AudioContext(), tone = sound.createOscillator(), none = sound.createGain();
            var out = sound.createMediaStreamDestination(), video = document.querySelector('video');
            none.gain.value = 0;
            tone.connect(none).connect(out);
            tone.start();
            video.srcObject.addTrack(out.stream.getAudioTracks()[0]);
            video.muted = false;
            true;
            """)
        try await waitFor { tab.noisy }
        if systemPiP {
            _ = try await inPage(tab, """
                Object.defineProperties(document.querySelector('video'), {
                    webkitPresentationMode: {value: 'inline', writable: true},
                    webkitSupportsPresentationMode: {value: function () { return true; }},
                    webkitSetPresentationMode: {value: function (mode) { this.webkitPresentationMode = mode; }}
                }); true;
                """)
        }
        return tab
    }

    private func inPage(_ tab: Tab, _ script: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Any?, Error>) in
            tab.web.evaluateJavaScript(script, in: nil, in: Web.world) { result in
                done.resume(with: result.map { $0 as Any? })
            }
        }
    }

    private func waitFor(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<150 {
            if (try? await condition()) == true { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
