import AppKit
import SwiftUI

/// The page area while Split View is on: the AppKit stage that holds the
/// pages (see PaneStage.swift), and over each page what SwiftUI draws there —
/// its cover, its trouble, the field, the find bar — placed from where the
/// stage says the pages are.
struct SplitStage: View {
    @ObservedObject var browser: Browser
    /// Told when the page of a space on its way in is to be drawn
    /// (Browser.aheadDrawn), along with its address and New Tab field.
    @ObservedObject var aheadDrawn: SwipeSide
    /// Each page's corners, as a card (see CardEdge).
    var corner: CGFloat = 0
    /// Their top two square, under the rows above the page inside the card
    /// (Toolbar).
    var squareTop = false
    /// The page lent to WebKit's full screen window, as the window has it:
    /// told with the rest of the chrome, in the same pass (see
    /// ContentView.immersing), never on the stage's own.
    var immersed: Tab.ID? = nil
    @ObservedObject private var drag = TabDrag.shared
    /// Where each page on screen is, as the stage last said.
    @State private var frames: [Tab.ID: CGRect] = [:]
    /// The page under the pointer, with two up.
    @State private var hovered: Tab.ID?
    /// The pointer is on a page's controls (SplitControls.swift): they stay
    /// up even where the stage no longer says it is over that page.
    @State private var onControls: Tab.ID?

    var body: some View {
        // The page of a space on its way in, already (Browser.pageAhead).
        let ahead = browser.pageAhead
        let split = ahead == nil ? browser.activeSplit : nil
        let shown: [Tab] = ahead.map { [$0] }
            ?? split.map { pair in pair.tabs.compactMap { id in browser.tabs.first { $0.id == id } } }
            ?? browser.active.map { [$0] } ?? []
        // Each page under a toolbar of its own (PaneToolbar).
        let head = browser.paneToolbarsShown && immersed == nil ? PaneToolbar.height : 0
        // The stage alone says how big it is; what is drawn over each page
        // follows the frames it reports and has no say. Laid out beside the
        // stage, a page's frame from a moment ago held the stage at that
        // width: back from a video's full screen, the pages kept the whole
        // window's width, the stage reported it again, and the window's
        // content, too wide, was centred in it — the column cut off at the
        // left and the pages past the right edge, for good.
        PaneStageView(
            tabs: shown, split: split, focused: ahead?.id ?? browser.activeID,
            commit: { id, sizes, across in browser.setSplitSizes(id, sizes, across: across) },
            focus: { tab in browser.focusPane(tab) },
            frames: { frames = $0 },
            action: { action in
                switch action {
                case .swap: browser.swapSplit()
                case .even: browser.evenSplit()
                case .separate: if let tab = browser.active { browser.detachSplit(tab) }
                case .closeBoth: browser.closeSplit()
                }
            },
            hover: { hovered = $0 },
            find: browser.finding && !browser.peekInFront ? browser : nil,
            accounts: browser.suggestionShown.map { (browser, $0) },
            pairing: browser.applePairing.map { (browser, $0) },
            corner: corner,
            squareTop: squareTop,
            paneHead: head,
            immersed: immersed,
            transparent: browser.homeBehindChrome || browser.pagesOnGlass
        )
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(shown) { tab in
                    let focused = browser.activeID == tab.id
                    if shown.count == 1, browser.prefs.liveReflow {
                        // Live reflow: one page fills the stage and follows
                        // its layout animation as the column slides, rather
                        // than taking the frames PaneStage reports a turn
                        // later with animation off — which snapped the New
                        // Tab page ahead of the column and left its ground
                        // showing between them.
                        PaneLayers(browser: browser, tab: tab, focused: focused, paired: false,
                                   width: frames[tab.id]?.width ?? 0,
                                   hovered: hovered == tab.id, corner: corner, squareTop: squareTop)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .transition(tab.isBlank ? .opacity : .identity)
                    } else if let frame = SplitStage.frame(for: tab.id, in: frames, shown: shown.count) {
                        // A closed split pane goes at once. A single New Tab
                        // fades out with its space, just as it came in.
                        let removal: AnyTransition = shown.count > 1 ? .identity : .opacity
                        PaneLayers(browser: browser, tab: tab, focused: focused, paired: shown.count > 1,
                                   width: frame.width, hovered: hovered == tab.id, corner: corner, squareTop: squareTop)
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                            // At the pages' own frames, never on a spring:
                            // sprung down to nothing as a tab closed or the
                            // field came up, they overshot below zero, and
                            // AppKit got views of negative size on every
                            // frame before the loop that quit Search (#2139).
                            .transaction { $0.animation = nil }
                            // Only opacity moves. Keep the frame and the
                            // AppKit views inside the animation-free subtree.
                            .transition(tab.isBlank ? .asymmetric(insertion: .opacity, removal: removal) : .identity)
                    }
                }
                // Each page's own toolbar, in the room the stage left above it.
                if head > 0 {
                    ForEach(shown) { tab in
                        if shown.count == 1, browser.prefs.liveReflow {
                            PaneToolbar(browser: browser, tab: tab, corner: corner, atTop: true)
                                .frame(height: head)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        } else if let frame = frames[tab.id] {
                            PaneToolbar(browser: browser, tab: tab, corner: corner, atTop: frame.minY - head < 1)
                                .frame(width: frame.width, height: head)
                                .offset(x: frame.minX, y: frame.minY - head)
                                .transaction { $0.animation = nil }
                        }
                    }
                }
                // Move, take out or close the page under the pointer, with
                // Settings › Keyboard & Mouse › Controls over a page in Split
                // View on. Not while a tab is carried over the pages, nor
                // with a toolbar on each page, which has its own close.
                if browser.prefs.splitControls, head == 0, split != nil, shown.count > 1, drag.preview == nil, drag.centre == nil {
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, tab in
                            if let frame = frames[tab.id], hovered == tab.id || onControls == tab.id {
                                SplitPaneControls(browser: browser, tab: tab, index: index, count: shown.count)
                                    .onHover { on in onControls = on ? tab.id : (onControls == tab.id ? nil : onControls) }
                                    .frame(width: frame.width)
                                    .padding(.top, 8)
                                    .offset(x: frame.minX, y: frame.minY)
                                    .transition(.opacity)
                            }
                        }
                    }
                    .animation(Motion.quick, value: hovered)
                }
                // Over a page it could split, before the hand is at an edge
                // or has stopped: where letting go would split it. Gone once
                // the split itself is shown.
                if drag.preview == nil, drag.centre == nil, let over = drag.over, over.browserID == ObjectIdentifier(browser),
                   let frame = over.whole == nil ? frames[over.targetID]
                    : shown.compactMap({ frames[$0.id] }).reduce(nil, { ($0 ?? $1).union($1) }) {
                    SplitDropHint(width: frame.width, height: frame.height, sides: over.whole)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                if drag.centre == ObjectIdentifier(browser) {
                    SplitCentreMark()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                if let preview = drag.preview, preview.browserID == ObjectIdentifier(browser) {
                    SplitDropPreview(preview: preview, tabs: browser.tabs,
                                     split: browser.tabs.first { $0.id == preview.targetID }.flatMap(browser.split(for:)),
                                     carried: browser.tabs.first { $0.id == preview.sourceID }.flatMap(browser.split(for:)))
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Motion.quick, value: drag.preview)
        .animation(Motion.quick, value: drag.centre)
        .animation(Motion.quick, value: drag.over)
    }

    /// Where a page's layers are drawn. The stage reports frames a turn of
    /// the run loop after a space's page is put ahead (PaneStage): for one
    /// page, the place already known is the same place, so keep it rather
    /// than leave the blank wall and the field undrawn for a frame.
    static func frame(for id: Tab.ID, in frames: [Tab.ID: CGRect], shown: Int) -> CGRect? {
        frames[id] ?? (shown == 1 && frames.count == 1 ? frames.values.first : nil)
    }
}

/// The whole workspace, rather than a new window, takes the carried tab.
struct SplitCentreMark: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        shape.strokeBorder(Color.black.opacity(0.35), lineWidth: 4)
            .overlay { shape.strokeBorder(Color.white.opacity(0.65), lineWidth: 3) }
            .overlay { shape.strokeBorder(Color.gray, lineWidth: 2) }
            .padding(6)
    }
}

/// A page's two sides while a tab is carried over it: the bands that split
/// it, as wide as TabDrag reads them, tinted with the accent colour and
/// outlined so they show on any page, white or dark, and the page shows
/// through. Over the middle, letting go splits nothing; this says so before
/// it happens. They were white at a third, which a white page swallowed.
struct SplitDropHint: View {
    let width: CGFloat
    /// The page's height: tall enough for two, its top and bottom stack a
    /// page there, as Arc's do, and are marked between the sides.
    var height: CGFloat = 0
    /// The sides marked: every one, or those a whole split takes.
    var sides: Set<TabDrag.Side>? = nil

    private func has(_ side: TabDrag.Side) -> Bool { sides?.contains(side) ?? true }

    var body: some View {
        HStack(spacing: 0) {
            if has(.left) { edge } else { Color.clear.frame(width: TabDrag.band(for: width)) }
            if TabDrag.stacks(height: height), has(.top) || has(.bottom) {
                VStack(spacing: 0) {
                    if has(.top) { stack }
                    Spacer(minLength: 0)
                    if has(.bottom) { stack }
                }
                .frame(maxWidth: .infinity)
            } else {
                Spacer(minLength: 0)
            }
            if has(.right) { edge } else { Color.clear.frame(width: TabDrag.band(for: width)) }
        }
    }

    private var edge: some View {
        SplitDropMark(emphasis: false) {
            Image(systemName: "rectangle.split.2x1")
                .font(.system(size: 15, weight: .medium))
        }
        .padding(6)
        .frame(width: TabDrag.band(for: width))
    }

    private var stack: some View {
        SplitDropMark(emphasis: false) {
            Image(systemName: "rectangle.split.1x2")
                .font(.system(size: 15, weight: .medium))
        }
        .padding(6)
        .frame(height: TabDrag.downBand(for: height))
    }
}

/// A place a carried tab would go, seen on any page: an accent tint, an
/// accent outline, and a thin dark and light rim around it that one or the
/// other of shows against whatever the page is. `emphasis`: where it will go,
/// not only where it could.
struct SplitDropMark<Label: View>: View {
    let emphasis: Bool
    @ViewBuilder let label: () -> Label

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        ZStack {
            shape.fill(Color.accentColor.opacity(emphasis ? 0.22 : 0.14))
            shape.strokeBorder(Color.black.opacity(0.28), lineWidth: emphasis ? 4.5 : 3.5)
            shape.strokeBorder(Color.white.opacity(0.7), lineWidth: emphasis ? 3.5 : 2.5)
            shape.strokeBorder(Color.accentColor.opacity(emphasis ? 1 : 0.85), lineWidth: emphasis ? 2.5 : 1.5)
            label()
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule(style: .continuous).fill(Palette.ground.opacity(0.85)))
        }
    }
}

extension EnvironmentValues {
    @Entry var blankPreview = false
}

struct BlankField: View {
    let browser: Browser
    let tab: Tab.ID
    // Read outside the transition. A preview still fading out on a quick
    // reversal must never make a second editor when the same tab lands.
    let preview: Bool

    var body: some View {
        ZStack {
            HomeGrid(browser: browser)
            Omnibox(browser: browser, over: false, fitted: true, tab: tab)
        }
        .environment(\.blankPreview, preview)
        .allowsHitTesting(!preview)
        .disabled(preview)
        .accessibilityHidden(preview)
    }
}

/// What is drawn over one page of the stage. Nothing here takes a click
/// meant for the page: where it draws nothing, the page is under the pointer.
private struct PaneLayers: View {
    @ObservedObject var browser: Browser
    @ObservedObject var tab: Tab
    let focused: Bool
    let paired: Bool
    let width: CGFloat
    var hovered = false
    /// The page's corners, for Search's own pages drawn here (see InternalPages.swift).
    var corner: CGFloat = 0
    var squareTop = false

    /// Whose page the other one is, said on the page itself: under the
    /// pointer, or all the time while the tabs are folded away and nothing
    /// else on screen says so.
    @ViewBuilder
    private var whose: some View {
        if paired, !focused, hovered || browser.folded, let host = tab.address?.host(), !tab.isBlank {
            Text(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Palette.ground, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                .padding(10)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    var body: some View {
        ZStack {
            // The page's own layers — its cover, the floating video's line,
            // its trouble, the history disc — without the page, which is
            // the stage's.
            Page(tab: tab, holdsPage: false, corner: corner, squareTop: squareTop, browser: browser)

            if focused, browser.fieldShowing {
                CursorGround()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
            }
            if tab.isBlank, focused || !paired, browser.windowBlankID == nil, !browser.fieldOverPeek {
                BlankField(browser: browser, tab: tab.id, preview: !focused)
            } else if focused, !tab.isBlank, !browser.fieldOnWindow, !browser.fieldOverPeek {
                Omnibox(browser: browser, over: true, fitted: true, tab: tab.id,
                        corner: corner, squareTop: squareTop)
            }

            // An empty page of a pair: the field, and the tabs already open,
            // to bring one in. Gone while something is typed, when the field's
            // own list is there.
            if paired, tab.isBlank {
                OpenTabsUntilTyped(typing: browser.typing, browser: browser, blank: tab)
            }

            // What this page asked, over this page alone.
            if let question = browser.paneQuestions.first(where: { $0.tab == tab.id }) {
                PaneQuestionCard(browser: browser, tab: tab, question: question, width: width)
                    .id(question.id)
                    .transition(.opacity)
            }
        }
        // Gone to another page: what the last one asked goes unanswered no
        // longer.
        .onChange(of: tab.committed) { _, _ in browser.dropQuestions(for: tab.id) }
        .animation(Motion.quick, value: browser.paneQuestions.map(\.id))
        .overlay {
            // Over the page the link is on, focused or not.
            if browser.prefs.showsLinks {
                // Beside the downloads tab at the window's edge, not under
                // it (DownloadFlight.swift).
                let room = browser.downloadsEdge ? DownloadFlight.edgeRoom : 0
                let right = browser.prefs.sidebar && browser.prefs.sidePosition == .right
                LinkBubble(status: browser.linkStatus, page: paired ? tab.built : nil,
                           leadingRoom: right ? 0 : room, trailingRoom: right ? room : 0)
            }
        }
        // The accounts under a sign-in box are the stage's (PaneStage.showAccounts):
        // drawn here, they were under the page. So is Apple Passwords' code card
        // (PaneStage.showPairing).
        .overlay(alignment: .topTrailing) { whose }
        // Developer Mode's bar, for a site in it, on this page alone
        // (DevMode.swift). With Split View on, which it is by default, every
        // page — one or two — is drawn on this stage, not on the single-page
        // stage in App.swift, so the bar has to be drawn here too.
        .overlay(alignment: .bottomTrailing) { DevBar(browser: browser, tab: tab) }
        .animation(Motion.quick, value: hovered)
        .background { SplitDropZone(browser: browser, tab: tab, kind: .stage) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.label.isEmpty ? "New Tab" : tab.label)
        .accessibilityHint(paired && !focused ? "Click to focus this page" : "")
        .accessibilityAction(named: "Focus page") {
            if paired { browser.focusPane(tab) }
        }
        .clipped()
    }
}

struct SplitDropPreview: View {
    let preview: TabDrag.Preview
    let tabs: [Tab]
    /// The split the page under the hand is in, which the carried tab
    /// joins: its pages are shown with the carried one among them.
    var split: TabSplit? = nil
    /// The split the carried tab is in, which comes with it whole.
    var carried: TabSplit? = nil

    private var carriedTitle: String {
        let label = tabs.first { $0.id == preview.sourceID }?.label ?? ""
        return label.isEmpty ? "New Tab" : label
    }

    /// Where the carried tab stands in for itself.
    private static let carriedID = UUID()

    /// The split as letting go would make it, as Browser.pair makes it: the
    /// carried page out of where it was, then on the side shown of the page
    /// under the hand. Of a page alone, two halves, or two one above the
    /// other.
    private var made: TabSplit {
        let target = preview.targetID
        if let carried, !carried.contains(target),
           let both = TabSplit.combine(split ?? TabSplit(tabs: [target]), carried, on: preview.side) {
            return both
        }
        var pair = split ?? TabSplit(tabs: [target])
        if let source = preview.sourceID, source != target, pair.contains(source), pair.tabs.count > 2 {
            pair.remove(source)
        } else if let source = preview.sourceID, source != target, pair.contains(source) {
            pair = TabSplit(tabs: [target])
        }
        if pair.tabs.count < 2 {
            let alone = [target]
            let both = preview.side.before ? [Self.carriedID] + alone : alone + [Self.carriedID]
            return TabSplit(tabs: both, axis: preview.side.across ? .horizontal : .vertical)
        }
        // Onto a split it isn't in: on the edge of the whole split.
        if let split, let source = preview.sourceID, !split.contains(source) {
            pair.insert(Self.carriedID, onWhole: preview.side)
            return pair
        }
        pair.insert(Self.carriedID, beside: target, on: preview.side)
        return pair
    }

    var body: some View {
        let made = self.made
        let label: (Tab.ID) -> String = { id in tabs.first { $0.id == id }?.label ?? "Page" }
        GeometryReader { geo in
            let laid = made.geometry(in: geo.size, gutter: 2)
            ZStack(alignment: .topLeading) {
                ForEach(Array(made.tabs.enumerated()), id: \.element) { index, id in
                    let frame = index < laid.pages.count ? laid.pages[index] : .zero
                    let proposed = id == Self.carriedID || (carried.map { $0.contains(id) && !$0.contains(preview.targetID) } ?? false)
                    half(title: id == Self.carriedID ? carriedTitle : label(id), proposed: proposed)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.ground.opacity(0.12))
    }

    private func half(title: String, proposed: Bool) -> some View {
        let name = Text(title.isEmpty ? "New Tab" : title)
            .font(.system(size: 13, weight: proposed ? .semibold : .regular))
            .lineLimit(1)
        return ZStack {
            if proposed {
                // Where the carried tab goes: tinted and outlined, on any page.
                SplitDropMark(emphasis: true) { name }
                    .padding(6)
            } else {
                // The page that stays: veiled, so the carried one stands out.
                Rectangle().fill(Palette.ground.opacity(0.55))
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.14), lineWidth: 1)
                    .padding(6)
                name.foregroundStyle(Palette.ink.opacity(0.55))
                    .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The tabs already open, on an empty page of a pair, until something is
/// typed: watching the field itself, so the pane isn't drawn again per key.
private struct OpenTabsUntilTyped: View {
    @ObservedObject var typing: FieldState
    let browser: Browser
    let blank: Tab

    var body: some View {
        if typing.typed.isEmpty {
            OpenTabs(browser: browser, blank: blank)
                .transition(.opacity)
        }
    }
}

/// The open tabs an empty page of a pair can take, most recently used
/// first. A click brings one in; the empty page goes.
private struct OpenTabs: View {
    @ObservedObject var browser: Browser
    let blank: Tab
    /// The list as it last stood while the blank page was in a pair. Kept
    /// while the pair comes apart, so the list goes as it was, not re-sorted.
    @State private var kept: [Tab.ID] = []

    private var candidates: [Tab] {
        let pair = browser.split(for: blank)
        return browser.tabs
            .filter { tab in
                tab.id != blank.id && pair?.contains(tab.id) != true && !tab.bench
                    && !tab.isBlank && tab.shy == blank.shy
            }
            .sorted { $0.touched > $1.touched }
            .prefix(6)
            .map { $0 }
    }

    /// The Home grid's height and a gap, when this side shows it (HomeGrid,
    /// drawn only on the side you're on).
    private var below: CGFloat {
        guard browser.activeID == blank.id else { return 0 }
        let grid = HomeGrid.height(browser)
        return grid > 0 ? grid + 20 : 0
    }

    var body: some View {
        let paired = browser.split(for: blank) != nil
        let live = candidates
        let list = paired || kept.isEmpty ? live
            : kept.compactMap { id in browser.tabs.first { $0.id == id } }
        GeometryReader { geo in
            if !list.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Or bring in an open tab")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)
                    ForEach(list) { tab in
                        OpenTabRow(tab: tab) { browser.fill(blank, with: tab) }
                    }
                }
                // As wide as the field, its rows' text under the field's.
                .padding(.horizontal, 12)
                .frame(width: Omnibox.width(in: geo.size.width), alignment: .leading)
                .frame(maxWidth: .infinity)
                // Under the field, which stands 60 points above the middle,
                // and under the Home grid when it stands there (#1381).
                .offset(y: geo.size.height / 2 + 10 + below)
            }
        }
        .onAppear { if paired { kept = live.map(\.id) } }
        .onChange(of: live.map(\.id)) { _, ids in if paired { kept = ids } }
    }
}

private struct OpenTabRow: View {
    @ObservedObject var tab: Tab
    let bring: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Mark(icon: tab.icon, letter: tab.monogram, size: 15)
                .frame(width: 15, height: 15)
            Text(tab.label.isEmpty ? "New Tab" : tab.label)
                .font(.system(size: 12.5))
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(hovering ? Palette.ink : Palette.ink.opacity(0.75))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.hover : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: bring)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Bring this tab into the split")
    }
}

/// alert(), confirm() or prompt() from a page of the pair, over that page
/// only: the page dims, the other one goes on working. Named for the site
/// that asks — the asking frame's own — and plain, so nothing on it passes
/// for Search's. It takes no keys by itself: typing meant for the other page
/// stays there, and a prompt's field gets the keys when it is clicked, which
/// also focuses the page. For its first half second it takes no click, so
/// one already on its way can't land on OK.
private struct PaneQuestionCard: View {
    @ObservedObject var browser: Browser
    let tab: Tab
    let question: PaneQuestion
    let width: CGFloat

    @State private var text = ""
    @State private var ready = false

    private var prompting: Bool { if case .prompt = question.kind { return true } else { return false } }

    var body: some View {
        ZStack(alignment: .top) {
            // The page under it, out of reach until it is answered.
            Rectangle()
                .fill(Palette.ground.opacity(0.62))
                .contentShape(Rectangle())
                .onTapGesture { browser.focusPane(tab) }
            VStack(alignment: .leading, spacing: 10) {
                Text(question.host.isEmpty ? "This page says" : question.host)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                ScrollView {
                    Text(question.message)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 200)
                .fixedSize(horizontal: false, vertical: true)
                if prompting {
                    TextField("", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13))
                        .onSubmit { if ready { answer(true) } }
                }
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if question.kind != .alert {
                        choice("Cancel", strong: false) { answer(false) }
                    }
                    choice("OK", strong: true) { answer(true) }
                }
                .padding(.top, 2)
            }
            .padding(18)
            .frame(width: min(380, max(0, width - 32)))
            .background(Palette.ground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 18, y: 6)
            .simultaneousGesture(TapGesture().onEnded { browser.focusPane(tab) })
            .padding(.top, 56)
        }
        .onAppear {
            if case .prompt(let given) = question.kind { text = given }
            let wait = max(0, 0.5 - Date().timeIntervalSince(question.asked))
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { ready = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(question.host.isEmpty ? "This page" : question.host) asks")
    }

    private func answer(_ ok: Bool) {
        browser.answer(question, ok: ok, text: prompting ? text : nil)
    }

    private func choice(_ title: String, strong: Bool, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title)
                .font(.system(size: 12.5, weight: strong ? .medium : .regular))
                .foregroundStyle(strong ? Palette.ground : Palette.ink)
                .padding(.horizontal, 14)
                .frame(height: 26)
                .background(strong ? Palette.ink : Palette.ink.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .opacity(ready ? 1 : 0.5)
    }
}
