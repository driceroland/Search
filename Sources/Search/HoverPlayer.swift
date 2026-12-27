import SwiftUI

extension EnvironmentValues { @Entry var playerMotion: Namespace.ID? = nil }
enum PlayerPart { case title, icon, play, back, forward }

private struct PlayerMotion: ViewModifier {
    @Environment(\.playerMotion) private var motion
    let part: PlayerPart
    @ViewBuilder func body(content: Content) -> some View {
        if let motion { content.matchedGeometryEffect(id: part, in: motion, properties: .position, anchor: part == .title ? .leading : .center) }
        else { content }
    }
}

extension View { func playerPart(_ part: PlayerPart) -> some View { modifier(PlayerMotion(part: part)) } }

/// Expand upwards from the original row on hover; polling starts only while open.
struct HoverPlayer<Compact: View, Detail: View>: View {
    let height: CGFloat
    @ViewBuilder var compact: () -> Compact
    @ViewBuilder var detail: (Binding<Bool>) -> Detail
    @Environment(\.greys) private var greys
    @Namespace private var motion
    @State private var inside = false
    @State private var expanded = false
    @State private var dragging = false

    var body: some View {
        let transition: AnyTransition = Motion.reduced ? .identity : .opacity
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: expanded ? PlaybackCard.height : height)
            .background(expanded ? Palette.ground : .clear)
            .overlay(alignment: .bottom) { if expanded { detail($dragging).transition(transition) } }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(alignment: .bottom) { if !expanded { compact().transition(transition) } }
            .environment(\.playerMotion, motion)
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(greys.hairline, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onHover { inside = $0 }
            .task(id: inside || dragging) {
                let open = inside || dragging
                guard expanded != open else { return }
                do { try await Task.sleep(for: .milliseconds(open ? 160 : 100)) } catch { return }
                withAnimation(Motion.glide) { expanded = open }
            }
    }
}

struct WebPlayerDetail: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    @Binding var dragging: Bool
    @State private var media: WebPlayback?
    @State private var volumeRevision = 0

    var body: some View {
        let title = media?.title ?? ""
        let artist = media?.artist ?? ""
        PlaybackCard(title: title.isEmpty ? tab.label : title,
                     subtitle: artist.isEmpty ? (tab.pageAddress?.host() ?? "") : artist,
                     icon: tab.icon, monogram: tab.monogram, paused: tab.stilled, timing: media?.timeline,
                     dragging: $dragging, open: { browser.goToPlayer(tab) },
                     close: tab.stilled ? { tab.handPause() } : nil,
                     play: { if tab.stilled { tab.playAgain() } else { tab.still() } },
                     seek: { seconds in
                         media?.seek(seconds)
                         media?.timeline?.position = seconds
                     },
                     volume: tab.muted ? 0 : media?.volume,
                     setVolume: { level in
                         if tab.muted && level > 0 { tab.toggleMute() }
                         volumeRevision &+= 1
                         media?.setVolume(level)
                         media?.volume = level
                     })
            .contextMenu { Button(tab.muted ? "Unmute Tab" : "Mute Tab") { tab.toggleMute() } }
            .task(id: tab.pageAddress) {
                while !Task.isCancelled {
                    let revision = volumeRevision
                    let next = await WebPlayback.current(tab)
                    guard !Task.isCancelled else { return }
                    if !dragging && revision == volumeRevision, let next { media = next }
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
            }
    }
}

struct SpotifyPlayerDetail: View {
    @ObservedObject var player: SpotifyPlayer
    @Binding var dragging: Bool
    @State private var timing: MediaTimeline?

    var body: some View {
        PlaybackCard(title: player.track?.title ?? "Spotify", subtitle: player.track?.artist ?? "",
                     icon: SpotifyRow.icon, monogram: "S", paused: player.pausedFromHere, timing: timing,
                     dragging: $dragging, open: player.activate, close: player.close,
                     play: { if player.pausedFromHere { player.playFromRow() } else { player.pauseFromRow() } },
                     seek: { seconds in
                         player.seekFromRow(seconds)
                         timing?.position = seconds
                     },
                     previous: player.previousFromRow, next: player.nextFromRow)
            .task(id: player.track) {
                timing = nil
                while !Task.isCancelled {
                    let sample = await player.timingFromRow()
                    guard !Task.isCancelled else { return }
                    if !dragging { timing = sample }
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
            }
    }
}

struct PlaybackCard: View {
    @Environment(\.greys) private var greys
    let title: String
    let subtitle: String
    let icon: NSImage?
    let monogram: String
    let paused: Bool
    let timing: MediaTimeline?
    @Binding var dragging: Bool
    let open: () -> Void
    let close: (() -> Void)?
    let play: () -> Void
    let seek: (Double) -> Void
    var previous: (() -> Void)?
    var next: (() -> Void)?
    var volume: Double?
    var setVolume: (Double) -> Void = { _ in }
    @State private var preview: Double?
    @State private var showingVolume = false
    @State private var adjustment: Double?

    static let height: CGFloat = 68

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                if showingVolume, let level = adjustment ?? volume {
                    PlayerSlider(fraction: level, thumb: 10, label: "Volume",
                                 valueText: "\(Int((level * 100).rounded()))%", live: true,
                                 dragging: $dragging, onPreview: { adjustment = $0 },
                                 onCommit: setVolume,
                                 onStep: { setVolume(min(1, max(0, level + Double($0) * 0.05))) })
                    Text("\(Int((level * 100).rounded()))%")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Palette.muted)
                        .frame(width: 31, alignment: .trailing)
                } else {
                    Button(action: open) {
                        Text(title).font(.system(size: 13, weight: .medium))
                            .lineLimit(1).truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .playerPart(.title)
                    .help(subtitle.isEmpty ? title : title + " · " + subtitle)
                }
                if let close { control("xmark", "Put Away", close) }
            }
            .frame(height: 22)

            if let time = timing {
                let value = preview ?? time.position
                PlayerSlider(fraction: value / time.duration, thumb: dragging ? 8 : 5, fillOpacity: 0.75,
                             label: "Playback position",
                             valueText: MediaTimeline.clock(value) + " of " + MediaTimeline.clock(time.duration),
                             previewText: { MediaTimeline.clock(time.target($0)) + " / " + MediaTimeline.clock(time.duration) },
                             dragging: $dragging, onPreview: { preview = $0.map(time.target) },
                             onCommit: { seek(time.target($0)) },
                             onStep: { seek(min(time.duration, max(0, value + Double($0) * 10))) })
                    .frame(height: 12)
            } else {
                Color.clear.frame(height: 12)
            }

            HStack(spacing: 0) {
                Button(action: open) {
                    Mark(icon: icon, letter: monogram, size: 16).frame(width: 21, height: 22)
                }.playerPart(.icon).help("Open player")
                Spacer(minLength: 0)
                control(previous == nil ? "gobackward.10" : "backward.end.fill",
                        previous == nil ? "Back 10 seconds" : "Previous track") {
                    if let previous { previous() } else if let timing { seek(max(0, timing.position - 10)) }
                }.playerPart(.back).disabled(previous == nil && timing == nil)
                Spacer(minLength: 0)
                control(paused ? "play.fill" : "pause.fill", paused ? "Play" : "Pause", play).playerPart(.play)
                Spacer(minLength: 0)
                control(next == nil ? "goforward.10" : "forward.end.fill",
                        next == nil ? "Forward 10 seconds" : "Next track") {
                    if let next { next() } else if let timing { seek(min(timing.duration, timing.position + 10)) }
                }.playerPart(.forward).disabled(next == nil && timing == nil)
                if volume != nil {
                    Spacer(minLength: 0)
                    control(speaker, showingVolume ? "Hide volume" : "Volume") {
                        withAnimation(Motion.quick) { showingVolume.toggle() }
                    }
                    .background(showingVolume ? greys.wash : .clear, in: Circle())
                }
            }
            .frame(height: 22)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background { ZStack { Palette.ground; greys.hover } }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onDisappear { dragging = false }
    }

    private var speaker: String { Self.speaker(adjustment ?? volume ?? 0) }

    /// The speaker for how loud it is, here and on the floating video.
    static func speaker(_ level: Double) -> String {
        switch level {
        case ...0: return "speaker.slash.fill"
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }

    private func control(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: symbol == "xmark" ? 12 : 13, weight: .semibold))
                .foregroundStyle(symbol == "xmark" ? Palette.muted : Palette.ink)
                .frame(width: 21, height: 22).contentShape(Rectangle())
        }
        .help(label).accessibilityLabel(label)
    }
}

private struct PlayerSlider: View {
    let fraction: Double
    let thumb: CGFloat
    var fillOpacity: Double = 1
    let label: String
    let valueText: String
    var live = false
    var previewText: ((Double) -> String)?
    @Binding var dragging: Bool
    var onPreview: ((Double?) -> Void)?
    let onCommit: (Double) -> Void
    let onStep: (Int) -> Void
    @State private var draft: Double?

    var body: some View {
        let shown = min(1, max(0, draft ?? fraction))
        GeometryReader { geo in
            let span = max(1, geo.size.width - thumb)
            let x = span * shown
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.ink.opacity(0.18)).frame(height: 3)
                Capsule().fill(Palette.ink.opacity(fillOpacity)).frame(width: x + thumb / 2, height: 3)
                Circle().fill(Palette.ink).frame(width: thumb, height: thumb).offset(x: x)
            }
            .frame(height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { point in
                    let value = min(1, max(0, (point.location.x - thumb / 2) / span))
                    dragging = true
                    draft = value
                    onPreview?(value)
                    if live { onCommit(value) }
                }
                .onEnded { point in
                    onCommit(min(1, max(0, (point.location.x - thumb / 2) / span)))
                    draft = nil
                    onPreview?(nil)
                    dragging = false
                })
        }
        .overlay(alignment: .top) {
            if let draft, let previewText {
                Text(previewText(draft))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Palette.ground, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                    .offset(y: -18).allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { onStep($0 == .increment ? 1 : -1) }
    }
}
