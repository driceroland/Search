import AppKit
import Carbon
import SwiftUI

// The Spotify app on this Mac, at the foot of the sidebar beside the tabs
// that play out of sight (Player.swift): its song, its previous, pause/play
// and next, and a click to bring Spotify forward.
//
// Nothing is connected to a Spotify account and nothing is sent over the
// network. Spotify has an AppleScript dictionary of its own (Spotify.sdef,
// in the app) that says what is playing and takes play, pause, next track
// and previous track. Sending it an Apple event is what macOS asks
// permission for once: Search says why in its Info.plist
// (NSAppleEventsUsageDescription), and the answer lives in System Settings ›
// Privacy & Security › Automation. Until that is allowed, and while the
// setting is off, no event is sent.
//
// Spotify doesn't announce changes, so while the setting is on and the app
// is open the player asks once every interval, off the main thread. Asking
// for an app that isn't open would launch it, so a running process is found
// first and the script only ever runs when there is one. A song change or a
// pause from the row shows up within that interval; a failed or slow ask is
// left as it was rather than flickering the row.

struct SpotifyTrack: Equatable {
    let title: String
    let artist: String

    /// What the row says, as a browser's now playing usually does.
    var label: String {
        artist.isEmpty ? title : "\(title) · \(artist)"
    }
}

enum SpotifyCommand: Equatable {
    case previous
    case pause
    case play
    case next
}

/// What one look at Spotify found.
enum SpotifyReply: Equatable {
    case notRunning
    case stopped
    case playing(SpotifyTrack)
    case paused
    case denied
    case failed
}

/// What macOS said about letting Search send Spotify Apple events.
enum SpotifyPermissionReply: Equatable {
    case allowed
    case denied
    case notRunning
    case undetermined
    case failed
}

/// Everything the player asks of the Mac. The live one talks to Spotify's
/// own scripting dictionary; tests hand in their own answers so they never
/// open Spotify, prompt for Automation or wait on a timer.
@MainActor
struct SpotifySource {
    /// The running Spotify app's process, nil when it isn't open. Checked
    /// before any Apple event, since asking a script by bundle id would
    /// launch the app.
    var running: () -> pid_t?
    /// Whether Search may control Spotify; ask brings up macOS's question
    /// when it hasn't been answered yet.
    var permission: (pid_t, Bool) async -> SpotifyPermissionReply
    var query: () async -> SpotifyReply
    /// Sent without waiting: the next look picks up whether it worked.
    var send: (SpotifyCommand) -> Void
    var activate: () -> Void
    /// False for the shared player in a test run: it never starts a timer.
    var polls = true

    static let live = SpotifySource(
        running: { SpotifyBridge.running?.processIdentifier },
        permission: { pid, ask in await SpotifyBridge.shared.permission(pid: pid, ask: ask) },
        query: { await SpotifyBridge.shared.query() },
        send: { command in
            guard SpotifyBridge.running != nil else { return }
            SpotifyBridge.shared.send(command)
        },
        activate: { SpotifyBridge.running?.activate(options: []) }
    )

    static let quiet = SpotifySource(
        running: { nil },
        permission: { _, _ in .notRunning },
        query: { .notRunning },
        send: { _ in },
        activate: {},
        polls: false
    )
}

/// The Apple events themselves, on one background queue so a slow or
/// unanswered Spotify never holds the window and only one ask is in flight.
final class SpotifyBridge: @unchecked Sendable {
    static let bundleID = "com.spotify.client"
    static let shared = SpotifyBridge()

    private let queue = DispatchQueue(label: "com.officecommun.search.spotify", qos: .utility)

    @MainActor
    static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first { !$0.isTerminated }
    }

    func permission(pid: pid_t, ask: Bool) async -> SpotifyPermissionReply {
        await withCheckedContinuation { continuation in
            queue.async {
                // The address has to name a running app, which SpotifyBridge.running
                // checked on the main thread before this was asked.
                let target = NSAppleEventDescriptor(processIdentifier: pid)
                guard let address = target.aeDesc else {
                    continuation.resume(returning: .failed)
                    return
                }
                let status = AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, ask)
                let reply: SpotifyPermissionReply
                switch status {
                case noErr: reply = .allowed
                case OSStatus(errAEEventNotPermitted): reply = .denied
                case OSStatus(errAEEventWouldRequireUserConsent): reply = .undetermined
                case OSStatus(procNotFound): reply = .notRunning
                default: reply = .failed
                }
                continuation.resume(returning: reply)
            }
        }
    }

    func query() async -> SpotifyReply {
        await withCheckedContinuation { continuation in
            queue.async {
                let (text, error) = Self.run(Self.queryScript)
                if let error {
                    continuation.resume(returning: Self.reply(for: error))
                    return
                }
                // character id 31 separates the fields, leaving commas and
                // anything else in a song's name as it is.
                let parts = (text ?? "").components(separatedBy: "\u{1f}")
                switch parts.first {
                case "playing":
                    guard parts.count >= 3, !parts[1].isEmpty else {
                        continuation.resume(returning: .failed)
                        return
                    }
                    continuation.resume(returning: .playing(SpotifyTrack(title: parts[1], artist: parts[2])))
                case "paused":
                    continuation.resume(returning: .paused)
                case "stopped":
                    continuation.resume(returning: .stopped)
                default:
                    continuation.resume(returning: .failed)
                }
            }
        }
    }

    func send(_ command: SpotifyCommand) {
        queue.async {
            _ = Self.run(Self.script(command))
        }
    }

    private static func reply(for error: Int) -> SpotifyReply {
        switch error {
        case errAEEventNotPermitted: return .denied
        case procNotFound: return .notRunning
        default: return .failed
        }
    }

    /// Returns the script's text, or its AppleScript error number.
    private static func run(_ source: String) -> (String?, Int?) {
        guard let script = NSAppleScript(source: source) else { return (nil, nil) }
        var info: NSDictionary?
        let result = script.executeAndReturnError(&info)
        if let info {
            return (nil, (info[NSAppleScript.errorNumber] as? NSNumber)?.intValue)
        }
        return (result.stringValue, nil)
    }

    static let queryScript = """
    with timeout of 5 seconds
      tell application id "com.spotify.client"
        set s to player state
        if s is playing then
          set t to current track
          return "playing" & (character id 31) & (name of t) & (character id 31) & (artist of t)
        else if s is paused then
          return "paused"
        else
          return "stopped"
        end if
      end tell
    end timeout
    """

    static func script(_ command: SpotifyCommand) -> String {
        let verb: String
        switch command {
        case .previous: verb = "previous track"
        case .pause: verb = "pause"
        case .play: verb = "play"
        case .next: verb = "next track"
        }
        return """
        with timeout of 2 seconds
          tell application id "com.spotify.client" to \(verb)
        end timeout
        """
    }
}

/// The Spotify app's playing song and what the sidebar's row is for. Shared
/// by every window, as the app itself is; a window draws the row only while
/// the sidebar has room for titles and the setting is on (see Player.swift).
@MainActor
final class SpotifyPlayer: ObservableObject {
    static let shared = SpotifyPlayer(source: Store.testing ? .quiet : .live)
    nonisolated static let settingKey = "sidebar.spotify"
    /// How often the open app is asked what it plays.
    static let interval: Duration = .milliseconds(1500)

    enum State: Equatable {
        case notRunning
        case stopped
        case playing
        case paused
    }

    enum Permission: Equatable {
        case unknown
        case allowed
        case denied
    }

    @Published private(set) var state: State = .notRunning
    @Published private(set) var track: SpotifyTrack?
    @Published private(set) var permission: Permission = .unknown
    /// Paused from the row, so it stays with its play and cross, as a tab's
    /// row does, until it plays again or is put away.
    @Published private(set) var pausedByUs = false
    /// Put away while paused: hidden until Spotify plays again.
    private var away = false

    private let source: SpotifySource
    private var task: Task<Void, Never>?
    private var nudge: Task<Void, Never>?
    private var enabled = false

    init(source: SpotifySource) {
        self.source = source
    }

    /// The row's title: song and artist, as last heard.
    var label: String { track?.label ?? "Spotify" }

    /// Whether the row itself has something to show: playing, or paused
    /// from the row and not put away.
    var showsRow: Bool {
        guard track != nil else { return false }
        switch state {
        case .playing: return true
        case .paused: return pausedByUs && !away
        case .notRunning, .stopped: return false
        }
    }

    /// Whether it was paused from this row, so the button is a play.
    var pausedFromHere: Bool { state == .paused && pausedByUs && !away }

    /// Whether this window's sidebar shows the row: the setting on, and the
    /// same room the tabs' rows have (titles down a side, not icons only).
    static func hasRoom(in prefs: Preferences) -> Bool {
        prefs.showsSpotifyPlayer && prefs.showsPlayer && prefs.sidebar && !prefs.iconColumn && !prefs.iconsOpened
    }

    func shows(in prefs: Preferences) -> Bool { Self.hasRoom(in: prefs) && showsRow }

    /// The setting turned on or off. Off, the timer stops and the row goes;
    /// on, it starts at once, asking macOS for permission if not asked yet.
    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        if on {
            if source.polls { start() }
        } else {
            task?.cancel()
            task = nil
            nudge?.cancel()
            nudge = nil
            reset()
        }
    }

    private func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                if Task.isCancelled { break }
                do { try await Task.sleep(for: Self.interval) } catch { break }
            }
        }
    }

    /// One look at Spotify: whether the app is open, whether macOS lets
    /// Search control it, and what it plays. Called by the timer, and by
    /// the tests directly.
    func refresh() async {
        guard let pid = source.running() else {
            if Task.isCancelled { return }
            apply(.notRunning)
            return
        }
        if permission == .denied {
            // Checked without asking again, in case it was allowed in
            // System Settings › Privacy & Security › Automation since.
            let status = await source.permission(pid, false)
            if Task.isCancelled { return }
            switch status {
            case .allowed: setPermission(.allowed)
            case .notRunning: apply(.notRunning); return
            case .undetermined: setPermission(.unknown); return
            case .denied, .failed: return
            }
        }
        if permission == .unknown {
            let status = await source.permission(pid, true)
            if Task.isCancelled { return }
            switch status {
            case .allowed: setPermission(.allowed)
            case .denied: setPermission(.denied); apply(.denied); return
            case .notRunning: apply(.notRunning); return
            case .undetermined, .failed: return
            }
        }
        guard permission == .allowed else { return }
        let reply = await source.query()
        if Task.isCancelled { return }
        apply(reply)
    }

    private func apply(_ reply: SpotifyReply) {
        switch reply {
        case .notRunning, .stopped:
            reset()
        case .denied:
            setPermission(.denied)
            reset()
        case .failed:
            // A slow or busy Spotify keeps what the row last showed.
            break
        case .paused:
            if state != .paused { state = .paused }
        case .playing(let now):
            away = false
            if pausedByUs { pausedByUs = false }
            if track != now { track = now }
            if state != .playing { state = .playing }
        }
    }

    private func reset() {
        if state != .notRunning { state = .notRunning }
        if track != nil { track = nil }
        if pausedByUs { pausedByUs = false }
        away = false
    }

    private func setPermission(_ value: Permission) {
        if permission != value { permission = value }
    }

    /// Sends a command and, when polling, looks again sooner than the next
    /// interval: a skip changes the song's name, and play or pause should
    /// be confirmed as it took at Spotify rather than waiting out the beat.
    private func send(_ command: SpotifyCommand) {
        source.send(command)
        guard source.polls else { return }
        nudge?.cancel()
        nudge = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    /// The row's pause: Spotify paused, the row kept with its play.
    func pauseFromRow() {
        guard state == .playing, track != nil else { return }
        send(.pause)
        pausedByUs = true
        state = .paused
    }

    /// The row's play: Spotify asked to play again, the row playing until
    /// the next look says otherwise.
    func playFromRow() {
        guard pausedFromHere else { return }
        send(.play)
        pausedByUs = false
        away = false
        if track != nil { state = .playing }
    }

    /// The row's previous track. Works while paused from the row too, as
    /// Spotify's own player buttons do; the next look tells what it plays.
    func previousFromRow() {
        guard state == .playing || pausedFromHere else { return }
        send(.previous)
    }

    /// The row's next track, as above.
    func nextFromRow() {
        guard state == .playing || pausedFromHere else { return }
        send(.next)
    }

    /// Put away while paused: gone until Spotify plays again.
    func putAway() {
        guard pausedFromHere else { return }
        pausedByUs = false
        away = true
    }

    /// A click on the row brings the Spotify app to the front.
    func activate() {
        source.activate()
    }
}

/// The Spotify app's row at the foot of the sidebar. A card's hairline like
/// PlayerRow's, so it reads as a player and not as a tab; its previous,
/// pause/play and next act on the Spotify app, and the rest of the row
/// brings it forward.
struct SpotifyRow: View {
    @Environment(\.greys) private var greys
    @ObservedObject var prefs: Preferences
    @ObservedObject var player: SpotifyPlayer

    @State private var hovering = false

    private static let icon: NSImage? = {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: SpotifyBridge.bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }()

    var body: some View {
        HStack(spacing: 8) {
            Mark(icon: Self.icon, letter: "S", size: prefs.roomyTabs ? 17 : 15)
            MarqueeText(text: player.label, size: prefs.sideTitle,
                        colour: hovering ? Palette.ink.opacity(0.7) : Palette.muted,
                        hovering: hovering)
            HStack(spacing: 1) {
                PlayerButton(symbol: "backward.fill", help: "Previous") { player.previousFromRow() }
                PlayerButton(symbol: player.pausedFromHere ? "play.fill" : "pause.fill",
                             help: player.pausedFromHere ? "Play" : "Pause") {
                    if player.pausedFromHere { player.playFromRow() } else { player.pauseFromRow() }
                }
                PlayerButton(symbol: "forward.fill", help: "Next") { player.nextFromRow() }
                if player.pausedFromHere && hovering {
                    PlayerButton(symbol: "xmark", help: "Put Away") { player.putAway() }
                        .transition(.opacity)
                }
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 7)
        .frame(height: prefs.sideRow)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(hovering ? greys.hover : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onTapGesture { player.activate() }
        .onHover { hovering = $0 }
        .help("Go to Spotify")
        .animation(Motion.quick, value: hovering)
        .animation(Motion.quick, value: player.pausedFromHere)
    }
}

/// One line of text that slides sideways under the pointer while it is
/// longer than the room it has, so a whole song and artist can be read in
/// the column. Still by Reduce animations: the cut-off line stays then.
struct MarqueeText: View {
    let text: String
    let size: CGFloat
    let colour: Color
    let hovering: Bool

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private var overflow: CGFloat { max(0, textWidth - boxWidth) }
    private var slides: Bool { hovering && overflow > 0.5 && !Motion.reduced }

    var body: some View {
        // A clear, flexible placeholder gives the row its room; the text
        // sits over it, so a long song never pushes the icon or buttons out
        // of the column.
        Color.clear
            .frame(height: size * 1.45)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { boxWidth = $0 }
            .background(alignment: .leading) {
                Text(text)
                    .font(.system(size: size))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .hidden()
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { textWidth = $0 }
            }
            .overlay(alignment: .leading) {
                if hovering && overflow > 0.5 {
                    Text(text)
                        .font(.system(size: size))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(colour)
                        .offset(x: offset)
                } else {
                    Text(text)
                        .font(.system(size: size))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(colour)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .clipped()
            .onChange(of: overflow) { _, _ in restart() }
            .onChange(of: hovering) { _, _ in restart() }
            .onChange(of: text) { _, _ in restart() }
            .accessibilityLabel(text)
    }

    private func restart() {
        guard slides else {
            if offset != 0 {
                withAnimation(.easeOut(duration: Motion.seconds(0.15))) { offset = 0 }
            }
            return
        }
        // Start from the beginning again without animating back there, then
        // ease across and back for as long as the pointer rests on the row.
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { offset = 0 }
        let duration = max(1.2, Double(overflow) / 26)
        withAnimation(.easeInOut(duration: duration).repeatForever(autoreverses: true)) {
            offset = -overflow
        }
    }
}
