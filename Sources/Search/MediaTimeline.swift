import WebKit

struct MediaTimeline: Equatable {
    var position: Double
    let duration: Double

    init?(_ position: Double, _ duration: Double) {
        guard position.isFinite, duration.isFinite, duration > 0, duration < 1e10 else { return nil }
        self.duration = duration
        self.position = min(duration, max(0, position))
    }

    func target(_ fraction: Double) -> Double { min(1, max(0, fraction)) * duration }

    static func clock(_ time: Double) -> String {
        let seconds = Int(time)
        let minutes = seconds / 60
        return minutes < 60 ? String(format: "%d:%02d", minutes, seconds % 60)
            : String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, seconds % 60)
    }
}

/// Read and control the active `<audio>` / `<video>` element in Search's isolated
/// world. Keep the element reference in a WeakRef keyed by a per-load token so a
/// stale drag cannot seek or change volume on a replacement element.
@MainActor
struct WebPlayback {
    weak var web: WKWebView?
    let frame: WKFrameInfo?
    let token: String
    var timeline: MediaTimeline?
    var volume: Double
    let title: String
    let artist: String

    static let read = #"""
    const held = window.__officeStilled || [];
    const candidates = [...document.querySelectorAll('video,audio')].filter(m =>
        !m.ended && (!m.paused || held.includes(m)));
    function rank(m) {
        const r = m.getBoundingClientRect();
        return (!m.muted && m.volume > 0 ? 1e10 : 0) + r.width * r.height;
    }
    const m = candidates.sort((a,b) => rank(b) - rank(a))[0];
    if (!m) return null;
    const meta = navigator.mediaSession?.metadata;
    const src = m.currentSrc;
    let ref = window.__searchSidebarMedia;
    if (!ref || ref.element.deref() !== m || ref.src !== src || ref.title !== meta?.title) {
        ref = window.__searchSidebarMedia = {element: new WeakRef(m), src, title: meta?.title, token};
    }
    return {token: ref.token, title: meta?.title || '', artist: meta?.artist || '',
        volume: m.muted ? 0 : m.volume, position: m.currentTime,
        duration: Number.isFinite(m.duration) ? m.duration : 0};
    """#

    static let adjustVolume = #"""
    const ref = window.__searchSidebarMedia, m = ref?.element.deref();
    if (!m?.isConnected || ref.token !== token || m.currentSrc !== ref.src ||
        navigator.mediaSession?.metadata?.title !== ref.title) return false;
    m.volume = level;
    if (level > 0) m.muted = false;
    return true;
    """#

    func setVolume(_ level: Double) {
        guard level.isFinite else { return }
        web?.callAsyncJavaScript(Self.adjustVolume, arguments: ["level": min(1, max(0, level)), "token": token],
                                 in: frame, in: Web.world, completionHandler: nil)
    }

    static let move = #"""
    const ref = window.__searchSidebarMedia, m = ref?.element.deref();
    if (!m?.isConnected || ref.token !== token || m.currentSrc !== ref.src ||
        navigator.mediaSession?.metadata?.title !== ref.title || !Number.isFinite(m.duration)) return false;
    m.currentTime = Math.max(0, Math.min(seconds, m.duration));
    return true;
    """#

    func seek(_ seconds: Double) {
        guard seconds.isFinite, timeline != nil else { return }
        web?.callAsyncJavaScript(Self.move, arguments: ["seconds": seconds, "token": token],
                                 in: frame, in: Web.world, completionHandler: nil)
    }

    static func current(_ tab: Tab) async -> Self? {
        guard let web = tab.built else { return nil }
        for frame in ([nil] + tab.mediaFrames.reversed().map(Optional.some)) {
            guard !Task.isCancelled, tab.built === web else { return nil }
            guard let row = try? await web.callAsyncJavaScript(read, arguments: ["token": UUID().uuidString], in: frame, contentWorld: Web.world) as? [String: Any],
                  let token = row["token"] as? String else { continue }
            return Self(web: web, frame: frame, token: token,
                        timeline: MediaTimeline(row["position"] as? Double ?? 0, row["duration"] as? Double ?? 0),
                        volume: row["volume"] as? Double ?? 1,
                        title: row["title"] as? String ?? "", artist: row["artist"] as? String ?? "")
        }
        return nil
    }
}
