import SwiftUI

/// The column's and the side panel's widths while an edge of theirs is held,
/// for the page beside them: it follows the pointer from here, and the
/// settings are written once, when the edge is let go. Each window has its
/// own, so only the window being pulled moves until then.
final class HeldEdges: ObservableObject {
    @Published var side: CGFloat?
    @Published var panel: CGFloat?
}

/// The tabs, down either side instead of across the top.
///
/// The same pieces as the strip — the grey that slides to the tab you picked,
/// the pinned squares, the cross that appears under the pointer — laid out the
/// other way. The traffic lights keep their corner; the column starts under
/// them and the page takes the whole height beside it.
struct SideBar: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject private var agents = AgentControl.shared
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var spotify = SpotifyPlayer.shared
    @Environment(\.colorScheme) private var colourScheme
    /// On the window's ground, beside the page's card (see CardEdge): the
    /// ground's colour and no edge of its own, the card's edge being the line.
    var onFrame = false
    /// Round, folded out over the page as a floating card (see Fold): the
    /// column's own ground cut to it. Only the ground is cut, not the
    /// column, whose edge to pull stands just past it.
    var corner: CGFloat = 0
    /// The greys for that ground, handed down to every row, pin and door.
    private var greys: Greys { browser.boldGround ? .bold : onFrame ? .frame : .white }

    /// Whether the column draws its hairline down its inner edge: off the
    /// frame, where the page meets it edge to edge, or with Home behind the
    /// tabs. Not while it lies on the glass beside the page: there the
    /// light hairline read as a white border down a dark page, the glass and
    /// the page meeting plainly enough without it, as beside the card.
    /// Folded out over the page, the column keeps it.
    static func edgeLine(onFrame: Bool, onGlass: Bool, homeBehind: Bool, folded: Bool) -> Bool {
        (!onFrame && !onGlass) || (homeBehind && !folded)
    }

    @Namespace private var pill
    /// The live tab's glass, when it is glass (LiquidTab.swift). Kept, not
    /// watched: only its panes read it, and they watch it themselves. As a
    /// StateObject, each frame the glass moved (every frame of a scroll)
    /// drew the whole column again, every space's page of the map with it.
    @State private var lens = LensMotion()
    /// The same for the live pinned square, whose glass is held to the
    /// pins' grid: the rows' room is clipped under it, so the rows' lens
    /// would never see the square's mark.
    @State private var pinLens = LensMotion()

    @State private var landing = false
    /// The width the column had when the edge was picked up.
    @State private var grabbed: CGFloat?
    /// The width while the edge is held. The setting is written once, when
    /// it is let go: written on every step, each one was a write to the
    /// settings and a change heard by every window and all that is in it.
    @State private var live: CGFloat?
    @State private var arcDetent: ArcWidthDetent?
    /// The width while the edge is held, nil once it is let go, for the page
    /// beside the column to follow (see HeldEdges).
    var onDrag: (CGFloat?) -> Void = { _ in }
    @State private var onEdge = false
    /// Counts the times the edge was let go (see ResizeEdgeCursor.release).
    @State private var letGo = 0

    /// A pin, picked up out of the grid — a separate state from the loose
    /// rows above, since the two gestures never happen at once but move on
    /// two different axes.
    /// The neighbouring spaces' own grey, apart from this one's.
    @Namespace private var before


    /// A tab carried over the pins, or a pin over the tabs, and where it
    /// would land (see PinDrop).
    @State private var crossing: PinDrop.Crossing?
    /// Where the blocks are, for working that out.
    @State private var frames = ColumnFrames()
    /// Where each line of the pinned rows is, with pin folders drawn.
    @State private var pinLineFrames = PinLineFrames()
    /// Where a pin carried among the folders would go (see PinTree.place).
    @State private var folderDrop: PinTree.Place?
    /// Where a folder carried by its heading would go (PinTree.folderPlace).
    @State private var folderMove: PinTree.FolderPlace?
    @State private var insertion: RowPlacement?
    @State private var arrangingRows = false
    @State private var liftedGroup: (id: UUID, member: Tab.ID)?
    /// The row in the hand, loose or a group's, from picked up to put down.
    /// `crossing` is not that: it goes while a split is shown or the hand is
    /// over the page, and with groups a row among the others never sets it.
    @State private var heldRow: Tab.ID?
    @State private var arrangingFolders = false
    // On a long run, six extra points per row could carry the row under
    // the mouse right out of the scroll window. Bound the total travel.
    private var rowGap: CGFloat {
        arrangingRows ? Self.gap + min(6, 36 / CGFloat(max(1, browser.tabs.count + browser.tabGroups.count))) : Self.gap
    }
    private var folderGap: CGFloat {
        arrangingFolders || folderDrop != nil ? Self.gap + min(6, 14 / CGFloat(max(1, browser.listedPins.count + browser.pinFolders.count))) : Self.gap
    }
    /// Start with the column's provisional height. Assuming everything
    /// fits builds the entire restored space before the scroll takes over.
    /// Once measured, redraw only when the rows start or stop fitting.
    @State private var measuredFit: Bool?
    private var fits: Bool { measuredFit ?? (rowsHeight <= Self.windowRoom(room.height)) }
    @State private var inColumn = false
    @State private var extensionRows: CGFloat = 0
    /// The space whose row the scroll last went to: another one is a space
    /// coming in, not a tab picked (see the rows' onChange).
    @State private var scrolledSpace: UUID?
    @State private var room = Room()
    fileprivate final class Room {
        var height: CGFloat = .infinity
        var needed: CGFloat = 0
        /// The rows' own height, as last laid out.
        var drawn: CGFloat = 0
        /// The tab in front and the room when the rows last fitted in a
        /// room measured: the column on screen, a plain stack at its top.
        var fitted: (active: Tab.ID?, height: CGFloat)?
        /// When a space last came into the scroll (the rows' onChange).
        var arrived: Date?
    }

    /// A tab's line: taller with roomier tabs turned on, and the tile's
    /// while the column of icons is opened over the page.
    private var rowHeight: CGFloat { titled ? Metrics.iconTile : prefs.sideRow }
    private var arc: Bool { prefs.usesArcSidebar }
    /// The column's width: the setting, or where the edge is while it is held.
    private var width: CGFloat { live ?? prefs.columnWidth }
    private static let gap: CGFloat = 2
    private static let groupInset: CGFloat = 4
    /// A pinned square at its tallest: the classic 34, or, with Roomier
    /// tabs, as much taller as the rows are (36 for 28), so its icon grows
    /// with it (PinSquare draws everything off its shorter edge). Bigger
    /// pinned squares turned off, roomy rows keep the classic 34 (idea 1484).
    static func square(roomy: Bool, squares: Bool = true) -> CGFloat { roomy && squares ? 44 : 34 }
    static let pinGap: CGFloat = 4

    private var onRight: Bool { prefs.sidePosition == .right }
    /// Icons only (SideIcons.swift): tiles for rows, a fixed width, the
    /// lights and the three doors stacked at the top. Opened over the page
    /// from icons (Preferences.iconsOpened) it is laid out the same way, the
    /// titles in the room beside the tiles: nothing down the column moves as
    /// they come or go (idea 1604).
    private var icons: Bool { prefs.iconColumn || titled }
    /// The titles beside the icons, while they are opened over the page.
    private var titled: Bool { prefs.iconsOpened }
    /// The room the squares and the bookmarks keep their places in while the
    /// titles are open: the icons' own, so nothing moves down the column.
    private var laidRoom: CGFloat { (titled ? Metrics.iconColumn : width) - 20 }
    /// The strip the column narrows to (Preferences.narrowStrip): icons
    /// only without back, forward and reload unless Settings asks for them
    /// (stripHelm), and its edge still there to pull it back out.
    private var strip: Bool { prefs.narrowStrip }
    /// The strip's buttons under the lights, before the pins, with Buttons
    /// at the top; otherwise at its foot, after the tabs.
    private var stripUp: Bool { strip && prefs.doorsUp }
    /// Back, forward and reload one above the other under the lights: with
    /// icons only, and in the strip when Settings asks (stripHelm); not with
    /// them up above the page with the address.
    private var iconHelm: Bool { (!strip || prefs.stripHelm) && !prefs.toolbar }
    /// A window that leaves its pins out leaves the rest of the column's
    /// furniture out with them: a foot of extensions alone (no spaces,
    /// bookmarks or downloads), always at the foot, never up by the lights,
    /// and no bookmarks bar. Back, forward and reload, the address, the
    /// space's name, the open tabs and the extensions some pages need are
    /// what stay (see Pinless.swift). The extensions go where Settings puts
    /// them, as in any window: by the address, with the puzzle at the foot.
    private var bare: Bool { browser.hidesPins }
    private var headed: Bool { SideBar.headed(asked: browser.showsSpaceHeading, bare: bare, spaces: prefs.usesSpaces) }
    /// Whether the space's name stands over its rows: asked for, or in a
    /// window that leaves its pins out, where nothing else says it. With
    /// Spaces off there is no space to name: "Personal" stayed there.
    static func headed(asked: Bool, bare: Bool, spaces: Bool) -> Bool { spaces && (asked || bare) }
    /// Whether that foot has anything to show: pinned extensions not up by
    /// the address, or the puzzle.
    private var bareFoot: Bool {
        !prefs.toolbar && (prefs.footPuzzle || !prefs.extensionsAtAddressShown)
    }
    /// The foot's doors one above the other, and the margin under them.
    private var stackedDoors: CGFloat {
        let counted = CGFloat(SideFoot.doors(prefs, browser.gauge, hanging: browser.downloadsHanging, spaces: SpaceButtons.count(for: browser), dot: browser.showsSpaces)) * 28 + 8
        // With pinned extensions stacked over the puzzle (#2117), what
        // the foot measures is the more.
        return max(counted, prefs.toolbar ? 0 : stackedFoot)
    }
    /// The stacked foot's height as drawn, with icons only (foot).
    @State private var stackedFoot: CGFloat = 0
    /// With icons only, the band the stacked lights take: gone in full
    /// screen, with them, unless Search draws them there (idea 1679).
    private var lightsBand: CGFloat { browser.lightsAway ? 8 : Metrics.iconLights }
    /// What sits above the pins: the lights' band, and with icons only the
    /// three doors under it.
    private var top: CGFloat {
        !icons ? Metrics.strip + (helmBelow ? SideBar.helmRow : 0)
            : lightsBand + (iconHelm ? Metrics.helmDoors(prefs) + 8 : 0) + (stripUp && !bare ? stackedDoors : 0)
    }
    private var innerEdge: Alignment { onRight ? .leading : .trailing }

    /// The window's buttons' corner: gone in full screen, where macOS takes
    /// them away, and back, forward and reload move up to the edge (idea 184);
    /// kept for Search's own there when Settings asks (idea 1679).
    private var lights: CGFloat {
        SideBar.lights(width, lightsAway: browser.lightsAway, fold: fold, prefs: prefs)
    }
    /// The fold door, where it fits (SideBar.folds).
    private var fold: Bool { SideBar.folds(prefs, width: width, lightsAway: browser.lightsAway) }

    /// Back, forward and reload in a row of their own under the lights: the
    /// column too narrow for them beside the lights (SideBar.helmBelow).
    private var helmBelow: Bool { !icons && SideBar.helmBelow(width, lightsAway: browser.lightsAway, prefs: prefs) }
    /// Back, forward and reload spaced out across the lights' row, in full
    /// screen (SideBar.spreadsUp).
    private var spreadUp: Bool {
        SideBar.spreadsUp(width, lightsAway: browser.lightsAway, fold: fold, doorsTop: doorsTop, prefs: prefs)
    }
    /// What of the lights' row back, forward and reload take: nothing, gone
    /// down to their own row.
    private var rowHelm: CGFloat { helmBelow ? 0 : Metrics.helm(prefs) }

    /// What is left of the lights' row right of back, forward and reload.
    private var beyondHelm: CGFloat { SideBar.beyondHelm(width, lightsAway: browser.lightsAway, fold: fold, prefs: prefs) }
    /// The room right of the helm at the width let go at, for the doors up
    /// there: how many pinned extensions show, not changing under the pointer.
    private var upRoom: CGFloat {
        max(SideBar.beyondHelm(prefs.columnWidth, lightsAway: browser.lightsAway,
                               fold: SideBar.folds(prefs, width: prefs.columnWidth, lightsAway: browser.lightsAway), prefs: prefs), SideFoot.keptWidth(prefs, spaces: SpaceButtons.count(for: browser), dot: browser.showsSpaces))
    }
    private var doorsUp: Bool {
        SideBar.doorsUp(prefs, width: width, lightsAway: browser.lightsAway, spaces: SpaceButtons.count(for: browser), dot: browser.showsSpaces)
    }
    /// Where the doors are: up in the lights' row or down at the foot. Not
    /// doorsUp itself: while the edge is held, the doors up there stay up as
    /// it pushes them under the helm, and only go once they are under it
    /// all; let go, they stay only if they fit (settleDoors).
    @State private var drawnUp: Bool?
    private var doorsTop: Bool { !bare && (drawnUp ?? doorsUp) }
    private var doorsFoot: Bool { !doorsTop }
    /// Room past what the doors need before, with the edge held, they come
    /// back up: on the line itself, they went up and down with the pointer.
    private static let doorsSlack: CGFloat = 12
    /// One end going, quickly, and the other coming after it, slower: at
    /// once, both were half there together and the doors blinked. Short and
    /// plain, so it is seen to happen and not watched. The rows' end makes
    /// room back down at this pace too.
    private static var doorsOut: Animation? {
        Motion.reduced ? nil : .easeIn(duration: 0.1)
    }
    /// The top fading back in, after the foot has gone.
    private static var doorsIn: Animation? {
        Motion.reduced ? nil : .easeOut(duration: 0.5).delay(0.1)
    }
    /// The foot rising from under the column's edge with the rows' end:
    /// soft to start and to stop, so the rise itself is what is seen.
    private static var footIn: Animation? {
        Motion.reduced ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.45)
    }
    /// The foot's height in a row: its doors and the margin beneath.
    private static let footBox: CGFloat = 26 + 10
    /// The air above the foot the space's name shows in, after a switch
    /// (SpaceDot): the pill, and the shadow around it.
    private static let nameRoom: CGFloat = 44
    /// How far the strip's edge is pulled before the titles come back.
    static let stripPull: CGFloat = 24

    /// The edge held where it would make the column `wanted` wide: the width
    /// to draw it at, any width from the least to the most, as Chrome's
    /// vertical tabs give; or, narrowing to icons and pulled on past the
    /// least to the line, the strip (no width held; the strip's is fixed) —
    /// the same in either direction while it is held. Between the line and
    /// the least the column stays at the least.
    static func held(_ wanted: CGFloat, narrows: Bool) -> (narrow: Bool, width: CGFloat?) {
        if narrows, wanted < Metrics.narrowLine { return (true, nil) }
        return (false, min(Metrics.sideMax, max(Metrics.sideMin, wanted)))
    }

    /// The least room the lights keep with back, forward and reload beside
    /// them: what they had at 176, the column's least width before it went
    /// down to sideMin, the back door's box clear of the zoom button.
    static let lightsBeside: CGFloat = 70
    /// The row back, forward and reload have under the lights when they go
    /// there: the doors, and the air under them before the first row.
    static let helmRow: CGFloat = 32
    /// Whether back, forward and reload go down to a row of their own under
    /// the lights: the column too narrow for them beside the lights, as it
    /// is under about 176. In full screen, with no lights, they keep the
    /// row, unless the extensions button is up there too and doesn't fit
    /// (topPuzzle); with none of them shown, or up above the page, there is
    /// nothing to move.
    @MainActor static func helmBelow(_ width: CGFloat, lightsAway: Bool, prefs: Preferences) -> Bool {
        let doors = Metrics.helmDoors(prefs)
        // With the puzzle in this row, full screen drops the helm too when
        // the puzzle doesn't fit beside it; without it, that is never so.
        let puzzle = topPuzzle(prefs)
        if lightsAway && puzzle == 0 { return false }
        return doors > 0 && width - 20 - doors - puzzle < (lightsAway ? 0 : lightsBeside)
    }
    /// The extensions' puzzle in the lights' row (Preferences.extensionsAtTopShown): its door and nothing
    /// before macOS 15.4, where the row draws none.
    // shortcut: reserves 26 pt even with no extension installed; pass Extensions.of(profile).installed like puzzleDrawn (Side.swift ~2807) if that room matters
    @MainActor static func topPuzzle(_ prefs: Preferences) -> CGFloat { prefs.extensionsAtTopShown ? 26 : 0 }
    /// Whether back, forward and reload space out across the lights' row
    /// when Settings asks (#2335), as they do across their own row under the
    /// lights. Only in full screen, where the lights are gone and the doors
    /// keep that row rather than go down, and as narrow as the column is
    /// where beside the lights they would. Not with the fold door at the
    /// row's start, Buttons at the top's buttons at its end, or the doors
    /// up above the page with the address: the row isn't theirs to share
    /// out then. Narrower than the fold door fits (folds), it gives way, and
    /// they spread.
    @MainActor static func spreadsUp(_ width: CGFloat, lightsAway: Bool, fold: Bool, doorsTop: Bool, prefs: Preferences) -> Bool {
        prefs.evenHelm && lightsAway && !prefs.toolbar && !fold && !doorsTop
            && helmBelow(width, lightsAway: false, prefs: prefs)
    }
    /// Back, forward and reload's doors as the lights' row has them: none
    /// when they have gone down under it.
    @MainActor static func rowHelmDoors(_ width: CGFloat, lightsAway: Bool, prefs: Preferences) -> CGFloat {
        helmBelow(width, lightsAway: lightsAway, prefs: prefs) ? 0 : Metrics.helmDoors(prefs)
    }

    /// `prefs`: back, forward and reload as Settings leaves them (idea 815).
    @MainActor static func beyondHelm(_ width: CGFloat, lightsAway: Bool, fold: Bool = false, prefs: Preferences) -> CGFloat {
        width - 20 - lights(width, lightsAway: lightsAway, fold: fold, prefs: prefs) - foldDoor(fold)
            - (helmBelow(width, lightsAway: lightsAway, prefs: prefs) ? 0 : Metrics.helm(prefs))
    }
    /// The room left of the fold door, or of back, forward and reload, for
    /// the window's buttons: what the row has after the doors, up to
    /// sideLights. Not counting the fold door, it ran 30 points past the
    /// column's end once narrowed, and the column, centred, slid its rows
    /// off the left and the door under the zoom button (idea 1010).
    @MainActor static func lights(_ width: CGFloat, lightsAway: Bool, fold: Bool, prefs: Preferences) -> CGFloat {
        lightsAway ? 0 : max(0, min(Metrics.sideLights, width - 20 - rowHelmDoors(width, lightsAway: lightsAway, prefs: prefs) - topPuzzle(prefs) - foldDoor(fold)))
    }
    /// The fold door, when asked for, only where it fits clear of the zoom
    /// button (Metrics.sideLightsLeast): narrower, it goes, as Safari's does,
    /// and ⌘S and the column's menu still fold the column.
    @MainActor static func folds(_ prefs: Preferences, width: CGFloat, lightsAway: Bool) -> Bool {
        guard prefs.foldButton else { return false }
        let room = width - 20 - rowHelmDoors(width, lightsAway: lightsAway, prefs: prefs) - topPuzzle(prefs) - foldDoor(true)
        // In full screen the lights are gone: the fold door and the three
        // doors share the row alone, and at the least width the three fill
        // it, so the fold door gives way there as it does beside the lights.
        return lightsAway ? room >= 0 : room >= Metrics.sideLightsLeast
    }
    /// The door that folds the column away, between the lights and back
    /// (FoldDoor), when it is asked for: one door and the air after it.
    static func foldDoor(_ shown: Bool) -> CGFloat { shown ? 26 + 4 : 0 }
    /// The foot's doors up in the lights' row (Preferences.doorsUp): only
    /// with titles, and only where the doors that always show fit there —
    /// downloads counted whether running or not, so a download starting
    /// doesn't send them all back down.
    @MainActor static func doorsUp(_ prefs: Preferences, width: CGFloat, lightsAway: Bool, spaces: Int = 0, dot: Bool = true) -> Bool {
        // Not with the icons opened over the page: their column keeps the
        // doors at their foot, so nothing goes up as the titles come.
        prefs.doorsUp && prefs.sidebar && !prefs.iconColumn && !prefs.iconsOpened
            && !helmBelow(width, lightsAway: lightsAway, prefs: prefs)
            && beyondHelm(width, lightsAway: lightsAway, fold: folds(prefs, width: width, lightsAway: lightsAway), prefs: prefs)
                >= SideFoot.keptWidth(prefs, spaces: spaces, dot: dot)
    }

    var body: some View {
        let _ = Bench.count("sidebar")
        ZStack(alignment: .top) {
            // Not under the card for a new space: it isn't made of views that
            // would take the click first.
            // A right-click anywhere in the column with nothing of its own
            // there — under the tabs, between groups, the band at the top,
            // round the foot's buttons — brings up the column's menu.
            DragStrip(reserved: 0, below: browser.makingSpace ? .greatestFiniteMagnitude : rowsEnd, onDoubleClick: { browser.newTabByHand() },
                      menu: browser.makingSpace ? nil : columnMenu, moves: !browser.prefs.columnStill)

            // The band the lights sit in is this mode's title bar: the window
            // is dragged by it and a double-click fills the screen with it,
            // everywhere but over the three doors, which take their own
            // clicks. The lights are the title bar's own and answer first.
            // In full screen, with Settings asking, the buttons themselves
            // are Search's, laid over the band (FullScreenLights, idea 1679).
            if icons {
                DragStrip(menu: columnMenu)
                    .frame(height: lightsBand)
                    .overlay { if browser.ownLights, !browser.lightsInToolbar { FullScreenLights(vertical: true) } }
            } else {
                HStack(spacing: 0) {
                    DragStrip(menu: columnMenu)
                        .frame(width: 10 + lights)
                        .overlay { if browser.ownLights, !browser.lightsInToolbar { FullScreenLights(vertical: false) } }
                    // Back, forward and reload's, as tall as they are: above
                    // and below them the band is still title bar.
                    DragStrip(reserved: SideBar.foldDoor(fold) + rowHelm, band: 30, menu: columnMenu)
                        .frame(width: SideBar.foldDoor(fold) + rowHelm)
                    // The doors, when they are up here, at its far end.
                    DragStrip(trailing: doorsTop ? upRoom + 10 : SideBar.topPuzzle(prefs) > 0 ? SideBar.topPuzzle(prefs) + 10 : 0,
                              band: doorsTop || SideBar.topPuzzle(prefs) == 0 ? nil : 30, menu: columnMenu)
                }
                .frame(height: Metrics.strip)
            }

            VStack(alignment: .leading, spacing: 0) {
                // The traffic lights' corner, with back, forward and reload
                // sitting right of them — the same three doors as the top
                // bar, moved beside the lights since there's no far end of a
                // row to put them at in this mode.
                if icons {
                    // The lights stacked in their band (Lights, vertical),
                    // the three doors one above the other under them.
                    Color.clear.frame(height: lightsBand)
                    if iconHelm {
                        // Opened over the page from the icons, the doors keep
                        // their column: they move neither across nor down as
                        // the titles come (idea 1604).
                        Helm(browser: browser, vertical: true)
                            .frame(maxWidth: titled ? Metrics.iconColumn - 20 : .infinity)
                            .padding(.bottom, 8)
                    }
                    if stripUp, !bare { foot }
                } else {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: lights)
                        if fold {
                            FoldDoor(browser: browser, right: prefs.sidePosition == .right)
                                .padding(.trailing, SideBar.foldDoor(true) - 26)
                                .transition(.opacity)
                        }
                        // Gone up to the row above the page, with the address,
                        // or down to its own row under the lights: it fades
                        // between the two as the rows move.
                        if !prefs.toolbar, !helmBelow { Helm(browser: browser, spread: spreadUp).transition(.opacity) }
                        if !spreadUp || helmBelow { Spacer(minLength: 0) }
                        if prefs.extensionsAtTopShown { ExtensionSlot(browser: browser, edge: .bottom, room: 0).transition(.opacity) }
                    }
                    .frame(height: Metrics.strip)
                    // The fold door coming and going, and the room the lights
                    // take widening by its door, on the column's own glide: it
                    // went at once and the lights with it, a step under a
                    // pointer that was still moving.
                    .animation(Motion.glide, value: fold)
                    // In full screen, the doors spreading out across the
                    // row as the edge is pulled under 176, or past where the
                    // fold door gives way, and back, on the same glide: at
                    // once, reload jumped half the row under the pointer.
                    .animation(Motion.glide, value: spreadUp)
                    // At the column's far end, fading out as the foot rises,
                    // and back (settleDoors). Laid over the row, the width
                    // let go at, not the one held: sized to the edge as it
                    // moved, they were laid out again at every frame of it.
                    .overlay(alignment: .trailing) {
                        if prefs.doorsUp, !bare {
                            SideFoot(browser: browser, prefs: prefs, gauge: browser.gauge, up: true, live: doorsTop, width: upRoom)
                                .fixedSize()
                                .opacity(doorsTop ? 1 : 0)
                                .animation(doorsTop ? SideBar.doorsIn : SideBar.doorsOut, value: doorsTop)
                                .allowsHitTesting(doorsTop)
                                .accessibilityHidden(!doorsTop)
                        }
                    }
                    // Too narrow for them beside the lights: back, forward
                    // and reload in a row of their own under them, from the
                    // rows' first edge, as a narrow toolbar wraps.
                    if helmBelow {
                        HStack(spacing: 0) {
                            // Or, when Settings asks, each in an equal share
                            // of the row, over the pinned squares (#2335).
                            Helm(browser: browser, spread: prefs.evenHelm)
                            if !prefs.evenHelm { Spacer(minLength: 0) }
                        }
                        .frame(height: SideBar.helmRow, alignment: .top)
                        // In from under the lights, as the rows make room.
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    // The page's address, when it is to be in sight here and
                    // not above the page (Toolbar).
                    if prefs.addressLine && !prefs.toolbar {
                        let atAddress = prefs.extensionsAtAddressShown
                        AddressLine(browser: browser, height: prefs.sideRow, towardsWindow: false,
                                    trailing: atAddress ? AnyView(ExtensionsAtAddress(browser: browser, width: width - 20,
                                                                                     beside: true, shown: inColumn || onEdge || browser.folded)) : nil)
                            .padding(.bottom, arc ? 8 : 6)
                            // Its suggestions hang over the rows below.
                            .zIndex(1)
                        if atAddress {
                            ExtensionsAtAddress(browser: browser, width: width - 20, beside: false)
                                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { extensionRows = $0 }
                        }
                    }
                }

                // The spaces side by side, as pages: two fingers sideways move
                // the one on screen and the next one together, the next one
                // coming in as this one goes, with nothing between them.
                pages
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { [browser] in browser.columnRows = $0 }
                    .modifier(ColumnPagePush(browser: browser, width: width))

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            // Back, forward and reload going down under the lights or back
            // up beside them as the edge passes 176, and the rows moving down
            // with them: on the column's own glide, so a drag across the
            // threshold moves the buttons and the rows together, rather than
            // stepping while the pointer is still moving.
            .animation(Motion.glide, value: helmBelow)
            // Clear of the foot, which sits over the sidebar's bottom edge,
            // and of what plays in another tab, over the foot.
            // The rows' end with the foot, as it rises and goes: this inset
            // alone animated, not the rows under it, which only take it.
            .animation(doorsFoot ? SideBar.footIn : SideBar.doorsOut) {
                $0.modifier(EndInset(bottom: footHeight))
            }
            .padding(.bottom, CGFloat(browser.players.count) * (rowHeight + SideBar.playerGap)
                     + (spotifyHere ? SpotifyRow.height(prefs: prefs) + SideBar.playerGap : 0)
                     + (!icons ? agentCards : 0)
                     + (updateHere ? rowHeight + SideBar.playerGap : 0))

            VStack(spacing: 0) {
                Spacer()
                // A coding agent allowed in this window: its card and Stop,
                // in the column rather than over the page (AgentBanner).
                if agentHere, !icons {
                    AgentStatus(browser: browser, style: .row, spacing: SideBar.playerGap)
                        .padding(.horizontal, 10)
                        .padding(.bottom, SideBar.playerGap)
                        .transition(.opacity)
                }
                // One row for each tab playing out of sight, the newest on top.
                ForEach(browser.players, id: \.id) { tab in
                    if prefs.expandPlayers {
                        HoverPlayer(height: prefs.sideRow) {
                            PlayerRow(browser: browser, prefs: prefs, tab: tab, bordered: false)
                        } detail: { dragging in
                            WebPlayerDetail(browser: browser, tab: tab, dragging: dragging)
                        }
                            .padding(.horizontal, 10)
                            .padding(.bottom, SideBar.playerGap)
                            .transition(.opacity)
                    } else {
                        PlayerRow(browser: browser, prefs: prefs, tab: tab)
                            .padding(.horizontal, 10)
                            .padding(.bottom, SideBar.playerGap)
                            .transition(.opacity)
                    }
                }
                // The Spotify app's song, beside the tabs' rows (Spotify.swift).
                if spotifyHere {
                    if prefs.expandPlayers {
                        HoverPlayer(height: SpotifyRow.height(prefs: prefs)) {
                            SpotifyRow(prefs: prefs, player: spotify, bordered: false)
                        } detail: { dragging in
                            SpotifyPlayerDetail(player: spotify, dragging: dragging)
                        }
                            .padding(.horizontal, 10)
                            .padding(.bottom, SideBar.playerGap)
                            .transition(.opacity)
                    } else {
                        SpotifyRow(prefs: prefs, player: spotify)
                            .padding(.horizontal, 10)
                            .padding(.bottom, SideBar.playerGap)
                            .transition(.opacity)
                    }
                }
                // A newer Search waiting: "Update ready" and Restart, just
                // above the doors (UpdateNotice).
                // With icons only, a tile of its own, as wide as the tabs'.
                if updateHere {
                    Group {
                        if icons {
                            HStack(spacing: 0) {
                                UpdateNoticeTile(prefs: prefs)
                                if titled { Spacer(minLength: 0) }
                            }
                        } else {
                            UpdateNoticeRow(prefs: prefs)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, SideBar.playerGap)
                    .transition(.opacity)
                }
                // Up from under the column's edge as the top goes, with the
                // rows' end: moved, not resized, as the edge held resizes it
                // every frame; by Rise, as a plain offset only jumped there.
                // Going, its room shuts at once and it is gone with it.
                // The strip's buttons are up under the lights instead.
                if bare ? bareFoot : !stripUp {
                    HStack(spacing: 0) {
                        foot
                            // Opened from the icons, the foot keeps their
                            // column: its doors come and go without moving
                            // across (idea 1604).
                            .frame(width: titled ? Metrics.iconColumn : nil)
                            // As far as the rows' end moves (10 to footBox), so the
                            // two go up together, the doors just under the edge.
                            .modifier(Rise(y: doorsFoot ? 0 : SideBar.footBox - 10))
                            .animation(SideBar.footIn, value: doorsFoot)
                            .frame(height: icons ? nil : doorsFoot ? SideBar.footBox : 0, alignment: .top)
                            // Room above for the space's name, which shows over
                            // the rows for a moment after a switch (SpaceDot).
                            .clipShape(FootClip(headroom: doorsFoot ? SideBar.nameRoom : 0))
                            .transaction(value: doorsFoot) { $0.animation = nil }
                            .allowsHitTesting(doorsFoot)
                            .accessibilityHidden(!doorsFoot)
                        if titled { Spacer(minLength: 0) }
                    }
                }
            }
        }
        // The doors gone up beside the lights: the button for every space
        // side by side stays at the column's lower first corner on its own.
        .overlay(alignment: onRight ? .bottomTrailing : .bottomLeading) {
            if doorsTop, !icons {
                SpreadDoor(browser: browser).padding([.horizontal, .bottom], 10)
            } else if bare, !bareFoot, !prefs.toolbar {
                // Extensions at the address with the button hidden leave a
                // pinless window no foot, and View › Extensions would fall
                // back to Settings without an anchor in the window.
                ExtensionSlot(browser: browser, edge: onRight ? .leading : .trailing,
                              room: 0, puzzle: false, live: true)
                    .frame(width: 0, height: 0)
                    .padding([.horizontal, .bottom], 10)
            }
        }
        .onChange(of: width) { _, _ in settleDoors() }
        .onChange(of: live == nil) { _, _ in settleDoors() }
        // Bench "edgetime": the edge held at a width, or let go (nil).
        .onReceive(NotificationCenter.default.publisher(for: Bench.edgeHeld)) { note in
            guard Store.testing else { return }
            live = note.object as? CGFloat
            grabbed = live == nil ? nil : grabbed ?? prefs.columnWidth
            arcDetent = nil
            onDrag(live)
        }
        .onChange(of: doorsUp) { was, _ in
            // Where they were drawn, kept from here on: left to doorsUp,
            // they were already at the other end by the time settleDoors
            // looked, and went there without moving.
            if drawnUp == nil, !icons, prefs.doorsUp, prefs.sidebar {
                drawnUp = was
            }
            settleDoors()
        }
        .onChange(of: icons) { _, _ in
            // Into icons only or out of it, the doors are simply where they go.
            drawnUp = nil
        }
        .environment(\.greys, greys)
        .environment(\.arcSidebar, arc)
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .onHover { inColumn = $0 }
        // ⌘S to icons only while the edge is held takes the edge away, and
        // its gesture ends without onEnded: let go of the held width too.
        .onChange(of: icons) { _, now in
            // Narrowed to the strip by the edge itself: still held.
            guard now, live != nil, !strip else { return }
            live = nil
            grabbed = nil
            arcDetent = nil
            onDrag(nil)
        }
        // Gone while the edge is held (hidden, or the pane changed), the
        // gesture never ends: let go of the held width, or the page stays
        // laid out at it until the next pull.
        .onDisappear {
            guard live != nil else { return }
            live = nil
            grabbed = nil
            arcDetent = nil
            onDrag(nil)
        }
        // Rows on their way to or from another space stay in the column.
        .clipped()
        .spaceDragNames(onRight: onRight)
        .onAppear { SpaceSwipe.shared.start(for: browser) }
        .background {
            let overHome = browser.homeBehindChrome && !browser.folded
            ZStack {
                // The arrow is the column's own while it lies over a page
                // (see CursorGround): the page's I-beam last set stayed on it
                // until a click.
                CursorGround()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                // On glass the window's ground shows through (Glass.swift).
                if browser.columnGlass {
                    GlassGround(prefs: prefs, look: browser.wash, frosted: true, mix: browser.washMix)
                } else if browser.homeCanShow && !browser.folded {
                    HomeBlend(mix: browser.washMix, atRest: overHome) {
                        if browser.columnGround { onFrame ? Palette.frame : Palette.ground }
                    } home: {
                        Palette.ground.opacity(HomeBackground.chromeTint)
                    }
                } else if browser.columnGround {
                    onFrame ? Palette.frame : Palette.ground
                }
                if landing { greys.hover }
                // The space's colour, if it has one: over the ground, so the
                // column stays opaque and folded out over the page it brings
                // the same wash along. On glass the glass wears it.
                if browser.columnGround { SpaceWash(look: browser.folded ? browser.wash : browser.chromeWash, mix: browser.washMix) }
                if prefs.splitView {
                    SplitDropZone(browser: browser, tab: nil, kind: .strip)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .overlay(alignment: innerEdge) {
            if Self.edgeLine(onFrame: onFrame, onGlass: browser.glassUnder,
                             homeBehind: browser.homeBehindChrome, folded: browser.folded) {
                Rectangle().fill(Palette.hairline).frame(width: 1)
            }
        }
        // A fixed width with icons only: nothing to pull. The strip keeps
        // its edge, to be pulled back out to titles.
        .overlay(alignment: innerEdge) { if !icons || strip { edge } }
        .coordinateSpace(name: "side")
        .onDrop(of: [.url, .text], isTargeted: $landing) { providers, point in
            takeDrop(providers, at: point)
        }
        // Another space's row comes in all at once, as a swipe lands it
        // (SpaceSwipe.slide): the glide and settle below, made for a tab or
        // two moving, took every row of both spaces out and in, the longer
        // the row the slower. Inside them, so it has the last word; and
        // over the rows' own, so a row given another space's tab (see
        // Browser.rowKey) takes it at once, rather than fading its title
        // over and gliding the ground of the tab in front across from the
        // row that had it.
        .transaction(value: browser.spaceID) {
            $0.animation = nil
            $0.disablesAnimations = true
        }
        .animation(Motion.quick, value: landing)
        .animation(Motion.quick, value: browser.players.map(\.id))
        .animation(Motion.quick, value: spotifyHere)
        .animation(Motion.quick, value: prefs.spotifyRowStyle)
        // Only the live ground glides on a switch, not the whole column.
        .animation(Motion.glide, value: browser.foldedPicks)
        .animation(Motion.glide, value: browser.editingTab)
        .animation(Motion.settle, value: browser.tabs.map(\.id))
        .animation(Motion.settle, value: browser.pinnedCount)
        // The last square made the first row changes nothing in the row's
        // order; only how many of each there are.
        .animation(Motion.settle, value: browser.listedPins.count)
    }

    /// The column's menu, for a right-click where nothing else has one.
    private var columnMenu: () -> NSMenu? {
        let browser = self.browser
        return { [weak browser] in browser.map { ColumnMenu.make(for: $0) } }
    }

    /// Four 47pt tiles, three 8pt gaps and the column's two 10pt insets.
    /// A narrow magnetic band, with continuous shoulders: the edge is at
    /// the exact grid width within 2pt, and follows the hand again at 8pt.
    /// Neither shoulder repays withheld travel in a single frame.
    /// The accent is a separate state: picking up an edge already at the
    /// stop is not entering it, so moving away never starts the accent.
    struct ArcWidthDetent: Equatable {
        private var armed: Bool
        private let rawOffset: CGFloat
        private(set) var accented = false
        private static let capture: CGFloat = 2
        private static let rearm: CGFloat = 4
        private static let shoulder: CGFloat = 8

        init(start: CGFloat) {
            let delta = start - Metrics.side
            let distance = abs(delta)
            armed = distance > 0
            // A width saved partway along a shoulder is a displayed
            // position, not a raw drag coordinate. Start from its inverse
            // so picking it up again does not shift it under the pointer.
            let adjustment = distance > 0 && distance < Self.shoulder
                ? Self.capture * (1 - distance / Self.shoulder) : 0
            rawOffset = delta < 0 ? -adjustment : adjustment
        }

        mutating func width(_ wanted: CGFloat, tap: () -> Void) -> CGFloat {
            let adjusted = wanted + rawOffset
            let delta = adjusted - Metrics.side
            let distance = abs(delta)
            if distance <= Self.capture {
                if armed {
                    armed = false
                    accented = true
                    tap()
                }
                return Metrics.side
            }
            accented = false
            if distance >= Self.rearm { armed = true }
            guard distance < Self.shoulder else { return adjusted }
            // The curve is continuous at both boundaries. Even coalesced
            // input cannot move farther than 4/3 of the pointer's travel.
            let travel = (distance - Self.capture) * Self.shoulder / (Self.shoulder - Self.capture)
            return Metrics.side + (delta < 0 ? -travel : travel)
        }
    }

    private var alignsGrid: Bool { arc && prefs.pinSize == .compact }

    /// The column's edge: pull it to make the column wider or narrower,
    /// double-click it to put it back. The whole edge takes the pointer; on
    /// it, a small pill shows in the middle (see Grip) so the edge says it
    /// can be taken before it is. Edge to edge, the pill sits on the page's
    /// hairline; as cards, in the gap before the page.
    private var edge: some View {
        let pulling = alignsGrid && grabbed != nil
        let accented = pulling && (arcDetent?.accented ?? false)
        return EdgeGrip(lit: !pulling && (onEdge || grabbed != nil))
            .frame(maxHeight: .infinity)
            .overlay {
                if pulling {
                    Capsule()
                        .fill(colourScheme == .dark ? Color.white : Color.black)
                        .opacity(accented ? 0.8 : 0.4)
                        .frame(width: accented ? 2 : 1)
                        .frame(width: 2)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                        .animation(accented ? Motion.quick : nil, value: accented)
                        .transition(.identity)
                }
            }
            // The pill where it was with the old 9 wide edge.
            .offset(x: onFrame ? (onRight ? -1.5 : 1.5) : (onRight ? 2.5 : -2.5))
            // 12 wide: as cards, over the whole gap before the page and 4
            // into the column; edge to edge, 4 into the column and the rest
            // over the page's own edge. 9 wide, it was easy to miss.
            .frame(width: 12)
            .contentShape(Rectangle())
            .resizeEdge(release: letGo) { over in onEdge = over }
            .offset(x: onFrame ? 0 : onRight ? -Metrics.cardGap : Metrics.cardGap)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        // Held, the page under the pointer never takes the
                        // cursor back.
                        NSCursor.resizeLeftRight.set()
                        // Taken from the strip, as if a little short of the
                        // line: a short pull brings the titles back, where
                        // the strip's own width would need a long one.
                        if grabbed == nil {
                            grabbed = strip ? Metrics.narrowLine - SideBar.stripPull : prefs.columnWidth
                            arcDetent = nil
                        }
                        let delta = onRight ? -value.translation.width : value.translation.width
                        let start = grabbed ?? prefs.columnWidth
                        var wanted = start + delta
                        if alignsGrid {
                            var detent = arcDetent ?? ArcWidthDetent(start: live ?? start)
                            wanted = detent.width(wanted) {
                                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                            }
                            if arcDetent != detent { arcDetent = detent }
                        } else if arcDetent != nil {
                            arcDetent = nil
                        }
                        let held = SideBar.held(wanted, narrows: prefs.narrowsToIcons)
                        if held.narrow != prefs.narrowed, prefs.narrowsToIcons {
                            // The strip comes and goes on the column's own
                            // glide: its width, the rows and the foot with
                            // it. Set at once, the column went from the least
                            // width to the strip in a frame while the pointer
                            // was still pulling it.
                            withAnimation(Motion.glide) {
                                prefs.narrowed = held.narrow
                                live = held.width
                                onDrag(live)
                            }
                        } else {
                            live = held.width
                            onDrag(live)
                        }
                    }
                    .onEnded { _ in
                        if let live { prefs.sideWidth = live }
                        live = nil
                        grabbed = nil
                        arcDetent = nil
                        letGo += 1
                        onDrag(nil)
                    }
            )
            .modifier(OneClick(double: true) {
                withAnimation(Motion.settle) {
                    prefs.narrowed = false
                    prefs.sideWidth = Metrics.side
                }
            })
            .animation(pulling ? nil : Motion.quick, value: onEdge)
    }

    // MARK: - the spaces, as pages

    /// Where the space on screen sits among them: one past the last while
    /// the card for a new one is up.
    private var spaceAt: Int {
        browser.makingSpace ? browser.spaces.count : (browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0)
    }

    private var pages: some View {
        ZStack(alignment: .topLeading) {
            // Standing still, out of sight while a swipe moves this space's
            // rows in the map in its place (others): every row of a long
            // space moved a frame at a time, all its views were placed
            // again at each, and the rows lagged the fingers.
            // The card for a new space moves itself: there is none in the map.
            if browser.makingSpace {
                page(spaceAt, pill: pill)
                    .modifier(SwipeShift(offset: browser.spaceSwipeOffset, across: true))
            } else {
                page(spaceAt, pill: pill)
                    .modifier(SwipeHides(side: browser.swipeSide))
            }
            // Apart from this space's own rows: those, made again as the
            // swipe set off and as it ended, held the rows back from the
            // fingers for up to a tenth of a second.
            //
            // Not while the edge is held: out of sight then, as no swipe
            // comes, every space's rows in it were laid out again at each
            // width the edge went through, and it lagged the pointer (Bench
            // "edgetime": a frame in ten 30–120ms, now 12ms). Made again as
            // it is let go, in the time the column's own rows take anyway.
            // Nor while ⌘S takes the column to icons only or back
            // (Browser.columnTurning), for the same reason (idea 927).
            if live == nil, !browser.columnTurning { SwipeSided(side: browser.mapDrawn) { _ in others } }
        }
        // The card for a new space, with its field, only while the fingers
        // bring it. Over the pages, not among them: among them, each swipe's
        // start laid them all out again.
        .overlay(alignment: .topLeading) {
            SwipeCard(side: browser.swipeSide, browser: browser, at: spaceAt, width: width)
        }
        // The ring that closes as a stroke goes far enough to bring it, at
        // the edge it comes in from (#1757).
        .overlay { CardRing(pull: browser.cardPull) }
            // The pages are the column's whole width, each with its own margin.
            .padding(.horizontal, -10)
            // The room there is, and never more: another space's rows, drawn
            // whole while they pass, run on past the foot rather than making the
            // column taller than the window. With no minimum, a long space coming
            // in made it so, and the column, centred, lost its top and its foot
            // until the swipe was done (#1024).
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
    }

    /// The map: every space's rows, for the swipe to move along. Drawn
    /// again only as its spaces' rows change or a space comes out of its
    /// order (Browser.mapDrawn), not as a swipe sets off: all its pages made
    /// again then, the rows started a few frames late.
    private var others: some View {
        let width = self.width
        let offset = browser.spaceSwipeOffset
        let at = spaceAt
        return ZStack(alignment: .topLeading) {
            // The map: every space's rows, this one's too, each made once
            // and kept out of sight, side by side in the spaces' order, the
            // swipe moving along them (SpaceSwipe.bring). Made as one came in
            // instead, beside the space landed on, they were built in the
            // step that took it — up to a third of a second in which nothing
            // answered — and for a space further along, in the first step of
            // the slide too. Only those in sight are moved (SwipeShift's
            // park); the rest stand still out of sight, not drawn again at
            // every frame of a slide.
            let rows = browser.spaces.map { mapRow($0.id) }
            let shared = rows.map(sharedRows)
            let placed = mapPages(at: at)
            let slots = Dictionary(placed.map { ($0.slot, $0.index) }) { first, _ in first }
            ForEach(placed) { entry in
                let index = entry.index, slot = entry.slot
                let held = { (other: Int) in slots[other].map { SideBar.sameLead(shared[index], shared[$0]) } ?? 0 }
                mapPage(browser.spaces[index].id, row: rows[index],
                        held: SwipeHeld(by: CGFloat(slot) * width, before: held(slot - 1), after: held(slot + 1)))
                    .modifier(SwipeShift(offset: offset, by: CGFloat(slot) * width, across: true, park: width))
                    .accessibilityHidden(true)
            }
            // Past the first space or the last, with profiles in one window:
            // the other profile's space, where its rows will come from
            // (PeekBeyond). Not while the card for a new space is up.
            if !browser.makingSpace {
                ForEach([-1, 1], id: \.self) { step in
                    if let page = browser.beyondPage(step) {
                        let slot = step < 0 ? -1 - at : browser.spaces.count - at
                        preview(page.row, space: page.space.id, pill: before, marks: Profiles.bookmarks(page.profile))
                            .padding(.horizontal, 10)
                            .frame(width: width, alignment: .topLeading)
                            .environment(\.inSpaceMap, true)
                            .modifier(SwipeShift(offset: offset, by: CGFloat(slot) * width, across: true, park: width))
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    struct MapPage: Identifiable, Equatable {
        let id: String
        let index: Int
        let slot: Int
    }

    /// Each space's page in the map and where it lies. Two spaces going round
    /// (Browser.spacesWrap): the other on both sides, ready whichever way the
    /// fingers go, so nothing is drawn again as a swipe sets off.
    private func mapPages(at: Int) -> [MapPage] {
        SideBar.mapPages(browser.spaces.map(\.id), wraps: browser.spacesWrap, at: at) { browser.mapSlot($0, from: at) }
    }

    static func mapPages(_ spaces: [UUID], wraps: Bool, at: Int, slot: (Int) -> Int) -> [MapPage] {
        var pages = spaces.indices.map { MapPage(id: spaces[$0].uuidString, index: $0, slot: slot($0)) }
        if spaces.count == 2, wraps, spaces.indices.contains(at) {
            let other = pages[1 - at]
            pages.append(MapPage(id: other.id + "-round", index: other.index, slot: -other.slot))
        }
        return pages
    }

    /// A space's rows in the map (pages), as the swipe draws them: this
    /// space's as they are, scrolled as the column is, another's as it was
    /// left. Its tab in front's ground glides nowhere (LiveMatch).
    private func mapRow(_ space: UUID) -> Parked {
        space == browser.spaceID
            ? Parked(tabs: browser.tabs, active: browser.activeID, splits: browser.splits, groups: browser.tabGroups)
            : browser.arrivingRow(space)
    }

    private func mapPage(_ space: UUID, row: Parked, held: SwipeHeld) -> some View {
        let _ = Bench.count("map")
        let here = space == browser.spaceID
        // Only when it isn't scrolled where the map would draw it anyway,
        // as it is once it has come: told every time, its rows in sight were
        // all made again as a swipe set off.
        let scrolled = here ? browser.mapScroll(fits: fits) : nil
        if here { browser.mapDrew = (fits, scrolled) }
        return preview(row, space: space, pill: before, scrolled: scrolled, held: held)
            .padding(.horizontal, 10)
            .frame(width: width, alignment: .topLeading)
            .environment(\.inSpaceMap, true)
    }

    /// One space's page: the rows on screen, another space's rows as they
    /// were left, or past the last the card for a new one.
    @ViewBuilder
    private func page(_ index: Int, pill: Namespace.ID) -> some View {
        Group {
            if index == browser.spaces.count {
                // Icons only, the column is too narrow for the card: it
                // comes over the page instead (ContentView, idea 835), and
                // the column holds the new space's place.
                if icons {
                    Color.clear.frame(maxHeight: .infinity)
                } else {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        NewSpaceCard(browser: browser)
                        Spacer(minLength: 0)
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                }
            } else if browser.spaces[index].id == browser.spaceID {
                VStack(alignment: .leading, spacing: 0) {
                    if !spaceCollapsed, !browser.squarePins.isEmpty || ghostSquare != nil {
                        pinned
                            .padding(.bottom, arc ? 12 : 10)
                            // A square carried down over the rows passes
                            // over them, not under.
                            .zIndex(carriedPin ? 1 : 0)
                    }
                    // The space's name over its rows, fixed like the pins
                    // while they scroll. Not in the column of icons.
                    if headed, !icons {
                        let space = browser.spaces[index]
                        SpaceHeading(space: space, size: prefs.sideTitle, arc: arc,
                                     convert: browser.regularWindow ? { browser.askFolderFromSpace($0) } : nil,
                                     showsChevron: foldsSpaces,
                                     toggle: foldsSpaces ? { browser.toggleSpaceCollapsed(space.id) } : nil)
                    }
                    // Rows too long for the window scroll between the pins
                    // and the foot, rather than running under the lights at one
                    // end and the foot at the other. While it fits it stays a
                    // plain stack, and the space under it is still the
                    // window's to be dragged by. Inside the page: the swipe
                    // between spaces moves the page, scroll and all.
                    //
                    // One or the other, from the room measured beside what
                    // the rows add up to, rather than both kept for
                    // ViewThatFits to choose between: the one it didn't show
                    // was built again on every change of layout in the one it
                    // did, every row of it each time the pointer crossed a
                    // row (Bench "hoversweep": 22 rows a crossing, not 2).
                    let needed = rowsHeight
                    Group {
                        if fits {
                            rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                room.drawn = $0
                                refit()
                            }
                        } else {
                            ScrollViewReader { proxy in
                                // Without scroll indicators: the tab column stays quiet
                                // and distraction-free, matching other vertical-tab browsers.
                                // The wheel and the trackpad still scroll smoothly.
                                ScrollView(.vertical, showsIndicators: false) {
                                    rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                        room.drawn = $0
                                        refit()
                                        settleArrival(proxy)
                                    }
                                    // How far it is scrolled, for its rows
                                    // in the map to be drawn the same (mapPage).
                                    .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .named("scroll")).minY } action: {
                                        browser.columnScrolled = (browser.spaceID, $0)
                                    }
                                }
                                .coordinateSpace(name: "scroll")
                                // The room or the rows settling just after a
                                // space came in (its pins, the foot, a row
                                // grown): its tab in front kept in the middle,
                                // not left under the foot.
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                                    settleArrival(proxy)
                                }
                                // The tab you go to is the tab you see — ⌘1–⌘9,
                                // ⇧⌘], a link opening beside the one on screen.
                                .onChange(of: browser.activeID) { _, id in
                                    // Another space's row is in this same scroll,
                                    // which was still where the last space was
                                    // left: it came in there and then glided down
                                    // to its tab. It comes in on its tab, as it
                                    // does the first time (onAppear).
                                    let arrived = scrolledSpace != browser.spaceID
                                    scrolledSpace = browser.spaceID
                                    guard let id else { return }
                                    let representative = browser.activeSplit?.left ?? id
                                    if arrived {
                                        scroll(proxy, to: representative, anchor: .center)
                                        // Again a turn later: its rows are placed by
                                        // what they add up to (loose), and the mark
                                        // asked for at once could still be where the
                                        // last space had it.
                                        DispatchQueue.main.async {
                                            guard browser.activeID == id else { return }
                                            scroll(proxy, to: representative, anchor: .center)
                                        }
                                        room.arrived = Date()
                                        return
                                    }
                                    // Without the glide on a test run: a hidden
                                    // probe's window draws no frames, and the
                                    // scroll stopped where its first one left it.
                                    withAnimation(Store.testing ? nil : Motion.glide) { scroll(proxy, to: representative) }
                                }
                                // A group's name to be typed: its heading in
                                // sight, only as far as that takes. A turn
                                // later, once the new group's mark is drawn.
                                .onChange(of: browser.editingGroupID) { _, id in
                                    guard id != nil else { return }
                                    DispatchQueue.main.async {
                                        guard browser.editingGroupID == id else { return }
                                        withAnimation(Store.testing ? nil : Motion.glide) { proxy.scrollTo(SideBar.namingMark) }
                                    }
                                }
                                // A turn of the run loop later, as the row across
                                // the top does it (TabBar.reveal): the folded
                                // column comes out mid-animation, and asked at
                                // once, before the rows had their height, the
                                // scroll could be dropped and the tab you were on
                                // left out of sight.
                                //
                                // Not when the rows grew past the same room
                                // under the tab you were already on, a folder
                                // opened: the stack was at its top, and
                                // the scroll that takes over starts there too,
                                // where Arc leaves it (a folder opened is
                                // opened in place).
                                .onAppear {
                                    scrolledSpace = browser.spaceID
                                    let stayed = room.fitted.map { $0.active == browser.activeID && $0.height == room.height } ?? false
                                    room.fitted = nil
                                    guard !stayed, let id = browser.activeID else { return }
                                    // At once too, so a space whose row has just
                                    // grown too long to fit doesn't show its top
                                    // for a frame; the turn later is for when
                                    // this one is dropped.
                                    scroll(proxy, to: browser.activeSplit?.left ?? id, anchor: .center)
                                    DispatchQueue.main.async {
                                        scroll(proxy, to: browser.activeSplit?.left ?? id, anchor: .center)
                                    }
                                }
                            }
                        }
                    }
                    // The whole room under the pins, and never more, to be
                    // measured: a minimum of nothing, so a plain stack taller
                    // than the room runs on past its foot rather than making
                    // the room as tall as itself. With no minimum, the room
                    // measured was whatever the rows asked for once they ran
                    // past the window, so a sum a few points short (two for
                    // every folded group) kept the plain stack for good; and
                    // the column, as tall as its rows, stood centred over the
                    // window where nothing holds it at the top — folded away
                    // and out over the page — its top out of reach, with
                    // nothing to scroll it back by (idea 443). A window
                    // changing size, or a tab opened or closed, builds
                    // nothing until the rows stop fitting or start: what the
                    // rows add up to decides at once, what they measure a
                    // frame later, the larger of the two winning.
                    .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                    // The live tab as a pane of Liquid Glass, held to the
                    // room (LiquidTab.swift). Nothing unless it is on.
                    .liveLens(browser, motion: lens, spills: .horizontal)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        room.height = $0
                        refit()
                    }
                    .onChange(of: needed, initial: true) { _, needed in
                        room.needed = needed
                        refit()
                    }
                }
                // Every block measured in one space, for a tab carried
                // from one to another (see PinDrop).
                .coordinateSpace(name: "column")
                // Moves with a layout or a swipe, not a scroll (rows does).
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named("side")).minY }) { [frames] in frames.columnTop = $0 }
                .animation(crossingAnimation, value: crossing)
            } else {
                preview(browser.parked[browser.spaces[index].id] ?? Parked(tabs: [], active: nil),
                        space: browser.spaces[index].id, pill: pill)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: width, alignment: .topLeading)
    }

    private func refit() {
        // Switching from stack to scroll (or back) replaces the recognizer.
        guard !arrangingRows && !arrangingFolders else { return }
        guard room.height.isFinite else { return }
        let height = max(room.needed, room.drawn)
        if measuredFit == nil && height == 0 { return }
        let now = height <= room.height
        // Only once the rows have been measured: a column made anew (back
        // from a video's full screen, which takes it away) has its room
        // before its rows, and "fitted" then, with nothing in it, kept the
        // scroll that took over at the top of the list rather than on the
        // tab in front (see the scroll's onAppear).
        if now, room.drawn > 0 { room.fitted = (browser.activeID, room.height) }
        if Store.testing { SideBar.measured = ["room": room.height, "needed": room.needed, "drawn": room.drawn, "fits": now ? 1 : 0] }
        if measuredFit != now { measuredFit = now }
    }

    /// What the column last measured, for the bench (`columnscroll`). Test runs only.
    @MainActor static var measured: [String: CGFloat] = [:]
    /// The tab in front's row as last drawn, in the window. Test runs only.
    @MainActor static var liveRows: [UUID: CGRect] = [:]
    /// The New tab row as last drawn, in the window. Test runs only.
    @MainActor static var newTabRow: CGRect?
    /// The heading of the group being named as last drawn, in the window.
    /// Test runs only.
    @MainActor static var namingRow: CGRect?
    /// What the scrolled rows last drew of their plan (loose). Test runs only.
    @MainActor static var window: [String: CGFloat] = [:]
    /// The pinned rows' lines as last drawn with folders, for the bench
    /// (`pinfolder`): kind, depth, title, folded. Test runs only.
    @MainActor static var drawnPinLines: [[Any]] = []
    /// Where each of those lines was drawn, in the rows' own space. Test runs only.
    @MainActor static var drawnPinFrames: [UUID: CGRect] = [:]
    /// Where those lines' own space starts down the window. Test runs only.
    @MainActor static var drawnPinTop: CGFloat?

    /// Another space's rows, drawn with the same pieces as this one's so the
    /// two read as one column while they pass — and nothing to press until
    /// it is the one on screen.
    private func preview(_ row: Parked, space: UUID, pill: Namespace.ID, scrolled at: CGFloat? = nil, held: SwipeHeld? = nil,
                         marks: Bookmarks? = nil) -> some View {
        // Another profile's space has its profile's bookmarks (PeekBeyond).
        let marks = marks ?? browser.bookmarks
        let collapsed = spaceCollapsed(space)
        let showsMarks = !collapsed && prefs.sideBookmarks && !marks.isEmpty && !bare && (!icons || prefs.iconBookmarks)
        // None, as on screen, in a window that leaves them out (Pinless.swift).
        let hidesPins = browser.hidesPins
        let pins = collapsed ? [] : squares(row)
        let listed = collapsed || hidesPins ? [] : row.tabs.filter { tab in
            Browser.pinnedAsRow(tab, rows: prefs.showsPinRows, sidebar: prefs.sidebar, splits: row.splits, in: row.tabs)
        }
        // In their folders, as on screen, with Folders in pinned rows on.
        // Listed pins as tiles (#2529): bare grid when folders are empty.
        let folders = !collapsed && prefs.showsPinFolders && !hidesPins ? PinFolders.folders(space) : []
        let tileListed = prefs.showsListedPinTiles && folders.isEmpty
        let grid = tileListed ? listed : []
        let pinLines = folders.isEmpty
            ? (tileListed ? [] : listed.map { PinRowLine.pin($0, depth: 0) })
            : Browser.pinRowLines(listed, folders: folders, showing: row.active, keeps: prefs.folderKeeps)
        let bands = folders.isEmpty ? [:] : PinFolderBand.pieces(pinLines)
        let (groups, rest) = row.drawn(groupsOn: prefs.usesTabGroups, splitView: prefs.splitView)
        let keeps = showsLine(kept: pins.count + listed.count + groups.count, listed: listed.count, loose: rest.filter { !$0.isBlank }.count)
        let (lines, tints) = previewLines(row, marks: showsMarks ? marks : nil, grid: grid, pins: pinLines, groups: groups,
                                          rest: rest, keeps: keeps)
        let cells = pinCells(pins.count)
        return VStack(alignment: .leading, spacing: 0) {
            if !pins.isEmpty {
                VStack(spacing: 0) {
                    PinGrid(cells: cells) {
                        ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                            let pair = prefs.splitView ? row.splits.first { $0.contains(tab.id) } : nil
                            let square = PinSquare(browser: browser, prefs: prefs, tab: tab,
                                                   live: tab.id == row.active || pair?.contains(row.active ?? UUID()) == true,
                                                   pill: pill, width: cells[index].width, height: cells[index].height,
                                                   pair: pair.map { pair in (pair, pair.tabs.compactMap { id in row.tabs.first { $0.id == id } }) })
                            if let held, index < max(held.before, held.after) {
                                square.modifier(SwipeHold(offset: browser.spaceSwipeOffset, held: held, index: index, page: width))
                            } else {
                                square
                            }
                        }
                    }
                }
                .padding(.bottom, arc ? 12 : 10)
            }
            if headed, !icons, let named = browser.spaces.first(where: { $0.id == space }) {
                SpaceHeading(space: named, size: prefs.sideTitle, arc: arc,
                             convert: browser.regularWindow ? { browser.askFolderFromSpace($0) } : nil,
                             showsChevron: foldsSpaces)
            }
            // Scrolled as the column will be once the space lands, its tab
            // in the middle (see the rows' onChange), and only the lines in
            // sight made: drawn from the top, the column came in at its first
            // tabs and jumped down to the one in front as it landed; drawn
            // whole, its 200 rows were all built as the fingers moved, and
            // the swipe fell behind them.
            GeometryReader { geo in
                let room = geo.size.height
                let whole = lines.last?.bottom ?? 0
                let front = lines.first { $0.front }
                let centred = front.map { min(max(0, $0.y + $0.height / 2 - room / 2), max(0, whole - room)) } ?? 0
                let scrolled = at ?? centred
                let shown = lines.filter { $0.bottom >= scrolled && $0.y <= scrolled + room }
                let _ = { browser.mapScrolled[space] = centred }()
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { line in
                        previewLine(line, row: row, pill: pill)
                            .background {
                                if case .pin(let pin) = line.kind {
                                    bands[pin.id]?.background(compact: icons, dark: colourScheme == .dark, gap: Self.gap)
                                }
                            }
                            .padding(.bottom, line.inset + line.after)
                    }
                }
                .offset(y: (shown.first?.y ?? 0) - scrolled)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        ForEach(tints) { tint in
                            if tint.bottom > scrolled, tint.top < scrolled + room {
                                groupWash(tint.colour)
                                    .frame(width: geo.size.width, height: tint.bottom - tint.top)
                                    .offset(y: tint.top - scrolled)
                            }
                        }
                    }
                }
            }
            .clipped()
        }
        .allowsHitTesting(false)
    }

    /// A line of another space's rows as the swipe draws them, where it lies
    /// among them and the room after it, added up as rowsHeight adds up the
    /// column's own.
    private struct PreviewLine: Identifiable {
        enum Kind { case marks(Bookmarks, lined: Bool), pinGrid([Tab]), pin(PinRowLine), heading(TabGroup), tab(Tab, group: TabGroup? = nil), keep, newTab, newTabOnTop }
        let id: AnyHashable
        let kind: Kind
        let y: CGFloat
        let height: CGFloat
        var after: CGFloat
        let front: Bool
        // Part of the wash, not the tab: keep the scroll centred on the tab itself.
        var inset: CGFloat = 0
        var bottom: CGFloat { y + height + inset }
    }

    private struct PreviewTint: Identifiable {
        let id: UUID
        let colour: Int
        let top: CGFloat
        let bottom: CGFloat
    }

    private func previewLines(_ row: Parked, marks: Bookmarks? = nil, grid: [Tab] = [], pins: [PinRowLine], groups: [Parked.DrawnGroup], rest: [Tab],
                              keeps: Bool) -> ([PreviewLine], [PreviewTint]) {
        let front = row.splits.first { pair in row.active.map(pair.tabs.contains) ?? false }?.left ?? row.active
        let heading = icons ? GroupHeading.compactHeight : GroupHeading.height
        // A split is a line for each page, or one line with its pages side
        // by side (Preferences.splitsInOneLine; see SplitTabItem).
        let oneLine = prefs.splitsInOneLine
        let lines: (Tab) -> CGFloat = { tab in
            CGFloat(self.prefs.splitView && !oneLine ? (row.splits.first { $0.left == tab.id }?.tabs.count ?? 1) : 1)
        }
        var out: [PreviewLine] = []
        var tints: [PreviewTint] = []
        var y: CGFloat = 0
        func add(_ id: AnyHashable, _ kind: PreviewLine.Kind, _ height: CGFloat, after: CGFloat = SideBar.gap, front: Bool = false) {
            out.append(PreviewLine(id: id, kind: kind, y: y, height: height, after: after, front: front))
            y += height + after
        }
        if let marks {
            let lined = !keeps || !pins.isEmpty || !grid.isEmpty || !groups.isEmpty
            add("marks", .marks(marks, lined: lined), marksHeight(marks, lined: lined), after: 0)
        }
        // The space's own pins: their grid and one gap under it, or with
        // folders their lines, one gap apart and one under the last (the
        // own padding of flatListed and foldered); rowsHeight counts another,
        // to spare, which drawn here set every row under them 2 points low.
        if !grid.isEmpty {
            add("pin-grid", .pinGrid(grid), listedGridHeight(grid.count), front: grid.contains { $0.id == front })
        }
        for line in pins {
            switch line {
            case .folder: add(line.id, .pin(line), PinFolderHeading.height(prefs, compact: icons))
            case .item: add(line.id, .pin(line), rowHeight)
            case .pin(let tab, _): add(line.id, .pin(line), rowHeight, front: tab.id == front)
            }
        }
        for drawn in groups {
            let top = y
            // A folded group showing none of its tabs still has its empty
            // stack under its heading, and the gap after it.
            add("heading-\(drawn.group.id)", .heading(drawn.group), heading, after: drawn.tabs.isEmpty ? 2 * SideBar.gap : SideBar.gap)
            for tab in drawn.tabs {
                add(tab.id, .tab(tab, group: drawn.group), lines(tab) * rowHeight, front: tab.id == front)
            }
            if let colour = drawn.group.colour {
                let last = out.count - 1
                let inset = groupBottomInset(drawn.group, hasRows: !drawn.tabs.isEmpty)
                out[last].inset = inset
                y += inset
                tints.append(PreviewTint(id: drawn.group.id, colour: colour, top: top, bottom: out[last].bottom))
            }
        }
        if keeps { add("keep", .keep, KeepLine.height) }
        if newTabOnTop { add("new-tab", .newTabOnTop, rowHeight) }
        for tab in rest { add(tab.id, .tab(tab), lines(tab) * rowHeight, front: tab.id == front) }
        // The row that makes another, with its gap above it (newTab).
        if newTabAtFoot {
            if let last = out.last {
                out[out.count - 1].after = 0
                y -= last.after
            }
            add("new-tab", .newTab, rowHeight + SideBar.gap, after: 0)
        }
        return (out, tints)
    }

    @ViewBuilder
    private func previewLine(_ line: PreviewLine, row: Parked, pill: Namespace.ID) -> some View {
        switch line.kind {
        case .marks(let marks, let lined):
            SideBookmarks(browser: browser, prefs: prefs, bookmarks: marks, compact: icons, names: titled, room: width - 20,
                          lined: lined)
        case .pinGrid(let tabs):
            let cells = listedCells(tabs.count)
            PinGrid(cells: cells) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                    PinSquare(browser: browser, prefs: prefs, tab: tab, live: tab.id == row.active,
                              pill: pill, width: cells[index].width, height: cells[index].height)
                }
            }
            .environment(\.pinBare, true)
        case .pin(.folder(let folder, let depth)):
            PinFolderHeading(browser: browser, prefs: prefs, folder: folder, depth: depth, compact: icons, interactive: false)
        case .pin(.item(let item, _, let depth)):
            FeedItemRow(browser: browser, prefs: prefs, item: item, depth: depth, compact: icons, interactive: false)
        case .pin(.pin(let tab, let depth)):
            if icons {
                IconTile(browser: browser, prefs: prefs, tab: tab, nav: tab.nav, live: tab.id == row.active,
                         pill: pill, close: {}, interactive: false)
            } else {
                SideRow(browser: browser, prefs: prefs, tab: tab, live: tab.id == row.active,
                        pill: pill, close: {}, interactive: false)
                    .padding(.leading, CGFloat(depth) * PinFolderHeading.indent)
            }
        case .heading(let group):
            GroupHeading(browser: browser, group: group, compact: icons, titled: titled)
        case .tab(let tab, let group):
            // Set in under its heading and dimmed when it holds no page, as
            // the column's own rows are (groupRows, SideRow.putAway), so
            // nothing moves or brightens as the space lands. Only a coloured
            // group's rows were set in here, with no inset in a plain one,
            // and none of them was dimmed: the space's own groups decided
            // that, and another space's tab is in none of them (idea 955).
            rowItem(tab, tabs: row.tabs, splits: row.splits, activeID: row.active,
                    interactive: false, pill: pill, close: {}, grouped: group != nil)
                .padding(.leading, group != nil && !icons ? 14 : 0)
                .padding(.trailing, group.map(groupRowInset) ?? 0)
        case .keep:
            KeepLine(clears: false, arc: arc) {}
        case .newTab:
            newTab
        case .newTabOnTop:
            newTabButton
        }
    }

    /// Where the rows stop and the window's own drag area starts. Added up
    /// from what was drawn rather than measured: a measurement would arrive a
    /// frame late, and for one frame the whole column would drag the window.
    private var rowsEnd: CGFloat {
        let pins = squareCount
        let pinBlock = pins == 0 ? 0 : (pinCells(pins).map(\.maxY).max() ?? 0) + (arc ? 12 : 10)
        return top + (prefs.extensionsAtAddressShown ? extensionRows : 0) + pinBlock + rowsHeight
    }

    /// Whether the headings here have the chevron: not in a window that
    /// leaves its pins out, which has nothing to fold.
    private var foldsSpaces: Bool { prefs.showsSpaceCollapse && browser.showsSpaceHeading && !bare && !icons }

    /// Whether the space on screen has its bookmarks and pins folded under
    /// its heading: only while the heading that opens them is drawn, so a
    /// space folded before the heading was turned off never hides them
    /// without a chevron to bring them back.
    private var spaceCollapsed: Bool {
        guard foldsSpaces else { return false }
        return browser.space.collapsed == true
    }

    /// The same for another space drawn beside this one as a swipe passes,
    /// or one of another profile's on its way in (PeekBeyond): looked up
    /// beyond this window's own list when it isn't in it.
    private func spaceCollapsed(_ id: UUID) -> Bool {
        guard foldsSpaces else { return false }
        if let mine = browser.spaces.first(where: { $0.id == id }) { return mine.collapsed == true }
        return Spaces.known[id]?.collapsed == true
    }

    /// The pinned squares the column draws now: none while its space is
    /// folded under its heading.
    private var squareCount: Int { spaceCollapsed ? 0 : browser.squarePins.count }
    /// The pinned rows the column draws now: none while its space is folded.
    private var listedCount: Int { spaceCollapsed ? 0 : browser.listedPins.count }

    /// The bookmarks bar in the column (SideBookmarks), when it is there.
    private var showsMarks: Bool { !spaceCollapsed && prefs.sideBookmarks && !browser.bookmarks.isEmpty && !bare && (!icons || prefs.iconBookmarks) }
    private func marksHeight(_ marks: Bookmarks, lined: Bool) -> CGFloat {
        let lines = SideBookmarks.lines(marks.roots, tiles: SideBookmarks.tiles(prefs, compact: icons),
                                        room: width - 20, row: rowHeight,
                                        open: SideBookmarks.open(marks, compact: icons))
        return SideBookmarks.height(lines.count, row: rowHeight, lined: lined)
    }
    /// The bookmarks' line under them, unless the keep line comes straight
    /// after: no pinned row, folder or group between (idea 1255). The one
    /// left is the keep line, which has Clear.
    private var marksLined: Bool {
        let listed = listedCount
        let between = (prefs.showsPinRows && (listed > 0 || (!spaceCollapsed && browser.showsPinFolderRows)))
            || (prefs.usesTabGroups && !browser.tabGroups.isEmpty)
        return between || !showsLine(kept: keptCount, listed: listed,
                                     loose: looseTabs.filter { !$0.isBlank }.count)
    }

    /// The bookmarks, the pinned rows, the loose tabs and the row that makes
    /// another, added up the same way, with a few points to spare: what
    /// decides whether they scroll.
    private var rowsHeight: CGFloat {
        let looseTabs = browser.looseRow
        let listed = listedCount
        let ungrouped = looseTabs.count
        let listBlock = spaceCollapsed ? 0 : listedHeight(listed)
        let keep = showsLine(kept: keptCount, listed: listed, loose: ungrouped) ? KeepLine.height + SideBar.gap : 0
        let grouped = prefs.usesTabGroups ? browser.tabGroups.map { browser.visibleTabs(in: $0) } : []
        let rows = looseTabs + grouped.flatMap { $0 }
        // A split is a line for each page (see SplitTabItem): the lines
        // past the first. One line, side by side, has none.
        let pairs = prefs.splitsInOneLine ? 0
            : rows.reduce(0) { $0 + max(0, (browser.split(for: $1)?.tabs.count ?? 1) - 1) }
        let heading = icons ? GroupHeading.compactHeight : GroupHeading.height
        // A folded group showing none of its tabs still has its empty stack
        // of them under its heading, and the gap after it.
        let headings = CGFloat(grouped.count) * (heading + SideBar.gap)
            + CGFloat(grouped.filter(\.isEmpty).count) * SideBar.gap
        let insets = zip(browser.tabGroups, grouped).reduce(CGFloat.zero) {
            $0 + groupBottomInset($1.0, hasRows: !$1.1.isEmpty)
        }
        let loose = CGFloat(rows.count) * (rowHeight + SideBar.gap) + CGFloat(pairs) * rowHeight + headings + insets
        let marks = showsMarks ? marksHeight(browser.bookmarks, lined: marksLined) : 0
        return marks + listBlock + keep + loose + (prefs.hidesNewTabRow ? 0 : rowHeight) + 8
    }

    /// The pinned rows' height: each row, or with pin folders each line,
    /// the gap under it, and one more under them all — or a bare tile grid
    /// when Listed pins as tiles is on and there are no folders (#2529).
    private func listedHeight(_ listed: Int) -> CGFloat {
        guard !spaceCollapsed else { return 0 }
        guard browser.showsPinFolderRows else {
            if prefs.showsListedPinTiles {
                return listed > 0 ? listedGridHeight(listed) + 2 * SideBar.gap : 0
            }
            return CGFloat(listed) * (rowHeight + SideBar.gap) + (listed > 0 ? SideBar.gap : 0)
        }
        let heading = PinFolderHeading.height(prefs, compact: icons)
        let lines = browser.pinRowLines()
        let total = lines.reduce(CGFloat(0)) { sum, line in
            if case .folder = line { return sum + heading + SideBar.gap }
            return sum + rowHeight + SideBar.gap
        }
        return total + (lines.isEmpty ? 0 : SideBar.gap)
    }

    @ViewBuilder
    private func rowItem(
        _ tab: Tab,
        tabs: [Tab],
        splits: [TabSplit],
        activeID: Tab.ID?,
        interactive: Bool,
        pill: Namespace.ID,
        close: @escaping () -> Void,
        grouped: Bool? = nil
    ) -> some View {
        let pair = prefs.splitView ? splits.first(where: { $0.left == tab.id }) : nil
        let pages = pair.map { pair in pair.tabs.compactMap { id in tabs.first { $0.id == id } } } ?? []
        if icons {
            if let pair, pages.count >= 2 {
                // One view either way, the tile where the icons left it: the
                // title comes and goes beside it without the tile being made
                // again or moving.
                IconTileRow(browser: browser, prefs: prefs,
                            tab: titledPair(pair, pages, activeID: activeID) ?? tab,
                            titled: titled && interactive, interactive: interactive, close: close,
                            pillRow: false) {
                    IconPair(browser: browser, prefs: prefs, pages: pages,
                             live: activeID.map { pair.contains($0) } ?? false,
                             focusedID: activeID, interactive: interactive, pill: pill)
                }
            } else {
                // The row itself, as its tile (SideRow.compact): ⌘S turns
                // the column without making another view for every tab.
                SideRow(browser: browser, prefs: prefs, tab: tab, live: tab.id == activeID,
                        pill: pill, close: close, interactive: interactive, grouped: grouped,
                        compact: true, titled: titled)
            }
        } else if let pair, pages.count >= 2 {
            SplitTabItem(browser: browser, prefs: prefs, pages: pages,
                         width: nil, height: rowHeight,
                         live: activeID.map { pair.contains($0) } ?? false,
                         focusedID: activeID,
                         interactive: interactive, pill: pill)
                .frame(maxWidth: .infinity)
        } else {
            SideRow(browser: browser, prefs: prefs, tab: tab,
                    live: tab.id == activeID, pill: pill, close: close,
                    interactive: interactive, grouped: grouped)
        }
    }

    /// The page of a split whose title a row says while the icons are open:
    /// the one the keys are in, else its first.
    private func titledPair(_ pair: TabSplit?, _ pages: [Tab], activeID: Tab.ID?) -> Tab? {
        guard titled, pair != nil, pages.count >= 2 else { return nil }
        return pages.first { $0.id == activeID } ?? pages.first
    }

    /// Each row's place down the column, the gap under it included: a pair
    /// stands as two lines (see Carried), or one with its pages side by
    /// side (Preferences.splitsInOneLine). Worked out once for the list.
    private func steps(_ rows: [Tab], gap: CGFloat = SideBar.gap) -> [CGFloat] {
        let pairs = prefs.splitView && !prefs.splitsInOneLine
            ? Dictionary(browser.splits.filter { $0.left != $0.right }.map { ($0.left, $0.tabs.count) }, uniquingKeysWith: { first, _ in first })
            : [:]
        return rows.map { rowHeight * CGFloat(pairs[$0.id] ?? 1) + gap }
    }

    // MARK: - the pinned squares

    private var pinnedTabs: [Tab] { browser.squarePins }
    private var looseTabs: [Tab] { browser.looseRow }

    /// The line between what is kept and what comes and goes, with the
    /// pinned rows on: over the tabs Clear would close, or under rows with
    /// nothing below them yet. Not with the rows off, nor with nothing on
    /// either side of it: nothing kept above it either — no pin of this
    /// space, square or row, and no group — until the first is pinned
    /// (idea 444), as the row across the top has it (TabBar.showsPinLine).
    /// `loose`: the tabs under it that hold a page. Over nothing but the
    /// empty tab a window starts with, it was a line with nothing to keep
    /// apart (Drice, 18 Nov 2026).
    private func showsLine(kept: Int, listed: Int, loose: Int) -> Bool {
        prefs.showsPinRows && kept > 0 && listed + loose > 0
    }

    /// What stands above the line in this space: its pins and its groups.
    private var keptCount: Int {
        squareCount + listedCount + (prefs.usesTabGroups ? browser.tabGroups.count : 0)
    }

    /// How many squares go in each row: at most four — fewer only when the
    /// column is too narrow for four of the classic width — and as even as
    /// they go, the fuller rows first. Five are three and two, seven four
    /// and three, nine three, three and three, ten four, three and three.
    /// Up to three stay the one row of three places they always were, with
    /// a place or two empty rather than a lonely button the column's width.
    static func pinRows(_ count: Int, most: Int) -> [Int] {
        guard count > 0 else { return [] }
        let most = max(1, most)
        let rows = (count + most - 1) / most
        let base = count / rows
        let extra = count % rows
        return (0..<rows).map { $0 < extra ? base + 1 : base }
    }

    /// Where each square goes, in the order of the row. Each row splits the
    /// column's width between its own squares — the row fills edge to edge,
    /// not each cell on its own — and every row is as tall as the narrowest
    /// cell allows, never taller than the classic square: past that a cell
    /// turns into a wide, short button rather than a bigger icon.
    private func squares(_ row: Parked) -> [Tab] {
        guard !browser.hidesPins else { return [] }
        return row.tabs.filter { tab in
            tab.pin != nil && !Browser.pinnedAsRow(tab, rows: prefs.showsPinRows, sidebar: prefs.sidebar, splits: row.splits, in: row.tabs)
                && (!prefs.splitView || row.splits.first { $0.contains(tab.id) }.map { $0.left == tab.id } ?? true)
        }
    }

    /// The rows of squares at the top made only of pins kept in every space.
    private func sharedRows(_ row: Parked) -> [SharedRow] {
        let tabs = squares(row)
        let cells = pinCells(tabs.count)
        var rows: [SharedRow] = []
        var start = 0
        while start < tabs.count {
            let end = cells[start...].firstIndex { $0.minY != cells[start].minY } ?? tabs.count
            guard tabs[start..<end].allSatisfy(\.everywhere) else { break }
            rows.append(SharedRow(pins: tabs[start..<end].map(\.pinID), cells: Array(cells[start..<end])))
            start = end
        }
        return rows
    }

    /// How many squares two pages have the same, row for row from the top.
    static func sameLead(_ one: [SharedRow], _ other: [SharedRow]) -> Int {
        zip(one, other).prefix { $0 == $1 }.reduce(0) { $0 + $1.0.pins.count }
    }

    private func pinCells(_ count: Int) -> [CGRect] {
        // Opened from icons, the squares keep the icons' cells: their names
        // are drawn beside them (pinned), not in a wider grid that would
        // move every row under them.
        if arc {
            // If the buttons never wrap (e.g. in full screen), let the tiles size themselves.
            let wraps = Self.helmBelow(Metrics.sideMin, lightsAway: browser.lightsAway, prefs: prefs)
            return Self.arcPinCells(count, room: laidRoom, size: prefs.pinSize, helmBelow: wraps ? helmBelow : nil)
        }
        return Self.pinCells(count, room: laidRoom, square: prefs.pinSquare, wide: prefs.pinSize.wide)
    }

    /// One or two Arc favourites fill their row (if both fit) without
    /// growing taller. A short last row in a larger grid keeps its columns.
    /// At the usual 212 points a row of four has four 47pt tiles.
    static func arcPinCells(_ count: Int, room: CGFloat, size: PinSize, helmBelow: Bool? = nil) -> [CGRect] {
        guard count > 0 else { return [] }
        let gap: CGFloat = 8
        let fits = max(1, Int((room + gap) / (46 * size.wide + gap)))
        let fittedColumns: Int
        if size == .compact, (2...3).contains(fits), let helmBelow {
            // Change the grid and the navigation row in the same step as the edge moves.
            fittedColumns = helmBelow ? 2 : 3
        } else {
            // For up to three full rows, keep thirds when there is no remainder.
            fittedColumns = fits == 4 && [3, 6, 9].contains(count) ? 3 : fits
        }
        let columns = count <= 2 ? min(count, fittedColumns) : fittedColumns
        let width = max(0, (room + gap) / CGFloat(columns) - gap)
        let height: CGFloat = 47
        return (0..<count).map { index in
            CGRect(x: CGFloat(index % columns) * (width + gap),
                   y: CGFloat(index / columns) * (height + gap), width: width, height: height)
        }
    }

    private func listedGridHeight(_ count: Int) -> CGFloat { listedCells(count).map(\.maxY).max() ?? 0 }

    /// The space's own pins as squares: a little shorter; several rows share
    /// one size (short last row left-aligned).
    private func listedCells(_ count: Int) -> [CGRect] {
        SideBar.pinCells(count, room: laidRoom, square: SideBar.listedSquare(prefs.pinSquare), uniform: true)
    }

    static func listedSquare(_ square: CGFloat) -> CGFloat { (square * 0.8).rounded() }

    /// `wide`: the narrowest a square is laid out, as a share of its height
    /// (PinSize). Large fits fewer per row so each tile is wider (#2524).
    /// `uniform`: several rows share one size (short last row left-aligned);
    /// a single row still spreads across the room.
    static func pinCells(_ count: Int, room: CGFloat, square: CGFloat, gap: CGFloat = SideBar.pinGap,
                         wide: CGFloat = 1, uniform: Bool = false) -> [CGRect] {
        let fits = Int((room + gap) / (square * max(1, wide) + gap))
        let most = min(4, max(1, fits))
        let rows = SideBar.pinRows(count, most: most)
        // A row of fewer than three keeps three places.
        let slots = rows.map { rows.count == 1 && !uniform ? max($0, min(3, fits)) : $0 }
        let columns = uniform && rows.count > 1 ? most : nil
        let widths = slots.map { n in
            let places = columns ?? n
            return max(20, (room - CGFloat(places - 1) * gap) / CGFloat(max(1, places)))
        }
        let height = min(square, widths.min() ?? square)
        var cells: [CGRect] = []
        for (row, n) in rows.enumerated() {
            for col in 0..<n {
                cells.append(CGRect(x: CGFloat(col) * (widths[row] + gap),
                                    y: CGFloat(row) * (height + gap),
                                    width: widths[row], height: height))
            }
        }
        return cells
    }

    /// The grid itself: fixed-size cells, left-aligned, so a half-empty last
    /// row holds its ground rather than stretching to fill it.
    private var pinned: some View {
        let tabs = pinnedTabs
        // A tab carried over the grid: one cell more, and the one it
        // would take left open for it.
        let ghost = ghostSquare
        let all = pinCells(tabs.count + (ghost == nil ? 0 : 1))
        let cells = ghost.map { open in all.indices.filter { $0 != open }.map { all[$0] } } ?? all
        let placed = cells + (ghost.map { [all[$0]] } ?? [])
        // Measured in the grid's own space, not the square's: a square that
        // has just been moved to a new cell would otherwise report the drag
        // from where it now is, the target would jump back, and the square
        // would shuttle between two cells for as long as the finger stayed.
        return VStack(spacing: 0) { PinGrid(cells: placed) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                PinSquare(
                    browser: browser,
                    prefs: prefs,
                    tab: tab,
                    live: tab.id == browser.activeID || browser.split(for: tab)?.contains(browser.activeID ?? UUID()) == true,
                    pill: pill,
                    width: cells[index].width,
                    height: cells[index].height,
                    // In the opened pill, while no square is being carried
                    // (its name is gone then, ground and all).
                    titled: titled && ghostSquare == nil && prefs.openedIconPills
                )
                // The hand's travel is the square's own, as a row's is
                // (Carried): a move redraws the one square being carried,
                // not the column (idea 31).
                .modifier(PinCarried(index: index, cells: cells,
                                     cross: { cross(tab, $0, from: .pins) },
                                     land: { land(tab, $0) },
                                     step: arc ? { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } : nil) { slot in
                    // The grid's places are the squares', and a split pinned
                    // whole is one of them.
                    guard tabs.indices.contains(slot), let index = browser.tabs.firstIndex(where: { $0.id == tabs[slot].id }) else { return }
                    browser.move(tab, to: index)
                })
            }
            if let ghost, let tab = crossingTab {
                PinGhost(tab: tab, width: all[ghost].width, height: all[ghost].height)
            }
        } }
        .overlay(alignment: .topLeading) {
            // Opened from icons, a square's name in the room beside it: the
            // cells, and so the squares, stay where the icons leave them. The
            // cells of every square, not of the one carried: the names belong
            // to the places the pins have.
            if titled, ghostSquare == nil {
                let spots = pinCells(tabs.count)
                ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                    if spots.indices.contains(index) {
                        // One pill from the square's cell to where its name
                        // ended: the name sits after the cell, as it did.
                        // Off, the name beside the cell, as it was.
                        PinSquareTitle(browser: browser, prefs: prefs, tab: tab,
                                       close: { browser.close(tab) },
                                       live: tab.id == browser.activeID, pill: pill,
                                       cellWidth: spots[index].width, cellHeight: spots[index].height,
                                       pills: prefs.openedIconPills)
                            .frame(width: max(0, prefs.openedIconPills
                                              ? width - 30 - spots[index].minX
                                              : width - 20 - spots[index].maxX - 18), alignment: .leading)
                            .offset(x: prefs.openedIconPills ? spots[index].minX : spots[index].maxX + 8, y: spots[index].minY)
                    }
                }
            }
        }
        .coordinateSpace(name: "pins")
        .liveLens(browser, motion: pinLens, spills: [.horizontal, .vertical])
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.grid = $0 }
    }

    // MARK: - the rows

    /// The pins kept as rows, under the squares: Arc's pinned list. Each is
    /// a row like any other to look at, carried only among its own kind.
    @ViewBuilder
    private var listed: some View {
        if browser.showsPinFolderRows { foldered } else { flatListed }
    }

    /// The pinned rows in their folders (see PinFolders.swift): each
    /// folder's heading, then what it holds, set in. A row carried among
    /// them goes where it is let go — into the folder whose heading it is
    /// over, or beside the row it is over — rather than moving along as it
    /// goes; a mark shows where.
    private var foldered: some View {
        // A split pinned whole is one line, drawn at its first page.
        let lines = browser.pinRowLines().filter { line in
            if case .pin(let tab, _) = line { return browser.standsInRow(tab) }
            return true
        }
        if Store.testing { SideBar.drawnPinLines = lines.map(\.described) }
        let bands = PinFolderBand.pieces(lines)
        let heading = PinFolderHeading.height(prefs, compact: icons)
        let lineSteps = lines.map { line -> CGFloat in
            switch line {
            case .folder: return heading + folderGap
            case .pin(let tab, _):
                let lines = prefs.splitsInOneLine ? 1 : browser.split(for: tab)?.tabs.count ?? 1
                return rowHeight * CGFloat(lines) + folderGap
            case .item: return rowHeight + folderGap
            }
        }
        let drop = folderDrop
        let move = folderMove
        let mark = Self.folderMark(pin: drop, folder: move, lines: lines)
        return VStack(spacing: folderGap) {
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                Group {
                    switch line {
                    case .folder(let folder, let depth):
                        PinFolderHeading(browser: browser, prefs: prefs, folder: folder, depth: depth, compact: icons,
                                         target: (drop?.folder == folder.id && drop?.anchor == nil && drop?.before == nil)
                                            || (move?.parent == folder.id && move?.before == nil && move?.pin == nil))
                            .modifier(Carried(index: index, steps: lineSteps, vertical: true, space: "listed",
                                              cross: { folderMoveCross(folder, $0) }, land: { folderMoveLand(folder, $0) },
                                              holding: holdFolders, cancelsOnEscape: true, heading: folder.name,
                                              editingHeading: browser.editingPinFolder == folder.id) { _ in })
                    case .item(let item, _, let depth):
                        FeedItemRow(browser: browser, prefs: prefs, item: item, depth: depth, compact: icons)
                    case .pin(let tab, let depth):
                        rowItem(tab, tabs: browser.tabs, splits: browser.splits, activeID: browser.activeID,
                                interactive: true, pill: pill, close: { browser.close(tab) })
                            .padding(.leading, icons ? 0 : CGFloat(depth) * PinFolderHeading.indent)
                            .overlay(alignment: .leading) {
                                if arc, !icons, depth > 0 {
                                    PinFolderIndentGuides(depth: depth, mark: prefs.roomyTabs ? 18 : 16)
                                }
                            }
                            .modifier(Carried(index: index, steps: lineSteps, vertical: true, space: "listed", tab: tab,
                                              cross: { folderCross(tab, $0) }, land: { folderLand(tab, $0) },
                                              faded: crossing?.tab == tab.id, holding: holdFolders,
                                              cancelsOnEscape: true) { _ in })
                    }
                }
                .background {
                    bands[line.id]?.background(compact: icons, dark: colourScheme == .dark, gap: folderGap)
                }
                .modifier(RowDropMark(line: mark, id: line.id, compact: icons, gap: folderGap))
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("listed")) }) { [pinLineFrames] rect in
                    pinLineFrames.rects[line.id] = rect
                    if Store.testing { SideBar.drawnPinFrames[line.id] = rect }
                }
            }
        }
        .coordinateSpace(name: "listed")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.listed = $0 }
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }) { if Store.testing { SideBar.drawnPinTop = $0 } }
        .padding(.bottom, lines.isEmpty ? 0 : SideBar.gap)
    }

    /// Where a pin let go at `y` in the rows' own space would go.
    private func folderPlace(for id: UUID, y: CGFloat) -> PinTree.Place? {
        let measured = measuredPinLines()
        return PinTree.place(y: y, lines: measured.lines, folders: measured.folders, carrying: id)
    }

    /// The pin folders' lines as measured, for where something let go
    /// among them goes.
    private func measuredPinLines() -> (lines: [(line: PinTree.Line, frame: CGRect)], folders: [UUID: UUID?]) {
        let lines = browser.pinRowLines()
        let measured = lines.compactMap { line -> (line: PinTree.Line, frame: CGRect)? in
            guard let drawn = pinLineFrames.rects[line.id] else { return nil }
            let rect = drawn.insetBy(dx: 0, dy: -folderGap / 2)
            switch line {
            case .folder(let folder, let depth): return (.folder(folder, depth: depth), rect)
            case .pin(let tab, let depth): return (.pin(tab.id, depth: depth), rect)
            case .item(let item, let folder, let depth): return (.item(item, folder: folder, depth: depth), rect)
            }
        }
        var folders: [UUID: UUID?] = [:]
        for line in lines { if case .pin(let tab, _) = line { folders[tab.id] = tab.everywhere ? nil : tab.pinFolder } }
        return (measured, folders)
    }

    /// On a folded folder the mark
    /// sits under its heading, indented, even when no child is visible.
    static func folderMark(pin: PinTree.Place?, folder: PinTree.FolderPlace?, lines: [PinRowLine]) -> DropLine? {
        guard pin != nil || folder != nil else { return nil }
        if let anchor = folder?.before ?? folder?.pin ?? pin?.before ?? pin?.anchor, let line = lines.first(where: { $0.id == anchor }) {
            return DropLine(id: anchor, after: folder?.after ?? pin?.after ?? false, depth: line.depth)
        }
        let parent = (folder?.parent ?? pin?.folder).flatMap { id in lines.firstIndex { $0.id == id } }
        let depth = parent.map { lines[$0].depth + 1 } ?? 0
        let children = lines.dropFirst(parent.map { $0 + 1 } ?? 0).prefix { $0.depth >= depth }
        return (children.last ?? parent.map { lines[$0] }).map { DropLine(id: $0.id, after: true, depth: depth) }
    }

    /// A folder carried by its heading: the place it would go. It stays
    /// among the pinned rows, so no other block takes it.
    private func folderMoveCross(_ folder: PinFolder, _ point: CGPoint) -> Bool {
        guard point.x >= 0 && point.x <= width - 20 else { folderMove = nil; return true }
        let measured = measuredPinLines()
        let place = PinTree.folderPlace(y: point.y, lines: measured.lines, folders: browser.pinFolders,
                                        pinFolder: measured.folders, carrying: folder.id)
        if folderMove != place { withAnimation(Motion.settle) { folderMove = place } }
        return true
    }

    private func folderMoveLand(_ folder: PinFolder, _ point: CGPoint?) -> Bool {
        let place = folderMove
        if folderMove != nil { withAnimation(Motion.settle) { folderMove = nil } }
        guard point != nil, let place else { return true }
        withAnimation(Motion.settle) { browser.movePinFolder(folder.id, to: place) }
        return true
    }

    private func showFolderDrop(_ place: PinTree.Place?) {
        if folderDrop != place { withAnimation(Motion.settle) { folderDrop = place } }
    }

    /// A pinned row carried among the folders: over another block, that
    /// block's; here, the place it would go.
    private func folderCross(_ tab: Tab, _ point: CGPoint) -> Bool {
        guard point.x >= 0 && point.x <= width - 20 else {
            _ = land(tab, nil)
            showFolderDrop(nil)
            return true
        }
        if cross(tab, point, from: .listed) {
            showFolderDrop(nil)
            return true
        }
        showFolderDrop(browser.takesFolder(tab) ? folderPlace(for: tab.id, y: point.y) : nil)
        return false
    }

    private func folderLand(_ tab: Tab, _ point: CGPoint?) -> Bool {
        let place = folderDrop
        showFolderDrop(nil)
        if land(tab, point) { return true }
        guard point != nil, let place else { return false }
        withAnimation(Motion.settle) { browser.movePin(tab, to: place) }
        return true
    }

    /// The pinned rows as they always were, with no folder to draw — or a
    /// bare tile grid when Listed pins as tiles is on (#2529).
    @ViewBuilder
    private var flatListed: some View {
        if prefs.showsListedPinTiles { tiledListed } else { rowListed }
    }

    /// The space's own pins with no folder: squares as the pins every space
    /// keeps are, bare at rest (Zen).
    private var tiledListed: some View {
        let pins = browser.listedPins.filter { browser.standsInRow($0) }
        let squares = browser.squarePins.count
        let ghost: Int? = if case .listed(let at)? = crossing?.target { at } else { nil }
        let all = listedCells(pins.count + (ghost == nil ? 0 : 1))
        let cells = ghost.map { open in all.indices.filter { $0 != open }.map { all[$0] } } ?? all
        let placed = cells + (ghost.map { [all[$0]] } ?? [])
        return VStack(spacing: 0) { PinGrid(cells: placed) {
            ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                PinSquare(browser: browser, prefs: prefs, tab: tab,
                          live: tab.id == browser.activeID || browser.split(for: tab)?.contains(browser.activeID ?? UUID()) == true,
                          pill: pill, width: cells[index].width, height: cells[index].height)
                    .modifier(PinCarried(index: index, cells: cells,
                                         cross: { cross(tab, $0, from: .listed) },
                                         land: { land(tab, $0) }) { browser.moveDisplayedTab(tab, to: $0 + squares) })
            }
            if let ghost, let tab = crossingTab {
                PinGhost(tab: tab, width: all[ghost].width, height: all[ghost].height)
            }
        } }
        .environment(\.pinBare, true)
        .coordinateSpace(name: "pins")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.listed = $0 }
        .padding(.bottom, pins.isEmpty && ghost == nil ? 0 : SideBar.gap)
    }

    /// Tall listed rows, with no folder to draw.
    private var rowListed: some View {
        let pins = browser.listedPins.filter { browser.standsInRow($0) }
        let squares = browser.squarePins.count
        let ghost: Int? = if case .listed(let at)? = crossing?.target { at } else { nil }
        let pinSteps = steps(pins)
        return VStack(spacing: SideBar.gap) {
            ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                if ghost == index, let carried = crossingTab {
                    RowGhost(tab: carried, height: rowHeight, size: prefs.sideTitle)
                }
                rowItem(tab, tabs: browser.tabs, splits: browser.splits, activeID: browser.activeID,
                        interactive: true, pill: pill, close: { browser.close(tab) })
                    .modifier(Carried(index: index, steps: pinSteps, vertical: true,
                                      space: "listed",
                                      cross: { cross(tab, $0, from: .listed) },
                                      land: { land(tab, $0) }, faded: crossing?.tab == tab.id) {
                        browser.moveDisplayedTab(tab, to: $0 + squares)
                    })
            }
            if let ghost, ghost >= pins.count, let carried = crossingTab {
                RowGhost(tab: carried, height: rowHeight, size: prefs.sideTitle)
            }
        }
        .coordinateSpace(name: "listed")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.listed = $0 }
        .padding(.bottom, pins.isEmpty && ghost == nil ? 0 : SideBar.gap)
    }

    /// The groups, the line, the New tab row when it is on top and the
    /// loose tabs, each where it lies down the column, added up from the
    /// rows' known heights as a VStack with a gap between each would lay
    /// them out (groupBlock, the rows' steps).
    fileprivate struct ColumnPlan {
        struct Unit: Identifiable {
            enum Kind {
                // Keep the members and their measured steps together without
                // making every loose row as large as a group.
                indirect case group(TabGroup, members: [Tab], steps: [CGFloat], ghost: Tab?)
                case keep
                case newTab
                case row(LooseRow)
                case ghost(Tab)
            }
            let id: AnyHashable
            let kind: Kind
            let y: CGFloat
            let height: CGFloat
            /// Only a group taller than the two bands needs its own window.
            var bands: [(CGFloat, CGFloat)] = []
        }
        var units: [Unit] = []
        var total: CGFloat = 0
        /// The loose rows' places, as Carried counts them.
        var steps: [CGFloat] = []
        /// Where the loose rows start.
        var looseTop: CGFloat = 0
        /// A loose Arc row is marked in place; only this hint moves.
        var looseLine: CGFloat?
    }

    private func columnPlan() -> ColumnPlan {
        // See the grid: the drag is measured in the column's space, not
        // the row's, so a row that has just moved keeps its bearings.
        // Worked out once, not by every row: each look walks the whole
        // row, and 300 rows asking made redrawing the column quadratic.
        let loose = looseTabs
        var plan = ColumnPlan()
        var y: CGFloat = 0
        func add(_ id: AnyHashable, _ kind: ColumnPlan.Unit.Kind, _ height: CGFloat) {
            if !plan.units.isEmpty { y += rowGap }
            plan.units.append(ColumnPlan.Unit(id: id, kind: kind, y: y, height: height))
            y += height
        }
        if prefs.usesTabGroups {
            let heading = icons ? GroupHeading.compactHeight : GroupHeading.height
            for group in browser.tabGroups {
                let members = browser.visibleTabs(in: group)
                let ghost = crossing?.target == .group(group.id) ? crossingTab : nil
                let lines = steps(members, gap: rowGap)
                let space = lines.reduce(0, +) + (ghost == nil ? 0 : rowHeight + rowGap)
                // Its heading, the gap under it and its rows, each a gap
                // apart: an empty stack of rows still has the gap before it.
                add(group.id, .group(group, members: members, steps: lines, ghost: ghost),
                    heading + rowGap + max(0, space - rowGap)
                        + groupBottomInset(group, hasRows: !lines.isEmpty || ghost != nil))
            }
        }
        // Under the groups: Clear keeps them, as it keeps the pins, so
        // everything above the line is what stays.
        if showsLine(kept: keptCount, listed: listedCount, loose: loose.filter { !$0.isBlank }.count) {
            add("keep", .keep, KeepLine.height)
        }
        // Above the loose tabs, where a new one goes with New tab position
        // on Top (Browser.placeForNew): under the groups and the line.
        if newTabOnTop { add("new-tab", .newTab, rowHeight) }
        let held = crossing?.tab ?? heldRow
        let source = arc ? loose.firstIndex { $0.id == held } : nil
        let ghost = source == nil ? ghostPlace : nil
        plan.steps = steps(loose, gap: rowGap)
        plan.looseTop = plan.units.isEmpty ? 0 : y + rowGap
        // With groups the hand's own place (RowPlacement), and the tab may
        // come out of one. With no loose row yet, the last group shows it.
        var landing = source == nil ? nil : ghostPlace
        if arc, !loose.isEmpty, case .loose(let next)? = insertion?.destination {
            landing = loose.firstIndex { $0.id == next } ?? loose.count
        }
        if let landing, let line = PinDrop.looseLine(insertion: landing, carrying: source, steps: plan.steps, gap: rowGap) {
            plan.looseLine = max(1, plan.looseTop + line)
        }
        for (index, tab) in loose.enumerated() {
            if ghost == index, let carried = crossingTab { add("ghost", .ghost(carried), ghostHeight(carried)) }
            // Under each tab's row key, not its id: another space's tabs
            // come into these same rows (see Browser.rowKey).
            let key = browser.rowKey(tab)
            // A row carried among these rows gives its own place up to the
            // one it opened: drawn at the hand, it takes no room where it
            // was, and no tab has to move for it until it is let go.
            let carrying = ghost != nil && crossing?.tab == tab.id
            add(key, .row(LooseRow(id: key, index: index, tab: tab)),
                carrying ? 0 : plan.steps[index] - rowGap)
        }
        if let ghost, ghost >= loose.count, let carried = crossingTab { add("ghost", .ghost(carried), ghostHeight(carried)) }
        plan.total = y
        return plan
    }

    /// Where the tab in front (the first page of its pair) is among the
    /// groups and loose rows, in the plan's space: nil when it is a pin,
    /// or in a folded group that hides it.
    private func activeRect(_ plan: ColumnPlan) -> CGRect? {
        (browser.activeSplit?.left ?? browser.activeID).flatMap { rowRect($0, in: plan) }
    }

    private func rowRect(_ id: Tab.ID, in plan: ColumnPlan) -> CGRect? {
        let heading = icons ? GroupHeading.compactHeight : GroupHeading.height
        for unit in plan.units {
            switch unit.kind {
            case .row(let row) where row.tab.id == id:
                return CGRect(x: 0, y: unit.y, width: 1, height: unit.height)
            case .group(_, let members, let places, _):
                guard let at = members.firstIndex(where: { $0.id == id }) else { continue }
                let top = unit.y + heading + rowGap + places.prefix(at).reduce(0, +)
                return CGRect(x: 0, y: top, width: 1, height: places[at] - rowGap)
            default:
                continue
            }
        }
        return nil
    }

    /// Where the heading of the group being named is, in the plan's space.
    private func namingRect(_ plan: ColumnPlan) -> CGRect? {
        guard let id = browser.editingGroupID,
              let unit = plan.units.first(where: { $0.id == AnyHashable(id) }) else { return nil }
        return CGRect(x: 0, y: unit.y, width: 1, height: icons ? GroupHeading.compactHeight : GroupHeading.height)
    }

    /// The room a scrolled column draws its rows for: its own height, or
    /// a tall window's before it is measured.
    static func windowRoom(_ height: CGFloat) -> CGFloat {
        height.isFinite && height > 100 ? height : 1200
    }

    private static let stepsPerRoom = 6

    /// How far the scroll moves before the window drawn moves with it: a
    /// sixth of the room, a few rows made and a few let go each time.
    /// Half a room made a dozen at once, ~140 ms at 400 tabs.
    static func windowStep(_ room: CGFloat) -> CGFloat { room / CGFloat(stepsPerRoom) }

    /// One window for both directions. The extra room lets the scroll
    /// reverse without remaking the same groups. Move only the edge the
    /// scroll reaches, and keep a single step ahead of either edge.
    static func drawingWindow(at top: Int, previous: Range<Int>?) -> Range<Int> {
        // The top is rounded down, so the bottom can be in the next step.
        let needed = (top - 1)..<(top + stepsPerRoom + 2)
        // A non-adjacent jump starts with just the destination.
        guard let previous, needed.lowerBound >= previous.lowerBound - 1,
              needed.upperBound <= previous.upperBound + 1 else { return needed }
        let capacity = needed.count + stepsPerRoom
        if needed.lowerBound < previous.lowerBound {
            return needed.lowerBound..<min(previous.upperBound, needed.lowerBound + capacity)
        }
        if needed.upperBound > previous.upperBound {
            return max(previous.lowerBound, needed.upperBound - capacity)..<needed.upperBound
        }
        return previous
    }

    private var loose: some View {
        let plan = columnPlan()
        // Only what is in sight is made, and some way past it, each where
        // it lies down the whole run: every row of the space a live view,
        // each change checked and laid every one of them out again (at 400
        // tabs, picking one took ~170 ms and a space switch over a second;
        // perf-many-tabs). Placed by what their heights add up to, not by a
        // lazy stack's guess: that one's guessed height for rows not yet
        // made was three times too tall, and a tab gone to far down wasn't
        // scrolled to. The band in sight is the window's own (ColumnWindow):
        // as the scroll moves it on, only the window is drawn again, not the
        // column around it and every space's page of the map.
        let active = activeRect(plan)
        return ZStack(alignment: .top) {
            ColumnWindow(plan: plan, space: browser.spaceID, active: active,
                         held: heldRow.flatMap { rowRect($0, in: plan) }, whole: fits, room: room) { unit in
                if case .row(let row) = unit.kind {
                    // Placed by Carried, which holds it at the hand.
                    looseRow(row, plan: plan, place: unit.y)
                } else {
                    columnUnit(unit, plan: plan)
                        .alignmentGuide(.top) { _ in -unit.y }
                        .zIndex(liftedGroup.map { unit.id == AnyHashable($0.id) } == true ? 1 : 0)
                }
            }
            // Where the scroll goes for the tab in front (scroll): its rows
            // are not all made. Here, not in the window: drawn with the
            // column, it is where the new tab in front is when the column's
            // onChange scrolls to it. In the window, drawn after, the first
            // scroll went to the last space's tab and the column jumped a
            // frame later (space_switch).
            if let active {
                Color.clear
                    .frame(height: active.height)
                    .alignmentGuide(.top) { _ in -active.minY }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .id(SideBar.activeMark)
            }
            // Where the scroll goes for a group whose name is being typed:
            // groups head the column, so one made from tabs far down it is
            // out of sight, its heading not made, and its field with it.
            if let naming = namingRect(plan) {
                Color.clear
                    .frame(height: naming.height)
                    .alignmentGuide(.top) { _ in -naming.minY }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .id(SideBar.namingMark)
            }
        }
        .overlay(alignment: .top) {
            if let line = plan.looseLine {
                Capsule().fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
                    .offset(y: line - 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .coordinateSpace(name: "rows")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.rows = $0 }
    }

    /// Something let go on the column, not on a group's heading (which
    /// takes a group itself, GroupHeadingShared): a group's heading goes
    /// among the groups where it was let go, before the first whose middle
    /// is below the hand, first of all over the pins; anything else is a
    /// link (Browser.take). Before, the heading's "search-group:…" opened
    /// as a tab and the group never moved.
    private func takeDrop(_ providers: [NSItemProvider], at point: CGPoint) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: String.self) }) else {
            return browser.take(providers)
        }
        let y = point.y - frames.columnTop - frames.rows.minY
        // Each group's middle down the rows, in the groups' order.
        let middles = columnPlan().units.compactMap { unit -> (id: UUID, y: CGFloat)? in
            guard case .group(let group, _, _, _) = unit.kind else { return nil }
            return (group.id, unit.y + unit.height / 2)
        }
        _ = provider.loadObject(ofClass: String.self) { [browser] text, _ in
            DispatchQueue.main.async {
                guard let id = text.flatMap(GroupHeadingShared.carried) else {
                    _ = browser.take(providers)
                    return
                }
                // Its place: after every other group whose middle is above the hand.
                let index = middles.filter { $0.id != id && $0.y <= y }.count
                withAnimation(Motion.settle) { browser.moveTabGroup(id, to: index) }
            }
        }
        return true
    }

    /// The groups and loose rows of the plan that are drawn, with the
    /// scroll's mark for the tab in front: all of them while the rows fit;
    /// scrolled, what is in sight and some way past it either side (band),
    /// and around the tab in front, for the scroll to go to it with its
    /// neighbours already there. The row in the hand too, wherever the scroll
    /// has gone since: its drag is its own, and ends with it. The band is
    /// kept here, so that the scroll moving it on draws this again and
    /// nothing around it.
    fileprivate struct ColumnWindow<Unit: View>: View {
        let plan: ColumnPlan
        /// Whose rows these are: a band measured in another space's rows is
        /// none of this one's.
        let space: UUID
        let active: CGRect?
        let held: CGRect?
        let whole: Bool
        let room: Room
        @ViewBuilder let unit: (ColumnPlan.Unit) -> Unit
        @State private var band: (space: UUID, at: Range<Int>)?

        // Moving the band changes which units are drawn, not how an
        // existing one is placed. A new column always gets a new pass,
        // even when a tab keeps its row key across spaces.
        private final class Pass {}
        private let pass = Pass()

        // Keep the conformance on the view itself. An EquatableView
        // around the conditional content loses the rows' top guides.
        private struct PlacedUnit: View, Equatable {
            let pass: Pass
            let item: ColumnPlan.Unit
            let draw: (ColumnPlan.Unit) -> Unit

            // A very tall group draws only the rows in the bands (#2682):
            // those move with the scroll, so they count here too.
            static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.pass === rhs.pass && lhs.item.id == rhs.item.id
                    && lhs.item.bands.elementsEqual(rhs.item.bands, by: ==)
            }

            var body: Unit { draw(item) }
        }

        private func shown() -> [ColumnPlan.Unit] {
            guard !whole else { return plan.units }
            let room = SideBar.windowRoom(room.height)
            let step = SideBar.windowStep(room)
            var ranges: [(CGFloat, CGFloat)] = []
            // Where the scroll is in these rows. A space just come in is
            // scrolled to its tab in front: the band the last space's scroll
            // left drew rows of this one nobody sees (twice the rows made as
            // a space came in), so only that tab's neighbours until the scroll
            // says where it is.
            if let band, band.space == space {
                let start = CGFloat(band.at.lowerBound) * step
                let end = CGFloat(band.at.upperBound) * step
                ranges.append((start, end))
            } else if active == nil {
                ranges.append((0, room + 2 * step))
            }
            if let active { ranges.append((active.minY - room, active.maxY + room)) }
            if let held { ranges.append((held.minY, held.maxY)) }
            return plan.units.compactMap { unit in
                guard ranges.contains(where: { unit.y + unit.height >= $0.0 && unit.y <= $0.1 }) else { return nil }
                guard case .group = unit.kind, GroupWindow.needed(height: unit.height, room: room) else { return unit }
                var drawn = unit
                drawn.bands = ranges
                return drawn
            }
        }

        var body: some View {
            let _ = Bench.count("window")
            let drawn = shown()
            if Store.testing {
                SideBar.window = ["band": CGFloat(band?.at.lowerBound ?? -1), "shown": CGFloat(drawn.count), "units": CGFloat(plan.units.count),
                                  "total": plan.total, "active": active?.minY ?? -1, "looseLine": plan.looseLine ?? -1]
            }
            return ZStack(alignment: .top) {
                Color.clear.frame(height: plan.total)
                ForEach(drawn) { item in
                    PlacedUnit(pass: pass, item: item, draw: unit)
                }
            }
            // How far down the run the scroll is: the band of it drawn, told
            // only as it moves a step on (windowStep).
            .onGeometryChange(for: CGFloat.self, of: { -$0.frame(in: .named("scroll")).minY }) { [room, space] top in
                let now = Int((top / SideBar.windowStep(SideBar.windowRoom(room.height))).rounded(.down))
                let previous = band?.space == space ? band?.at : nil
                let next = SideBar.drawingWindow(at: now, previous: previous)
                if next != previous { band = (space, next) }
            }
        }
    }

    /// Where each group's heading and tabs and each loose tab lie, in the
    /// rows' space, for a tab let go over them: from the plan, as they are
    /// placed, rather than read from every row as it is laid out (each
    /// reader made again with every scroll). Rows not drawn are where they
    /// would be.
    private func dropFrames() -> (groups: [UUID: GroupDropFrame], loose: [UUID: CGRect]) {
        let plan = columnPlan()
        let width = frames.rows.width
        let heading = icons ? GroupHeading.compactHeight : GroupHeading.height
        var groups: [UUID: GroupDropFrame] = [:]
        var loose: [UUID: CGRect] = [:]
        for unit in plan.units {
            switch unit.kind {
            case .group(let group, let members, let places, _):
                groups[group.id] = GroupDropFrame(group: group.id, rect: CGRect(x: 0, y: unit.y, width: width, height: heading))
                var y = unit.y + heading + rowGap
                for (member, place) in zip(members, places) {
                    groups[member.id] = GroupDropFrame(group: group.id, tab: member.id,
                                                       rect: CGRect(x: 0, y: y, width: width, height: place - rowGap))
                    y += place
                }
            case .row(let row):
                loose[row.tab.id] = CGRect(x: 0, y: unit.y, width: width, height: unit.height)
            default:
                continue
            }
        }
        return (groups, loose)
    }

    /// Just after a space came into the scroll (room.arrived), a change of
    /// the room or of the rows' height scrolls to its tab in front again.
    private func settleArrival(_ proxy: ScrollViewProxy) {
        guard let at = room.arrived, Date().timeIntervalSince(at) < 0.6,
              let id = browser.activeSplit?.left ?? browser.activeID else { return }
        scroll(proxy, to: id, anchor: .center)
    }

    /// The scroll's mark for the tab in front (see loose).
    static let activeMark = "column-active-mark"
    /// The scroll's mark for the group being named (see loose).
    static let namingMark = "column-naming-mark"

    @ViewBuilder
    private func columnUnit(_ unit: ColumnPlan.Unit, plan: ColumnPlan) -> some View {
        switch unit.kind {
        case .group(let group, let members, let places, let ghost):
            groupBlock(group, members: members, places: places, ghost: ghost, unit: unit)
        case .keep:
            KeepLine(clears: !plan.steps.isEmpty, arc: arc) { browser.clearTabs() }
        case .newTab:
            newTabButton
        case .ghost(let carried):
            RowGhost(tab: carried, height: rowHeight, size: prefs.sideTitle)
                .overlay(alignment: .top) {
                    Capsule().fill(Color.accentColor).frame(height: 2).padding(.horizontal, 4).allowsHitTesting(false)
                }
        case .row(let row):
            looseRow(row, plan: plan, place: unit.y)
        }
    }

    /// A group of the column: its heading and its tabs, on its wash.
    private func groupBlock(_ group: TabGroup, members: [Tab], places: [CGFloat],
                            ghost: Tab?, unit: ColumnPlan.Unit) -> some View {
        VStack(spacing: rowGap) {
            // Its drop frame worked out from the plan (dropFrames), not read.
            GroupHeading(browser: browser, group: group, compact: icons, titled: titled)
                .modifier(RowDropMark(line: insertion?.line, id: group.id, compact: icons))
                // Where the heading being named is drawn, for the bench
                // (`columnscroll`'s "naming"): the rows are lazy. Test runs only.
                .background {
                    if Store.testing && browser.editingGroupID == group.id {
                        Color.clear
                            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { SideBar.namingRow = $0 }
                            .onDisappear { SideBar.namingRow = nil }
                    }
                }
            groupRows(group, members: members, places: places, ghost: ghost, unit: unit)
        }
        .padding(.bottom, groupBottomInset(group, hasRows: !members.isEmpty || ghost != nil))
        .background(alignment: .top) {
            groupWash(group.colour)
                .frame(height: members.isEmpty && ghost == nil
                       ? (icons ? GroupHeading.compactHeight : GroupHeading.height) : nil)
        }
    }

    private func looseRow(_ row: LooseRow, plan: ColumnPlan, place: CGFloat) -> some View {
        let index = row.index, tab = row.tab
        // Over its own rows, this row's place is shown by a ghost (see
        // columnPlan): it is not faded as a tab crossing the pins is.
        let ghosted = ghostPlace != nil && crossing?.tab == tab.id
        return rowItem(tab, tabs: browser.tabs, splits: browser.splits,
                       activeID: browser.activeID, interactive: true, pill: pill,
                       close: { browser.close(tab) })
            // Draw against the row's own top, before Carried replaces that
            // guide with the column offset to position it in the outer stack.
            // The Arc column draws one line for them all (plan.looseLine).
            .modifier(RowDropMark(line: arc ? nil : insertion?.line, id: tab.id, compact: icons))
            // Positions here are among the loose rows; the pinned block
            // sits in front of them in the real list.
            .modifier(Carried(index: index, steps: plan.steps, vertical: true,
                              space: "rows", onDropTab: { source, point in drop(source, at: point) },
                              groupDestination: { source, point in destination(source, at: point) },
                              outside: { lifted in browser.dragOut(tab, at: TabDrag.shared.pointer(in: browser), tearing: lifted) }, browser: browser, tab: tab,
                              cross: { cross(tab, $0, from: .rows) },
                              land: { land(tab, $0) }, faded: !ghosted && crossing?.tab == tab.id,
                               showPlace: { showPlace(tab, $0, among: index) }, holding: { holdRow(tab.id, $0) }, place: place,
                               placement: rowPlacement(tab: tab), card: card(top: plan.looseTop)) {
                if prefs.usesTabGroups {
                    browser.move(tab, within: nil, to: $0)
                } else {
                    browser.moveDisplayedTab(tab, to: $0 + browser.pinnedCount)
                }
            })
    }

    /// The place a carried row would take among the rows, shown by a ghost
    /// where it would land (columnPlan): the tabs themselves are not moved
    /// until the hand lets go, so a drag costs the window nothing a step.
    private func showPlace(_ tab: Tab, _ at: Int, among index: Int) {
        // The slot counts among the rows without this one; the crossing
        // holds the index it will stand at (PinDrop.looseInsertion), the
        // one place every other reader of .loose assumes. Animated, but
        // quick (see crossingAnimation): the ghost glides to its place
        // without trailing the hand the way the settle spring did. At
        // its own place the ghost stands there too, so the preview is
        // drawn the whole drag, not only once it has passed a neighbour
        // — cleared only while a split onto another tab is actually
        // shown there (TabMerge), which takes the drop instead.
        let merging = TabMerge.shared.shown?.sourceID == tab.id
        let now: PinDrop.Crossing? = merging ? nil
            : PinDrop.Crossing(tab: tab.id, target: .loose(PinDrop.looseInsertion(slot: at, carrying: index)))
        guard now != crossing else { return }
        withAnimation(now == nil ? Motion.settle : Motion.quick) { crossing = now }
    }

    private func destination(_ tab: Tab, at point: CGPoint) -> GroupDropTarget? {
        guard prefs.usesTabGroups, tab.pin == nil else { return nil }
        return GroupDropFrames.resolve(point, frames: dropFrames().groups, groups: browser.tabGroups,
                                       excluding: tab.id, vertical: true)
    }

    /// The first of a run of rows, for the card an Arc one is carried as.
    private func card(top: CGFloat, leading: CGFloat = 0, trailing: CGFloat = 0) -> CGRect? {
        arc ? CGRect(x: leading, y: top, width: width - 20 - leading - trailing, height: rowHeight) : nil
    }

    private func holdRow(_ tab: Tab.ID, _ held: Bool) {
        heldRow = held ? tab : nil
        withAnimation(Motion.settle) {
            arrangingRows = held && prefs.usesTabGroups && !browser.tabGroups.isEmpty
        }
    }

    private func holdGroup(_ group: TabGroup, _ held: Bool, member: Tab.ID) {
        liftedGroup = held ? (group.id, member) : nil
        holdRow(member, held)
    }

    private func holdFolders(_ held: Bool) {
        withAnimation(Motion.settle) { arrangingFolders = held }
    }

    private func rowPlacement(tab: Tab) -> RowPlacementGesture? {
        guard prefs.usesTabGroups, !browser.tabGroups.isEmpty else { return nil }
        // Only the held row asks. Its layout is good until the column draws
        // again; pointer travel alone never rebuilds the plan.
        var layout: RowDropLayout?
        return RowPlacementGesture(browser: browser, tab: tab, shown: $insertion) { point in
            let column = columnPoint(point, from: .rows)
            let point = CGPoint(x: column.x - frames.rows.minX, y: column.y - frames.rows.minY)
            guard point.y >= 0 else { return nil }
            if layout == nil {
                let drawn = dropFrames()
                layout = RowDropLayout(vertical: true, groups: browser.tabGroups, frames: drawn.groups, loose: drawn.loose)
            }
            return layout?.resolve(at: point, memberInset: icons ? 0 : 14)
        }
    }

    private func drop(_ tab: Tab, at point: CGPoint) {
        if let target = destination(tab, at: point) {
            browser.move(tab, toGroup: target)
        } else if let out = leaving(tab, at: point) {
            browser.move(tab, outOfGroupBefore: out.before)
        }
    }

    private func leaving(_ tab: Tab, at point: CGPoint) -> LooseDrop? {
        guard prefs.usesTabGroups, tab.pin == nil else { return nil }
        let drawn = dropFrames()
        return GroupDropFrames.leaving(point, frames: drawn.groups, loose: drawn.loose,
                                       groups: browser.tabGroups, source: tab.id, vertical: true)
    }

    /// Where the scroll goes for `id`: the tab in front's mark among the
    /// groups and loose rows, which are made only in sight (loose); a
    /// pinned row under its own id.
    private func scroll(_ proxy: ScrollViewProxy, to id: Tab.ID, anchor: UnitPoint? = nil) {
        if id == browser.activeSplit?.left ?? browser.activeID, activeRect(columnPlan()) != nil {
            proxy.scrollTo(SideBar.activeMark, anchor: anchor)
        } else {
            proxy.scrollTo(id, anchor: anchor)
        }
    }

    @ViewBuilder
    private func groupWash(_ colour: Int?) -> some View {
        if let colour, let opacity = Spaces.wash(colour, dark: colourScheme == .dark) {
            RoundedRectangle(cornerRadius: icons ? 6 : 9, style: .continuous)
                .fill(Spaces.colours[colour].opacity(opacity))
                .allowsHitTesting(false)
        }
    }

    /// A group can occupy several screens. Keep its heading and wash,
    /// leaving the exact space of each run of rows outside both bands.
    /// Indices and steps stay those of the full group for a drag.
    struct GroupWindow {
        // Keep a smaller group together. Recycling rows within it costs
        // more than it saves when the two bands can cover it already.
        @MainActor static func needed(height: CGFloat, room: CGFloat) -> Bool {
            let scroll = 2 * room + SideBar.windowStep(room)
            let neighbours = 2 * room
            return height > scroll + neighbours
        }

        private(set) var slots: [(index: Int, above: CGFloat)] = []
        private(set) var trailing: CGFloat = 0

        init(steps: [CGFloat], top: CGFloat, gap: CGFloat, bands: [(CGFloat, CGFloat)], held: Int? = nil) {
            var y = top
            for (index, step) in steps.enumerated() {
                if bands.isEmpty || index == held || bands.contains(where: { y + step - gap >= $0.0 && y <= $0.1 }) {
                    slots.append((index, trailing))
                    trailing = 0
                } else {
                    trailing += step
                }
                y += step
            }
        }

        // The stack supplies the gap before a missing run unless there
        // are no rows at all. A ghost takes the run above itself instead.
        func bottom(gap: CGFloat, ghost: Bool) -> CGFloat {
            if ghost { return 0 }
            return slots.isEmpty ? max(0, trailing - gap) : trailing
        }
    }

    private func groupRows(_ group: TabGroup, members: [Tab], places: [CGFloat],
                            ghost: Tab?, unit: ColumnPlan.Unit) -> some View {
        let inset = groupRowInset(group)
        let top = unit.y + (icons ? GroupHeading.compactHeight : GroupHeading.height) + rowGap
        let drawn: GroupWindow?
        let rows: [(index: Int, tab: Tab, above: CGFloat)]
        if unit.bands.isEmpty {
            drawn = nil
            rows = members.enumerated().map { ($0.offset, $0.element, 0) }
        } else {
            let held = liftedGroup.flatMap { lift in members.firstIndex { $0.id == lift.member } }
            let window = GroupWindow(steps: places, top: top, gap: rowGap, bands: unit.bands, held: held)
            rows = window.slots.map { ($0.index, members[$0.index], $0.above) }
            drawn = window
        }
        return VStack(spacing: rowGap) {
            ForEach(rows, id: \.tab.id) { index, tab, above in
                rowItem(tab, tabs: browser.tabs, splits: browser.splits,
                        activeID: browser.activeID, interactive: true, pill: pill,
                        close: { browser.close(tab) })
                    .padding(EdgeInsets(top: 0, leading: icons ? 0 : 14, bottom: 0, trailing: inset))
                    .modifier(Carried(index: index, steps: places, vertical: true,
                                      space: "rows", onDropTab: { source, point in drop(source, at: point) },
                                      groupDestination: { source, point in destination(source, at: point) },
                                      outside: { lifted in browser.dragOut(tab, at: TabDrag.shared.pointer(in: browser), tearing: lifted) }, browser: browser, tab: tab,
                                      cross: { cross(tab, $0, from: .rows) },
                                      land: { land(tab, $0) }, faded: crossing?.tab == tab.id,
                                      holding: { holdGroup(group, $0, member: tab.id) },
                                      reportsGroup: false, placement: rowPlacement(tab: tab),
                                      card: card(top: top, leading: 14, trailing: inset)) {
                        browser.move(tab, within: group.id, to: $0)
                    })
                    .modifier(RowDropMark(line: insertion?.line, id: tab.id, compact: icons))
                    .padding(.top, above)
            }
            // A pin carried over its heading goes in at the end.
            if let carried = ghost {
                RowGhost(tab: carried, height: rowHeight, size: prefs.sideTitle)
                    .padding(EdgeInsets(top: drawn?.trailing ?? 0, leading: icons ? 0 : 14, bottom: 0, trailing: inset))
            }
        }
        .padding(.bottom, drawn?.bottom(gap: rowGap, ghost: ghost != nil) ?? 0)
        // With icons only, the group's tiles held by a thin bracket in the
        // margin, rather than set in under a name.
        .overlay(alignment: .leading) {
            if icons && !members.isEmpty { IconGroupBracket(folded: group.collapsed).offset(x: -6) }
        }
    }

    private func groupRowInset(_ group: TabGroup) -> CGFloat {
        !icons && Spaces.wash(group.colour, dark: colourScheme == .dark) != nil ? Self.groupInset : 0
    }

    private func groupBottomInset(_ group: TabGroup, hasRows: Bool) -> CGFloat {
        hasRows && prefs.showsGroupColourBelowTabs ? groupRowInset(group) : 0
    }

    // MARK: - carried between the pins and the tabs

    /// The block a carried tab's point is measured in.
    private enum From { case pins, listed, rows }

    /// The place open in the grid, while a tab is carried over it.
    private var ghostSquare: Int? {
        if case .squares(let at)? = crossing?.target { return at }
        return nil
    }

    /// The place opened in the loose rows, while one of them is carried over
    /// them: where that row would land, its place taken by a ghost.
    private var ghostPlace: Int? {
        if case .loose(let at)? = crossing?.target { return at }
        return nil
    }

    /// How tall a ghost stands: a pair is two lines, or one with its pages
    /// side by side (Preferences.splitsInOneLine; see SplitTabItem).
    private func ghostHeight(_ tab: Tab) -> CGFloat {
        !prefs.splitsInOneLine && browser.split(for: tab) != nil ? rowHeight * 2 : rowHeight
    }

    /// How a change of crossing is animated: a loose row carried over
    /// the loose rows glides quick (0.14 s, see showPlace) — animated,
    /// so the rows make way as it passes, but done before it falls a
    /// row behind the hand the way the settle spring (response 0.30)
    /// left it. Everywhere else, and once crossing clears in land, the
    /// settle stands.
    private var crossingAnimation: Animation? {
        if case .loose? = crossing?.target { return Motion.quick }
        return Motion.settle
    }

    /// The tab being carried across, while it is.
    private var crossingTab: Tab? {
        crossing.flatMap { crossing in browser.tabs.first { $0.id == crossing.tab } }
    }

    /// A square being carried out over the rows.
    private var carriedPin: Bool {
        guard let crossing, ghostSquare == nil else { return false }
        return browser.tabs.first { $0.id == crossing.tab }.map { $0.pin != nil && !browser.pinnedAsRow($0) } ?? false
    }

    private func columnPoint(_ point: CGPoint, from: From) -> CGPoint {
        let origin: CGPoint
        switch from {
        case .pins: origin = frames.grid?.origin ?? .zero
        case .listed: origin = frames.listed?.origin ?? .zero
        case .rows: origin = frames.rows.origin
        }
        return CGPoint(x: point.x + origin.x, y: point.y + origin.y)
    }

    /// Where `tab` would land with the hand at `point` (the column's
    /// space): nil over its own block, where it moves as it always did, or
    /// over one that won't take it — a pair, a private tab.
    private func target(for tab: Tab, at point: CGPoint) -> PinDrop.Target? {
        let collapsed = spaceCollapsed
        let squares = collapsed ? [] : browser.squarePins.filter { $0.id != tab.id }
        let gridShown = !collapsed && (!squares.isEmpty || ghostSquare != nil)
        let rowsOn = prefs.showsPinRows
        let listedShown = !collapsed && rowsOn && (!browser.listedPins.isEmpty || isListedGhost || browser.showsPinFolderRows)
        let zone = PinDrop.zone(point, width: width - 20,
                                gridBottom: gridShown ? frames.grid?.maxY : nil,
                                listed: listedShown ? frames.listed : nil)
        switch zone {
        case .none:
            return nil
        case .squares:
            // A split carried over the squares is pinned whole, one square
            // showing each of its pages' icons (PinSquare).
            let takes = tab.pin == nil ? browser.pinsByDrag(tab) : (rowsOn && tab.listed)
            guard !collapsed, takes else { return nil }
            // With no square yet there is no grid: the first one is made here.
            let origin = gridShown ? frames.grid?.origin ?? .zero : .zero
            let slot = PinDrop.gridSlot(CGPoint(x: point.x - origin.x, y: point.y - origin.y),
                                        cells: pinCells(squares.count + 1))
            return .squares(browser.pinSlot(tab, listed: false, proposed: slot))
        case .listed:
            let takes = tab.pin == nil ? browser.pinsByDrag(tab) : !tab.listed
            guard listedShown, takes, let listed = frames.listed else { return nil }
            let rows = browser.listedPins.filter { $0.id != tab.id }
            let slot: Int
            if browser.showsPinFolderRows || !prefs.showsListedPinTiles {
                let ghost: (Int, CGFloat)? = if case .listed(let at)? = crossing?.target { (at, rowHeight) } else { nil }
                slot = PinDrop.rowSlot(y: point.y - listed.minY, heights: rows.map { _ in rowHeight },
                                       gap: SideBar.gap, ghost: ghost)
            } else {
                slot = PinDrop.gridSlot(CGPoint(x: point.x - listed.minX, y: point.y - listed.minY),
                                        cells: listedCells(rows.count + 1))
            }
            return .listed(browser.pinSlot(tab, listed: true, proposed: slot))
        case .loose:
            guard tab.pin != nil else { return nil }
            let inRows = CGPoint(x: point.x - frames.rows.minX, y: point.y - frames.rows.minY)
            if prefs.usesTabGroups, let id = dropFrames().groups.values.first(where: { $0.rect.contains(inRows) })?.group {
                return .group(id)
            }
            let loose = looseTabs
            guard !loose.isEmpty else { return .loose(0) }
            let top = frames.rows.minY + columnPlan().looseTop
            let ghost: (Int, CGFloat)? = if case .loose(let at)? = crossing?.target { (at, rowHeight) } else { nil }
            // A pair is two lines, or one with its pages side by side
            // (Preferences.splitsInOneLine; see SplitTabItem).
            let oneLine = prefs.splitsInOneLine
            let heights = loose.map { !oneLine && browser.split(for: $0) != nil ? rowHeight * 2 : rowHeight }
            return .loose(PinDrop.rowSlot(y: point.y - top, heights: heights, gap: SideBar.gap, ghost: ghost))
        }
    }

    private var isListedGhost: Bool {
        if case .listed? = crossing?.target { return true }
        return false
    }

    /// The hand moved: the block it is over shows where the tab would
    /// land, and says so once, by touch, as it starts to. True while it does.
    private func cross(_ tab: Tab, _ point: CGPoint, from: From) -> Bool {
        let at = columnPoint(point, from: from)
        var now = target(for: tab, at: at)
            .map { PinDrop.Crossing(tab: tab.id, target: $0) }
        // Coming into the rows from the squares or the tabs, with folders:
        // the place among them, as a row carried there has it.
        if from != .listed, browser.showsPinFolderRows {
            if case .listed? = now?.target {
                let place = folderPlace(for: tab.id, y: at.y - (frames.listed?.minY ?? 0))
                showFolderDrop(place)
                if place == nil { now = nil }
            } else {
                showFolderDrop(nil)
            }
        }
        // Over its own rows a row shows the place it would take by a ghost
        // of its own (showPlace): not a crossing into another block, and
        // not one to clear here.
        if now == nil, crossing?.tab == tab.id, case .loose? = crossing?.target { return false }
        if now != crossing {
            if crossing == nil, now != nil {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            withAnimation(Motion.settle) { crossing = now }
        }
        return now != nil
    }

    /// Let go (nil: called off). Where it was shown it would land is where
    /// it lands; true when that was across the line.
    private func land(_ tab: Tab, _ point: CGPoint?) -> Bool {
        let shown = crossing?.tab == tab.id ? crossing?.target : nil
        // At its own place the ghost is drawn (see showPlace) but claims
        // no drop: let go there, the half-step catch-up (Carried) and a
        // drag out of the column (overPage, crossing left standing) are
        // settled by their own paths, as before the ghost stood there.
        let ownPlace: Bool = {
            if case .loose(let at) = shown, tab.pin == nil,
               let from = looseTabs.firstIndex(where: { $0.id == tab.id }) { return at == from }
            return false
        }()
        guard point != nil, let shown, !ownPlace else {
            if crossing != nil { withAnimation(Motion.settle) { crossing = nil } }
            if folderDrop != nil, crossing == nil { showFolderDrop(nil) }
            return false
        }
        withAnimation(Motion.settle) {
            crossing = nil
            switch shown {
            case .squares(let at): browser.pinDropped(tab, listed: false, at: at)
            case .listed(let at):
                if browser.pinDropped(tab, listed: true, at: at), browser.showsPinFolderRows {
                    if let place = folderDrop { browser.movePin(tab, to: place) } else { browser.arrangePinFolders() }
                }
            case .loose(let at):
                if tab.pin != nil {
                    browser.unpinDropped(tab, at: at)
                } else if let from = looseTabs.firstIndex(where: { $0.id == tab.id }) {
                    // Back to the slot move expects, counting without the
                    // carried row (see PinDrop.looseSlot).
                    let slot = PinDrop.looseSlot(insertion: at, carrying: from)
                    if prefs.usesTabGroups {
                        browser.move(tab, within: nil, to: slot)
                    } else {
                        browser.moveDisplayedTab(tab, to: slot + browser.pinnedCount)
                    }
                }
            case .group(let id): browser.unpinDropped(tab, at: 0, group: id)
            }
        }
        // The mark among the pinned rows goes with the drop it showed: a tab
        // let go there from the tabs left it standing until the next carry
        // moved it (#1245).
        showFolderDrop(nil)
        return true
    }

    /// The bookmarks, the pinned rows, the loose tabs and the row that makes
    /// another, which scroll as one.
    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsMarks {
                SideBookmarks(browser: browser, prefs: prefs, bookmarks: browser.bookmarks, compact: icons, names: titled, room: width - 20,
                              lined: marksLined)
            }
            if !spaceCollapsed { listed }
            loose.zIndex(arrangingRows ? 1 : 0)
            if newTabAtFoot { newTab }
        }
    }

    /// The foot's door and its margin beneath; with icons only, its doors
    /// one above the other.
    private var footHeight: CGFloat {
        if bare { return !bareFoot ? 10 : icons ? stackedFoot : SideBar.footBox }
        if !doorsFoot || stripUp { return 10 }
        return icons ? stackedDoors : SideBar.footBox
    }
    /// Between what plays in another tab and the foot's doors.
    private static let playerGap: CGFloat = 4
    /// The agents' cards at the column's foot (AgentStatus), each with the
    /// gap above the next.
    private var agentCards: CGFloat {
        agents.shown(in: browser).reduce(0) { $0 + AgentStatus.cardHeight(row: rowHeight, auto: $1.auto) + SideBar.playerGap }
    }
    /// "Update ready" is showing at the foot (UpdateNotice): its row, or in
    /// the column of icons, with no room for its words, its tile.
    private var updateHere: Bool { UpdateNotice.shown(updater, prefs) != nil }
    /// The Spotify app's row is showing at the foot (Spotify.swift).
    private var spotifyHere: Bool { spotify.shows(in: prefs) }
    /// An agent's card is showing in this window (AgentControl).
    private var agentHere: Bool { !agents.shown(in: browser).isEmpty }

    /// The row that makes another: under the last tab, or above the loose
    /// tabs with New tab row on top or New tab position on Top, where a tab
    /// from Top goes (#2080). Hidden, it is in neither place.
    private var newTabRowAtTop: Bool { prefs.newTabRowOnTop || prefs.newTabPlace == .top }
    private var newTabOnTop: Bool { !prefs.hidesNewTabRow && newTabRowAtTop }
    private var newTabAtFoot: Bool { !prefs.hidesNewTabRow && !newTabRowAtTop }

    /// Under the last tab, with its gap above it.
    private var newTab: some View {
        newTabButton.padding(.top, SideBar.gap)
    }

    private var newTabButton: some View {
        Group {
            if icons {
                Quiet(icon: "plus", title: "", height: rowHeight, size: prefs.sideTitle, centred: true) { browser.launch() }
            } else {
                Quiet(icon: "plus", title: "New tab", height: rowHeight, size: prefs.sideTitle, arc: arc) { browser.launch() }
            }
        }
        // Opened over the page from the icons, the plus stays in their
        // column, as the tiles do (idea 1604).
        .frame(width: titled ? Metrics.iconColumn - 20 : nil)
        .frame(maxWidth: titled ? .infinity : nil, alignment: .leading)
        .shortcutHelp("New Tab", "file.newTab")
        // The column's menu on a right-click, as round it.
        .overlay { RightClick(menu: columnMenu) }
        // Where it is drawn, for the bench (`columnscroll`). Test runs only.
        .background {
            if Store.testing {
                Color.clear
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { SideBar.newTabRow = $0 }
                    .onDisappear { SideBar.newTabRow = nil }
            }
        }
    }

    /// The doors from one end of the column to the other, the top fading
    /// as the foot rises, and back: down once they no longer fit, up once
    /// they do again — with the edge held, a little past that.
    private func settleDoors() {
        guard !icons else { return }
        guard prefs.doorsUp, prefs.sidebar else { drawnUp = nil; return }
        let up: Bool
        let kept = SideFoot.keptWidth(prefs, spaces: SpaceButtons.count(for: browser), dot: browser.showsSpaces)
        if doorsTop || live == nil {
            up = doorsUp
        } else {
            up = beyondHelm >= kept + SideBar.doorsSlack
        }
        guard up != doorsTop else { return }
        // No withAnimation: each end moves on its own (doorsIn, doorsOut,
        // footIn, EndInset). Animated as a whole, every row was laid out
        // again at each frame of it, and the edge held lagged the pointer.
        drawnUp = up
    }

    /// One small door at the bottom: the settings.
    private var foot: some View {
        SideFoot(browser: browser, prefs: prefs, gauge: browser.gauge, vertical: icons, live: doorsFoot, width: width, bare: bare)
            // One above the other, as tall as it is drawn: the pinned
            // extensions among them aren't counted (stackedDoors).
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if icons { stackedFoot = $0 } }
    }

}

/// The row at the bottom of the column. Never wider than the column: wider,
/// the column took its width, and centred in its own frame it slid half the
/// overflow off each side (#535). The space's door, the puzzle, bookmarks and
/// downloads stay put; the pinned extensions that don't fit give way, from
/// the last, and are still in the puzzle's list.
private struct SideFoot: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var gauge: FetchGauge
    /// The column of icons: one above the other, centred, the pinned
    /// extensions too, above the puzzle (#2117).
    var vertical = false
    /// Up in the lights' row, right of back, forward and reload, laid out
    /// to its far end: `width` is then what that row has left.
    var up = false
    /// Whether this row is the one drawn; the other is kept, hidden, and must
    /// not take the downloads list's card for itself (see FetchDoor.live).
    var live = true
    /// The column's width, as it is drawn; up, the room right of the helm.
    let width: CGFloat
    /// A window that leaves its pins out: the extensions alone, as many
    /// as fit, the puzzle for the rest (SideBar.bare).
    var bare = false

    /// The downloads button in the foot's row, facing the page.
    private var sideFetchDoor: some View {
        FetchDoor(browser: browser, gauge: gauge, arrowEdge: prefs.sidePosition == .right ? .leading : .trailing, live: live)
    }

    var body: some View {
        if bare {
            if !prefs.toolbar {
                ExtensionSlot(browser: browser, edge: prefs.sidePosition == .right ? .leading : .trailing,
                              room: vertical ? nil : prefs.extensionsAtAddressShown ? 0 : extensionsAlone, puzzle: prefs.footPuzzle, live: live && !prefs.extensionsAtTopShown,
                              vertical: vertical, rows: vertical ? 1 : 2)
                    .frame(maxWidth: .infinity, alignment: vertical ? .center : .leading)
                    .frame(width: vertical ? nil : max(0, width - 2 * 10))
                    .padding(.horizontal, vertical ? 0 : 10)
                    .padding(.bottom, vertical ? 8 : 10)
            }
        } else if vertical {
            VStack(spacing: 2) {
                // An agent connected in this window: a click on it is Stop.
                AgentStatus(browser: browser, style: .icon)
                FetchDoor(browser: browser, gauge: gauge, arrowEdge: prefs.sidePosition == .right ? .leading : .trailing, live: live)
                if !prefs.toolbar { ExtensionSlot(browser: browser, edge: prefs.sidePosition == .right ? .leading : .trailing, puzzle: prefs.footPuzzle, live: live && !prefs.extensionsAtTopShown, vertical: true) }
                if prefs.bookmarkDoorShown { BookmarkDoor(browser: browser, arrowEdge: prefs.sidePosition == .right ? .leading : .trailing) }
                if prefs.historyDoorShown { HistoryDoor(browser: browser) }
                SpaceButtons(browser: browser, vertical: true)
                if browser.showsSpaces && !prefs.showsSpaceButtons { SpaceDot(browser: browser) }
                if prefs.showsProfileDoor { ProfileBadge(browser: browser) }
                SpreadDoor(browser: browser)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)
        } else if up {
            // The foot's order: the space first, the puzzle at the far end.
            // The space's name, after a switch, goes to the foot of the page
            // instead (Browser.switchSpace): beside the dot it would lie
            // over the helm.
            HStack(spacing: 2) {
                if prefs.showsProfileDoor { ProfileBadge(browser: browser) }
                if browser.showsSpaces && !prefs.showsSpaceButtons { SpaceDot(browser: browser, names: false) }
                FetchDoor(browser: browser, gauge: gauge, arrowEdge: .bottom, live: live)
                if prefs.bookmarkDoorShown { BookmarkDoor(browser: browser, arrowEdge: .bottom) }
                if prefs.historyDoorShown { HistoryDoor(browser: browser) }
                SpaceButtons(browser: browser)
                if !prefs.toolbar { ExtensionSlot(browser: browser, edge: .bottom, room: prefs.extensionsAtAddressShown ? 0 : room, puzzle: prefs.footPuzzle, live: live && !prefs.extensionsAtTopShown) }
            }
        } else {
            HStack(spacing: 2) {
                // Every space side by side: pinned to the foot's first
                // corner, before the rest and whether they are centred or not.
                SpreadDoor(browser: browser)
                HStack(spacing: 2) {
                if prefs.showsProfileDoor { ProfileBadge(browser: browser) }
                if browser.showsSpaces && !buttonsShown { SpaceDot(browser: browser) }
                if !prefs.toolbar { ExtensionSlot(browser: browser, edge: prefs.sidePosition == .right ? .leading : .trailing, room: prefs.extensionsAtAddressShown ? 0 : room, puzzle: prefs.footPuzzle, live: live && !prefs.extensionsAtTopShown, rows: 2) }
                // With its page in the column, in the pages' order:
                // Downloads, Bookmarks, History, then the spaces (ColumnPage).
                if prefs.downloadsOpening == .column { sideFetchDoor }
                if prefs.bookmarkDoorShown { BookmarkDoor(browser: browser, arrowEdge: prefs.sidePosition == .right ? .leading : .trailing) }
                if prefs.historyDoorShown { HistoryDoor(browser: browser) }
                if buttonsShown { SpaceButtons(browser: browser, squeezes: true, plus: false, width: width) }
                // Only while a download is running, and a moment after.
                if prefs.downloadsOpening != .column { sideFetchDoor }
                // With a button per space the row is centred under the
                // column: at one side, a row of spaces read as a toolbar
                // that had slid off. Otherwise at the side, as it always was.
                if !buttonsShown { Spacer(minLength: 0) }
                }
                .frame(maxWidth: .infinity)
                // A new space: pinned to the foot's far corner, opposite
                // Every space side by side, the spaces centred between.
                if plusShown { NewSpaceButton(browser: browser, squeezes: true) }
            }
            // The column's width and never more: wider, with a button per
            // space, the column took the row's width, and centred slid its
            // rows half the overflow off the left (idea 1010).
            .frame(width: max(0, width - 2 * 10))
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }

    /// How many doors the foot has, stacked: what the rows stop short of.
    /// `dot`: the window shows its spaces (Browser.showsSpaces).
    @MainActor static func doors(_ prefs: Preferences, _ gauge: FetchGauge, hanging: Bool = false, spaces: Int = 0, dot: Bool = true) -> Int {
        var kept = spaces  // a button per space (SpaceButtons)
        if prefs.footPuzzle { kept += 1 }  // the puzzle
        if prefs.bookmarkDoorShown { kept += 1 }
        if prefs.historyDoorShown { kept += 1 }
        if dot && prefs.usesSpaces && !prefs.showsSpaceButtons { kept += 1 }  // the dot
        if dot && prefs.showsSpreadDoor { kept += 1 }  // every space side by side
        if prefs.showsProfileDoor { kept += 1 }
        if FetchDoor.shows(gauge, prefs, hanging: hanging) { kept += 1 }
        return kept
    }

    /// The doors that always show, and downloads, side by side: what the
    /// lights' row must have to take them (SideBar.doorsUp).
    @MainActor static func keptWidth(_ prefs: Preferences, spaces: Int = 0, dot: Bool = true) -> CGFloat {
        var kept = 1 + spaces  // downloads and a button per space
        if prefs.footPuzzle { kept += 1 }  // the puzzle
        if prefs.bookmarkDoorShown { kept += 1 }
        if prefs.historyDoorShown { kept += 1 }
        if dot && prefs.usesSpaces && !prefs.showsSpaceButtons { kept += 1 }  // the dot
        if prefs.showsProfileDoor { kept += 1 }
        return CGFloat(kept) * (26 + 2) - 2
    }

    /// The + for a new space, at the foot's far corner, with the spaces'
    /// buttons (SpaceButtons draws it after them everywhere else).
    private var plusShown: Bool {
        buttonsShown && prefs.spacePlus && SpaceButtons.count(for: browser) > 0
    }

    /// A button per space at the foot: asked for, and, at the column's foot,
    /// where they fit beside its other doors squeezed to 20 each. Narrower,
    /// as the column now goes down to Metrics.sideMin, the dot stands for
    /// them all, as with the buttons turned off: squeezed past that, they ran
    /// off both ends of the column.
    private var buttonsShown: Bool {
        guard prefs.showsSpaceButtons else { return false }
        guard !vertical, !up else { return true }
        let spaces = SpaceButtons.count(for: browser, width: width)
        guard spaces > 0 else { return true }
        var doors = 0
        if puzzleDrawn { doors += 1 }
        if prefs.bookmarkDoorShown { doors += 1 }
        if prefs.historyDoorShown { doors += 1 }
        if browser.showsSpaces && prefs.showsSpreadDoor { doors += 1 }  // every space side by side
        if prefs.showsProfileDoor { doors += 1 }
        if FetchDoor.shows(gauge, prefs, hanging: browser.downloadsHanging) { doors += 1 }
        // With dots, every space but the one on screen takes a dot's slot
        // (SpaceButtons.dotSlot), and the + its button's.
        let dotted = prefs.spaceDots ? max(0, spaces - (prefs.spacePlus ? 1 : 0) - 1) : 0
        return CGFloat(doors) * (26 + 2) + CGFloat(spaces - dotted) * (20 + 2)
            + CGFloat(dotted) * (SpaceButtons.dotSlot + 2) - 2 <= width - 2 * 10
    }

    /// The puzzle, drawn only with an extension installed (ExtensionButtons).
    private var puzzleDrawn: Bool {
        guard prefs.footPuzzle else { return false }
        if #available(macOS 15.4, *) { return !Extensions.of(browser.profileID).installed.isEmpty }
        return false
    }

    /// How many pinned extensions fit across the column with the puzzle
    /// alone beside them (bare).
    private var extensionsAlone: Int {
        let door: CGFloat = 26 + 2
        let free = width - 2 * 10 + 2 - (prefs.footPuzzle ? door : 0)
        return max(0, Int((free / door).rounded(.down)))
    }

    /// How many pinned extensions fit beside the doors that stay. Every door
    /// is 26 points, with 2 between them.
    private var room: Int {
        let door: CGFloat = 26 + 2
        var kept = buttonsShown ? SpaceButtons.count(for: browser) : 0  // the spaces' buttons
        if prefs.footPuzzle { kept += 1 }  // the puzzle
        if prefs.bookmarkDoorShown { kept += 1 }
        if prefs.historyDoorShown { kept += 1 }
        if browser.showsSpaces && !buttonsShown { kept += 1 }  // the dot
        if !up && browser.showsSpaces && prefs.showsSpreadDoor { kept += 1 }  // every space side by side
        if prefs.showsProfileDoor { kept += 1 }
        // Up, downloads keep their place whether running or not.
        if up || FetchDoor.shows(gauge, prefs, hanging: browser.downloadsHanging) { kept += 1 }
        let free = (up ? width : width - 2 * 10) + 2 - CGFloat(kept) * door
        return max(0, Int((free / door).rounded(.down)))
    }
}

/// The pinned squares' grid, every cell laid out at once. A lazy grid makes
/// its cells only once the column is on screen, where the column's slide
/// can't take them along: folded with ⌘S and brought back, the squares stood
/// in place while the column came in beneath them. A dozen squares need no
/// laziness.
struct PinGrid: Layout {
    /// Each square's place, worked out by the column (see pinCells).
    let cells: [CGRect]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: cells.map(\.maxX).max() ?? 0, height: cells.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() where cells.indices.contains(index) {
            let cell = cells[index]
            subview.place(
                at: CGPoint(x: bounds.minX + cell.minX, y: bounds.minY + cell.minY),
                proposal: ProposedViewSize(width: cell.width, height: cell.height)
            )
        }
    }
}

/// The ground of the tab in front, matched from row to row as another tab
/// is picked so that it glides there — within a space only. Matched across
/// a change of space, the ground of the last space's tab in front was
/// carried over to the new one's, out of step with the rows sliding in,
/// whose places another space's tabs had just been given (Browser.rowKey).
enum LivePill {
    @MainActor static func id(_ browser: Browser) -> String { "live-\(browser.spaceID.uuidString)" }
}

/// The ground's glide from row to row (LivePill), off where nothing glides:
/// in the map of every space's rows drawn beside the column (inSpaceMap),
/// many at once, each with a tab in front, whose grounds would otherwise be
/// matched with each other and with the column's.
struct LiveMatch: ViewModifier {
    @Environment(\.inSpaceMap) private var inMap
    @Environment(\.liquidTabs) private var liquid
    let id: String
    let space: Namespace.ID
    /// The live tab, for the pane of Liquid Glass laid under it instead
    /// (LiquidTab.swift): its ground says where it is. Nil where the grey
    /// stays, as on a pinned square in colour.
    let tab: AnyHashable?

    let reading: Bool

    init(id: String, in space: Namespace.ID, tab: AnyHashable? = nil, reading: Bool = false) {
        self.reading = reading
        self.id = id
        self.space = space
        self.tab = tab
    }

    func body(content: Content) -> some View {
        if inMap {
            content
        } else if liquid, let tab {
            // The glass has its own spring. Only the reading fill still
            // needs the old glide; otherwise the ground is clear.
            Group {
                if reading { content.matchedGeometryEffect(id: id, in: space) }
                else { content }
            }
            .anchorPreference(key: LiveLensKey.self, value: .bounds) { [LiveLensMark(tab: tab, anchor: $0)] }
        } else {
            content.matchedGeometryEffect(id: id, in: space)
        }
    }
}

extension EnvironmentValues {
    /// Drawn in the map of every space's rows beside the column
    /// (SideBar.pages), out of sight until a space comes in: not the
    /// column's own rows, for what glides and what the bench counts.
    @Entry var inSpaceMap = false
    /// False for a page the swipe keeps out of sight: the column's own rows
    /// hidden while it moves (SwipeHides), a page of the map parked
    /// (SwipeShift). What may start work only where seen, as a live
    /// square's border.
    @Entry var pageInSight = true
    /// A pinned square's corner radius as a share of its shorter edge
    /// (Preferences.pinCorner). Rounded (9/34) unless chosen.
    @Entry var pinCorner: CGFloat = PinCorner.rounded.ratio
    /// The space's own pins: no grey at rest, only under the pointer or live
    /// (Zen). The pins every space keeps keep their field.
    @Entry var pinBare = false
    /// Arc-inspired sidebar chrome, enabled via `Preferences.arcSidebar`.
    @Entry var arcSidebar = false
}

/// A live pinned square's border with Pinned squares in colour: its icon's
/// mesh gradient (IconBackdrop.border), grey for a letter or a template
/// symbol. The field fills the square under the window's ground, all of it
/// but a 1.5 pt ring; hovered, the ground thins and the field shows
/// through, as in Arc.
struct PinBorder: View {
    let icon: NSImage?
    let scale: CGFloat
    var hovering = false
    @Environment(\.pinCorner) private var corner

    var body: some View {
        if let icon {
            Colours(icon: icon, border: IconBackdrop.entry(for: icon), scale: scale, hovering: hovering)
        } else {
            Self.grey(scale, hovering, corner: corner)
        }
    }

    static func grey(_ scale: CGFloat, _ hovering: Bool, corner: CGFloat) -> some View {
        veiled(RoundedRectangle(cornerRadius: scale * corner, style: .continuous).fill(Palette.ink.opacity(0.35)),
               scale, hovering, corner: corner)
    }

    /// Animated here: the square turns its own hover's animation off.
    static func veiled(_ field: some View, _ scale: CGFloat, _ hovering: Bool, corner: CGFloat) -> some View {
        let line = scale * 1.5 / 34
        return field.overlay {
            RoundedRectangle(cornerRadius: max(0, scale * corner - line), style: .continuous)
                .fill(Palette.ground)
                .padding(line)
                .opacity(hovering ? 0.85 : 1)
                .animation(Motion.quick, value: hovering)
        }
    }

    /// Watches its own icon's border only. Made where it is seen
    /// (pageInSight); nothing until then, rather than a grey that turns to
    /// colour.
    private struct Colours: View {
        let icon: NSImage
        @ObservedObject var border: IconBackdrop.Border
        let scale: CGFloat
        let hovering: Bool
        @Environment(\.pageInSight) private var inSight
        @Environment(\.pinCorner) private var corner

        var body: some View {
            switch border.state {
            case .made(let picture?):
                // Stretched to the square's shape; at full strength it reads
                // too solid. Drawn here, cut to the square, rather than as a
                // masked picture: that showed past the column's edge while a
                // swipe carried the square out of it.
                PinBorder.veiled(Canvas { context, size in
                    let frame = CGRect(origin: .zero, size: size)
                    context.clip(to: RoundedRectangle(cornerRadius: scale * corner, style: .continuous).path(in: frame))
                    context.opacity = 0.65
                    context.draw(Image(decorative: picture, scale: 1).resizable(), in: frame)
                }, scale, hovering, corner: corner)
            case .made(nil):
                PinBorder.grey(scale, hovering, corner: corner)
            case .idle, .making:
                if inSight {
                    Color.clear.task(id: icon) { _ = await IconBackdrop.border(of: icon) }
                }
            }
        }
    }
}

/// A tab whose site is kept awake on its card, holding its page behind
/// another tab: a thin ring of its icon's colours round its mark in the
/// column, or round a pinned square, where the square you're on has its
/// solid ground (PinBorder). Drawn from the icon's border, made once per
/// icon, so the column shows which tabs are staying loaded and which were
/// put down.
struct PinRing: View {
    let icon: NSImage?
    /// The ring's corner radius and line width, in points: the pinned
    /// square's own proportions, or a row mark's smaller ones.
    let radius: CGFloat
    var line: CGFloat = 1

    var body: some View {
        if let icon {
            Colours(icon: icon, border: IconBackdrop.entry(for: icon), radius: radius, line: line)
        } else {
            Self.grey(radius, line)
        }
    }

    /// A letter, a template symbol or Search's own page: a quiet edge, as the
    /// live square's border is grey for one.
    static func grey(_ radius: CGFloat, _ line: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(Palette.ink.opacity(0.2), lineWidth: line)
    }

    /// Watches its own icon's border only, and makes it where it is seen
    /// (pageInSight), as PinBorder does.
    private struct Colours: View {
        let icon: NSImage
        @ObservedObject var border: IconBackdrop.Border
        let radius: CGFloat
        let line: CGFloat
        @Environment(\.pageInSight) private var inSight

        var body: some View {
            switch border.state {
            case .made(let picture?):
                Canvas { context, size in
                    let frame = CGRect(origin: .zero, size: size)
                    var ring = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: frame)
                    ring.addPath(RoundedRectangle(cornerRadius: max(0, radius - line), style: .continuous)
                        .path(in: frame.insetBy(dx: line, dy: line)))
                    context.clip(to: ring, style: FillStyle(eoFill: true))
                    context.opacity = 0.55
                    context.draw(Image(decorative: picture, scale: 1).resizable(), in: frame)
                }
                .allowsHitTesting(false)
            case .made(nil):
                PinRing.grey(radius, line)
            case .idle, .making:
                if inSight {
                    Color.clear.task(id: icon) { _ = await IconBackdrop.border(of: icon) }
                }
            }
        }
    }
}

/// A column row's mark, ringed when its site is kept awake on its card.
struct KeptAwakeMark: ViewModifier {
    let icon: NSImage?
    /// The mark's own size; the ring stands 2 points off it on every side.
    let size: CGFloat
    let shown: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if shown {
                PinRing(icon: icon, radius: (size + 4) * 0.26, line: 1.25)
                    .frame(width: size + 4, height: size + 4)
                    .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: shown)
    }
}

/// A pinned tab as a cell in the block at the top of the column — as wide as
/// its row asks for, but never taller than the classic square, so a row with
/// room to spare turns into a wide, short button rather than a bigger icon.
private struct PinSquare: View, Equatable {
    @Environment(\.greys) private var greys
    @Environment(\.colorScheme) private var scheme
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    /// Drawn in the map of every space's rows, not the column (see SideRow's
    /// editing): its letter is never changed there.
    @Environment(\.inSpaceMap) private var inMap
    @Environment(\.liquidTabs) private var liquid
    @Environment(\.pinCorner) private var corner
    @Environment(\.pinBare) private var bare
    @Environment(\.arcSidebar) private var arc
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    @ObservedObject var nav: Navigation
    let live: Bool
    let pill: Namespace.ID
    var width: CGFloat = 34
    var height: CGFloat = 34
    /// In the opened pill (PinSquareTitle): the pill is the square's
    /// ground and wears the full controls at its end, so the square draws
    /// no ground, edge or corner speaker of its own.
    var titled = false
    /// Its letter being changed.
    private let lettering: Bool
    private let selected: Bool
    /// Picked with ⌘ or ⇧ along with others: its press leaves the pick be.
    private let pickedAmongOthers: Bool
    /// The peek opened from it, while it is up.
    private let peek: Tab?
    /// A split pinned whole: its layout and its pages, each page's icon
    /// drawn where the page stands in it.
    private let pair: (split: TabSplit, tabs: [Tab])?

    init(browser: Browser, prefs: Preferences, tab: Tab, live: Bool, pill: Namespace.ID,
         width: CGFloat = 34, height: CGFloat = 34, titled: Bool = false, pair: (TabSplit, [Tab])? = nil) {
        self.browser = browser
        self.prefs = prefs
        self.tab = tab
        nav = tab.nav
        self.live = live
        self.pill = pill
        self.width = width
        self.height = height
        self.titled = titled
        lettering = browser.editingPin == tab.id
        selected = browser.selectedTabIDs.contains(tab.id)
        pickedAmongOthers = browser.isPickedAmongOthers(tab)
        peek = browser.peekPage(for: tab)
        let found = pair ?? browser.split(for: tab).map { split in
            (split, split.tabs.compactMap { id in browser.tabs.first { $0.id == id } })
        }
        self.pair = found.flatMap { $0.1.count >= 2 && $0.1.count == $0.0.tabs.count ? (split: $0.0, tabs: $0.1) : nil }
    }

    static func == (a: PinSquare, b: PinSquare) -> Bool {
        a.browser === b.browser && a.prefs === b.prefs && a.tab === b.tab && a.live == b.live
            && a.pill == b.pill && a.width == b.width && a.height == b.height && a.titled == b.titled
            && a.lettering == b.lettering && a.selected == b.selected
            && a.pickedAmongOthers == b.pickedAmongOthers && a.peek === b.peek
            && a.pair?.split == b.pair?.split && a.pair?.tabs.map(ObjectIdentifier.init) == b.pair?.tabs.map(ObjectIdentifier.init)
    }

    @State private var hovering = false
    @State private var selectedOnPress = false

    /// Everything drawn inside scales off the shorter edge — the one that
    /// stays put — so the glyph sits at its usual size, centred, rather than
    /// stretching to chase the width.
    private var scale: CGFloat { min(width, height) }

    /// A calendar pin with the countdown on, where the badge may be a meeting
    /// (not gated by Pin counts); only then is the clock watched.
    private var showsMeeting: Bool { Meetings.shows(on: tab, in: browser) }
    /// Whether the badge may be a meeting right now. Kept out of `showsMeeting`
    /// because that picks a view branch: holding ⌘ or opening a peek must not
    /// rebuild the square (a press is lost).
    private var meetingFits: Bool { peek == nil && !lettering && shortcutNumbers[tab.id] == nil }
    private var iconSize: CGFloat {
        guard arc else { return scale * 16 / 34 }
        return bare ? min(scale * 19 / 34, 21) : min(scale / 2, 16)
    }
    private var tileRadius: CGFloat { arc ? 12 : scale * corner }

    /// Pinned squares in colour, in the column with titles only (#1867):
    /// the column of icons keeps its usual squares.
    private var colours: Bool { prefs.pinColours && !prefs.iconColumn && !prefs.iconsOpened }

    /// With Pinned squares in colour, the live square takes the window's
    /// ground, as in Arc, so its icon and border stand out.
    private var liveGround: Color {
        if colours { return Palette.ground }
        if arc { return scheme == .dark ? Color.white.opacity(bare ? 0.18 : 0.5) : Color.white.opacity(0.92) }
        return greys.pinLive
    }

    private var restTileFill: Color {
        if bare { return Color.clear }
        if arc { return scheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.45) }
        return greys.tile
    }

    private var hoverTileFill: Color {
        if arc { return scheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.72) }
        return greys.tileHover
    }

    /// Under a pane of Liquid Glass the live square leaves its grey out;
    /// in colour it keeps its own ground and border (LiquidTab.glassOnPin).
    private var glass: Bool { LiquidTab.glassOnPin(liquid: liquid, pins: prefs.liquidPins, colours: colours) }

    /// The square's grey, as `background` paints it: the unread badge's ring.
    /// Bare (the space's own): clear at rest, so only the icon shows.
    private var squareGround: Color {
        live ? liveGround : selected ? greys.wash : hovering ? greys.tileHover : (bare ? .clear : greys.tile)
    }

    /// The pin's letter: full ink with High contrast text, otherwise the
    /// ground's soft grey (see Door) until the square is live or under the
    /// pointer.
    private var pinLetter: Color {
        if live || prefs.highContrastText { return Palette.ink }
        return hovering ? Palette.ink.opacity(0.7) : greys.muted
    }

    /// Sleeping squares dim unless Pinned squares in colour keeps them at
    /// full strength.
    private var dimmed: Bool { tab.looksAsleep && !colours }

    /// Marked **Keep This Site Awake** on its site card, holding its page
    /// now, and Ring kept-awake tabs on in Settings: the pin the column
    /// rings. A site's choice follows its host, and a pin waiting since
    /// launch or put down holds no page.
    private var keptAwake: Bool { prefs.ringsKeptAwakeTabs && !tab.asleep && browser.keepsAwake(tab) }

    /// The icon whose colours the square's edge takes: the one drawn, when
    /// it is. A letter, a template symbol or Search's own page gives grey.
    private var edgeIcon: NSImage? {
        prefs.glyph == .icons && tab.icon?.isTemplate == false ? tab.icon : nil
    }

    var body: some View {
        Group {
            if lettering, !inMap {
                PinField(browser: browser, tab: tab)
            } else if let number = shortcutNumbers[tab.id] {
                TabShortcutNumber(number: number)
            } else if let pair {
                // A split pinned whole: each page's icon, where it stands.
                PairSquareIcons(split: pair.split, tabs: pair.tabs, scale: scale, dim: dimmed,
                                contrast: prefs.highContrastText)
            } else if nav.loading {
                // Its page on the way, as a row's ring says.
                Ring(size: scale * 11 / 34)
            } else if prefs.glyph == .icons, let icon = tab.icon {
                Mark(icon: icon, letter: tab.pin ?? "", size: iconSize, dim: dimmed,
                     contrast: prefs.highContrastText, backdrop: true)
            } else {
                Text(tab.pin ?? "")
                    .font(.system(size: scale * 12 / 34, weight: .medium))
                    .foregroundStyle(pinLetter.opacity(dimmed ? 0.45 : 1))
            }
        }
        .frame(width: pair == nil ? iconSize : min(width - 6, scale * 30 / 34),
               height: pair == nil ? iconSize : scale * 24 / 34)
        .modifier(SleepMoon(visible: tab.showsSleepMoon && !inMap && !lettering && shortcutNumbers[tab.id] == nil,
                            size: scale * 11 / 34))
        // What its page counts as waiting, as a row's title would have said
        // it: from the icon, not the square (UnreadBadge).
        .meetingBadge(showsMeeting, fits: meetingFits, unread: prefs.showsPinCounts && peek == nil && !lettering && shortcutNumbers[tab.id] == nil ? tab.unread : nil,
                      icon: iconSize, ring: squareGround)
        .frame(width: width, height: height)
        .background {
            Group {
                if titled {
                    // The pill past the square is the ground (PinSquareTitle).
                    Color.clear
                } else if live {
                    // Darker than the resting squares' grey by as much as a live
                    // row is darker than the white it sits on (Drice: the live
                    // pin barely showed among the others).
                    RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                        .fill(glass ? Color.clear : liveGround)
                        // The border under Increase contrast's edge, which marks the live square.
                        .overlay {
                            if colours {
                                PinBorder(icon: edgeIcon, scale: scale, hovering: hovering)
                                    .environment(\.pinCorner, tileRadius / max(1, scale))
                            } else if arc && !glass {
                                RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                                    .strokeBorder(scheme == .dark ? Color.white.opacity(bare ? 0.16 : 0.44) : Color.black.opacity(0.08),
                                                  lineWidth: scheme == .dark && !bare ? 2 : 0.5)
                            }
                        }
                        .overlay { if !glass { LiveContrastEdge(radius: tileRadius) } }
                        .shadow(color: .black.opacity(arc && !glass ? (scheme == .dark ? 0.25 : 0.08) : 0),
                                radius: arc && !glass ? 4 : 0, y: 1)
                        .modifier(LiveMatch(id: LivePill.id(browser), in: pill, tab: glass ? tab.id : nil))
                } else {
                    RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                        .fill(selected ? greys.wash :
                              hovering ? hoverTileFill : restTileFill)
                        // A pin whose site is kept awake, holding its page
                        // behind another tab: a thin ring of its icon's
                        // colours, on its own grey, where the one you're on
                        // has its solid ground. Picked with ⌘, the selection's
                        // edge is enough.
                        .overlay {
                            if keptAwake, !selected {
                                PinRing(icon: edgeIcon, radius: tileRadius, line: scale * 1.25 / 34)
                                    .transition(.opacity)
                            }
                        }
                }
            }
            .animation(Motion.quick, value: live)
            .animation(Motion.quick, value: keptAwake)
        }
        .overlay {
            if selected && !titled {
                RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            // The peek opened from it, while it is up.
            if let page = peek {
                PeekBadge(page: page, size: scale * 16 / 34)
                    .offset(x: scale * 4 / 34, y: -scale * 4 / 34)
            } else {
                // The camera or the microphone live (CaptureSign.swift).
                CaptureDot(tab: tab)
            }
        }
        .animation(Motion.quick, value: peek?.id)
        .contentShape(RoundedRectangle(cornerRadius: tileRadius, style: .continuous))
        .modifier(TabPress(enabled: !lettering && !pickedAmongOthers, active: live, selected: $selectedOnPress, again: { opened in
            // A double-click: home, from this square or another (PinDouble).
            guard PinDouble.goesHome(clicks: 2, live: live, opened: opened, wandered: PinDouble.wandered(tab)) else { return }
            browser.clearTabSelection()
            browser.goHome(tab)
        }) {
            browser.clearTabSelection()
            browser.select(tab, taking: true)
        })
        .modifier(OneClick(double: false) {
            guard !selectedOnPress, TabClick.flags.intersection([.command, .shift, .option]).isEmpty else { return }
            // The pin you're on, its video full screen elsewhere: the video
            // front (FullScreenReturn.swift). Otherwise nothing, as before.
            guard !live else { FullScreenReturn.front(tab); return }
            browser.clearTabSelection()
            browser.select(tab, taking: true)
        })
        .modifier(ModifiedTabClick(browser: browser, tab: tab, allowsOptionActions: !lettering))
        // Its page plays sound, or was muted: the icons-only tile's speaker,
        // in the square's bottom corner, above the square's own gestures
        // (idea 1328): a press on the speaker mutes and does nothing else —
        // it used to take the page from the pin you were on as well.
        .overlay(alignment: .bottomTrailing) {
            if CornerSpeaker.shows(for: tab), !lettering, !titled { CornerSpeaker(tab: tab) }
        }
        .animation(Motion.quick, value: CornerSpeaker.shows(for: tab))
        // Put down, like ⌘W: close() is what knows a pin isn't removed.
        .overlay { MiddleClick { browser.close(tab) } }
        .onHover { on in
            hovering = on
            // A glance at its page, when it is asked for (PinPreview.swift).
            if !inMap { PinPreview.hover(on, tab: tab, in: browser) }
        }
        .contextMenu { TabMenu(browser: browser, tab: tab, close: { browser.close(tab) }) }
        // Another space's page draws its squares too: only this space's say
        // where they are.
        .modifier(SiteCardPanel.Square(id: tab.id, on: !inMap && browser.tabs.contains { $0 === tab }))
        // The glance says its name, and more.
        // With the glance on, the tooltip stays empty so it isn't covered; VoiceOver still has the meeting.
        .meetingHelp(showsMeeting && !prefs.pinPreviews, prefs.pinPreviews ? "" : tab.label)
        .animation(nil, value: hovering)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}

/// The icons of a split pinned whole, in one square: each page's where the
/// page stands in the split, side by side or stacked, as the split is laid.
private struct PairSquareIcons: View {
    let split: TabSplit
    let tabs: [Tab]
    let scale: CGFloat
    let dim: Bool
    let contrast: Bool

    /// Laid evenly: a square is too small for the shares to mean much.
    private var even: TabSplit {
        var even = split
        even.makeEven()
        return even
    }

    var body: some View {
        GeometryReader { geo in
            let laid = even.geometry(in: geo.size, gutter: scale * 2 / 34)
            let side = min(scale * (tabs.count > 2 ? 11 : 14) / 34,
                           laid.pages.map { min($0.width, $0.height) }.min() ?? 0)
            ZStack(alignment: .topLeading) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                    if index < laid.pages.count {
                        PairSquareIcon(tab: tab, size: side, dim: dim, contrast: contrast)
                            .frame(width: side, height: side)
                            .position(x: laid.pages[index].midX, y: laid.pages[index].midY)
                    }
                }
            }
        }
    }
}

private struct PairSquareIcon: View {
    @ObservedObject var tab: Tab
    let size: CGFloat
    let dim: Bool
    let contrast: Bool

    var body: some View {
        Mark(icon: tab.icon, letter: tab.pin ?? tab.monogram, size: size, dim: dim || tab.looksAsleep,
             contrast: contrast, backdrop: true)
    }
}

/// A loose row of the column: the key it is drawn under (Browser.rowKey),
/// its place among the loose rows and the tab in it.
private struct LooseRow: Identifiable {
    let id: Int
    let index: Int
    let tab: Tab
}

/// One tab, as a line in the column.
///
/// It doesn't watch the Browser. The little of it a row shows is read as the
/// column makes the row, and a row is drawn again only when that, its tab or
/// the settings change (==): watching the whole Browser, every row was drawn
/// again for anything that changed in the window. The Browser is kept for
/// what a click on the row does.
/// What a row's mark under the pointer is: a loose or grouped tab's cross,
/// a pin's minus that puts it down (#1050: none once it is down), or with
/// Settings › Spaces & Pins › A pinned row's cross deletes the pin, a
/// pin's cross that deletes it, put down or not (idea 1453).
enum RowCross {
    static func symbol(pinned: Bool, deletes: Bool) -> String {
        pinned && !deletes ? "minus" : "xmark"
    }

    static func shows(pinned: Bool, asleep: Bool, deletes: Bool) -> Bool {
        !pinned || !asleep || deletes
    }
}

private struct SideRow: View, Equatable {
    @Environment(\.liquidTabs) private var liquid
    @Environment(\.greys) private var greys
    @Environment(\.colorScheme) private var scheme
    @Environment(\.arcSidebar) private var arcEnv
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    @ObservedObject var nav: Navigation
    let live: Bool
    let pill: Namespace.ID
    let close: () -> Void
    var interactive = true
    /// Its address being typed in the row.
    private let editing: Bool
    /// Picked with ⌘ or ⇧.
    private let selected: Bool
    /// Picked along with others: its press leaves the pick be.
    private let pickedAmongOthers: Bool
    /// The peek opened from it, while it is up.
    private let peek: Tab?
    /// Bumped when what was typed in a tab can't be gone to (see Shake).
    private let refusals: Int
    /// In a group, with groups on: a page put away from it stays a row there.
    private let grouped: Bool
    /// Icons only: the row is its tile, as the column of icons draws it
    /// (SideIcons.swift). The same view either way, so ⌘S turns the column
    /// without making another view for every tab and taking its place again.
    private let compact: Bool
    /// The icons opened over the page: the tile's title beside it.
    private let titled: Bool

    init(browser: Browser, prefs: Preferences, tab: Tab, live: Bool, pill: Namespace.ID,
         close: @escaping () -> Void, interactive: Bool = true, grouped: Bool? = nil,
         compact: Bool = false, titled: Bool = false) {
        self.browser = browser
        self.prefs = prefs
        self.tab = tab
        nav = tab.nav
        self.live = live
        self.pill = pill
        self.close = close
        self.interactive = interactive
        self.compact = compact
        self.titled = titled
        // Only the column's own row: the map of every space's rows (SideBar.pages)
        // holds this space's rows too, and a second field there took the keys
        // from this one, which ended the edit as soon as it began.
        editing = interactive && browser.editingTab == tab.id
        selected = browser.selectedTabIDs.contains(tab.id)
        pickedAmongOthers = browser.isPickedAmongOthers(tab)
        peek = browser.peekPage(for: tab)
        refusals = browser.refusals
        // Another space's row in the map says itself: the browser knows
        // only this space's groups.
        self.grouped = prefs.usesTabGroups && (grouped ?? (browser.group(of: tab) != nil))
    }

    /// The close action is left out: it closes the same tab every time.
    static func == (a: SideRow, b: SideRow) -> Bool {
        a.browser === b.browser && a.prefs === b.prefs && a.tab === b.tab && a.live == b.live
            && a.pill == b.pill && a.interactive == b.interactive && a.editing == b.editing
            && a.selected == b.selected && a.pickedAmongOthers == b.pickedAmongOthers
            && a.peek === b.peek && a.refusals == b.refusals
            && a.grouped == b.grouped && a.compact == b.compact && a.titled == b.titled
    }

    @State private var hovering = false
    @State private var selectedOnPress = false
    @State private var shake: CGFloat = 0
    @State private var pressed = false
    /// The page process's memory, in the title's place once the pointer has
    /// rested here (Settings › Tabs › Memory).
    @State private var memory: String?

    /// The ring, which stays for as long as the page loads and so keeps a
    /// place of its own at the end of the row. The cross is only there under
    /// the pointer, and takes none. A speaker is a corner on the mark
    /// (CornerSpeaker), out of the row's way.
    private var status: Bool { !editing && nav.loading }
    /// A row with a peek opened from it: the peek's icon at its end, as on
    /// a square's corner.
    private var peeking: Bool { !editing && peek != nil }
    /// Where the page is, said on the row you're on (Settings › Tabs › Show
    /// the address on the tab you're on).
    private var rest: AtRest? { live && !editing ? AtRest.said(tab.restAddress, always: prefs.showsAddress) : nil }
    private var atRest: Bool { rest != nil }
    /// A pin already put down has nothing left to put down: no minus (#1050).
    /// Its cross, which deletes it (idea 1453), still has something to do.
    private var closable: Bool { RowCross.shows(pinned: tab.pin != nil, asleep: tab.asleep, deletes: prefs.pinCrossDeletes) }
    /// Keep the badge before the hover mask. A number has its own trailing
    /// padding, and a loading ring disables the mask. A peek reserves its 16
    /// points, the 8-point gap and 7-point row inset.
    private static let crossFade: CGFloat = 16
    private static let crossEnd: CGFloat = 26
    private var badgeClearance: CGFloat {
        guard hovering, closable, !status, !(interactive && shortcutNumbers[tab.id] != nil) else { return 0 }
        return Self.crossFade + Self.crossEnd - (peeking ? 8 + 16 + 7 : 10)
    }
    /// A pinned row whose cross deletes the pin (Settings › Spaces & Pins ›
    /// A pinned row's cross deletes the pin).
    private var deletes: Bool { tab.pin != nil && prefs.pinCrossDeletes }
    /// A grouped tab holding no page — put away with its minus (Browser.putAway),
    /// put to sleep, or not opened since launch: the row stays, dimmed as a
    /// pin put down is, so the minus is seen to have done something. Lit
    /// under the pointer as any other sleeping row, and as its pill across
    /// the top is (TabPill.dim, idea 950).
    /// Read from the tab here, not when the column made the row: the column
    /// isn't drawn again when one of its tabs lets its page go.
    private var putAway: Bool { grouped && tab.asleep && !live && !hovering }
    /// Any other tab asleep, with Settings › Tabs › Dim sleeping tabs on:
    /// faded until the pointer is on it.
    private var dim: Bool { prefs.dimsSleepingTabs && tab.looksAsleep && !live && !hovering && !putAway }
    /// Its site marked Keep This Site Awake on its card, holding a page
    /// behind another tab, and Ring kept-awake tabs on in Settings: the row
    /// the column rings. Any tab, pinned or loose.
    private var keptAwake: Bool { prefs.ringsKeptAwakeTabs && !tab.asleep && browser.keepsAwake(tab) }
    /// The icon whose colours the ring takes: the one drawn, when it is.
    private var keptAwakeIcon: NSImage? {
        prefs.glyph == .icons && tab.icon?.isTemplate == false ? tab.icon : nil
    }
    private var isArc: Bool { arcEnv || prefs.usesArcSidebar }
    private var rowCorner: CGFloat { isArc ? 10 : 9 }

    /// The mark's size, shared by the mark and the ring round it.
    private var markSize: CGFloat { isArc ? (prefs.roomyTabs ? 18 : 16) : (prefs.roomyTabs ? 17 : 15) }

    var body: some View {
        if compact {
            // The tile, and the title beside it while the icons are opened
            // over the page: the views the column of icons draws, in the
            // row's place (Icons only).
            IconTileRow(browser: browser, prefs: prefs, tab: tab,
                        titled: titled && interactive, interactive: interactive, close: close,
                        live: live, pill: pill) {
                IconTile(browser: browser, prefs: prefs, tab: tab, nav: nav, live: live,
                         pill: pill, close: close, interactive: interactive,
                         inPill: titled && interactive)
            }
        } else if interactive {
            controls(appearance(withCross))
        } else {
            // The space map keeps a second set of rows ready for a swipe.
            // It never takes a click or a hover. Keep the same layout and
            // clipping without a mask, gestures or menus for every copy.
            appearance(line.clipped())
                .animation(Motion.quick, value: dim)
                .transition(.scale(scale: 0.94, anchor: .leading).combined(with: .opacity))
        }
    }

    /// The row with its title.
    private var line: some View {
        let _ = Bench.count("row")
        return HStack(spacing: isArc ? 10 : 8) {
            let title = HStack(spacing: isArc ? 10 : 8) {
                if editing {
                    TabAddressField(browser: browser)
                        .frame(height: 16)
                } else {
                    // The site's icon, or with Letters its letter: beside the
                    // title either way, as Settings says (#919).
                    if !tab.isBlank {
                        Mark(icon: prefs.glyph == .icons ? tab.icon : nil, letter: tab.monogram, size: markSize,
                             dim: putAway || dim, contrast: prefs.highContrastText)
                            // A tab whose site is kept awake on its card,
                            // holding its page: its icon's colours round the
                            // mark.
                            .modifier(KeptAwakeMark(icon: keptAwakeIcon, size: markSize,
                                                    shown: keptAwake && !live && !editing))
                            .modifier(SleepMoon(visible: interactive && tab.showsSleepMoon))
                            // A coding agent at work here: a dot on the
                            // icon's corner, the row as it was. A speaker
                            // takes that corner while the page plays, as it
                            // does on a pinned square (CornerSpeaker).
                            .overlay(alignment: .bottomTrailing) {
                                if interactive, CornerSpeaker.shows(for: tab) {
                                    CornerSpeaker(tab: tab, size: 11)
                                } else if tab.agent || tab.agentWorking {
                                    AgentMark(tab: tab)
                                }
                            }
                            // A pinned row away from its page: the icon takes
                            // it back (PinIconHome).
                            .modifier(PinIconHome(browser: browser, tab: tab, enabled: interactive))
                        // Away from its page, with Settings › Spaces & Pins › A
                        // slash on a pinned row away from its page: a slash
                        // between the icon, which is the way back, and where
                        // the pin is now, as in Arc.
                        if prefs.pinSlash, PinIconHome.wandered(tab) {
                            Text("/")
                                .font(.system(size: prefs.sideTitle + 3, weight: .bold))
                                .foregroundStyle(colour.opacity(0.4))
                                .fixedSize()
                                // A point nearer the title: its first
                                // letter brings a margin of its own, and
                                // the slash leans away from it at the foot,
                                // so even spacing read as wider on the right.
                                .padding(.trailing, -1)
                                .accessibilityHidden(true)
                        }
                    }
                    if tab.bench, !tab.agent {
                        // A script's tab, not yours.
                        Image(systemName: "flask")
                            .font(.system(size: 9))
                            .foregroundStyle(colour.opacity(0.7))
                            .help("Opened by a script")
                    }
                    if tab.shy {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 9))
                            .foregroundStyle(colour.opacity(0.7))
                    }
                    if tab.recording {
                        // An extension recording from this page (RecordingIndicator).
                        Image(systemName: "record.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(colour.opacity(0.8))
                            .help("Recording")
                    }
                    // SideRow already observes the tab. Only give its signs
                    // their own state and subscriptions while they are in use.
                    if tab.capture.any { CaptureSign(tab: tab, colour: colour) }
                    if !tab.blockedPopups.isEmpty { PopupSign(browser: browser, tab: tab, colour: colour) }
                    if tab.translation != nil { TranslateSign(tab: tab, colour: colour) }
                    if tab.agent { AgentTabName(tab: tab, colour: ink) }
                    TitleAtRest(label: tab.label, rest: rest, shown: atRest, hovering: hovering,
                                size: prefs.sideTitle, colour: ink, roomy: true, dim: putAway || dim, memory: memory,
                                tidy: tab.glint, pullRequestStatus: tab.pullRequestStatus, badgeSpacing: 8,
                                badgeClearance: badgeClearance)
                        .fontWeight(isArc && live ? .medium : .regular)
                }
            }
            // Pushed to the leading edge by its frame, not a Spacer: the
            // row's spacing before a Spacer kept the title 8 points further
            // from the right edge than the icon is from the left, and a long
            // title's ellipsis further still (idea 1032).
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .padding(.trailing, status || peeking ? 0 : 10)
            .frame(height: prefs.sideRow)

            if interactive {
                title.contentShape(Rectangle())
                    // In the Arc column a loose tab is picked up without
                    // opening its page. The ordinary click still chooses it
                    // on release (OneClick), and the press's give is unchanged.
                    .modifier(TabPress(enabled: !editing && !pickedAmongOthers && (!isArc || tab.pin != nil),
                                       active: live, selected: $selectedOnPress, pressing: $pressed,
                                       standsAside: { CornerSpeaker.hovered.contains(tab.id) }) {
                        browser.clearTabSelection()
                        browser.select(tab, taking: true)
                    })
            } else {
                title
            }

            if peeking, let page = peek {
                // Under the pointer the cross takes its place, unless the
                // ring already holds the end of the row.
                PeekBadge(page: page, size: 16)
                    .opacity(hovering && !status ? 0 : 1)
            }

            if interactive, !editing, let number = shortcutNumbers[tab.id] {
                TabShortcutNumber(number: number)
                    .padding(.trailing, status ? 0 : 28)
            }

            if status {
                // The ring while the page is still coming; the cross takes
                // its place under the pointer.
                Ring()
                    .transition(.opacity)
                    .frame(width: 15, height: 15)
                    .opacity(hovering ? 0 : 1)
            }
        }
        .padding(.trailing, status || peeking ? 7 : 0)
        .frame(height: prefs.sideRow)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var withCross: some View {
        line
        // The title keeps its length under the pointer and fades out
        // beneath the cross, rather than being cut shorter, so its end
        // doesn't jump on each row the pointer passes.
        .mask {
            if hovering && closable && !editing && !status {
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Self.crossFade)
                    Color.clear.frame(width: Self.crossEnd)
                }
            } else {
                Rectangle()
            }
        }
        .overlay(alignment: .trailing) {
            if !editing {
                ZStack {
                    if hovering && closable {
                        // A pinned row is put down, not closed (see
                        // Browser.close), and says so, as Arc's does. A
                        // grouped tab's cross closes it, as a loose tab's
                        // does (idea 1412).
                        Image(systemName: RowCross.symbol(pinned: tab.pin != nil, deletes: prefs.pinCrossDeletes))
                            .font(.system(size: isArc ? 9 : 8, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                            .frame(width: isArc ? 18 : 15, height: isArc ? 18 : 15)
                            .background(Palette.ink.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: isArc ? 5 : 9, style: .continuous))
                            .transition(.opacity)
                    }
                }
                .frame(width: 15, height: 15)
                .overlay {
                    Color.clear
                        .frame(width: 30, height: prefs.sideRow)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard hovering && closable else { return }
                            if deletes { browser.deletePin(tab) } else { close() }
                        }
                }
                .padding(.trailing, 7)
            }
        }
    }

    private func appearance(_ content: some View) -> some View {
        content
        .animation(Motion.quick, value: nav.loading)
        .animation(Motion.quick, value: tab.blockedPopups.isEmpty)
        .animation(Motion.quick, value: tab.translation == nil)
        .animation(Motion.quick, value: peeking)
        .background { ground.animation(Motion.quick, value: live) }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: rowCorner, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
    }

    private func controls(_ content: some View) -> some View {
        content
        .modifier(Shake(travel: shake))
        .modifier(Give(pressed: pressed && prefs.tabsGive))
        .contentShape(RoundedRectangle(cornerRadius: rowCorner, style: .continuous))
        .modifier(OneClick(double: false, standsAside: { CornerSpeaker.hovered.contains(tab.id) }) {
            guard !selectedOnPress, TabClick.flags.intersection([.command, .shift, .option]).isEmpty else { return }
            browser.clearTabSelection()
            if live { browser.clickedTabOnScreen(tab, clicks: TabClick.clicks) } else { browser.select(tab, taking: true) }
        })
        .modifier(ModifiedTabClick(browser: browser, tab: tab, enabled: !editing))
        .overlay { SidebarRowTarget(browser: browser, tab: tab, splitView: prefs.splitView, close: close) }
        .tabMemoryTitle(tab, enabled: prefs.showsTabMemory && !editing,
                        hovering: hovering, memory: $memory)
        .onHover(perform: hover)
        // A pinned row's glance, as a square's (PinPreview.swift, #1834), and
        // any row's with Preview every tab on hover on (#2057).
        .modifier(SiteCardPanel.Square(id: tab.id, on: tab.pin != nil || (hovering && prefs.tabPreviews), row: true))
        .onAppear { Bench.rowAppeared(tab.id, hover: hover) }
        .onDisappear { Bench.rowDisappeared(tab.id) }
        // Another space's tab come into this row (Browser.rowKey).
        .onChange(of: tab.id) { was, now in
            Bench.rowDisappeared(was)
            Bench.rowAppeared(now, hover: hover)
        }
        .contextMenu { TabMenu(browser: browser, tab: tab, close: close) }
        .overlay {
            if tab.pin == nil && prefs.dropsOntoTabs { MergeHint(browser: browser, tab: tab) }
        }
        .animation(nil, value: hovering)
        .animation(Motion.glide, value: editing)
        .animation(Motion.quick, value: dim)
        .onChange(of: refusals) { _, _ in
            guard editing else { return }
            shake = 0
            withAnimation(.easeOut(duration: 0.5)) { shake = 1 }
        }
        .transition(.scale(scale: 0.94, anchor: .leading).combined(with: .opacity))
    }

    private func hover(_ over: Bool) {
        hovering = over
        if interactive, !editing, tab.pin != nil || prefs.tabPreviews { PinPreview.hover(over, tab: tab, in: browser) }
    }

    @ViewBuilder
    private var ground: some View {
        if live {
            ZStack(alignment: .leading) {
                // Under a pane of Liquid Glass, the glass is its ground.
                // On Bold, the tab in front a card of the page's ground, as Arc's.
                Rectangle().fill(liquid ? Color.clear : greys.sidebarRowLive(arc: isArc, dark: scheme == .dark))
                if prefs.showsReading {
                    GeometryReader { geo in
                        ReadingFill(meter: tab.meter, width: geo.size.width)
                    }
                }
                // Where the tab in front is drawn, for the bench
                // (`columnscroll`'s "live"): the rows are lazy. Test runs only.
                if Store.testing && interactive {
                    Color.clear
                        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { SideBar.liveRows[tab.id] = $0 }
                        .onDisappear { SideBar.liveRows[tab.id] = nil }
                }
                // Increase contrast on: an edge of ink (the glass is its own).
                if !liquid { LiveContrastEdge(radius: rowCorner) }
                if isArc && !liquid {
                    RoundedRectangle(cornerRadius: rowCorner, style: .continuous)
                        .strokeBorder(scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.06),
                                      lineWidth: 0.5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: rowCorner, style: .continuous))
            .shadow(color: .black.opacity(!liquid && (isArc || greys.bold)
                                          ? (isArc ? (scheme == .dark ? 0.22 : 0.07) : 0.12) : 0),
                    radius: !liquid && (isArc || greys.bold) ? (isArc ? 4 : 2) : 0, y: 1)
            .modifier(LiveMatch(id: LivePill.id(browser), in: pill, tab: tab.id, reading: prefs.showsReading))
        } else if selected {
            RoundedRectangle(cornerRadius: rowCorner, style: .continuous)
                .fill(greys.wash)
        } else if hovering {
            RoundedRectangle(cornerRadius: rowCorner, style: .continuous)
                .fill(greys.sidebarRowHover(arc: isArc, dark: scheme == .dark))
        }
    }

    /// The row's ink, before a put-away row's dim. The title takes that dim
    /// as a fade of its own (TitleAtRest.dim), as a sleeping title does,
    /// since the ink changes at once under the pointer.
    private var ink: Color {
        if live || prefs.highContrastText { return Palette.ink }
        if isArc {
            return hovering ? Palette.ink.opacity(0.92) : Palette.ink.opacity(0.76)
        }
        return hovering ? Palette.ink.opacity(0.7) : greys.muted
    }

    private var colour: Color { putAway ? ink.opacity(0.45) : ink }
}

/// A row that is an action rather than a page. Quiet until the pointer is on it.
struct Quiet: View {
    @Environment(\.greys) private var greys
    let icon: String
    let title: String
    var height: CGFloat = 28
    var size: CGFloat = 12.5
    /// The icon alone, in the middle: the column of icons' new tab.
    var centred = false
    var arc = false
    let act: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            HStack(spacing: arc ? 10 : 8) {
                if centred { Spacer(minLength: 0) }
                Image(systemName: icon)
                    .font(.system(size: arc ? 11.5 : 10, weight: .medium))
                    .frame(width: 15)
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: size))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(arc ? (hovering ? Palette.ink.opacity(0.92) : Palette.ink.opacity(0.68))
                             : (hovering ? Palette.ink.opacity(0.7) : greys.faint))
            .padding(.leading, centred ? 0 : 10)
            .frame(height: height)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: arc ? 10 : 9, style: .continuous)
                    .fill(hovering ? greys.hover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: arc ? 10 : 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

/// The line between what is kept and the tabs that come and go, as Arc
/// draws it over its Today tabs, with Clear at its end under the pointer:
/// the tabs below it closed, everything above it left as it was.
struct KeepLine: View {
    static let height: CGFloat = 18
    /// How many are drawn in the column, for the bench (`columnscroll`):
    /// not the map's (inSpaceMap). Test runs only.
    @MainActor static var drawn = 0
    @Environment(\.inSpaceMap) private var inMap
    /// Whether there is anything under it to clear.
    let clears: Bool
    var arc = false
    let act: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(arc ? Palette.ink.opacity(0.08) : Palette.hairline)
                .frame(height: 1)
            if clears && hovering {
                Button(action: act) {
                    HStack(spacing: 3) {
                        if !arc {
                            Image(systemName: "arrow.down")
                                .font(.system(size: 8, weight: .semibold))
                        }
                        Text("Clear")
                            .font(.system(size: 11, weight: arc ? .medium : .regular))
                    }
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, arc ? 6 : 0)
                    .padding(.vertical, arc ? 2 : 0)
                    .background {
                        if arc {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(Palette.ink.opacity(0.06))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .shortcutHelp { "Close the tabs under the line. Pins and groups stay; \($0.display("file.reopen") ?? "Reopen Closed Tab") brings them all back." }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: KeepLine.height)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onAppear { if Store.testing, !inMap { KeepLine.drawn += 1 } }
        .onDisappear { if Store.testing, !inMap { KeepLine.drawn -= 1 } }
        .animation(Motion.quick, value: hovering)
    }
}

/// The space's icon and name above the column's rows, as Arc heads its
/// pinned tabs with the space's name (Settings › Spaces & Pins › Advanced ›
/// Space name above the tabs). One quiet line: the icon in the space's
/// colour, the name in the muted ink, and a small chevron that folds the
/// space's bookmarks and pins away and back.
struct SpaceHeading: View {
    static let height: CGFloat = 28
    let space: Space
    let size: CGFloat
    var arc = false
    /// A right-click's Convert to Folder… (SpaceFolders.swift).
    var convert: ((UUID) -> Void)? = nil
    /// Whether the chevron is shown at all: only when Fold pins under
    /// the space's name is on. Off, the heading is the quiet line it always was.
    var showsChevron = false
    /// Folds the bookmarks and pins under the name, or opens them again.
    /// Nil while another space is drawn as a preview: the chevron keeps
    /// its place there, drawn as what it would say, with nothing to press.
    var toggle: (() -> Void)? = nil

    @State private var hovering = false

    private var collapsed: Bool { space.collapsed == true }
    private var chevron: String { collapsed ? "chevron.right" : "chevron.down" }
    private var help: String { collapsed ? "Show bookmarks and pins" : "Hide bookmarks and pins" }

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: arc ? 10 : 8) {
                Image(systemName: space.symbol)
                    .font(.system(size: size - 1, weight: .medium))
                    .foregroundStyle(space.tint ?? Palette.muted)
                    .frame(width: 16)
                Text(space.name)
                    .font(.system(size: arc ? size + 0.5 : size, weight: .semibold))
                    .foregroundStyle(arc ? Palette.ink.opacity(0.86) : Palette.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(space.name)
            if showsChevron {
                if let toggle {
                    Button(action: toggle) {
                        Image(systemName: chevron)
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                            .frame(width: 18, height: 18)
                            .background(Palette.ink.opacity(hovering ? 0.07 : 0), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering = $0 }
                    .help(help)
                    .accessibilityLabel(help)
                    .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
                    .animation(Motion.quick, value: hovering)
                } else {
                    Image(systemName: chevron)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: SpaceHeading.height)
        .contentShape(Rectangle())
        .contextMenu {
            if let convert {
                Button("Convert “\(space.name)” to Folder…") { convert(space.id) }
            }
        }
    }
}

/// The speaker at the end of a tab that plays sound, or that was muted and
/// so says it is: a press mutes the tab or lets it be heard again. Drawn as
/// it was before it could be pressed, with the cross's faint disc behind
/// it only while the pointer is on it.
struct Speaker: View {
    @ObservedObject var tab: Tab

    @State private var hovering = false

    var body: some View {
        Button(action: tab.toggleMute) {
            Image(systemName: tab.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 8))
                .foregroundStyle(Palette.muted)
                .frame(width: 15, height: 15)
                .background(Palette.ink.opacity(hovering ? 0.07 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tab.muted ? "Unmute Tab" : "Mute Tab")
        .animation(Motion.quick, value: hovering)
    }
}

/// A small square holding one symbol. Lit when what it opens is open.
struct Door: View {
    @Environment(\.greys) private var greys
    let icon: String
    var on = false
    var help = ""
    /// The command this button does too (Shortcuts.swift): its key, as it
    /// stands in Settings › Shortcuts, joins the tooltip (shortcutHelp).
    var shortcut: String? = nil
    /// What holding the button down opens, as Back and Forward list the
    /// pages that way. Nil, or a nil menu, and a hold is just a slow click.
    var held: (() -> NSMenu?)? = nil
    /// What right-clicking or double-clicking the button does instead of
    /// its ordinary click — opening the full Bookmarks or Extensions tab
    /// straight from the button (idea 1007).
    var alternate: (() -> Void)? = nil
    /// Moves the symbol sideways in its button, for one whose ink isn't
    /// centred in its own box: the puzzle's weighs almost a point left.
    var nudge: CGFloat = 0
    let act: () -> Void

    @State private var hovering = false
    /// The hold opened its menu: the click that ends the press is the
    /// menu's, not the button's.
    @State private var opened = false

    var body: some View {
        Button {
            if opened {
                opened = false
            } else if let alternate, (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                alternate()
            } else {
                act()
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                // At rest in the ground's own grey, as a tab's title is: the
                // plain ground's Palette.muted, but black or white let
                // through, so it stands off whatever it lies on. An opaque
                // mid grey vanished on glass with Transparency up, where the
                // ground is whatever is behind the window.
                .foregroundStyle(on ? Palette.ink : (hovering ? Palette.ink.opacity(0.7) : greys.muted))
                .offset(x: nudge)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(on ? greys.wash : (hovering ? greys.hover : .clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.35).onEnded { _ in
                guard let menu = held?() else { return }
                opened = true
                // Opened under the pointer while the button is still down,
                // so dragging onto a row and letting go picks it, as in
                // Safari. popUp returns once the menu has closed.
                menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
                // The press ended inside the menu, so no click may reach the
                // button after all; don't let this one swallow the next.
                DispatchQueue.main.async { opened = false }
            },
            isEnabled: held != nil
        )
        // A right-click opens `held`'s menu at once (as in Chrome) or runs
        // `alternate`; a double-click runs `alternate` without delaying a
        // plain click.
        .overlay { if held != nil || alternate != nil { RightClick(menu: held, alternate: alternate) } }
        .onHover { hovering = $0 }
        .shortcutHelp(help, shortcut)
        .animation(Motion.quick, value: hovering)
        .animation(Motion.quick, value: on)
    }
}

/// Catches a right-click (for a menu or an alternate action) and a double-click
/// (for an alternate action) over a door, and only those. SwiftUI has no
/// right-click of its own short of a context menu built when the view is drawn,
/// which would list the pages as they were then. This view answers the hit
/// test only for those events, so every plain click and the hover fall through
/// to the button beneath with no delay.
struct RightClick: NSViewRepresentable {
    var menu: (() -> NSMenu?)? = nil
    var alternate: (() -> Void)? = nil

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) {
        view.pages = menu
        view.alternate = alternate
    }

    final class Catcher: NSView {
        var pages: (() -> NSMenu?)?
        var alternate: (() -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            if DragStrip.probingRightClick { return pages != nil ? super.hitTest(point) : nil }
            guard let event = NSApp.currentEvent else { return nil }
            switch event.type {
            case .rightMouseDown:
                guard pages != nil || alternate != nil else { return nil }
                return super.hitTest(point)
            case .leftMouseDown:
                guard alternate != nil, event.clickCount >= 2 else { return nil }
                return super.hitTest(point)
            default:
                return nil
            }
        }

        override func mouseDown(with event: NSEvent) {
            if let alternate, event.clickCount >= 2 {
                alternate()
                return
            }
            super.mouseDown(with: event)
        }

        override func rightMouseDown(with event: NSEvent) {
            if let menu = pages?() {
                NSMenu.popUpContextMenu(menu, with: event, for: self)
            } else if let alternate {
                alternate()
            }
        }

        /// The same menu, for the bench (`columnmenu`).
        override func menu(for event: NSEvent) -> NSMenu? { pages?() }
    }
}

/// A pinned square picked up and carried across the grid, its travel its
/// own: only the square being carried redraws as the hand moves, and the
/// grid only when it changes place.
struct PinCarried: ViewModifier {
    let index: Int
    let cells: [CGRect]
    /// Carried out over the tabs (see Carried.cross): true while they show
    /// where it would land, and the square then stays out of the grid's way.
    var cross: ((CGPoint) -> Bool)? = nil
    /// Let go: true when the tabs took it.
    var land: ((CGPoint?) -> Bool)? = nil
    /// A Button also fires its press when a carry is let go over it.
    var button = false
    var step: (() -> Void)? = nil
    let move: (Int) -> Void

    @State private var held = false
    @State private var from = 0
    @State private var travel: CGSize = .zero
    /// Put back by SwiftUI when the drag is called off as well as when it
    /// ends: the square's look changing under the hand calls it off, and the
    /// square stayed floating (see CarryGuard).
    @GestureState private var carrying = false
    @State private var ticket = UUID()

    func body(content: Content) -> some View {
        content
            // Read where the square is drawn this frame, partway through the
            // spring to its new cell, and only for the square in hand.
            .visualEffect { [held, travel, from, cells] content, proxy in
                guard held else { return content.offset(.zero) }
                let frame = proxy.frame(in: .named("pins"))
                return content.offset(PinCarried.offset(travel: travel, from: from, cells: cells,
                                                        now: CGPoint(x: frame.midX, y: frame.midY)))
            }
            // Under the hand exactly, as a row is (see Carried).
            .transaction { if held { $0.animation = nil } }
            .zIndex(held ? 1 : 0)
            .shadow(color: .black.opacity(held ? 0.16 : 0), radius: 10, y: 3)
            .gesture(carry, including: button ? .subviews : .all)
            .highPriorityGesture(carry, including: button ? .all : .subviews)
            // One tap for an actual change of cell. A rejected move, a
            // neighbour making room and repeated pointer updates stay quiet.
            .onChange(of: index) { _, _ in if held { step?() } }
            .onChange(of: carrying) { _, now in if !now { callOff() } }
    }

    /// Measured in the grid's own space, not the square's: a square that
    /// has just been moved to a new cell would otherwise report the drag
    /// from where it now is, and shuttle between two cells.
    private var carry: some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("pins"))
            .updating($carrying) { _, carrying, _ in carrying = true }
            .onChanged { value in
                if !held {
                    held = true
                    from = index
                    CarryGuard.open(ticket, end: callOff)
                }
                travel = value.translation
                if cross?(value.location) == true { return }
                let target = PinCarried.target(travel: travel, from: from, cells: cells)
                if target != index {
                    withAnimation(Motion.settle) { move(target) }
                }
            }
            .onEnded { value in
                guard CarryGuard.close(ticket) else { return }
                _ = land?(value.location)
                withAnimation(Motion.settle) {
                    held = false
                    travel = .zero
                }
            }
    }

    /// Called off rather than let go: it stays in the cell it was last
    /// moved to, and nothing is dropped across.
    private func callOff() {
        CarryGuard.close(ticket)
        guard held else { return }
        _ = land?(nil)
        withAnimation(Motion.settle) {
            held = false
            travel = .zero
        }
    }

    /// The held square stays glued to the fingers; every other square is
    /// already where it belongs, because the move put it there. This only
    /// takes off what the held square got for free by changing cell under
    /// its own drag: as far as its centre is drawn `now`, which the spring
    /// to the new cell hasn't finished carrying yet.
    nonisolated static func offset(travel: CGSize, from: Int, cells: [CGRect], now: CGPoint) -> CGSize {
        guard cells.indices.contains(from) else { return .zero }
        let start = cells[from]
        return CGSize(width: travel.width - (now.x - start.midX), height: travel.height - (now.y - start.midY))
    }

    /// The cell the held square is over: the one whose centre is nearest to
    /// where the fingers have taken the square's own centre. Rows of
    /// different lengths have cells of different widths, so a count of
    /// steps along one axis would land in the wrong one.
    static func target(travel: CGSize, from: Int, cells: [CGRect]) -> Int {
        guard cells.indices.contains(from) else { return 0 }
        let start = cells[from]
        let point = CGPoint(x: start.midX + travel.width, y: start.midY + travel.height)
        func distance(_ cell: CGRect) -> CGFloat { hypot(cell.midX - point.x, cell.midY - point.y) }
        return cells.indices.min { distance(cells[$0]) < distance(cells[$1]) } ?? from
    }
}

/// Room left under the rows, laid out again on every frame of a change to it.
private struct EndInset: ViewModifier, Animatable {
    var bottom: CGFloat
    var animatableData: CGFloat { get { bottom } set { bottom = newValue } }
    func body(content: Content) -> some View { content.padding(.bottom, bottom) }
}

/// The foot's clip, with the air above it where the space's name shows for
/// a moment after a switch. Cut to its own height alone, the foot took the
/// name's capsule away and left the shadow it cast behind, lying flat
/// across the doors (SpaceDot).
private struct FootClip: Shape {
    var headroom: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY - headroom, width: rect.width, height: rect.height + headroom))
    }
}

/// Down by y, drawn again on every frame of a change to it.
private struct Rise: GeometryEffect {
    var y: CGFloat
    var animatableData: CGFloat {
        get { y }
        set { y = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 0, y: y))
    }
}

/// The column away, as ⌘S puts it, from the lights' row: where Safari and
/// Arc keep theirs, beside the window's own buttons, so the column can be
/// folded without a key (Preferences.foldButton). Out over the page (the
/// pointer at the edge brought it), the same click keeps it out beside the
/// page, as ⌘S does there.
struct FoldDoor: View {
    @ObservedObject var browser: Browser
    /// The column down the window's right side: the icon mirrored to it.
    let right: Bool

    var body: some View {
        Door(icon: right ? "sidebar.right" : "sidebar.left",
             help: browser.folded ? "Keep the Sidebar Out   ⌘S" : "Hide Sidebar   ⌘S") {
            browser.toggleFold()
        }
        .accessibilityLabel(browser.folded ? "Show Sidebar" : "Hide Sidebar")
    }
}

struct SharedRow: Equatable {
    let pins: [UUID?]
    let cells: [CGRect]
}

/// A page of the map's place in pages (`by`) and how many of its squares it
/// shares with the page before and after.
struct SwipeHeld {
    let by: CGFloat
    let before: Int
    let after: Int
}

/// A square every space has in the same place stands still as the pages
/// pass, drawn by whichever of the two pages is nearer.
struct SwipeHold: ViewModifier {
    @ObservedObject var offset: SwipeOffset
    let held: SwipeHeld
    let index: Int
    let page: CGFloat
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        let shift = offset.value + held.by
        let holds = offset.value != 0 && abs(shift) < page && index < (shift < 0 ? held.after : held.before)
        return content
            .offset(x: holds ? -(shift * scale).rounded() / scale : 0)
            .opacity(!holds || (shift > -page / 2 && shift <= page / 2) ? 1 : 0)
    }
}

extension SpaceButtons {
    /// How many of every profile's spaces the foot has room for, beside
    /// its other doors and the + at its corner: the one on screen as a
    /// squeezed button, the rest as dots or squeezed buttons. One at least.
    @MainActor static func room(for browser: Browser, width: CGFloat) -> Int {
        let prefs = browser.prefs
        let doors = SideFoot.doors(prefs, browser.gauge, hanging: browser.downloadsHanging, dot: browser.showsSpaces)
            + (prefs.spacePlus ? 1 : 0)
        let free = width - 2 * 10 + 2 - CGFloat(doors) * (26 + 2) - (20 + 2)
        let each = (prefs.spaceDots ? dotSlot : 20) + 2
        return max(1, 1 + Int((max(0, free) / each).rounded(.down)))
    }
}
