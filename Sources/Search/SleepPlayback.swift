import AppKit
import WebKit

/// Putting the Mac to sleep is different from closing a window. A blanket
/// pause of a web view stops receive-only calls even without camera capture.
@MainActor
final class SleepPlayback {
    private static var shared: SleepPlayback?

    static func start() {
        guard shared == nil else { return }
        shared = SleepPlayback(NSWorkspace.shared.notificationCenter, tabs: liveTabs)
    }

    static func liveTabs() -> [Tab] {
        Browsers.all.flatMap { $0.tabs + $0.parkedTabs + $0.allPeekPages } + LittleWindow.all.map(\.tab)
    }

    private let center: NotificationCenter
    private var observers: [NSObjectProtocol] = []
    private struct Waiting {
        weak var tab: Tab?
        weak var page: PageView?
    }
    private var waiting: [Waiting] = []

    init(_ center: NotificationCenter, tabs: @escaping @MainActor () -> [Tab]) {
        self.center = center
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sleep(tabs()) }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.wake() }
        })
    }

    deinit { for observer in observers { center.removeObserver(observer) } }

    /// Queue the work without keeping the Mac awake, waiting for a WebKit
    /// reply, or waking a put-down tab. Display sleep does not come here.
    private func sleep(_ tabs: [Tab]) {
        var seen = Set<ObjectIdentifier>()
        for tab in tabs {
            guard let page = tab.built, !tab.stilled, !tab.onCall, !StageView.onCall(page),
                  seen.insert(ObjectIdentifier(page)).inserted else { continue }
            // WebKit can interrupt the sound just before macOS notifies us.
            let justHeard = tab.lastHeard.map { Date().timeIntervalSince($0) < MediaKeys.wait } ?? false
            guard tab.noisy || tab.playingVideo || justHeard else { continue }
            if !waiting.contains(where: { $0.page === page }) { waiting.append(Waiting(tab: tab, page: page)) }
            run(Self.pause, in: tab, page)
        }
    }

    private func wake() {
        defer { waiting.removeAll() }
        for item in waiting {
            guard let tab = item.tab, let page = item.page, tab.built === page else { continue }
            let check = !tab.stilled && !tab.onCall && !StageView.onCall(page)
            run("globalThis.__searchFinishSleep?.(\(check));", in: tab, page)
        }
    }

    private func run(_ script: String, in tab: Tab, _ page: PageView) {
        for frame in tab.sleepMediaFrames { page.evaluateInSearch(script, in: frame) }
        page.evaluateInSearch(script)
    }

    /// If macOS had already paused a player, JavaScript pause() alone may
    /// leave WebKit's interruption-resume flag intact. On wake check only
    /// that same player and source, once. Never cancel a later play event.
    /// Everything here runs in Search's isolated world, not the site's.
    static let pause = """
    (() => {
      // A repeated sleep notification may follow a brief maintenance wake.
      globalThis.__searchFinishSleep?.(true);
      // A stream can have come from a different frame's JS realm.
      const stream = el => typeof el.srcObject?.getTracks === 'function';
      const interrupted = [], roots = [document];
      for (const root of roots) {
        for (const el of root.querySelectorAll('*')) {
          if (el.shadowRoot) roots.push(el.shadowRoot);
          if (!(el instanceof HTMLMediaElement) || el.ended || stream(el)) continue;
          if (!el.paused || globalThis.__searchMediaPlayed?.(el) || el.played.length) {
            interrupted.push([el, el.currentSrc, el.srcObject]);
            if (!el.paused) el.pause();
          }
        }
      }
      if (!interrupted.length) return;
      const cancel = e => { if (e.isTrusted) finish(false); };
      const finish = check => {
        delete globalThis.__searchFinishSleep;
        document.removeEventListener('pointerdown', cancel, true);
        document.removeEventListener('keydown', cancel, true);
        window.removeEventListener('pagehide', cancel, true);
        if (!check) return;
        for (const [el, src, object] of interrupted)
          if (el.isConnected && !el.paused && !el.ended && el.currentSrc === src &&
              el.srcObject === object && !stream(el)) el.pause();
      };
      globalThis.__searchFinishSleep = finish;
      document.addEventListener('pointerdown', cancel, true);
      document.addEventListener('keydown', cancel, true);
      window.addEventListener('pagehide', cancel, true);
    })();
    """
}
