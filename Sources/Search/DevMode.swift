import AppKit
import SwiftUI

// Developer Mode, site by site (byearc's "developer view", Cra's Developer
// Mode): the page's whole address and a slim bar of the tools you reach for
// while building a site — Web Inspector, a reload that skips the cache, and
// a cache kept off for the site's reloads.
//
// On by itself for a site on this Mac — localhost, 127.0.0.1, [::1], and
// names ending in .localhost or .test — unless Settings › About › Developer
// says otherwise; turned on or off for any site from its site card or with
// ⇧⌥⌘I, and remembered for that site. Nothing changes for any other site:
// someone who never opens a local server never sees it.
//
// The bar floats over the page's bottom corner, as the link bubble does,
// rather than taking a line of the window: the page keeps its size, which
// is what a developer is looking at. It can be dragged to the other bottom
// corner (#2884). × turns it off for the site.

@MainActor
final class DevMode: ObservableObject {
    static let shared = DevMode()

    /// The settings key for the choices made site by site.
    nonisolated static let sitesKey = "developer.sites"
    /// The settings key for local sites turning it on by themselves.
    nonisolated static let localKey = "developer.local"

    /// The settings key for the sites that may reach servers on this Mac.
    nonisolated static let reachKey = "developer.reach"
    /// The settings key for the bar moved to the page's left corner.
    nonisolated static let barLeftKey = "developer.barLeft"

    /// Sites turned on (true) or off (false) by hand, by host.
    @Published private(set) var sites: [String: Bool]
    /// The same for private tabs, which remember nothing: for as long as
    /// Search runs.
    @Published private var shySites: [String: Bool] = [:]
    /// Sites whose reloads skip the cache, until Search quits: a switch you
    /// flip while working, not a setting to find again weeks later.
    @Published private(set) var cacheOff: Set<String> = []
    /// Sites let reach servers on this Mac (LocalServers.swift), by host.
    @Published private(set) var reach: Set<String>
    /// The same for private tabs, for as long as Search runs.
    @Published private var shyReach: Set<String> = []
    /// Whether the bar stands in the page's left corner, on every site.
    @Published private(set) var barLeft: Bool

    /// Each page's presses of the bar's reload arrow: a count, and when the
    /// last one happened, so the turn still plays if reloading rebuilds the
    /// bar, and only on the page that was clicked.
    @Published private(set) var reloadSpins: [Tab.ID: Spin] = [:]

    struct Spin {
        var count: Int
        var at: Date
    }

    init(store: UserDefaults = Store.settings) {
        self.store = store
        sites = store.dictionary(forKey: Self.sitesKey) as? [String: Bool] ?? [:]
        reach = Set(store.stringArray(forKey: Self.reachKey) ?? [])
        barLeft = store.bool(forKey: Self.barLeftKey)
    }

    private let store: UserDefaults

    /// Whether a site on this Mac turns it on by itself (Settings › About ›
    /// Developer). Set here only by unit tests.
    var localOverride: Bool?
    var local: Bool { localOverride ?? Shared.prefs.developerLocal }

    /// The host as kept: lowercased, without IPv6's brackets.
    static func host(of url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty
        else { return nil }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        return host
    }

    /// A name or address that only ever means this Mac, or one a developer
    /// gave a site of their own: localhost and its subdomains, the loopback
    /// addresses, and .test, which is never a real site (RFC 6761).
    static func isLocal(_ host: String) -> Bool {
        var host = host.lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host.hasSuffix(".") { host.removeLast() }
        if host == "localhost" || host == "::1" || host == "0.0.0.0" { return true }
        if host.hasSuffix(".localhost") || host.hasSuffix(".test") { return true }
        // 127.0.0.0/8, written out in full.
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127"
            && parts.allSatisfy { part in !part.isEmpty && part.count <= 3 && part.allSatisfy(\.isASCII) && UInt8(part) != nil }
    }

    /// Whether the page at `url` is in Developer Mode.
    func isOn(_ url: URL?, shy: Bool) -> Bool {
        guard let host = Self.host(of: url) else { return false }
        if shy, let chosen = shySites[host] { return chosen }
        if let chosen = sites[host] { return chosen }
        return local && Self.isLocal(host)
    }

    func isOn(_ tab: Tab) -> Bool { isOn(tab.pageAddress, shy: tab.shy) }

    /// Turned on or off for the site at `url`. Back to what it would be by
    /// itself, nothing is kept.
    func set(_ on: Bool, for url: URL?, shy: Bool) {
        guard let host = Self.host(of: url) else { return }
        let byItself = local && Self.isLocal(host)
        // Out of Developer Mode, a site's reach to this Mac's servers goes
        // too: turned on again, it asks for it again.
        if !on { setReachesLocal(false, for: url, shy: shy) }
        if shy {
            shySites[host] = on
            return
        }
        if on == byItself { sites[host] = nil } else { sites[host] = on }
        if sites.isEmpty { store.removeObject(forKey: Self.sitesKey) } else { store.set(sites, forKey: Self.sitesKey) }
    }

    func toggle(_ tab: Tab) { set(!isOn(tab), for: tab.pageAddress, shy: tab.shy) }

    /// Whether reloads of the site at `url` skip the cache.
    func skipsCache(_ url: URL?) -> Bool {
        guard let host = Self.host(of: url) else { return false }
        return cacheOff.contains(host)
    }

    func setSkipsCache(_ on: Bool, for url: URL?) {
        guard let host = Self.host(of: url) else { return }
        if on { cacheOff.insert(host) } else { cacheOff.remove(host) }
    }

    /// Whether the site could be let reach this Mac's servers: an https one,
    /// in Developer Mode. An http page is never blocked from them.
    func offersReach(_ url: URL?, shy: Bool) -> Bool {
        url?.scheme?.lowercased() == "https" && isOn(url, shy: shy) && LocalServers.possible
    }

    /// Whether it is: out of Developer Mode, it isn't. A private tab goes by
    /// its own choices alone.
    func reachesLocal(_ url: URL?, shy: Bool) -> Bool {
        guard let host = Self.host(of: url), offersReach(url, shy: shy) else { return false }
        return (shy ? shyReach : reach).contains(host)
    }

    func setReachesLocal(_ on: Bool, for url: URL?, shy: Bool) {
        guard let host = Self.host(of: url) else { return }
        if shy {
            if on { shyReach.insert(host) } else { shyReach.remove(host) }
            return
        }
        if on { reach.insert(host) } else { reach.remove(host) }
        if reach.isEmpty { store.removeObject(forKey: Self.reachKey) } else { store.set(reach.sorted(), forKey: Self.reachKey) }
    }

    /// For a tab's site. On, the page is loaded again: what lets it through
    /// has to be there before its scripts. Off counts at once.
    func setReachesLocal(_ on: Bool, for tab: Tab) {
        setReachesLocal(on, for: tab.pageAddress, shy: tab.shy)
        tab.rearm()
        if on { tab.reload() }
    }

    /// The bar's corner, kept. On the right, where it starts, nothing is.
    func moveBar(toLeft left: Bool) {
        barLeft = left
        if left { store.set(true, forKey: Self.barLeftKey) } else { store.removeObject(forKey: Self.barLeftKey) }
    }

    /// Whether the bar is in that corner of the page: the link bubble goes above it.
    func barStands(onRight right: Bool, of url: URL?, shy: Bool) -> Bool {
        isOn(url, shy: shy) && barLeft != right
    }

    /// The bar's reload arrow on `tab` turns once more.
    func spinReload(_ tab: Tab.ID) {
        let now = Date()
        let count = (reloadSpins[tab]?.count ?? 0) + 1
        // Turns long finished are forgotten, so closed tabs leave nothing.
        reloadSpins = reloadSpins.filter { now.timeIntervalSince($0.value.at) < 5 }
        reloadSpins[tab] = Spin(count: count, at: now)
    }
}

extension Browser {
    /// ⇧⌥⌘I, and the site card's switch: Developer Mode for the site in front.
    func toggleDeveloperMode() {
        guard let tab = active, DevMode.host(of: tab.pageAddress) != nil else { return }
        DevMode.shared.toggle(tab)
    }
}

/// Where a drag takes the bar along the page's bottom edge.
struct DevBarSlide: Equatable {
    /// Whether it set off from the left corner.
    var left: Bool
    var bar: CGFloat
    var page: CGFloat

    /// None on a page the bar already fills.
    private var room: CGFloat { max(0, page - bar) }

    /// The hand's way across, held inside the page.
    func offset(_ way: CGFloat) -> CGFloat {
        left ? min(max(way, 0), room) : max(min(way, 0), -room)
    }

    /// Whether let go there, it is nearer the left corner.
    func endsLeft(_ way: CGFloat) -> Bool {
        guard room > 0 else { return left }
        return (left ? 0 : room) + offset(way) < room / 2
    }
}

/// The tool whose tooltip the bar is showing, or about to.
private enum DevTool: Hashable {
    case move, inspector, reload, cache, copy, close
}

/// The bar's own timings: quick off the mark, gliding to a stop, and none
/// of it with Reduce Motion on.
private enum DevMotion {
    static var hover: Animation? {
        Motion.reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
    }

    static var tip: Animation? {
        Motion.reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.14)
    }

    static var press: Animation? {
        Motion.reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.12)
    }

    /// One turn of the reload arrow, quick off the mark and easing into rest.
    static var spin: Animation? {
        Motion.reduced ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.45)
    }
}

/// The bar, over one of the page's bottom corners while its site is in
/// Developer Mode: the whole address, then the tools.
struct DevBar: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    /// Room kept clear at the page's bottom corners, as the link bubble's is.
    var leadingRoom: CGFloat = 0
    var trailingRoom: CGFloat = 0
    @ObservedObject private var mode = DevMode.shared
    /// For Settings' switch for local sites.
    @ObservedObject private var prefs = Shared.prefs

    @State private var barHovered = false
    @State private var hoveredTool: DevTool?
    /// A tooltip has shown since the pointer came on the bar: the next one
    /// comes at once, without the wait.
    @State private var tipShown = false
    @State private var copied = false
    /// Web Inspector (or an installed developer tools package) is up on this
    /// page, followed while the bar is on screen.
    @State private var inspectorOpen = false
    /// A click just set the hammer's state; the poll leaves it be until this
    /// moment, so the tile turns at once like the cache's and never flickers
    /// back while WebKit is still opening or closing the inspector.
    @State private var inspectorHoldUntil = Date.distantPast
    /// How far the bar is dragged; it glides back to 0 when the drag ends.
    @GestureState(resetTransaction: Transaction(animation: Motion.settle)) private var carried: CGFloat = 0
    @State private var barWidth: CGFloat = 0
    @State private var pageWidth: CGFloat = 0

    /// The capsule's height, and the space around it.
    static let height: CGFloat = 34
    static let margin: CGFloat = 10
    /// Where the </> mark ends, from the capsule's left.
    private static let markEnd: CGFloat = 32

    private var slide: DevBarSlide { DevBarSlide(left: mode.barLeft, bar: barWidth, page: pageWidth) }

    /// Global: the bar moves under the hand, and its own space with it.
    private var carry: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($carried) { drag, way, _ in way = drag.translation.width }
            .onEnded { drag in
                let left = slide.endsLeft(drag.translation.width)
                guard left != mode.barLeft else { return }
                withAnimation(Motion.settle) { mode.moveBar(toLeft: left) }
            }
    }

    var body: some View {
        // The page that is on screen, never one only on its way: the bar
        // shows and copies the address of what the tab actually holds.
        if let url = tab.restAddress, mode.isOn(url, shy: tab.shy) {
            let noCache = mode.skipsCache(url)
            let spin = mode.reloadSpins[tab.id]
            HStack(spacing: 1) {
                badge
                address(url)
                Capsule()
                    .fill(Palette.hairline)
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 4)
                    .allowsHitTesting(false)
                tool(.inspector, symbol: "hammer", activeSymbol: "hammer.fill",
                     title: inspectorOpen ? "Close Web Inspector" : "Web Inspector",
                     detail: inspectorOpen ? "Put the inspector away"
                                           : "Inspect elements, styles and scripts",
                     keys: "view.inspector", on: inspectorOpen) {
                    inspectorOpen.toggle()
                    inspectorHoldUntil = Date().addingTimeInterval(0.8)
                    browser.toggleInspector()
                }
                tool(.reload, symbol: "arrow.clockwise", title: "Reload Ignoring Cache",
                     detail: "Load once fresh from the server", keys: "view.reloadOrigin",
                     spinCount: spin?.count ?? 0,
                     spinAt: spin?.at ?? .distantPast) {
                    mode.spinReload(tab.id)
                    tab.reload(fromOrigin: true)
                }
                tool(.cache,
                     symbol: "externaldrive.badge.xmark",
                     activeSymbol: "externaldrive.fill.badge.xmark",
                     title: noCache ? "Cache Off for This Site" : "Keep Cache Off",
                     detail: noCache ? "Reloads skip the cache — turn it back on"
                                     : "Skip the cache for this site's reloads",
                     on: noCache) {
                    mode.setSkipsCache(!noCache, for: url)
                }
                tool(.close, symbol: "xmark", title: "Turn Off Developer Mode",
                     detail: "Hide this bar for this site", keys: "view.developerMode",
                     danger: true) {
                    mode.set(false, for: url, shy: tab.shy)
                }
            }
            .padding(.horizontal, 4)
            .frame(height: Self.height)
            .background { handle }
            .overlay(Capsule().strokeBorder(barHovered ? Palette.faint.opacity(0.75) : Palette.hairline,
                                            lineWidth: 1)
                // On macOS 26 a press at mid-height, where the </> mark is,
                // counts as on this outline: it must let it through.
                .allowsHitTesting(false))
            .shadow(color: .black.opacity(0.08), radius: 12, y: 3)
            .padding(Self.margin)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { barWidth = $0 }
            .onHover { inside in
                barHovered = inside
                if !inside {
                    withAnimation(DevMotion.tip) {
                        hoveredTool = nil
                        tipShown = false
                    }
                }
            }
            .animation(DevMotion.hover, value: barHovered)
            .offset(x: slide.offset(carried))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: mode.barLeft ? .bottomLeading : .bottomTrailing)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { pageWidth = $0 }
            .padding(.leading, leadingRoom)
            .padding(.trailing, trailingRoom)
            .transition(.opacity)
            .task(id: hoveredTool) {
                guard let tool = hoveredTool, !tipShown else { return }
                try? await Task.sleep(for: .milliseconds(420))
                guard !Task.isCancelled, hoveredTool == tool else { return }
                withAnimation(DevMotion.tip) { tipShown = true }
            }
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .milliseconds(1400))
                guard !Task.isCancelled else { return }
                copied = false
            }
            .task(id: tab.id) {
                // WebKit does not announce its inspector opening or closing,
                // and it can be put away from its own corner, so look while
                // the bar is up and light the hammer as soon as it changes.
                while !Task.isCancelled {
                    let open = tab.built.map {
                        Browser.webInspectorOpen(on: $0)
                            || DevToolsPackages.shared.packageOpen(on: $0)
                    } ?? false
                    if Date() >= inspectorHoldUntil, open != inspectorOpen {
                        inspectorOpen = open
                    }
                    // Quick right after a click, while WebKit opens or
                    // closes it; at rest a look a second, not a busy loop.
                    let settling = Date() < inspectorHoldUntil.addingTimeInterval(1)
                    try? await Task.sleep(for: .milliseconds(settling ? 100 : 1000))
                }
            }
        }
    }

    private func hover(_ tool: DevTool, _ inside: Bool) {
        if inside {
            hoveredTool = tool
        } else if hoveredTool == tool {
            hoveredTool = nil
        }
    }

    /// The one thing that takes a drag: everything in the bar but its buttons lets presses through to it.
    private var handle: some View {
        Capsule()
            .fill(Palette.ground)
            .contentShape(Capsule())
            .gesture(carry)
            .onContinuousHover { phase in
                // Over the mark, which has no hover of its own.
                if case .active(let point) = phase { hover(.move, point.x < Self.markEnd) } else { hover(.move, false) }
            }
    }

    private var badge: some View {
        Image(systemName: "chevron.left.forwardslash.chevron.right")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Palette.muted)
            .padding(.leading, 9)
            .padding(.trailing, 4)
            .frame(height: 26)
            // Not a gesture of its own: on macOS 26 a press on the mark never reached it.
            .allowsHitTesting(false)
            .overlay(alignment: tipCorner) {
                if tipShown, carried == 0, hoveredTool == .move {
                    DevTipAnchor {
                        DevTip(title: "Move the Bar", detail: "Drag it to the page's other corner")
                    }
                    .transition(.devTip(left: mode.barLeft))
                }
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Move the bar")
            .accessibilityHint("Move it to the page's other bottom corner")
            .accessibilityAction { withAnimation(Motion.settle) { mode.moveBar(toLeft: !mode.barLeft) } }
    }

    /// Tooltips open towards the middle of the page, never past its edge.
    private var tipCorner: Alignment { mode.barLeft ? .topLeading : .topTrailing }

    /// The address and its copy icon are one control: one hover state, and
    /// a click anywhere on it copies the whole address.
    private func address(_ url: URL) -> some View {
        let hot = hoveredTool == .copy
        return Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.absoluteString, forType: .string)
            copied = true
        } label: {
            HStack(spacing: 4) {
                DevAddressFit(cap: 420) { DevAddressText(url: url) }
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(copied ? Palette.safe : hot ? Palette.ink : Palette.muted)
                    .frame(width: 22, height: 26)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(height: 26)
            .padding(.leading, 6)
            .padding(.trailing, 4)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(hot ? Palette.wash : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(DevPress(scale: 0.985))
        .accessibilityLabel(copied ? "Copied" : "Copy address")
        .accessibilityHint(copied ? "The full address is on the clipboard"
                                  : "Copy the full address to the clipboard")
        .onHover { inside in hover(.copy, inside) }
        .overlay(alignment: tipCorner) {
            if tipShown && hot {
                DevTipAnchor {
                    DevTip(title: copied ? "Copied" : "Copy Address",
                           detail: copied ? "The full address is on the clipboard"
                                          : "Copy the full address to the clipboard")
                }
                .transition(.devTip(left: mode.barLeft))
            }
        }
        .animation(DevMotion.hover, value: copied)
    }

    private func tool(_ kind: DevTool, symbol: String, activeSymbol: String? = nil,
                      title: String, detail: String? = nil,
                      keys: String? = nil, on: Bool = false,
                      spinCount: Int = 0, spinAt: Date = .distantPast,
                      danger: Bool = false, action: @escaping () -> Void) -> some View {
        DevToolButton(symbol: symbol, activeSymbol: activeSymbol, title: title, detail: detail,
                      keys: keys, on: on, spinCount: spinCount, spinAt: spinAt,
                      danger: danger, hovered: hoveredTool == kind,
                      tipShown: tipShown && hoveredTool == kind, tipLeft: mode.barLeft, action: action)
            .onHover { inside in hover(kind, inside) }
    }
}

/// A tool on the Developer Mode bar: its icon lights up and takes a wash
/// while the pointer is on it, gives a little under a press, and its
/// tooltip says what it does above the bar.
private struct DevToolButton: View {
    let symbol: String
    var activeSymbol: String? = nil
    let title: String
    var detail: String? = nil
    var keys: String? = nil
    var on = false
    var spinCount: Int = 0
    var spinAt: Date = .distantPast
    var danger = false
    var hovered = false
    var tipShown = false
    /// The bar is on the left: the tooltip opens rightwards.
    var tipLeft = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DevToolIcon(symbol: symbol, activeSymbol: activeSymbol, on: on,
                        foreground: foreground, fill: fill, shape: shape,
                        spinCount: spinCount, spinAt: spinAt)
        }
        .buttonStyle(DevPress())
        .accessibilityLabel(title)
        .accessibilityHint(detail ?? "")
        .overlay(alignment: tipLeft ? .topLeading : .topTrailing) {
            if tipShown {
                DevTipAnchor {
                    DevTip(title: title, detail: detail,
                           keys: keys.flatMap { ShortcutStore.shared.display($0) })
                }
                .transition(.devTip(left: tipLeft))
            }
        }
        .animation(DevMotion.hover, value: hovered)
        .animation(DevMotion.hover, value: on)
    }

    /// Rounded squares like the other tools; the close button's trailing
    /// corners round further to nest inside the bar's capsule end.
    private var shape: AnyShape {
        if danger {
            return AnyShape(UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7,
                                                   bottomTrailingRadius: 12, topTrailingRadius: 12,
                                                   style: .continuous))
        }
        return AnyShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var foreground: Color {
        if danger { return Color(nsColor: .systemRed).opacity(hovered ? 1 : 0.85) }
        if on { return Palette.ground }
        return hovered ? Palette.ink : Palette.muted
    }

    /// On is a solid ink tile; off is clear until the pointer lights it.
    private var fill: Color {
        if on { return Palette.ink.opacity(hovered ? 0.88 : 1) }
        if danger { return hovered ? Color(nsColor: .systemRed).opacity(0.14) : .clear }
        return hovered ? Palette.wash : .clear
    }
}

private extension AnyTransition {
    /// A tooltip rises a hair out of the bar as it fades in, from the corner
    /// of the thing it belongs to.
    static func devTip(left: Bool) -> AnyTransition {
        .opacity
            .combined(with: .scale(scale: 0.96, anchor: left ? .bottomLeading : .bottomTrailing))
            .combined(with: .offset(y: 4))
    }
}

/// The words of a tooltip: name and shortcut on one line, what it does
/// under it.
private struct DevTipContent: View {
    let title: String
    var detail: String? = nil
    var keys: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Palette.ground)
                    .lineLimit(1)
                if let keys {
                    Text(keys)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Palette.ground.opacity(0.86))
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1.5)
                        .background(Palette.ground.opacity(0.16),
                                    in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
            if let detail {
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.ground.opacity(0.68))
                    .lineLimit(1)
            }
        }
    }
}

/// A tool's icon tile. The symbol's replace morph is paced to land with the
/// tile's fill, so the black and the icon arrive together; the reload arrow
/// turns a whole turn on each pulse, even if the bar was rebuilt.
private struct DevToolIcon: View {
    let symbol: String
    var activeSymbol: String? = nil
    let on: Bool
    let foreground: Color
    let fill: Color
    let shape: AnyShape
    var spinCount: Int = 0
    var spinAt: Date = .distantPast
    @State private var angle: Double = 0

    var body: some View {
        Image(systemName: on ? activeSymbol ?? symbol : symbol)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(foreground)
            .frame(width: 26, height: 26)
            // The replace morph runs at twice its default pace so the glyph
            // and the tile's fill, on DevMotion.hover, land together.
            .contentTransition(.symbolEffect(.replace, options: .speed(2)))
            .rotationEffect(.degrees(angle))
            .background(fill, in: shape)
            .contentShape(shape)
            .animation(DevMotion.spin, value: angle)
            .onAppear { followSpin() }
            .onChange(of: spinCount) { _, _ in followSpin() }
    }

    private func followSpin() {
        guard spinCount > 0 else { return }
        let target = Double(spinCount) * 360
        // A pulse just now, on a bar that has only just come back: start a
        // fresh turn next runloop, so the change is seen and animated.
        if Date().timeIntervalSince(spinAt) < 0.6 {
            let base = target - 360
            if angle != base {
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) { angle = base }
            }
            DispatchQueue.main.async {
                if angle != target { angle = target }
            }
        } else if angle != target {
            angle = target
        }
    }
}

/// A tooltip above the bar: the tool's name, what it does, and its shortcut
/// as a keycap, on the ink of the interface turned inside out.
private struct DevTip: View {
    let title: String
    var detail: String? = nil
    var keys: String? = nil

    var body: some View {
        DevTipContent(title: title, detail: detail, keys: keys)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Palette.ground.opacity(0.10), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 10, y: 3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct DevTipHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Holds a tooltip above its anchor, its bottom 8 points clear of the view
/// it belongs to. The height is measured so it stays clear whatever it says;
/// the starting value is a two-line tip, so the first frame is already right.
private struct DevTipAnchor<Content: View>: View {
    let content: Content
    @State private var height: CGFloat = 42

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .fixedSize()
            .background(GeometryReader { proxy in
                Color.clear.preference(key: DevTipHeightKey.self, value: proxy.size.height)
            })
            .onPreferenceChange(DevTipHeightKey.self) { measured in
                if abs(measured - height) > 0.5 { height = measured }
            }
            .offset(y: -(height + 8))
    }
}

/// A tool gives a little while pressed, like the app's other controls.
private struct DevPress: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(DevMotion.press, value: configuration.isPressed)
    }
}

/// Lays the address out at its natural width but never wider than `cap`, so
/// a short URL leaves the copy button beside it and a long one truncates.
private struct DevAddressFit: Layout {
    var cap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let ideal = text.sizeThatFits(.unspecified)
        let width = min(ideal.width, min(cap, proposal.width ?? cap))
        let measured = text.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: width, height: measured.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin,
                              proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// The bar's address text.
struct DevAddressText: View {
    let url: URL

    // The address with its host in ink and the rest quieter, so the site
    // reads at a glance without losing the path. Space runs out from the
    // path first; a host too long for the bar loses its start, never its
    // end, so paypal.com.evil.example can never read as paypal.com.
    var body: some View {
        let parts = DevAddress(url)
        func piece(_ text: String, ink: Bool) -> Text {
            Text(text)
                .font(.system(size: 11.5, weight: ink ? .medium : .regular, design: .monospaced))
                .foregroundColor(ink ? Palette.ink : Palette.muted)
        }
        return HStack(spacing: 0) {
            if !parts.lead.isEmpty {
                piece(parts.lead, ink: false)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
            }
            piece(parts.host, ink: true)
                .lineLimit(1)
                .truncationMode(.head)
                .layoutPriority(2)
            if !parts.rest.isEmpty {
                piece(parts.rest, ink: false)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue(parts.joined)
    }
}

/// An address cut for the Developer Mode bar: the scheme, the host itself
/// (with its port), and everything after it. The host is the one the
/// address really goes to. A user name or password before an @ is left out
/// of what is shown, as Safari and Chrome do, so paypal.com@evil.example
/// shows only evil.example; the copy button still copies the whole address.
struct DevAddress: Equatable {
    var lead: String
    var host: String
    var rest: String

    init(lead: String, host: String, rest: String) {
        self.lead = lead
        self.host = host
        self.rest = rest
    }

    init(_ url: URL) {
        let raw = url.absoluteString
        guard let parts = URLComponents(string: raw), parts.string == raw,
              let host = parts.rangeOfHost, !host.isEmpty, let whole = parts.string
        else {
            // Never the whole address as the "host": cut at its start, its
            // path could end in another site's name. Only the host, if any.
            if let name = url.host(percentEncoded: true), !name.isEmpty, let scheme = url.scheme {
                let bracketed = name.contains(":") && !name.hasPrefix("[") ? "[\(name)]" : name
                self.init(lead: scheme + "://", host: bracketed + (url.port.map { ":\($0)" } ?? ""), rest: "")
            } else {
                self.init(lead: "", host: raw, rest: "")
            }
            return
        }
        let end = parts.rangeOfPort?.upperBound ?? host.upperBound
        // The brackets of an IPv6 host sit just outside its range.
        var start = host.lowerBound, stop = end
        if start > whole.startIndex, whole[whole.index(before: start)] == "[" {
            start = whole.index(before: start)
        }
        if parts.rangeOfPort == nil, stop < whole.endIndex, whole[stop] == "]" {
            stop = whole.index(after: stop)
        }
        // The lead ends where the user name starts, so "user:pw@" is dropped.
        let leadEnd = parts.rangeOfUser?.lowerBound ?? parts.rangeOfPassword?.lowerBound ?? start
        self.init(lead: String(whole[..<min(leadEnd, start)]), host: String(whole[start..<stop]),
                  rest: String(whole[stop...]))
    }

    /// The address as the bar shows it: the copied one without its user name.
    var joined: String { lead + host + rest }
}
