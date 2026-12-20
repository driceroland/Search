import SwiftUI

/// The only chrome there is. Titles, one of them in a grey pill, and the pill
/// slides from the tab you left to the tab you picked rather than blinking out
/// of one and into the other.
struct TabBar: View {
    /// The room kept at the start for the window's buttons: none to speak of
    /// in full screen, where macOS takes them away (idea 184), unless Search
    /// draws its own there (idea 1679).
    private var lights: CGFloat {
        browser.lightsAway ? 12 : Metrics.lights
    }

    @ObservedObject var browser: Browser

    @Namespace private var pill
    /// The live tab's glass, when it is glass (LiquidTab.swift). Kept, not
    /// watched: only its panes read it, and they watch it themselves. As a
    /// StateObject, each frame the glass moved (every frame of a scroll)
    /// drew the whole row again.
    @State private var lens = LensMotion()
    /// The height the tabs and the bar's buttons take, centred in the bar:
    /// above and below it the bar is title bar (see DragStrip.band).
    static let band: CGFloat = 30
    /// The neighbouring spaces' own grey, apart from this one's.
    @Namespace private var above
    @Namespace private var below

    /// Which tab is under the hand, where it started, and how far it has come.
    @State private var landing = false
    @State private var groupFrames: [UUID: GroupDropFrame] = [:]
    @State private var looseFrames = LooseFrames()
    @State private var insertion: RowPlacement?
    /// A tab of the run is being carried along it (see Carried).
    @State private var carrying = false
    private var runGap: CGFloat {
        carrying ? Metrics.tabGap + min(4, 24 / CGFloat(max(1, browser.tabs.count + browser.tabGroups.count))) : Metrics
            .tabGap
    }
    /// The plus only comes out when the pointer is in the row.
    @State private var nearby = false
    @State private var plussed = false
    /// What stands before the tabs besides the space's dot: the helm when
    /// it leads, the profile's badge once there are several profiles, and
    /// the address when it is in sight. The badge was left out, and the row
    /// was laid out 28 points wider than the window gave it.
    private var leading: CGFloat {
        (browser.prefs.navigationLeft && browser.prefs.helmDoors > 0 ? Metrics.helm(browser.prefs) - 8 + Metrics
            .tabGap : 0)
            + (browser.prefs.showsProfileDoor ? ProfileBadge.width + Metrics.tabGap : 0)
            + (browser.prefs.addressLine ? browser.prefs.addressWidth.width + AddressLine.after + Metrics.tabGap : 0)
    }
    /// How much wider the run's tabs were laid out than they were worked out
    /// to be (see `measures`).
    @State private var unaccounted: CGFloat = 0
    /// How wide the doors at the far end are, extension buttons included.
    @State private var doors: CGFloat = 0
    /// The space whose run was last brought to its tab: another one is a
    /// space coming in, not a tab picked (see reveal).
    @State private var revealedSpace: UUID?
    /// The width the tabs had when one was closed from the row. The ones
    /// left keep it for a moment, so the next cross comes to where the last
    /// one was and tabs can be closed one after another without chasing it
    /// (see hold). Made wide again once the closing stops.
    @State private var held: CGFloat?
    @State private var holding = 0

    var body: some View {
        let _ = Bench.count("tabbar")
        // A GeometryReader is only here to measure the width. Its content is
        // put in a stack of its own and told to fill it: left to itself a
        // reader pins whatever it holds to the top corner, which is the row
        // riding at the very top of the strip while the traffic lights centre
        // themselves halfway down it.
        GeometryReader { geo in
            // The row's measures, worked out once for the whole body: asked
            // for wherever they were needed, each a walk of the whole row,
            // they were worked out nine times over on every redraw.
            let row = measures(in: geo.size.width)
            ZStack(alignment: .leading) {
                // The empty half of the strip is what you grab to move the
                // window; the tabs keep the run they sit on, and the buttons
                // theirs, only as tall as they are: above and below them is
                // title bar too.
                DragStrip(
                    reserved: lights + dot + leading + (making ? min(540, row.room) : row.run) + Metrics
                        .tabGap + Metrics.plusWidth,
                    trailing: doors + 12,
                    band: making ? nil : TabBar.band,
                    onDoubleClick: { browser.newTabByHand() },
                    menu: { [weak b = browser] in b.map { ColumnMenu.make(for: $0, strip: true) } }
                )
                // And the corner the lights sit in, which is title bar too —
                // with the stretch past the plus a full row still keeps
                // (Metrics.tabRowHold), where to take hold when tabs fill it.
                DragStrip()
                    .frame(width: lights)
                    // Search's own buttons there in full screen, when
                    // Settings asks (FullScreenLights, idea 1679).
                    .overlay {
                        if browser.ownLights {
                            FullScreenLights(vertical: false)
                        }
                    }

                HStack(spacing: Metrics.tabGap) {
                    // Back, forward and reload by the lights, when asked.
                    if browser.prefs.navigationLeft, browser.prefs.helmDoors > 0 {
                        Helm(browser: browser)
                    }
                    // The space on screen, first, when there are spaces.
                    // Above the tabs, for the name it shows over them a moment
                    // after a switch.
                    // The profile, once there is more than one (see Profiles.swift).
                    if browser.prefs.showsProfileDoor {
                        ProfileBadge(browser: browser)
                    }
                    // The page's address, when it is to be in sight: before the tabs.
                    if browser.prefs.addressLine {
                        AddressLine(browser: browser, cardAtEnd: true)
                            .frame(width: browser.prefs.addressWidth.width)
                            .padding(.trailing, AddressLine.after)
                            .zIndex(2)
                    }
                    if browser.showsSpaces && !browser.prefs.showsSpaceButtons {
                        SpaceDot(browser: browser).zIndex(1)
                    }

                    // The tabs, in a run of their own. While they fit, it is
                    // exactly as wide as they are and nothing about the row
                    // changes. Past what the window holds at their narrowest
                    // it takes the room there is and scrolls inside its own
                    // edges — never under the lights, never over the doors —
                    // keeping the tab you are on in view.
                    // The spaces, one above the other: up or down over the bar
                    // and the next one's tabs come in as these go, with nothing
                    // between them (see SpaceSwipe). Past the last, a new one.
                    ZStack(alignment: .leading) {
                        if making {
                            NewSpaceCard(browser: browser, inline: true)
                                .fixedSize()
                                .modifier(SwipeShift(offset: browser.spaceSwipeOffset))
                        } else {
                            ScrollViewReader { reader in
                                ScrollView(.horizontal, showsIndicators: false) {
                                    // Every tab's width, worked out once for the run
                                    // rather than by every tab: each working-out walks
                                    // the whole row, group by group, and with 300 tabs
                                    // asking one after another a redraw of the strip
                                    // took over a second.
                                    let each = row.each
                                    HStack(spacing: runGap) {
                                        if browser.prefs.usesTabGroups {
                                            let pins = browser.drawnTabs.filter { $0.pin != nil }
                                            let pinSteps = steps(pins, each: each)
                                            ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                                                topTab(
                                                    tab,
                                                    index: index,
                                                    steps: pinSteps,
                                                    group: nil,
                                                    strip: geo.size.width,
                                                    each: each
                                                )
                                            }
                                            if pinLine {
                                                PinLine()
                                            }
                                            let ungrouped = browser.drawnTabs
                                                .filter { $0.pin == nil && browser.group(of: $0) == nil }
                                            let spaced = GroupBand.spaced(
                                                browser.tabGroups,
                                                looseAfter: !ungrouped.isEmpty
                                            )
                                            ForEach(browser.tabGroups) { group in
                                                let members = browser.visibleTabs(in: group)
                                                // An open group's band, its name
                                                // to its last tab (GroupBand); a
                                                // folded one is drawn as before.
                                                let banded = !group.collapsed
                                                GroupHeading(
                                                    browser: browser,
                                                    group: group,
                                                    horizontal: true,
                                                    dragSpace: "strip"
                                                )
                                                .background {
                                                    if banded {
                                                        GroupBand(
                                                            group: group,
                                                            piece: group.id,
                                                            first: true,
                                                            last: members.isEmpty
                                                        )
                                                    }
                                                }
                                                let memberSteps = steps(members, each: each)
                                                ForEach(Array(members.enumerated()), id: \.element.id) { index, tab in
                                                    topTab(
                                                        tab,
                                                        index: index,
                                                        steps: memberSteps,
                                                        group: group.id,
                                                        strip: geo.size.width,
                                                        each: each,
                                                        band: banded ? group : nil,
                                                        last: index == members.count - 1
                                                    )
                                                }
                                                if spaced.contains(group.id) {
                                                    GroupBand.Air()
                                                }
                                            }
                                            let ungroupedSteps = steps(ungrouped, each: each)
                                            ForEach(Array(ungrouped.enumerated()), id: \.element.id) { index, tab in
                                                topTab(
                                                    tab,
                                                    index: index,
                                                    steps: ungroupedSteps,
                                                    group: nil,
                                                    strip: geo.size.width,
                                                    each: each
                                                )
                                            }
                                        } else {
                                            // Drawn before the first tab that isn't a pin,
                                            // rather than by splitting the run in two: the
                                            // index and the places each tab is given are what
                                            // carrying one along the row works from.
                                            let shown = browser.drawnTabs
                                            let firstLoose = shown.firstIndex { $0.pin == nil }
                                            let shownSteps = steps(shown, each: each)
                                            ForEach(Array(shown.enumerated()), id: \.element.id) { index, tab in
                                                if pinLine, index == firstLoose {
                                                    PinLine()
                                                }
                                                topTab(
                                                    tab,
                                                    index: index,
                                                    steps: shownSteps,
                                                    group: nil,
                                                    strip: geo.size.width,
                                                    each: each
                                                )
                                            }
                                        }
                                    }
                                    .frame(height: TabBar.band)
                                    .animation(Motion.quick, value: runGap)
                                    .overlay(alignment: .leading) {
                                        if let line = insertion?.line,
                                           let frame = groupFrames[line.id]?.rect ?? looseFrames.rects[line.id] {
                                            GeometryReader { proxy in
                                                let edge = line.after ? frame.maxX : frame.minX
                                                // Bracket the edge above and below the moving label
                                                // so the guide never crosses its title.
                                                VStack(spacing: 0) {
                                                    Capsule().frame(width: 3, height: 5)
                                                    Spacer(minLength: 0)
                                                    Capsule().frame(width: 3, height: 5)
                                                }
                                                .foregroundStyle(Color.accentColor)
                                                .frame(height: proxy.size.height)
                                                .position(
                                                    x: edge - proxy.frame(in: .named("strip")).minX,
                                                    y: proxy.size.height / 2
                                                )
                                            }
                                            .allowsHitTesting(false)
                                            .accessibilityHidden(true)
                                        }
                                    }
                                    // What the run's tabs really take, against
                                    // what they were worked out to (see measures).
                                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { laid in
                                        let missed = max(
                                            0,
                                            (laid - content(in: geo.size.width, each: each)).rounded(.up)
                                        )
                                        if missed != unaccounted {
                                            unaccounted = missed
                                        }
                                        TabBar.laidOut = laid
                                    }
                                    .environment(\.rowCarrying, carrying)
                                    .onPreferenceChange(GroupDropFrames.self) { groupFrames = $0 }
                                }
                                .scrollDisabled(!row.overflowing)
                                // The run ends where its tabs do, so a tab
                                // carried past either end was cut off there.
                                // Not when it fills the row: its neighbours
                                // would show over the lights and the doors.
                                .scrollClipDisabled(carrying && !row.overflowing)
                                .frame(width: row.run)
                                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { TabBar.runShown = $0 }
                                // Only as tall as the tabs: a scroll view is
                                // AppKit's, over the strip that moves the
                                // window, and as tall as the bar it took every
                                // press above and below them too.
                                .frame(height: TabBar.band)
                                // The live tab as a pane of Liquid Glass, held
                                // to the run (LiquidTab.swift).
                                .liveLens(browser, motion: lens, spills: .vertical)
                                .onAppear {
                                    revealedSpace = browser.spaceID
                                    reveal(reader, in: geo.size.width)
                                }
                                .onChange(of: row.overflowing) { _, _ in reveal(reader, in: geo.size.width) }
                                .onChange(of: row.overflowing, initial: true) { _, now in TabBar.scrolls = now }
                                .onChange(of: row.overflowing, initial: true) { _, now in
                                    browser.topRun.overflowing = now
                                }
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                                    browser.topRun.frame = $0
                                }
                                .onDisappear { browser.topRun = (.zero, false) }
                                // Another space's run comes in on its tab,
                                // not gliding there from where the last was.
                                .onChange(of: browser.activeID) { _, _ in
                                    let arrived = revealedSpace != browser.spaceID
                                    revealedSpace = browser.spaceID
                                    reveal(reader, in: geo.size.width, gliding: !arrived)
                                }
                            }
                            .modifier(SwipeShift(offset: browser.spaceSwipeOffset))
                        }
                        // Always there, out of sight above and below, the swipe
                        // only moving them: put there as it set off, the bar
                        // was made over, and the window worked out again where
                        // it can be dragged by, past every tab — up to a tenth
                        // of a second before the row moved. Drawn again only
                        // for the space a slide brings from further along
                        // (beside, Browser.mapDrawn).
                        SwipeSided(side: browser.mapDrawn) { _ in
                            // Round the ends too, while the spaces wrap.
                            let before = browser.spaceIndex(spaceAt, step: -1), after = browser.spaceIndex(
                                spaceAt,
                                step: 1
                            )
                            if before >= 0 {
                                page(beside(before, -1), in: geo.size.width, pill: above)
                                    .modifier(SwipeShift(offset: browser.spaceSwipeOffset, by: -Metrics.strip))
                                    .accessibilityHidden(true)
                            }
                            if after < browser.spaces.count {
                                page(beside(after, 1), in: geo.size.width, pill: below)
                                    .modifier(SwipeShift(offset: browser.spaceSwipeOffset, by: Metrics.strip))
                                    .accessibilityHidden(true)
                            }
                        }
                        // The card for a new space, with its field, only while
                        // the fingers bring it.
                        if spaceAt + 1 >= browser.spaces.count, browser.drawsPage(after: spaceAt) {
                            SwipeCard(side: browser.swipeSide, browser: browser, inline: true)
                        }
                    }
                    .frame(width: making ? min(540, row.room) : row.run, height: Metrics.strip, alignment: .leading)
                    // Only up and down: a neighbour's row may run wider than this one.
                    .mask(Rectangle().frame(width: 4000, height: Metrics.strip))

                    // The way to a new page, right after the tabs rather than
                    // at the end of their run, so it is there however far the
                    // run has scrolled. Out of sight until the pointer is up here.
                    Button { browser.launch() } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Palette.muted)
                            .frame(width: 15, height: 15)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 6)
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(plussed ? Palette.hover : .clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .shortcutHelp("New Tab", "file.newTab")
                    .onHover { plussed = $0 }
                    .opacity(nearby ? 1 : 0)
                    .scaleEffect(nearby ? 1 : 0.7, anchor: .leading)
                    .allowsHitTesting(nearby)
                    .animation(Motion.settle, value: nearby)

                    Spacer(minLength: 0)

                    // Back, forward, reload, and the bookmarks, at the far end
                    // of the row. The dropdown hangs from the last one.
                    HStack(spacing: Metrics.tabGap) {
                        // A coding agent allowed in this window: its pill and
                        // Stop, here rather than over the page (AgentBanner).
                        AgentStatus(browser: browser, style: .door)
                        // A newer Search waiting (UpdateNotice).
                        UpdateNoticePill(prefs: browser.prefs)
                        // Only while a download is running, and a moment after.
                        FetchDoor(browser: browser, gauge: browser.gauge)
                        ExtensionSlot(browser: browser, puzzle: !browser.prefs.hidesExtensionsDoor)
                        if !browser.prefs.navigationLeft, browser.prefs.helmDoors > 0 {
                            Helm(browser: browser).padding(.trailing, 8)
                        }
                        if !browser.prefs.hidesBookmarksDoor {
                            BookmarkDoor(browser: browser, arrowEdge: .bottom)
                        }
                        SpaceButtons(browser: browser)
                    }
                    .background {
                        GeometryReader { box in
                            Color.clear
                                .onAppear { doors = box.size.width }
                                .onChange(of: box.size.width) { _, width in doors = width }
                        }
                    }
                }
                // The traffic lights are the system's. The row starts after
                // them and stays there — nothing here moves to get out of
                // their way, because nothing here was ever in it.
                .padding(.leading, lights)
                .padding(.trailing, 12)
                .coordinateSpace(name: "strip")

                // Above the tabs is title bar too. The run's scroll view is
                // AppKit's and reaches up into the title bar however short
                // it is made, so it took every press there: a strip of its
                // own lies over it, from end to end (#1321).
                if !making {
                    DragStrip()
                        .frame(height: (Metrics.strip - TabBar.band) / 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: Metrics.strip)
        .onHover { nearby = $0 }
        .onAppear { SpaceSwipe.shared.start(for: browser) }
        // A link dragged onto the row opens there.
        .onDrop(of: [.url, .text], isTargeted: $landing) { providers in
            browser.take(providers)
        }
        .background {
            ZStack {
                if browser.homeCanShow {
                    HomeBlend(mix: browser.washMix, atRest: browser.homeBehindChrome) {
                        Color.clear
                    } home: {
                        Palette.ground.opacity(HomeBackground.chromeTint)
                    }
                }
                landing ? Palette.hover : Color.clear
                // The space's colour, if it has one, over whatever ground the
                // row lies on: the window's, or the one it brings along when
                // it comes down over the page. On glass the glass wears it.
                if !browser.glassUnder {
                    SpaceWash(look: browser.chromeWash, mix: browser.washMix)
                }
                if browser.prefs.splitView {
                    SplitDropZone(browser: browser, tab: nil, kind: .strip)
                }
            }
        }
        // On a Bold space, its greys; otherwise as handed down.
        .transformEnvironment(\.greys) {
            if browser.boldGround {
                $0 = .bold
            }
        }
        // Another space's run comes in at once, not tab by tab (see SideBar).
        .transaction(value: browser.spaceID) {
            $0.animation = nil
            $0.disablesAnimations = true
        }
        .animation(Motion.quick, value: landing)
        .animation(Motion.glide, value: browser.activeID)
        // The row makes room for the field on the same spring as everything
        // else. Without this the widths changed between one frame and the next
        // and the tabs appeared to jump aside.
        .animation(Motion.glide, value: browser.editingTab)
        .animation(Motion.settle, value: browser.tabs.map(\.id))
    }

    // MARK: - the spaces, one above the other

    private var making: Bool {
        browser.prefs.usesSpaces && browser.makingSpace
    }

    /// The space drawn beside this one while it moves: the one lying
    /// there, or while one slides in from further along, that one
    /// (SideBar.beside).
    private func beside(_ index: Int, _ side: Int) -> Int {
        guard side == browser.spaceStep,
              let other = browser.spaceComing,
              let at = browser.spaces.firstIndex(where: { $0.id == other }) else {
            return index
        }
        return at
    }

    /// Where the space on screen sits among them: one past the last while
    /// the row for a new one is up.
    private var spaceAt: Int {
        browser.makingSpace ? browser.spaces.count : (browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0)
    }

    /// Another space's row, drawn with the same pills as this one's so the
    /// two read as one bar while they pass — nothing to press until it is
    /// the one on screen. Past the last, the row for a new space.
    @ViewBuilder
    private func page(_ index: Int, in strip: CGFloat, pill: Namespace.ID) -> some View {
        if index == browser.spaces.count {
            NewSpaceCard(browser: browser, inline: true)
                .fixedSize()
                .allowsHitTesting(false)
        } else {
            let space = browser.spaces[index]
            let row = space.id == browser.spaceID
                ? Parked(tabs: browser.tabs, active: browser.activeID, splits: browser.splits)
                : browser.arrivingRow(space.id)
            let groupsOn = browser.prefs.usesTabGroups
            // Its groups as they were left, folded or not (see Parked.drawn):
            // drawn flat, a folded group's tabs came out for the swipe.
            let (groups, loose) = row.drawn(groupsOn: groupsOn, splitView: browser.prefs.splitView)
            // None in a window that leaves them out, as its own run (Pinless.swift).
            let drawn = rowTabs(row.tabs, splits: row.splits).filter { !browser.hides($0) }
            let pins = drawn.filter { $0.pin != nil }
            let shown = pins + groups.flatMap(\.tabs) + loose
            let each = width(in: strip, tabs: shown, splits: row.splits)
            let line = TabBar.showsPinLine(shown, groups: groups.count)
            let firstLoose = shown.firstIndex { $0.pin == nil }
            // Only the tabs there is room for, and a couple more: the rest
            // run on past the window's edge. All of a long space's made,
            // each swipe's start held the row still for up to a fifth of a
            // second.
            let fit = Set(shown.prefix(Int((strip / max(each + Metrics.tabGap, 1)).rounded(.up)) + 2).map(\.id))
            let pinsShown = pins.filter { fit.contains($0.id) }
            let groupsShown = groups.filter { $0.tabs.contains { fit.contains($0.id) } }
            let looseShown = loose.filter { fit.contains($0.id) }
            HStack(spacing: Metrics.tabGap) {
                if groupsOn {
                    ForEach(pinsShown) { tab in
                        rowItem(
                            tab,
                            in: row.tabs,
                            splits: row.splits,
                            activeID: row.active,
                            width: each,
                            room: strip - lights - 12,
                            height: Metrics.strip,
                            interactive: false,
                            pill: pill
                        )
                    }
                    if line {
                        PinLine()
                    }
                    let spaced = GroupBand.spaced(groupsShown.map(\.group), looseAfter: !looseShown.isEmpty)
                    ForEach(groupsShown) { drawn in
                        // The same band as the row on screen (GroupBand).
                        let members = drawn.tabs.filter { fit.contains($0.id) }
                        let banded = !drawn.group.collapsed
                        GroupHeading(browser: browser, group: drawn.group, horizontal: true)
                            .background {
                                if banded {
                                    GroupBand(
                                        group: drawn.group,
                                        piece: drawn.group.id,
                                        first: true,
                                        last: members.isEmpty
                                    )
                                }
                            }
                        ForEach(members) { tab in
                            rowItem(
                                tab,
                                in: row.tabs,
                                splits: row.splits,
                                activeID: row.active,
                                width: each,
                                room: strip - lights - 12,
                                height: Metrics.strip,
                                interactive: false,
                                pill: pill
                            )
                            .background {
                                if banded {
                                    GroupBand(
                                        group: drawn.group,
                                        piece: tab.id,
                                        last: tab.id == members.last?.id
                                    )
                                }
                            }
                        }
                        if spaced.contains(drawn.group.id) {
                            GroupBand.Air()
                        }
                    }
                    ForEach(looseShown) { tab in
                        rowItem(
                            tab,
                            in: row.tabs,
                            splits: row.splits,
                            activeID: row.active,
                            width: each,
                            room: strip - lights - 12,
                            height: Metrics.strip,
                            interactive: false,
                            pill: pill
                        )
                    }
                } else {
                    ForEach(
                        Array(shown.enumerated()).filter { fit.contains($0.element.id) },
                        id: \.element.id
                    ) { index, tab in
                        if line, index == firstLoose {
                            PinLine()
                        }
                        rowItem(
                            tab,
                            in: row.tabs,
                            splits: row.splits,
                            activeID: row.active,
                            width: each,
                            room: strip - lights - 12,
                            height: Metrics.strip,
                            interactive: false,
                            pill: pill
                        )
                    }
                }
            }
            .frame(height: Metrics.strip)
            .allowsHitTesting(false)
        }
    }

    /// Brings the tab you are on into view once the run scrolls: at once
    /// when the window first shows it, on the strip's spring when you pick
    /// another. A turn of the run loop later, so the run has been laid out.
    private func reveal(_ reader: ScrollViewProxy, in strip: CGFloat, gliding: Bool = false) {
        guard overflowing(in: strip), let activeID = browser.activeID else {
            return
        }
        let id: Tab.ID
        if browser.prefs.splitView, let active = browser.tabs.first(where: { $0.id == activeID }) {
            id = browser.split(for: active)?.left ?? activeID
        } else {
            id = activeID
        }
        DispatchQueue.main.async {
            if gliding {
                withAnimation(Motion.glide) { reader.scrollTo(id) }
            } else {
                reader.scrollTo(id)
            }
        }
    }

    /// `each`: every loose tab's width (see `width(in:)`), worked out once
    /// for the run.
    /// `steps`: every place in the run the tab is carried along (see
    /// `steps(_:each:)`), worked out once for the run as `each` is.
    /// `band`: the open group it is drawn in, whose band it carries a piece
    /// of (GroupBand); `last`, the piece that ends it.
    private func topTab(
        _ tab: Tab,
        index: Int,
        steps: [CGFloat],
        group: UUID?,
        strip: CGFloat,
        each: CGFloat,
        band: TabGroup? = nil,
        last: Bool = false
    ) -> some View {
        let pair = browser.prefs.splitView ? browser.split(for: tab) : nil
        let isPairRepresentative = pair?.left == tab.id
        return rowItem(
            tab,
            in: browser.tabs,
            splits: browser.splits,
            activeID: browser.activeID,
            width: each,
            room: strip - lights - leading - 12,
            height: Metrics.strip,
            interactive: true,
            pill: pill
        )
        .background {
            if browser.prefs.splitView && !isPairRepresentative {
                SplitDropZone(browser: browser, tab: tab, kind: .strip)
            }
        }
        .modifier(
            Carried(
                index: index,
                steps: steps,
                vertical: false,
                space: "strip",
                onDropTab: { source, point in drop(source, at: point) },
                groupDestination: { source, point in destination(source, at: point) },
                loose: group == nil && tab.pin == nil ? looseFrames : nil,
                outside: { lifted in
                    browser.dragOut(
                        tab,
                        at: TabDrag.shared.pointer(in: browser),
                        tearing: lifted
                    )
                },
                browser: browser,
                tab: tab,
                holding: { carrying = $0 },
                placement: tab.pin == nil ? rowPlacement(tab: tab) : nil
            ) {
                if browser.prefs.usesTabGroups && tab.pin == nil {
                    browser.move(tab, within: group, to: $0)
                } else {
                    // Its place in the run, past any pins the run leaves
                    // out: the row still has them at its head.
                    browser.moveDisplayedTab(tab, to: $0 + browser.displayedTabs.count - browser.drawnTabs.count)
                }
            }
        )
        // After Carried: its piece stays where the tab's place is while
        // the tab itself goes with the hand.
        .background {
            if let band {
                GroupBand(group: band, piece: tab.id, last: last)
            }
        }
        .modifier(RecordsItem(id: tab.id))
        .id(tab.id)
    }

    /// Each place in a run: a pin's width, a pair's or a tab's, and the gap.
    private func steps(_ run: [Tab], each: CGFloat) -> [CGFloat] {
        let pairs = browser.prefs.splitView
            ? Dictionary(
                browser.splits.filter { $0.left != $0.right }.map { ($0.left, $0.tabs.count) },
                uniquingKeysWith: { first, _ in first }
            )
            : [:]
        return run.map { tab in
            (tab.pin != nil ? Metrics.pinWidth : pairs[tab.id].map { splitItemWidth(base: each, pages: $0) } ?? each) +
                Metrics.tabGap
        }
    }

    @ViewBuilder
    private func rowItem(
        _ tab: Tab,
        in tabs: [Tab],
        splits: [TabSplit],
        activeID: Tab.ID?,
        width: CGFloat,
        room: CGFloat,
        height: CGFloat,
        interactive: Bool,
        pill: Namespace.ID
    ) -> some View {
        let pair = browser.prefs.splitView ? splits.first(where: { $0.left == tab.id }) : nil
        let pages = pair.map { pair in pair.tabs.compactMap { id in tabs.first { $0.id == id } } } ?? []
        if let pair, pages.count >= 2 {
            let editingPair = pages.contains { browser.editingTab == $0.id }
            let pairedWidth = splitItemWidth(base: width, pages: pages.count)
            let displayedWidth = interactive && editingPair ? min(340, room) : pairedWidth
            SplitTabItem(
                browser: browser,
                prefs: browser.prefs,
                pages: pages,
                width: displayedWidth,
                height: height,
                live: activeID.map { pair.contains($0) } ?? false,
                focusedID: activeID,
                interactive: interactive,
                pill: pill
            )
        } else {
            TabPill(
                browser: browser,
                prefs: browser.prefs,
                tab: tab,
                live: tab.id == activeID,
                width: width,
                room: room,
                pill: pill,
                close: interactive ? {
                    hold(width)
                    browser.close(tab)
                } : {}
            )
        }
    }

    /// Keeps the tabs at `width` until half a second passes with nothing
    /// more closed from the row, then lets them take the room again.
    private func hold(_ width: CGFloat) {
        if held == nil {
            held = width
        }
        holding += 1
        let ticket = holding
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard ticket == holding else {
                return
            }
            withAnimation(Motion.settle) { held = nil }
        }
    }

    private func rowPlacement(tab: Tab) -> RowPlacementGesture {
        RowPlacementGesture(browser: browser, tab: tab, shown: $insertion) { point in
            let shown = Set(browser.displayedTabs.filter {
                $0.pin == nil && (!browser.prefs.usesTabGroups || browser.group(of: $0) == nil)
            }.map(\.id))
            return RowDropLayout(
                vertical: false,
                groups: browser.prefs.usesTabGroups ? browser.tabGroups : [],
                frames: groupFrames,
                loose: looseFrames.rects.filter { shown.contains($0.key) }
            ).resolve(at: point)
        }
    }

    private func destination(_ tab: Tab, at point: CGPoint) -> GroupDropTarget? {
        guard browser.prefs.usesTabGroups, tab.pin == nil else {
            return nil
        }
        return GroupDropFrames.resolve(
            point,
            frames: groupFrames,
            groups: browser.tabGroups,
            excluding: tab.id,
            vertical: false
        )
    }

    private func drop(_ tab: Tab, at point: CGPoint) {
        if let target = destination(tab, at: point) {
            browser.move(tab, toGroup: target)
        } else if let out = leaving(tab, at: point) {
            browser.move(tab, outOfGroupBefore: out.before)
        }
    }

    private func leaving(_ tab: Tab, at point: CGPoint) -> LooseDrop? {
        guard browser.prefs.usesTabGroups, tab.pin == nil else {
            return nil
        }
        let loose = Set(browser.tabs.filter { $0.pin == nil && browser.group(of: $0) == nil }.map(\.id))
        return GroupDropFrames.leaving(
            point,
            frames: groupFrames,
            loose: looseFrames.rects.filter { loose.contains($0.key) },
            groups: browser.tabGroups,
            source: tab.id,
            vertical: false
        )
    }

    private struct Measures {
        let each: CGFloat
        let room: CGFloat
        let content: CGFloat
        var run: CGFloat {
            min(content, room)
        }
        var overflowing: Bool {
            content > room + 0.5
        }
    }

    /// The run is as wide as its tabs work out to, and what they took past
    /// that once laid out. A group's heading is its name's own width, and
    /// the name measured here could come out narrower than SwiftUI draws it
    /// (another macOS, another font): the run, a few points short, cut its
    /// last tab off flat with its cross out of reach, and since the row
    /// seemed to fit it didn't scroll either (#1295). What was missed is
    /// added, so the run either holds them all or scrolls.
    private func measures(in strip: CGFloat) -> Measures {
        // Never wider than they were held at, nor than the room allows now.
        let each = min(width(in: strip), held ?? .infinity)
        return Measures(each: each, room: room(in: strip), content: content(in: strip, each: each) + unaccounted)
    }

    /// The run's tabs as last laid out, and the run they are shown in, for
    /// the bench.
    static var laidOut: CGFloat = 0
    /// Each group band piece of a row drawn for the bench (GroupBand).
    static var drawnBands: [UUID: GroupBand.Drawn] = [:]
    /// Where each tab of a row drawn for the bench was laid out (RecordsItem).
    static var drawnItems: [UUID: CGRect] = [:]
    /// Each title of a row drawn for the bench (RecordsTitle), by its tab's
    /// id and which line: "title" or "rest", the address said at rest.
    static var drawnTitles: [String: DrawnTitle] = [:]
    struct DrawnTitle {
        var text: String
        var size: CGFloat
        var medium = false
        /// Cut in the middle, as a site's name is, rather than at the end.
        var middle = false
        /// Not faded out under the other line.
        var shown = true
        var width: CGFloat = 0
    }
    static var runShown: CGFloat = 0
    static var scrolls = false

    /// The line stands between the pins and the tabs that come and go, and
    /// only with something on both sides of it: at either end of the run it
    /// would be a line around nothing. A group heading counts as something,
    /// since it shows even when its group holds no visible tab.
    static func showsPinLine(_ tabs: [Tab], groups: Int = 0) -> Bool {
        tabs.contains { $0.pin != nil } && (groups > 0 || tabs.contains { $0.pin == nil })
    }

    /// The air after the open groups' bands something follows in this
    /// window's run (GroupBand.Air), for the widths.
    private var bandAir: CGFloat {
        guard browser.prefs.usesTabGroups else {
            return 0
        }
        let loose = browser.drawnTabs.contains { $0.pin == nil && browser.group(of: $0) == nil }
        return CGFloat(GroupBand.spaced(browser.tabGroups, looseAfter: loose).count) *
            (GroupBand.Air.space + runGap - Metrics.tabGap)
    }

    /// Whether this window's own run carries the line.
    private var pinLine: Bool {
        TabBar.showsPinLine(
            browser.drawnTabs,
            groups: browser.prefs.usesTabGroups ? browser.tabGroups.count : 0
        )
    }

    private func overflowing(in strip: CGFloat) -> Bool {
        measures(in: strip).overflowing
    }

    /// Everything in the run at the width the tabs get — and the address
    /// field's width for a tab being edited, which grows to take it.
    private func content(in strip: CGFloat, each: CGFloat) -> CGFloat {
        let displayed = browser.drawnTabs
        let pinned = CGFloat(displayed.filter { $0.pin != nil }.count)
        let ungrouped = displayed.filter { $0.pin == nil && browser.group(of: $0) == nil }
        let grouped = browser.tabGroups.flatMap { browser.visibleTabs(in: $0) }
        let looseTabs = browser.prefs.usesTabGroups ? ungrouped + grouped : displayed.filter { $0.pin == nil }
        let loose = CGFloat(looseTabs.count)
        let extra = pairWidthExtra(in: looseTabs, base: each, splits: browser.splits)
        let headers = browser.prefs.usesTabGroups ? CGFloat(browser.tabGroups.count) : 0
        let headingWidth = browser.prefs.usesTabGroups
            ? browser.tabGroups.reduce(CGFloat.zero) {
                $0 + GroupHeading.width(
                    for: $1.name,
                    numbered: browser.prefs.showsTabShortcuts && $1.collapsed
                )
            } : 0
        let shown = Int(pinned + loose + headers)
        var total = pinned * Metrics.pinWidth + loose * each + extra
            + headingWidth + CGFloat(max(0, shown - 1)) * runGap
            + (pinLine ? PinLine.width + runGap : 0) + bandAir
        if let id = browser.editingTab, let tab = browser.tabs.first(where: { $0.id == id }) {
            let splitWidth = browser.prefs.splitView ? browser.split(for: tab).map {
                splitItemWidth(
                    base: each,
                    pages: $0.tabs.count
                )
            } : nil
            let oldWidth = splitWidth ?? (tab.pin != nil ? Metrics.pinWidth : each)
            total += min(340, strip - lights - leading - 12) - oldWidth
        }
        return total
    }

    /// The strip, less the lights, the helm when it leads, the plus, the
    /// stretch past it that moves the window (Metrics.tabRowHold), the doors
    /// at the far end and the air around them. The doors are measured;
    /// until they have been, the helm and the bookmarks stand in for them —
    /// unless the helm leads, when nothing at the far end may be a real zero.
    private func room(in strip: CGFloat) -> CGFloat {
        let far = doors > 0 || browser.prefs.navigationLeft ? doors : Metrics.helm(browser.prefs) + 26
        return max(
            0,
            strip - lights - dot - leading - 12 - Metrics.plusWidth - Metrics.tabRowHold - far - 3 * Metrics.tabGap
        )
    }

    /// What the space's dot takes before the tabs, when there are spaces.
    /// With a button per space, nothing: they are among the doors at the
    /// far end (SpaceButtons), measured with them.
    private var dot: CGFloat {
        browser.showsSpaces && !browser.prefs.showsSpaceButtons ? SpaceDot.width + Metrics.tabGap : 0
    }

    /// Every loose tab is the same width, so the cross is always in the same
    /// place. Past a dozen or so they start giving ground; too narrow for a
    /// title they show their mark alone (Metrics.tabTitled), down to the
    /// mark and its air. Past that, the run scrolls. The pinned squares take
    /// their room off the top.
    private func width(in strip: CGFloat) -> CGFloat {
        let displayed = browser.drawnTabs
        let ungrouped = displayed.filter { $0.pin == nil && browser.group(of: $0) == nil }
        let grouped = browser.prefs.usesTabGroups ? browser.tabGroups.flatMap { browser.visibleTabs(in: $0) } : []
        let items = browser.prefs.usesTabGroups ? ungrouped + grouped : displayed
        let pins = displayed.filter { $0.pin != nil }.count
        if browser.prefs.usesTabGroups {
            let count = items.count
            guard count > 0 else {
                return Metrics.tabWidth
            }
            let extra = pairWidthExtra(in: items, base: Metrics.tabMinWidth, splits: browser.splits)
            let spent = CGFloat(pins) * Metrics.pinWidth + extra
                + browser.tabGroups.reduce(CGFloat.zero) {
                    $0 + GroupHeading.width(
                        for: $1.name,
                        numbered: browser.prefs.showsTabShortcuts && $1.collapsed
                    )
                }
                + CGFloat(max(0, pins + count + browser.tabGroups.count - 1)) * runGap
                + (pinLine ? PinLine.width + runGap : 0) + bandAir
            return max(Metrics.tabMinWidth, min(Metrics.tabWidth, (room(in: strip) - spent) / CGFloat(count)))
        }
        return width(in: strip, tabs: displayed, splits: browser.splits, gap: runGap)
    }

    private func width(in strip: CGFloat, tabs: [Tab], splits: [TabSplit], gap: CGFloat = Metrics.tabGap) -> CGFloat {
        let pinned = CGFloat(tabs.filter { $0.pin != nil }.count)
        let looseTabs = tabs.filter { $0.pin == nil }
        let loose = CGFloat(looseTabs.count)
        guard loose > 0 else {
            return Metrics.tabWidth
        }
        let extra = pairWidthExtra(in: looseTabs, base: Metrics.tabMinWidth, splits: splits)
        let spent = pinned * Metrics.pinWidth
            + extra + CGFloat(max(0, tabs.count - 1)) * gap
            + (TabBar.showsPinLine(tabs) ? PinLine.width + gap : 0)
        return max(Metrics.tabMinWidth, min(Metrics.tabWidth, (room(in: strip) - spent) / loose))
    }

    private func rowTabs(_ tabs: [Tab], splits: [TabSplit]) -> [Tab] {
        guard browser.prefs.splitView else {
            return tabs
        }
        // A split's later pages share its first one's place.
        let later = Set(splits.flatMap { $0.tabs.dropFirst() })
        return tabs.filter { !later.contains($0.id) }
    }

    /// A split's item across the top: of two, half again as wide as a tab
    /// and a little more; each page past two adds about two thirds of one.
    private func splitItemWidth(base: CGFloat, pages: Int = 2) -> CGFloat {
        let more = CGFloat(max(0, pages - 2))
        return min(210 + 90 * more, max(136 + 60 * more, base * (1.55 + 0.65 * more)))
    }

    private func pairWidthExtra(in tabs: [Tab], base: CGFloat, splits: [TabSplit]) -> CGFloat {
        guard browser.prefs.splitView else {
            return 0
        }
        let ids = Set(tabs.map(\.id))
        return splits.reduce(CGFloat.zero) { total, pair in
            guard pair.left != pair.right, ids.contains(pair.left) else {
                return total
            }
            return total + splitItemWidth(base: base, pages: pair.tabs.count) - base
        }
    }
}

/// On a row drawn off screen for the bench, where a tab of the run was laid
/// out (TabBar.drawnItems); nothing on the window's own row.
private struct RecordsItem: ViewModifier {
    @Environment(\.recordsBands) private var records
    let id: UUID

    func body(content: Content) -> some View {
        if records {
            content.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("strip")) }) { rect in
                TabBar.drawnItems[id] = rect
            }
        } else {
            content
        }
    }
}

/// The line between what is kept and what comes and goes, standing up in the
/// strip as the column's own lies across it (see KeepLine in Side.swift). The
/// same hairline grey, as tall as a tab's mark, with the run's gap on either
/// side of it.
struct PinLine: View {
    static let width: CGFloat = 1
    /// What it takes out of the run: itself, and the gap the stack puts
    /// before it. The widths have to count it, or every tab is laid out as
    /// though the line weren't there and the run runs a line's width over.
    static let space: CGFloat = PinLine.width + Metrics.tabGap

    var body: some View {
        Rectangle()
            .fill(Palette.hairline)
            .frame(width: PinLine.width, height: 20)
    }
}

/// Back, forward, reload. They watch the live tab, not the window: whether
/// there is anywhere to go back to is the tab's to say, and it changes with
/// every page. Used here and, beside the traffic lights instead of at the
/// far end of the row, in the sidebar.
struct Helm: View {
    /// A door with nowhere to go: clearly dimmed, and still there to see.
    /// At 0.3 of the ground's own grey it all but vanished, and the row
    /// looked as if it had lost a button (#1633).
    static let dimmed: Double = 0.5

    @ObservedObject var browser: Browser
    /// One above the other, for the column of icons.
    var vertical = false
    /// One page of a split's own doors (PaneToolbar); nil, the page in front.
    var tab: Tab? = nil
    /// Each door in the middle of an equal share of the row, when Settings
    /// asks (#2335), for the column's row of their own under the lights, or
    /// the lights' row in full screen with the lights gone (SideBar.spreadsUp):
    /// together at its start, they left the rest of it empty. A row's only:
    /// one above the other, it only widens each door.
    var spread = false

    var body: some View {
        if let tab = tab ?? browser.active {
            Wheel(browser: browser, tab: tab, nav: tab.nav, vertical: vertical, spread: spread)
        } else {
            // Nowhere to go and nothing to reload: the doors stay in place,
            // greyed, so the row doesn't shift when a tab arrives.
            Helm.stack(vertical, spread: spread) {
                if !browser.prefs.hidesBack {
                    Door(icon: "chevron.left") {}
                }
                if !browser.prefs.hidesForward {
                    Door(icon: "chevron.right") {}
                }
                if !browser.prefs.hidesReload {
                    Door(icon: "arrow.clockwise") {}
                }
            }
            .opacity(Helm.dimmed)
            .allowsHitTesting(false)
        }
    }

    static func stack<Content: View>(
        _ vertical: Bool,
        spread: Bool = false,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            // The group's frame goes to each door in it, after its overlay,
            // menu and dimming: the stack shares the row out between them,
            // and each door's box, hover and click stay its own 26 points.
            // Not spread, the frame asks nothing and each door is as wide
            // as itself. One frame either way, so a door spreading out is
            // the same door, its hover and open menu kept, and it can glide.
            Group { content() }.frame(maxWidth: spread ? .infinity : nil)
        }
    }

    private struct Wheel: View {
        @ObservedObject var browser: Browser
        @ObservedObject var tab: Tab
        @ObservedObject var nav: Navigation
        var vertical = false
        var spread = false

        var body: some View {
            let back = !tab.isBlank && nav.canGoBack
            let forward = !tab.isBlank && nav.canGoForward
            Helm.stack(vertical, spread: spread) {
                // Each can be hidden in Settings › Appearance (idea 815).
                if !browser.prefs.hidesBack {
                    Door(
                        icon: "chevron.left",
                        help: "Back",
                        shortcut: "tabs.back",
                        held: { Rewind.menu(tab, back: true, in: browser) }
                    ) {
                        front()
                        browser.backClick(from: tab)
                    }
                    .background(Rewind.Spot(tab: tab, back: true))
                    .overlay {
                        if back {
                            MiddleClick {
                                _ = browser.openHistoryStep(
                                    back: true,
                                    from: tab,
                                    foreground: NSEvent.modifierFlags.contains(.shift)
                                )
                            }
                        }
                    }
                    .disabled(!back)
                    .opacity(back ? 1 : Helm.dimmed)
                }
                if !browser.prefs.hidesForward {
                    Door(
                        icon: "chevron.right",
                        help: "Forward",
                        shortcut: "tabs.forward",
                        held: { Rewind.menu(tab, back: false, in: browser) }
                    ) {
                        front()
                        browser.forwardClick(from: tab)
                    }
                    .background(Rewind.Spot(tab: tab, back: false))
                    .overlay {
                        if forward {
                            MiddleClick {
                                _ = browser.openHistoryStep(
                                    back: false,
                                    from: tab,
                                    foreground: NSEvent.modifierFlags.contains(.shift)
                                )
                            }
                        }
                    }
                    .disabled(!forward)
                    .opacity(forward ? 1 : Helm.dimmed)
                }
                // Reload, or stop while it is still coming.
                if !browser.prefs.hidesReload {
                    let enabled = nav.loading ? tab.isWeb : browser.reloadTargets().contains(where: \.isWeb)
                    Door(
                        icon: nav.loading ? "xmark" : "arrow.clockwise",
                        // Stop's ⌘. is the Mac's own, not one of Settings › Shortcuts.
                        help: nav.loading ? "Stop   ⌘." : "Reload",
                        shortcut: nav.loading ? nil : "view.reload"
                    ) {
                        front()
                        if nav.loading {
                            tab.stop()
                        } else {
                            browser.reload()
                        }
                    }
                    .disabled(!enabled)
                    .opacity(enabled ? 1 : Helm.dimmed)
                    // ⌥⌘R has no button. Nothing to offer while the door is Stop.
                    .contextMenu {
                        if !nav.loading && enabled {
                            Button("Reload Page") {
                                front()
                                browser.reload()
                            }
                            .shortcut("view.reload")
                        }
                        if !nav.loading && tab.isWeb {
                            Button("Reload Page From Origin") {
                                front()
                                browser.reload(fromOrigin: true)
                            }
                            .shortcut("view.reloadOrigin")
                            Button(SiteDataReload.title) { browser.clearSiteAndReload() }
                                .shortcut(SiteDataReload.command)
                                .disabled(!browser.canClearSiteAndReload)
                        }
                    }
                }
            }
            .animation(Motion.quick, value: back)
            .animation(Motion.quick, value: forward)
            .animation(Motion.quick, value: nav.loading)
        }

        /// A split page's door, pressed: that page to the front first, as a
        /// click on it would, so the browser's back, forward and reload,
        /// which act on the page in front, act on this one.
        private func front() {
            if browser.activeID != tab.id {
                browser.focusPane(tab)
            }
        }
    }
}

/// Back or Forward held: every page that way, nearest at the top, each with
/// its site's mark, as Safari and Chrome list them. Picking one goes straight
/// there, however many steps away. Read when the menu opens, so it is never
/// a page behind.
@MainActor
enum Rewind {
    static func menu(_ tab: Tab, back: Bool, in browser: Browser? = nil) -> NSMenu? {
        let pages = tab.pages(back: back)
        guard !pages.isEmpty else {
            return nil
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for page in pages {
            let title = page.title.flatMap { $0.isEmpty ? nil : $0 } ?? page.url.host() ?? page.url.absoluteString
            let item = Pick(title: title) { [weak tab, weak browser] in
                guard let tab else {
                    return
                }
                let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
                if flags.contains(.command), let browser {
                    _ = browser.openHistoryURL(page.url, from: tab, foreground: flags.contains(.shift))
                } else {
                    tab.go(to: page)
                }
            }
            item.toolTip = page.url.absoluteString
            if let image = Favicons.shared.cached(for: page.url, shy: tab.shy)?.copy() as? NSImage {
                image.size = NSSize(width: 16, height: 16)
                item.image = image
            } else {
                item.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
            }
            // Each page's site, as the tabs show it.
            item.showImageAlways()
            menu.addItem(item)
        }
        return menu
    }

    /// The same list from a key or the address field, for the tab in front.
    static func show(_ browser: Browser, back: Bool) {
        guard let tab = browser.active else {
            return
        }
        show(tab, back: back, in: browser.window, browser: browser)
    }

    /// Under the tab's own Back or Forward button when it is on screen, as a
    /// hold opens it; otherwise from the page's top corner, since the button
    /// can be hidden (Settings › Appearance › Advanced › Buttons) or folded
    /// away with the column. Opened once the key or the field's Return is
    /// done with: popUp holds on until the menu closes.
    static func show(
        _ tab: Tab,
        back: Bool,
        in window: NSWindow?,
        browser: Browser? = nil,
        present: @escaping (NSMenu, NSView, NSPoint)
            -> Void = { $0.popUp(positioning: nil, at: $2, in: $1) }
    ) {
        DispatchQueue.main.async {
            guard let menu = menu(tab, back: back, in: browser),
                  let (view, point) = anchor(tab, back: back, in: window) else {
                return
            }
            present(menu, view, point)
        }
    }

    static func anchor(_ tab: Tab, back: Bool, in window: NSWindow?) -> (NSView, NSPoint)? {
        let button = spots.allObjects.first { spot in
            guard spot.tab === tab,
                  spot.back == back,
                  spot.window === window,
                  let content = window?.contentView,
                  !spot.isHiddenOrHasHiddenAncestor else {
                return false
            }
            return content.bounds.contains(spot.convert(spot.bounds, to: content))
        }
        if let button {
            return (button, NSPoint(x: 0, y: button.isFlipped ? button.bounds.maxY + 4 : -4))
        }
        // In the window, not the page: a menu opened in the page is taken
        // for its right-click menu and gets Translate Page added.
        guard let page = tab.built, page.window === window, let content = window?.contentView else {
            return nil
        }
        return (content, page.convert(NSPoint(x: 8, y: page.isFlipped ? 8 : page.bounds.maxY - 8), to: content))
    }

    private static let spots = NSHashTable<SpotView>.weakObjects()

    /// Behind a Back or Forward button: where it is, for `anchor`.
    struct Spot: NSViewRepresentable {
        let tab: Tab
        let back: Bool

        func makeNSView(context: Context) -> SpotView {
            let view = SpotView()
            Rewind.spots.add(view)
            return view
        }

        func updateNSView(_ view: SpotView, context: Context) {
            view.tab = tab
            view.back = back
        }
    }

    final class SpotView: NSView {
        weak var tab: Tab?
        var back = true
        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }

    /// A menu row that runs its own closure, its own target.
    private final class Pick: NSMenuItem {
        private let run: () -> Void

        init(title: String, run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(fire), keyEquivalent: "")
            target = self
        }

        required init(coder: NSCoder) {
            fatalError()
        }

        @objc private func fire() {
            run()
        }
    }
}

/// It doesn't watch the Browser, as a row in the column doesn't (SideRow).
private struct TabPill: View, Equatable {
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    /// Black or white with alpha, so on a space's colour the pills take its
    /// tint rather than sit on it as grey patches (see Greys).
    @Environment(\.liquidTabs) private var liquid
    @Environment(\.greys) private var greys
    @Environment(\.rowCarrying) private var rowCarrying
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    @ObservedObject var nav: Navigation
    let live: Bool
    let width: CGFloat
    /// How much of the strip there is, for the field that grows over it.
    let room: CGFloat
    let pill: Namespace.ID
    let close: () -> Void
    /// Its address being typed in the pill.
    private let editing: Bool
    /// Its letter being changed, pinned.
    private let lettering: Bool
    private let selected: Bool
    /// Bumped when what was typed in a tab can't be gone to (see Shake).
    private let refusals: Int

    init(
        browser: Browser,
        prefs: Preferences,
        tab: Tab,
        live: Bool,
        width: CGFloat,
        room: CGFloat,
        pill: Namespace.ID,
        close: @escaping () -> Void
    ) {
        self.browser = browser
        self.prefs = prefs
        self.tab = tab
        nav = tab.nav
        self.live = live
        self.width = width
        self.room = room
        self.pill = pill
        self.close = close
        editing = browser.editingTab == tab.id
        lettering = browser.editingPin == tab.id
        selected = browser.selectedTabIDs.contains(tab.id)
        refusals = browser.refusals
    }

    /// The close action is left out: it closes the same tab every time.
    static func == (a: TabPill, b: TabPill) -> Bool {
        a.browser === b.browser && a.prefs === b.prefs && a.tab === b.tab && a.live == b.live
            && a.width == b.width && a.room == b.room && a.pill == b.pill && a.editing == b.editing
            && a.lettering == b.lettering && a.selected == b.selected && a.refusals == b.refusals
    }

    @State private var hovering = false
    /// The pointer has stayed on the tab you're on long enough for a
    /// narrow one's cross (IconTile.crossDwell).
    @State private var dwelled = false
    @State private var shake: CGFloat = 0
    @State private var pressed = false
    /// The press just made picked this tab (TabPress): the release has then
    /// nothing left to do but let the press go.
    @State private var selectedOnPress = false
    /// The page process's memory, in the title's place once the pointer has
    /// rested here (Settings › Tabs › Memory).
    @State private var memory: String?
    private var pinned: Bool {
        tab.pin != nil && !editing
    }
    /// Too narrow for a title: the site's mark alone, the title in the
    /// tooltip. A cross on something this small would be what a click to
    /// pick the tab lands on, so only the tab you're on, already picked,
    /// wears one, in place of its mark while the pointer is on it, as in
    /// Chrome.
    ///
    /// Too narrow is less room for the title than Metrics.tabTitleRoom,
    /// three letters or so: past that the title was a lone "…" beside the
    /// mark, which said nothing the mark alone doesn't.
    private var compact: Bool {
        !editing && !pinned && titleRoom < Metrics.tabTitleRoom
    }
    /// A narrow tab's cross, in its mark's place: only on the tab you're
    /// on, and only once the pointer has stayed there a moment, as the
    /// icons-only column's (idea 1312). A tab picked by a click was under
    /// the pointer already, and its cross came at once where the click had
    /// been: the second click of a double-click closed the tab just picked
    /// (idea 1584).
    private var compactCross: Bool {
        live && hovering && dwelled
    }
    /// A narrow tab wide enough for its mark in the middle and the cross at
    /// its right, apart: the cross goes there, as on a titled tab, rather
    /// than over the mark (#2493). Narrower, it takes the mark's place.
    private var crossBeside: Bool {
        Metrics.tabCrossBeside(span: span)
    }
    /// What the title gets: the tab, less its own parts (Metrics.tabFixed),
    /// less the signs before the title that stay while the page does. The
    /// shortcut numbers and the cross under the pointer come and go, and
    /// the tab doesn't change shape for them.
    private var titleRoom: CGFloat {
        var room = width - Metrics.tabFixed
        if tab.isBlank {
            room += Metrics.tabMark + Metrics.tabSpacing
        }
        if tab.bench && !tab.agent {
            room -= Metrics.tabGlyph + Metrics.tabSpacing
        }
        if tab.shy {
            room -= Metrics.tabGlyph + Metrics.tabSpacing
        }
        if tab.recording {
            room -= Metrics.tabGlyph + Metrics.tabSpacing
        }
        room -= CGFloat(CaptureSign.count(tab)) * (Metrics.tabGlyph + Metrics.tabSpacing)
        if !tab.blockedPopups.isEmpty {
            room -= Metrics.tabSign + Metrics.tabSpacing
        }
        if tab.translation != nil {
            room -= Metrics.tabSign + Metrics.tabSpacing
        }
        return room
    }
    /// Where the page is, said on the tab you're on (Settings › Tabs › Show
    /// the address on the tab you're on).
    /// Where there is room for the site's name beside its lock and port:
    /// a name cut down to "…" says nothing, so the title stands in for it.
    /// A warning is said however little room there is, the lock first.
    private var rest: AtRest? {
        guard live && !editing, let said = AtRest.said(tab.restAddress, always: prefs.showsAddress) else {
            return nil
        }
        return said.warns || titleRoom - AtRestLine.besideName(said, size: 12.5) >= Metrics.tabTitleRoom ? said : nil
    }
    private var atRest: Bool {
        rest != nil
    }
    /// A grouped tab's page let go (Browser.putAway), or asleep: dimmed
    /// whatever Dim sleeping tabs says, as its row in the column is, so a
    /// press on its minus is seen to have done something (idea 950).
    private var dim: Bool {
        (prefs.dimsSleepingTabs || browser.group(of: tab) != nil) && tab.looksAsleep && !live && !hovering
    }
    /// Its cross closes it, in a group as anywhere (idea 1412); putting a
    /// grouped tab's page away is ⌘W and the tab's menu.
    private var crossSymbol: String {
        "xmark"
    }
    private var crossHelp: String {
        "Close Tab"
    }

    /// A pinned tab is a square, an edited one is a field, everything else is
    /// its share of what is left.
    private var span: CGFloat {
        if editing {
            return min(340, room)
        }
        return pinned ? Metrics.pinWidth : width
    }

    var body: some View {
        Group {
            if pinned {
                Group {
                    if lettering {
                        PinField(browser: browser, tab: tab)
                    } else if let number = shortcutNumbers[tab.id] {
                        TabShortcutNumber(number: number)
                    } else if nav.loading {
                        // Its page on the way, as a tab's ring says; the
                        // letter or icon comes back once it is there.
                        Ring(size: 11)
                    } else if prefs.glyph == .icons, let icon = tab.icon {
                        Mark(
                            icon: icon,
                            letter: tab.pin ?? "",
                            size: 16,
                            dim: tab.looksAsleep,
                            contrast: prefs.highContrastText,
                            backdrop: true
                        )
                    } else {
                        Text(tab.pin ?? "")
                            .font(.system(size: 12, weight: .medium))
                            // A pin holding no page is still there and still
                            // yours; it just isn't costing anything.
                            .foregroundStyle(colour.opacity(tab.looksAsleep ? 0.45 : 1))
                    }
                }
                .frame(width: 16, height: 16)
                .modifier(SleepMoon(visible: tab.showsSleepMoon && !lettering && shortcutNumbers[tab.id] == nil))
                // What its page counts as waiting (UnreadBadge): a pin shows
                // no title to say it in.
                .unreadBadge(
                    prefs.showsPinCounts && !lettering && shortcutNumbers[tab.id] == nil ? tab.unread : nil,
                    icon: 16,
                    ring: live ? greys.pinLive : selected ? greys.wash : hovering ? greys.tileHover : greys.tile
                )
                .padding(.horizontal, 7)
                .padding(.vertical, 6)
                .frame(width: span)
            } else {
                loose
            }
        }
        .background { ground.animation(Motion.quick, value: rowCarrying) }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .modifier(Shake(travel: shake))
        .modifier(Give(pressed: pressed && prefs.tabsGive))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        // The press brings the tab forward, as a row down the column's does:
        // on the release it was half a click late, which read as a pause on
        // every click, and the give under the hand came before the tab did.
        // A tab picked with ⌘ is the hand's for a drag, not a tab to choose.
        //
        // What is left to the release is the tab already on screen: its
        // address, and nothing at all on a pinned square.
        //
        // The second press of a double-click is the press's own to hear, not
        // a tap counting to two: a view carrying a single tap *and* a double
        // tap has to wait out the system's double-click delay before it can
        // conclude that a click was single — a preference, adjustable up to a
        // second. So each tab carries one click (see PinDouble).
        .modifier(
            TabPress(
                enabled: !editing && !lettering && !browser.isPickedAmongOthers(tab),
                active: live,
                selected: $selectedOnPress,
                pressing: $pressed,
                again: { opened in
                    // A pin's square only: another tab has no page to go home to.
                    guard pinned,
                          PinDouble.goesHome(
                              clicks: 2,
                              live: live,
                              opened: opened,
                              wandered: PinDouble.wandered(tab)
                          ) else {
                        return
                    }
                    browser.clearTabSelection()
                    browser.goHome(tab)
                },
                standsAside: { CornerSpeaker.hovered.contains(tab.id) }
            ) {
                browser.clearTabSelection()
                browser.select(tab, taking: true)
            }
        )
        .modifier(OneClick(double: false, standsAside: { CornerSpeaker.hovered.contains(tab.id) }) {
            guard !selectedOnPress, TabClick.flags.intersection([.command, .shift, .option]).isEmpty else {
                return
            }
            // A pinned square is already its page: a click on it does no more.
            guard !(live && pinned) else {
                return
            }
            browser.clearTabSelection()
            if live {
                browser.clickedTabOnScreen(tab, clicks: TabClick.clicks)
            } else {
                browser.select(tab, taking: true)
            }
        })
        .modifier(ModifiedTabClick(browser: browser, tab: tab, enabled: !editing))
        // Its page plays sound, or was muted: the icons-only tile's speaker,
        // in the square's bottom corner (idea 1328). Above the tab's own
        // gestures, which were given the square before it was: a press on
        // the speaker mutes and does nothing else — it used to take the page
        // from the tab you were on as well, as the press heard the square.
        .overlay(alignment: .bottomTrailing) {
            if pinned, CornerSpeaker.shows(for: tab), !lettering {
                CornerSpeaker(tab: tab)
            }
        }
        .animation(Motion.quick, value: pinned && CornerSpeaker.shows(for: tab))
        .overlay { MiddleClick(act: close) }
        .onHover { hovering = $0 }
        // The dwell starts again each time the tab becomes the one you're
        // on: picked by a click, the pointer is on it already.
        .task(id: compact && live && hovering) {
            guard compact && live && hovering else {
                dwelled = false
                return
            }
            try? await Task.sleep(for: IconTile.crossDwell)
            if !Task.isCancelled {
                dwelled = true
            }
        }
        .onAppear { Bench.pillAppeared(tab.id) { hovering = $0 } }
        .onDisappear { Bench.pillDisappeared(tab.id) }
        .contextMenu { TabMenu(browser: browser, tab: tab, close: close) }
        .help(pinned || compact ? tab.label : "")
        // A pinned or compact pill has no title to give the line to, so
        // there is nothing here to measure.
        .tabMemoryTitle(
            tab,
            enabled: prefs.showsTabMemory && !pinned && !compact && !editing && !lettering,
            hovering: hovering,
            memory: $memory
        )
        .animation(nil, value: hovering)
        .animation(Motion.glide, value: editing)
        .animation(Motion.glide, value: tab.pin)
        .animation(Motion.quick, value: dim)
        .onChange(of: refusals) { _, _ in
            guard editing else {
                return
            }
            shake = 0
            withAnimation(.easeOut(duration: 0.5)) { shake = 1 }
        }
        // Arriving and leaving from the strip rather than from nowhere.
        .transition(.scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
    }

    @ViewBuilder
    private var loose: some View {
        if compact {
            ZStack {
                if compactCross && !crossBeside {
                    Image(systemName: crossSymbol)
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 15, height: 15)
                        .background(Palette.ink.opacity(0.07), in: Circle())
                        .help(crossHelp)
                        .transition(.opacity)
                } else if let number = shortcutNumbers[tab.id] {
                    TabShortcutNumber(number: number)
                } else if nav.loading {
                    Ring()
                } else {
                    Mark(
                        icon: prefs.glyph == .icons ? tab.icon : nil,
                        letter: tab.monogram,
                        size: 15,
                        dim: tab.looksAsleep,
                        contrast: prefs.highContrastText
                    )
                    .modifier(SleepMoon(visible: tab.showsSleepMoon))
                    .overlay(alignment: .bottomTrailing) {
                        if CornerSpeaker.shows(for: tab) {
                            CornerSpeaker(tab: tab, size: 11)
                        } else {
                            AgentMark(tab: tab)
                        }
                    }
                }
            }
            .frame(width: 16, height: 16)
            // The cross alone; the rest of the tab still edits its address.
            .overlay {
                if live && !crossBeside {
                    CloseClick(armed: compactCross, tab: tab.id, act: close)
                        .frame(width: 22, height: 22)
                }
            }
            .padding(.vertical, 6)
            .frame(width: span)
            // Room for both: the mark stays in the middle and the cross is
            // at the right, where a titled tab's is, so a click in the
            // middle of the tab you're on never closes it (#2493).
            .overlay(alignment: .trailing) {
                if live && crossBeside {
                    ZStack {
                        if compactCross {
                            Image(systemName: crossSymbol)
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(Palette.muted)
                                .frame(width: 15, height: 15)
                                .background(Palette.ink.opacity(0.07), in: Circle())
                                .help(crossHelp)
                                .transition(.opacity)
                        }
                        CloseClick(armed: compactCross, tab: tab.id, act: close)
                            .frame(width: 20, height: 22)
                    }
                    .padding(.trailing, Metrics.tabTrail - 2)
                }
            }
        } else {
            titled
        }
    }

    private var titled: some View {
        HStack(spacing: Metrics.tabSpacing) {
            if editing {
                TabAddressField(browser: browser)
                    .frame(height: 16)
            } else {
                if !tab.isBlank {
                    Mark(
                        icon: prefs.glyph == .icons ? tab.icon : nil,
                        letter: tab.monogram,
                        size: Metrics.tabMark,
                        dim: dim,
                        contrast: prefs.highContrastText
                    )
                    .modifier(SleepMoon(visible: tab.showsSleepMoon))
                    .overlay(alignment: .bottomTrailing) {
                        if CornerSpeaker.shows(for: tab) {
                            CornerSpeaker(tab: tab, size: 11)
                        } else {
                            AgentMark(tab: tab)
                        }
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
                    // Quiet, and only on the tabs that keep nothing.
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
                // The camera and the microphone the page has, each to pause
                // (CaptureSign.swift).
                CaptureSign(tab: tab, colour: colour)
                // A window the page asked for was refused (BlockedPopups).
                PopupSign(browser: browser, tab: tab, colour: colour)
                // The page is translated (Translate.swift).
                TranslateSign(tab: tab, colour: colour)
                TitleAtRest(
                    label: tab.label,
                    rest: rest,
                    shown: atRest,
                    hovering: hovering,
                    size: 12.5,
                    colour: colour,
                    roomy: false,
                    dim: dim,
                    record: tab.id,
                    memory: memory,
                    tidy: tab.glint,
                    pullRequestStatus: tab.pullRequestStatus
                )
            }

            Spacer(minLength: Metrics.tabSpring)

            if !editing, let number = shortcutNumbers[tab.id] {
                TabShortcutNumber(number: number)
            }

            // Pinned to the right-hand end of the pill, not trailing the title.
            // One slot doing two jobs: the cross when the pointer is here, the
            // ring while the page is still coming, never both. The slot stays
            // whether either shows, so the title doesn't move when one does.
            ZStack {
                if hovering {
                    Image(systemName: crossSymbol)
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 15, height: 15)
                        .background(Palette.ink.opacity(0.07), in: Circle())
                        .help(crossHelp)
                        .transition(.opacity)
                } else if nav.loading {
                    Ring().transition(.opacity)
                }
            }
            .frame(width: editing ? 0 : Metrics.tabCloseSlot, height: 15)
            .opacity(editing ? 0 : 1)
            // The cross is 15 points across because that is how big it should
            // look. What you have to hit is the whole right-hand end of the
            // tab: an overlay is not laid out, so it can reach past its own
            // frame without moving anything that is.
            //
            // A view of AppKit's own takes the click there, while the
            // cross shows (see CloseClick).
            .overlay {
                if !editing {
                    CloseClick(armed: hovering, tab: tab.id, act: close)
                        .frame(width: 30, height: 28)
                }
            }
            .animation(nil, value: hovering)
            .animation(Motion.quick, value: nav.loading)
        }
        .padding(.leading, Metrics.tabLead)
        .padding(.trailing, editing ? Metrics.tabLead : Metrics.tabTrail)
        .padding(.vertical, 6)
        .frame(width: span, alignment: .leading)
        .animation(Motion.quick, value: tab.blockedPopups.isEmpty)
        .animation(Motion.quick, value: tab.translation == nil)
    }

    @ViewBuilder
    private var ground: some View {
        if live {
            // The grey fills from the left as you read down the page. It is
            // the one thing in the window that says how far in you are, and
            // it says it without adding anything to the window.
            ZStack(alignment: .leading) {
                // A pinned square among the faint grey of the others: the
                // darker grey the column's live pin wears too. Under a pane
                // of Liquid Glass, the glass is a tab's ground.
                // A tab down to its mark is a square among squares too:
                // in a dark window it takes that darker grey (Greys.markLive).
                Rectangle()
                    .fill(pinned ? greys.pinLive : (liquid ? Color.clear : compact ? greys.markLive : greys.wash))
                // Not on a pinned square, nor a tab down to its mark. Thirty
                // points of grey filling from the left behind a single letter
                // says nothing about anything — it needs the width of a title
                // to read as progress at all.
                if !pinned && !compact && prefs.showsReading {
                    ReadingFill(meter: tab.meter, width: span)
                }
                // Increase contrast on: an edge of ink (the glass is its own).
                if pinned || !liquid {
                    LiveContrastEdge(radius: 9)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .modifier(LiveMatch(
                id: "live",
                in: pill,
                tab: pinned ? nil : tab.id,
                reading: !compact && prefs.showsReading
            ))
        } else if selected {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(greys.wash)
        } else if hovering {
            // A square rests on the tile grey, which the plain hover is no
            // darker than: it takes the step above it (Greys.tileHover).
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(pinned ? greys.tileHover : greys.hover)
        } else if pinned || compact || rowCarrying {
            // A letter with nothing behind it reads as debris. A pinned tab
            // keeps a faint ground of its own so the block of them reads as
            // one thing, and a tab down to its mark stands in the same place:
            // the title that said it was a tab is gone, and the same faint
            // grey says it for the mark. The live, selected and hovered
            // grounds above are unchanged, so a mark wears this one only
            // while it is none of those.
            //
            // So does every tab of the run while one is carried along it: a
            // tab just passed lies half under the one carried, its title at
            // its left under it too, and the half left showing was nothing,
            // so it seemed gone until the hand moved on (#898).
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(greys.tile)
        }
    }

    private var colour: Color {
        if live || prefs.highContrastText {
            return Palette.ink
        }
        return hovering ? Palette.ink.opacity(0.7) : greys.muted
    }
}

/// The address, inside its own tab.
///
/// A field of its own rather than SwiftUI's, for one reason: the system paints
/// selected text as a solid block of accent colour, which over a pale grey pill
/// this size is the loudest thing in the window. Here it is a tenth of the ink.
/// A tab picked up and carried along its row, the others making way as it
/// passes them — across the top or down the column alike.
///
/// The hand's travel is the tab's own: every move of the pointer redraws the
/// one tab being carried, not the whole column or bar around it (with the
/// neighbouring spaces drawn beside it, that was every row and every square
/// of three spaces, each frame, and the tab trailed behind the hand). The row
/// only redraws when the tab actually changes place.
struct Carried: ViewModifier {
    let index: Int
    /// Every place in the row, in its order now: each item's length and the
    /// gap after it. Not one length for all: a pair is two lines tall down
    /// the column and wider than a tab across the top, and a tab carried
    /// past one moves by the pair's length, not its own. Worked out as one
    /// step for everything, the tab jumped a line away from the hand at each
    /// pair it passed, and changed places with it before reaching it.
    let steps: [CGFloat]
    let vertical: Bool
    /// The row's coordinate space, not the tab's: a tab that has just moved
    /// keeps its bearings (see the sidebar's grid).
    let space: String
    var onDrop: ((CGPoint) -> Void)? = nil
    /// A paired item can be picked up from either half; report that source.
    var onDropTab: ((Tab, CGPoint) -> Void)? = nil
    var groupDestination: ((Tab, CGPoint) -> GroupDropTarget?)? = nil
    /// Given to a tab in no group: where it is drawn is kept there, for a
    /// tab carried out of a group to land beside it (#1009).
    var loose: LooseFrames? = nil
    /// Let go outside the window, or lifted off the row (true: out of the
    /// row across the top, or out to the side of the column) and let go
    /// over the page: true when the tab was taken
    /// elsewhere — another window, or a new one (see Browser.dragOut).
    var outside: ((_ lifted: Bool) -> Bool)? = nil
    var browser: Browser? = nil
    var tab: Tab? = nil
    /// Carried over another block that would take it — the pins, for a
    /// tab; the tabs, for a pinned row — at this point in the row's space:
    /// true while that block shows where it would land, and the row then
    /// holds its place rather than moving along its own.
    var cross: ((CGPoint) -> Bool)? = nil
    /// Let go (nil: the drag was called off): true when that block took it.
    var land: ((CGPoint?) -> Bool)? = nil
    /// Over that block: faint, so the place it opened shows through.
    var faded = false
    /// Called with the place it would take among its own rows, instead of
    /// `move`: the rows are not moved for it, the place shown where it
    /// would land (Side.showPlace), and they move once when it is let go.
    var showPlace: ((Int) -> Void)? = nil
    /// Told when the tab is picked up and when it is put down, called off
    /// or cancelled: the row it is carried along can show its tabs' shapes.
    var holding: ((Bool) -> Void)? = nil
    /// Where its parent places it down the run (the column's rows, placed
    /// by what their heights add up to: SideBar.loose), set as its top
    /// guide here. Held, it is placed at the hand instead, its place's
    /// spring not followed: nothing of where it is drawn is read, and the
    /// others glide. Without it, an item of a stack, as before: its frame
    /// read every frame while held (the visual effect below), and for the
    /// groups' drop, always.
    var place: CGFloat? = nil
    /// Tells where it is drawn for a tab let go over its group
    /// (GroupDropFrames). Not in the column, which works that out.
    var reportsGroup = true
    var placement: RowPlacementGesture?
    var cancelsOnEscape = false
    var heading: String?
    var editingHeading = false
    let move: (Int) -> Void

    @State private var held = false
    @State private var from = 0
    /// Where in the row its leading edge was when it was picked up.
    @State private var start: CGFloat = 0
    @State private var travel: CGFloat = 0
    @State private var reordered = false
    /// Off the row, with the hand: faint here, and carried by TabLift.
    @State private var lifted = false
    /// Where it was drawn in `space` when it was picked up, read once by the
    /// held item alone, so the others measure nothing as the row scrolls.
    @State private var origin: CGFloat?
    /// True while the drag lasts, and put back by SwiftUI when it is called
    /// off as well as when it ends (see CarryGuard).
    @GestureState private var carrying = false
    @State private var ticket = UUID()
    /// Cancelled with Escape: put down until the hand lets go, not picked
    /// up again by its next move.
    @State private var escaped = false
    @State private var overPage = false
    /// Over another tab, to be put beside it (TabMerge).
    @State private var merging = false

    private var guided: Bool {
        placement != nil
    }
    private var drawsPreview: Bool {
        guided || heading != nil
    }

    func body(content: Content) -> some View {
        placed(content)
            // Under the hand exactly. Its place in the row springs when it
            // passes another tab, and the offset springs back the same way —
            // until the next move of the hand cuts the offset's spring short
            // and leaves the place's running: the tab jumped a whole slot and
            // drifted back each time it passed one. Only the others glide.
            .transaction {
                if held {
                    $0.animation = nil
                }
            }
            .zIndex(held ? 1 : 0)
            .shadow(color: .black.opacity(held && !drawsPreview ? 0.14 : 0), radius: 12, y: 4)
            // Over another tab's middle the row there shows it, in the
            // half it would take (MergeHint): not twice.
            .opacity(held && merging ? 0 : held && (faded || lifted) ? 0.4 : 1)
            .gesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .named(space))
                    .updating($carrying) { _, carrying, _ in carrying = true }
                    .onChanged { value in
                        if !held {
                            guard !escaped else {
                                return
                            }
                            held = true
                            from = index
                            start = Carried.leading(of: index, in: steps)
                            origin = place
                            overPage = false
                            CarryGuard.open(ticket, escape: guided || cancelsOnEscape ? {
                                callOff()
                                escaped = true
                            } : nil, end: callOff)
                        }
                        if !overPage ||
                            guided {
                            travel = vertical ? value.translation.height : value.translation.width
                        }
                        // Asked every move, so the block it left lets go
                        // of it as soon as it is elsewhere.
                        let crossed = (!overPage || guided) && cross?(value.location) == true
                        if !guided,
                           !overPage,
                           vertical,
                           let browser,
                           value.location.x < -10 || value.location.x > browser.prefs.columnWidth - 10 {
                            overPage = true
                            travel = Carried.leading(of: index, in: steps) - start
                        }
                        var splitting = false
                        if let browser, let tab, browser.prefs.splitView {
                            splitting = TabDrag.shared.update(
                                browser: browser,
                                tab: tab,
                                translation: value.translation,
                                column: vertical && browser.prefs.dropsOntoTabs
                            )
                        }
                        // After the update, which works out the half of a
                        // pair that was picked up.
                        lift(at: value.location)
                        if guided {
                            placement?
                                .preview(
                                    crossed || lifted || (splitting && TabMerge.shared.shown != nil) ? nil : value
                                        .location
                                )
                            return
                        }
                        // Over another tab's middle, the split it would make
                        // is shown on that row (TabMerge): not also a place
                        // among the rows to move to (showPlace).
                        // Over a tab's middle nothing is shown until the
                        // hand settles there (TabMerge): while it is still
                        // moving through, the place among the rows is shown
                        // as usual — holding the ghost back for the whole
                        // middle left most of a drag with no preview at all.
                        // A split actually shown (over a tab, or over the
                        // page from the top row) still takes the drag.
                        if splitting, TabMerge.shared.shown != nil || TabDrag.shared.preview != nil {
                            if let showPlace {
                                showPlace(index)
                            }
                            return
                        }
                        if splitting, !vertical {
                            return
                        }
                        if crossed || overPage {
                            return
                        }
                        // A tab of a group, or one over a group, lands where
                        // it is let go (see GroupDropFrames.resolve) rather
                        // than moving along the row as it goes.
                        if let browser,
                           let tab,
                           browser.prefs.usesTabGroups,
                           tab.pin == nil,
                           browser.group(of: tab) != nil || groupDestination?(tab, value.location) != nil {
                            return
                        }
                        // Down the column with drops onto tabs on, the hand
                        // goes through a tab's middle, where letting go pairs
                        // the two (TabMerge), before passing it. Off, the
                        // half-step rule as ever.
                        let target: Int
                        if vertical, let browser, browser.prefs.dropsOntoTabs, tab?.pin == nil {
                            let grab = origin
                                .map { value.startLocation.y - $0 } ??
                                (steps.indices.contains(index) ? steps[index] / 2 : 0)
                            target = Carried.slot(pointer: start + grab + travel, carrying: index, in: steps)
                        } else {
                            target = Carried.slot(at: start + travel, carrying: index, in: steps)
                        }
                        if let showPlace {
                            showPlace(target)
                        } else if target != index {
                            reordered = true
                            withAnimation(Motion.settle) { move(target) }
                        }
                    }
                    .onEnded { value in
                        escaped = false
                        TabLift.shared.put()
                        // Already put down (see callOff): a press that
                        // came after can't be where it was let go.
                        guard CarryGuard.close(ticket) else {
                            return
                        }
                        defer { placement?.preview(nil) }
                        if let browser, let tab, browser.prefs.splitView {
                            let finished = TabDrag.shared.finish(browser: browser, tab: tab)
                            let source = finished.source
                            // Let go over the pins, or out of them: theirs,
                            // before anything else here.
                            let cancelled: Bool
                            if case .cancelled = finished.drop {
                                cancelled = true
                            } else {
                                cancelled = false
                            }
                            // A split shown, onto a tab or a page, is what
                            // letting go makes: the place among the rows a
                            // row shows (showPlace) is called off for it.
                            let splits: Bool
                            switch finished.drop {
                            case .onto, .stage:
                                splits = true
                            default:
                                splits = false
                            }
                            if splits {
                                _ = land?(nil)
                            }
                            if splits || land?(cancelled ? nil : value.location) != true {
                                switch finished.drop {
                                case .stage(let target, let edge):
                                    // A tab of a split carries the whole split.
                                    if browser.split(for: source).map({ !$0.contains(target.id) }) == true {
                                        browser.dropGroup(source, onto: target, on: edge)
                                    } else {
                                        browser.pair(
                                            source,
                                            with: target,
                                            on: edge,
                                            whole: browser.dropsOnWholeSplit(source, onto: target)
                                        )
                                    }
                                case .onto(let target, let onLeft):
                                    // The pair stands where the tab it was
                                    // let go on is (Browser.pair).
                                    browser.pair(source, with: target, onLeft: onLeft)
                                case .strip(let target):
                                    if let destination = groupDestination?(source, value.location) {
                                        // Resolve before detaching: the old pair still owns its frame.
                                        browser.move(source, toGroup: destination, detaching: true)
                                    } else {
                                        browser.dropTabIntoStrip(source, before: target)
                                    }
                                case .outside:
                                    if !guided {
                                        catchUp(browser: browser, at: value.location)
                                    }
                                    if !browser.dragOut(source, at: finished.point, tearing: lifted) {
                                        if guided {
                                            placement?.commit()
                                        } else if let onDropTab {
                                            onDropTab(source, value.location)
                                        } else if source.id == tab.id {
                                            onDrop?(value.location)
                                        }
                                    }
                                case .cancelled:
                                    if reordered {
                                        move(from)
                                    }
                                }
                            }
                        } else if land?(value.location) != true, outside?(lifted) != true {
                            if guided {
                                placement?.commit()
                            } else if let onDropTab, let tab {
                                onDropTab(tab, value.location)
                            } else {
                                onDrop?(value.location)
                            }
                        }
                        withAnimation(Motion.settle) {
                            holding?(false)
                            held = false
                            travel = 0
                            reordered = false
                        }
                    },
                including: editingHeading ? .subviews : .all
            )
            .onChange(of: carrying) {
                _, now in
                if !now {
                    callOff()
                }
            }
            .onChange(of: held) { _, now in
                if now {
                    holding?(true)
                }
                if !now {
                    lifted = false
                }
            }
            // Its row gone with the button still down, by closing it or by
            // the drop itself: nothing here will hear the rest of the drag.
            .onDisappear {
                if held {
                    callOff()
                }
            }
            // Held over another tab's middle: the split it would make is
            // drawn on that row (see MergeHint).
            .onReceive(TabMerge.shared.$shown) { shown in
                guard held || merging else {
                    return
                }
                let now = held && shown != nil && shown?
                    .sourceID == (tab.flatMap { TabDrag.shared.source(of: $0)?.id } ?? tab?.id)
                if now != merging {
                    merging = now
                    if now {
                        placement?.preview(nil)
                    }
                }
            }
            .onReceive(TabDrag.shared.$cancelledID) { id in
                guard let id, id == tab?.id, held else {
                    return
                }
                CarryGuard.close(ticket)
                escaped = true
                TabLift.shared.put()
                if let tab {
                    TabDrag.shared.callOff(tab)
                }
                _ = land?(nil)
                placement?.preview(nil)
                if reordered {
                    move(from)
                }
                holding?(false)
                held = false
                travel = 0
                reordered = false
            }
    }

    /// Placed by its parent (place): at its place, or held, at its place
    /// when it was picked up plus the hand's travel. Otherwise in a stack:
    /// moved by what it has travelled, less the ground its new place has
    /// given it, read from where it is drawn.
    @ViewBuilder
    private func placed(_ content: Content) -> some View {
        if let place {
            labeled(content).alignmentGuide(.top) { [held, origin, travel, drawsPreview] _ in
                -(held && !drawsPreview ? (origin ?? place) + travel : place)
            }
        } else {
            tracked(content)
        }
    }

    private func tracked(_ content: Content) -> some View {
        // What it has travelled, less the ground its new place has already
        // given it: until its origin is read, the frame after pick-up, before
        // it has gone anywhere.
        let shift = held ? travel - (Carried.leading(of: index, in: steps) - start) : 0
        return labeled(content)
            // Always attached and asked only while held. A reader added under
            // the hand at pick-up changed the view and called the drag off
            // (RowCarryTests' pair carry failed 8 of 8, 2026-11-07).
            .onGeometryChange(for: CGFloat?.self, of: { [held, vertical, space] proxy in
                guard held else {
                    return nil
                }
                let frame = proxy.frame(in: .named(space))
                return vertical ? frame.minY : frame.minX
            }) { drawn in
                if origin == nil, let drawn {
                    origin = drawn
                }
            }
            // Its place springs when it passes another tab, so the ground the
            // place has given it is where the place is drawn this frame, not
            // where the spring will end. Taken from the end, the tab fell a
            // place behind the hand at every tab it passed and drifted back.
            .visualEffect { [held, origin, travel, shift, vertical, space, drawsPreview] content, proxy in
                var moved = drawsPreview ? 0 : shift
                if held, !drawsPreview, let origin {
                    let frame = proxy.frame(in: .named(space))
                    moved = origin + travel - (vertical ? frame.minY : frame.minX)
                }
                return content.offset(x: vertical ? 0 : moved, y: vertical ? moved : 0)
            }
            .onGeometryChange(for: CGRect?.self, of: { [keeps = loose != nil, space] proxy in
                keeps ? proxy.frame(in: .named(space)) : nil
            }) { rect in
                if let loose, let tab, let rect {
                    loose.rects[tab.id] = rect
                }
            }
            .background {
                if reportsGroup, let browser, let tab, browser.prefs.usesTabGroups, let group = browser.group(of: tab) {
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: GroupDropFrames.self,
                            value: [tab.id: GroupDropFrame(
                                group: group,
                                tab: tab.id,
                                rect: geometry.frame(in: .named(space))
                            )]
                        )
                    }
                }
            }
    }

    /// Keep the actual row (and its hit frame) in place. Only a lightweight
    /// label follows the hand.
    private func labeled(_ content: Content) -> some View {
        content.opacity(held && drawsPreview ? 0.45 : 1)
            .overlay {
                if held, drawsPreview, !lifted, !merging {
                    HStack(spacing: 5) {
                        if let tab {
                            Mark(icon: tab.icon, letter: tab.monogram, size: 14)
                        } else {
                            Image(systemName: "folder")
                        }
                        Text(heading ?? tab?.label ?? "").lineLimit(1)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 8)
                    .fixedSize(horizontal: !vertical, vertical: false)
                    .frame(maxHeight: .infinity)
                    .background(Palette.ground, in: RoundedRectangle(cornerRadius: 7))
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.hairline) }
                    .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .visualEffect { [origin, travel, vertical, space] content, proxy in
                        let frame = proxy.frame(in: .named(space))
                        let shift = travel + (origin.map { $0 - (vertical ? frame.minY : frame.minX) } ?? 0)
                        return content.offset(x: vertical ? 0 : shift, y: vertical ? shift : 0)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }

    /// Where the item at `index` starts in the row: the places before it.
    static func leading(of index: Int, in steps: [CGFloat]) -> CGFloat {
        steps.prefix(max(0, index)).reduce(0, +)
    }

    /// The place for the item at `index` with its leading edge at `edge`:
    /// past a neighbour once it has come half that neighbour's place, going
    /// either way. With every place the same, that is a move each half step,
    /// as it always was; a pair is passed at its middle, not after a tab's
    /// length.
    static func slot(at edge: CGFloat, carrying index: Int, in steps: [CGFloat]) -> Int {
        guard steps.indices.contains(index) else {
            return index
        }
        var others = steps
        others.remove(at: index)
        var slot = index
        var before = leading(of: slot, in: others)
        while slot < others.count, edge > before + others[slot] / 2 {
            before += others[slot]
            slot += 1
        }
        while slot > 0, edge < before - others[slot - 1] / 2 {
            slot -= 1
            before -= others[slot]
        }
        return slot
    }

    /// Let go in the column on nothing in particular, the middle of a tab
    /// included when no split was shown there: the tab goes where the half
    /// step rule puts it, as it did before the hand had to be through a tab
    /// to pass it. A quick drag a row and a bit lands a row and a bit on.
    private func catchUp(browser: Browser, at location: CGPoint) {
        guard vertical, held, !lifted, browser.prefs.dropsOntoTabs, let tab, tab.pin == nil else {
            return
        }
        if browser.prefs.usesTabGroups,
           browser.group(of: tab) != nil || groupDestination?(tab, location) != nil {
            return
        }
        let target = Carried.slot(at: start + travel, carrying: index, in: steps)
        if target != index {
            move(target)
        }
    }

    /// The place for the item at `index` with the hand at `pointer` along
    /// the row (in the same measure as `steps`): past a neighbour only once
    /// the hand is through its middle, the part of it that takes the tab
    /// onto it (TabDrag.ontoShare), so there is a moment over each where
    /// letting go would split the two.
    static func slot(pointer: CGFloat, carrying index: Int, in steps: [CGFloat]) -> Int {
        guard steps.indices.contains(index) else {
            return index
        }
        var others = steps
        let own = others.remove(at: index)
        let through = 0.5 + TabDrag.ontoShare
        var slot = index
        // Where the carried item's place starts, among the others.
        var before = leading(of: slot, in: others)
        while slot < others.count, pointer > before + own + others[slot] * through {
            before += others[slot]
            slot += 1
        }
        while slot > 0, pointer < before - others[slot - 1] * through {
            slot -= 1
            before -= others[slot]
        }
        return slot
    }

    /// Off to the side of the row, with some slack for a hand that wanders,
    /// or out of the window, where letting go takes the tab away: it goes on
    /// with the pointer in a window of its own. A pin can't leave, so nothing
    /// says it could.
    private func lift(at location: CGPoint) {
        guard let browser, let tab else {
            return
        }
        let carried = TabDrag.shared.source(of: tab) ?? tab
        guard carried.pin == nil else {
            return
        }
        let slack: CGFloat = 8
        let point = TabDrag.shared.pointer(in: browser)
        // The column's rows are measured from 10 inside its edges.
        let off = browser.isPastEdge(point) || (vertical
            ? location.x < -10 - slack || location.x > browser.prefs.columnWidth - 10 + slack
            : location.y < -slack || location.y > Metrics.strip + slack)
        if off != lifted {
            lifted = off
        }
        if off {
            TabLift.shared.carry(carried, browser: browser, at: point)
        } else {
            TabLift.shared.put()
        }
    }

    /// The drag taken away without onEnded (see CarryGuard): put down where
    /// it is, nothing dropped across, the split it may have been showing
    /// let go of. After a real end, held is already false and this is nothing.
    private func callOff() {
        CarryGuard.close(ticket)
        escaped = false
        guard held else {
            return
        }
        holding?(false)
        TabLift.shared.put()
        if let browser, let tab, browser.prefs.splitView {
            TabDrag.shared.callOff(tab)
        }
        _ = land?(nil)
        placement?.preview(nil)
        withAnimation(Motion.settle) {
            held = false
            travel = 0
            reordered = false
        }
    }
}

/// A tab is being carried along the run of tabs across the top: every tab of
/// it wears the faint grey of a pinned one, so a tab half under the one
/// carried still shows where it is.
private struct RowCarryingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var rowCarrying: Bool {
        get { self[RowCarryingKey.self] }
        set { self[RowCarryingKey.self] = newValue }
    }
}

/// A tab or pin carried by hand (Carried, PinCarried) that never hears the
/// drag end (#846). SwiftUI calls a drag off, without a word to onEnded,
/// when what is drawn in the carried view changes under the hand: a square
/// whose page starts loading as the press that picks it up selects it (the
/// ring in place of its icon, a second or so in), or whose icon arrives.
/// The square kept its held state and stayed floating mid-drag, shadowed,
/// the block it was over still showing where it would land. Each carry now
/// ends twice over: when SwiftUI puts its @GestureState back, which it does
/// on a call-off too, and, should even that not come, at the next press of
/// the button anywhere in Search, which can't go down again before the
/// carry it was holding is over. A row is carried the same way and guarded
/// the same way.
@MainActor
enum CarryGuard {
    private static var carries: [UUID: () -> Void] = [:]
    private static var escapes: [UUID: () -> Void] = [:]
    private static var monitor: Any?

    /// Carries under way, for the tests.
    static var count: Int {
        carries.count
    }

    static func open(_ id: UUID, escape: (() -> Void)? = nil, end: @escaping () -> Void) {
        carries[id] = end
        escapes[id] = escape
        guard monitor == nil else {
            return
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { event in
            let consumed = MainActor.assumeIsolated {
                if event.type == .leftMouseDown {
                    CarryGuard.endAll()
                } else if event.keyCode == 53,
                          NSEvent.pressedMouseButtons & 1 != 0 || Store.testing,
                          let escape = escapes.values.first {
                    escape()
                    return true
                }
                return false
            }
            return consumed ? nil : event
        }
    }

    /// True when it was still open: not already ended here.
    @discardableResult
    static func close(_ id: UUID) -> Bool {
        guard carries.removeValue(forKey: id) != nil else {
            return false
        }
        escapes[id] = nil
        if carries.isEmpty {
            stop()
        }
        return true
    }

    /// Every carry still open, ended where it is.
    static func endAll() {
        let stale = carries.values
        carries = [:]
        escapes = [:]
        stop()
        for end in stale {
            end()
        }
    }

    private static func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }
}

struct TabAddressField: NSViewRepresentable {
    @ObservedObject var browser: Browser

    func makeCoordinator() -> Coordinator {
        Coordinator(browser: browser)
    }

    func makeNSView(context: Context) -> NSTextField {
        // The caret kept clear of the field's end (RoomyField).
        let field = browser.renamingTab ? RoomyField() : WebsiteAddressField()
        field.delegate = context.coordinator
        if let addressField = field as? WebsiteAddressField {
            addressField.cell?.baseWritingDirection = .leftToRight
            addressField.canPasteAndGo = { [weak coordinator = context.coordinator] in
                guard let coordinator, let tab = coordinator.tab else {
                    return false
                }
                return coordinator.browser.editingTab == tab && !coordinator.browser.renamingTab
            }
            addressField.pasteAndGo = { [weak coordinator = context.coordinator] url in
                coordinator?.browser.commitTabEdit(address: url)
            }
            addressField.copyExpandedAddress = { [weak coordinator = context.coordinator] text, selection in
                guard let coordinator,
                      let id = coordinator.tab,
                      let page = coordinator.browser.tabs.first(where: { $0.id == id })?.address else {
                    return nil
                }
                return Address.copied(text, selection: selection, from: page)
            }
        }
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 12.5)
        field.textColor = Palette.NS.ink
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        // Without this the field editor stays as wide as the field: the text
        // past the edge is cut off, and the caret, Home/End and a click can't
        // reach it. Scrollable, the editor grows to the text and follows the caret.
        field.cell?.isScrollable = true
        field.lineBreakMode = .byClipping
        field.stringValue = browser.tabDraft
        context.coordinator.tab = browser.editingTab
        context.coordinator.watch(field)
        // The site card stands under whichever field the address is in, and
        // the list of places once something is typed.
        SiteCardPanel.follow(browser, anchor: field)
        TabOffersPanel.follow(browser, anchor: field)
        return field
    }

    static func dismantleNSView(_ field: NSTextField, coordinator: Coordinator) {
        coordinator.unwatch()
    }

    /// The width it is offered, never the address's own. Left to its own,
    /// the field was as wide as the whole address and the row cut it off:
    /// a field that never runs out of room never scrolls, so the caret went
    /// on out of sight with ← and →, and so did what was typed at the end.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTextField, context: Context) -> CGSize? {
        let natural = field.intrinsicContentSize
        guard let width = proposal.width, width.isFinite else {
            return nil
        }
        return CGSize(width: max(0, width), height: proposal.height ?? natural.height)
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.browser = browser
        if !coordinator.typing, field.stringValue != browser.tabDraft {
            field.stringValue = browser.tabDraft
        }
        guard !coordinator.claimed else {
            return
        }
        coordinator.claimed = true
        DispatchQueue.main.async {
            field.window?.makeFirstResponder(field)
            guard let editor = field.currentEditor() as? NSTextView else {
                return
            }
            editor.selectedTextAttributes = [
                .backgroundColor: NSColor(Palette.ink.opacity(0.11)),
                .foregroundColor: Palette.NS.ink,
            ]
            editor.selectAll(nil)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var browser: Browser
        /// The tab whose edit this field was made for. A field going away
        /// late, as its row settles, ends only its own edit: a double-click
        /// on another tab had begun that one's by then, and the old field's
        /// end took it, card and all (#1310).
        var tab: Tab.ID?
        var claimed = false
        var typing = false
        /// A key that takes letters off: the field mustn't put the same
        /// letters straight back as a completion, or it can't be shortened.
        private var deleting = false

        init(browser: Browser) {
            self.browser = browser
        }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else {
                return
            }
            typing = true
            defer { typing = false }
            let text = field.stringValue
            let ending = browser.tabTyped(text)
            // The rest of a place you have been, typed in selected, as ⌘L's
            // field does: the next key replaces it and Return takes it.
            if !deleting, let ending, let editor = field.currentEditor() as? NSTextView {
                field.stringValue = text + ending
                editor.selectedRange = NSRange(location: (text as NSString).length, length: (ending as NSString).length)
            }
            deleting = false
            browser.tabDraft = field.stringValue
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy command: Selector
        ) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)):
                // Returning true keeps the field editing, which is what lets a
                // refused address stay on screen instead of being thrown away.
                browser.commitTabEdit()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                browser.cancelTabEdit()
                return true
            case #selector(NSResponder.moveDown(_:)) where !browser.tabOffers.isEmpty:
                browser.walkTab(1)
                return true
            case #selector(NSResponder.moveUp(_:)) where !browser.tabOffers.isEmpty:
                browser.walkTab(-1)
                return true
            case #selector(NSResponder.deleteBackward(_:)),
                 #selector(NSResponder.deleteForward(_:)),
                 #selector(NSResponder.deleteWordBackward(_:)),
                 #selector(NSResponder.deleteWordForward(_:)),
                 #selector(NSResponder.deleteToBeginningOfLine(_:)):
                deleting = true
                return false
            default:
                return false
            }
        }

        /// Clicking anywhere else keeps what was typed, as Return does.
        func controlTextDidEndEditing(_ note: Notification) {
            let browser = browser, tab = tab
            DispatchQueue.main.async { browser.finishTabEdit(of: tab) }
        }

        /// A press on something that takes no focus — the strip's empty
        /// stretch, the column below the rows — leaves the field focused and
        /// editing, so presses are watched for while it is there: one anywhere
        /// but in the field ends the edit the same way. The press itself goes
        /// on to what it was for.
        private var watcher: Any?

        @MainActor func watch(_ field: NSTextField) {
            guard watcher == nil else {
                return
            }
            watcher = NSEvent.addLocalMonitorForEvents(matching: [
                .leftMouseDown,
                .rightMouseDown,
                .otherMouseDown,
            ]) { [weak self, weak field] event in
                guard let self,
                      let field,
                      event.window === field.window,
                      !field.bounds.contains(field.convert(event.locationInWindow, from: nil))
                else {
                    return event
                }
                let browser = self.browser, tab = self.tab
                DispatchQueue.main.async { browser.finishTabEdit(of: tab) }
                return event
            }
        }

        @MainActor func unwatch() {
            if let watcher {
                NSEvent.removeMonitor(watcher)
            }
            watcher = nil
        }
    }
}

/// What a right-click on any tab offers, wherever the tab is drawn.
struct TabMenu: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    let close: () -> Void

    var body: some View {
        // Right-clicked among tabs picked in the column: only what can be
        // done to all of them, and done to all of them. Rename, a pin's
        // letter or Site Information… name one tab, so they wait for one.
        if browser.isPickedAmongOthers(tab) {
            manyMenu
        } else {
            singleMenu
        }
    }

    @ViewBuilder
    private var groupMenu: some View {
        if browser.prefs.usesTabGroups && tab.pin == nil && !tab.shy && !tab.bench {
            // Right-clicked among tabs picked in the column: all of them, as
            // a drag onto a group takes them (see carried).
            let moving = browser.carried(with: tab)
            Menu("Move to Group") {
                // All of them at once, in their order: one step for ⌘Z.
                Button("New Group") { browser.addTabGroup(containing: [tab] + moving.filter { $0 !== tab }) }
                if !browser.tabGroups.isEmpty {
                    Divider()
                }
                ForEach(browser.tabGroups) { group in
                    Button(group.name) { browser.move(moving, toGroup: group.id) }
                        .disabled(moving.allSatisfy { $0.groupID == group.id })
                }
                if moving.contains(where: { $0.groupID != nil }) {
                    Divider()
                    Button("Remove from Group") { browser.move(moving, toGroup: nil) }
                }
            }
        }
    }

    /// The menu for several picked tabs. An action shows only when every
    /// one of them can take it: three tabs and a pin get no Pin, rather
    /// than a Pin that leaves one out.
    @ViewBuilder
    private var manyMenu: some View {
        let picked = browser.pickedTabs
        let count = picked.count
        if picked.allSatisfy({ $0.pin == nil && !$0.shy && !$0.bench }) {
            groupMenu
        }
        if picked.allSatisfy({ $0.pin == nil && $0.isWeb && !$0.shy }) {
            Button("Pin \(count) Tabs") {
                for each in picked {
                    browser.pin(each)
                }
            }
            if browser.prefs.showsPinRows {
                Button("Pin \(count) Tabs as Rows") {
                    for each in picked {
                        browser.pin(each, listed: true)
                    }
                }
            }
        } else if picked.allSatisfy({ $0.pin != nil }) {
            Button("Unpin \(count) Tabs") {
                for each in picked {
                    browser.unpin(each)
                }
            }
            pickedFolderMenu(picked)
        }
        if browser.showsSpaces, picked.allSatisfy({
            !$0.bench && !$0.everywhere
                && $0.address.flatMap({ Browser.extensionHost(of: $0) }) == nil
        }) {
            Menu("Move to Space") {
                ForEach(browser.spaces.filter { $0.id != browser.spaceID }) { space in
                    Button {
                        browser.move(picked, toSpace: space.id)
                    } label: {
                        Label(space.name, systemImage: space.symbol)
                    }
                }
                if browser.spaces.count > 1 {
                    Divider()
                }
                Button("New Space…") {
                    browser.askForSpace { space in
                        browser.move(picked, toSpace: space.id) {
                            browser.switchSpace(to: space.id)
                        }
                    }
                }
            }
            .help("Pages moved to a Space with different sign-ins reopen there.")
        }
        if browser.prefs.splitView && !browser.pickedTabsArePaired {
            Button("Open \(count) Tabs in Split View") { browser.pairPickedTabs(focus: tab) }
                .disabled(browser.pickedSplit == nil)
        }
        // Into a window already open, as Move to Window lists them.
        let others = Browsers.all.filter { other in
            other.isOpen && picked.allSatisfy { browser.acceptsMove(of: $0, to: other) }
        }
        if !others.isEmpty, picked.allSatisfy({ $0.pin == nil && !$0.bench }) {
            Menu("Move to Window") {
                ForEach(Array(others.enumerated()), id: \.offset) { _, other in
                    Button(other.windowName) { browser.moveToWindow(picked, other) }
                }
            }
        }
        Divider()
        Button("Copy Addresses") { browser.copySelectedTabLinks() }
            .disabled(browser.selectedTabLinkCount == 0)
        Button("Share…") { browser.share(picked, atPointer: true) }
            .disabled(browser.selectedTabLinkCount == 0)
        // Unmute when every one is muted; otherwise the ones still playing
        // are muted and the rest left as they are.
        let muted = picked.allSatisfy(\.muted)
        Button(muted ? "Unmute \(count) Tabs" : "Mute \(count) Tabs") {
            for each in picked where each.muted == muted {
                each.toggleMute()
            }
        }
        Button("Put \(count) Tabs to Sleep") {
            for each in picked where browser.awake(because: each, byHand: true) == nil {
                browser.sleep(
                    each,
                    byHand: true
                )
            }
        }
        .disabled(picked.allSatisfy { browser.awake(because: $0, byHand: true) != nil })
        Divider()
        Button("Close \(count) Tabs") { browser.closePickedTabs() }
            .disabled(!picked.contains { browser.canClose($0) })
        Button("Close Other Tabs") { browser.closeOthers(but: picked) }
            .disabled(browser.tabs.count <= count)
    }

    /// Picked pinned rows or unpinned web tabs, all of them into a folder, in
    /// their order (#1395, #1402, idea 930 & 1092).
    @ViewBuilder
    private func pickedFolderMenu(_ picked: [Tab]) -> some View {
        if browser.prefs.showsPinFolders && picked.allSatisfy({ browser.canEnterFolder($0) }), !picked.isEmpty {
            let allPinned = picked.allSatisfy { $0.pin != nil }
            Button(allPinned ? "New Folder with \(picked.count) Pins" : "New Folder with \(picked.count) Tabs") {
                _ = browser.newPinFolder(holding: picked)
            }
            let folders = browser.pinFolders
            if !folders.isEmpty {
                Menu("Move to Folder") {
                    ForEach(PinFolderMenu.entries(folders), id: \.folder.id) { entry in
                        Button(entry.title) { browser.putInFolder(picked, into: entry.folder.id) }
                            .disabled(picked.allSatisfy { $0.pinFolder == entry.folder.id })
                    }
                    if picked.contains(where: { $0.pinFolder != nil }) {
                        Divider()
                        Button("Remove from Folder") { browser.movePins(picked, into: nil) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var singleMenu: some View {
        groupMenu
        let rows = browser.prefs.showsPinRows
        if tab.pin == nil {
            // A page in Split View pins the whole split, kept together, as
            // rows (see Browser.pin).
            if browser.pinnableSplit(tab) != nil {
                Button("Pin Split View") { browser.pin(tab) }
            } else {
                Button("Pin") { browser.pin(tab) }
                    .disabled(!tab.isWeb || tab.shy)
                if rows {
                    Button("Pin as Row") { browser.pin(tab, listed: true) }
                        .disabled(!tab.isWeb || tab.shy)
                }
            }
        } else {
            // A split pinned whole is rows only.
            if rows && browser.pinnedPair(of: tab) == nil {
                Button(tab.listed ? "Show as Square" : "Show as Row") { browser.setListed(tab, !tab.listed) }
            }
            // Settings › Tabs › Folders in pinned rows: a row of this
            // space's own into a folder, a new one or one there is.
            // New Live Folder… on a square too, where it lands at the top
            // of the rows: it holds a feed, not this pin.
            if browser.prefs.showsPinFolders && !browser.takesFolder(tab) {
                Button("New Live Folder…") { LiveFolders.ask(for: browser, in: nil) }
            }
            if browser.prefs.showsPinFolders && browser.takesFolder(tab) {
                Button("New Folder") { browser.undoableMove { browser.newPinFolder(holding: tab) } }
                Button("New Live Folder…") { LiveFolders.ask(for: browser, in: tab.pinFolder) }
                let folders = browser.pinFolders
                if !folders.isEmpty {
                    Menu("Move to Folder") {
                        ForEach(PinFolderMenu.entries(folders), id: \.folder.id) { entry in
                            Button(entry.title) { browser.movePin(tab, into: entry.folder.id) }
                                .disabled(tab.pinFolder == entry.folder.id)
                        }
                        if tab.pinFolder != nil {
                            Divider()
                            Button("Remove from Folder") { browser.movePin(tab, into: nil) }
                        }
                    }
                }
            }
            // A row wears its title, not its letter; and a click on it is
            // the address, so the way home a square's double-click is
            // (Browser.goHome) is here instead, while it has wandered.
            if rows && tab.listed {
                Button("Back to Pinned Page") { browser.goHome(tab) }
                    .disabled(tab.home.map { Browser.samePage($0, tab.address) } ?? true)
            } else {
                Button("Change Letter") { browser.editLetter(tab) }
            }
            Button("Replace Pinned Page with Current URL") { browser.rehome(tab) }
                .disabled(!tab.isWeb || tab.home.map { Browser.samePage($0, tab.address) } ?? false)
            // A pinned pair can't be shared: a shared pin lives in every space,
            // but the pair's partner wouldn't — one would stay here, breaking
            // the pair in every other space.
            if browser.prefs.showsSharedPins, browser.pinnedPair(of: tab) == nil {
                Button(tab.everywhere ? "Only in This Space" : "Keep in Every Space") {
                    if tab.everywhere {
                        browser.keepHere(tab)
                    } else {
                        browser.shareEverywhere(tab)
                    }
                }
            }
            Button("Unpin") { browser.unpin(tab) }
            // Away for good in one go, where Unpin, finding the row and its
            // × took three (#834); ⇧⌘T brings it back as a tab. A pinned
            // pair goes together, so Delete on either is Close Both Pages
            // with its pins taken off (see unpin).
            Button("Delete") { browser.deletePin(tab) }
        }
        // A shared pin is in every space already: nowhere to move it.
        if browser.showsSpaces,
           !tab.bench,
           !tab.everywhere,
           tab.address.flatMap({ Browser.extensionHost(of: $0) }) == nil {
            Menu("Move to Space") {
                ForEach(browser.spaces.filter { $0.id != browser.spaceID }) { space in
                    Button {
                        browser.move(tab, toSpace: space.id)
                    } label: {
                        Label(space.name, systemImage: space.symbol)
                    }
                }
                if browser.spaces.count > 1 {
                    Divider()
                }
                Button("New Space…") {
                    browser.askForSpace { space in
                        browser.move(tab, toSpace: space.id) {
                            browser.switchSpace(to: space.id)
                        }
                    }
                }
            }
            .help("Pages moved to a Space with different sign-ins reopen there.")
        }
        // Settings › Spaces & Pins › Send links to a space, from here: the
        // tab's site to the space it is in, or back out of it.
        if browser.prefs.usesSpaces,
           browser.prefs.sendsLinksToSpaces,
           !tab.shy,
           !tab.bench,
           let site = tab.address.flatMap(SpaceRoutes.site(of:)) {
            let space = browser.space
            if browser.prefs.spaceRoutes.contains(SpaceRoute(site: site, space: space.id)) {
                Button("Stop Opening \(site) in \(space.name)") { SpaceRoutes.remove(site) }
            } else {
                Button("Always Open \(site) in \(space.name)") { SpaceRoutes.set(site, to: space.id) }
            }
        }
        if browser.prefs.splitView {
            if let pair = browser.split(for: tab) {
                Button("Swap Pages") {
                    browser.focusPane(tab)
                    browser.swapSplit()
                }
                if pair.tabs.count > 2 {
                    // This page alone out of it; the others stay together.
                    Button("Remove from Split View") { browser.leaveSplit(tab) }
                }
                Button("Separate Split Tabs") { browser.detachSplit(tab) }
                Button(pair.tabs.count > 2 ? "Close All Pages" : "Close Both Pages") {
                    browser.focusPane(tab)
                    browser.closeSplit()
                }
            } else {
                // Beside the page on screen; on that page itself, an empty
                // page beside it. On a split with room, one more page in it.
                let current = browser.active
                let adding = browser.activeSplit != nil && current?.id != tab.id
                Button(adding ? "Add to Split View" : "Open in Split View") { browser.openInSplit(tab) }
                    .disabled(tab.bench || (adding && current.map { !browser.canJoin(tab, beside: $0) } ?? true))
            }
        }
        if tab.pin == nil, !tab.bench {
            // Another window, or a new one (see Browser.moveToWindow). Never
            // out of the private window (see acceptsMove).
            let others = Browsers.all.filter { $0.isOpen && browser.acceptsMove(of: tab, to: $0) }
            if browser.privateWindow {
                EmptyView()
            } else if others.isEmpty {
                Button("Move to New Window") { browser.moveToWindow(tab, nil) }
                    .disabled(browser.tabs.count < 2)
            } else {
                Menu("Move to Window") {
                    Button("New Window") { browser.moveToWindow(tab, nil) }
                        .disabled(browser.tabs.count < 2)
                    Divider()
                    ForEach(Array(others.enumerated()), id: \.offset) { _, other in
                        Button(other.windowName) { browser.moveToWindow(tab, other) }
                    }
                }
            }
            if browser.prefs.littleLinks {
                Button("Open in Small Window") { browser.openInLittleWindow(tab) }
                    .disabled(!browser.liftable(tab))
            }
        }
        if let browsers = OtherBrowsers(tab.address, from: tab, enabled: browser.prefs.offersOtherBrowsers) {
            browsers.menu
        }
        Divider()
        Button("Rename") { browser.beginTabRename(tab) }
        Button("Duplicate") { browser.duplicate(tab) }
            .disabled(!tab.isWeb)
        // Settings › Bookmarks from the right-click menu: this tab's page,
        // as ⇧⌘B does for the tab in front, or its card once it is kept.
        if browser.prefs.bookmarksFromMenu {
            Button(
                tab.address
                    .map(browser.bookmarks.contains) == true ? "Edit Bookmark\u{2026}" : "Bookmark This Tab"
            ) {
                browser.bookmark(tab)
            }
            .disabled(!tab.isWeb || tab.address == nil)
        }
        // Settings › Site tiles on a new tab: this page as one (HomeTiles.swift).
        if browser.offersTile(tab) {
            Button("Add to New Tabs") { browser.addTile(from: tab) }
        }
        // The card a click on the tab you are on shows under its address.
        Button("Site Information…") { browser.showSiteInformation(tab) }
            .disabled(!Browser.offersSiteInformation(tab))
        Button("Copy Address") {
            browser.copyAddress(of: tab)
        }
        .disabled(!tab.isWeb)
        Button("Copy as Markdown Link") {
            browser.copyMarkdownLink(of: tab)
        }
        .disabled(!tab.isWeb)
        Button("Copy Clean Link") {
            browser.copyCleanLink(of: tab)
        }
        .disabled(!tab.isWeb)
        Button("Share…") { browser.share(tab, atPointer: true) }
            .disabled(!tab.isWeb || tab.address == nil)
        if browser.prefs.sitesInPanel {
            Button("Open in Side Panel") { browser.openInSidePanel(tab) }
                .disabled(!tab.isWeb || tab.shy)
        }
        Button(tab.muted ? "Unmute Tab" : "Mute Tab") { tab.toggleMute() }
        if let title = browser.groundTitle(tab) {
            Button(title) { browser.toggleGround(tab) }
        }
        CaptureMenuItems(tab: tab)
        // Its page let go of now, as it would be after half an hour unseen:
        // the row keeps its title and picture, and it loads again when gone
        // to. Not the tab on screen, nor one that has to stay awake (#310).
        // Something typed asks first (idea 1654).
        Button("Put to Sleep") { browser.sleepByHand(tab) }
            .disabled(browser.awake(because: tab, byHand: true) != nil)
        Divider()
        if browser.canPutAway(tab) {
            Button("Put Away") { browser.putAway(tab) }
            Button("Close Tab") { browser.close(tab) }
        } else {
            Button("Close Tab", action: close)
                .disabled(!browser.canClose(tab))
        }
        Button("Close Other Tabs") { browser.closeOthers(but: tab) }
            .disabled(browser.tabs.count < 2)
        Button(browser.prefs.sidebar ? "Close Tabs Above" : "Close Tabs to the Left") { browser.closeTabsAbove(tab) }
            .disabled(browser.tabsAbove(tab).isEmpty)
        Button(browser.prefs.sidebar ? "Close Tabs Below" : "Close Tabs to the Right") { browser.closeTabsBelow(tab) }
            .disabled(browser.tabsBelow(tab).isEmpty)
        // ⌘⇧T, and the History menu's Recently Closed, where few think to
        // look for it: here too, where tabs are closed.
        Button(browser.reopenTitle) { browser.reopen() }
            .disabled(browser.ghosts.isEmpty && Browsers.lastClosedAt == nil)
    }
}

/// Observe the press without recognizing a hold that would take the row's drag.
struct TabPress: ViewModifier {
    let enabled: Bool
    let active: Bool
    @Binding var selected: Bool
    /// Told when the button goes down on the tab and comes back up, whatever
    /// the press goes on to do, for the tab to give under it (see Give).
    var pressing: Binding<Bool>? = nil
    /// The second press of a double-click, told whether the first one
    /// opened the tab (see PinDouble): answered from the press itself, as
    /// the first press makes the tab the one on screen and draws it anew,
    /// and a tap counting to two lost its first tap there.
    var again: ((Bool) -> Void)? = nil
    /// A press that is a control's, not the tab's: a speaker in the row.
    var standsAside: () -> Bool = { false }
    let act: () -> Void

    /// How far the hand may go before the press gives way to the row's
    /// drag, which starts at 5. A long press that never gave way (as this
    /// was first written, with no limit) kept the press to itself: the drag
    /// that carries a row or a pin waited for it to fail, which it only did
    /// at the release, so nothing moved under the hand — the row jumped to
    /// its place on letting go, and a pin held still a moment before
    /// letting go wasn't moved at all.
    static let travel: CGFloat = 4

    /// When the last press opened its tab, until the next press (or the
    /// release, after a drag). A tab carried from it onto the page asks (see
    /// TabDrag.begin): the page under the hand is then its own, with
    /// nothing to split.
    private(set) static var openedAt: TimeInterval?

    func body(content: Content) -> some View {
        _ = TabClick.watching
        return content.onLongPressGesture(
            minimumDuration: .infinity,
            maximumDistance: TabPress.travel,
            pressing: { down in
                pressing?.wrappedValue = down
                if !down {
                    // Given way to a drag, the button still down: what the press
                    // did stands until the release, so the release can't take
                    // it for a fresh click on the tab now on screen.
                    if NSEvent.pressedMouseButtons & 1 != 0 {
                        TabPress.untilRelease {
                            selected = false
                            TabPress.openedAt = nil
                        }
                        return
                    }
                    // The row's release handler must see which press selected it.
                    // `openedAt` stays until the next press: an event made by a
                    // test has no button down, and a drag it carries on with
                    // still asks.
                    DispatchQueue.main.async { selected = false }
                    return
                }
                // Whether the press before this one, a double-click's first,
                // opened the tab.
                let opened = TabPress.openedAt
                    .map { ProcessInfo.processInfo.systemUptime - $0 < NSEvent.doubleClickInterval } ?? false
                TabPress.openedAt = nil
                // A press on the tab's cross closes it, and never brings it
                // forward first (#1783).
                guard enabled,
                      TabClick.flags.intersection([.command, .control, .shift, .option]).isEmpty,
                      !TabPress.otherButton,
                      !CloseClick.holds,
                      !standsAside() else {
                    return
                }
                if let again, TabClick.clicks == 2 {
                    selected = false
                    again(opened)
                    return
                }
                selected = !active
                if selected {
                    TabPress.openedAt = ProcessInfo.processInfo.systemUptime
                    act()
                }
            },
            perform: {}
        )
    }

    /// The press is the right button's or the middle one's: the long press
    /// hears every button go down, and a right-click is the tab's menu, a
    /// middle-click its closing, never its selection.
    private static var otherButton: Bool {
        if let type = NSApp.currentEvent?.type {
            return type == .rightMouseDown || type == .otherMouseDown
        }
        let buttons = NSEvent.pressedMouseButtons
        return buttons != 0 && buttons & 1 == 0
    }

    /// Once, at the left button's release.
    private static func untilRelease(_ act: @escaping () -> Void) {
        var monitor: Any?
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { event in
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
            DispatchQueue.main.async(execute: act)
            return event
        }
    }
}

/// A tab gives a little under the button and springs back when it is let
/// go, the life Arc's tabs have when clicked. Going down is quick, so the
/// click is answered at once; coming back is the settle spring. Only the
/// scale is animated, so the selection the press makes isn't slowed with
/// it. Nothing moves with Reduce Motion on.
struct Give: ViewModifier {
    let pressed: Bool

    func body(content: Content) -> some View {
        content.animation(pressed ? Motion.quick : Motion.settle) {
            $0.scaleEffect(pressed && !Motion.reduced ? Motion.give : 1)
        }
    }
}

/// A modified tap acts on the tab without bringing it forward on press.
/// A drag stays with the row's drag gesture.
struct ModifiedTabClick: ViewModifier {
    let browser: Browser
    let tab: Tab
    var enabled = true
    var allowsOptionActions = true

    func body(content: Content) -> some View {
        _ = TabClick.watching
        return content.simultaneousGesture(TapGesture().onEnded {
            guard enabled else {
                return
            }
            let modifiers = TabClick.flags.intersection([.command, .shift, .option, .control])
            switch modifiers {
            case [.option, .shift]:
                guard allowsOptionActions else {
                    return
                }
                browser.sleepFromClick(tab)
            case .option:
                if allowsOptionActions {
                    browser.optionClick(tab)
                }
            default:
                if !modifiers.intersection([.command, .shift]).isEmpty {
                    browser.extendTabSelection(to: tab, modifiers: modifiers)
                }
            }
        })
    }
}

/// The keys held with the click a tab is answering, read the same way by
/// the press, the click and the modified click. A tap gesture ends after
/// AppKit has let go of its event, so NSApp.currentEvent is gone by then.
/// Only a click just made counts (`fresh`); otherwise the keys held now.
@MainActor
enum TabClick {
    private static var last: (flags: NSEvent.ModifierFlags, at: TimeInterval)?
    /// The left button's last press: how many clicks AppKit counted it as.
    private static var down: (count: Int, at: TimeInterval)?
    /// How long a click's keys are its own: a press answers on the way down
    /// and a tap on the way up, well within this.
    static let fresh: TimeInterval = 0.5
    /// Watching the app's left-button events, from the first tab drawn.
    static let watching: Any? = NSEvent.addLocalMonitorForEvents(
        matching: [.leftMouseDown, .leftMouseUp, .leftMouseDragged]
    ) { event in
        MainActor.assumeIsolated {
            TabClick.last = (event.modifierFlags, event.timestamp)
            if event.type == .leftMouseDown {
                TabClick.down = (event.clickCount, event.timestamp)
                CloseClick.pressed()
            }
        }
        return event
    }

    static var flags: NSEvent.ModifierFlags {
        if let last, ProcessInfo.processInfo.systemUptime - last.at < fresh {
            return last.flags
        }
        return NSEvent.modifierFlags
    }

    /// The clicks the press just made is the latest of, as AppKit counts
    /// them (2 for a double-click's second), or 1 for none just made.
    static var clicks: Int {
        if let down, ProcessInfo.processInfo.systemUptime - down.at < fresh {
            return down.count
        }
        return 1
    }

    /// For tests: no click remembered.
    static func forget() {
        last = nil
        down = nil
    }
}

/// One gesture or the other, never the two together.
struct OneClick: ViewModifier {
    let double: Bool
    /// A click that is a control's, not the tab's: a speaker in the row.
    var standsAside: () -> Bool = { false }
    let act: () -> Void

    /// One gesture whose count changes, not two in turn: a pin becomes
    /// the one on screen as the button goes down (TabPress), and swapping
    /// one tap for the other then made the square anew under the hand, which
    /// dropped the drag that had picked it up.
    func body(content: Content) -> some View {
        // Never a click on a cross in it, which closes and does no more.
        content.onTapGesture(count: double ? 2 : 1) {
            if !CloseClick.holds, !standsAside() {
                act()
            }
        }
    }
}

/// A click on a tab's cross closes it — taken by a real view laid over the
/// cross rather than by a SwiftUI tap. Out over the page, in the strip folded
/// away with ⌘S, the tap never came: the cross showed under the pointer and
/// clicking it did nothing (Drice). A view of AppKit's own is handed the
/// press by AppKit itself, as the middle button's is (MiddleClick), and it
/// answers only while the cross is there to be pressed, only to the left
/// button; to anything else it isn't there, and the tab goes on as before.
///
/// The click is the cross's alone. The window lets the gestures of the
/// views around a view hear what it hands that view, so the tab under the
/// cross heard the press as a press on the tab: it was brought forward, then
/// closed. Closing another tab while a video played in yours floated the
/// video out, as going to another tab does (idea 1233, #1783). The tab's
/// own gestures ask `holds` and stand back.
struct CloseClick: NSViewRepresentable {
    /// The left button's press a cross took, by its time, and when it was
    /// let go: what the tab's gestures, hearing the same click, ask.
    private static var claimed: TimeInterval?
    private static var released: TimeInterval?

    /// Whether the click being answered is one a cross took: its press, or
    /// its release a moment ago.
    static var holds: Bool {
        holds(NSApp.currentEvent)
    }

    static func holds(_ event: NSEvent?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard let claimed else {
            return false
        }
        if let event, event.type == .leftMouseDown {
            return event.timestamp == claimed
        }
        guard let released else {
            return true
        }
        return now - released < 0.3
    }

    /// A press of the left button somewhere else: no cross's click is under way.
    static func pressed() {
        claimed = nil
        released = nil
    }

    let armed: Bool
    /// The tab whose cross it is, for the bench to find it by.
    var tab: UUID? = nil
    let act: () -> Void

    func makeNSView(context: Context) -> NSView {
        Cross()
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? Cross)?.armed = armed
        (view as? Cross)?.tab = tab
        (view as? Cross)?.act = act
    }

    final class Cross: NSView {
        var armed = false
        var tab: UUID?
        var act: () -> Void = {}
        private var pressed = false

        /// Never the window's to drag from: the press is the cross's.
        override var mouseDownCanMoveWindow: Bool {
            false
        }

        /// Asked about every event over the cross, the pointer moving included;
        /// only a left press, while the cross shows, is this view's.
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard armed,
                  let event = NSApp.currentEvent,
                  event.type == .leftMouseDown,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
            else {
                return nil
            }
            let hit = super.hitTest(point)
            // Asked before anything hears the press, the window looking for
            // the view to hand it to.
            if hit != nil {
                CloseClick.claimed = event.timestamp
                CloseClick.released = nil
            }
            return hit
        }

        override func mouseDown(with event: NSEvent) {
            pressed = true
            CloseClick.claimed = event.timestamp
            CloseClick.released = nil
        }

        /// On the release, and only if it is still over the cross: a press
        /// taken back by moving off before letting go closes nothing.
        override func mouseUp(with event: NSEvent) {
            guard pressed else {
                return
            }
            pressed = false
            CloseClick.released = event.timestamp
            if bounds.contains(convert(event.locationInWindow, from: nil)) {
                act()
            }
        }
    }
}

/// The middle button on a tab closes it, as it does in every other browser.
///
/// SwiftUI has no gesture for that button, so this is a real view laid over
/// the tab — and a real view is asked first (see DragStrip). It says yes for
/// the middle button and nothing else: to a left click, a drag or a right
/// click it isn't there, and the tab's own gestures and menu go on as before.
struct MiddleClick: NSViewRepresentable {
    /// A ⌘-click (the left button, ⌘ alone held) taken too: a folder of the
    /// bookmarks bar, opened all at once as Chrome does (idea 959). Every
    /// other left click goes through to what is under it.
    var command = false
    let act: () -> Void

    func makeNSView(context: Context) -> NSView {
        Catch()
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? Catch)?.act = act
        (view as? Catch)?.command = command
    }

    final class Catch: NSView {
        var act: () -> Void = {}
        var command = false
        private var pressed = false

        /// Whether it takes this event: the middle button's, or with
        /// `command` a ⌘-click's.
        static func takes(_ event: NSEvent?, command: Bool) -> Bool {
            guard let event else {
                return false
            }
            switch event.type {
            case .otherMouseDown, .otherMouseUp:
                return event.buttonNumber == 2
            case .leftMouseDown, .leftMouseUp:
                return command && event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command
            default:
                return false
            }
        }

        /// Asked about every event that lands on the tab, the pointer moving
        /// over it included; the one being delivered is the one to judge by.
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard Catch.takes(NSApp.currentEvent, command: command) else {
                return nil
            }
            return super.hitTest(point)
        }

        override func otherMouseDown(with event: NSEvent) {
            pressed = true
        }

        /// On the release, not the press, and only if it is still over the
        /// tab: a middle button pressed by mistake can be taken back the way
        /// a click on the cross can, by moving off before letting go.
        override func otherMouseUp(with event: NSEvent) {
            guard pressed else {
                return
            }
            pressed = false
            if bounds.contains(convert(event.locationInWindow, from: nil)) {
                act()
            }
        }

        /// A ⌘-click, taken back the same way.
        override func mouseDown(with event: NSEvent) {
            guard command else {
                return super.mouseDown(with: event)
            }
            pressed = true
        }

        override func mouseUp(with event: NSEvent) {
            guard command else {
                return super.mouseUp(with: event)
            }
            otherMouseUp(with: event)
        }
    }
}

/// An almost-closed ring, turning — the same one the canvas app uses, small
/// enough to sit inside a tab without becoming the loudest thing in it.
///
/// Turned by Core Animation rather than SwiftUI. A SwiftUI animation that
/// never ends has the whole window's view tree laid out and redrawn every
/// frame for as long as it runs — a fifth of a core, all the while a page
/// in some tab behind was still loading. A layer's own animation is played
/// by the render server and costs this process nothing.
struct Ring: NSViewRepresentable {
    var size: CGFloat = 10

    func makeNSView(context: Context) -> RingView {
        RingView()
    }
    func updateNSView(_ view: RingView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RingView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }

    final class RingView: NSView {
        private let ring = CAShapeLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            ring.fillColor = nil
            ring.lineWidth = 1.4
            ring.lineCap = .round
            ring.strokeEnd = 0.78
            // Nothing but the turn moves: a new size or colour is there at
            // once, not eased into by Core Animation's own quarter second.
            ring.actions = ["bounds": NSNull(), "position": NSNull(), "path": NSNull(), "strokeColor": NSNull()]
            layer?.addSublayer(ring)
        }

        required init?(coder: NSCoder) {
            nil
        }

        /// Seen, never pressed: it sits in a tab, over the × while the page
        /// loads and in the middle of a tab down to its mark, and a real view
        /// would take the click meant for either.
        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func layout() {
            super.layout()
            let inset = ring.lineWidth / 2
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            ring.frame = bounds
            ring.path = CGPath(ellipseIn: bounds.insetBy(dx: inset, dy: inset), transform: nil)
            CATransaction.commit()
        }

        /// The colour is resolved against the window's appearance, so it is
        /// set again whenever that changes.
        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            effectiveAppearance.performAsCurrentDrawingAppearance {
                ring.strokeColor = Palette.NS.muted.withAlphaComponent(0.7).cgColor
            }
        }

        /// Turning only while it is in a window: a layer animation is dropped
        /// when the view leaves one, so it is added each time it arrives.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            viewDidChangeEffectiveAppearance()
            ring.removeAnimation(forKey: "turn")
            guard window != nil else {
                return
            }
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            // Clockwise, as the SwiftUI one turned: a layer's positive angle
            // is anticlockwise in a view that isn't flipped.
            turn.fromValue = 0
            turn.toValue = -2 * Double.pi
            turn.duration = 0.85
            turn.repeatCount = .infinity
            ring.add(turn, forKey: "turn")
        }
    }
}

/// The letter of a pinned tab, typed in the square itself.
///
/// A field of its own rather than SwiftUI's, for the same reason as the address
/// in a tab: the system paints selected text as a solid block of accent colour,
/// and over a thirty-point grey square that is the loudest thing on screen.
struct PinField: NSViewRepresentable {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab

    func makeCoordinator() -> Coordinator {
        Coordinator(browser: browser, tab: tab)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.alignment = .center
        field.font = .systemFont(ofSize: 12, weight: .medium)
        field.textColor = Palette.NS.ink
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.stringValue = tab.pin ?? ""
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.browser = browser
        coordinator.tab = tab
        if !coordinator.typing, field.stringValue != tab.pin ?? "" {
            field.stringValue = tab.pin ?? ""
        }
        guard !coordinator.claimed else {
            return
        }
        coordinator.claimed = true
        DispatchQueue.main.async {
            field.window?.makeFirstResponder(field)
            guard let editor = field.currentEditor() as? NSTextView else {
                return
            }
            editor.selectedTextAttributes = [
                .backgroundColor: NSColor(Palette.ink.opacity(0.12)),
                .foregroundColor: Palette.NS.ink,
            ]
            // The guessed letter arrives selected, so one keystroke replaces it
            // and doing nothing keeps it.
            editor.selectAll(nil)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var browser: Browser
        var tab: Tab
        var claimed = false
        var typing = false

        init(browser: Browser, tab: Tab) {
            self.browser = browser
            self.tab = tab
        }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else {
                return
            }
            typing = true
            browser.letter(field.stringValue, for: tab)
            // One character only, and shown as it will be worn.
            field.stringValue = tab.pin ?? ""
            typing = false
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy command: Selector
        ) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline(_:)),
                 #selector(NSResponder.cancelOperation(_:)),
                 #selector(NSResponder.insertTab(_:)):
                browser.endPinEdit()
                return true
            default:
                return false
            }
        }

        func controlTextDidEndEditing(_ note: Notification) {
            let browser = browser
            DispatchQueue.main.async { browser.endPinEdit() }
        }
    }
}
