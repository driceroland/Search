import AppKit
import WebKit

// Google Meet's own little window, as Chrome shows it.
//
// In Chrome, a Meet call you step away from comes along in a small window
// in the corner of the screen: the call's tiles and Meet's own buttons —
// mute, camera, raise a hand, leave. That window is Chrome's Document
// Picture-in-Picture (documentPictureInPicture.requestWindow): a blank page
// of the call's own site, always on top, that Meet draws its controls into
// from the call's page. Chrome opens it by itself when you go to another tab
// during a call, by calling the handler Meet gave
// navigator.mediaSession.setActionHandler('enterpictureinpicture'), and
// closes it when you come back.
//
// WebKit has neither (WebKit/standards-positions#41), and Meet only offers
// the window to a browser that says it is Chrome 120 or later: it reads
// navigator.userAgent. So, only on meet.google.com and only with Settings ›
// Videos › "Google Meet's own mini window" on (on unless turned off):
//
// - in the page's own world, before Meet's scripts, navigator says Chrome,
//   documentPictureInPicture stands in as Chrome's does, and the
//   'enterpictureinpicture' handler Meet hands mediaSession is kept;
// - requestWindow is a window.open of a blank page of Meet's own, which
//   Search shows as a small panel floating in a corner of the screen instead
//   of a tab (see Browser's createWebViewWith and MeetPiPWindow below). The
//   page Meet gets back is the window's own, same origin, as Chrome's is;
// - going to another tab during a call calls Meet's handler with a gesture
//   of Search's, as Chrome does; coming back closes the window it opened.
//
// Nothing new is reachable: the panel's page is one the site could already
// open with a click (window.open), it can't go anywhere else, opens nothing,
// and gets no camera or microphone of its own. Page-world patches show their
// source, never hidden (see LiveRate.swift).

enum MeetPiP {
    /// Settings › Videos. On unless turned off.
    @MainActor static var on = false

    /// Where it applies: Meet only. A test run may add one host of its own.
    static let hosts: Set<String> = ["meet.google.com"]
    static let testHostKey = "meetPiP.testHost"

    @MainActor static func applies(_ url: URL?) -> Bool {
        guard on, let url, let host = url.host()?.lowercased() else {
            return false
        }
        if url.scheme == "https", hosts.contains(host) {
            return true
        }
        return Store.testing && host == Store.settings.string(forKey: testHostKey)
    }

    /// navigator.permissions may say "granted" from a remembered "always
    /// allow" (Browser's queryPermission): Meet's own origin, in a tab on
    /// Meet's page. A frame of another site inside it is answered as
    /// anywhere else (#1905, idea 1595).
    @MainActor static func grants(page: URL?, asker: String) -> Bool {
        applies(page) && applies(URL(string: asker))
    }

    /// Smallest and largest the panel is made, in points.
    static let smallest = NSSize(width: 240, height: 180)
    static let largest = NSSize(width: 800, height: 800)

    /// In the page's own world, the main frame, before any of the page's
    /// scripts. Events to and from Search's world (`bridge`) carry nothing
    /// but sizes and words; the page can send them itself, and gains nothing
    /// it couldn't do with a click.
    static var page: String {
        """
        (function () {
          'use strict';
          if (window.top !== window || 'documentPictureInPicture' in window) return;
          var SAY = '__searchDocPiP:say', ENTER = '__searchDocPiP:enter';
          var dispatch = EventTarget.prototype.dispatchEvent, listen = EventTarget.prototype.addEventListener;
          var open = window.open, Custom = CustomEvent, stringify = JSON.stringify;
          function say(message) {
            try { dispatch.call(window, new Custom(SAY, { detail: stringify(message) })); } catch (e) {}
          }

          // Meet offers its window only to Chrome, which it tells by
          // navigator.userAgent. Here only: every other site sees Search.
          //
          // Except to Meet's camera effects (blur, backgrounds): the script
          // Meet loads for them from www.gstatic.com/video_effects reads the
          // user agent itself, and for Chrome 122 or later it runs its
          // pipeline in a worker fed by MediaStreamTrackProcessor and
          // MediaStreamTrackGenerator, which a WebKit page hasn't got: the
          // effect failed ("Can't find variable: MediaStreamTrackGenerator")
          // and Meet turned the camera off. Asked by that script, the answer
          // is Search's own, and it takes the way it takes in Safari.
          try {
            var ua = navigator.userAgent, av = navigator.appVersion;
            if (!/ Chrome\\//.test(ua)) {
              var chrome = ua.replace(/ Version\\/[\\d.]+.*$/, '').replace(/ Safari\\/[\\d.]+$/, '') +
                ' Chrome/\(Crx.chromeVersion) Safari/537.36';
              var version = chrome.replace(/^Mozilla\\//, '');
              var effects = /\\/\\/www\\.gstatic\\.com\\/video_effects\\/|\\/_\\/rtcvidproc\\//;
              var fromEffects = function () { try { return effects.test(String(new Error().stack || '')); } catch (e) { return false; } };
              Object.defineProperty(Navigator.prototype, 'userAgent', { get: function () { return fromEffects() ? ua : chrome; }, configurable: true, enumerable: true });
              Object.defineProperty(Navigator.prototype, 'appVersion', { get: function () { return fromEffects() ? av : version; }, configurable: true, enumerable: true });
            }
          } catch (e) {}

          // Told it is Chrome, Meet reads navigator.permissions: a site you
          // always allow hears "granted" (Browser's queryPermission), and
          // Meet goes straight for the camera and microphone, as in Chrome,
          // instead of waiting at every call for a click on each of its
          // buttons (#1905, idea 1595). WebKit, though, names no device
          // (enumerateDevices' label and deviceId) before the page has had
          // one, and Meet took a blank list for none (idea 1440). So the
          // first list that comes back blank, the devices said "granted"
          // are taken and put straight down, which Search lets in without
          // a question as they are always allowed, and the list is asked
          // again, named. Nothing else is asked for, and nothing kept.
          try {
            // Taken before Meet's scripts run, so nothing on the page can
            // stand in for them and keep the devices that are put down.
            var enumerate = MediaDevices.prototype.enumerateDevices, take = MediaDevices.prototype.getUserMedia;
            var then = Promise.prototype.then, tracks = MediaStream.prototype.getTracks, stop = MediaStreamTrack.prototype.stop;
            var forEach = Array.prototype.forEach, some = Array.prototype.some;
            var permissions = navigator.permissions, query = permissions && permissions.query;
            // Meet's home page holds no call: there the list is left blank,
            // and the devices are taken on a call's page only (where Meet
            // turns the camera on for its preview anyway).
            var home = function () { var p = location.pathname; return p === '/' || p === '/landing' || p.indexOf('/landing/') === 0; };
            if (enumerate && take && query && then && tracks && stop) {
              var naming = null;
              var state = function (name) {
                return query.call(permissions, { name: name }).then(function (s) { return s.state; }, function () { return 'prompt'; });
              };
              var name = function (devices) {
                if (!naming) naming = Promise.all([state('camera'), state('microphone')]).then(function (s) {
                  var want = { video: s[0] === 'granted', audio: s[1] === 'granted' };
                  if (!want.video && !want.audio) return;
                  var taken = then.call(take.call(devices, want), function (stream) {
                    forEach.call(tracks.call(stream), function (track) { stop.call(track); });
                  });
                  // A tab behind may be kept waiting: Meet's list isn't.
                  return Promise.race([taken, new Promise(function (done) { setTimeout(done, 3000); })]);
                }).catch(function () {});
                return naming;
              };
              Object.defineProperty(MediaDevices.prototype, 'enumerateDevices', {
                value: function enumerateDevices() {
                  var devices = this;
                  return enumerate.call(devices).then(function (list) {
                    var blank = some.call(list, function (d) { return d.kind !== 'audiooutput' && !d.label; });
                    if (!blank || home()) return list;
                    return name(devices).then(function () { return enumerate.call(devices); });
                  });
                }, writable: true, configurable: true, enumerable: true
              });
            }
          } catch (e) {}

          var current = null, handler = null, constructing = false;

          function DocumentPictureInPictureEvent(type, init) {
            if (!(this instanceof DocumentPictureInPictureEvent)) throw new TypeError("Constructor requires 'new'");
            var event = new Event(type, init);
            var win = init && init.window || null;
            Object.setPrototypeOf(event, DocumentPictureInPictureEvent.prototype);
            Object.defineProperty(event, 'window', { get: function () { return win; }, enumerable: true, configurable: true });
            return event;
          }
          DocumentPictureInPictureEvent.prototype = Object.create(Event.prototype, {
            constructor: { value: DocumentPictureInPictureEvent, writable: true, configurable: true }
          });

          class DocumentPictureInPicture extends EventTarget {
            #onenter = null;
            constructor() {
              if (!constructing) throw new TypeError('Illegal constructor');
              super();
            }
            get window() { return current && !current.closed ? current : null; }
            get onenter() { return this.#onenter; }
            set onenter(f) {
              if (this.#onenter) this.removeEventListener('enter', this.#onenter);
              this.#onenter = typeof f === 'function' ? f : null;
              if (this.#onenter) this.addEventListener('enter', this.#onenter);
            }
            requestWindow(options) {
              try { return Promise.resolve(request(this, options || {})); }
              catch (e) { return Promise.reject(e); }
            }
          }
          constructing = true;
          var pip = new DocumentPictureInPicture();
          constructing = false;

          function request(target, o) {
            var hasW = o.width !== undefined && o.width !== 0, hasH = o.height !== undefined && o.height !== 0;
            if (hasW !== hasH) throw new RangeError('requestWindow: width and height must be given together');
            var width = Math.round(+o.width || 400), height = Math.round(+o.height || 300);
            if (!(width > 0 && height > 0)) throw new RangeError('requestWindow: a size must be positive');
            // One window a page: a second request closes the first.
            if (current && !current.closed) { try { current.close(); } catch (e) {} }
            current = null;
            say({ kind: 'ask', width: width, height: height });
            // Search turns this window into the floating panel. Refused —
            // no click, or Search's switch off — it is null.
            var w = open.call(window, '', '_blank', 'popup,width=' + width + ',height=' + height);
            if (!w) throw new DOMException('Document Picture-in-Picture requires user activation', 'NotAllowedError');
            var d = w.document;
            if (!d.documentElement) d.appendChild(d.createElement('html'));
            if (!d.head) d.documentElement.appendChild(d.createElement('head'));
            if (!d.body) d.documentElement.appendChild(d.createElement('body'));
            current = w;
            // Chrome closes the window when its page goes; and tells the
            // page by pagehide, which a closed window here may not fire.
            var hid = false;
            listen.call(w, 'pagehide', function () { hid = true; if (current === w) current = null; });
            var watch = setInterval(function () {
              if (!w.closed) return;
              clearInterval(watch);
              if (current === w) current = null;
              if (!hid) { hid = true; try { dispatch.call(w, new PageTransitionEvent('pagehide', { persisted: false })); } catch (e) {} }
            }, 250);
            dispatch.call(target, new DocumentPictureInPictureEvent('enter', { window: w }));
            return w;
          }

          listen.call(window, 'pagehide', function () { if (current && !current.closed) current.close(); });

          // Meet's back-to-tab button, as in Chrome: a click in its window
          // focuses the call's page, and Chrome brings the call's tab forward
          // and closes the window. WebKit drops a page's focus() of itself;
          // Search hears it instead, and acts only on a click in the window
          // just now (MeetPiPWindow.back).
          try {
            var focusSelf = window.focus;
            var clicked = function (w) {
              try { var a = w.navigator.userActivation; return !a || a.isActive; } catch (e) { return true; }
            };
            Object.defineProperty(window, 'focus', {
              value: function focus() {
                if (current && !current.closed && clicked(current)) say({ kind: 'back' });
                return focusSelf.apply(this, arguments);
              }, writable: true, configurable: true, enumerable: true
            });
          } catch (e) {}

          try {
            Object.defineProperty(window, 'documentPictureInPicture', { get: function () { return pip; }, enumerable: true, configurable: true });
            window.DocumentPictureInPicture = DocumentPictureInPicture;
            window.DocumentPictureInPictureEvent = DocumentPictureInPictureEvent;
          } catch (e) {}

          // The handler Chrome calls when you go to another tab during a
          // call. WebKit refuses the action's name; it is kept here instead.
          try {
            var proto = window.MediaSession && MediaSession.prototype;
            var set = proto && proto.setActionHandler;
            if (set) {
              Object.defineProperty(proto, 'setActionHandler', {
                value: function setActionHandler(action, h) {
                  if (action === 'enterpictureinpicture') {
                    handler = typeof h === 'function' ? h : null;
                    say({ kind: handler ? 'armed' : 'disarmed' });
                    return;
                  }
                  return set.apply(this, arguments);
                }, writable: true, configurable: true
              });
            }
          } catch (e) {}
          // Meet opens its window by itself ('contentoccluded') only when a
          // setting of its own allows it; asked as a person asks Chrome's own
          // button ('useraction'), it opens it.
          listen.call(window, ENTER, function () {
            if (!handler || (current && !current.closed)) return;
            try {
              var r = handler({ action: 'enterpictureinpicture', enterPictureInPictureReason: 'useraction' });
              if (r && typeof r.then === 'function') r.then(null, function () {});
            } catch (e) {}
          });

          // Meet, as Chrome, tells the browser whether its camera and
          // microphone are on (setCameraActive / setMicrophoneActive); Chrome
          // only shows it. WebKit acts on it — mutes the capture, and won't
          // turn it back on without a click — so Meet's own camera and
          // microphone buttons turned each other off. Here they are what
          // they are in Chrome: noted, nothing done.
          try {
            ['setCameraActive', 'setMicrophoneActive'].forEach(function (name) {
              var mp = window.MediaSession && MediaSession.prototype;
              if (!mp || typeof mp[name] !== 'function') return;
              Object.defineProperty(mp, name, {
                value: function () { return Promise.resolve(); }, writable: true, configurable: true
              });
            });
          } catch (e) {}
        })();
        """
    }

    /// In Search's world, the main frame: the page's words passed on to
    /// Search (MeetPiPRelay).
    static let bridge = """
    (function () {
      var h = window.webkit && webkit.messageHandlers && webkit.messageHandlers.\(MeetPiPRelay.name);
      if (!h || window.__meetPiPBridged) return;
      window.__meetPiPBridged = true;
      h.postMessage({ kind: 'fresh' });
      window.addEventListener('__searchDocPiP:say', function (e) {
        var m;
        try { m = JSON.parse(e.detail); } catch (x) { return; }
        if (!m || typeof m.kind !== 'string') return;
        h.postMessage({ kind: m.kind.slice(0, 400), width: +m.width || 0, height: +m.height || 0 });
      });
    })();
    """

    /// Run in Search's world on the call's page: Meet's handler, as Chrome
    /// calls it on a tab switch.
    static let enter = "window.dispatchEvent(new CustomEvent('__searchDocPiP:enter')); 1"

    enum Take { case open(WKWebView), refuse, pass }

    /// The panel WebKit's new window becomes, when the call's page asked for
    /// it just now (requestWindow). `.pass`: an ordinary window.open, left to
    /// the usual paths. `.refuse`: an auto-opened Meet PiP blocked by Grounded.
    @MainActor static func take(
        for opener: Tab,
        from webView: WKWebView,
        action: WKNavigationAction,
        features: WKWindowFeatures,
        configuration: WKWebViewConfiguration,
        browser: Browser
    ) -> Take {
        let now = ProcessInfo.processInfo.systemUptime
        guard on,
              action.sourceFrame.isMainFrame,
              applies(webView.url),
              let asked = opener.meetPiPAsk,
              now - asked.at < 2
        else {
            return .pass
        }
        let target = action.request.url?.absoluteString ?? ""
        guard target.isEmpty || target == "about:blank" else {
            return .pass
        }
        // A click on the page, as for any window; or Search's own tab
        // switch, which is good for this window only and only once — never
        // for a pop-up of another kind.
        let switched = opener.meetPiPAuto.map { now - $0 < 3 } ?? false
        opener.meetPiPAuto = nil
        guard switched || opener.popupGesture.take(origin: PopupGesture.origin(action.sourceFrame), mainFrame: true)
        else {
            return .pass
        }
        opener.meetPiPAsk = nil
        if switched, webView.url?.host().map(Grounded.holds) == true {
            return .refuse
        }
        let auto = switched
        MeetPiPWindow.all.filter { $0.openerID == opener.id }.forEach { $0.close() }
        let size = NSSize(
            width: features.width?.doubleValue ?? asked.width,
            height: features.height?.doubleValue ?? asked.height
        )
        let window = MeetPiPWindow(
            opener: opener,
            browser: browser,
            configuration: configuration,
            size: size,
            host: webView.url?.host() ?? "",
            auto: auto
        )
        return .open(window.web)
    }

    /// The tab in front changed: a call left gets Meet's window, as in
    /// Chrome; the call come back to loses the one that opened by itself.
    @MainActor static func switched(from left: Tab?, to now: Tab?) {
        if let now {
            MeetPiPWindow.all.filter { $0.openerID == now.id && $0.auto }.forEach { $0.close() }
        }
        guard on,
              let left,
              left.meetPiPArmed,
              let web = left.built,
              applies(web.url),
              web.url?.host().map(Grounded.holds) != true,
              StageView.onCall(web),
              !MeetPiPWindow.all.contains(where: { $0.openerID == left.id })
        else {
            return
        }
        // Chrome's switch is the gesture its handler opens the window with:
        // here, a grant for Meet's window alone (see take).
        left.meetPiPAuto = ProcessInfo.processInfo.systemUptime
        web.evaluateInSearch(enter)
    }
}

/// The page's words, from MeetPiP.bridge in Search's world.
final class MeetPiPRelay: NSObject, WKScriptMessageHandler {
    static let name = "officeMeetPiP"
    weak var tab: Tab?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any],
              let kind = body["kind"] as? String else {
            return
        }
        let width = (body["width"] as? Double) ?? 0, height = (body["height"] as? Double) ?? 0
        MainActor.assumeIsolated {
            guard let tab, let web = message.webView, web === tab.built else {
                return
            }
            switch kind {
            case "fresh":
                tab.meetPiPArmed = false
                tab.meetPiPAsk = nil
            case "armed", "disarmed":
                tab.meetPiPArmed = kind == "armed" && MeetPiP.applies(web.url)
            case "ask":
                guard MeetPiP.applies(web.url), width > 0, height > 0 else {
                    return
                }
                tab.meetPiPAsk = (ProcessInfo.processInfo.systemUptime, width, height)
            case "back":
                MeetPiPWindow.all.first { $0.openerID == tab.id }?.back()
            default:
                break
            }
        }
    }
}

/// Meet's window: its blank page, in a small panel over every app, in a
/// corner of the screen, with no title bar: only Meet's own tiles and
/// buttons show, as in Chrome, and a drag anywhere on it moves it. Its page
/// can't go anywhere, open anything or use the camera; it closes with its
/// call's tab, and when its page closes it.
@MainActor
final class MeetPiPWindow: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    private(set) static var all: [MeetPiPWindow] = []

    let openerID: UUID
    let web: MeetPiPWebView
    let container: MeetPiPContainerView
    let panel: NSPanel
    var backButton: MeetPiPBackButton {
        container.backButton
    }
    /// Opened by Search on a tab switch, so closed when you come back.
    let auto: Bool
    let host: String
    private weak var browser: Browser?
    private var closing = false

    /// Never on screen in a test run: made, filled and driven, not shown.
    static var shows: Bool {
        !Store.testing
    }

    init(opener: Tab, browser: Browser, configuration: WKWebViewConfiguration, size: NSSize, host: String, auto: Bool) {
        openerID = opener.id
        self.auto = auto
        self.host = host
        self.browser = browser
        // None of the opener's scripts or handlers: a page of the site's own
        // to draw into, nothing of Search's in it.
        configuration.userContentController = WKUserContentController()
        web = MeetPiPWebView(frame: .zero, configuration: configuration)
        let screen = (browser.window?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(
            x: 0,
            y: 0,
            width: 1440,
            height: 900
        )
        let fitted = Self.fit(size, in: screen)
        let place = NSRect(
            x: screen.maxX - fitted.width - 20,
            y: screen.minY + 20,
            width: fitted.width,
            height: fitted.height
        )
        // Titled for the system's round corners, shadow and edges to size it
        // by; the bar itself see-through, empty and under the page.
        panel = NSPanel(contentRect: place, styleMask: Self.style, backing: .buffered, defer: true)
        container = MeetPiPContainerView(frame: NSRect(origin: .zero, size: fitted), web: web)
        super.init()
        panel.title = host
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        // Its close button stays, as Chrome's window keeps one: without it,
        // leaving the call or going back to its tab was the only way out.
        for kind in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(kind)?.isHidden = true
        }
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Key on a click, without bringing Search forward: with another app
        // in front, the first click on Meet's buttons is a click on them.
        panel.becomesKeyOnlyIfNeeded = false
        panel.minSize = Self.smallestFrame
        panel.delegate = self
        web.navigationDelegate = self
        web.uiDelegate = self
        backButton.target = self
        backButton.action = #selector(returnToTab)
        panel.contentView = container
        container.layoutSubtreeIfNeeded()
        Self.all.append(self)
        if Self.shows {
            panel.orderFront(nil)
        }
    }

    private static var smallestFrame: NSSize {
        MeetPiP.smallest
    }

    static let style: NSWindow.StyleMask = [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel]

    /// Meet's back-to-tab button (see MeetPiP.page): the call's tab in
    /// front in its window, Search forward, and the panel gone, as Chrome's
    /// back-to-tab does. Only for a click on the panel just now: the page
    /// can say "back" whenever it likes, and gets nothing for it otherwise.
    func back() {
        guard ProcessInfo.processInfo.systemUptime - web.clicked < 1 else {
            return
        }
        returnToTab()
    }

    /// Search's own back-to-tab button on the panel: closes the panel and
    /// brings the call's tab forward directly.
    @objc func returnToTab() {
        guard let browser else {
            return
        }
        let id = openerID
        close()
        browser.showCall(id)
    }

    static func fit(_ size: NSSize, in screen: NSRect) -> NSSize {
        let most = NSSize(
            width: min(MeetPiP.largest.width, screen.width / 2),
            height: min(MeetPiP.largest.height, screen.height * 0.7)
        )
        return NSSize(
            width: min(max(size.width, MeetPiP.smallest.width), most.width),
            height: min(max(size.height, MeetPiP.smallest.height), most.height)
        )
    }

    /// Closes its page — which tells the call's page by pagehide — and goes.
    func close() {
        guard !closing else {
            return
        }
        closing = true
        Self.all.removeAll { $0 === self }
        backButton.target = nil
        panel.delegate = nil
        panel.orderOut(nil)
        panel.close()
        web.navigationDelegate = nil
        web.uiDelegate = nil
        web.removeFromSuperview()
        // As a tab's view is let go: its page closed now, its window.closed
        // true for the call's page, rather than whenever the view is freed.
        let close = NSSelectorFromString("_close")
        if web.responds(to: close) {
            web.perform(close)
        }
    }

    func windowWillClose(_ notification: Notification) {
        close()
    }

    func webViewDidClose(_ webView: WKWebView) {
        close()
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        // Its own blank page only, and the frames the site puts in it.
        guard action.targetFrame?.isMainFrame ?? true else {
            return decisionHandler(.allow)
        }
        let target = action.request.url?.absoluteString ?? ""
        decisionHandler(target.isEmpty || target == "about:blank" ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        nil
    }

    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.deny)
    }

    /// outerWidth and the rest, as for a tab (see Browser's).
    @objc(_webView:getWindowFrameWithCompletionHandler:)
    func webView(_ webView: WKWebView, getWindowFrameWithCompletionHandler done: @escaping (CGRect) -> Void) {
        done(panel.frame)
    }

    /// resizeTo: Meet sizes its window to the layout it draws. Kept in its
    /// corner, at most the size requestWindow could ask for.
    @objc(_webView:setWindowFrame:)
    func webView(_ webView: WKWebView, setWindowFrame frame: CGRect) {
        let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? panel.frame
        let size = Self.fit(frame.size, in: screen)
        let old = panel.frame
        panel.setFrame(
            NSRect(x: old.maxX - size.width, y: old.minY, width: size.width, height: size.height),
            display: Self.shows
        )
    }

    /// What the bench reports.
    var state: [String: Any] {
        [
            "opener": openerID.uuidString,
            "auto": auto,
            "host": host,
            "shown": panel.isVisible,
            "style": panel.styleMask.rawValue,
            "titleShown": panel.titleVisibility == .visible || !panel.titlebarAppearsTransparent,
            "buttonsShown": [NSWindow.ButtonType.miniaturizeButton, .zoomButton]
                .contains { panel.standardWindowButton($0)?.isHidden == false },
            "closeShown": panel.standardWindowButton(.closeButton)?.isHidden == false,
            "backShown": !backButton.isHidden,
            "firstMouse": web.acceptsFirstMouse(for: nil),
            "keyOnClick": panel.canBecomeKey && !panel.becomesKeyOnlyIfNeeded,
            "level": panel.level.rawValue,
            "frame": [
                panel.frame.minX,
                panel.frame.minY,
                panel.frame.width,
                panel.frame.height,
            ],
            "url": web.url?.absoluteString ?? "",
        ]
    }
}

/// Meet's page in its panel. A first click reaches the page with another
/// app in front (WebKit takes it for a click that only brings the window
/// forward, otherwise), and a drag anywhere on it moves the panel, which has
/// no title bar to hold: past a few points the page hears no more of it, and
/// is let go away from the button it was pressed on, so nothing is clicked.
final class MeetPiPWebView: WKWebView {
    /// When a hand last pressed on it (see MeetPiPWindow.back).
    private(set) var clicked: TimeInterval = -.infinity
    private var grab: (mouse: NSPoint, origin: NSPoint)?
    private var moving = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        clicked = ProcessInfo.processInfo.systemUptime
        grab = window.map { (NSEvent.mouseLocation, $0.frame.origin) }
        moving = false
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let grab else {
            return super.mouseDragged(with: event)
        }
        let mouse = NSEvent.mouseLocation
        let dx = mouse.x - grab.mouse.x, dy = mouse.y - grab.mouse.y
        guard moving || hypot(dx, dy) >= 4 else {
            return super.mouseDragged(with: event)
        }
        moving = true
        window.setFrameOrigin(NSPoint(x: grab.origin.x + dx, y: grab.origin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            grab = nil
            moving = false
        }
        guard moving,
              let window,
              let away = NSEvent.mouseEvent(
                  with: .leftMouseUp,
                  location: NSPoint(x: -10_000, y: -10_000),
                  modifierFlags: event.modifierFlags,
                  timestamp: event.timestamp,
                  windowNumber: window.windowNumber,
                  context: nil,
                  eventNumber: event.eventNumber,
                  clickCount: event.clickCount,
                  pressure: 0
              )
        else {
            return super.mouseUp(with: event)
        }
        super.mouseUp(with: away)
    }
}

/// Content view of `MeetPiPWindow`: hosts Meet's page beneath Search's own
/// hover-revealed "Back to tab" button in the top-right corner. Holding the
/// tracking area on the parent keeps the button visible as the pointer moves
/// from the page onto the button.
final class MeetPiPContainerView: NSView {
    let web: MeetPiPWebView
    let backButton = MeetPiPBackButton()
    private(set) var controlsVisible = false

    private static let buttonSize: CGFloat = 28
    private static let buttonInset: CGFloat = 8

    init(frame: NSRect, web: MeetPiPWebView) {
        self.web = web
        super.init(frame: frame)
        wantsLayer = true

        web.autoresizingMask = [.width, .height]
        web.frame = bounds
        addSubview(web)

        let symbol = NSImage(systemSymbolName: "pip.exit", accessibilityDescription: "Back to tab")
        let look = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            .applying(.init(paletteColors: [.white]))
        backButton.image = symbol?.withSymbolConfiguration(look)
        backButton.isBordered = false
        backButton.bezelStyle = .regularSquare
        backButton.imagePosition = .imageOnly
        backButton.toolTip = "Back to tab"
        backButton.setAccessibilityLabel("Back to tab")
        backButton.wantsLayer = true
        backButton.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.55).cgColor
        backButton.layer?.cornerRadius = Self.buttonSize / 2
        backButton.alphaValue = 0
        addSubview(backButton)
        positionControls()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    private func positionControls() {
        web.frame = bounds
        let size = Self.buttonSize, inset = Self.buttonInset
        backButton.frame = NSRect(
            x: bounds.width - size - inset,
            y: bounds.height - size - inset,
            width: size,
            height: size
        )
    }

    override func layout() {
        super.layout()
        positionControls()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        setControlsVisible(true)
    }

    override func mouseExited(with event: NSEvent) {
        setControlsVisible(false)
    }

    func setControlsVisible(_ visible: Bool) {
        controlsVisible = visible
        let alpha: CGFloat = visible ? 1 : 0
        if Store.testing {
            backButton.alphaValue = alpha
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.seconds(0.16)
            backButton.animator().alphaValue = alpha
        }
    }
}

/// First-click button so returning to the meeting tab works in one click even
/// while another app is frontmost.
final class MeetPiPBackButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}
