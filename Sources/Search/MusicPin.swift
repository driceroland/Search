import SwiftUI

/// A display hint only: WebKit decides which pages make sound, and the
/// browser's existing player and mute button still work on every site.
enum MusicPin {
    static let key = "pins.musicNotes"
    enum Surface: Equatable { case pin, player }

    private static let players: Set<String> = [
        "music.yandex.ru", "music.yandex.by", "music.vk.com",
        "soundcloud.com", "www.soundcloud.com", "open.spotify.com", "music.apple.com",
        "deezer.com", "www.deezer.com", "listen.tidal.com", "play.qobuz.com",
        "music.youtube.com", "music.amazon.com", "music.amazon.co.uk", "music.amazon.de",
        "music.amazon.fr", "music.amazon.es", "music.amazon.it", "pandora.com", "www.pandora.com",
    ]

    static func knows(_ address: URL?) -> Bool {
        guard let address, let host = address.host()?.lowercased() else { return false }
        // The silent local playback probe does not contact a music service.
        // Never recognizes a fixture in a regular browser run.
        if Store.testing, host == "127.0.0.1", address.scheme == "http",
           address.path() == "/music-note-fixture", Store.settings.bool(forKey: "test.musicPinFixture") {
            return true
        }
        guard address.scheme?.lowercased() == "https" else { return false }
        if players.contains(host) { return true }
        let parts = address.pathComponents.dropFirst()
        if host == "tidal.com" {
            return ["track", "album", "browse"].contains(parts.first ?? "")
        }
        if host == "vk.com" || host == "vk.ru" {
            guard let page = parts.first else { return false }
            if ["music", "audio", "audios"].contains(page) { return true }
            // A person's audio library (/audios123), or an individual track
            // (/audio-123_456), not an arbitrary profile beginning in "audio".
            return page.range(of: #"^audios?-?[0-9]+(?:_[0-9]+)?$"#, options: .regularExpression) != nil
        }
        // Artist storefronts are not all music: keep merch-only pages out.
        if host.hasSuffix(".bandcamp.com") && host.split(separator: ".").count == 3 {
            return parts.first == "album" || parts.first == "track" || parts.first == "music"
        }
        if host == "bandcamp.com" { return parts.first == "discover" || parts.first == "EmbeddedPlayer" }
        return false
    }

    static func shows(enabled: Bool, pinned: Bool, audible: Bool, muted: Bool,
                      paused: Bool, isPrivate: Bool, url: URL?) -> Bool {
        enabled && pinned && audible && !muted && !paused && !isPrivate && knows(url)
    }

    @MainActor static func shows(tab: Tab, enabled: Bool, surface: Surface = .pin,
                                 playerVisible: Bool = false) -> Bool {
        (surface == .player || !playerVisible)
            && !tab.nav.loading && shows(enabled: enabled, pinned: surface == .player || tab.pin != nil,
                                  audible: tab.noisy, muted: tab.muted, paused: tab.stilled,
                                  isPrivate: tab.shy, url: tab.pageAddress)
    }
}

extension EnvironmentValues {
    @Entry var musicPinNotes = false
    @Entry var musicPinMotion = false
    @Entry var musicPinVisible = true
    // A background player already wearing the decoration: the corresponding
    // pin does not need another animated copy. Empty in icons-only/top layout.
    @Entry var musicPinFooterTabs: Set<Tab.ID> = []
}

/// Shared wall-clock phase; no independent particle timers, random state,
/// or preference/window writes per frame. Three small glyphs at most.
struct MusicPinParticle: Equatable {
    static let framesPerSecond = 24.0
    static let interval = 0.64
    static let lifetime = 1.60
    static let limit = 3

    let x: CGFloat
    let y: CGFloat
    let opacity: Double
    let size: CGFloat
    let rotation: Double

    private static func mix(_ value: UInt64) -> UInt64 {
        var n = value &+ 0x9E3779B97F4A7C15
        n = (n ^ (n >> 30)) &* 0xBF58476D1CE4E5B9
        n = (n ^ (n >> 27)) &* 0x94D049BB133111EB
        return n ^ (n >> 31)
    }

    /// The note starts in the favicon's upper edge, grows while travelling
    /// above the row, and fades. Each group of three emissions visits all
    /// three lanes, with a different order and small variation in each.
    static func pose(age: Double, sequence: Int64, seed: UInt64,
                     icon: CGFloat, room: CGFloat, surface: MusicPin.Surface) -> Self {
        let t = min(1.0, max(0.0, age))
        let random = mix(seed ^ UInt64(bitPattern: sequence))
        let group = mix(seed ^ UInt64(bitPattern: sequence / 3))
        let slot = Int((sequence % 3 + 3) % 3)
        let lane = Int((group % 3 + UInt64(group & 4 == 0 ? slot : (3 - slot) % 3)) % 3)
        let drift = [-0.66, 0.0, 0.54][lane]
        let variation = Double((random >> 8) & 255) / 255.0
        let lift = t * (2 - t)
        let sway = sin(t * .pi) * (variation - 0.5) * 0.14
        let start = (variation - 0.5) * 0.14
        let first = -icon * 0.43
        let last = MusicPinFlightBox.endY(icon: icon, room: room, surface: surface)
        let fade = min(1.0, max(0.0, (t - 0.50) / 0.50))
        let alpha = t > 0 && t < 1
            ? 0.78 * min(1.0, t / 0.10) * (1 - fade * fade * (3 - 2 * fade)) : 0
        return Self(x: icon * (start + drift * t + sway),
                    y: first + (last - first) * lift,
                    opacity: alpha,
                    size: max(4, icon * (0.29 + 0.27 * t) * (0.92 + 0.16 * variation)),
                    rotation: (variation - 0.5) * 13 + drift * 24 * t)
    }

    /// Same discrete time for every visible decoration. A per-tab phase
    /// keeps two playing tabs from moving in lockstep. There are always
    /// notes arriving rather than V3's long quiet interval.
    static func samples(seconds: Double, seed: UInt64, icon: CGFloat,
                        room: CGFloat, surface: MusicPin.Surface) -> [Self] {
        guard seconds.isFinite, abs(seconds) < 1e12, icon > 0, room > 0 else { return [] }
        let tick = floor(seconds * framesPerSecond) / framesPerSecond
        let time = tick + Double(seed % 640) / 1000
        let newest = Int64(floor(time / interval))
        return (0..<limit).compactMap { offset in
            let sequence = newest - Int64(offset)
            let age = (time - Double(sequence) * interval) / lifetime
            guard age > 0, age < 1 else { return nil }
            let p = pose(age: age, sequence: sequence, seed: seed, icon: icon, room: room, surface: surface)
            return p.opacity > 0 ? p : nil
        }
    }
}

/// A real drawing region, including the air ABOVE the player's top edge.
/// V3 drew a tiny fixed box around the favicon, and its visible notes never
/// made it past the card's upper boundary. Keep this region bounded rather
/// than repainting the full sidebar.
struct MusicPinFlightBox {
    let width: CGFloat
    let height: CGFloat
    /// Location of the favicon centre within the canvas.
    let anchorY: CGFloat
    /// Offset of the canvas centre from the favicon centre.
    let offsetY: CGFloat

    static func endY(icon: CGFloat, room: CGFloat, surface: MusicPin.Surface) -> CGFloat {
        let beyond = surface == .player ? max(10, icon * 0.72) : min(6, icon * 0.3)
        return -room * 0.5 - beyond
    }

    init(icon: CGFloat, room: CGFloat, surface: MusicPin.Surface) {
        let above = -Self.endY(icon: icon, room: room, surface: surface) + icon * 0.72 + 2
        let below = icon * 0.28 + 2
        width = max(28, icon * 2.7 + 2)
        height = above + below
        anchorY = above
        offsetY = (below - above) * 0.5
    }
}

/// One bounded Canvas. Resolve the same monochrome symbol once each frame,
/// then only position, rotate, scale and fade at most three copies. No
/// per-particle SwiftUI subviews or display link, and no WebKit calls.
struct MusicPinFlyingNotes: View {
    let seconds: Double
    let icon: CGFloat
    let room: CGFloat
    let seed: UInt64
    let surface: MusicPin.Surface

    var body: some View {
        let box = MusicPinFlightBox(icon: icon, room: room, surface: surface)
        Canvas { context, _ in
            let glyph = context.resolve(
                Text(Image(systemName: "music.note"))
                    .font(.system(size: 8, weight: .medium))
                    .foregroundColor(Palette.ink)
            )
            for p in MusicPinParticle.samples(seconds: seconds, seed: seed, icon: icon,
                                              room: room, surface: surface) {
                var note = context
                note.opacity = p.opacity
                note.translateBy(x: box.width * 0.5 + p.x, y: box.anchorY + p.y)
                note.rotate(by: .degrees(p.rotation))
                note.scaleBy(x: p.size / 8, y: p.size / 8)
                note.draw(glyph, at: .zero, anchor: .center)
            }
        }
        .frame(width: box.width, height: box.height)
        .offset(y: box.offsetY)
    }
}

struct MusicPinRestingNotes: View {
    let icon: CGFloat

    var body: some View {
        ZStack {
            Image(systemName: "music.note")
                .font(.system(size: max(5, icon * 0.41), weight: .medium))
                .rotationEffect(.degrees(-12))
                .offset(x: -icon * 0.41, y: -icon * 0.67)
            Image(systemName: "music.note")
                .font(.system(size: max(5, icon * 0.48), weight: .medium))
                .rotationEffect(.degrees(8))
                .offset(x: icon * 0.42, y: -icon * 0.81)
        }
        .foregroundStyle(Palette.ink.opacity(0.65))
        .frame(width: icon, height: icon)
    }
}

/// Only an eligible visible decoration installs a TimelineView. The
/// system's animation schedule coalesces frames; cap it at 24 Hz, and keep
/// the tick *inside* the small mark instead of invalidating the sidebar.
/// No animation schedule exists while paused, muted, folded, inactive,
/// or with Reduce Motion on. The existing buttons take all clicks.
struct MusicPinFlight: View {
    @Environment(\.musicPinNotes) private var enabled
    @Environment(\.musicPinMotion) private var motion
    @Environment(\.musicPinVisible) private var visible
    @Environment(\.musicPinFooterTabs) private var footerTabs
    @Environment(\.inSpaceMap) private var inMap
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var active
    @ObservedObject var tab: Tab
    let icon: CGFloat
    let room: CGFloat
    var surface: MusicPin.Surface = .pin
    @State private var inScroll = true

    private var shows: Bool {
        visible && !inMap && MusicPin.shows(tab: tab, enabled: enabled, surface: surface,
                                            playerVisible: footerTabs.contains(tab.id))
    }
    private var animates: Bool {
        shows && motion && !reduceMotion && !Motion.reduced && active != .inactive
    }

    private var seed: UInt64 { UInt64(bitPattern: Int64(tab.id.hashValue)) }

    @ViewBuilder private var decoration: some View {
        if inScroll {
            if animates {
                TimelineView(.animation(minimumInterval: 1 / MusicPinParticle.framesPerSecond)) { frame in
                    MusicPinFlyingNotes(seconds: frame.date.timeIntervalSinceReferenceDate,
                                        icon: icon, room: room, seed: seed, surface: surface)
                }
            } else {
                MusicPinRestingNotes(icon: icon)
            }
        } else {
            // Preserve a small visibility target, not a running schedule.
            Color.clear
        }
    }

    var body: some View {
        Group {
            if shows {
                if #available(macOS 15.0, *), surface == .pin {
                    // A scroll view's prebuilt rows need not animate while
                    // outside its viewport. Observe only eligible pins,
                    // not every row in the sidebar. On 14 the existing
                    // windowed column and the enclosing visibility guard
                    // still bound the number of views.
                    decoration.frame(width: icon, height: icon)
                        .onScrollVisibilityChange(threshold: 0.16) { inScroll = $0 }
                } else {
                    decoration.frame(width: icon, height: icon)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
