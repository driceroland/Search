import SwiftUI

// The column as icons only (idea 413, Settings › Appearance › Tabs, Icons
// only; off unless chosen). Each tab is its site's mark in a small tile, the
// pins as they always are, a fixed narrow width — and nothing that grows or
// slides out under the pointer, which is the one thing asked for against
// Chrome's (@eiyuuos on X, 25 Oct 2026): the title is a tooltip.
//
// What a row says beside its title, a tile says in a corner:
// - loading: the ring, in the mark's place, as on a pin;
// - sound playing or muted: a small speaker in the bottom corner, pressed to
//   mute or unmute, as the row's is;
// - recording (an extension, RecordingIndicator): a red dot in the top
//   corner;
// - the page's host, on every tile, and private: in the tooltip;
// - the close cross, on the tab you're on only, in its top-leading corner
//   and only once the pointer has stayed a moment (crossDwell): passing
//   over a 32 pt tile, or clicking it for the address, must not close it.
// A pair (Split View) is one tile with both marks, one over the other; a
// group is a short heading with the group's first letter, its tiles held by
// a thin bracket.

extension Metrics {
    /// The column of icons: a tile's 32 and 10 either side.
    static let iconColumn: CGFloat = 52
    /// One tab's tile in it, and one pinned square's.
    static let iconTile: CGFloat = 32
    /// The band the three traffic lights take, stacked, at its top
    /// (Lights.stackTop and their own spacing, and the same air under them).
    static let iconLights: CGFloat = 80
}

/// What the tiles say, for the bench (`icons`): where each one is, its
/// tooltip, and whether it is a tile at all. Test runs only.
@MainActor
enum IconTiles {
    /// Each tab's tile as the one that speaks for it last measured it.
    static var frames: [Tab.ID: CGRect] {
        owner.compactMapValues { measured[$0]?.frame }
    }
    static var tips: [Tab.ID: String] {
        owner.compactMapValues { measured[$0]?.tip }
    }
    static var pairs: [Tab.ID: Tab.ID] = [:]
    /// Which of a tab's tiles speaks for it: the one that came last. When a
    /// tab joins a pair or leaves one, the old tile goes as the new comes,
    /// in either order, and keeps reporting while it animates away.
    private static var owner: [Tab.ID: UUID] = [:]
    /// What every tile up last said of itself, the old ones included.
    private static var measured: [UUID: (frame: CGRect, tip: String)] = [:]

    static func frame(of tile: UUID) -> CGRect? {
        measured[tile]?.frame
    }

    static func appeared(_ id: Tab.ID, tile: UUID) {
        guard Store.testing else {
            return
        }
        owner[id] = tile
    }

    static func seen(_ id: Tab.ID, tile: UUID, frame: CGRect, tip: String) {
        guard Store.testing else {
            return
        }
        // Measured before it said it appeared: it is the one.
        if owner[id] == nil {
            owner[id] = tile
        }
        measured[tile] = (frame, tip)
    }

    static func gone(_ id: Tab.ID, tile: UUID) {
        guard Store.testing else {
            return
        }
        measured[tile] = nil
        guard owner[id] == tile else {
            return
        }
        owner[id] = nil
        pairs[id] = nil
    }

    /// The tooltip: the title, then where the page is — on every tile, as
    /// a tile has no room to say it (X, 26 Nov) — and what a row would have
    /// said beside it.
    static func tip(_ tab: Tab, address: AtRest?) -> String {
        var lines = [tab.label.isEmpty ? "New Tab" : tab.label]
        if let address {
            lines.append(address.text)
        }
        var marks: [String] = []
        if tab.shy {
            marks.append("Private")
        }
        if tab.recording {
            marks.append("Recording")
        }
        marks += CaptureSign.words(tab)
        if !tab.nav.loading && tab.muted {
            marks.append("Muted")
        } else if !tab.nav.loading && tab.noisy {
            marks.append("Playing sound")
        }
        if !marks.isEmpty {
            lines.append(marks.joined(separator: " · "))
        }
        return lines.joined(separator: "\n")
    }
}

/// Where the titles sit while the icons are opened over the page, for the
/// bench (`icons` with "opened"): each tab's title, beside its tile. Test
/// runs only.
@MainActor
enum IconTitles {
    static var frames: [Tab.ID: CGRect] = [:]
    /// A pinned square's name, beside its square.
    static var pins: [Tab.ID: CGRect] = [:]

    static func clear() {
        frames.removeAll()
        pins.removeAll()
    }
}

/// The cross at a pill's end while the pointer is on the pill, as a row
/// with titles wears it (SideRow): in the 30 points at the end, taking
/// the press there so the pill under it is not picked as well.
struct PillCross: View {
    let shows: Bool
    let symbol: String
    let act: () -> Void

    var body: some View {
        ZStack {
            if shows {
                Image(systemName: symbol)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 15, height: 15)
                    .background(Palette.ink.opacity(0.07), in: Circle())
                    .transition(.opacity)
            }
        }
        .frame(width: 30, height: 32)
        .overlay { CloseClick(armed: shows, act: act) }
        .contentShape(Rectangle())
        .animation(Motion.quick, value: shows)
    }
}

/// One tab of the column of icons and, while the icons are opened over the
/// page (Preferences.iconsOpened), its title in the room beside the tile.
/// The tile is the same view either way and keeps its place down the column:
/// only the title comes and goes, so opening the titles moves nothing (idea
/// 1604). Opened, the tile and its title are one pill with a row's full
/// controls — the cross at its end under the pointer and the speaker
/// beside it — not a tile with a name beside it and a cross and a speaker
/// in the tile's corners: the tile wears no ground or corner controls of
/// its own then (IconTile.inPill), the pill is its ground.
struct IconTileRow<Content: View>: View {
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    /// With the titles shown, the pointer's row dims and lights its name.
    var titled = false
    var interactive = true
    var close: () -> Void = {}
    /// The tab in front, and the pill's namespace: the opened pill is the
    /// live ground, gliding from row to row as a tile's does.
    var live = false
    var pill: Namespace.ID? = nil
    /// One pill, with the full controls: off for a split pair, whose
    /// ground already joins its marks and whose halves wear their own
    /// crosses and speakers (IconTile).
    var pillRow = true
    @ViewBuilder var content: Content

    @Environment(\.greys) private var greys
    @State private var hovering = false
    /// The pointer anywhere on the pill, tile included: read only while
    /// the pill is shown, so with it off the title lights as it did.
    @State private var overPill = false

    /// The one pill: the titles shown, on a single tab, with Opened icons
    /// as one pill per tab asked for (Preferences.openedIconPills).
    private var pillOn: Bool {
        titled && pillRow && prefs.openedIconPills
    }
    /// The speaker at the pill's end, as a row's: kept while the page
    /// plays or is muted, pressed to mute or unmute.
    private var speakerShows: Bool {
        pillOn && interactive && CornerSpeaker.shows(for: tab)
    }
    /// A pinned row's cross deletes the pin, where Settings asks (SideRow).
    private var deletes: Bool {
        tab.pin != nil && prefs.pinCrossDeletes
    }
    /// The cross the pill wears under the pointer, for any tab: closing
    /// another tab with it cannot pick it first, as a row's cross cannot.
    private var pillClosable: Bool {
        pillOn && interactive
            && RowCross.shows(pinned: tab.pin != nil, asleep: tab.asleep, deletes: prefs.pinCrossDeletes)
    }
    private var selected: Bool {
        browser.selectedTabIDs.contains(tab.id)
    }

    var body: some View {
        HStack(spacing: pillOn ? 0 : 8) {
            content
            if titled {
                IconColumnTitle(tab: tab, size: prefs.sideTitle)
                    .foregroundStyle(
                        prefs.highContrastText || hovering || (pillOn && overPill) ? Palette.ink : Palette
                            .ink.opacity(0.8)
                    )
                    // Where it is drawn, for the bench (`icons` with
                    // "opened"). Test runs only.
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) {
                        if Store.testing {
                            IconTitles.frames[tab.id] = $0
                        }
                    }
                    .onDisappear {
                        if Store.testing {
                            IconTitles.frames[tab.id] = nil
                        }
                    }
                    .padding(.trailing, speakerShows ? 8 : 10)
                    // In the one pill the air after the tile is the title's
                    // own, so the pill is pressed across it all.
                    .padding(.leading, pillOn ? 8 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onHover { hovering = $0 }
                    .onTapGesture {
                        guard interactive else {
                            return
                        }
                        browser.clearTabSelection()
                        browser.select(tab, taking: true)
                    }
                    .contextMenu {
                        if interactive {
                            TabMenu(browser: browser, tab: tab, close: close)
                        }
                    }
                    .transition(.opacity)
                if speakerShows {
                    // At the pill's end, with the cross's place kept clear
                    // of it while the pointer is here (SideRow).
                    Speaker(tab: tab)
                        .padding(.trailing, pillClosable ? 30 : 7)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The pill is pressed across tile and title together.
        .contentShape(Rectangle())
        .onHover { overPill = $0 }
        .background {
            if pillOn {
                pillGround.animation(Motion.quick, value: live)
            }
        }
        .overlay {
            if pillOn, selected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .trailing) {
            if pillOn, interactive {
                PillCross(
                    shows: (hovering || overPill) && pillClosable,
                    symbol: RowCross.symbol(pinned: tab.pin != nil, deletes: deletes)
                ) {
                    if deletes {
                        browser.deletePin(tab)
                    } else {
                        close()
                    }
                }
                .padding(.trailing, 7)
            }
        }
        .overlay {
            if pillOn, interactive {
                MiddleClick(act: close)
            }
        }
        .contextMenu {
            if pillOn, interactive {
                TabMenu(browser: browser, tab: tab, close: close)
            }
        }
    }

    /// The pill's ground: the tile's own, stretched over the title — the
    /// live grey gliding pill to pill, the wash for a picked tab, the
    /// hover grey under the pointer.
    @ViewBuilder
    private var pillGround: some View {
        if live {
            let ground = RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(greys.pinLive)
            if let pill {
                ground.modifier(LiveMatch(id: LivePill.id(browser), in: pill))
            } else {
                ground
            }
        } else if selected {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(greys.wash)
        } else if hovering || overPill {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(greys.hover)
        }
    }
}

/// A pinned square's name, drawn in the room beside it while the icons are
/// opened over the page (Preferences.iconsOpened): one pill from the
/// square to the name's end, with a row's full controls at its end — the
/// cross under the pointer puts the pin down (or deletes it, where
/// Settings asks) and the speaker mutes it — as the square's own ground
/// and corner speaker step aside then (PinSquare.titled). The square
/// keeps its cell, so every row under the pins stays where it was; the
/// pill is pressed, or right-clicked, as the square is.
struct PinSquareTitle: View {
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    var close: () -> Void = {}
    /// The pin in front, and the pill's namespace, for the live ground.
    var live = false
    var pill: Namespace.ID? = nil
    /// The square's cell, where the pill starts: the name sits after it,
    /// where it always sat.
    var cellWidth: CGFloat = Metrics.iconTile
    var cellHeight: CGFloat = Metrics.iconTile
    /// One pill from the square's cell, with the full controls: off, the
    /// name beside the square only (Preferences.openedIconPills).
    var pills = true

    @Environment(\.greys) private var greys
    @State private var hovering = false

    private var speakerShows: Bool {
        CornerSpeaker.shows(for: tab)
    }
    private var deletes: Bool {
        tab.pin != nil && prefs.pinCrossDeletes
    }
    private var closable: Bool {
        RowCross.shows(pinned: tab.pin != nil, asleep: tab.asleep, deletes: prefs.pinCrossDeletes)
    }
    private var selected: Bool {
        browser.selectedTabIDs.contains(tab.id)
    }

    var body: some View {
        if pills {
            HStack(spacing: 0) {
                // The square's cell and the air after it, over the square drawn
                // under this pill: it takes no presses, the pill's own do.
                Color.clear
                    .frame(width: cellWidth + 8)
                    .allowsHitTesting(false)
                IconColumnTitle(tab: tab, size: prefs.sideTitle)
                    .foregroundStyle(prefs.highContrastText || hovering ? Palette.ink : Palette.ink.opacity(0.8))
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) {
                        if Store.testing {
                            IconTitles.pins[tab.id] = $0
                        }
                    }
                    .onDisappear {
                        if Store.testing {
                            IconTitles.pins[tab.id] = nil
                        }
                    }
                    .padding(.trailing, speakerShows ? 8 : 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        browser.clearTabSelection()
                        browser.select(tab, taking: true)
                    }
                    .contextMenu { TabMenu(browser: browser, tab: tab, close: close) }
                    .transition(.opacity)
                if speakerShows {
                    Speaker(tab: tab)
                        .padding(.trailing, closable ? 30 : 7)
                }
            }
            .frame(height: cellHeight)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .onHover { hovering = $0 }
            .background { pillGround.animation(Motion.quick, value: live) }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .trailing) {
                PillCross(
                    shows: hovering && closable,
                    symbol: RowCross.symbol(pinned: tab.pin != nil, deletes: deletes)
                ) {
                    if deletes {
                        browser.deletePin(tab)
                    } else {
                        close()
                    }
                }
                .padding(.trailing, 7)
            }
            .overlay { MiddleClick(act: close) }
            .contextMenu { TabMenu(browser: browser, tab: tab, close: close) }
        } else {
            // Off: the name beside the square, as it was, and the square
            // keeps its own ground and corner speaker.
            IconColumnTitle(tab: tab, size: prefs.sideTitle)
                .foregroundStyle(prefs.highContrastText || hovering ? Palette.ink : Palette.ink.opacity(0.8))
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) {
                    if Store.testing {
                        IconTitles.pins[tab.id] = $0
                    }
                }
                .onDisappear {
                    if Store.testing {
                        IconTitles.pins[tab.id] = nil
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: Metrics.iconTile)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .onTapGesture {
                    browser.clearTabSelection()
                    browser.select(tab, taking: true)
                }
                .contextMenu { TabMenu(browser: browser, tab: tab, close: close) }
                .transition(.opacity)
        }
    }

    /// The pill's ground, as a tile row's (IconTileRow.pillGround).
    @ViewBuilder
    private var pillGround: some View {
        if live {
            let ground = RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(greys.pinLive)
            if let pill {
                ground.modifier(LiveMatch(id: LivePill.id(browser), in: pill))
            } else {
                ground
            }
        } else if selected {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(greys.wash)
        } else if hovering {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(greys.hover)
        }
    }
}

private struct IconColumnTitle: View {
    @ObservedObject var tab: Tab
    let size: CGFloat

    var body: some View {
        Text(tab.label.isEmpty ? "New Tab" : tab.label)
            .font(.system(size: size))
            .lineLimit(1)
            .truncationMode(.tail)
            .pullRequestSign(tab.pullRequestStatus, spacing: 8)
    }
}

/// One tab as a tile of the column of icons.
struct IconTile: View {
    @Environment(\.greys) private var greys
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    @ObservedObject var nav: Navigation
    let live: Bool
    let pill: Namespace.ID
    let close: () -> Void
    var interactive = true
    /// Half of a pair: the pair's tile draws the ground and the edge.
    var half = false
    /// In the opened pill (IconTileRow): the pill is the ground and wears
    /// the full controls at its end, so the tile draws no ground, edge or
    /// corner cross or speaker of its own.
    var inPill = false

    @State private var hovering = false
    /// Over the cross itself, which reaches past the tile's corner.
    @State private var overCross = false
    /// The pointer has stayed long enough for the cross (crossDwell).
    @State private var dwelled = false
    @State private var selectedOnPress = false
    @State private var pressed = false
    /// This tile, for the bench's list of them (IconTiles).
    @State private var me = UUID()

    private var tip: String {
        IconTiles.tip(tab, address: AtRest.said(tab.restAddress, always: true))
    }
    private var speaker: Bool {
        CornerSpeaker.shows(for: tab)
    }
    /// In the opened pill, while that look is asked for: off, the tile
    /// keeps its own ground and corner controls.
    private var pilled: Bool {
        inPill && prefs.openedIconPills
    }
    private var closable: Bool {
        interactive && live && tab.pin == nil && !pilled
    }
    private var crossShows: Bool {
        closable && dwelled && (hovering || overCross)
    }
    /// Close button in the middle of the icon (#1972): the tab you're on
    /// trades its mark for a big × the moment the pointer is over it, and a
    /// click there closes it, as before idea 1312. Off unless turned on.
    private var middle: Bool {
        prefs.iconCrossInMiddle
    }
    /// Whether resting on it shows its page's card (PinPreview.swift): a
    /// pin's, or any tab's with Preview every tab on hover on (#2057).
    private var glances: Bool {
        prefs.pinPreviews && (tab.pin != nil || prefs.tabPreviews)
    }
    private var middleCrossShows: Bool {
        middle && closable && hovering
    }

    /// How long the pointer stays on the tab you're on before its cross
    /// shows: a pass over the column, or a click for the address, is quicker.
    static let crossDwell: Duration = .milliseconds(500)
    /// The cross, in the tile's terms: a small disc on its top-leading
    /// corner, a little past it, as the speaker sits on the bottom-trailing
    /// one. It takes presses there only — never the middle, where a click
    /// is for the tab (the field with its address, on the tab you're on).
    static let crossFrame = CGRect(x: -3, y: -3, width: 13, height: 13)

    var body: some View {
        let _ = Bench.count("row")
        ZStack {
            if middleCrossShows {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 15, height: 15)
                    .background(Palette.ink.opacity(0.07), in: Circle())
            } else if interactive, let number = shortcutNumbers[tab.id] {
                TabShortcutNumber(number: number)
            } else if nav.loading {
                Ring()
            } else if tab.isBlank {
                Image(systemName: "plus.magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(live ? Palette.ink : Palette.muted)
            } else {
                // The strip shows what the rows with titles would, letters
                // or icons; icons only has always shown icons.
                Mark(
                    icon: prefs.narrowStrip && prefs.glyph == .letters ? nil : tab.icon,
                    letter: tab.monogram,
                    size: 16,
                    dim: tab.looksAsleep,
                    backdrop: tab.pin != nil
                )
                .modifier(SleepMoon(visible: interactive && tab.showsSleepMoon))
                .opacity(live || hovering ? 1 : 0.85)
            }
        }
        .frame(width: Metrics.iconTile, height: Metrics.iconTile)
        // Only the tab already on screen wears a cross, so picking another
        // tile cannot close it with that same press; and only after the
        // dwell, in the corner, so neither can a click for its address.
        .overlay(alignment: .topLeading) {
            if closable && !middle {
                cross
            }
        }
        .overlay {
            if closable && middle {
                CloseClick(armed: middleCrossShows, act: close)
                    .frame(width: 22, height: 22)
            }
        }
        .overlay(alignment: .topTrailing) {
            if tab.recording {
                Circle()
                    .fill(Color(nsColor: .systemRed))
                    .frame(width: 6, height: 6)
                    .overlay(Circle().strokeBorder(Palette.ground, lineWidth: 1))
                    .padding(4)
                    .allowsHitTesting(false)
            } else if tab.capture.camera == .active || tab.capture.microphone == .active {
                // The camera or the microphone live (CaptureSign.swift).
                CaptureDot(tab: tab)
            } else if let page = browser.peekPage(for: tab) {
                PeekBadge(page: page, size: 12).padding(1)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if speaker && !pilled {
                CornerSpeaker(tab: tab)
            }
        }
        .background {
            if !half && !pilled {
                ground.animation(Motion.quick, value: live)
            }
        }
        .overlay {
            if !pilled, browser.selectedTabIDs.contains(tab.id) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .modifier(Give(pressed: pressed && prefs.tabsGive))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .modifier(TabPress(
            enabled: interactive && !browser.isPickedAmongOthers(tab),
            active: live,
            selected: $selectedOnPress,
            pressing: $pressed
        ) {
            browser.clearTabSelection()
            browser.select(tab, taking: true)
        })
        .modifier(OneClick(double: live) {
            guard interactive,
                  !selectedOnPress,
                  TabClick.flags.intersection([.command, .shift, .option]).isEmpty else {
                return
            }
            browser.clearTabSelection()
            // The tile you're on has no room for its address: a click opens
            // the field over the page, as ⌘L does in this column.
            if live {
                browser.beginTabEdit(tab)
            } else {
                browser.select(tab, taking: true)
            }
        })
        .modifier(ModifiedTabClick(browser: browser, tab: tab, enabled: interactive))
        .overlay {
            if interactive {
                MiddleClick(act: close)
            }
        }
        .onHover { over in
            hovering = over
            // A glance at its page, as a row in the column has (PinPreview.swift).
            if interactive, glances {
                PinPreview.hover(over, tab: tab, in: browser)
            }
        }
        .task(id: closable && !middle && (hovering || overCross)) {
            guard closable && !middle && (hovering || overCross) else {
                dwelled = false
                return
            }
            try? await Task.sleep(for: Self.crossDwell)
            if !Task.isCancelled {
                dwelled = true
            }
        }
        .onAppear {
            guard interactive else {
                return
            }
            Bench.rowAppeared(tab.id, hover: { hovering = $0 })
            IconTiles.appeared(tab.id, tile: me)
        }
        .onDisappear {
            guard interactive else {
                return
            }
            Bench.rowDisappeared(tab.id)
            IconTiles.gone(tab.id, tile: me)
        }
        // Another space's tab come into this tile (Browser.rowKey): the
        // tile is the same, where it is too, and now stands for that tab.
        .onChange(of: tab.id) { was, now in
            guard interactive else {
                return
            }
            let frame = IconTiles.frame(of: me)
            Bench.rowDisappeared(was)
            IconTiles.gone(was, tile: me)
            Bench.rowAppeared(now, hover: { hovering = $0 })
            IconTiles.appeared(now, tile: me)
            if let frame {
                IconTiles.seen(now, tile: me, frame: frame, tip: tip)
            }
        }
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
            if interactive {
                IconTiles.seen(tab.id, tile: me, frame: frame, tip: tip)
            }
        }
        .onChange(of: tip) { _, tip in
            if interactive, let frame = IconTiles.frame(of: me) {
                IconTiles.seen(
                    tab.id,
                    tile: me,
                    frame: frame,
                    tip: tip
                )
            }
        }
        .contextMenu {
            if interactive {
                TabMenu(browser: browser, tab: tab, close: close)
            }
        }
        // A tile has no address to open: its card hangs from it (ideas 1081, 1118).
        .modifier(SiteCardPanel.Square(id: tab.id, on: interactive))
        .background {
            if interactive && prefs.splitView && !half {
                SplitDropZone(browser: browser, tab: tab, kind: .strip)
            }
        }
        // The title, after the system's tooltip delay. Nothing else comes
        // out under the pointer: no title sliding out, no column widening.
        // The glance says its name; the tab in front has none, so it keeps its tip.
        .help(glances && !live ? "" : tip)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tip)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Close tab") {
            if interactive {
                close()
            }
        }
        .animation(nil, value: hovering)
        .animation(Motion.quick, value: crossShows)
        .animation(Motion.quick, value: nav.loading)
        .animation(Motion.quick, value: speaker)
        .animation(Motion.quick, value: tab.recording)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    private var cross: some View {
        Image(systemName: "xmark")
            .font(.system(size: 6.5, weight: .bold))
            .foregroundStyle(Palette.muted)
            .frame(width: Self.crossFrame.width, height: Self.crossFrame.height)
            .background(Palette.ground, in: Circle())
            .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 0.5))
            .opacity(crossShows ? 1 : 0)
            .overlay { CloseClick(armed: crossShows, act: close) }
            .contentShape(Circle())
            .onHover { over in overCross = over && dwelled }
            .offset(x: Self.crossFrame.minX, y: Self.crossFrame.minY)
    }

    @ViewBuilder
    private var ground: some View {
        if live {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(greys.pinLive)
                .modifier(LiveMatch(id: LivePill.id(browser), in: pill))
        } else if browser.selectedTabIDs.contains(tab.id) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(greys.wash)
        } else if hovering {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(greys.hover)
        }
    }
}

/// The speaker of a tab: small, in its mark's bottom corner, on a disc of
/// the ground so it reads over any icon. Hovering grows it a little and
/// brightens the disc and the mark; pressing dips it, so it reads as a button
/// of its own on a tab that is one too. A press mutes or unmutes. A pinned
/// square, a row and an icons-only tile all wear it (idea 1328).
struct CornerSpeaker: View {
    @ObservedObject var tab: Tab
    /// 13 on a pinned square's 16-point mark; 11 on a row's 15-point one,
    /// where the disc is a corner tag rather than a second mark.
    var size: CGFloat = 13
    @State private var hovering = false

    /// The tabs whose speaker is under the pointer: a left press on one
    /// leaves its tab's glance up (PinPreview.dismisses) and doesn't count
    /// as a press on the tab (TabPress, OneClick).
    @MainActor static var hovered: Set<Tab.ID> = []

    /// Where each speaker was drawn, for the tests' clicks (see Store.testing).
    /// Kept as the view goes: a tab drawn again in a space's map would clear
    /// the place the row wrote.
    @MainActor static var frames: [Tab.ID: CGRect] = [:]

    /// Whether a tile or a square of `tab` wears it: its page plays sound,
    /// or was muted, and isn't on its way (the ring has the place then).
    static func shows(for tab: Tab) -> Bool {
        !tab.nav.loading && (tab.noisy || tab.muted)
    }

    var body: some View {
        Button(action: tab.toggleMute) {
            Image(systemName: tab.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: size / 2))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(CornerSpeakerStyle(hovering: hovering))
        .help(tab.muted ? "Unmute Tab" : "Mute Tab")
        .offset(x: size * 3 / 13, y: size * 3 / 13)
        .onHover { over in
            hovering = over
            if over {
                Self.hovered.insert(tab.id)
            } else {
                Self.hovered.remove(tab.id)
            }
        }
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
            if Store.testing {
                Self.frames[tab.id] = frame
            }
        }
        .onDisappear {
            Self.hovered.remove(tab.id)
        }
    }
}

/// The corner speaker's own states: its mark and the faint disc behind it
/// deepen under the pointer, and the whole disc gives a little under the
/// button as a tab does (Give), coming back on the settle spring.
private struct CornerSpeakerStyle: ButtonStyle {
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(
                configuration.isPressed ? Palette.ink
                    : hovering ? Palette.ink.opacity(0.75) : Palette.muted
            )
            .background(Palette.ground, in: Circle())
            .overlay {
                Circle().fill(Palette.ink.opacity(configuration.isPressed ? 0.16 : hovering ? 0.08 : 0))
            }
            .overlay {
                Circle().strokeBorder(
                    configuration.isPressed || hovering
                        ? Palette.ink.opacity(0.18) : Palette.hairline,
                    lineWidth: 0.5
                )
            }
            .scaleEffect(configuration.isPressed ? 0.9 : hovering ? 1.12 : 1)
            .animation(configuration.isPressed ? Motion.quick : Motion.settle, value: configuration.isPressed)
            .animation(Motion.quick, value: hovering)
    }
}

/// A split as one tile: its marks, one over the other — two to four —
/// inside one edge. Each half is pressed on its own, as a half of a split's
/// row is.
struct IconPair: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// Its pages, in order. Each half watches its own.
    let pages: [Tab]
    let live: Bool
    var focusedID: Tab.ID? = nil
    let interactive: Bool
    let pill: Namespace.ID

    @Environment(\.greys) private var greys
    /// Carried and about to come apart: the half that stays dims.
    @ObservedObject private var separation = PairSeparation.shared

    private var focused: Tab.ID? {
        live ? (focusedID ?? browser.activeID) : nil
    }
    private var first: Tab.ID? {
        pages.first?.id
    }
    private var last: Tab.ID? {
        pages.last?.id
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(pages) { tab in half(tab) }
        }
        .animation(Motion.quick, value: separation.leaving)
        .background {
            // The split's own ground, lighter than the live grey that sits on
            // the half the keys go to.
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(live ? greys.wash : greys.tile)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onAppear {
            if interactive && Store.testing, let first, let last {
                IconTiles.pairs[first] = last
            }
        }
        .onDisappear {
            if interactive && Store.testing,
               let first,
               let last,
               IconTiles.pairs[first] == last {
                IconTiles.pairs[first] = nil
            }
        }
        // Another space's pair come into this place (Browser.rowKey).
        .onChange(of: [first, last]) { was, now in
            guard interactive && Store.testing else {
                return
            }
            if let a = was[0], let b = was[1], IconTiles.pairs[a] == b {
                IconTiles.pairs[a] = nil
            }
            if let a = now[0], let b = now[1] {
                IconTiles.pairs[a] = b
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Split tabs")
    }

    private func half(_ tab: Tab) -> some View {
        IconTile(
            browser: browser,
            prefs: prefs,
            tab: tab,
            nav: tab.nav,
            live: focused == tab.id,
            pill: pill,
            close: { browser.close(tab) },
            interactive: interactive,
            half: true
        )
        .opacity(
            separation.leaving.map { leaving in
                leaving != tab.id && pages.contains { $0.id == leaving }
            } == true ? 0.35 : 1
        )
        .background {
            if focused == tab.id {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(greys.pinLive)
                    .padding(2)
                    .modifier(LiveMatch(id: LivePill.id(browser), in: pill))
            }
        }
    }
}

/// A group in the column of icons: its first letter, small, where the row
/// had its name — pressed to fold or unfold it, the name in its tooltip,
/// its menu and drop as the heading's (GroupHeading).
struct IconGroupBracket: View {
    let folded: Bool

    var body: some View {
        // The bracket down the tiles' leading edge, from the heading to the
        // last of them: thin, the hairline's grey a little darker.
        Capsule()
            .fill(Palette.ink.opacity(0.18))
            .frame(width: 2)
            .opacity(folded ? 0 : 1)
            .allowsHitTesting(false)
    }
}
