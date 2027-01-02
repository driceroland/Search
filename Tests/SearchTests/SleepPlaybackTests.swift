import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class SleepPlaybackTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var held: [(tab: Tab, window: NSWindow)] = []

    override func tearDown() {
        for (tab, window) in held {
            window.contentView = nil
            tab.close()
        }
        held.removeAll()
        super.tearDown()
    }

    /// The sleep notification is local to this test. Never close a real lid,
    /// display a window, access the microphone, or play an audible sample.
    func testSleepPausesOrdinaryMediaNotALiveStreamAndWakeDoesNotPlay() async throws {
        let tab = try await fixture()
        let web = tab.web
        let unbuilt = Tab(configuration: WKWebViewConfiguration())
        // A canvas stream has the srcObject of a receive-only call, without
        // asking for a real device. Use a separate realm for the stream.
        _ = try await web.callAsyncJavaScript(Self.tone + """
        window.file = makeFile(document.body);
        const host = document.body.appendChild(document.createElement('div'));
        window.shadowFile = makeFile(host.attachShadow({mode:'open'}));
        window.detached = makeFile(null);
        const other = document.body.appendChild(document.createElement('iframe'));
        window.canvas = other.contentDocument.createElement('canvas');
        window.stream = document.body.appendChild(document.createElement('video'));
        stream.muted = true; stream.playsInline = true; stream.srcObject = canvas.captureStream(5);
        stream.play().catch(() => {}); canvas.getContext('2d').fillRect(0,0,10,10);
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await wait("file.readyState >= 2 && shadowFile.readyState >= 2 && !file.paused && !shadowFile.paused && !detached.paused && !stream.paused", in: web)
        let center = NotificationCenter()
        let observer = SleepPlayback(center) { [tab, tab, unbuilt] }
        defer { withExtendedLifetime(observer) {} }
        // Silent fixtures stand in for the audible-tab notification.
        tab.noisy = true
        center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await wait("!file.paused && !shadowFile.paused && !stream.paused", in: web)
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        try await wait("file.paused && shadowFile.paused && !stream.paused && stream.srcObject.active", in: web)
        // Another sleep, before a matching full wake: the suspended player
        // might have restarted during a brief maintenance wake.
        _ = try await web.evaluateJavaScript("file.play().catch(() => {}); true")
        try await wait("!file.paused", in: web)
        tab.noisy = true
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        try await wait("file.paused && shadowFile.paused && !stream.paused", in: web)
        // The native blanket pause would stop the live stream too. A
        // detached Audio is deliberately not reached by our DOM operation.
        try await wait("!detached.paused", in: web)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await wait("file.paused && shadowFile.paused && !stream.paused", in: web)
        _ = try await web.evaluateJavaScript("file.play().catch(() => {}); true")
        try await wait("!file.paused", in: web)

        // Inverse ordering: WebKit interrupted the sound before willSleep.
        // Its interruption end ordinarily resumes the file.
        await web.setAllMediaPlaybackSuspended(true)
        try await wait("file.paused", in: web)
        tab.noisy = true
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        let armed = try await web.evaluateJavaScript("typeof globalThis.__searchFinishSleep === 'function'", in: nil, contentWorld: Web.world) as? Bool
        XCTAssertEqual(armed, true)
        await web.setAllMediaPlaybackSuspended(false)
        try await wait("!file.paused", in: web)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await wait("file.paused", in: web)

        // Another sleep, then the site explicitly changes the source before
        // the wake check. The old track's checkpoint must not pause the new one.
        _ = try await web.evaluateJavaScript("file.play().catch(() => {}); true")
        try await wait("!file.paused", in: web)
        tab.noisy = true
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        try await wait("file.paused", in: web)
        _ = try await web.evaluateJavaScript("window.replacement=URL.createObjectURL(window.testWave); file.src=replacement; file.play().catch(()=>{}); true")
        try await wait("file.currentSrc === replacement && !file.paused", in: web)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await wait("!file.paused", in: web)
        XCTAssertNil(unbuilt.built)
    }

    /// A genuine WebRTC receiver track, from an SDP exchange with a local
    /// peer and no capture device or external ICE server. Neither a video's
    /// ordinary file playback nor its remote peer's stream is a special
    /// site, so the protection needs to work without a host-name list.
    func testReceiveOnlyPeerStreamIsNotPaused() async throws {
        let tab = try await fixture()
        let web = tab.web
        _ = try await web.callAsyncJavaScript(Self.tone + """
        window.file = makeFile(document.body);
        const canvas = document.body.appendChild(document.createElement('canvas'));
        canvas.getContext('2d').fillRect(0,0,10,10);
        const localStream = canvas.captureStream(5);
        // Keep both peers alive. No STUN/TURN server or device is used.
        window.sender = new RTCPeerConnection({iceServers:[]});
        window.receiver = new RTCPeerConnection({iceServers:[]});
        window.remoteVideo = document.body.appendChild(document.createElement('video'));
        remoteVideo.muted = true; remoteVideo.playsInline = true;
        receiver.ontrack = event => {
          remoteVideo.srcObject = event.streams[0] || new MediaStream([event.track]);
          remoteVideo.play().catch(() => {});
        };
        sender.addTrack(localStream.getVideoTracks()[0],localStream);
        await sender.setLocalDescription(await sender.createOffer());
        await receiver.setRemoteDescription(sender.localDescription);
        await receiver.setLocalDescription(await receiver.createAnswer());
        await sender.setRemoteDescription(receiver.localDescription);
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await wait("!file.paused && remoteVideo.srcObject?.active && !remoteVideo.paused", in: web)
        let center = NotificationCenter()
        let observer = SleepPlayback(center) { [tab] }
        defer { withExtendedLifetime(observer) {} }
        tab.noisy = true
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        try await wait("file.paused && !remoteVideo.paused && remoteVideo.srcObject.active", in: web)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await wait("file.paused && !remoteVideo.paused", in: web)
        _ = try await web.evaluateJavaScript("sender.close(); receiver.close(); true")
    }

    /// The media-key path keeps its existing bound of eight frames. A
    /// one-shot sleep pause also reaches older audible frames, including a
    /// sandboxed frame whose DOM cannot be looked at from the main page.
    func testMoreThanEightIndependentEmbeddedPlayersPause() async throws {
        let tab = try await fixture()
        let web = tab.web
        _ = try await web.callAsyncJavaScript(Self.tone + """
        window.states = {};
        window.addEventListener('message', e => { if(e.data?.fixture) states[e.data.id] = e.data.paused; });
        const data = await new Promise(resolve => {
          const reader = new FileReader(); reader.onload = () => resolve(reader.result);
          reader.readAsDataURL(window.testWave);
        });
        for (let id=0; id<10; id++) {
          const f=document.createElement('iframe');
          f.sandbox='allow-scripts'; f.allow='autoplay';
          const js = 'const a=document.body.appendChild(new Audio('+JSON.stringify(data)+'));'
            + 'a.muted=true;a.loop=true;'
            + 'for(const n of ["play","pause"])a.addEventListener(n,()=>parent.postMessage({fixture:true,id:'+id+',paused:a.paused},"*"));'
            + 'a.play().catch(()=>{});';
          f.srcdoc='<body><script>'+js+'<\\/script></body>';
          document.body.appendChild(f);
        }
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await wait("Object.keys(states).length===10 && Object.values(states).every(v=>v===false)", in: web)
        for _ in 0..<100 where tab.sleepMediaFrames.count < 10 {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(tab.mediaFrames.count, 8)
        XCTAssertEqual(tab.sleepMediaFrames.count, 10)
        XCTAssertTrue(zip(tab.mediaFrames, tab.sleepMediaFrames.suffix(8)).allSatisfy { $0.0 === $0.1 })
        let center = NotificationCenter()
        let observer = SleepPlayback(center) { [tab] }
        defer { withExtendedLifetime(observer) {} }
        tab.noisy = true
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        try await wait("Object.keys(states).length===10 && Object.values(states).every(v=>v===true)", in: web)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await wait("Object.values(states).every(v=>v===true)", in: web)
    }

    func testSilentVideoAndRecentAudioWithoutAReportedSound() async throws {
        let tab = try await fixture()
        let web = tab.web
        _ = try await web.callAsyncJavaScript(Self.tone + """
        window.clip = document.body.appendChild(document.createElement('video'));
        clip.src = URL.createObjectURL(window.testWave);
        clip.muted = true; clip.loop = true; clip.play().catch(() => {});
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await wait("clip.readyState >= 2 && !clip.paused", in: web)
        for _ in 0..<100 where !tab.playingVideo {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(tab.playingVideo)
        let center = NotificationCenter()
        let observer = SleepPlayback(center) { [tab] }
        defer { withExtendedLifetime(observer) {} }

        // A tab paused from Search's player belongs to that player's own
        // controls. System sleep must not touch the state it is holding.
        tab.stilled = true
        tab.noisy = false
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await wait("!clip.paused", in: web)
        tab.stilled = false
        tab.noisy = false
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        try await wait("clip.paused", in: web)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        _ = try await web.evaluateJavaScript("clip.play().catch(() => {}); true")
        try await wait("!clip.paused", in: web)

        // Sound notification can lag the system interruption. The recent
        // audible marker makes the same page eligible even without it.
        tab.noisy = false
        tab.playingVideo = false
        tab.lastHeard = Date()
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        try await wait("clip.paused", in: web)

        // Closing the tab before wake makes its old checkpoint irrelevant.
        tab.close()
        XCTAssertNil(tab.built)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
    }

    /// Production enumeration covers a normal/private/popup window, a
    /// parked space, a peek stack and a detached small window. It doesn't
    /// build a page merely to find it.
    func testLiveTabsOfEveryWindowAndSpace() throws {
        _ = NSApplication.shared
        let normal = Browser(record: WindowRecord())
        let secret = Browser(record: WindowRecord(), privateWindow: true)
        let popup = Browser(record: WindowRecord(), websitePopup: true)
        let browsers = [normal, secret, popup]
        browsers.forEach(Browsers.register)
        defer { browsers.reversed().forEach(Browsers.discard) }

        func add(_ browser: Browser, shy: Bool = false) -> Tab {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let tab = Tab(shy: shy, configuration: config)
            browser.prepare(tab)
            browser.insert(tab, at: browser.tabs.count)
            return tab
        }
        let active = add(normal), background = add(normal)
        normal.select(active)
        let privateTab = add(secret, shy: true), popupTab = add(popup)
        let parkedTab = Tab(configuration: WKWebViewConfiguration())
        let peek = Tab(configuration: WKWebViewConfiguration())
        normal.parked[UUID()] = Parked(tabs: [parkedTab], active: parkedTab.id)
        normal.parkedPeeks[active.id] = [peek]
        let little = Tab(configuration: WKWebViewConfiguration())
        little.restore(url: URL(string: "about:blank")!, title: "Small test page")
        _ = little.web  // Build before the small window’s SwiftUI view updates.
        LittleWindow.show(little, for: normal, front: false)
        let small = try XCTUnwrap(LittleWindow.all.last)
        defer { small.close() }
        let listed = SleepPlayback.liveTabs()
        for tab in [active, background, privateTab, popupTab, parkedTab, peek, little] {
            XCTAssertTrue(listed.contains { $0 === tab })
        }
        XCTAssertNil(parkedTab.built)
    }

    private func fixture() async throws -> Tab {
        _ = NSApplication.shared
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = []
        let tab = Tab(shy: true, configuration: config)
        let window = NSWindow(contentRect: NSRect(x: -30_000, y: -30_000, width: 400, height: 300),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let web = tab.web
        window.contentView = web  // Never ordered onto a screen.
        held.append((tab, window))
        web.loadHTMLString("<html><body id='fixture'></body></html>", baseURL: URL(string: "https://sleep-test.invalid"))
        try await wait("!!document.querySelector('#fixture')", in: web)
        return tab
    }

    /// One second of unsigned 8-bit PCM silence. The player runs normally,
    /// but a test never produces audible sound or takes the user's media keys.
    private static let tone = """
    const bytes = new Uint8Array(44 + 8000), header = new DataView(bytes.buffer);
    const id = (i,s) => [...s].forEach((ch,n) => bytes[i+n] = ch.charCodeAt(0));
    id(0,'RIFF'); header.setUint32(4,8036,true); id(8,'WAVE'); id(12,'fmt ');
    header.setUint32(16,16,true); header.setUint16(20,1,true); header.setUint16(22,1,true);
    header.setUint32(24,8000,true); header.setUint32(28,8000,true); header.setUint16(32,1,true);
    header.setUint16(34,8,true); id(36,'data'); header.setUint32(40,8000,true); bytes.fill(128,44);
    window.testWave = new Blob([bytes], {type:'audio/wav'});
    const makeFile = root => {
      const file = new Audio(URL.createObjectURL(window.testWave));
      if (root) root.appendChild(file);
      file.loop = true; file.muted = true; file.play().catch(() => {});
      return file;
    };

    """

    private func wait(_ expression: String, in web: WKWebView, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<100 {
            if let state = try? await web.evaluateJavaScript(expression) as? Bool, state { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail(expression, file: file, line: line)
    }
}
