import CoreGraphics
import WebKit

// A paused tab gives the media keys back (#512).
//
// As soon as a page plays sound, WebKit makes the app the Mac's Now Playing
// app: the play/pause keys, and a tap on AirPods, come here. It keeps that
// after the video is paused, for good, so a tab paused and forgotten took the
// keys from Spotify or Music until they played something again. WebKit has no
// setting for it, and muting the page as a whole doesn't change it (measured
// with the bench's `nowplaying`): what it goes by is the element's own
// `muted`. A muted element is never the Now Playing one, and with none left
// the Mac hands the keys back to the app before.
//
// So once a tab that played sound has been quiet for ten seconds, a script in
// Search's world mutes the media there that is paused, remembers which, and
// unmutes those when one of them plays again. Ten seconds, so the play/pause
// key pressed twice still resumes the video. The page reads the real value
// and hears the change, as it would any other; a page that muted something
// itself is never touched, and one that unmutes what Search muted keeps its
// answer, Search forgetting that element. While something plays, the keys are
// WebKit's to give, and stay here.
//
// Only what has played is muted: a player that never made a sound, or one on
// a page the tab has moved on to, was never the Now Playing one. Out of reach
// are a player kept inside a shadow root and one never put in the page (new
// Audio()): those keep the keys as before.
//
// What it costs: a site that saves its player's mute when it changes (Plyr
// does) saves it while Search holds it, and a tab closed then leaves the next
// visit's player muted. And a page that mutes what Search already holds can't
// be told from no change at all, so Search unmutes it when it plays.
//
// One timer a tab, started when its sound stops and gone once it has run, the
// sound starts again, or the page goes (see Tab.heard).
//
// Search in front keeps them (idea 1350). Ten seconds after a YouTube pause,
// the Play key opened Music while Search was the app being used. So while
// Search is the active app, the tab paused last keeps the media keys for as
// long as it likes: its timer runs out and nothing is muted. A switch
// to another app starts a fresh ten seconds, so a brief detour between
// windows can't give the keys back to Music. A newer pause still takes over.
// The rule lives in Keeper, apart from the tabs, for the unit tests.

/// What hands the media keys back: a tab.
@MainActor
protocol HandsKeysBack: AnyObject {
    func handBack()
}

/// Which quiet tab keeps the media keys while Search is in front: the one
/// paused last, once its ten seconds are up, until Search goes to the
/// background for ten seconds or another tab is paused.
@MainActor
final class MediaKeysKeeper {
    static let shared = MediaKeysKeeper()

    /// Whether Search is the active app.
    var active: () -> Bool = { NSApp?.isActive ?? false }
    /// Whether the paused tab keeps the media keys even in the background
    /// (Settings › Keyboard & Mouse › Advanced › Mouse and key habits, #1989).
    var keepsInBackground: () -> Bool = { Shared.prefs.keepsMediaKeys }
    /// The tab paused last.
    private weak var last: HandsKeysBack?
    /// Its ten seconds ran out with Search in front: it kept the keys.
    private(set) var keeping = false
    private var leaving: NSObjectProtocol?
    private var returning: NSObjectProtocol?
    private let workspace = NSWorkspace.shared.notificationCenter
    private var sleepObservers: [NSObjectProtocol] = []
    /// Losing focus to the lock screen during system sleep is not a switch
    /// to another app. Even a maintenance wake can let a quiet timer run.
    private var sleeping = false
    private(set) var grace: Timer?

    init(watching: Bool = true) {
        guard watching else { return }
        leaving = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                                         object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resigned() }
        }
        returning = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                           object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.didWake(screenAwake: CGDisplayIsActive(CGMainDisplayID()) != 0)
                self?.cancelGrace()
            }
        }
        sleepObservers = [
            workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.willSleep() }
            },
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didWake(screenAwake: CGDisplayIsActive(CGMainDisplayID()) != 0) }
            },
            workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didWake(screenAwake: true) }
            }
        ]
    }

    deinit { for observer in sleepObservers { workspace.removeObserver(observer) } }

    func willSleep() {
        sleeping = true
        cancelGrace()
    }

    /// The display may still be asleep on didWake, or wake afterward. Start
    /// the ordinary background grace once, on an interactive wake, not a
    /// dark wake or a display-only wake with no preceding system sleep.
    func didWake(screenAwake: Bool) {
        guard sleeping, screenAwake else { return }
        sleeping = false
        if !active() { resigned() }
    }

    func cancelGrace() {
        grace?.invalidate()
        grace = nil
    }

    // The tab's quiet timer may have fired already, or may fire during
    // this interval. Only release once both timers have elapsed.
    func resigned() {
        cancelGrace()
        guard !sleeping, last != nil, !keepsInBackground() else { return }
        grace = Timer.scheduledTimer(withTimeInterval: MediaKeys.wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.grace = nil
                self?.releaseIfBackgrounded()
            }
        }
    }

    /// A tab's sound stopped. The tab that kept the keys before, if
    /// another, is handed back to give them up now.
    func paused(_ tab: HandsKeysBack) -> HandsKeysBack? {
        cancelGrace()
        let before = keeping && last !== tab ? last : nil
        last = tab
        keeping = false
        return before
    }

    /// A tab's sound started again: whatever it kept, it plays now.
    func played(_ tab: HandsKeysBack) {
        if last === tab {
            cancelGrace()
            last = nil
            keeping = false
        }
    }

    /// A tab's ten seconds ran out: true to hand the keys back now, false
    /// when it is the one paused last and Search is in front, or when keeping
    /// the media keys on a paused tab is turned on (#1989).
    func handsBack(_ tab: HandsKeysBack) -> Bool {
        guard last === tab else { return true }
        guard sleeping || active() || grace != nil || keepsInBackground() else {
            last = nil
            return true
        }
        keeping = true
        return false
    }

    /// After the background grace period: the tab that kept the keys, if any.
    /// Left alone while keeping media keys on a paused tab is turned on.
    func left() -> HandsKeysBack? {
        guard !sleeping, !keepsInBackground(), keeping else { return nil }
        defer {
            keeping = false
            last = nil
        }
        return last
    }

    /// Called when Settings › Keyboard & Mouse › Advanced › Mouse and key
    /// habits › Keep media keys on a paused tab changes: if turned off while
    /// Search is in the background, hand back any tab that was kept.
    func settingChanged() {
        cancelGrace()
        releaseIfBackgrounded()
    }

    private func releaseIfBackgrounded() {
        guard !active() else { return }
        left()?.handBack()
    }
}

final class MediaKeys: NSObject, WKScriptMessageHandler {
    static let name = "officeMedia"

    /// How long a tab that played sound has to be quiet.
    static let wait: TimeInterval = 10

    /// A one-off system sleep reaches more embedded players. Frequent media
    /// operations keep their existing bound of the newest eight frames.
    var frames: ArraySlice<WKFrameInfo> { sleepFrames.suffix(8) }
    private(set) var sleepFrames: [WKFrameInfo] = []
    private var playingFrames: Set<String> = []

    /// Every frame, in Search's world: the page never sees it, and it sees
    /// the page's media and their events as they are.
    static let watch = """
    (function () {
      if (window.__officeMedia) return;
      // Played here at some point: only these were ever the Now Playing one.
      // Held: muted here, to be unmuted when they play.
      var played = new WeakSet(), held = new WeakSet(), watched = new WeakSet(), told = false;
      window.__searchMediaPlayed = el => played.has(el);
      function plays(e) {
        // Only the element's own play counts: a page's synthetic 'play'
        // event neither marks it as played nor unmutes what Search holds.
        if (!e.isTrusted) return;
        var el = e.target;
        played.add(el);
        if (held.has(el)) { held.delete(el); el.muted = false; }
      }
      function unhold(e) {
        // A reused player moving to the next track (a playlist in a background
        // tab) gets its sound back before play() runs, so WebKit never sees a
        // muted video trying to start behind another tab.
        if (!e.isTrusted) return;
        var el = e.target;
        if (held.has(el)) { held.delete(el); el.muted = false; }
      }
      function changed(e) {
        // Unmuted by the page, or its controls, while held: theirs wins.
        if (held.has(e.target) && !e.target.muted) held.delete(e.target);
      }
      window.__officeMedia = function () {
        document.querySelectorAll('audio, video').forEach(function (el) {
          if (!el.paused || el.muted || held.has(el) || !played.has(el) || el.webkitPresentationMode === 'picture-in-picture') return;
          held.add(el);
          // Its own ears too: taken out of the page, or the page's listeners
          // wiped by document.open(), it still hears its play.
          if (!watched.has(el)) {
            watched.add(el);
            el.addEventListener('play', plays, true);
            el.addEventListener('emptied', unhold, true);
            el.addEventListener('loadstart', unhold, true);
            el.addEventListener('volumechange', changed, true);
          }
          el.muted = true;
        });
      };
      document.addEventListener('play', function (e) {
        if (!e.isTrusted) return;
        plays(e);
        // A frame below the page says once that it plays, to be looked in.
        if (!told && window.top !== window) {
          told = true;
          var relay = window.webkit && webkit.messageHandlers && webkit.messageHandlers.officeMedia;
          if (relay) relay.postMessage('plays');
        }
      }, true);
      document.addEventListener('emptied', unhold, true);
      document.addEventListener('loadstart', unhold, true);
      document.addEventListener('volumechange', changed, true);
      // The page's own document and any embedded frame say whether a video
      // is playing, each time that changes: leaving the tab then reaches for
      // the floating window only when there is something to float (see
      // Browser.lift). A muted video plays without a sound, so the tab's
      // speaker can't tell. The same videos Isolate.on looks through.
      var fid = window.top === window ? 'main' : Math.random().toString(36).slice(2);
      var playing = false;
      function sendState(now) {
        var relay = window.webkit && webkit.messageHandlers && webkit.messageHandlers.officeMedia;
        if (relay) relay.postMessage({ id: fid, playing: now });
      }
      function playback(e) {
        // WebKit pausing a silent video as its page goes out of sight is no
        // stop: it floats all the same (see Isolate.watch), and is read
        // again once the page can be seen.
        if (e && e.type === 'pause' && e.isTrusted && document.visibilityState === 'hidden') return;
        var now = false, videos = document.getElementsByTagName('video');
        for (var i = 0; i < videos.length; i++) {
          if (!videos[i].paused && !videos[i].ended) { now = true; break; }
        }
        if (now === playing) return;
        playing = now;
        sendState(now);
      }
      ['play', 'playing', 'pause', 'ended', 'emptied'].forEach(function (name) {
        document.addEventListener(name, playback, true);
      });
      document.addEventListener('visibilitychange', function () {
        if (document.visibilityState === 'visible') playback();
      }, true);
      // Clear a subframe's playing flag when it navigates away or is removed
      // from the host document so tab.playingVideo does not stay stuck true.
      if (window.top !== window) {
        var clear = function () {
          if (!playing) return;
          playing = false;
          sendState(false);
        };
        window.addEventListener('pagehide', clear);
        window.addEventListener('beforeunload', clear);
      }
      // Back from the back-forward cache, the browser has forgotten: said again.
      window.addEventListener('pageshow', function (e) {
        if (!e.persisted) return;
        playing = null;
        playback();
      });
    })();
    """

    /// What the timer runs, in the page and in each frame that played.
    static let hush = "window.__officeMedia && window.__officeMedia(); 0"

    weak var tab: Tab?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let frame = message.frameInfo
        let body = message.body
        MainActor.assumeIsolated {
            // This tab's page only: a controller can be shared.
            guard let tab, let web = tab.built, web === message.webView else { return }
            if let state = body as? [String: Any],
               let fid = state["id"] as? String,
               let playing = state["playing"] as? Bool {
                if playing { playingFrames.insert(fid) } else { playingFrames.remove(fid) }
                tab.playingVideo = !playingFrames.isEmpty
                return
            }
            // The video scrolled out of sight, or back (see ScrolledPast.swift).
            if frame.isMainFrame, let past = (body as? [String: Any])?["past"] as? Bool {
                Browsers.all.first { $0.visibleTabIDs.contains(tab.id) }?.scrolled(tab, past: past)
                return
            }
            guard !frame.isMainFrame else { return }
            // Each frame's document says it once.
            sleepFrames.append(frame)
            if sleepFrames.count > 64 { sleepFrames.removeFirst(sleepFrames.count - 64) }
        }
    }

    /// The page went: its frames with it.
    func forget() {
        sleepFrames = []
        playingFrames.removeAll()
    }
}
