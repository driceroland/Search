import Security
import SwiftUI
import WebKit

// Everything there is to set, in one observable place.
//
// Each of these is a line in the settings file and nothing more; the object
// exists so that a panel can bind to them and the rest of the window can
// redraw when one changes. Defaults are chosen so that a browser nobody has
// configured behaves the way it always did.

/// What a tab wears beside its title, and what a pinned one is reduced to: a
/// letter, or the site's own icon.
enum Glyph: String, CaseIterable, Identifiable {
    case letters, icons

    /// What a tab wears until it is chosen: the site's icon (letters until
    /// 1.0.21). One never chosen follows this, whatever it was before; a
    /// site without an icon still shows its letter (Mark).
    static let standard: Glyph = .icons

    var id: String { rawValue }

    var title: String {
        switch self {
        case .letters: return "Letters"
        case .icons: return "Site icons"
        }
    }
}

/// How Spotify's row at the foot of the sidebar is drawn: one thin line as
/// the tab rows are, or taller with the album cover and the song and artist
/// on two lines (Spotify.swift).
enum SpotifyRowStyle: String, CaseIterable, Identifiable {
    case thin, artwork

    nonisolated static let key = "sidebar.spotify.style"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thin: return "Thin"
        case .artwork: return "Album art"
        }
    }
}

/// Peek uses modified left clicks, leaving plain clicks and Control-click alone.
enum PeekClick: String, CaseIterable {
    case shift, optionShift, optionCommand
    /// The middle button on a link, in place of a new tab (#2613): it
    /// comes through MiddleRelay, never as a navigation with modifiers, so
    /// `flags` is empty and the policy check leaves it out (see `modified`).
    case middle

    var title: String {
        switch self {
        case .shift: return "Shift-click"
        case .optionShift: return "Option-Shift-click"
        case .optionCommand: return "Option-Command-click"
        case .middle: return "Middle-click"
        }
    }

    /// A left click with keys held, read off a link's navigation.
    var modified: Bool { self != .middle }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .shift: return .shift
        case .optionShift: return [.option, .shift]
        case .optionCommand: return [.option, .command]
        case .middle: return []
        }
    }
}

/// How long a tab you aren't keeping stays open once you leave it (see
/// Closing.swift): never, or one of Arc's four choices, counted in hours.
enum TabLife: Int, CaseIterable, Identifiable {
    case never = 0, halfDay = 12, day = 24, week = 168, month = 720

    var id: Int { rawValue }
    /// Nil when tabs never close.
    var interval: TimeInterval? { self == .never ? nil : TimeInterval(rawValue) * 60 * 60 }

    var title: String {
        switch self {
        case .never: return "Never"
        case .halfDay: return "After 12 hours"
        case .day: return "After a day"
        case .week: return "After a week"
        case .month: return "After a month"
        }
    }
}

/// Which pins Next Tab, Previous Tab and ⌘1–9 count (Settings › Tabs).
enum TabKeyPins: String {
    case all, squares, none

    static let key = "tabs.keysPins"
    static let legacyKey = "tabs.keysLeaveOutPins"

    init(saved: String?, leavesOutPins: Bool) {
        self = saved.flatMap(Self.init(rawValue:)) ?? (leavesOutPins ? .none : .all)
    }

    func includes(isPin: Bool, shownAsRow: Bool) -> Bool {
        guard isPin else { return true }
        switch self {
        case .all: return true
        case .squares: return !shownAsRow
        case .none: return false
        }
    }
}

/// Where a new tab goes in the row (Settings › Tabs).
enum NewTabPlace: String {
    case next, top, end
}

/// How wide pinned squares lay out (Settings › Appearance › Roomier tabs ›
/// Pinned square size): as many as fit at the square's own width, or fewer
/// and wider, as Zen lays them out. Compact is today's look.
enum PinSize: String, CaseIterable, Identifiable {
    case compact, large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: return "Compact"
        case .large: return "Large"
        }
    }

    /// The narrowest a square is laid out, as a share of its height.
    var wide: CGFloat {
        switch self {
        case .compact: return 1
        case .large: return 2
        }
    }
}

/// How round a pinned square's corners are (Settings › Appearance › Roomier
/// tabs › Pinned square corners): a share of the square's shorter edge.
/// Rounded is today's radius (9/34).
enum PinCorner: String, CaseIterable, Identifiable {
    case sharp, boxy, rounded, round

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sharp: return "Sharp"
        case .boxy: return "Boxy"
        case .rounded: return "Rounded"
        case .round: return "Round"
        }
    }

    var ratio: CGFloat {
        switch self {
        case .sharp: return 2 / 34
        case .boxy: return 5 / 34
        case .rounded: return 9 / 34
        case .round: return 13 / 34
        }
    }
}

/// Where Downloads opens: a tab of its own, as it always has; the side
/// panel's card floating by the downloads button; the side panel, beside
/// the page; or a page of the column (ColumnPage).
enum DownloadsOpening: String, CaseIterable, Identifiable {
    case tab, popover, panel, column

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tab: return "In a tab"
        case .popover: return "Floating by the button"
        case .panel: return "In the side panel"
        case .column: return "In the column"
        }
    }
}

/// Which open pins stay listed under a folded pin folder: none but the page
/// in front, every one, or in each folded folder the one used last.
enum FolderKeeps: String, CaseIterable, Identifiable {
    case none, all, last

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Off"
        case .all: return "All of them"
        case .last: return "Only the last used"
        }
    }
}

/// Where Bookmarks opens from its button: the list hanging under it, as it
/// always has; the Bookmarks tab; or a page of the column
/// (ColumnPage). The menu's Manage Bookmarks… is always the tab.
enum BookmarksOpening: String, CaseIterable, Identifiable {
    case button, tab, column

    var id: String { rawValue }

    var title: String {
        switch self {
        case .button: return "Under the button"
        case .tab: return "In a tab"
        case .column: return "In the column"
        }
    }
}

/// Where ⌘Y and Show History… open History: its tab, as it always has, or
/// a page of the column (ColumnPage).
enum HistoryOpening: String, CaseIterable, Identifiable {
    case tab, column

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tab: return "In a tab"
        case .column: return "In the column"
        }
    }
}

/// Which edge the tab column sits on when tabs are arranged in a sidebar.
enum SidebarPosition: String, CaseIterable, Identifiable {
    case left, right

    var id: String { rawValue }
}

/// Where the tabs go when the settings have no line for it. Down the side,
/// as Arc has them, for a Search opened for the first time (Drice, 17 Nov
/// 2026); across the top before that. Nobody already using Search sees the
/// tabs move with an update: `settle` writes the old place down for them,
/// once, before the setting is first read.
enum SidebarDefault {
    /// Set at the first launch of a build that knows the new default, fresh
    /// install or not, so `settle` looks only once: a fresh install's second
    /// launch has settings and a session too, and must not be taken for one
    /// from before.
    static let settledKey = "sidebar.settled"

    /// The column, except in a test world: the hidden suites were written
    /// against tabs across the top and set `sidebar` when they want the
    /// column.
    static func fresh(testing: Bool) -> Bool { !testing }

    /// Lines only a Search that has run before leaves behind: the welcome
    /// walked through, a choice of what tabs wear (written by every build
    /// before the welcome existed), and the window's frame AppKit keeps.
    static let traces = ["welcomed", "glyph", "NSWindow Frame search"]

    /// One time only. A Search that ran before this build, with no line for
    /// where its tabs go, had them across the top: that is written down, so
    /// the new default never reaches it. `ranBefore` is whether a session
    /// or windows file is already in the folder.
    static func settle(_ store: UserDefaults, testing: Bool, ranBefore: Bool) {
        guard !store.bool(forKey: settledKey) else { return }
        store.set(true, forKey: settledKey)
        guard fresh(testing: testing),
              store.object(forKey: "sidebar") == nil,
              store.object(forKey: "manner") == nil
        else { return }
        if ranBefore || traces.contains(where: { store.object(forKey: $0) != nil }) {
            store.set(false, forKey: "sidebar")
        }
    }

    /// Whether this folder holds what a Search that has run leaves there.
    static func ranBefore(in folder: URL) -> Bool {
        ["session.json", "windows.json", "pins.json"].contains {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }
}

/// The switches Settings no longer has (27 Nov 2026, "Settings are half
/// as long"): their behaviour is built in, on or off, for everyone who never
/// touched them. A line one of them left in someone's settings is a choice
/// that person made, and it stands (28 Nov 2026: Drice's "Show counts on
/// pins", turned off long before, came back on with the cut). Nothing is
/// written for anyone who never touched one. Settings › General › Advanced
/// lists the choices that differ from what is built in ("Your earlier
/// choices"), so they can still be changed.
enum Retired {
    /// Whether those lines are read: always, but a test sets it off to see
    /// Search as someone who never touched a switch does.
    nonisolated(unsafe) static var honoured = true

    /// Whether another Mac's line is taken (Sync): in a test world only. A
    /// Mac that never had the line keeps what is built in, and its own line
    /// is never overwritten from elsewhere, since neither Mac has a switch
    /// that would send a fresh choice.
    nonisolated(unsafe) static var synced = Store.testing

    /// On unless a line says off.
    nonisolated static func on(_ key: String, _ store: UserDefaults = Store.settings) -> Bool {
        honoured ? store.object(forKey: key) as? Bool ?? true : true
    }

    /// Off unless a line says on.
    nonisolated static func off(_ key: String, _ store: UserDefaults = Store.settings) -> Bool {
        honoured ? store.bool(forKey: key) : false
    }

    /// A switch that was taken out, as it was titled in Settings.
    struct Switch: Identifiable {
        /// Its line (pins.keep: pins.home and pins.peek, read together).
        let key: String
        let icon: String
        let title: String
        /// What is built in for everyone who never touched it.
        let builtIn: Bool
        var id: String { key }
    }

    static let switches: [Switch] = [
        .init(key: "tabs.undoReopens", icon: "arrow.uturn.backward.circle", title: "⌘Z reopens a closed tab", builtIn: true),
        .init(key: "video.keys", icon: "space", title: "Space and arrow keys control videos", builtIn: true),
        .init(key: "tabs.popupWindows", icon: "macwindow.on.rectangle", title: "Open sized pop-ups in small windows", builtIn: true),
        .init(key: "tabs.frontBeside", icon: "arrow.turn.down.right", title: "Links opened in front go beside their page", builtIn: true),
        .init(key: "tabs.swipeBackCloses", icon: "xmark.circle", title: "Swipe back closes a tab a link opened", builtIn: true),
        .init(key: "reader.follows", icon: "circle.righthalf.filled", title: "Reading mode follows light and dark", builtIn: true),
        .init(key: "pages.capture", icon: "camera.viewfinder", title: "Capture pages", builtIn: true),
        .init(key: "sites.styles", icon: "paintbrush", title: "Your own style for a site", builtIn: true),
        .init(key: "home.grid", icon: "square.grid.4x3.fill", title: "Show the Home bookmarks on a new tab", builtIn: true),
        .init(key: "motion.light", icon: "leaf", title: "Save power in Low Power Mode", builtIn: true),
        .init(key: "float.minimize", icon: "minus.circle", title: "Minimize the floating video", builtIn: true),
        .init(key: "pins.folders", icon: "folder", title: "Folders in pinned rows", builtIn: true),
        .init(key: "pins.keep", icon: "pin.circle", title: "Pins keep their site", builtIn: true),
        .init(key: "pins.preview", icon: "rectangle.on.rectangle", title: "Preview pins on hover", builtIn: true),
        .init(key: "commandbar", icon: "chevron.right.square", title: "Address bar commands", builtIn: true),
        .init(key: "newtab.recent", icon: "clock.arrow.circlepath", title: "Recent places in the new tab", builtIn: true),
        .init(key: "sidebar.player", icon: "play.circle", title: "What's playing in other tabs", builtIn: true),
        .init(key: "tabs.pinCounts", icon: "app.badge", title: "Show counts on pins", builtIn: true),
        .init(key: "tabs.newAfterLast", icon: "plus.rectangle.on.rectangle", title: "Leave a new tab when the last tab closes", builtIn: true),
        .init(key: "meet.pip", icon: "person.2.crop.square.stack", title: "Google Meet's own mini window", builtIn: true),
        .init(key: "swipe.history", icon: "hand.draw", title: "Hold a swipe to pick from history", builtIn: true),
        .init(key: "update.notice", icon: "arrow.down.circle", title: "Show when an update is ready", builtIn: true),
        .init(key: "tabs.reading", icon: "text.line.first.and.arrowtriangle.forward", title: "Show how far you've read", builtIn: false),
        .init(key: "tabs.give", icon: "hand.point.up.left", title: "Tabs give when pressed", builtIn: false),
        .init(key: "reader.twins", icon: "doc.text", title: "Read the site's own Markdown", builtIn: false),
        .init(key: "field.hidesPage", icon: "rectangle.fill", title: "Hide the page behind the field", builtIn: false),
        .init(key: "tabs.clickAddressOnly", icon: "character.cursor.ibeam", title: "Clicking the tab you're on edits its address only", builtIn: false),
    ]

    /// The choice a line holds, nil where there is none. pins.keep reads its
    /// two lines as its switch did: on when either is on, off when one was
    /// turned off and the other never set.
    nonisolated static func chosen(_ key: String, _ store: UserDefaults = Store.settings) -> Bool? {
        if key == "pins.keep" {
            let home = store.object(forKey: "pins.home") as? Bool
            let peek = store.object(forKey: "pins.peek") as? Bool
            return home == nil && peek == nil ? nil : (home ?? false) || (peek ?? false)
        }
        return store.object(forKey: key) as? Bool
    }

    /// The switches whose line says otherwise than what is built in: the
    /// "Your earlier choices" rows. None for anyone who never touched one.
    static func earlier(_ store: UserDefaults = Store.settings) -> [Switch] {
        guard honoured else { return [] }
        return switches.filter { item in chosen(item.key, store).map { $0 != item.builtIn } ?? false }
    }
}

@MainActor
extension Preferences {
    /// A retired switch as it stands here (Retired.switches).
    func retired(_ key: String) -> Bool {
        retiredPath(key).map { self[keyPath: $0] } ?? Retired.on(key)
    }

    /// Sets a retired switch from "Your earlier choices", through its own
    /// didSet: what it does happens and its line is written. Put back to
    /// what is built in, its line goes, as if it had never been touched.
    func setRetired(_ key: String, _ on: Bool) {
        guard let path = retiredPath(key) else { return }
        self[keyPath: path] = on
        guard let item = Retired.switches.first(where: { $0.key == key }), on == item.builtIn else { return }
        for line in key == "pins.keep" ? ["pins.home", "pins.peek"] : [key] { store.removeObject(forKey: line) }
    }

    private func retiredPath(_ key: String) -> ReferenceWritableKeyPath<Preferences, Bool>? {
        switch key {
        case "tabs.undoReopens": return \.undoReopensTab
        case "video.keys": return \.videoKeys
        case "tabs.popupWindows": return \.popupWindows
        case "tabs.frontBeside": return \.frontLinksBeside
        case "tabs.swipeBackCloses": return \.swipeBackCloses
        case "reader.follows": return \.readerFollowsLook
        case "pages.capture": return \.capturesPages
        case "sites.styles": return \.sitesStyles
        case "home.grid": return \.homeGrid
        case Motion.lightKey: return \.lightMotion
        case "float.minimize": return \.floatMinimizes
        case "pins.folders": return \.pinFolders
        case "pins.keep": return \.pinsKeepSite
        case "pins.preview": return \.pinPreviews
        case "commandbar": return \.commandBar
        case "newtab.recent": return \.recentInNewTab
        case "sidebar.player": return \.showsPlayer
        case "tabs.pinCounts": return \.showsPinCounts
        case "tabs.newAfterLast": return \.newTabAfterLast
        case "meet.pip": return \.meetPiP
        case "swipe.history": return \.holdsHistory
        case UpdateNotice.key: return \.showsUpdateReady
        case "tabs.reading": return \.showsReading
        case "tabs.give": return \.tabsGive
        case "reader.twins": return \.readsTwins
        case "field.hidesPage": return \.fieldHidesPage
        case "tabs.clickAddressOnly": return \.tabClickAddressOnly
        default: return nil
        }
    }
}

@MainActor
final class Preferences: ObservableObject {
    private let store = Store.settings

    /// Back, forward and reload before the tabs rather than after them, with
    /// the tabs across the top. Off unless asked for.
    @Published var navigationLeft: Bool {
        didSet { store.set(navigationLeft, forKey: "toolbar.left") }
    }

    /// The tab strip only a few points taller than its tabs, where it is
    /// otherwise a toolbar's height (Metrics.strip). With the tabs across the
    /// top; off unless asked for.
    @Published var compactStrip: Bool {
        didSet { store.set(compactStrip, forKey: "tabs.compact") }
    }

    /// A local socket a script can drive the browser through, in tabs of its
    /// own. Off unless asked for — in Settings, which is also what leaves
    /// the mark it needs at launch (see Bench.Consent).
    @Published var bench: Bool {
        didSet {
            store.set(bench, forKey: "bench")
            bench ? Bench.Consent.grant() : Bench.Consent.revoke()
        }
    }
    /// The setting said on at launch with no mark from the switch behind it,
    /// and was put back to off.
    private(set) var benchRefused = false
    /// Coding agents may ask to use the window (AgentControl). Off unless
    /// turned on in Settings, which leaves the mark it needs at launch, as
    /// the bench's switch does.
    @Published var agents: Bool {
        didSet {
            store.set(agents, forKey: "agents")
            agents ? Preferences.agentsMark.grant() : Preferences.agentsMark.revoke()
            // Turned off, or on afresh: nobody is remembered (AgentTrust).
            if agents != oldValue { AgentTrust.shared.forgetAll() }
        }
    }
    static let agentsMark = SwitchMark(service: "com.officecommun.search.agents")
    /// Found on at launch without the mark, and put back to off.
    private(set) var agentsRefused = false
    /// A script may set a tab's address (Scripting.swift, #2668): an
    /// http or https one, or about:blank, in a tab of a browser window it
    /// can see. Off unless turned on in Settings, which leaves the mark it
    /// needs at launch, as the bench's switch does.
    @Published var scriptsSetAddress: Bool {
        didSet {
            store.set(scriptsSetAddress, forKey: "scripting.setURL")
            scriptsSetAddress ? Preferences.scriptsSetAddressMark.grant() : Preferences.scriptsSetAddressMark.revoke()
        }
    }
    static let scriptsSetAddressMark = SwitchMark(service: "com.officecommun.search.scripting.setURL")
    /// Light, dark, or the Mac's own.
    @Published var look: Look {
        didSet {
            store.set(look.rawValue, forKey: "look")
            look.apply()
        }
    }
    /// View › Toggle Dark Mode: from what is on screen now to the other, so
    /// one press changes it whichever of the three it is set to.
    func toggleLook() { look = look.opposite(darkNow: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua) }
    /// The painted wall behind the blank tab (see HomeTheme). Off unless chosen.
    @Published var homeTheme: HomeTheme {
        didSet { store.set(homeTheme.rawValue, forKey: "home.theme") }
    }
    /// The sliders and colours behind it: intensity, density, scale, pack.
    @Published var homeTuning: HomeTuning {
        didSet { store.set(homeTuning.text, forKey: "home.tuning") }
    }
    /// Where the chosen picture's copy lives, for the image theme.
    @Published var homeThemeImage: String? {
        didSet {
            if let homeThemeImage { store.set(homeThemeImage, forKey: "home.theme.image") }
            else { store.removeObject(forKey: "home.theme.image") }
        }
    }
    /// Show the Home background behind the sidebar or tab strip on a blank
    /// tab, matching the Themes preview (#1807). Off unless turned on.
    @Published var homeThemeBehindSidebar: Bool {
        didSet { store.set(homeThemeBehindSidebar, forKey: "home.theme.behindSidebar") }
    }
    /// Titles down a side instead of across the top.
    @Published var sidebar: Bool {
        didSet { store.set(sidebar, forKey: "sidebar") }
    }
    /// The side panel's width, as you last left it (see SidePanel.swift).
    @Published var sidePanelWidth: CGFloat {
        didSet {
            let kept = min(max(sidePanelWidth, Preferences.sidePanelWidths.lowerBound), Preferences.sidePanelWidths.upperBound)
            if kept != sidePanelWidth { sidePanelWidth = kept; return }
            store.set(Double(sidePanelWidth), forKey: "sidepanel.width")
        }
    }
    /// Which side the column is on when it is shown vertically.
    @Published var sidePosition: SidebarPosition {
        didSet { store.set(sidePosition.rawValue, forKey: "sidebar.position") }
    }
    /// The column folded away whenever the pointer isn't at its edge,
    /// rather than only after ⌘S (see Fold.swift). Off unless asked for.
    @Published var sideHides: Bool {
        didSet { store.set(sideHides, forKey: "sidebar.hides") }
    }
    /// The column slides out and back in a longer, eased slide (Motion.slidesColumn),
    /// where it otherwise snaps out on a short spring. Off unless asked for.
    @Published var slidesColumn: Bool {
        didSet { store.set(slidesColumn, forKey: Motion.slidesKey) }
    }
    /// The page reflows on every frame as the column slides, as a window
    /// resize does, rather than keeping its old size and taking the new room
    /// once the slide is over (see ContentView.roomed). Off unless asked
    /// for: a heavy page may drop frames while it reflows live.
    @Published var liveReflow: Bool {
        didSet { store.set(liveReflow, forKey: Preferences.liveReflowKey) }
    }
    nonisolated static let liveReflowKey = "sidebar.liveReflow"
    /// Taller lines and larger titles in the column, for anyone who finds
    /// the default hard to read (#570). Off unless asked for.
    @Published var roomyTabs: Bool {
        didSet { store.set(roomyTabs, forKey: "sidebar.roomy") }
    }
    @Published var showsGroupColourBelowTabs: Bool {
        didSet { store.set(showsGroupColourBelowTabs, forKey: "tabs.groupColourBelow") }
    }
    /// With Roomier tabs, the pinned squares grow with the rows (idea 1383);
    /// turned off, roomy rows keep the usual squares, as in Arc, for a small
    /// screen (idea 1484). On unless turned off: no line reads as on.
    @Published var roomySquares: Bool {
        didSet { store.set(roomySquares, forKey: "sidebar.roomy.squares") }
    }
    /// How round pinned squares' corners are. Rounded unless chosen.
    @Published var pinCorner: PinCorner {
        didSet { store.set(pinCorner.rawValue, forKey: Preferences.pinCornerKey) }
    }
    nonisolated static let pinCornerKey = "pins.corner"
    /// How wide pinned squares lay out. Compact unless chosen (#2524).
    @Published var pinSize: PinSize {
        didSet { store.set(pinSize.rawValue, forKey: Preferences.pinSizeKey) }
    }
    nonisolated static let pinSizeKey = "pins.size"
    /// The foot's doors — spaces, extensions, bookmarks, downloads — up in
    /// the lights' row, right of back, forward and reload, and no foot.
    /// Only where they fit; a column too narrow keeps them at the bottom.
    /// Off unless asked for.
    @Published var doorsUp: Bool {
        didSet { store.set(doorsUp, forKey: "sidebar.doorsUp") }
    }
    /// Back, forward and reload, gone down to their own row under the
    /// lights in a narrow column, or keeping the lights' row in full screen
    /// with the lights gone when nothing else shares it (SideBar.spreadsUp),
    /// each in an equal share of that row, 4 points apart as the pinned
    /// squares are, rather than together from its first edge (#2335). Off
    /// unless asked for.
    @Published var evenHelm: Bool {
        didSet { store.set(evenHelm, forKey: "sidebar.evenHelm") }
    }
    /// The empty column under the tabs no longer moves the window: a press
    /// there that slips a little is still a click, the window stays put, and
    /// the window moves by its top band only (#2475). Off unless asked for.
    @Published var columnStill: Bool {
        didSet { store.set(columnStill, forKey: "sidebar.still") }
    }
    /// ⌘ and a mouse wheel's notch zoom the page in or out, as ⌘+ and ⌘−
    /// do (#2451). A trackpad pinches instead and is left alone. Off unless
    /// asked for: maps and design tools take ⌘ and the wheel themselves.
    @Published var wheelZoom: Bool {
        didSet { store.set(wheelZoom, forKey: "wheel.zoom") }
    }
    @Published var extensionsAtAddress: Bool {
        didSet { store.set(extensionsAtAddress, forKey: "extensions.atAddress") }
    }
    /// The extensions' puzzle at the far end of the column's top row, beside back, forward and reload,
    /// leaving the foot to the spaces. Off unless chosen.
    @Published var extensionsAtTop: Bool {
        didSet { store.set(extensionsAtTop, forKey: "extensions.atTop") }
    }
    /// A door right of the window's buttons that folds the column away, as
    /// ⌘S does (see FoldDoor). Only with titles in the column; off unless
    /// asked for.
    @Published var foldButton: Bool {
        didSet { store.set(foldButton, forKey: "sidebar.foldButton") }
    }
    /// Arc's look in the column with titles: airier pinned squares, the tab
    /// you're on as a raised card, pin folders with guides down their
    /// nesting, softer ink on the other rows (#2578). Off unless turned on.
    @Published var arcSidebar: Bool {
        didSet { store.set(arcSidebar, forKey: Preferences.arcSidebarKey) }
    }
    nonisolated static let arcSidebarKey = "sidebar.arc"
    var usesArcSidebar: Bool { sidebar && arcSidebar && !iconColumn && !iconsOpened }
    /// The column as icons only: each tab its site's mark, no titles, a
    /// fixed narrow width, and nothing that grows under the pointer (idea
    /// 413). Off unless asked for; Settings › Appearance › Tabs, Icons only.
    @Published var sideIcons: Bool {
        didSet {
            store.set(sideIcons, forKey: "sidebar.icons")
            // Chosen anywhere but ⌘S (Settings, Set Up, What's New): that
            // is the layout now, with nothing of ⌘S's left to undo.
            if !turningByFold, sideIcons != oldValue, iconsTurnedByFold { iconsTurnedByFold = false }
            // Turned either way, by ⌘S included, the column is what it now
            // is: no longer opened over the page.
            if sideIcons != oldValue, iconsOpened { iconsOpened = false }
        }
    }
    /// ⌘S's icons-only column opened with its titles over the page by the
    /// pointer at the window's edge, as a column folded by ⌘S comes out
    /// (idea 1604). The page beside it stays where the icons leave it
    /// (laidColumnWidth). Never kept.
    @Published var iconsOpened = false
    /// Whether the pointer at the window's edge opens the column that way:
    /// made icons only by ⌘S (not chosen in Settings), with Only ⌘S brings
    /// the folded column back off.
    var edgeOpensIcons: Bool { shrinks && sideIcons && iconsTurnedByFold && !foldStaysPut }
    /// Icons only: the tab you're on shows a big × in the middle of its
    /// tile the moment the pointer is over it, and a click there closes it,
    /// as before idea 1312 moved a small one to the corner after a dwell.
    /// Easier to hit with poor eyesight (#1972). Off unless asked for.
    @Published var iconCrossInMiddle: Bool {
        didSet { store.set(iconCrossInMiddle, forKey: "sidebar.icons.crossMiddle") }
    }
    /// Icons only: every tab's tile but a pin's shows the × in its corner
    /// after the dwell, not only the tab you're on, so a tab behind closes
    /// without being picked first (#2364). Off unless asked for.
    @Published var iconCrossOnEvery: Bool {
        didSet { store.set(iconCrossOnEvery, forKey: "sidebar.icons.crossEvery") }
    }
    /// ⌘S makes the column icons only, and gives it its titles back, rather
    /// than folding it away: the tabs stay in sight (idea 620). Off unless
    /// asked for; Settings › Appearance › Tabs.
    @Published var foldsToIcons: Bool {
        didSet {
            store.set(foldsToIcons, forKey: "sidebar.foldIcons")
            // Turned off with the column turned by ⌘S: it goes back to the
            // layout chosen in Settings, titles or icons, rather than
            // staying as ⌘S left it with no ⌘S to undo it (#1882).
            if !foldsToIcons, iconsTurnedByFold { undoFoldTurn() }
        }
    }
    /// The column of icons opened over the page as one pill per tab, with
    /// a row's full controls at its end, rather than the tile with its
    /// title beside it and its own corner cross and speaker. Off unless
    /// asked for; Settings › Appearance › Tabs, inside ⌘S makes the
    /// column icons only.
    @Published var openedIconPills: Bool {
        didSet { store.set(openedIconPills, forKey: "sidebar.icons.pills") }
    }
    /// The sidebar's bookmarks stay in the column of icons too. Off, they
    /// wait for the column with its titles, and the tabs come first (#2926).
    @Published var iconBookmarks: Bool {
        didSet { store.set(iconBookmarks, forKey: "sidebar.icons.bookmarks") }
    }
    /// The column turned to icons only, or back to its titles, by ⌘S
    /// (foldsToIcons) rather than as chosen in Settings: sideIcons is then
    /// the other way from the layout chosen (#1882).
    var iconsTurnedByFold: Bool {
        didSet { store.set(iconsTurnedByFold, forKey: "sidebar.foldTurned") }
    }
    /// True while ⌘S itself turns sideIcons, so the turn is not taken for
    /// a layout chosen.
    private var turningByFold = false

    /// ⌘S's turn of the column: sideIcons the other way, remembered as ⌘S's.
    func turnIconsByFold() {
        turningByFold = true
        sideIcons.toggle()
        turningByFold = false
        iconsTurnedByFold.toggle()
    }

    private func undoFoldTurn() {
        turningByFold = true
        sideIcons.toggle()
        turningByFold = false
        iconsTurnedByFold = false
    }
    /// A column folded with ⌘S comes back only with ⌘S: the pointer at the
    /// window's edge, or flung past it, leaves it folded. Off unless asked
    /// for; Settings › Appearance › Tabs › The column. A column hidden until
    /// the edge still comes from the edge, which is what that one is for.
    @Published var foldStaysPut: Bool {
        didSet { store.set(foldStaysPut, forKey: "sidebar.foldStays") }
    }
    /// "Opened in a new tab" on the window's line when a link opens behind
    /// the folded column (#1773); on unless turned off (#1897).
    @Published var saysOpenedBehind: Bool {
        didSet { store.set(saysOpenedBehind, forKey: "fold.saysOpenedBehind") }
    }
    /// Whether ⌘S does that as things are set: with the tabs down a side,
    /// and not with the column kept folded, where ⌘S is what brings it out
    /// to stay (see Fold.swift).
    var shrinks: Bool { sidebar && foldsToIcons && !sideHides }
    /// Pulled past its least width (Metrics.narrowLine), the column becomes a strip
    /// of the sites' marks with its buttons, and pulled back out it has its
    /// titles again: under that width the rows' titles, the lights' row and
    /// the foot ran into each other. Off unless asked for; Settings ›
    /// Appearance › Tabs.
    @Published var narrowsToIcons: Bool {
        didSet { store.set(narrowsToIcons, forKey: "sidebar.narrowIcons") }
    }
    /// Whether the column was last let go of as that strip. Kept, so it is
    /// still a strip after a relaunch.
    @Published var narrowed: Bool {
        didSet { store.set(narrowed, forKey: "sidebar.narrowed") }
    }
    /// The strip it narrows to: the column of icons, without back, forward
    /// and reload unless stripHelm asks for them, its buttons where Buttons
    /// at the top puts them.
    var narrowStrip: Bool { sidebar && !sideIcons && narrowsToIcons && narrowed }
    /// Back, forward and reload one above the other under the lights in that
    /// strip too, as icons only has them; off, they stay on their keys
    /// (X, 15 Dec). Off unless asked for.
    @Published var stripHelm: Bool {
        didSet { store.set(stripHelm, forKey: "sidebar.narrowIcons.helm") }
    }
    /// Whether the column is showing as icons now: down a side, and asked
    /// for, or pulled narrow enough to become the strip.
    var iconColumn: Bool { sidebar && sideIcons && !iconsOpened || narrowStrip }
    /// The column's width as drawn: fixed with icons only, pulled by its
    /// edge otherwise (the width pulled is kept for when titles come back),
    /// and never under the least width while narrowing to the strip is on.
    var columnWidth: CGFloat {
        iconColumn ? Metrics.iconColumn : narrowsToIcons ? max(Metrics.sideMin, sideWidth) : sideWidth
    }
    /// The column's width as the page beside it is laid out: the icons'
    /// while they are opened over the page (iconsOpened).
    var laidColumnWidth: CGFloat { iconsOpened ? Metrics.iconColumn : columnWidth }
    @Published var expandPlayers: Bool {
        didSet { store.set(expandPlayers, forKey: "sidebar.expandPlayers") }
    }
    /// A tab playing sound out of sight shows at the foot of the sidebar,
    /// with its pause (see Player.swift). On unless turned off.
    @Published var showsPlayer: Bool {
        didSet { store.set(showsPlayer, forKey: "sidebar.player") }
    }
    /// The Spotify app's song shows at the foot of the sidebar too, with its
    /// pause (see Spotify.swift). Off until turned on: it asks macOS to let
    /// Search control Spotify.
    @Published var showsSpotifyPlayer: Bool {
        didSet {
            store.set(showsSpotifyPlayer, forKey: SpotifyPlayer.settingKey)
            SpotifyPlayer.shared.setEnabled(showsSpotifyPlayer)
        }
    }
    /// Thin, or taller with the album cover and two lines (Spotify.swift).
    /// Thin unless chosen.
    @Published var spotifyRowStyle: SpotifyRowStyle {
        didSet { store.set(spotifyRowStyle.rawValue, forKey: SpotifyRowStyle.key) }
    }
    /// One tab's line in the column, and the size its title is set in.
    var sideRow: CGFloat { iconColumn ? Metrics.iconTile : roomyTabs ? 36 : 28 }
    var sideTitle: CGFloat { roomyTabs ? 14 : 12.5 }
    /// A pinned square at its tallest in the column (SideBar.square).
    var pinSquare: CGFloat { SideBar.square(roomy: roomyTabs, squares: roomySquares) }
    /// How wide the column is. Pulled by its edge, and remembered.
    @Published var sideWidth: CGFloat {
        didSet { store.set(Double(sideWidth), forKey: "sidebar.width") }
    }
    /// With the tabs down the side, the page as a card: a little room
    /// around it and rounded corners (see CardEdge). On unless turned off,
    /// since 1.0.5 shipped with it; off, the page reaches the window's edges
    /// and the column is white with its hairline, as before 1.0.5 (#607).
    @Published var cards: Bool {
        didSet { store.set(cards, forKey: "layout.cards") }
    }
    /// The page stays a card when the window fills the screen (#1152). Off,
    /// it goes edge to edge there, as asked for on #607.
    @Published var cardsInFullScreen: Bool {
        didSet { store.set(cardsInFullScreen, forKey: "layout.cardsFullScreen") }
    }
    /// The window's three buttons stay in the column's or the tab bar's
    /// corner when the window fills the screen, where macOS would otherwise
    /// keep them in the bar that comes down with the menu bar (idea 1679,
    /// see FullScreenLights). Off unless turned on.
    @Published var lightsInFullScreen: Bool {
        didSet { store.set(lightsInFullScreen, forKey: "window.lightsFullScreen") }
    }
    /// In full screen, the menu bar macOS brings down at the top of the
    /// screen lies over the bars and the page, as until 1.0.17, rather than
    /// pushing them down by what came down (FullScreenReveal, #2112). Off
    /// unless turned on: the page then never moves as the menu bar comes
    /// and goes, and the top of the tabs is under it while it is down.
    @Published var menuBarOverPage: Bool {
        didSet { store.set(menuBarOverPage, forKey: "window.menuBarOver") }
    }
    /// In edge-to-edge mode (`cards == false`), keeps the hidden or folded
    /// vertical sidebar floating as a rounded card over the page (#1952).
    /// Off unless turned on.
    @Published var floatingColumn: Bool {
        didSet { store.set(floatingColumn, forKey: "sidebar.floating") }
    }
    /// The window's own corners square while ⌘S has the column folded away,
    /// the page then reaching every edge of it; round again as the column
    /// comes back (see WindowCorners). Off unless turned on.
    @Published var squareFolded: Bool {
        didSet { store.set(squareFolded, forKey: "window.squareFolded") }
    }
    /// The page's address always in sight (see AddressLine.swift).
    @Published var addressLine: Bool {
        didSet { store.set(addressLine, forKey: "address.shown") }
    }
    /// The address bar shows the site alone, a link before it that copies
    /// the whole address, as Arc does with Show Full URLs off. A click still
    /// edits the full one. Off unless chosen.
    @Published var siteOnlyAddress: Bool {
        didSet { store.set(siteOnlyAddress, forKey: "address.siteOnly") }
    }
    /// The address bar above the page in the page's own colour with the
    /// whole address shown too, not only with Show only the site. Off unless chosen.
    @Published var pageColourAddress: Bool {
        didSet { store.set(pageColourAddress, forKey: "address.pageColour") }
    }
    /// The row above the page takes the colour along the page's top.
    var tintsAddress: Bool { siteOnlyAddress || pageColourAddress }
    /// With the address above the page, each page of a split has a row of
    /// its own, as in Arc, rather than one row for all. Off unless chosen.
    @Published var paneToolbars: Bool {
        didSet { store.set(paneToolbars, forKey: "address.paneToolbars") }
    }
    /// With the address above the page, the row above it stops at the Side
    /// Panel, which rises beside it to the window's top, rather than running
    /// on over the panel as well. Off unless chosen.
    @Published var panelToolbarBeside: Bool {
        didSet { store.set(panelToolbarBeside, forKey: "address.panelBeside") }
    }
    /// With the address above the page, the window's buttons stay at the
    /// window's top left, before the address, while the column is hidden or
    /// on the right, rather than going with it (Browser.lightsInToolbar).
    /// Off unless chosen.
    @Published var lightsAtLeft: Bool {
        didSet { store.set(lightsAtLeft, forKey: "address.lights") }
    }
    /// With the row stopping at the Side Panel, the panel has a toolbar of
    /// its own at the same height: back, forward and reload for its page,
    /// and its address (SidePanelToolbar). Off unless chosen.
    @Published var panelToolbar: Bool {
        didSet { store.set(panelToolbar, forKey: "address.panelToolbar") }
    }
    /// Where Open Address brings up its field while the bar is on screen.
    @Published var floatingAddressOnCommand: Bool {
        didSet { store.set(floatingAddressOnCommand, forKey: "address.floatingOnCommand") }
    }
    /// A click on the bar brings up the floating field too, as Arc's does,
    /// rather than typing in the bar itself.
    @Published var floatingAddressOnClick: Bool {
        didSet { store.set(floatingAddressOnClick, forKey: "address.floatingOnClick") }
    }
    /// Scroll bars fade away when nothing is scrolling, whatever the Mac is
    /// set to (see Scrollbars.swift). Off unless asked for.
    @Published var scrollbarsFade: Bool {
        didSet {
            store.set(scrollbarsFade, forKey: "scrollbars.fade")
            Scrollbars.fade = scrollbarsFade
        }
    }
    /// How wide it is before the tabs across the top.
    @Published var addressWidth: AddressWidth {
        didSet { store.set(addressWidth.rawValue, forKey: "address.width") }
    }
    /// Where it is with the tabs down a side: at the top of the column, or
    /// in a row of its own above the page, back, forward and reload before
    /// it and the extensions after it, as in Chrome (Toolbar.swift).
    @Published var addressPlace: AddressPlace {
        didSet { store.set(addressPlace.rawValue, forKey: "address.place") }
    }
    /// The row above the page is drawn: the address in sight, put there,
    /// with the tabs down a side. Across the top, the strip has all of it.
    var toolbar: Bool { addressLine && sidebar && addressPlace == .page }
    /// View › Show Toolbar, as in Arc: on puts the address above the page,
    /// off hides the address line again. Only with the tabs in the column:
    /// across the top there is no page-top address to show.
    func toggleToolbar() {
        guard sidebar else { return }
        if toolbar { addressLine = false } else { addressPlace = .page; addressLine = true }
    }
    var extensionsAtAddressShown: Bool { extensionsAtAddress && sidebar && !iconColumn && addressLine && !toolbar }
    /// Where it can apply: address in the column (not above the page), titles in the column, Buttons at
    /// the top off (it takes the puzzle up already), the puzzle not hidden, and macOS 15.4 for extensions.
    var extensionsAtTopOffered: Bool {
        guard #available(macOS 15.4, *) else { return false }
        return addressLine && sidebar && !toolbar && !iconColumn && !iconsOpened && !doorsUp && !hidesExtensionsDoor
    }
    var extensionsAtTopShown: Bool { extensionsAtTop && extensionsAtTopOffered }
    /// The ground the card and the column sit on as glass: what is behind
    /// the window shows through, blurred (see Glass.swift). Off unless
    /// turned on.
    @Published var glass: Bool {
        didSet { store.set(glass, forKey: "window.glass") }
    }
    /// The pages on the glass too: they leave out the ground they draw
    /// under themselves, so where a site leaves its own background out
    /// (an extension's styles, say) the glass shows through the page.
    @Published var glassPages: Bool {
        didSet { store.set(glassPages, forKey: "window.glass.pages") }
    }
    /// How much black lies on the glass, nought (none) to one, so text
    /// still reads over a bright desktop.
    @Published var glassDark: Double {
        didSet { store.set(glassDark, forKey: "window.glass.dark") }
    }
    /// How much grain lies over it, nought to one (GlassGround.mostGrain).
    @Published var glassGrain: Double {
        didSet { store.set(glassGrain, forKey: "window.glass.grain") }
    }
    /// How see-through the glass is: nought, as much of the space's colour
    /// as glass takes (GlassGround.mostTint); one, the glass alone, frosted,
    /// with no colour and no dimming over what shows through. The blur
    /// itself is always there. Chosen in the space's Colour…
    /// (SpaceLookPicker), or in Settings with spaces off.
    @Published var glassClear: Double {
        didSet { store.set(glassClear, forKey: "window.glass.clear") }
    }
    /// The tab you are on under a pane of Liquid Glass that glides from tab
    /// to tab (see LiquidTab.swift). Off unless turned on; macOS 26 on.
    @Published var liquidTabs: Bool {
        didSet { store.set(liquidTabs, forKey: "tabs.liquid") }
    }
    /// The live pinned square on the glass too, once the glass is on. On
    /// unless turned off.
    @Published var liquidPins: Bool {
        didSet { store.set(liquidPins, forKey: "tabs.liquid.pins") }
    }
    /// Frosted, the Mac's blur since Big Sur, or Liquid Glass, from macOS 26.
    @Published var glassStyle: GlassStyle {
        didSet { store.set(glassStyle.rawValue, forKey: "window.glass.style") }
    }
    @Published var glyph: Glyph {
        didSet { store.set(glyph.rawValue, forKey: "glyph") }
    }
    @Published var engine: Engine {
        didSet { store.set(engine.rawValue, forKey: "search.engine") }
    }
    @Published var customEngine: String {
        didSet { store.set(customEngine, forKey: "search.custom") }
    }
    /// A custom engine's own suggestions, when it has them: an https address
    /// with %s where the words go (see EngineSuggest.swift). Empty, and it
    /// has none, as a custom engine always did.
    @Published var customSuggest: String {
        didSet { store.set(customSuggest, forKey: "search.customSuggest") }
    }
    /// Where Shift-Return in the address field sends the words instead of
    /// the default engine (#848). Nil, as for anyone who never picks one:
    /// Shift-Return is Return, as it always was.
    @Published var shiftEngine: Engine? {
        didSet {
            if let shiftEngine { store.set(shiftEngine.rawValue, forKey: "search.shift") }
            else { store.removeObject(forKey: "search.shift") }
        }
    }
    @Published var shiftCustom: String {
        didSet { store.set(shiftCustom, forKey: "search.shiftCustom") }
    }
    /// Shortcuts to a site's own search, ahead of the default engine (see
    /// Keyword.swift). Empty until someone adds one.
    @Published var keywords: [Keyword] {
        didSet { store.set((try? JSONEncoder().encode(keywords)) ?? Data(), forKey: "search.keywords") }
    }
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var keepsSitesAwake = true
    /// A tab gives a little under the pointer while it is pressed, as Arc's
    /// do (see Give). Off unless turned on.
    @Published var tabsGive: Bool {
        didSet { store.set(tabsGive, forKey: "tabs.give") }
    }
    @Published var awakeSites: Set<String> {
        didSet { store.set(Array(awakeSites).sorted(), forKey: "tabs.awakeSites") }
    }
    /// A tab whose site is kept awake on its card wears a ring in its icon's
    /// colours while it holds its page behind another tab (Side.swift). Off
    /// unless turned on: the column is as it was.
    @Published var ringsKeptAwakeTabs: Bool {
        didSet { store.set(ringsKeptAwakeTabs, forKey: "tabs.keepAwakeRing") }
    }
    /// Sized website pop-ups may use small windows instead of tabs (#552).
    /// On unless turned off.
    @Published var popupWindows: Bool {
        didSet { store.set(popupWindows, forKey: "tabs.popupWindows") }
    }
    /// Sites whose pages may open windows without a click just before
    /// (BlockedPopups.swift), each a registrable domain. Empty until you
    /// choose Always Allow on one; Settings › Privacy lists them.
    @Published var popupSites: Set<String> {
        didSet { store.set(Array(popupSites).sorted(), forKey: "privacy.popupSites") }
    }
    /// Sites that may open an app without asking (AppSites.swift): each a
    /// registrable domain, with the bundle ids of the apps it may open.
    /// Empty until you tick the box in the Open app question; Settings ›
    /// Privacy lists them.
    @Published var appSites: [String: Set<String>] {
        didSet { store.set(appSites.mapValues { Array($0).sorted() }, forKey: "privacy.appSites") }
    }
    /// Tabs nobody has looked at for half an hour give their page back and
    /// keep where they were. On unless turned off.
    @Published var sleepsTabs: Bool {
        didSet { store.set(sleepsTabs, forKey: "tabs.sleep") }
    }
    /// How much of this Mac's memory open pages may hold before the tabs
    /// used longest ago sleep (#998, see PageLimit). Off unless chosen.
    @Published var pageLimit: PageLimit {
        didSet {
            store.set(pageLimit.rawValue, forKey: PageLimit.key)
            PageLimit.follow()
        }
    }
    /// Pages that save by themselves (Google Docs, Sheets, Slides) sleep
    /// with the others even while holding something typed (idea 1654). Off
    /// unless chosen: anything typed keeps a tab awake.
    @Published var sleepsSelfSaving: Bool {
        didSet { store.set(sleepsSelfSaving, forKey: "tabs.sleep.selfSaving") }
    }
    /// A resting tab's title and icon fade until you go to it. Off unless chosen.
    @Published var dimsSleepingTabs: Bool {
        didSet { store.set(dimsSleepingTabs, forKey: "tabs.sleep.dim") }
    }
    /// Pins not opened since launch look asleep too, as they did before
    /// 1.0.25, so the column shows which pins hold a page (#2140). Off
    /// unless chosen.
    @Published var dimsWaitingPins: Bool {
        didSet { store.set(dimsWaitingPins, forKey: "tabs.sleep.dimWaitingPins") }
    }
    /// Back, forward and reload, each hidden on its own, for whoever uses
    /// the keys: the tabs get the room (idea 815). Shown unless hidden.
    @Published var hidesBack: Bool { didSet { store.set(hidesBack, forKey: "helm.back.hidden") } }
    @Published var hidesForward: Bool { didSet { store.set(hidesForward, forKey: "helm.forward.hidden") } }
    @Published var hidesReload: Bool { didSet { store.set(hidesReload, forKey: "helm.reload.hidden") } }
    /// How many of back, forward and reload are shown.
    var helmDoors: Int { [hidesBack, hidesForward, hidesReload].filter { !$0 }.count }
    /// How many of them sit in the lights' row: none once the row above
    /// the page has them.
    var rowHelmDoors: Int { toolbar ? 0 : helmDoors }
    /// The puzzle at the column's foot: not hidden, and not gone up to the
    /// row above the page with the pinned extensions.
    var footPuzzle: Bool { !hidesExtensionsDoor && !toolbar && !extensionsAtTopShown }
    /// The buttons at the column's foot (and the strip's end), each hidden on
    /// its own: the extensions' puzzle, bookmarks and the profile (idea 426).
    /// Shown unless hidden. A pinned extension keeps its button.
    @Published var hidesExtensionsDoor: Bool { didSet { store.set(hidesExtensionsDoor, forKey: "foot.extensions.hidden") } }
    @Published var hidesBookmarksDoor: Bool { didSet { store.set(hidesBookmarksDoor, forKey: "foot.bookmarks.hidden") } }
    @Published var hidesProfileDoor: Bool { didSet { store.set(hidesProfileDoor, forKey: "foot.profile.hidden") } }
    /// A History button beside the bookmarks one (HistoryDoor). Off unless
    /// asked for: ⌘Y already brings it.
    @Published var showsHistoryDoor: Bool { didSet { store.set(showsHistoryDoor, forKey: "foot.history.shown") } }
    /// The New tab row under the column's tabs, for whoever opens them with
    /// ⌘T or a double-click below the tabs (#1846). Shown unless hidden.
    @Published var hidesNewTabRow: Bool { didSet { store.set(hidesNewTabRow, forKey: "column.newTab.hidden") } }
    /// The New tab row above the column's tabs instead of under the last
    /// tab, wherever new tabs open. Off unless chosen; New tab position on
    /// Top still puts it there too (#2080).
    @Published var newTabRowOnTop: Bool { didSet { store.set(newTabRowOnTop, forKey: "column.newTab.top") } }
    /// The profile's badge is drawn: several profiles, and not hidden.
    var showsProfileDoor: Bool { Profiles.shared.several && !hidesProfileDoor }
    /// Tabs you haven't pinned, named or grouped close once left alone this
    /// long, as in Arc. Never unless asked for.
    @Published var tabLife: TabLife {
        didSet { store.set(tabLife.rawValue, forKey: "tabs.close.after") }
    }
    /// How soon they do (see SleepPace). Normal unless chosen.
    @Published var sleepPace: SleepPace {
        didSet { store.set(sleepPace.rawValue, forKey: SleepPace.key) }
    }
    /// A tab opened behind the page — ⌘-click, the middle button, a batch
    /// of links from another app — waits to load until it is gone to, as a
    /// tab brought back from the last session does (see Browser.open).
    /// Off unless asked for.
    /// Settings › Privacy › Let sites ask to send notifications. On: a site
    /// asks on a card, and only what you allow ever reaches the Mac.
    @Published var siteNotifications: Bool {
        didSet { store.set(siteNotifications, forKey: "notifications.ask") }
    }
    /// Settings › Privacy › Let sites ask to read a MIDI keyboard (#2704).
    /// Off unless turned on: off, pages see no Web MIDI at all, and private
    /// tabs never do.
    @Published var webMIDI: Bool {
        didSet {
            store.set(webMIDI, forKey: WebMIDI.key)
            // Turned off: every page let in loses it at once.
            if !webMIDI { WebMIDI.endAll() }
        }
    }
    @Published var lazyTabs: Bool {
        didSet { store.set(lazyTabs, forKey: "tabs.lazy") }
    }
    /// Closing the last tab that isn't a pin, with pins beside it, leaves a
    /// new tab instead of taking you to a pin (see Browser.close, #537).
    /// On unless turned off (Drice, 26 Nov 2026, #1577).
    @Published var newTabAfterLast: Bool {
        didSet { store.set(newTabAfterLast, forKey: "tabs.newAfterLast") }
    }
    /// ⌘W on the window's last tab, a blank one, leaves it rather than
    /// closing the window (see Browser.close); ⇧⌘W still closes it. Off
    /// unless asked for.
    @Published var keepWindowAfterLast: Bool {
        didSet {
            store.set(keepWindowAfterLast, forKey: "tabs.keepWindow")
            if keepWindowAfterLast, closesWindowWithLastPage { closesWindowWithLastPage = false }
        }
    }
    /// ⌘W on a window's only page closes the window, as in Safari and
    /// Chrome, rather than leaving an empty tab (#1839): the other end of
    /// keepWindowAfterLast, so turning one on turns the other off. Off
    /// unless asked for.
    @Published var closesWindowWithLastPage: Bool {
        didSet {
            store.set(closesWindowWithLastPage, forKey: "tabs.closeWindowWithPage")
            if closesWindowWithLastPage, keepWindowAfterLast { keepWindowAfterLast = false }
        }
    }
    /// ⌘W with the field ⌘L or ⌘K raised over a page closes that page, as
    /// in Safari and Chrome, rather than putting the field away first
    /// (#1840). ⌘T's floating new tab is still only dismissed. Off unless
    /// asked for.
    @Published var closeUnderField: Bool {
        didSet { store.set(closeUnderField, forKey: "tabs.closeUnderField") }
    }
    /// Close Tab can remove a grouped tab on the first press, without
    /// putting its page away first. Off unless asked for.
    @Published var closesGroupedTabs: Bool {
        didSet { store.set(closesGroupedTabs, forKey: "tabs.closeGroupedTabs") }
    }
    /// Closing the tab on screen goes back to the one viewed before it
    /// rather than the neighbour (see Browser.close). Off unless asked for.
    @Published var closeGoesBack: Bool {
        didSet { store.set(closeGoesBack, forKey: "tabs.closeGoesBack") }
    }
    /// A tab a link opened closes once its page has sent you on to an app,
    /// a meeting's or a sign-in's (see LeftoverTabs.swift). Off unless asked for.
    @Published var closesLeftoverTabs: Bool {
        didSet { store.set(closesLeftoverTabs, forKey: "tabs.closeAfterApp") }
    }
    /// A blank tab shows the sites of the bookmark folder called Home
    /// (HomeGrid.swift). On unless turned off.
    @Published var homeGrid: Bool {
        didSet { store.set(homeGrid, forKey: "home.grid") }
    }
    /// A blank tab's site tiles, with icons, editable there (HomeTiles.swift).
    /// Off unless asked for.
    @Published var homeTiles: Bool {
        didSet { store.set(homeTiles, forKey: "home.tiles") }
    }
    /// ⌘Z reopens the tab just closed, as in Safari, while closing it is
    /// still the last thing done (Browser.lastClose). On unless turned off.
    @Published var undoReopensTab: Bool {
        didSet { store.set(undoReopensTab, forKey: "tabs.undoReopens") }
    }
    /// ⌃Tab shows a link opened behind the page right after the page, so a
    /// quick ⌃Tab goes to it; off, the tab left last keeps that place and
    /// the link comes next (see TabSwitcher.ordered). Off unless asked for.
    @Published var switcherBehindFirst: Bool {
        didSet { store.set(switcherBehindFirst, forKey: "tabs.switcherBehindFirst") }
    }
    /// The ⌃Tab switcher leaves out pinned tabs, showing only regular open
    /// tabs (see Browser.switcherRow). Off unless asked for (#1110).
    @Published var switcherLeavesOutPins: Bool {
        didSet { store.set(switcherLeavesOutPins, forKey: "tabs.switcherLeavesOutPins") }
    }
    /// Next Tab, Previous Tab and ⌘1–9 count all pins unless asked otherwise.
    @Published var tabKeyPins: TabKeyPins {
        didSet { store.set(tabKeyPins.rawValue, forKey: TabKeyPins.key) }
    }
    /// Private tabs in a window of their own, one for each profile (see
    /// Browsers.privateWindow). Off: in the window they were asked for in.
    @Published var privateTabsInSeparateWindow: Bool {
        didSet { store.set(privateTabsInSeparateWindow, forKey: "tabs.privateWindow") }
    }
    /// ⌘T, the + button and ⌘N open private tabs, as Safari's New windows
    /// open with a private window (#1889). Off unless asked for.
    @Published var newTabsArePrivate: Bool {
        didSet { store.set(newTabsArePrivate, forKey: "tabs.newPrivate") }
    }
    /// ⌘T opens another new tab even with an empty one open, as Safari's
    /// does, instead of going to that one (#1945; idea 1638). Off unless
    /// asked for.
    @Published var newTabEveryTime: Bool {
        didSet { store.set(newTabEveryTime, forKey: "tabs.newEveryTime") }
    }
    /// With After current, ⌘T's new tab goes right after the tab you're
    /// on too, as a ⌘-clicked link does (see Browser.placeForNewTab). Off
    /// unless asked for: ⌘T's tab goes at the end.
    @Published var newTabAfterCurrent: Bool {
        didSet { store.set(newTabAfterCurrent, forKey: "tabs.newAfterCurrent") }
    }
    @Published var groupsCommandLinks: Bool {
        didSet { store.set(groupsCommandLinks, forKey: "tabs.groupCommandLinks") }
    }
    /// Where a new tab goes in the row. Next unless asked for.
    @Published var newTabPlace: NewTabPlace {
        didSet { store.set(newTabPlace.rawValue, forKey: "tabs.newPlace") }
    }
    /// With After current, a page a link opens in front goes right after
    /// the page it came from, as a ⌘-click's does, rather than to the end
    /// of the row (see Browser.frontLinksBeside). On unless turned off.
    @Published var frontLinksBeside: Bool {
        didSet { store.set(frontLinksBeside, forKey: "tabs.frontBeside") }
    }
    /// A swipe back from the page a link opened a tab on closes the tab and
    /// goes back to the one viewed before it, as a small window's does (see
    /// Browser.armSwipeClose). On unless turned off: some use back on a
    /// fresh tab to mean nothing at all, and turn it off.
    @Published var swipeBackCloses: Bool {
        didSet { store.set(swipeBackCloses, forKey: "tabs.swipeBackCloses") }
    }
    /// Every window of a profile lists the same open tabs in each space, as
    /// it lists the same pins: opened, closed, moved, grouped or renamed in
    /// one, so in the others (see Twins.swift). Off unless asked for.
    @Published var mirrorsTabs: Bool {
        didSet { store.set(mirrorsTabs, forKey: "tabs.mirror") }
    }
    /// A tab every window lists, or a pin, is one page, not one in each:
    /// picked in a window, its page goes there from the window that had it
    /// (see Twins.takeLivePage). Off unless asked for.
    @Published var movesLivePages: Bool {
        didSet { store.set(movesLivePages, forKey: "tabs.livePages") }
    }
    /// What a launch opens on, as Settings › When Search opens offers it:
    /// read from and written to start.fresh alone, so a choice made with
    /// the old switch stands, and the launch (App, SessionCookies), which
    /// reads that key, follows the picker.
    enum StartupMode: String, CaseIterable {
        case continueLast = "continue"
        case newTab = "newTab"

        init(fresh: Bool) { self = fresh ? .newTab : .continueLast }
        var fresh: Bool { self == .newTab }
    }
    /// Each launch starts with a fresh window: the pins stay, last time's
    /// other tabs don't come back (see Session.startFresh). Off unless
    /// asked for (#406).
    @Published var startsFresh: Bool {
        didSet { store.set(startsFresh, forKey: Preferences.freshKey) }
    }
    nonisolated static let freshKey = "start.fresh"
    var startupMode: StartupMode {
        get { StartupMode(fresh: startsFresh) }
        set { startsFresh = newValue.fresh }
    }
    /// Ask before the Quit menu or ⌘Q closes the app. Off unless asked for.
    @Published var confirmsQuit: Bool {
        didSet { store.set(confirmsQuit, forKey: Preferences.confirmQuitKey) }
    }
    nonisolated static let confirmQuitKey = "quit.confirm"
    @Published var localMarkdown: Bool {
        didSet { store.set(localMarkdown, forKey: "markdown.local") }
    }
    @Published var findCenters: Bool {
        didSet { store.set(findCenters, forKey: Preferences.findCenterKey) }
    }
    nonisolated static let findCenterKey = "find.center"
    /// Search a site from the address field: the start of its name, then
    /// Tab (see SiteSearch.swift).
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var searchesSites = true
    /// Suggestions from the search engine under the address field, as you
    /// type (see EngineSuggest.swift). Off unless asked for: what is typed
    /// is sent to the engine while it is typed.
    @Published var engineSuggests: Bool {
        didSet { store.set(engineSuggests, forKey: "search.suggest") }
    }
    /// Numbers beside tabs while Command is held. Off unless asked for.
    @Published var showsTabShortcuts: Bool {
        didSet { store.set(showsTabShortcuts, forKey: "tabs.shortcuts") }
    }
    /// Copy Address uses the tab selection when it contains several addresses.
    /// Off unless asked for.
    @Published var copiesSelectedTabAddresses: Bool {
        didSet { store.set(copiesSelectedTabAddresses, forKey: "tabs.copySelectedAddresses") }
    }
    @Published var showsPullRequestStatus: Bool {
        didSet { store.set(showsPullRequestStatus, forKey: "tabs.pullRequestStatus") }
    }
    /// A tab's page process shown in place of its title once the pointer has
    /// rested on the tab (Settings › Tabs › Memory). Off unless turned on.
    @Published var showsTabMemory: Bool {
        didSet { store.set(showsTabMemory, forKey: "tabs.memory") }
    }
    @Published var showsReading: Bool {
        didSet { store.set(showsReading, forKey: "tabs.reading") }
    }
    /// The count a page puts at the front of its title — "(3) WhatsApp" —
    /// as a badge on its pin, which shows no title (UnreadBadge). On unless
    /// turned off.
    @Published var showsPinCounts: Bool {
        didSet { store.set(showsPinCounts, forKey: "tabs.pinCounts") }
    }
    /// A site on this Mac (localhost, 127.0.0.1, .test…) in Developer Mode
    /// by itself (DevMode.swift). On unless turned off: nobody without a
    /// local server ever sees it.
    @Published var developerLocal: Bool {
        didSet { store.set(developerLocal, forKey: DevMode.localKey) }
    }
    /// A card with a picture of a pin's page, and what it says is waiting,
    /// when the pointer rests on the pin (PinPreview.swift). On unless
    /// turned off.
    @Published var pinPreviews: Bool {
        didSet { store.set(pinPreviews, forKey: "pins.preview") }
    }
    /// The Mac's screenshots listed in Downloads as they are taken
    /// (Screenshots.swift). Off unless turned on: it reads a folder of yours.
    @Published var screenshotsInDownloads: Bool {
        didSet {
            store.set(screenshotsInDownloads, forKey: Screenshots.key)
            Screenshots.shared.watch(screenshotsInDownloads)
        }
    }
    /// Tab titles in full ink (black or white) instead of the soft greys
    /// used for tabs that aren't the one you're on. Off unless asked for.
    @Published var highContrastText: Bool {
        didSet { store.set(highContrastText, forKey: "tabs.highContrast") }
    }
    /// The tab you're on says where its page is, at rest, without a click:
    /// its site, from the address on screen (see AtRest.swift). On unless
    /// turned off.
    @Published var showsAddress: Bool {
        didSet { store.set(showsAddress, forKey: "tabs.address") }
    }
    /// A click on the tab you're on opens its address to edit and nothing
    /// else: no site card under it. Site Information… in the tab's menu
    /// still shows the card. Off unless turned on (idea 951).
    @Published var tabClickAddressOnly: Bool {
        didSet { store.set(tabClickAddressOnly, forKey: "tabs.clickAddressOnly") }
    }
    /// With the address bar always shown, a click on the tab you're on
    /// leaves it as it is, its name in the row: the address is edited in
    /// the bar, or with ⌘L. Only while that bar is in sight, so the address
    /// is always one click away (see Browser.clickKeepsTabName). Off unless
    /// turned on (idea 1076).
    @Published var tabClickKeepsName: Bool {
        didSet { store.set(tabClickKeepsName, forKey: "tabs.clickKeepsName") }
    }
    @Published var tidiesTitles: Bool {
        didSet {
            store.set(tidiesTitles, forKey: "tabs.tidy")
            if tidiesTitles != oldValue { TidyTitles.turned(tidiesTitles) }
        }
    }
    /// A double-click on a tab renames it, as Rename in its menu does; a
    /// click on the tab you're on still opens its address. Not in the column
    /// of icons, which has no title to type over (see
    /// Browser.clickedTabOnScreen). Off unless turned on.
    @Published var tabClickRenames: Bool {
        didSet { store.set(tabClickRenames, forKey: "tabs.clickRenames") }
    }
    /// A tab dragged out to a window of its own, or Move to New Window,
    /// opens a window that leaves its pins out, as in Arc (see
    /// Pinless.swift). Off unless turned on.
    @Published var tabsOutPinless: Bool {
        didSet { store.set(tabsOutPinless, forKey: "tabs.outPinless") }
    }
    /// A double-click on the empty space beside or below the tabs does what
    /// a title bar's does (System Settings › Desktop & Dock: zoom, minimise
    /// or nothing) instead of opening a new tab (idea 1447). Off unless
    /// turned on.
    @Published var tabRowDoubleClickLikeTitleBar: Bool {
        didSet { store.set(tabRowDoubleClickLikeTitleBar, forKey: "tabs.doubleClickTitleBar") }
    }
    /// Clear over the loose tabs leaves the one on screen at the first click
    /// and takes it at the second (#1976). Off unless turned on.
    @Published var clearKeepsFront: Bool {
        didSet { store.set(clearKeepsFront, forKey: "tabs.clearKeepsFront") }
    }
    /// The ad blocker. On unless turned off; there is nothing else to it.
    @Published var shielded: Bool {
        didSet { store.set(shielded, forKey: "shield") }
    }
    /// Settings › Privacy › Prevent cross-site tracking, turned off: WebKit's
    /// tracking prevention off, as Safari's same switch does (see
    /// Store.keepsSignIns). Off by default since 29 Nov 2026 (Drice): with it
    /// on, YouTube asked for consent on every visit and sites reached from a
    /// Google link lost their sign-in; a choice made before stands.
    @Published var keepsSignIns: Bool {
        didSet {
            store.set(keepsSignIns, forKey: "sites.keep")
            Store.keepsSignIns = keepsSignIns
        }
    }
    /// Global Privacy Control sent with every request (see Privacy.swift).
    /// On unless turned off.
    @Published var sendsPrivacySignal: Bool {
        didSet {
            store.set(sendsPrivacySignal, forKey: "privacy.gpc")
            PrivacySignal.on = sendsPrivacySignal
        }
    }
    /// http:// pages tried over HTTPS first (see Privacy.swift). On unless
    /// turned off.
    @Published var triesHTTPSFirst: Bool {
        didSet {
            store.set(triesHTTPSFirst, forKey: "privacy.httpsFirst")
            HTTPSFirst.on = triesHTTPSFirst
        }
    }
    /// Wi-Fi that wants a sign-in first (see CaptivePortal.swift): a bar at
    /// the foot of the window offers the login page. Off unless turned on;
    /// while off nothing runs and nothing is sent.
    @Published var detectsCaptivePortals: Bool {
        didSet {
            store.set(detectsCaptivePortals, forKey: "network.captivePortal")
            CaptivePortal.shared.setEnabled(detectsCaptivePortals)
        }
    }
    /// Ad-click IDs taken off links before the page loads (see
    /// Privacy.swift). On unless turned off.
    @Published var removesClickIDs: Bool {
        didSet {
            store.set(removesClickIDs, forKey: "privacy.clickIDs")
            ClickIDs.on = removesClickIDs
        }
    }
    /// Settings › Privacy › Clear browsing data on exit. Off unless turned on.
    @Published var clearOnExit: Bool {
        didSet { store.set(clearOnExit, forKey: "privacy.clearOnExit") }
    }
    /// Clears cookies and sign-ins on exit, except sites in clearOnExitKeepSites.
    @Published var clearOnExitCookies: Bool {
        didSet { store.set(clearOnExitCookies, forKey: "privacy.clearOnExit.cookies") }
    }
    /// Clears caches for all sites and site storage (localStorage, IndexedDB,
    /// service workers) for non-kept sites on exit.
    @Published var clearOnExitStorageAndCache: Bool {
        didSet { store.set(clearOnExitStorageAndCache, forKey: "privacy.clearOnExit.storageAndCache") }
    }
    /// Clears browsing history on exit, including kept sites.
    @Published var clearOnExitHistory: Bool {
        didSet { store.set(clearOnExitHistory, forKey: "privacy.clearOnExit.history") }
    }
    /// Clears saved site permissions on exit, except sites in clearOnExitKeepSites.
    @Published var clearOnExitPermissions: Bool {
        didSet { store.set(clearOnExitPermissions, forKey: "privacy.clearOnExit.permissions") }
    }
    /// Multiline list of sites to keep when clearing browsing data on exit.
    @Published var clearOnExitKeepSites: String {
        didSet { store.set(clearOnExitKeepSites, forKey: "privacy.clearOnExit.keepSites") }
    }
    /// Whether sites may ask for a passkey here. Off sends them to the
    /// password instead — the only thing that works in a build without
    /// Apple's browser entitlement.
    @Published var passkeys: Bool {
        didSet { store.set(passkeys, forKey: "passkeys") }
    }
    /// Whether this build can actually do them: signed with the entitlement,
    /// its profile embedded. Fixed for the life of the process.
    let passkeysPossible: Bool

    /// Asked of the running process's own signature, which is the only thing
    /// that decides it — a profile file in the bundle proves nothing on its
    /// own, and an ad-hoc build has neither.
    static var entitledToPasskeys: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(
            task, "com.apple.developer.web-browser.public-key-credential" as CFString, nil
        )
        return (value as? Bool) == true
    }
    @Published var downloads: URL {
        didSet { store.set(downloads.path, forKey: "downloads") }
    }
    @Published var asksWhereToSave: Bool {
        didSet {
            store.set(asksWhereToSave, forKey: "downloads.ask")
            if !asksWhereToSave { downloadChoices.removeAll() }
        }
    }
    @Published var remembersDownloadFolder: Bool {
        didSet {
            store.set(remembersDownloadFolder, forKey: "downloads.rememberFolder")
            if !remembersDownloadFolder { downloadChoices.removeAll() }
        }
    }

    /// Only for this run. A new Save to folder takes precedence over an old pick.
    struct DownloadScope: Hashable {
        let profile: UUID
        let space: UUID?
    }
    private var downloadChoices: [DownloadScope: (base: URL, folder: URL)] = [:]

    func downloadPanelFolder(for scope: DownloadScope?, defaultFolder: URL) -> URL {
        guard asksWhereToSave, remembersDownloadFolder, let scope,
              let choice = downloadChoices[scope] else { return defaultFolder }
        var directory: ObjCBool = false
        guard choice.base == defaultFolder,
              FileManager.default.fileExists(atPath: choice.folder.path, isDirectory: &directory),
              directory.boolValue else {
            downloadChoices[scope] = nil
            return defaultFolder
        }
        return choice.folder
    }

    func rememberDownload(_ file: URL, for scope: DownloadScope?, defaultFolder: URL) {
        guard asksWhereToSave, remembersDownloadFolder, let scope else { return }
        downloadChoices[scope] = (defaultFolder, file.deletingLastPathComponent())
    }
    /// Ask before downloading a file again (idea 512): one still coming
    /// in is shown in Downloads instead, one already here is asked about.
    @Published var warnsDownloadingTwice: Bool {
        didSet { store.set(warnsDownloadingTwice, forKey: "downloads.twice") }
    }
    /// Offer to keep a password the first time a site sees it.
    @Published var savesPasswords: Bool {
        didSet { store.set(savesPasswords, forKey: "passwords.save") }
    }
    /// Offer a strong password on sign-up and password change forms.
    @Published var generatesPasswords: Bool {
        didSet { store.set(generatesPasswords, forKey: "passwords.generate") }
    }
    /// Put a kept name and password into a sign-in as soon as one appears.
    @Published var fillsPasswords: Bool {
        didSet { store.set(fillsPasswords, forKey: "passwords.fill") }
    }
    /// Mark the focused verification field so macOS can suggest a code from
    /// Messages there (#2409). Off unless turned on.
    @Published var offersMessageCodes: Bool {
        didSet { store.set(offersMessageCodes, forKey: "passwords.messages") }
    }
    /// Touch ID, or the Mac's password, before one of Search's own kept
    /// passwords goes into a page (Vault.FillProof, idea 993). Off unless
    /// turned on.
    @Published var asksBeforeFilling: Bool {
        didSet {
            store.set(asksBeforeFilling, forKey: "passwords.fill.prove")
            Vault.FillProof.forget()
        }
    }
    /// Your card in Contacts under the boxes for your name, email, phone and
    /// address (MeCard). Off unless turned on, which is when macOS asks.
    @Published var fillsContacts: Bool {
        didSet {
            store.set(fillsContacts, forKey: "contacts.fill")
            FormRelay.contacts = fillsContacts
        }
    }
    /// Cards and addresses saved in Search, under a checkout's boxes
    /// (Cards.swift, #2013). Off unless turned on.
    @Published var fillsCards: Bool {
        didSet {
            store.set(fillsCards, forKey: "cards.fill")
            FormRelay.cards = fillsCards
            if !fillsCards { CardProof.forget() }
        }
    }
    /// Accounts from the Mac's Passwords app under the sign-in box too, by
    /// Apple's helper for its Chrome extension (ApplePasswords.swift). Off
    /// unless turned on: unofficial, and it pairs with a code.
    @Published var applePasswords: Bool {
        didSet { store.set(applePasswords, forKey: "passwords.apple") }
    }
    @Published var savesToApplePasswords: Bool {
        didSet { store.set(savesToApplePasswords, forKey: "passwords.apple.save") }
    }
    /// The pairing with Apple Passwords outlives Search's quits (#1515):
    /// a keeper of Search's own holds Apple's helper until you disconnect,
    /// turn Apple Passwords off, or the Mac restarts (AppleKeeper.swift), so
    /// a relaunch asks for no code. Off unless chosen: no keeper, no second
    /// process, the pairing ends with Search.
    @Published var appleStaysConnected: Bool {
        didSet { store.set(appleStaysConnected, forKey: "passwords.apple.keep") }
    }
    /// The first launch has been walked through. Until then the welcome
    /// stands over the window.
    @Published var welcomed: Bool {
        didSet { store.set(welcomed, forKey: "welcomed") }
    }
    /// macOS's own autocorrect, inside web pages: the little "Not ×" that
    /// capitalises what you meant to leave lower-case. As the Mac has it
    /// (System Settings › Keyboard › Correct spelling automatically) until
    /// the switch here is used.
    @Published var autocorrect: Bool {
        didSet {
            store.set(autocorrect, forKey: "autocorrect")
            // Every page, open and to come: WebKit's one switch for them all.
            Preferences.switchWebKit(autocorrect: autocorrect)
        }
    }
    /// macOS's inline predictive text: the grey rest of a word or phrase
    /// offered at the caret as you type, taken with Tab. WebKit shows it in
    /// every text field of every page whenever the Mac's setting is on
    /// (System Settings › Keyboard › Text Input › Show inline predictive
    /// text, on unless turned off), whatever autocorrect says; Chrome and
    /// Arc never show it. Follows the Mac's setting until switched in Edit ›
    /// Spelling and Grammar, which then counts over the Mac's setting, for
    /// pages and Search's own fields alike.
    @Published var inlinePredictions: Bool {
        didSet {
            store.set(inlinePredictions, forKey: "inlinePredictions")
            Preferences.tellWebKit(inlinePredictions: inlinePredictions)
        }
    }
    /// How big every site is drawn until it has been zoomed on its own.
    @Published var pageZoom: Double {
        didSet { store.set(pageZoom, forKey: "pageZoom") }
    }
    /// View › Actual Size goes to that zoom, as in Safari; away from 100%
    /// its title says where (#1210).
    var actualSizeTitle: String {
        let percent = Int((pageZoom * 100).rounded())
        return percent == 100 ? "Actual Size" : "Actual Size (\(percent)%)"
    }
    /// The stops the setting steps through — every 5%, from as small as
    /// anyone reads to as big as a page is worth.
    static let zooms: [Double] = stride(from: 50, through: 300, by: 5).map { Double($0) / 100 }

    /// Pages with no dark look of their own darkened while the frame is
    /// dark (see Dusk.swift). Off unless asked for.
    @Published var darkensPages: Bool {
        didSet {
            store.set(darkensPages, forKey: "pages.dusk")
            Dusk.shared.on = darkensPages
        }
    }

    /// Capture… in the View menu (see Snap.swift). On unless turned off.
    @Published var capturesPages: Bool {
        didSet { store.set(capturesPages, forKey: "pages.capture") }
    }

    /// Capture… only copies the picture, with no PNG left in the downloads
    /// folder (idea 1250). Off unless asked for: by default it does both.
    @Published var copiesCapturesOnly: Bool {
        didSet { store.set(copiesCapturesOnly, forKey: "pages.capture.copyOnly") }
    }
    /// Hide Elements moves and resizes too: a drag on what is outlined, or
    /// on its right or bottom edge (see Veiling.picker). Off unless turned
    /// on; off, a press hides at once, as it always has.
    @Published var hidingShapes: Bool {
        didSet { store.set(hidingShapes, forKey: "hiding.shapes") }
    }

    /// Your own style for a site, Edit Site Style… in the View menu (see
    /// SiteStyles.swift). On unless turned off; off, the styles are kept.
    @Published var sitesStyles: Bool {
        didSet {
            store.set(sitesStyles, forKey: "sites.styles")
            SiteStyles.shared.on = sitesStyles
        }
    }

    /// Your own page scripts from `Store.folder/Scripts` (see UserScripts.swift).
    /// Off unless turned on; off, nothing is read or injected.
    @Published var userScripts: Bool {
        didSet {
            store.set(userScripts, forKey: "sites.scripts")
            UserScripts.shared.on = userScripts
        }
    }

    /// Chrome's colors on the Web Inspector (see Inspector.swift). Off
    /// unless asked for, so the inspector stays as it comes.
    @Published var inspectorChrome: Bool {
        didSet {
            store.set(inspectorChrome, forKey: "inspector.chrome")
            guard inspectorChrome != oldValue else { return }
            Browser.coatOpenInspectors()
        }
    }

    /// The Web Inspector stays dark while Search is light. Off, it follows
    /// Appearance. Off unless asked for.
    @Published var inspectorDark: Bool {
        didSet {
            store.set(inspectorDark, forKey: "inspector.dark")
            guard inspectorDark != oldValue else { return }
            Browser.coatOpenInspectors()
        }
    }

    /// A click of the wheel scrolls the page as on Windows (see AutoScroll.swift).
    /// Off unless asked for.
    @Published var autoScroll: Bool {
        didSet {
            store.set(autoScroll, forKey: "autoscroll")
            AutoScroll.on = autoScroll
        }
    }
    /// Space and ← → play, pause and seek a clicked video showing the
    /// browser's controls (see VideoKeys.swift). On unless turned off.
    @Published var videoKeys: Bool {
        didSet {
            store.set(videoKeys, forKey: "video.keys")
            VideoKeys.on = videoKeys
        }
    }
    /// Google Meet's own little window, as Chrome shows it, when you go to
    /// another tab during a call (see MeetPiP.swift). On unless turned off.
    @Published var meetPiP: Bool {
        didSet {
            store.set(meetPiP, forKey: "meet.pip")
            MeetPiP.on = meetPiP
        }
    }
    /// A mouse wheel's notches glide instead of jumping (see WheelGlide.swift).
    /// Off unless turned on.
    @Published var wheelGlides: Bool {
        didSet {
            store.set(wheelGlides, forKey: "wheel.smooth")
            WheelGlide.on = wheelGlides
        }
    }
    /// Pages bounce at their top and bottom, as in Safari, rather than stop
    /// there (see Swipe.calm). Off unless asked for. Its switch was out of
    /// Settings from 27 Nov 2026 to 24 Dec: a line kept from before stands.
    @Published var bounces: Bool {
        didSet {
            store.set(bounces, forKey: "pages.bounce")
            Swipe.bounces = bounces
        }
    }
    /// Pages draw at 120 frames a second on a screen that can (see FrameRate.swift).
    /// Never unless chosen otherwise, as in Safari. (On power was the default
    /// from 24 Oct 2026; busy pages such as YouTube's home stuttered on it,
    /// #1205, #1685.)
    @Published var fastPages: FastPages {
        didSet {
            store.set(fastPages.rawValue, forKey: "pages.120.mode")
            FrameRate.mode = fastPages
        }
    }
    /// Springs become a short ease-out in Low Power Mode (see Motion.light),
    /// and idle tabs sleep after Sooner's ten minutes at most (see
    /// Motion.savingPower). On unless turned off, and even then nothing
    /// changes until the Mac is asked to save power.
    @Published var lightMotion: Bool {
        didSet { store.set(lightMotion, forKey: Motion.lightKey) }
    }
    /// Every transition immediate, whatever the Mac's Reduce Motion says
    /// (see Motion.instant). Off unless turned on.
    @Published var instantMotion: Bool {
        didSet {
            store.set(instantMotion, forKey: Motion.instantKey)
            Motion.instant = instantMotion
        }
    }
    /// A new download's file arcs from the click into the downloads button,
    /// and a check shows in the button once it is in (DownloadFlight.swift).
    /// Off unless turned on; Reduce Motion skips both.
    @Published var animatesDownloads: Bool {
        didSet { store.set(animatesDownloads, forKey: "motion.downloads") }
    }
    /// A snappier spring when changing space by click or shortcut (SwipeGlide,
    /// #2216). Off unless turned on; trackpad swipes keep the default spring.
    @Published var snappySpaces: Bool {
        didSet {
            store.set(snappySpaces, forKey: SwipeGlide.snappyKey)
            SwipeGlide.snappy = snappySpaces
        }
    }
    /// The modifier chosen in Settings › Shortcuts; Shift-click by default.
    @Published var peekClick: PeekClick {
        didSet { store.set(peekClick.rawValue, forKey: "links.peekClick") }
    }
    /// Open a clicked link over the page (see Peek.swift). On unless turned off.
    @Published var peeksLinks: Bool {
        didSet { store.set(peeksLinks, forKey: "links.peek") }
    }
    /// A peek stays with the tab it was opened from: another tab hides it,
    /// and coming back shows it (see Browser.peekInFront). Its page stays
    /// loaded while hidden, its video and sound paused (Browser.followPeek).
    /// A change to how a peek goes away, so off unless asked for. On, each
    /// tab keeps its own peek stack (Peek.swift, parkedPeeks).
    @Published var peekStays: Bool {
        didSet { store.set(peekStays, forKey: "links.peek.stays") }
    }
    /// The button beside a peek's other buttons that lays every peek in the
    /// window out as cards, like Mission Control (PeekMission.swift). Off
    /// unless turned on; Settings › Keyboard & Mouse › Peek and Split View.
    @Published var peekMissionControl: Bool {
        didSet { store.set(peekMissionControl, forKey: "links.peek.mission") }
    }
    /// ⌥-click on a link opens it in Split View, as its menu's Open Link in
    /// Split View does (see Browser.openLinkBeside). Safari's ⌥-click
    /// downloads the link instead, so off unless asked for; off, a ⌥-click
    /// follows the link as before.
    @Published var optionClickSplits: Bool {
        didSet { store.set(optionClickSplits, forKey: "links.optionSplit") }
    }
    /// A small capsule over the page of a split under the pointer, with
    /// what the divider's menu and the Tabs menu already do to it: move it
    /// left or right, take it out of the split, close it (SplitControls.swift).
    /// Something more drawn over a page, so off unless asked for.
    @Published var splitControls: Bool {
        didSet { store.set(splitControls, forKey: "split.controls") }
    }
    @Published var singleKeyNavigation: Bool {
        didSet { store.set(singleKeyNavigation, forKey: "keys.singleNavigation") }
    }
    /// ⌫ goes back a page and ⇧⌫ forward, as Safari once had it: only when
    /// no field or editable text has the keys and nothing else is held,
    /// which WebKit decides (see Web.backspace). Off unless asked for, as
    /// in Safari (#1161; idea 1120).
    @Published var backspaceGoesBack: Bool {
        didSet {
            store.set(backspaceGoesBack, forKey: Preferences.backspaceKey)
            Web.backspaceEverywhere()
        }
    }
    nonisolated static let backspaceKey = "keys.backspaceBack"
    /// Tab goes to each link on a page too, as Safari's "Press Tab to
    /// highlight each item on a webpage" does (see Web.tabLinks). Off, as in
    /// Safari: ⌥Tab reaches the links meanwhile (#2107).
    @Published var tabHighlightsLinks: Bool {
        didSet {
            store.set(tabHighlightsLinks, forKey: Preferences.tabLinksKey)
            Web.tabLinksEverywhere()
        }
    }
    nonisolated static let tabLinksKey = "keys.tabLinks"
    /// Escape stops a page still loading, once nothing else of Search's is
    /// up for it to put away, as in Safari (#1950; idea 1636). Off unless
    /// asked for.
    @Published var escapeStopsLoading: Bool {
        didSet { store.set(escapeStopsLoading, forKey: "keys.escapeStops") }
    }
    /// The trackpad's taps as a back or forward swipe arms, steps back and
    /// walks the history list (idea 1772). On unless turned off.
    @Published var swipeTaps: Bool {
        didSet {
            store.set(swipeTaps, forKey: "swipe.taps")
            PageView.swipeTaps = swipeTaps
        }
    }
    /// A paused tab keeps the Mac's media keys even after Search goes to the
    /// background, instead of handing them back after ten seconds (#1989).
    /// Off unless asked for.
    @Published var keepsMediaKeys: Bool {
        didSet {
            store.set(keepsMediaKeys, forKey: "media.keepKeys")
            if !keepsMediaKeys { MediaKeysKeeper.shared.settingChanged() }
        }
    }
    /// Pins as in Arc: a link from a pinned tab to another site opens in a
    /// peek, so the pin stays on its page (see Peek.swift), and ⌘W takes it
    /// back to the page it was pinned at. Half of "Pins keep their site"
    /// (Preferences.pinsKeepSite), on unless turned off.
    @Published var pinsPeek: Bool {
        didSet { store.set(pinsPeek, forKey: "pins.peek") }
    }
    /// Reading mode shows a site's own markdown copy of the page when it
    /// publishes one, and works the article out only when it doesn't (see
    /// Reader.twin). Off unless asked for.
    @Published var readsTwins: Bool {
        didSet { store.set(readsTwins, forKey: "reader.twins") }
    }
    /// Reading mode goes dark with the window, with a light/dark/window
    /// switch in its corner (see ReaderLook). On unless turned off; off, the
    /// article is white, as it always was.
    @Published var readerFollowsLook: Bool {
        didSet { store.set(readerFollowsLook, forKey: "reader.follows") }
    }
    /// A link from another app opens in a small window of its own (see
    /// Little.swift). On for a new install, off as it was for one from
    /// before (see settleLittleLinks).
    @Published var littleLinks: Bool {
        didSet { store.set(littleLinks, forKey: Preferences.littleKey) }
    }
    nonisolated static let littleKey = "links.little"

    /// Small windows for links became the default for new installs (Drice,
    /// 17 Nov 2026); an install from before keeps its links in the browser's
    /// window, as they always went, rather than finding them changed by an
    /// update. Settled once, the first time a build with this runs: no line
    /// yet, and a line from an earlier launch (the welcome walked through,
    /// a glyph chosen, or the passkey lines every launch has written since
    /// 1.0.1) means an install from before, which gets its old value, off,
    /// written down. A new one gets on, written down too, so the next launch
    /// (which finds those lines) doesn't take it for an old one. A choice
    /// already made stands. Before anything else in init writes a line.
    nonisolated static func settleLittleLinks(in store: UserDefaults) {
        guard store.object(forKey: littleKey) == nil else { return }
        let before = ["welcomed", "glyph", "passkeys.for", "passkeys.entitled"].contains { store.object(forKey: $0) != nil }
        store.set(!before, forKey: littleKey)
    }
    /// The webmail email links open in (see Webmail.swift). None unless
    /// asked for: the Mac's mail app, as before.
    @Published var webmail: Webmail {
        didSet { store.set(webmail.rawValue, forKey: "mail.webmail") }
    }
    /// A link from another app to a page already open in a tab goes to that
    /// tab instead of a new tab or a small window (see Links.little). Off
    /// unless asked for. The key is from when it worked only with small
    /// windows on, kept so a switch already turned on stays on.
    @Published var linksFindTabs: Bool {
        didSet { store.set(linksFindTabs, forKey: "links.little.tabs") }
    }
    /// Links to chosen sites open in their space (see SpaceRoutes.swift).
    /// Off unless asked for, and only with spaces on.
    @Published var sendsLinksToSpaces: Bool {
        didSet { store.set(sendsLinksToSpaces, forKey: SpaceRoutes.key) }
    }
    /// Bookmarks follow those rules too (Browser.sendBookmark). Off unless
    /// asked for: a bookmark opened in the space you are in, as it did.
    @Published var sendsBookmarksToSpaces: Bool {
        didSet { store.set(sendsBookmarksToSpaces, forKey: SpaceRoutes.bookmarksKey) }
    }
    /// Every space as a button of its own beside the bookmarks, centred at
    /// the column's foot, in place of the one dot and its menu (see
    /// SpaceButtons). Off unless asked for, and only with spaces on.
    @Published var spaceButtons: Bool {
        didSet { store.set(spaceButtons, forKey: Preferences.spaceButtonsKey) }
    }
    nonisolated static let spaceButtonsKey = "spaces.buttons"
    /// With a button per space, the spaces you aren't in as small dots
    /// in their colour; the one on screen keeps its icon (#1756). Off unless asked for.
    @Published var spaceDots: Bool {
        didSet { store.set(spaceDots, forKey: Preferences.spaceDotsKey) }
    }
    nonisolated static let spaceDotsKey = "spaces.dots"
    /// With a button per space, the + after the last that makes a new
    /// space (#2305). On unless turned off (#2318, #2319).
    @Published var spacePlus: Bool {
        didSet { store.set(spacePlus, forKey: Preferences.spacePlusKey) }
    }
    nonisolated static let spacePlusKey = "spaces.plus"
    /// With a button per space and profiles in one window, every profile's
    /// spaces in the row, profile by profile, as Arc's foot lists them all,
    /// rather than only those of the profile on screen (Browser.buttonSpaces).
    /// Off unless asked for.
    @Published var spaceButtonsEveryProfile: Bool {
        didSet { store.set(spaceButtonsEveryProfile, forKey: Preferences.spaceButtonsEveryProfileKey) }
    }
    nonisolated static let spaceButtonsEveryProfileKey = "spaces.buttons.everyProfile"
    /// The space's icon and name above the column's rows, as Arc heads its
    /// pinned tabs with the space's name. Off unless asked for, and only with
    /// spaces on.
    @Published var spaceHeading: Bool {
        didSet { store.set(spaceHeading, forKey: Preferences.spaceHeadingKey) }
    }
    nonisolated static let spaceHeadingKey = "spaces.heading"
    var showsSpaceHeading: Bool { spaceHeading && usesSpaces }
    /// Whether the heading beside a space's name folds its sidebar
    /// bookmarks and pins away (SpaceHeading). Off unless asked for: the
    /// chevron is kept out of the way until someone wants it.
    @Published var collapseSpacePins: Bool {
        didSet { store.set(collapseSpacePins, forKey: Preferences.collapseSpacePinsKey) }
    }
    nonisolated static let collapseSpacePinsKey = "spaces.collapse"
    var showsSpaceCollapse: Bool { collapseSpacePins && usesSpaces }
    /// Past the last space, go to the first instead of the New Space card
    /// (and before the first, to the last). Off unless asked for: today a
    /// swipe past the end still opens that card (idea 449, #2271).
    @Published var wrapSpaces: Bool {
        didSet { store.set(wrapSpaces, forKey: Preferences.wrapSpacesKey) }
    }
    nonisolated static let wrapSpacesKey = "spaces.wrap"
    /// Whether the space buttons stand in for the dot: asked for, with spaces on.
    var showsSpaceButtons: Bool { spaceButtons && usesSpaces }
    /// A button at the column's foot that lays every space's column out
    /// side by side beside it, and puts them away again (SpacesSpread.swift).
    /// Off unless asked for, and only with spaces on.
    @Published var spreadDoor: Bool {
        didSet { store.set(spreadDoor, forKey: Preferences.spreadDoorKey) }
    }
    nonisolated static let spreadDoorKey = "spaces.spread"
    var showsSpreadDoor: Bool { spreadDoor && usesSpaces }
    /// With the spaces out side by side, Bookmarks, Downloads, Settings,
    /// History and Archived Tabs shown beside the tray, in the panels' room, rather than in a tab
    /// (SpacesSpread.swift, #1958). Off unless asked for: it changes where
    /// ⌘, ⇧⌘J and the bookmarks list come up while the spaces are out.
    @Published var spreadPages: Bool {
        didSet { store.set(spreadPages, forKey: Preferences.spreadPagesKey) }
    }
    nonisolated static let spreadPagesKey = "spaces.spreadPages"
    /// Which site goes to which space, for that.
    @Published var spaceRoutes: [SpaceRoute] {
        didSet { store.set(spaceRoutes.map(\.plist), forKey: SpaceRoutes.rulesKey) }
    }
    /// The space a link from another app opens in when no rule names its
    /// site. Nil, as before, for the current space.
    @Published var spaceForOtherLinks: UUID? {
        didSet { store.set(spaceForOtherLinks?.uuidString, forKey: SpaceRoutes.otherKey) }
    }
    /// With links from other apps: ask which space each opens in, before it
    /// loads (see LinkChooser.swift). Off unless asked for.
    @Published var asksSpaceForLinks: Bool {
        didSet { store.set(asksSpaceForLinks, forKey: "links.ask") }
    }
    /// Where each site went last, newest first, for that panel to pick first.
    @Published var linkChoices: [LinkChooser.Choice] {
        didSet { store.set(linkChoices.map(\.plist), forKey: "links.ask.last") }
    }
    /// The downloads button always in the chrome, not only while something
    /// downloads (see Fetching.swift). Off unless asked for.
    @Published var alwaysShowsDownloads: Bool {
        didSet { store.set(alwaysShowsDownloads, forKey: "downloads.button") }
    }
    /// A download's Show in Finder, Resume and Remove as a folder, ▶
    /// and a red ✕, not words (see DownloadsPanel). Off unless asked for.
    @Published var downloadIcons: Bool {
        didSet { store.set(downloadIcons, forKey: "downloads.icons") }
    }
    @Published var showsDownloadSpeed: Bool {
        didSet { store.set(showsDownloadSpeed, forKey: "downloads.speed") }
    }
    /// ⌘1–9 always stay on the tab they go to: a pin's number pressed again
    /// on that pin does nothing, rather than going back to the tab before it
    /// (`pinNumberGoesBack`). Off unless turned on (#2604).
    @Published var tabNumberStays: Bool {
        didSet { store.set(tabNumberStays, forKey: "tabs.numberStays") }
    }
    /// Where Downloads opens, from its button, ⇧⌘J or the menu (see
    /// Browser.showDownloads). A tab unless asked for.
    @Published var downloadsOpening: DownloadsOpening {
        didSet { store.set(downloadsOpening.rawValue, forKey: "downloads.open") }
    }
    /// The bookmarks bar above the page (see BookmarksBar.swift). Off
    /// unless asked for.
    @Published var bookmarksBar: Bool {
        didSet { store.set(bookmarksBar, forKey: "bookmarks.bar") }
    }
    /// The bookmarks bar at the top of the column instead of above the page:
    /// a row for each of its bookmarks and folders, in every space, before
    /// the pinned rows. Off unless asked for; Settings › Appearance › Tabs.
    @Published var bookmarksInSidebar: Bool {
        didSet { store.set(bookmarksInSidebar, forKey: "bookmarks.side") }
    }
    /// A click on a bookmark in the sidebar goes to the tab already on it.
    /// Off unless asked for.
    @Published var sideBookmarksReuse: Bool {
        didSet { store.set(sideBookmarksReuse, forKey: "bookmarks.side.reuse") }
    }
    /// Where the bookmark button opens Bookmarks. Under it unless asked.
    @Published var bookmarksOpening: BookmarksOpening {
        didSet { store.set(bookmarksOpening.rawValue, forKey: "bookmarks.open") }
    }
    /// Where History opens (see Browser.showHistory). A tab unless asked for.
    @Published var historyOpening: HistoryOpening {
        didSet { store.set(historyOpening.rawValue, forKey: "history.open") }
    }
    /// The bookmarks bar above the page only while the tab on screen is a
    /// new one, as Chrome's and Edge's "Only on new tab" (idea 1082). Off
    /// unless asked for.
    @Published var bookmarksNewTabOnly: Bool {
        didSet { store.set(bookmarksNewTabOnly, forKey: "bookmarks.newTabOnly") }
    }
    /// Bookmark This Tab in a tab's right-click menu (Bookmark 3 Tabs… for
    /// several picked), and Bookmark This Page in the page's, beside ⇧⌘B.
    /// Off unless asked for.
    @Published var bookmarksFromMenu: Bool {
        didSet { store.set(bookmarksFromMenu, forKey: "bookmarks.fromMenu") }
    }
    /// Go to example.com in the page's right-click menu when the words
    /// selected are an address, or have one in them, as Safari, Chrome and
    /// Dia have it (GoToSelection.swift). On unless turned off.
    @Published var goToSelection: Bool {
        didSet { store.set(goToSelection, forKey: "menu.goToSelection") }
    }
    @Published var offersOtherBrowsers: Bool {
        didSet { store.set(offersOtherBrowsers, forKey: "menu.otherBrowsers") }
    }
    /// Whether the bookmarks bar is in the column now: the bar shown, asked
    /// for there, and the tabs down a side. With the bar hidden it is hidden
    /// in the column too (Show Bookmarks Bar still says where it is); with
    /// the tabs across the top it stays above the page, where it always was.
    var sideBookmarks: Bool { sidebar && bookmarksBar && bookmarksInSidebar }
    /// Every bookmark on the bar above the page as its icon alone, its name
    /// on hover, as Edge's "Show icons only" and Vivaldi's "Icon only" do
    /// (idea 980). Folders keep their names. Off unless asked for.
    @Published var bookmarksIconsOnly: Bool {
        didSet { store.set(bookmarksIconsOnly, forKey: "bookmarks.iconsOnly") }
    }
    /// Where a link goes, at the bottom of the page while the pointer is on
    /// it (see StatusLine.swift). On unless turned off.
    @Published var showsLinks: Bool {
        didSet {
            store.set(showsLinks, forKey: "links.show")
            HoveredLink.on = showsLinks
        }
    }
    /// A back or forward swipe held once armed shows the pages that way to
    /// pick from (see PageView.openList). On unless turned off.
    @Published var holdsHistory: Bool {
        didSet {
            store.set(holdsHistory, forKey: "swipe.history")
            PageView.holdsHistory = holdsHistory
        }
    }
    /// Two fingers flick the floating video to a corner (see Float.swift).
    /// On unless turned off.
    @Published var floatFlicks: Bool {
        didSet {
            store.set(floatFlicks, forKey: "float.flicks")
            Float.flicks = floatFlicks
        }
    }
    /// A button on the floating video tucks it into a corner (see Float.swift).
    /// On unless turned off.
    @Published var floatMinimizes: Bool {
        didSet {
            store.set(floatMinimizes, forKey: "float.minimize")
            Float.minimizes = floatMinimizes
        }
    }
    /// A video playing floats out when another app comes to the front, and
    /// back when Search does (see Browser.appLeft). Off unless asked for.
    @Published var floatsAway: Bool {
        didSet { store.set(floatsAway, forKey: "float.away") }
    }
    /// And when the page is scrolled past it, back once it is in sight again
    /// (see ScrolledPast.swift). Off unless asked for.
    @Published var floatsScrolled: Bool {
        didSet {
            store.set(floatsScrolled, forKey: ScrolledPast.key)
            NativePiP.allowEverywhere()
        }
    }
    /// Videos wait for a click instead of starting by themselves, as Safari's
    /// Never Auto-Play has it (see Web.configuration). Off unless asked for.
    @Published var waitsForPlay: Bool {
        didSet { store.set(waitsForPlay, forKey: Preferences.waitsKey) }
    }
    nonisolated static let waitsKey = "media.click"
    /// Every site plays its videos with sound, as Safari's Allow All
    /// Auto-Play has it; waitsForPlay wins. Off unless asked for. The two
    /// are Settings › Auto-play (see Preferences.autoplay).
    @Published var playsSound: Bool {
        didSet { store.set(playsSound, forKey: Preferences.soundKey) }
    }
    nonisolated static let soundKey = "media.sound"
    @Published var smoothSpeed: Bool {
        didSet { store.set(smoothSpeed, forKey: Preferences.smoothSpeedKey) }
    }
    nonisolated static let smoothSpeedKey = "video.smoothSpeed"
    /// Empty follows the Mac's preferred language.
    @Published var translateTarget: String {
        didSet { store.set(translateTarget, forKey: "translate.target") }
    }
    /// Pausing keeps the language choices. Existing Always Translate rules
    /// remain active until explicitly paused.
    @Published var automaticTranslation: Bool {
        didSet { store.set(automaticTranslation, forKey: "translate.automatic") }
    }
    /// Languages selected in Settings or from the translated sign.
    @Published var translateAlways: Set<String> {
        didSet { store.set(Array(translateAlways).sorted(), forKey: PageTranslator.alwaysKey) }
    }
    /// A video playing on a video site comes out into the floating window
    /// when you go to another tab (Browser.leaving). On, as it always was;
    /// the switch is for turning it off.
    @Published var floatsOnLeave: Bool {
        didSet { store.set(floatsOnLeave, forKey: "float.leave") }
    }
    /// Websites in the side panel (SidePanel.swift).
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var sitesInPanel = true
    /// Your own websites in View › Side Panel (PanelSites.Own, #2681).
    @Published var panelOwnSites: [PanelSites.Own] {
        didSet { store.set(panelOwnSites.map(\.plist), forKey: PanelSites.ownKey) }
    }
    /// The website last put in the side panel, for View › Side Panel.
    @Published var panelSite: String {
        didSet { store.set(panelSite, forKey: "panel.site") }
    }
    /// A website in the side panel is kept as it is when the panel closes,
    /// rather than starting over. Off unless chosen.
    @Published var keepsPanelSite: Bool {
        didSet {
            store.set(keepsPanelSite, forKey: "panel.keeps")
            if !keepsPanelSite { SidePanelPages.shared.forgetKept() }
        }
    }
    /// Where it was as the panel closed ("url"), and the profile and space
    /// it was in ("place").
    var panelLast: [String: String] {
        get { store.dictionary(forKey: "panel.last") as? [String: String] ?? [:] }
        set { store.set(newValue, forKey: "panel.last") }
    }
    /// Which window a floating video goes into: Search's own, as it always
    /// was, or macOS's picture in picture (see NativePiP.swift).
    @Published var floatStyle: FloatStyle {
        didSet {
            store.set(floatStyle.rawValue, forKey: "float.style")
            NativePiP.allowEverywhere()
        }
    }
    @Published var floatYouTubeSkipAd: Bool {
        didSet { store.set(floatYouTubeSkipAd, forKey: YouTubePiPSkip.key) }
    }
    /// Escape on a page filling the screen leaves only when pressed twice
    /// within two seconds, as in Arc; the first puts up a reminder (see
    /// FullScreenEscape). Off unless asked for: one press leaves, as in
    /// Safari.
    @Published var escapeTwice: Bool {
        didSet { store.set(escapeTwice, forKey: "fullscreen.escapeTwice") }
    }
    /// The window stays whole and in use on its own desktop while a page
    /// fills the screen on another, its other tabs in reach (see
    /// Browser.fillsHere). Off unless asked for: the window steps aside
    /// behind the video, as in Safari.
    @Published var keepsWindow: Bool {
        didSet {
            store.set(keepsWindow, forKey: "fullscreen.keepsWindow")
            if keepsWindow, fullScreenInWindow { fullScreenInWindow = false }
        }
    }
    @Published var fullScreenInWindow: Bool {
        didSet {
            store.set(fullScreenInWindow, forKey: InWindowFullScreen.key)
            if fullScreenInWindow, keepsWindow { keepsWindow = false }
            InWindowFullScreen.updatePages()
        }
    }
    /// A newer build is fetched, checked and put in place on its own, as it
    /// always was. Off, Search still looks every hour and says so, and waits
    /// for Install in Settings (see Updater.installsOnItsOwn).
    @Published var installsUpdates: Bool {
        didSet {
            store.set(installsUpdates, forKey: Updater.installKey)
            // Switched back on with one waiting: it goes in now.
            if installsUpdates { Updater.shared.install() }
        }
    }
    /// "Update ready" at the foot of the column, or a pill at the far end
    /// of the strip, while a newer build waits (UpdateNotice.swift). On
    /// unless switched off: it only shows when an update is really there.
    @Published var showsUpdateReady: Bool {
        didSet { store.set(showsUpdateReady, forKey: UpdateNotice.key) }
    }
    /// The build whose notice was put away (its × or Hide): hidden until a
    /// newer one is ready. 0 for none.
    @Published var updateHiddenBuild: Int {
        didSet { store.set(updateHiddenBuild, forKey: UpdateNotice.hiddenKey) }
    }
    /// Separate sets of tabs, each with its own sign-ins (see Spaces.swift).
    /// Off unless asked for.
    @Published var usesSpaces: Bool {
        didSet { store.set(usesSpaces, forKey: "spaces") }
    }
    /// ⌘1–⌘9 switch spaces and ⌃1–⌃9 pick tabs, as in Arc: the two swapped,
    /// while spaces are on (KeyCombo.spacesOnCommand). Off unless asked for.
    @Published var spacesOnCommand: Bool {
        didSet { store.set(spacesOnCommand, forKey: Preferences.spacesOnCommandKey) }
    }
    nonisolated static let spacesOnCommandKey = "spaces.commandNumbers"
    @Published var profileExtensions: Bool {
        didSet { store.set(profileExtensions, forKey: "profiles.extensions") }
    }

    /// Profiles in one window (see OneWindow.swift): a space of another
    /// profile, chosen, brings that profile's window into this one's place.
    /// Off unless asked for; turned off, the windows tucked away come out.
    @Published var profilesInOneWindow: Bool {
        didSet {
            store.set(profilesInOneWindow, forKey: "profiles.oneWindow")
            if oldValue, !profilesInOneWindow { Browsers.unmerge() }
        }
    }
    /// Named, collapsible sections in the sidebar.
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var usesTabGroups = true
    /// Arc's three tiers in the sidebar: the squares, pins kept as rows
    /// under them, and a line with Clear above the tabs that come and go
    /// (see Tab.listed). Off unless asked for.
    @Published var listsPins: Bool {
        didSet { store.set(listsPins, forKey: "pins.list") }
    }
    /// Calendars (their ids on this Mac) left out of the countdown: the ones
    /// chosen off, so a calendar added later counts. Not in reread() and not
    /// synced, as the ids are this Mac's.
    @Published var skippedMeetingCalendars: [String] {
        didSet {
            store.set(skippedMeetingCalendars, forKey: "pins.meetings.skip")
            MeetingClock.shared.skipped = Set(skippedMeetingCalendars)
        }
    }
    /// The next meeting from the Mac's Calendar on a pinned calendar site's
    /// square (Meetings.swift, #2711). Off unless turned on, which is when
    /// macOS asks; not in reread(), so a settings file can't skip the ask.
    @Published var showsMeetingCountdown: Bool {
        didSet {
            store.set(showsMeetingCountdown, forKey: "pins.meetings")
            MeetingClock.shared.run(showsMeetingCountdown)
        }
    }
    /// With Pinned rows on, the space's own pins (outside folders) draw as
    /// a bare tile grid under the squares, as Zen's Essentials do (#2529).
    /// Off unless turned on: today's tall rows stay.
    @Published var listedPinsTiles: Bool {
        didSet { store.set(listedPinsTiles, forKey: Preferences.listedPinsTilesKey) }
    }
    nonisolated static let listedPinsTilesKey = "pins.listedTiles"
    /// Folders among the pinned rows, as in Arc's pinned list (see
    /// PinFolders.swift): Arc's folders come in as folders of rows rather
    /// than as tab groups. Across the top their pins stay square.
    @Published var pinFolders: Bool {
        didSet { store.set(pinFolders, forKey: "pins.folders") }
    }
    /// A folded pin folder's own pages in a small list beside it, when the
    /// pointer rests on its heading (FolderPeek.swift). Off unless turned on.
    @Published var pinFolderPeek: Bool {
        didSet { store.set(pinFolderPeek, forKey: "pins.folderPeek") }
    }
    /// A folded pin folder keeps its own pins that are open listed under
    /// its heading, and those of the folders inside it, as Arc does, until ⌘W
    /// puts one away (Tab.keptInView,
    /// #1603). Off unless turned on: off, only the page in front shows there.
    @Published var folderKeepsOpen: Bool {
        didSet { store.set(folderKeepsOpen, forKey: "pins.folderKeepsOpen") }
    }
    /// With that on, only the pin used last in each folded folder stays, as
    /// Arc leaves it, rather than every open one (reported by email).
    @Published var folderKeepsLast: Bool {
        didSet { store.set(folderKeepsLast, forKey: "pins.folderKeepsLast") }
    }
    /// The two as the one choice Settings offers.
    var folderKeeps: FolderKeeps {
        get { !folderKeepsOpen ? .none : folderKeepsLast ? .last : .all }
        set {
            // Off leaves which pins as it was, for when it is back on.
            if newValue != .none { folderKeepsLast = newValue == .last }
            folderKeepsOpen = newValue != .none
        }
    }
    /// The card pins show on hover (pinPreviews) on every tab too: a row in
    /// the column, a tile in the column of icons, a page in a peek list.
    /// Off unless turned on: a card under the pointer on every tab is a
    /// change of look (#2057).
    @Published var tabPreviews: Bool {
        didSet { store.set(tabPreviews, forKey: "tabs.preview") }
    }
    /// A pin goes back to the page it was pinned at when it is closed with
    /// ⌘W and when Search opens again, as Arc's pins do, rather than keeping
    /// wherever it was taken since. The other half of "Pins keep their
    /// site", on unless turned off.
    @Published var pinsGoHome: Bool {
        didSet { store.set(pinsGoHome, forKey: "pins.home") }
    }
    /// ⌘-click on a pin opens a new tab at its address (or moves a wandered
    /// pin into the loose tabs), as in Arc. Off, ⌘-click adds the pin to the
    /// tab selection.
    @Published var pinCommandOpensTab: Bool {
        didSet { store.set(pinCommandOpensTab, forKey: "pins.commandNewTab") }
    }
    /// A plain click on a link in a pinned tab, loose or in a pin folder,
    /// opens the page in a new tab among the loose ones rather than in the
    /// pin (idea 1039). Only a click taking the pin to another page: a
    /// redirect, a form, a jump within the page and the site's own sign-in
    /// pages stay in the pin (see Browser.leavesPin). Off unless asked for.
    @Published var pinLinksOpenTabs: Bool {
        didSet { store.set(pinLinksOpenTabs, forKey: "pins.linksNewTab") }
    }
    /// Settings › Spaces & Pins › Advanced › Use the same tab across spaces: a
    /// pin every space shows keeps one page as you move between the spaces of a
    /// window that share sign-ins (see Browser.exchangePins). Off unless turned
    /// on.
    @Published var pinsSameTab: Bool {
        didSet { store.set(pinsSameTab, forKey: "pins.sameTab") }
    }
    /// A pinned row wears a cross rather than a minus, and the cross deletes
    /// the pin, as the tab menu's Delete does (idea 1453); a pin put down
    /// keeps its cross too. Off, the minus puts the pin down, as in Arc.
    @Published var pinCrossDeletes: Bool {
        didSet { store.set(pinCrossDeletes, forKey: "pins.crossDeletes") }
    }
    /// A pinned row away from the page it was pinned at wears a slash
    /// between its icon and its title, as Arc's pinned tabs do (SideRow).
    /// Off unless asked for: the row is as it was, its icon the way back.
    @Published var pinSlash: Bool {
        didSet { store.set(pinSlash, forKey: "pins.slash") }
    }
    /// The column's pinned squares don't dim while asleep, and the one you're
    /// on takes `Palette.ground` with a border in its icon's colours, as in Arc
    /// (see PinSquare). Off unless turned on.
    @Published var pinColours: Bool {
        didSet { store.set(pinColours, forKey: "pins.colours") }
    }
    /// A pin's ⌘ number pressed again, on that pin, goes back to the tab
    /// you were on before it.
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var pinNumberGoesBack = true
    /// Whether the pinned rows are drawn as rows: asked for, and with the
    /// tabs down the side. Across the top every pin is a square.
    var showsPinRows: Bool { listsPins && sidebar }
    /// Whether those rows (with no pin folders) draw as a bare tile grid.
    var showsListedPinTiles: Bool { listedPinsTiles && showsPinRows }
    @Published var horizontalPinFolders: Bool {
        didSet { store.set(horizontalPinFolders, forKey: "tabs.horizontalPinFolders") }
    }
    /// The column needs pinned rows to host folders. The top strip is opt-in.
    var showsPinFolders: Bool { pinFolders && (sidebar ? showsPinRows : horizontalPinFolders) }
    /// Pins every space shows above its own, as Arc's favourites sit above
    /// every space (see Pins.shared).
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var sharesPins = true
    /// Whether the shared pins are in the rows: asked for, and with Spaces
    /// on. Off, they wait in pins.json for the switch to come back.
    var showsSharedPins: Bool { sharesPins && usesSpaces }
    /// Whether a shared pin's page goes with you from space to space: asked
    /// for, and with shared pins in the rows to go with.
    var reusesSharedPins: Bool { pinsSameTab && showsSharedPins }
    /// The AI add-on: summaries of the page and questions about it (see
    /// AIAssist). Off unless asked for; nothing is sent until you ask.
    @Published var ai: Bool {
        didSet {
            // Never on in a build without it (AI.shipped); a test run's
            // bench may still turn it on to exercise the code.
            if ai, !AI.shipped, !Store.testing { ai = false; return }
            store.set(ai, forKey: "ai")
        }
    }
    /// Where its answers come from. None until you choose.
    @Published var aiProvider: AIProvider? {
        didSet { store.set(aiProvider?.rawValue, forKey: "ai.provider") }
    }
    /// The model asked for at each provider, where it isn't the default.
    @Published private(set) var aiModels: [String: String] {
        didSet { store.set(aiModels, forKey: "ai.models") }
    }

    func aiModel(for provider: AIProvider) -> String {
        let chosen = (aiModels[provider.rawValue] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return chosen.isEmpty ? provider.defaultModel : chosen
    }

    /// A model's name, and nothing that isn't one: no spaces, no key pasted
    /// into the wrong field (which would go out in a request).
    func setAIModel(_ model: String, for provider: AIProvider) {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikeKey = ["sk-", "AIza", "AQ.", "gsk_", "hf_"].contains { name.hasPrefix($0) } || name.count > 100
        guard name.isEmpty || (!looksLikeKey && name.range(of: #"^[A-Za-z0-9._:/@\-]+$"#, options: .regularExpression) != nil)
        else { return }
        aiModels[provider.rawValue] = name
    }

    /// A thin line along the page's top while it loads, with the tabs in
    /// sight or folded away (idea 269, #1650). Off unless turned on (Drice,
    /// 27 Nov 2026): always on in 1.0.22 it appeared by itself and could not
    /// be turned off. Read with `bool`, so only a stored true, the switch
    /// turned on by hand, counts; nothing else can turn it on.
    @Published var showsLoadingLine: Bool {
        didSet { store.set(showsLoadingLine, forKey: "fold.loadingLine") }
    }
    /// Two pages share one place in the tab row.
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var splitView = true
    /// A tab carried down the column and held over the middle of another
    /// tab pairs the two in Split View when let go (see TabMerge), as Arc's
    /// do. It changes how a carried tab passes the others
    /// (Carried.slot(pointer:)); on unless turned off (it was off unless
    /// asked for, PR 1497 review, and a tab dropped on a tab did nothing).
    @Published var splitsOnDrop: Bool {
        didSet { store.set(splitsOnDrop, forKey: "tabs.dropOnto") }
    }
    /// A split in the column as one line, its pages side by side, rather
    /// than a line for each page. Only with splitsOnDrop on, and off unless
    /// asked for as well: it changes how every split in the column looks.
    @Published var splitsSideBySide: Bool {
        didSet { store.set(splitsSideBySide, forKey: "tabs.splitRow") }
    }
    /// What the column goes by: a tab dropped onto a tab splits them.
    var dropsOntoTabs: Bool { splitView && splitsOnDrop }
    /// What the column goes by: a split is one line, side by side.
    var splitsInOneLine: Bool { dropsOntoTabs && splitsSideBySide }
    /// ⌃W, ⌃R, ⌃M and ⌃O on the ⌃Tab switcher's card picked, with the keys
    /// listed under the tabs (see TabSwitcher.Action).
    /// Always on since the Settings rework (Drice, 24 Oct 2026): it only
    /// adds a command, so there is no switch. Still a property, for the
    /// code that asks and the tests that turn it off; never written.
    @Published var switcherKeys = true
    /// The page in front offered to your iPhone, iPad and other Macs
    /// through Handoff (see Handoff.swift). On for a new install once the
    /// welcome is left, where its switch is in sight; off for an install
    /// from before until asked for (SyncDefault.swift): its address leaves
    /// this Mac, if only for your own devices.
    @Published var handoff: Bool {
        didSet { store.set(handoff, forKey: "handoff") }
    }
    /// The note after an update (WhatsNew.swift): on unless turned off, from
    /// the card's own "Don't show this after updates" or Settings.
    nonisolated static let updateNoteKey = "whatsnew.note"
    @Published var updateNote: Bool {
        didSet { store.set(updateNote, forKey: Self.updateNoteKey) }
    }
    /// "settings", "new tab" and the like, typed alone in the address field,
    /// reach that part of the app instead of asking a search engine for the
    /// word; part of one is offered (see AddressCommands.swift). On unless
    /// turned off.
    @Published var commandBar: Bool {
        didSet { store.set(commandBar, forKey: "commandbar") }
    }
    /// ⌘T raises the field over the page you are on, as in Arc, and a tab is
    /// only made once Return sends it somewhere. Escape, ⌘W or a click
    /// outside puts the field away and leaves you where you were. Off unless
    /// asked for.
    @Published var floatingNewTab: Bool {
        didSet { store.set(floatingNewTab, forKey: "newtab.floating") }
    }
    /// The field raised over a page (⌘T floating, ⌘L) centred on the whole
    /// window and nearer the top, as Arc and Zen have it, rather than on
    /// the page beside the column (idea 753). Off unless asked for.
    @Published var fieldOnWindow: Bool {
        didSet { store.set(fieldOnWindow, forKey: "field.window") }
    }
    /// An empty tab's field higher up the window, where The field in the
    /// middle of the window puts ⌘L's, rather than a little above the
    /// middle: a picture behind new tabs (Settings › Themes) keeps its
    /// middle in sight, faces and all (#1442, idea 1003). Off unless asked for.
    @Published var newTabFieldHigh: Bool {
        didSet { store.set(newTabFieldHigh, forKey: "newtab.high") }
    }
    /// The page behind ⌘T's and ⌘L's field covered whole, rather than
    /// dimmed and still showing through: for whoever finds it busy. A plain
    /// cover, nothing worked out from the page. Off unless asked for.
    @Published var fieldHidesPage: Bool {
        didSet { store.set(fieldHidesPage, forKey: "field.hidesPage") }
    }
    /// The address field from any app, as Spotlight's comes: a key of your
    /// own raises it over the app in front, and Return opens what was typed
    /// in Search (see Launcher.swift). Off unless asked for, and no key
    /// taken from the Mac until one is chosen (#783).
    @Published var launcher: Bool {
        didSet { store.set(launcher, forKey: "launcher.on") }
    }
    /// Return in that field opens the page in a small window of its own
    /// (Little.swift) over the app you're in, as Arc's ⌥⌘N opens Little Arc,
    /// rather than in Search's window. Off unless asked for.
    @Published var launcherLittle: Bool {
        didSet { store.set(launcherLittle, forKey: "launcher.little") }
    }
    /// The key brings the field up with a window of Search's in front too,
    /// rather than leaving the key to the page (#1970). Off unless asked for.
    @Published var launcherInSearch: Bool {
        didSet { store.set(launcherInSearch, forKey: "launcher.inSearch") }
    }
    /// The key it is on, chosen in Settings. None until then.
    @Published var launcherKey: LauncherKey? {
        didSet {
            if let launcherKey, let data = try? JSONEncoder().encode(launcherKey) {
                store.set(data, forKey: "launcher.key")
            } else {
                store.removeObject(forKey: "launcher.key")
            }
        }
    }
    /// The floating field lists the last few places from History before
    /// anything is typed (Browser.recentPlaces). Off unless asked for.
    @Published var recentInNewTab: Bool {
        didSet { store.set(recentInNewTab, forKey: "newtab.recent") }
    }
    /// The address field's list puts places from History first and your
    /// bookmarks after them (see Browser.placeOffers). Off unless asked for:
    /// bookmarks first is how the list has always been.
    @Published var bookmarksAfterHistory: Bool {
        didSet { store.set(bookmarksAfterHistory, forKey: "field.bookmarksAfter") }
    }
    /// ⌘ held alone over Search Tabs or the new tab field numbers its rows,
    /// and ⌘1–⌘9 take them in place of switching tabs. Off unless asked for.
    @Published var rowKeys: Bool {
        didSet { store.set(rowKeys, forKey: "field.rowKeys") }
    }
    /// The floating field finds your open tabs and pins as you type, above
    /// the places a new tab would go, and Return goes to the open one, as
    /// Arc's ⌘T does (Browser.tabOffers). Off unless asked for.
    @Published var arcTabPopup: Bool {
        didSet { store.set(arcTabPopup, forKey: "newtab.arc") }
    }
    /// Return in the address field goes to the row on top of its list, as
    /// Arc's command bar does, instead of searching for the words typed
    /// (Browser.pickTop, #1556). Off unless asked for.
    @Published var returnTakesTop: Bool {
        didSet { store.set(returnTakesTop, forKey: "field.top") }
    }

    init() {
        // First of all: whether this is a new install, before anything here
        // writes a line that would make it look like one from before.
        SyncDefault.settle(store, ranBefore: SidebarDefault.ranBefore(in: Store.folder))
        Preferences.settleLittleLinks(in: store)
        navigationLeft = store.bool(forKey: "toolbar.left")
        compactStrip = store.bool(forKey: "tabs.compact")
        // Carried over from when there were four ways of holding the browser
        // and this was one of them.
        // The Mac's own unless asked otherwise — a Mac in dark mode expects
        // a dark browser, pages included.
        let scripted = store.bool(forKey: "bench")
        let allowed = scripted && (Store.testing || Bench.Consent.given)
        bench = allowed
        if scripted, !allowed {
            benchRefused = true
            store.set(false, forKey: "bench")
        }
        let agentsAsked = store.bool(forKey: "agents")
        let agentsAllowed = agentsAsked && (Store.testing || Preferences.agentsMark.given)
        agents = agentsAllowed
        if agentsAsked, !agentsAllowed {
            agentsRefused = true
            store.set(false, forKey: "agents")
        }
        let setAddressAsked = store.bool(forKey: "scripting.setURL")
        let setAddressAllowed = setAddressAsked && (Store.testing || Preferences.scriptsSetAddressMark.given)
        scriptsSetAddress = setAddressAllowed
        if setAddressAsked, !setAddressAllowed { store.set(false, forKey: "scripting.setURL") }
        let chosen = store.string(forKey: "look").flatMap(Look.init) ?? .system
        look = chosen
        homeTheme = store.string(forKey: "home.theme").flatMap(HomeTheme.stored) ?? .off
        homeThemeImage = store.string(forKey: "home.theme.image")
        homeTuning = HomeTuning.read(store.string(forKey: "home.tuning")) ?? HomeTuning()
        homeThemeBehindSidebar = store.bool(forKey: "home.theme.behindSidebar")
        // Before the first window, and not deferred: the window that is about
        // to be made should be made in the right appearance. Through `shared`
        // rather than `NSApp`: on macOS 14 SwiftUI builds this before it has
        // made the application, and `NSApp` is still nil here.
        NSApplication.shared.appearance = chosen.appearance
        sidePanelWidth = min(max(CGFloat(store.object(forKey: "sidepanel.width") as? Double ?? 380),
                                 Preferences.sidePanelWidths.lowerBound), Preferences.sidePanelWidths.upperBound)
        SidebarDefault.settle(store, testing: Store.testing, ranBefore: SidebarDefault.ranBefore(in: Store.folder))
        sidebar = store.object(forKey: "sidebar") as? Bool
            ?? store.string(forKey: "manner").map { $0 == "side" }
            ?? SidebarDefault.fresh(testing: Store.testing)
        sidePosition = store.string(forKey: "sidebar.position").flatMap(SidebarPosition.init) ?? .left
        sideHides = store.bool(forKey: "sidebar.hides")
        slidesColumn = store.bool(forKey: Motion.slidesKey)
        liveReflow = store.bool(forKey: Preferences.liveReflowKey)
        roomyTabs = store.bool(forKey: "sidebar.roomy")
        showsGroupColourBelowTabs = store.bool(forKey: "tabs.groupColourBelow")
        roomySquares = store.object(forKey: "sidebar.roomy.squares") as? Bool ?? true
        pinCorner = store.string(forKey: Preferences.pinCornerKey).flatMap(PinCorner.init) ?? .rounded
        pinSize = store.string(forKey: Preferences.pinSizeKey).flatMap(PinSize.init) ?? .compact
        doorsUp = store.bool(forKey: "sidebar.doorsUp")
        evenHelm = store.bool(forKey: "sidebar.evenHelm")
        columnStill = store.bool(forKey: "sidebar.still")
        wheelZoom = store.bool(forKey: "wheel.zoom")
        extensionsAtAddress = store.bool(forKey: "extensions.atAddress")
        extensionsAtTop = store.bool(forKey: "extensions.atTop")
        foldButton = store.bool(forKey: "sidebar.foldButton")
        arcSidebar = store.bool(forKey: Preferences.arcSidebarKey)
        sideIcons = store.bool(forKey: "sidebar.icons")
        foldsToIcons = store.bool(forKey: "sidebar.foldIcons")
        iconCrossInMiddle = store.bool(forKey: "sidebar.icons.crossMiddle")
        iconCrossOnEvery = store.bool(forKey: "sidebar.icons.crossEvery")
        openedIconPills = store.bool(forKey: "sidebar.icons.pills")
        iconBookmarks = store.object(forKey: "sidebar.icons.bookmarks") as? Bool ?? true
        iconsTurnedByFold = store.bool(forKey: "sidebar.foldTurned")
        foldStaysPut = store.bool(forKey: "sidebar.foldStays")
        saysOpenedBehind = store.object(forKey: "fold.saysOpenedBehind") as? Bool ?? true
        narrowsToIcons = store.object(forKey: "sidebar.narrowIcons") as? Bool ?? true
        stripHelm = store.bool(forKey: "sidebar.narrowIcons.helm")
        narrowed = store.bool(forKey: "sidebar.narrowed")
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        showsPlayer = Retired.on("sidebar.player", store)
        expandPlayers = store.bool(forKey: "sidebar.expandPlayers")
        showsSpotifyPlayer = store.bool(forKey: SpotifyPlayer.settingKey)
        spotifyRowStyle = store.string(forKey: SpotifyRowStyle.key).flatMap(SpotifyRowStyle.init) ?? .thin
        let width = store.object(forKey: "sidebar.width") as? Double ?? Double(Metrics.side)
        sideWidth = min(Metrics.sideMax, max(Metrics.sideMin, CGFloat(width)))
        cards = store.object(forKey: "layout.cards") as? Bool ?? true
        cardsInFullScreen = store.bool(forKey: "layout.cardsFullScreen")
        floatingColumn = store.bool(forKey: "sidebar.floating")
        lightsInFullScreen = store.bool(forKey: "window.lightsFullScreen")
        menuBarOverPage = store.bool(forKey: "window.menuBarOver")
        squareFolded = store.bool(forKey: "window.squareFolded")
        addressLine = store.bool(forKey: "address.shown")
        siteOnlyAddress = store.bool(forKey: "address.siteOnly")
        pageColourAddress = store.bool(forKey: "address.pageColour")
        paneToolbars = store.bool(forKey: "address.paneToolbars")
        panelToolbarBeside = store.bool(forKey: "address.panelBeside")
        lightsAtLeft = store.bool(forKey: "address.lights")
        panelToolbar = store.bool(forKey: "address.panelToolbar")
        floatingAddressOnCommand = store.bool(forKey: "address.floatingOnCommand")
        floatingAddressOnClick = store.bool(forKey: "address.floatingOnClick")
        let fades = store.bool(forKey: "scrollbars.fade")
        scrollbarsFade = fades
        Scrollbars.fade = fades
        addressWidth = store.string(forKey: "address.width").flatMap(AddressWidth.init) ?? .small
        addressPlace = store.string(forKey: "address.place").flatMap(AddressPlace.init) ?? .side
        glass = store.bool(forKey: "window.glass")
        glassPages = store.bool(forKey: "window.glass.pages")
        glassDark = min(1, max(0, store.double(forKey: "window.glass.dark")))
        glassGrain = (store.object(forKey: "window.glass.grain") as? Double).map { min(1, max(0, $0)) } ?? 0.2
        glassClear = (store.object(forKey: "window.glass.clear") as? Double).map { min(1, max(0, $0)) } ?? 0.5
        glassStyle = store.string(forKey: "window.glass.style").flatMap(GlassStyle.init) ?? .frosted
        liquidTabs = store.bool(forKey: "tabs.liquid")
        liquidPins = store.object(forKey: "tabs.liquid.pins") as? Bool ?? true
        glyph = store.string(forKey: "glyph").flatMap(Glyph.init) ?? Glyph.standard
        engine = store.string(forKey: "search.engine").flatMap(Engine.init) ?? .standard
        customEngine = store.string(forKey: "search.custom") ?? ""
        customSuggest = store.string(forKey: "search.customSuggest") ?? ""
        shiftEngine = store.string(forKey: "search.shift").flatMap(Engine.init)
        shiftCustom = store.string(forKey: "search.shiftCustom") ?? ""
        keywords = store.data(forKey: "search.keywords")
            .flatMap { try? JSONDecoder().decode([Keyword].self, from: $0) } ?? []
        tabsGive = Retired.off("tabs.give", store)
        awakeSites = Set(store.stringArray(forKey: "tabs.awakeSites") ?? [])
        ringsKeptAwakeTabs = store.bool(forKey: "tabs.keepAwakeRing")
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        popupWindows = Retired.on("tabs.popupWindows", store)
        popupSites = Set(store.stringArray(forKey: "privacy.popupSites") ?? [])
        appSites = (store.dictionary(forKey: "privacy.appSites") as? [String: [String]])?
            .mapValues { Set($0) }.filter { !$0.value.isEmpty } ?? [:]
        sleepsTabs = store.object(forKey: "tabs.sleep") as? Bool ?? true
        dimsSleepingTabs = store.bool(forKey: "tabs.sleep.dim")
        dimsWaitingPins = store.bool(forKey: "tabs.sleep.dimWaitingPins")
        pageLimit = PageLimit.chosen
        sleepsSelfSaving = store.bool(forKey: "tabs.sleep.selfSaving")
        hidesBack = store.bool(forKey: "helm.back.hidden")
        hidesForward = store.bool(forKey: "helm.forward.hidden")
        hidesReload = store.bool(forKey: "helm.reload.hidden")
        hidesExtensionsDoor = store.bool(forKey: "foot.extensions.hidden")
        hidesBookmarksDoor = store.bool(forKey: "foot.bookmarks.hidden")
        hidesNewTabRow = store.bool(forKey: "column.newTab.hidden")
        newTabRowOnTop = store.bool(forKey: "column.newTab.top")
        hidesProfileDoor = store.bool(forKey: "foot.profile.hidden")
        showsHistoryDoor = store.bool(forKey: "foot.history.shown")
        tabLife = TabLife(rawValue: store.integer(forKey: "tabs.close.after")) ?? .never
        sleepPace = SleepPace.chosen
        showsLoadingLine = store.bool(forKey: "fold.loadingLine")
        lazyTabs = store.bool(forKey: "tabs.lazy")
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        newTabAfterLast = Retired.on("tabs.newAfterLast", store)
        keepWindowAfterLast = store.bool(forKey: "tabs.keepWindow")
        closesWindowWithLastPage = store.bool(forKey: "tabs.closeWindowWithPage") && !store.bool(forKey: "tabs.keepWindow")
        closeUnderField = store.bool(forKey: "tabs.closeUnderField")
        closesGroupedTabs = store.bool(forKey: "tabs.closeGroupedTabs")
        closeGoesBack = store.bool(forKey: "tabs.closeGoesBack")
        closesLeftoverTabs = store.bool(forKey: "tabs.closeAfterApp")
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        undoReopensTab = Retired.on("tabs.undoReopens", store)
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        homeGrid = Retired.on("home.grid", store)
        homeTiles = store.bool(forKey: "home.tiles")
        switcherBehindFirst = store.bool(forKey: "tabs.switcherBehindFirst")
        switcherLeavesOutPins = store.bool(forKey: "tabs.switcherLeavesOutPins")
        tabKeyPins = TabKeyPins(saved: store.string(forKey: TabKeyPins.key),
                               leavesOutPins: store.bool(forKey: TabKeyPins.legacyKey))
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        frontLinksBeside = Retired.on("tabs.frontBeside", store)
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        swipeBackCloses = Retired.on("tabs.swipeBackCloses", store)
        mirrorsTabs = store.bool(forKey: "tabs.mirror")
        movesLivePages = store.bool(forKey: "tabs.livePages")
        privateTabsInSeparateWindow = store.bool(forKey: "tabs.privateWindow")
        newTabsArePrivate = store.bool(forKey: "tabs.newPrivate")
        newTabEveryTime = store.bool(forKey: "tabs.newEveryTime")
        newTabAfterCurrent = store.bool(forKey: "tabs.newAfterCurrent")
        groupsCommandLinks = store.bool(forKey: "tabs.groupCommandLinks")
        newTabPlace = store.string(forKey: "tabs.newPlace").flatMap(NewTabPlace.init(rawValue:)) ?? .next
        startsFresh = store.bool(forKey: Preferences.freshKey)
        confirmsQuit = store.bool(forKey: Preferences.confirmQuitKey)
        localMarkdown = store.object(forKey: "markdown.local") as? Bool ?? true
        findCenters = store.bool(forKey: Preferences.findCenterKey)
        engineSuggests = store.bool(forKey: "search.suggest")
        siteNotifications = store.object(forKey: "notifications.ask") as? Bool ?? true
        webMIDI = store.bool(forKey: WebMIDI.key)
        showsTabShortcuts = store.bool(forKey: "tabs.shortcuts")
        copiesSelectedTabAddresses = store.bool(forKey: "tabs.copySelectedAddresses")
        showsPullRequestStatus = store.bool(forKey: "tabs.pullRequestStatus")
        showsTabMemory = store.bool(forKey: "tabs.memory")
        showsReading = Retired.off("tabs.reading", store)
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        showsPinCounts = Retired.on("tabs.pinCounts", store)
        // On by default, but off in test runs unless a test asks, so no
        // other probe's pages on 127.0.0.1 wear the bar.
        developerLocal = store.object(forKey: DevMode.localKey) as? Bool ?? !Store.testing
        pinPreviews = Retired.on("pins.preview", store)
        screenshotsInDownloads = store.bool(forKey: Screenshots.key)
        highContrastText = store.bool(forKey: "tabs.highContrast")
        // On for everyone who never touched it (Drice, 24 Oct 2026, on
        // Security's advice); a choice made before stands.
        showsAddress = store.object(forKey: "tabs.address") as? Bool ?? true
        tabClickAddressOnly = Retired.off("tabs.clickAddressOnly", store)
        tabClickKeepsName = store.bool(forKey: "tabs.clickKeepsName")
        tidiesTitles = store.bool(forKey: "tabs.tidy")
        tabClickRenames = store.bool(forKey: "tabs.clickRenames")
        tabsOutPinless = store.bool(forKey: "tabs.outPinless")
        tabRowDoubleClickLikeTitleBar = store.bool(forKey: "tabs.doubleClickTitleBar")
        clearKeepsFront = store.bool(forKey: "tabs.clearKeepsFront")
        shielded = store.object(forKey: "shield") as? Bool ?? true
        let keeps = store.object(forKey: "sites.keep") as? Bool ?? true
        keepsSignIns = keeps
        // Before the first page is loaded into the store.
        Store.keepsSignIns = keeps
        Spaces.everyStore.forEach(Store.followCookies)
        let signals = store.object(forKey: "privacy.gpc") as? Bool ?? true
        sendsPrivacySignal = signals
        PrivacySignal.on = signals
        // On for everyone who never touched it (Drice, 25 Nov 2026).
        let https = store.object(forKey: "privacy.httpsFirst") as? Bool ?? true
        triesHTTPSFirst = https
        HTTPSFirst.on = https
        detectsCaptivePortals = store.bool(forKey: "network.captivePortal")
        let removes = store.object(forKey: "privacy.clickIDs") as? Bool ?? true
        removesClickIDs = removes
        ClickIDs.on = removes
        clearOnExit = store.bool(forKey: "privacy.clearOnExit")
        clearOnExitCookies = store.object(forKey: "privacy.clearOnExit.cookies") as? Bool ?? true
        clearOnExitStorageAndCache = store.object(forKey: "privacy.clearOnExit.storageAndCache") as? Bool ?? true
        clearOnExitHistory = store.object(forKey: "privacy.clearOnExit.history") as? Bool ?? true
        clearOnExitPermissions = store.bool(forKey: "privacy.clearOnExit.permissions")
        clearOnExitKeepSites = store.string(forKey: "privacy.clearOnExit.keepSites") ?? ""
        // Offered by default only in a build that can actually do them —
        // one with Apple's browser entitlement and its profile embedded. A
        // choice made under the other kind of build is not a choice about
        // this one: the first run of a build that can offers them, and the
        // first run of one that can't — a release swapped for a build of your
        // own — stops offering them, which would strand every sign-in on a
        // passkey path that can only fail. From then on the switch is the
        // person's. "passkeys.for" is the kind of build the switch was last
        // set under; before it there was only "passkeys.entitled", which a
        // build that couldn't wrote on its first run as well.
        let entitled = Preferences.entitledToPasskeys
        passkeysPossible = entitled
        let settledFor = store.object(forKey: "passkeys.for") as? Bool
            ?? (entitled && store.bool(forKey: "passkeys.entitled") ? true : nil)
        let offers: Bool
        if settledFor != entitled {
            offers = entitled
            store.set(entitled, forKey: "passkeys")
        } else {
            offers = store.object(forKey: "passkeys") as? Bool ?? entitled
        }
        passkeys = offers
        FormRelay.passkeysOffered = offers
        store.set(entitled, forKey: "passkeys.for")
        store.set(entitled, forKey: "passkeys.entitled")
        // A test run downloads into its own folder: ~/Downloads would have
        // macOS stop it to ask for access, with a dialog on the screen of
        // whoever is working beside it.
        let testDownloads = Store.folder.appendingPathComponent("Downloads", isDirectory: true)
        if Store.testing { try? FileManager.default.createDirectory(at: testDownloads, withIntermediateDirectories: true) }
        downloads = Store.testing
            ? testDownloads
            : (store.string(forKey: "downloads")).map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        asksWhereToSave = store.bool(forKey: "downloads.ask")
        remembersDownloadFolder = store.bool(forKey: "downloads.rememberFolder")
        warnsDownloadingTwice = store.object(forKey: "downloads.twice") as? Bool ?? true
        savesPasswords = store.object(forKey: "passwords.save") as? Bool ?? true
        generatesPasswords = store.bool(forKey: "passwords.generate")
        fillsPasswords = store.object(forKey: "passwords.fill") as? Bool ?? true
        offersMessageCodes = store.object(forKey: "passwords.messages") as? Bool ?? false
        asksBeforeFilling = store.bool(forKey: "passwords.fill.prove")
        applePasswords = store.bool(forKey: "passwords.apple")
        savesToApplePasswords = store.bool(forKey: "passwords.apple.save")
        appleStaysConnected = store.bool(forKey: "passwords.apple.keep")
        let contacts = store.bool(forKey: "contacts.fill")
        fillsContacts = contacts
        FormRelay.contacts = contacts
        let cards = store.bool(forKey: "cards.fill")
        fillsCards = cards
        FormRelay.cards = cards
        // Anyone who already has a session was here before the welcome
        // existed; they are not asked to sit through it.
        welcomed = store.bool(forKey: "welcomed") || store.object(forKey: "glyph") != nil
        usesSpaces = store.bool(forKey: "spaces")
        spacesOnCommand = store.bool(forKey: Preferences.spacesOnCommandKey)
        profileExtensions = store.bool(forKey: "profiles.extensions")
        profilesInOneWindow = store.bool(forKey: "profiles.oneWindow")
        listsPins = store.bool(forKey: "pins.list")
        let meetings = store.bool(forKey: "pins.meetings")
        showsMeetingCountdown = meetings
        let skipped = store.stringArray(forKey: "pins.meetings.skip") ?? []
        skippedMeetingCalendars = skipped
        listedPinsTiles = store.bool(forKey: Preferences.listedPinsTilesKey)
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        pinFolders = Retired.on("pins.folders", store)
        pinFolderPeek = store.bool(forKey: "pins.folderPeek")
        horizontalPinFolders = store.bool(forKey: "tabs.horizontalPinFolders")
        folderKeepsOpen = store.bool(forKey: "pins.folderKeepsOpen")
        folderKeepsLast = store.bool(forKey: "pins.folderKeepsLast")
        tabPreviews = store.bool(forKey: "tabs.preview")
        pinCommandOpensTab = store.bool(forKey: "pins.commandNewTab")
        pinLinksOpenTabs = store.bool(forKey: "pins.linksNewTab")
        pinsSameTab = store.bool(forKey: "pins.sameTab")
        pinCrossDeletes = store.bool(forKey: "pins.crossDeletes")
        pinSlash = store.bool(forKey: "pins.slash")
        pinColours = store.bool(forKey: "pins.colours")
        // "Pins keep their site": built in, with no switch since 27 Nov 2026
        // (see Retired). Its two keys are read as the switch read them (see
        // Retired.chosen). Nothing is written here.
        let keepsSite = !Retired.honoured || (Retired.chosen("pins.keep", store) ?? true)
        pinsGoHome = keepsSite
        ai = AI.shipped && store.bool(forKey: "ai")
        aiProvider = store.string(forKey: "ai.provider").flatMap(AIProvider.init(rawValue:))
        aiModels = store.dictionary(forKey: "ai.models") as? [String: String] ?? [:]
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        commandBar = Retired.on("commandbar", store)
        handoff = store.bool(forKey: "handoff")
        updateNote = store.object(forKey: Self.updateNoteKey) as? Bool ?? true
        floatingNewTab = store.bool(forKey: "newtab.floating")
        fieldOnWindow = store.bool(forKey: "field.window")
        newTabFieldHigh = store.bool(forKey: "newtab.high")
        fieldHidesPage = Retired.off("field.hidesPage", store)
        launcher = store.bool(forKey: "launcher.on")
        launcherLittle = store.bool(forKey: "launcher.little")
        launcherInSearch = store.bool(forKey: "launcher.inSearch")
        launcherKey = store.data(forKey: "launcher.key").flatMap { try? JSONDecoder().decode(LauncherKey.self, from: $0) }
        recentInNewTab = Retired.on("newtab.recent", store)
        arcTabPopup = store.bool(forKey: "newtab.arc")
        returnTakesTop = store.bool(forKey: "field.top")
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        let history = Retired.on("swipe.history", store)
        holdsHistory = history
        PageView.holdsHistory = history
        // On for everyone who never touched these three switches (Drice,
        // 27 Sep 2026); a choice made before stands.
        let flicks = store.object(forKey: "float.flicks") as? Bool ?? true
        floatFlicks = flicks
        Float.flicks = flicks
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        let minimizes = Retired.on("float.minimize", store)
        floatMinimizes = minimizes
        Float.minimizes = minimizes
        floatsAway = store.bool(forKey: "float.away")
        floatsScrolled = store.bool(forKey: ScrolledPast.key)
        floatsOnLeave = store.object(forKey: "float.leave") as? Bool ?? true
        panelSite = store.string(forKey: "panel.site") ?? ""
        keepsPanelSite = store.bool(forKey: "panel.keeps")
        floatStyle = store.string(forKey: "float.style").flatMap(FloatStyle.init(rawValue:)) ?? .search
        floatYouTubeSkipAd = store.bool(forKey: YouTubePiPSkip.key)
        escapeTwice = store.bool(forKey: "fullscreen.escapeTwice")
        keepsWindow = store.bool(forKey: "fullscreen.keepsWindow")
        fullScreenInWindow = store.bool(forKey: InWindowFullScreen.key)
        waitsForPlay = store.bool(forKey: Preferences.waitsKey)
        playsSound = store.bool(forKey: Preferences.soundKey)
        smoothSpeed = store.bool(forKey: Preferences.smoothSpeedKey)
        translateTarget = store.string(forKey: "translate.target") ?? ""
        let rules = store.stringArray(forKey: PageTranslator.alwaysKey) ?? []
        translateAlways = Set(rules)
        automaticTranslation = store.object(forKey: "translate.automatic") as? Bool ?? !rules.isEmpty
        installsUpdates = store.object(forKey: Updater.installKey) as? Bool ?? true
        showsUpdateReady = Retired.on(UpdateNotice.key, store)
        updateHiddenBuild = store.integer(forKey: UpdateNotice.hiddenKey)
        peeksLinks = store.object(forKey: "links.peek") as? Bool ?? true
        peekClick = store.string(forKey: "links.peekClick").flatMap(PeekClick.init(rawValue:)) ?? .shift
        peekStays = store.bool(forKey: "links.peek.stays")
        peekMissionControl = store.bool(forKey: "links.peek.mission")
        optionClickSplits = store.bool(forKey: "links.optionSplit")
        // On unless turned off: a tab let go on another makes a split, as
        // in Arc.
        splitsOnDrop = store.object(forKey: "tabs.dropOnto") as? Bool ?? true
        splitsSideBySide = store.bool(forKey: "tabs.splitRow")
        splitControls = store.bool(forKey: "split.controls")
        singleKeyNavigation = store.bool(forKey: "keys.singleNavigation")
        backspaceGoesBack = store.bool(forKey: Preferences.backspaceKey)
        tabHighlightsLinks = store.bool(forKey: Preferences.tabLinksKey)
        escapeStopsLoading = store.bool(forKey: "keys.escapeStops")
        keepsMediaKeys = store.bool(forKey: "media.keepKeys")
        let taps = store.object(forKey: "swipe.taps") as? Bool ?? true
        swipeTaps = taps
        PageView.swipeTaps = taps
        pinsPeek = keepsSite
        readsTwins = Retired.off("reader.twins", store)
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        readerFollowsLook = Retired.on("reader.follows", store)
        littleLinks = store.bool(forKey: Preferences.littleKey)
        linksFindTabs = store.bool(forKey: "links.little.tabs")
        webmail = store.string(forKey: "mail.webmail").flatMap(Webmail.init(rawValue:)) ?? .none
        sendsLinksToSpaces = store.bool(forKey: SpaceRoutes.key)
        sendsBookmarksToSpaces = store.bool(forKey: SpaceRoutes.bookmarksKey)
        spaceButtons = store.bool(forKey: Preferences.spaceButtonsKey)
        spaceDots = store.bool(forKey: Preferences.spaceDotsKey)
        spacePlus = store.object(forKey: Preferences.spacePlusKey) as? Bool ?? true
        spaceButtonsEveryProfile = store.bool(forKey: Preferences.spaceButtonsEveryProfileKey)
        spaceHeading = store.bool(forKey: Preferences.spaceHeadingKey)
        collapseSpacePins = store.bool(forKey: Preferences.collapseSpacePinsKey)
        wrapSpaces = store.bool(forKey: Preferences.wrapSpacesKey)
        spreadDoor = store.bool(forKey: Preferences.spreadDoorKey)
        spreadPages = store.bool(forKey: Preferences.spreadPagesKey)
        spaceRoutes = (store.array(forKey: SpaceRoutes.rulesKey) ?? []).compactMap(SpaceRoute.init(plist:))
        panelOwnSites = (store.array(forKey: PanelSites.ownKey) ?? []).compactMap(PanelSites.Own.init(plist:))
        spaceForOtherLinks = store.string(forKey: SpaceRoutes.otherKey).flatMap(UUID.init)
        asksSpaceForLinks = store.bool(forKey: "links.ask")
        linkChoices = (store.array(forKey: "links.ask.last") ?? []).compactMap(LinkChooser.Choice.init(plist:))
        bookmarksBar = store.bool(forKey: "bookmarks.bar")
        bookmarksInSidebar = store.bool(forKey: "bookmarks.side")
        sideBookmarksReuse = store.bool(forKey: "bookmarks.side.reuse")
        bookmarksOpening = store.string(forKey: "bookmarks.open").flatMap(BookmarksOpening.init(rawValue:)) ?? .button
        historyOpening = store.string(forKey: "history.open").flatMap(HistoryOpening.init(rawValue:)) ?? .tab
        bookmarksIconsOnly = store.bool(forKey: "bookmarks.iconsOnly")
        bookmarksNewTabOnly = store.bool(forKey: "bookmarks.newTabOnly")
        bookmarksFromMenu = store.bool(forKey: "bookmarks.fromMenu")
        goToSelection = store.object(forKey: "menu.goToSelection") as? Bool ?? true
        offersOtherBrowsers = store.bool(forKey: "menu.otherBrowsers")
        alwaysShowsDownloads = store.bool(forKey: "downloads.button")
        downloadIcons = store.bool(forKey: "downloads.icons")
        showsDownloadSpeed = store.bool(forKey: "downloads.speed")
        tabNumberStays = store.bool(forKey: "tabs.numberStays")
        bookmarksAfterHistory = store.bool(forKey: "field.bookmarksAfter")
        rowKeys = store.bool(forKey: "field.rowKeys")
        downloadsOpening = store.string(forKey: "downloads.open").flatMap(DownloadsOpening.init(rawValue:)) ?? .tab
        let links = store.object(forKey: "links.show") as? Bool ?? true
        showsLinks = links
        HoveredLink.on = links
        let dusk = store.bool(forKey: "pages.dusk")
        darkensPages = dusk
        Dusk.shared.on = dusk
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        capturesPages = Retired.on("pages.capture", store)
        copiesCapturesOnly = store.bool(forKey: "pages.capture.copyOnly")
        hidingShapes = store.bool(forKey: "hiding.shapes")
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        let styles = Retired.on("sites.styles", store)
        sitesStyles = styles
        SiteStyles.shared.on = styles
        let scripts = store.bool(forKey: "sites.scripts")
        userScripts = scripts
        UserScripts.shared.on = scripts
        inspectorChrome = store.bool(forKey: "inspector.chrome")
        inspectorDark = store.bool(forKey: "inspector.dark")
        let scrolls = store.bool(forKey: "autoscroll")
        autoScroll = scrolls
        AutoScroll.on = scrolls
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        let videoKeys = Retired.on("video.keys", store)
        self.videoKeys = videoKeys
        VideoKeys.on = videoKeys
        let meetPiP = Retired.on("meet.pip", store)
        self.meetPiP = meetPiP
        MeetPiP.on = meetPiP
        // Off unless turned on (27 Nov 2026, for 1.0.23): on for everyone
        // from 25 Nov, but each notch cost about four times the CPU and a
        // dozen GPU frames, and Safari doesn't smooth the wheel either. A
        // line saying on, written by someone who turned it on, stands.
        let glides = store.object(forKey: "wheel.smooth") as? Bool ?? false
        wheelGlides = glides
        WheelGlide.on = glides
        let bouncing = store.bool(forKey: "pages.bounce")
        bounces = bouncing
        Swipe.bounces = bouncing
        // "pages.120" was a switch before it was three choices: on is now
        // always, an explicit off never. Never touched: Never. It was On
        // power from 24 Oct 2026, but that turns off WebKit's near-60 hold
        // and busy pages stuttered (#1205, #1685); a choice made stands.
        let fast = store.string(forKey: "pages.120.mode").flatMap(FastPages.init)
            ?? (store.object(forKey: "pages.120") as? Bool).map { $0 ? FastPages.always : .never }
            ?? .never
        fastPages = fast
        FrameRate.mode = fast
        // Built in, with no switch since 27 Nov 2026; a choice made before stands (see Retired).
        lightMotion = Retired.on(Motion.lightKey, store)
        animatesDownloads = store.bool(forKey: "motion.downloads")
        let snappy = store.bool(forKey: SwipeGlide.snappyKey)
        snappySpaces = snappy
        SwipeGlide.snappy = snappy
        let instant = store.bool(forKey: Motion.instantKey)
        instantMotion = instant
        Motion.instant = instant
        // Left behind by the Web Inspector's switch, from before it was
        // always there.
        store.removeObject(forKey: "inspector")
        let corrects = store.object(forKey: "autocorrect") as? Bool
            ?? NSSpellChecker.isAutomaticSpellingCorrectionEnabled
        autocorrect = corrects
        // Before the first web view exists: WebKit reads these once.
        Preferences.tellWebKit(autocorrect: corrects)
        // Follows the Mac's own setting (System Settings › Keyboard › Text
        // Input) for everyone who never touched it (Drice, 25 Nov 2026);
        // only a choice made here is written into Search's defaults, so the
        // Mac's keeps counting until then.
        let chosePredictions = store.object(forKey: "inlinePredictions") as? Bool
        inlinePredictions = chosePredictions ?? Preferences.macPredicts
        Preferences.tellWebKit(inlinePredictions: chosePredictions)
        Substitution.register()
        pageZoom = store.object(forKey: "pageZoom") as? Double ?? 1
        // Left behind by an assistant this browser no longer has.
        for key in ["mind.model", "mind.effort", "mind.acting", "mind.width", "mind.open"] {
            store.removeObject(forKey: key)
        }
        SpotifyPlayer.shared.setEnabled(showsSpotifyPlayer)
        MeetingClock.shared.skipped = Set(skipped)
        if meetings { MeetingClock.shared.run(true) }
    }

    /// The folder the settings file is in, watched for as long as the app
    /// runs (see followFile).
    private var fileWatch: DispatchSourceFileSystemObject?

    /// A line of the settings file changed from outside, by `defaults write`
    /// while Search runs, moves its switch at once, as if it had been
    /// flipped in Settings. The folder rather than the file: `defaults` puts
    /// a new file in place of the old one. Nothing else hears it on macOS
    /// 27.2: UserDefaults.didChangeNotification only fires for this
    /// process's own writes, and KVO misses every key with a dot in it.
    /// Started once, at launch, for the app's own settings (see Links).
    func followFile() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences")
        let handle = open(folder.path, O_EVTONLY)
        guard handle >= 0 else { return }
        let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: .write, queue: .main)
        watch.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.reread() } }
        watch.resume()
        fileWatch = watch
    }

    /// The settings that only change how the tabs, the sidebar and the
    /// window look and sit, read again as init reads them, and set only
    /// where that differs, through their own didSet: what the switch does
    /// happens, and the value written back says what the line already said,
    /// so the next look finds nothing to do. Only these: privacy, security,
    /// passwords, extensions and anything that loosens a protection keep
    /// applying at the next launch, as before, and `bench` stays behind
    /// Bench.Consent (Drice, on #736, 26 Oct 2026). The folder holds every
    /// app's settings, and a change is often heard twice, the first time
    /// before it can be read; either costs a read and nothing more. A line
    /// taken out puts its default back and leaves no line, as launch leaves
    /// none; a choice or a width this build can't read is left as it is (see
    /// take). The switches that are off unless turned on are read through
    /// bool as launch reads them: any line, or none, is off, and that is
    /// written back.
    func reread() {
        take(\.look, "look", store.string(forKey: "look").flatMap(Look.init), or: .system)
        take(\.homeTheme, "home.theme", store.string(forKey: "home.theme").flatMap(HomeTheme.stored), or: .off)
        take(\.homeThemeImage, store.string(forKey: "home.theme.image"))
        take(\.homeTuning, "home.tuning", HomeTuning.read(store.string(forKey: "home.tuning")), or: HomeTuning())
        take(\.homeThemeBehindSidebar, store.bool(forKey: "home.theme.behindSidebar"))
        take(\.navigationLeft, store.bool(forKey: "toolbar.left"))
        take(\.compactStrip, store.bool(forKey: "tabs.compact"))
        take(\.sidebar, "sidebar", store.object(forKey: "sidebar") as? Bool,
             or: store.string(forKey: "manner").map { $0 == "side" } ?? SidebarDefault.fresh(testing: Store.testing))
        take(\.sidePosition, "sidebar.position", store.string(forKey: "sidebar.position").flatMap(SidebarPosition.init),
             or: .left)
        take(\.sideHides, store.bool(forKey: "sidebar.hides"))
        take(\.slidesColumn, store.bool(forKey: Motion.slidesKey))
        take(\.liveReflow, store.bool(forKey: Preferences.liveReflowKey))
        take(\.roomyTabs, store.bool(forKey: "sidebar.roomy"))
        take(\.showsGroupColourBelowTabs, store.bool(forKey: "tabs.groupColourBelow"))
        take(\.peekMissionControl, store.bool(forKey: "links.peek.mission"))
        take(\.roomySquares, "sidebar.roomy.squares", store.object(forKey: "sidebar.roomy.squares") as? Bool, or: true)
        take(\.pinCorner, Preferences.pinCornerKey, store.string(forKey: Preferences.pinCornerKey).flatMap(PinCorner.init), or: .rounded)
        take(\.pinSize, Preferences.pinSizeKey, store.string(forKey: Preferences.pinSizeKey).flatMap(PinSize.init), or: .compact)
        take(\.doorsUp, store.bool(forKey: "sidebar.doorsUp"))
        take(\.evenHelm, store.bool(forKey: "sidebar.evenHelm"))
        take(\.columnStill, store.bool(forKey: "sidebar.still"))
        take(\.wheelZoom, store.bool(forKey: "wheel.zoom"))
        take(\.extensionsAtAddress, store.bool(forKey: "extensions.atAddress"))
        take(\.extensionsAtTop, store.bool(forKey: "extensions.atTop"))
        take(\.foldButton, store.bool(forKey: "sidebar.foldButton"))
        take(\.arcSidebar, store.bool(forKey: Preferences.arcSidebarKey))
        // Read before sideIcons is taken: a layout taken as chosen clears it.
        let foldTurned = store.bool(forKey: "sidebar.foldTurned")
        take(\.sideIcons, store.bool(forKey: "sidebar.icons"))
        take(\.iconsTurnedByFold, foldTurned)
        take(\.foldsToIcons, store.bool(forKey: "sidebar.foldIcons"))
        take(\.iconCrossInMiddle, store.bool(forKey: "sidebar.icons.crossMiddle"))
        take(\.iconCrossOnEvery, store.bool(forKey: "sidebar.icons.crossEvery"))
        take(\.openedIconPills, store.bool(forKey: "sidebar.icons.pills"))
        take(\.iconBookmarks, "sidebar.icons.bookmarks", store.object(forKey: "sidebar.icons.bookmarks") as? Bool, or: true)
        take(\.foldStaysPut, store.bool(forKey: "sidebar.foldStays"))
        take(\.narrowsToIcons, store.object(forKey: "sidebar.narrowIcons") as? Bool ?? true)
        take(\.stripHelm, store.bool(forKey: "sidebar.narrowIcons.helm"))
        take(\.narrowed, store.bool(forKey: "sidebar.narrowed"))
        take(\.expandPlayers, store.bool(forKey: "sidebar.expandPlayers"))
        take(\.showsSpotifyPlayer, store.bool(forKey: SpotifyPlayer.settingKey))
        take(\.spotifyRowStyle, SpotifyRowStyle.key, store.string(forKey: SpotifyRowStyle.key).flatMap(SpotifyRowStyle.init), or: .thin)
        take(\.sideWidth, "sidebar.width", (store.object(forKey: "sidebar.width") as? Double).map { CGFloat($0) }
            .flatMap { (Metrics.sideMin...Metrics.sideMax).contains($0) ? $0 : nil }, or: Metrics.side)
        take(\.sidePanelWidth, "sidepanel.width", (store.object(forKey: "sidepanel.width") as? Double).map { CGFloat($0) }
            .flatMap { Preferences.sidePanelWidths.contains($0) ? $0 : nil }, or: 380)
        take(\.cards, "layout.cards", store.object(forKey: "layout.cards") as? Bool, or: true)
        take(\.cardsInFullScreen, store.bool(forKey: "layout.cardsFullScreen"))
        take(\.floatingColumn, store.bool(forKey: "sidebar.floating"))
        take(\.lightsInFullScreen, store.bool(forKey: "window.lightsFullScreen"))
        take(\.menuBarOverPage, store.bool(forKey: "window.menuBarOver"))
        take(\.squareFolded, store.bool(forKey: "window.squareFolded"))
        take(\.addressLine, store.bool(forKey: "address.shown"))
        take(\.siteOnlyAddress, store.bool(forKey: "address.siteOnly"))
        take(\.pageColourAddress, store.bool(forKey: "address.pageColour"))
        take(\.paneToolbars, store.bool(forKey: "address.paneToolbars"))
        take(\.panelToolbarBeside, store.bool(forKey: "address.panelBeside"))
        take(\.lightsAtLeft, store.bool(forKey: "address.lights"))
        take(\.keepsPanelSite, store.bool(forKey: "panel.keeps"))
        take(\.panelToolbar, store.bool(forKey: "address.panelToolbar"))
        take(\.floatingAddressOnCommand, store.bool(forKey: "address.floatingOnCommand"))
        take(\.floatingAddressOnClick, store.bool(forKey: "address.floatingOnClick"))
        take(\.scrollbarsFade, store.bool(forKey: "scrollbars.fade"))
        take(\.addressWidth, "address.width", store.string(forKey: "address.width").flatMap(AddressWidth.init), or: .small)
        take(\.addressPlace, "address.place", store.string(forKey: "address.place").flatMap(AddressPlace.init), or: .side)
        take(\.glass, store.bool(forKey: "window.glass"))
        take(\.glassPages, store.bool(forKey: "window.glass.pages"))
        take(\.glassDark, min(1, max(0, store.double(forKey: "window.glass.dark"))))
        take(\.glassGrain, "window.glass.grain", (store.object(forKey: "window.glass.grain") as? Double).map { min(1, max(0, $0)) }, or: 0.2)
        take(\.glassClear, "window.glass.clear", (store.object(forKey: "window.glass.clear") as? Double).map { min(1, max(0, $0)) }, or: 0.5)
        take(\.glassStyle, "window.glass.style", store.string(forKey: "window.glass.style").flatMap(GlassStyle.init), or: .frosted)
        take(\.liquidTabs, store.bool(forKey: "tabs.liquid"))
        take(\.liquidPins, store.object(forKey: "tabs.liquid.pins") as? Bool ?? true)
        take(\.bounces, store.bool(forKey: "pages.bounce"))
        Swipe.bounces = bounces
        take(\.glyph, "glyph", store.string(forKey: "glyph").flatMap(Glyph.init), or: Glyph.standard)
        take(\.tabsGive, Retired.off("tabs.give", store))
        take(\.tabClickAddressOnly, Retired.off("tabs.clickAddressOnly", store))
        take(\.tabClickKeepsName, store.bool(forKey: "tabs.clickKeepsName"))
        take(\.tabClickRenames, store.bool(forKey: "tabs.clickRenames"))
        take(\.tabsOutPinless, store.bool(forKey: "tabs.outPinless"))
        take(\.tabRowDoubleClickLikeTitleBar, store.bool(forKey: "tabs.doubleClickTitleBar"))
        take(\.clearKeepsFront, store.bool(forKey: "tabs.clearKeepsFront"))
        take(\.instantMotion, store.bool(forKey: Motion.instantKey))
        take(\.showsTabShortcuts, store.bool(forKey: "tabs.shortcuts"))
        take(\.copiesSelectedTabAddresses, store.bool(forKey: "tabs.copySelectedAddresses"))
        take(\.showsPullRequestStatus, store.bool(forKey: "tabs.pullRequestStatus"))
        take(\.ringsKeptAwakeTabs, store.bool(forKey: "tabs.keepAwakeRing"))
        take(\.spacesOnCommand, store.bool(forKey: Preferences.spacesOnCommandKey))
        take(\.bookmarksBar, store.bool(forKey: "bookmarks.bar"))
        take(\.bookmarksInSidebar, store.bool(forKey: "bookmarks.side"))
        take(\.sideBookmarksReuse, store.bool(forKey: "bookmarks.side.reuse"))
        take(\.bookmarksIconsOnly, store.bool(forKey: "bookmarks.iconsOnly"))
        take(\.bookmarksNewTabOnly, store.bool(forKey: "bookmarks.newTabOnly"))
        take(\.folderKeepsOpen, store.bool(forKey: "pins.folderKeepsOpen"))
        take(\.folderKeepsLast, store.bool(forKey: "pins.folderKeepsLast"))
        take(\.alwaysShowsDownloads, store.bool(forKey: "downloads.button"))
    }

    /// The setting as its line reads, or `fallback` where there's no line,
    /// and still no line after didSet has run: launch writes none for a
    /// default, so a later build that changes the default finds it never
    /// touched. A line there that this build can't read (a choice a newer
    /// build added, a width past this one's limits, a typo) leaves the
    /// setting and the line as they are: launch falls back to the default for
    /// it, but written back the default would take that choice from the newer
    /// build as well.
    private func take<T: Equatable>(_ setting: ReferenceWritableKeyPath<Preferences, T>, _ key: String, _ read: T?,
                                    or fallback: T) {
        if let read { return take(setting, read) }
        guard store.object(forKey: key) == nil, self[keyPath: setting] != fallback else { return }
        self[keyPath: setting] = fallback
        store.removeObject(forKey: key)
    }

    private func take<T: Equatable>(_ setting: ReferenceWritableKeyPath<Preferences, T>, _ value: T) {
        if self[keyPath: setting] != value { self[keyPath: setting] = value }
    }

    /// WebKit's text checker takes its orders from the app's standard
    /// defaults — the real ones, not the test suite, because it is WebKit
    /// reading them and not us. Text replacement, smart quotes and smart
    /// dashes are Edit › Substitutions' (see Substitutions.swift).
    static func tellWebKit(autocorrect: Bool) {
        UserDefaults.standard.set(autocorrect, forKey: autocorrectKey)
    }

    static let autocorrectKey = "WebAutomaticSpellingCorrectionEnabled"

    /// Inline predictions are AppKit's, not WebKit's: a page view asks
    /// NSSpellChecker at each keystroke, which reads this from the app's
    /// own defaults before the Mac's global ones, and never caches it. So
    /// writing it here is absolute and takes effect at the next key, in
    /// every page, open or to come, in every profile (idea 842).
    /// With no choice made, nothing is written and whatever an earlier
    /// build wrote is taken out: AppKit then reads the Mac's own setting.
    static func tellWebKit(inlinePredictions: Bool?) {
        if let inlinePredictions {
            UserDefaults.standard.set(inlinePredictions, forKey: inlinePredictionsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: inlinePredictionsKey)
        }
    }

    static let inlinePredictionsKey = "NSAutomaticInlinePredictionEnabled"

    /// The Mac's own "Show inline predictive text", on unless turned off.
    static var macPredicts: Bool {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[inlinePredictionsKey] as? Bool ?? true
    }

    /// Once WebKit has read the default it keeps its own copy, for every
    /// page of the app, and the only way to change it is its own toggle
    /// (what Safari's menu sends): a flip, not a value. It used to be flipped
    /// when the default disagreed with the choice, and that is what turned
    /// autocorrect on when it was switched off (idea 743): the default can
    /// change without WebKit reading it again — written by another Search
    /// sharing the app's defaults, or with no page view to flip — and from
    /// then on every flip went the wrong way while the menu's tick said
    /// otherwise. So the guess goes: the default is cleared, WebKit flips
    /// and writes back where it now stands, and flips once more if that
    /// isn't `on`. Any page view will do, since the switch is the app's;
    /// with none open, one made for the purpose and let go.
    static func switchWebKit(autocorrect on: Bool) {
        let defaults = UserDefaults.standard
        let toggle = NSSelectorFromString("toggleAutomaticSpellingCorrection:")
        let web: WKWebView = Web.pages.allObjects.first ?? WKWebView(frame: .zero)
        if web.responds(to: toggle) {
            defaults.removeObject(forKey: autocorrectKey)
            web.perform(toggle, with: nil)
            if let now = defaults.object(forKey: autocorrectKey) as? Bool, now != on {
                web.perform(toggle, with: nil)
            }
        }
        tellWebKit(autocorrect: on)
    }
}
