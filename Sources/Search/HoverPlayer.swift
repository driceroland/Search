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

// Only the changing contents soften during the handoff, keeping the resizing shell on its own spring.
private struct PlayerSwap: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View { content.blur(radius: hidden ? 3 : 0).opacity(hidden ? 0 : 1) }
    static var transition: AnyTransition {
        let swap = AnyTransition.modifier(active: PlayerSwap(hidden: true), identity: PlayerSwap(hidden: false))
        return .asymmetric(insertion: swap.animation(.easeInOut(duration: 0.24).delay(0.08)),
                           removal: swap.animation(.easeInOut(duration: 0.19)))
    }
}

/// Expand upwards from the original row on hover; polling starts only while open.
struct HoverPlayer<Compact: View, Detail: View>: View {
    let enabled: Bool
    let height: CGFloat
    @ViewBuilder var compact: () -> Compact
    @ViewBuilder var detail: (Binding<Bool>) -> Detail
    @Namespace private var motion
    @State private var inside = false
    @State private var expanded = false
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: expanded ? PlaybackCard.height : height)
            .background(Palette.ground.opacity(expanded ? 1 : 0))
            .overlay(alignment: .bottom) {
                if expanded { detail($dragging).transition(reduceMotion ? .identity : PlayerSwap.transition) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(alignment: .bottom) {
                if !expanded { compact().transition(reduceMotion ? .identity : PlayerSwap.transition) }
            }
            .environment(\.playerMotion, motion)
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(expanded ? Color.white.opacity(0.14) : Palette.hairline)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onHover { inside = $0 }
            .task(id: enabled && (inside || dragging)) {
                let open = enabled && (inside || dragging)
                guard expanded != open else { return }
                do { try await Task.sleep(for: .milliseconds(open ? 160 : 100)) } catch { return }
                let spring = Animation.spring(response: open ? 0.54 : 0.60, dampingFraction: open ? 0.65 : 0.61, blendDuration: 0.14)
                withAnimation(reduceMotion ? nil : spring) { expanded = open }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let height: CGFloat = 68

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                if showingVolume, let level = adjustment ?? volume {
                    volumeTrack(level)
                    Text("\(Int((level * 100).rounded()))%")
                        .font(.system(size: 10).monospacedDigit())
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

            if let timing { timeline(timing) } else { Color.clear.frame(height: 12) }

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
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72)) {
                            showingVolume.toggle()
                        }
                    }
                    .background(.white.opacity(showingVolume ? 0.18 : 0), in: Circle())
                }
            }
            .frame(height: 22)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background(Color(white: 0.09))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.17), radius: 5, y: 2)
        .onDisappear { dragging = false }
    }

    private func volumeTrack(_ level: Double) -> some View {
        GeometryReader { geo in
            let span = max(1, geo.size.width - 10)
            let x = span * level
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.35)).frame(height: 3)
                Capsule().fill(.white).frame(width: x + 5, height: 3)
                Circle().fill(.white).frame(width: 10, height: 10).offset(x: x)
            }
            .frame(height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { point in
                    dragging = true
                    let value = min(1, max(0, (point.location.x - 5) / span))
                    adjustment = value
                    setVolume(value)
                }
                .onEnded { point in
                    setVolume(min(1, max(0, (point.location.x - 5) / span)))
                    adjustment = nil
                    dragging = false
                })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int((level * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in
            setVolume(min(1, max(0, level + (direction == .increment ? 0.05 : -0.05))))
        }
    }

    private var speaker: String {
        switch adjustment ?? volume ?? 0 {
        case ...0: return "speaker.slash.fill"
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }

    private func control(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: symbol == "xmark" ? 12 : 13, weight: .semibold))
                .frame(width: 21, height: 22).contentShape(Rectangle())
        }
        .help(label).accessibilityLabel(label)
    }

    private func timeline(_ time: MediaTimeline) -> some View {
        let value = preview ?? time.position
        return VStack(spacing: 0) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let end = min(width, width * value / time.duration)
                TimelineView(.animation(minimumInterval: 1.0/24, paused: paused || reduceMotion || dragging)) { tick in
                    let phase = tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2) * .pi
                    Canvas { context, size in
                        let y = size.height / 2
                        var rest = Path()
                        rest.move(to: CGPoint(x: end, y: y))
                        rest.addLine(to: CGPoint(x: width, y: y))
                        context.stroke(rest, with: .color(.white.opacity(0.4)), lineWidth: 2)
                        var wave = Path()
                        wave.move(to: CGPoint(x: 0, y: y))
                        for x in stride(from: 0.0, to: end, by: 1) {
                            let amplitude = min(1.8, x, end - x)
                            wave.addLine(to: CGPoint(x: x, y: y + amplitude * sin(x * 0.38 - phase)))
                        }
                        wave.addLine(to: CGPoint(x: end, y: y))
                        context.stroke(wave, with: .color(.white), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                        let r = dragging ? 4.0 : 2.5
                        context.fill(Path(ellipseIn: CGRect(x: end - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white))
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { point in
                        dragging = true
                        preview = time.target(point.location.x / width)
                    }
                    .onEnded { point in
                        seek(time.target(point.location.x / width))
                        preview = nil
                        dragging = false
                    })
            }
            .frame(height: 12)
        }
        .overlay(alignment: .top) {
            if let preview {
                Text(MediaTimeline.clock(preview) + " / " + MediaTimeline.clock(time.duration))
                    .font(.system(size: 10).monospacedDigit())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.95), in: Capsule())
                    .offset(y: -18).allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Playback position")
        .accessibilityValue(MediaTimeline.clock(value) + " of " + MediaTimeline.clock(time.duration))
        .accessibilityAdjustableAction { direction in
            seek(min(time.duration, max(0, value + (direction == .increment ? 10 : -10))))
        }
    }
}
