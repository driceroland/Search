import SwiftUI

/// A split's one place in the row. In the column its pages are lines, one
/// under the other — two, three or four — joined by hairlines: halves side
/// by side in 232 points would cut most titles to a dozen letters. Asked for
/// (Preferences.splitsInOneLine), they share one line instead, side by side
/// as they are on the stage, each an even share of the column's width, each
/// with its own cross at its end while the pointer is on it. Across the top
/// they sit side by side, and the half under the pointer shows its cross at
/// its own end, making room for it as a tab does: one cross at a time, never
/// two next to each other. It had one cross at the end of the whole item,
/// laid over the right half's title, so the left half's cross was out on
/// the right page and the right one sat on its own words (#2108).
///
/// The page the keys go to wears the live grey, the same one that glides
/// from tab to tab, so it glides from one half to the other too.
///
/// The pair reads as one thing: a faint ground of its own under both halves
/// and an outline round them, with a fine line between the halves while
/// neither is lit. Two lit halves — the live one and the one under the
/// pointer — meet square where they touch, so the two greys join with no
/// notch between their corners.
struct SplitTabItem: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// Its pages, in order: two to four. Each half watches its own.
    let pages: [Tab]
    /// Across the top: the item's width. Nil in the column, which is as wide
    /// as the column.
    let width: CGFloat?
    /// One line's height in the column; the whole strip's across the top.
    let height: CGFloat
    let live: Bool
    var focusedID: Tab.ID? = nil
    /// Those minimized (TabSplit.hidden).
    var hidden: Set<Tab.ID> = []
    let interactive: Bool
    let pill: Namespace.ID

    @Environment(\.greys) private var greys
    /// The page under the pointer. Not private: a test starts it on a half.
    @State var hovered: Tab.ID? = nil
    /// Carried and about to come apart: the half that stays dims.
    @ObservedObject private var separation = PairSeparation.shared

    private var stacked: Bool { width == nil }
    /// In the column, its pages side by side on one line rather than a line
    /// each (Preferences.splitsInOneLine).
    private var oneLine: Bool { stacked && prefs.splitsInOneLine }
    /// Across the top, the outline is as tall as a tab's pill (28 points)
    /// rather than the strip, so a pair stands as high as the tabs beside it.
    private var inset: CGFloat { stacked ? 0 : max(0, (height - SplitTabHalf.pillHeight) / 2) }
    private var focused: Tab.ID? { live ? (focusedID ?? browser.activeID) : nil }

    var body: some View {
        Group {
            if oneLine {
                HStack(spacing: 0) {
                    ForEach(pages.indices, id: \.self) { index in
                        if index > 0 {
                            // A line between each two, gone while either is lit.
                            Rectangle()
                                .fill(greys.hairline)
                                .frame(width: 1)
                                .padding(.vertical, 7)
                                .opacity(lit(pages[index - 1]) || lit(pages[index]) ? 0 : 1)
                                .allowsHitTesting(false)
                        }
                        half(at: index)
                    }
                }
                .frame(height: height)
            } else if stacked {
                VStack(spacing: 0) {
                    ForEach(pages.indices, id: \.self) { index in
                        half(at: index)
                    }
                }
                .overlay(alignment: .top) {
                    // A line between each two, gone while either is lit.
                    ZStack(alignment: .top) {
                        ForEach(1..<max(1, pages.count), id: \.self) { index in
                            Rectangle()
                                .fill(greys.hairline)
                                .frame(height: 1)
                                .padding(.horizontal, 10)
                                .offset(y: CGFloat(index) * height - 0.5)
                                .opacity(lit(pages[index - 1]) || lit(pages[index]) ? 0 : 1)
                        }
                    }
                    .allowsHitTesting(false)
                }
            } else {
                HStack(spacing: 0) {
                    ForEach(pages.indices, id: \.self) { index in
                        if index > 0 {
                            Rectangle()
                                .fill(greys.hairline)
                                .frame(width: 1)
                                .padding(.vertical, inset + 6)
                        }
                        half(at: index)
                    }
                }
                .frame(width: width, height: height)
                // Only leaving the whole item clears the half: the line
                // between two halves is no half's, and must not blink the
                // cross away on the way from one to the other.
                .onHover { if !$0 { hovered = nil } }
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(greys.tile)
                .padding(.vertical, inset)
                .allowsHitTesting(false)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(greys.hairline, lineWidth: 1)
                .padding(.vertical, inset)
                .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Split tabs")
        .animation(Motion.quick, value: hovered)
    }

    /// A half wearing a grey: the live one, a selected one, the one under
    /// the pointer.
    private func lit(_ tab: Tab) -> Bool {
        focused == tab.id || hovered == tab.id || browser.selectedTabIDs.contains(tab.id)
    }

    /// The split's layout, when its pages are stacked as well as side by
    /// side: each line then shows where its page is (SplitMap). Pages side
    /// by side read in the column's order, as they always did.
    private var layout: TabSplit? {
        guard stacked, !oneLine, let pair = pages.first.flatMap(browser.split(for:)),
              !pair.isRow, pair.tabs == pages.map(\.id) else { return nil }
        return pair
    }

    private func half(at index: Int) -> some View {
        let tab = pages[index]
        let count = CGFloat(pages.count)
        return SplitTabHalf(
            browser: browser,
            prefs: prefs,
            tab: tab,
            nav: tab.nav,
            focused: focused == tab.id,
            stacked: stacked,
            first: index == 0,
            last: index == pages.count - 1,
            joinedBefore: index > 0 && lit(pages[index - 1]),
            joinedAfter: index < pages.count - 1 && lit(pages[index + 1]),
            height: height,
            titleRoom: width.map { ($0 - (count - 1)) / count - SplitTabHalf.fixed },
            interactive: interactive,
            pill: pill,
            hovered: $hovered,
            // Its button's room is made as the button sets off.
            minimized: hidden.contains(tab.id) || browser.isMinimizing(tab.id),
            maximizes: browser.wearsMaximize(tab, in: hidden),
            map: layout.map { ($0, index) }
        )
        .frame(maxWidth: .infinity, maxHeight: stacked ? height : .infinity)
        .opacity(staying(tab) ? 0.35 : 1)
        .animation(Motion.quick, value: separation.leaving)
    }

    /// The other pages of the one a carried split is letting go of.
    private func staying(_ tab: Tab) -> Bool {
        guard let leaving = separation.leaving, leaving != tab.id else { return false }
        return pages.contains { $0.id == leaving }
    }
}

private struct SplitTabHalf: View {
    /// A half's grey across the top: a tab's pill, 15 points of mark and 6
    /// above and below.
    static let pillHeight: CGFloat = 28
    /// A half's own parts across the top, end to end: its air at the left,
    /// the mark, the gap after it, its air at the right. Everything but the
    /// title.
    static let fixed: CGFloat = 9 + 13 + 5 + 4

    @Environment(\.greys) private var greys
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    @ObservedObject var nav: Navigation
    let focused: Bool
    let stacked: Bool
    /// The top half in the column, the left one across the top.
    let first: Bool
    /// The bottom one in the column, the right one across the top.
    let last: Bool
    /// The half before (above, left of) this one is lit too: the corners
    /// where the two touch are square, so the greys meet without a notch.
    let joinedBefore: Bool
    /// The half after it is lit too.
    let joinedAfter: Bool
    private var joined: Bool { joinedBefore || joinedAfter }
    let height: CGFloat
    /// Across the top, what the title gets; nil in the column.
    let titleRoom: CGFloat?
    /// Too narrow for three letters or so of a title (Metrics.tabTitleRoom):
    /// the mark alone, as a narrow tab has, never the mark and a lone "…".
    /// The maximize button takes its room from the title.
    private var narrow: Bool { titleRoom.map { $0 - (minimized ? 20 : 0) < Metrics.tabTitleRoom } ?? false }
    let interactive: Bool
    let pill: Namespace.ID
    @Binding var hovered: Tab.ID?
    /// Its page is off the stage, and the half has a button at its right
    /// end, once it has landed there, that brings it back, as a click
    /// anywhere on the half does. Too narrow for one, its mark is the button.
    var minimized = false
    var maximizes = false
    /// The split's layout and this page's place in it, to draw where it is.
    var map: (split: TabSplit, index: Int)? = nil
    @State private var selectedOnPress = false
    /// The page process's memory, in the title's place once the pointer has
    /// rested here (Settings › Tabs › Memory).
    @State private var memory: String?

    private var hovering: Bool { hovered == tab.id }
    private var title: String { tab.label.isEmpty ? "New Tab" : tab.label }
    private var playing: Bool { !nav.loading && (tab.noisy || tab.muted) }
    /// Never in a copy that takes no clicks (the map of every space's rows):
    /// a second field there takes the keys and ends the edit (see SideRow).
    private var editing: Bool { interactive && browser.editingTab == tab.id }
    /// Where the page is, said on the half you're on (Settings › Tabs › Show
    /// the address on the tab you're on).
    /// With room for the site's name beside its lock and port; else the
    /// title stands in for it. A warning is said however little room.
    private var rest: AtRest? {
        guard focused && !editing && !narrow, let said = AtRest.said(tab.restAddress, always: prefs.showsAddress) else { return nil }
        guard let titleRoom, !said.warns else { return said }
        return titleRoom - AtRestLine.besideName(said, size: 12) >= Metrics.tabTitleRoom ? said : nil
    }
    private var atRest: Bool { rest != nil }
    private var dim: Bool { prefs.dimsSleepingTabs && tab.looksAsleep && !focused && !hovering }

    private var laidOut: some View {
        row
            .padding(.leading, stacked ? 0 : 9)
            .padding(.trailing, stacked ? 7 : 4)
            .frame(height: stacked ? height : Self.pillHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { ground.animation(Motion.quick, value: stacked && focused).animation(Motion.quick, value: joined) }
            .frame(height: height)
            .contentShape(Rectangle())
    }

    private var handled: some View {
        laidOut
            .modifier(OneClick(double: false) {
                guard interactive, !stacked || !selectedOnPress, TabClick.flags.intersection([.command, .shift, .option]).isEmpty else { return }
                browser.clearTabSelection()
                if focused { browser.clickedTabOnScreen(tab, clicks: TabClick.clicks) }
                else { browser.focusPane(tab) }
            })
            .modifier(ModifiedTabClick(browser: browser, tab: tab, enabled: interactive && !editing))
            .overlay {
                if browser.selectedTabIDs.contains(tab.id) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if interactive { MiddleClick { browser.close(tab) } }
            }
            .onHover { over in
                if over { hovered = tab.id }
                // In the column each line is on its own; across the top the
                // item clears it, so a half keeps its cross till another takes it.
                else if stacked, hovered == tab.id { hovered = nil }
            }
            .contextMenu {
                if interactive { TabMenu(browser: browser, tab: tab, close: { browser.close(tab) }) }
            }
            .background {
                if interactive && browser.prefs.splitView {
                    SplitDropZone(browser: browser, tab: tab, kind: .strip)
                }
            }
            .overlay { if interactive && stacked && browser.prefs.dropsOntoTabs { MergeHint(browser: browser, tab: tab) } }
    }

    var body: some View {
        handled
            .accessibilityElement(children: editing ? .contain : .ignore)
            .accessibilityLabel(title)
            .accessibilityValue([focused ? "Focused page" : minimized ? "Minimized" : nil, editing ? nil : tab.pullRequestStatus?.label]
                .compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint(interactive ? (minimized ? "Click to bring this page back; right-click for tab actions"
                                              : "Click to focus this page; right-click for tab actions") : "")
            .accessibilityAction(named: minimized ? "Maximize tab" : "Focus page") { browser.focusPane(tab) }
            .accessibilityAction(named: "Close tab") { if interactive { browser.close(tab) } }
            .help(minimized ? "Maximize “\(title)”" : title)
            .tabMemoryTitle(tab, enabled: prefs.showsTabMemory && interactive && !editing && !narrow,
                            hovering: hovering, memory: $memory)
    }

    /// The grey's shape: round, but square on the side it shares with the
    /// other half while that one is lit too.
    private var shape: UnevenRoundedRectangle {
        let round: CGFloat = 9
        // Square where it meets a lit neighbour; round at the ends and
        // beside one that isn't.
        let before: CGFloat = !first && joinedBefore ? 0 : round
        let after: CGFloat = !last && joinedAfter ? 0 : round
        // One under the other in the column, unless its pages share a line
        // there (Preferences.splitsInOneLine); side by side across the top.
        let radii: RectangleCornerRadii = stacked && !prefs.splitsInOneLine
            ? .init(topLeading: before, bottomLeading: after, bottomTrailing: after, topTrailing: before)
            : .init(topLeading: before, bottomLeading: before, bottomTrailing: after, topTrailing: after)
        return UnevenRoundedRectangle(cornerRadii: radii, style: .continuous)
    }

    @ViewBuilder
    private var ground: some View {
        if focused {
            ZStack(alignment: .leading) {
                Rectangle().fill(greys.washOnTile)
                if prefs.showsReading, !narrow {
                    GeometryReader { geo in
                        ReadingFill(meter: tab.meter, width: geo.size.width)
                    }
                }
            }
            .clipShape(shape)
            .matchedGeometryEffect(id: "live", in: pill)
        } else if browser.selectedTabIDs.contains(tab.id) {
            shape.fill(greys.washOnTile)
        } else if hovering {
            shape.fill(greys.hoverOnTile)
        }
    }

    private var row: some View {
        HStack(spacing: stacked ? 8 : 5) {
            titleContent
                .padding(.leading, stacked ? 10 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: stacked ? height : 16)
                .contentShape(Rectangle())
                .modifier(TabPress(enabled: stacked && interactive && !editing && !browser.isPickedAmongOthers(tab), active: focused, selected: $selectedOnPress) {
                    browser.clearTabSelection()
                    browser.focusPane(tab)
                })
            if !editing {
                if interactive, let number = shortcutNumbers[tab.id] {
                    TabShortcutNumber(number: number)
                }
                if let map {
                    SplitMap(split: map.split, lit: map.index, live: focused)
                }
                status
                // In the column each line has its own cross at its own end,
                // one under the other. Across the top the half under the
                // pointer has its own, taking its place from the title, as a
                // tab's does (#2108).
                if interactive && stacked { closeButton }
                else if interactive && hovering && browser.editingTab == nil {
                    closeButton
                        .help(first ? "Close the left page" : last ? "Close the right page" : "Close this page")
                        .transition(.opacity)
                }
                // Last, as the minimize button is on the page's toolbar.
                if minimized && !narrow { maximizeButton }
            }
        }
    }

    /// Its room is there from the start, for the flight to land in.
    private var maximizeButton: some View {
        ZStack {
            if maximizes { MaximizeMark(size: 15) }
        }
        .frame(width: 15, height: 15)
        .animation(Motion.quick, value: maximizes)
        .background { if interactive { PaneSpot(spots: browser.paneSpots, kind: .mark, tab: tab.id) } }
        .overlay {
            CloseClick(armed: maximizes && interactive, tab: tab.id) {
                browser.clearTabSelection()
                browser.focusPane(tab)
            }
            .frame(width: 22, height: stacked ? height : Self.pillHeight)
        }
    }

    @ViewBuilder
    private var titleContent: some View {
        if editing {
            TabAddressField(browser: browser)
                .frame(height: 16)
        } else {
            HStack(spacing: stacked ? 8 : 5) {
                if prefs.glyph == .icons || !tab.isBlank || narrow {
                    ZStack {
                        if maximizes && narrow {
                            MaximizeMark(size: stacked ? 15 : 13)
                        } else {
                            Mark(icon: prefs.glyph == .icons ? tab.icon : nil, letter: tab.monogram, size: stacked ? 15 : 13, dim: tab.looksAsleep)
                                .modifier(SleepMoon(visible: interactive && tab.showsSleepMoon, size: stacked ? 11 : 10))
                                .transition(.opacity)
                        }
                    }
                    .frame(width: stacked ? 15 : 13, height: stacked ? 15 : 13)
                    .animation(Motion.quick, value: maximizes)
                    .background { if interactive && narrow { PaneSpot(spots: browser.paneSpots, kind: .mark, tab: tab.id) } }
                }
                if tab.shy {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 9))
                        .foregroundStyle(greys.muted)
                }
                if !narrow {
                    PopupSign(browser: browser, tab: tab)
                    TranslateSign(tab: tab)
                }
                // The page is asking something, over its half of the stage.
                if browser.paneQuestions.contains(where: { $0.tab == tab.id }) {
                    Circle()
                        .fill(greys.muted)
                        .frame(width: 5, height: 5)
                        .accessibilityLabel("Asking a question")
                }
                if !narrow {
                    TitleAtRest(label: title, rest: rest, shown: atRest, hovering: hovering,
                                size: stacked ? prefs.sideTitle : 12,
                                colour: focused || prefs.highContrastText ? Palette.ink : hovering ? Palette.ink.opacity(0.7) : greys.muted,
                                roomy: stacked, dim: dim, record: stacked ? nil : tab.id, memory: memory,
                                pullRequestStatus: tab.pullRequestStatus, badgeSpacing: stacked ? 8 : 5)
                }
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if playing {
            Speaker(tab: tab)
                .padding(.trailing, stacked && hovering ? 3 : 0)
        } else if nav.loading && !(stacked && hovering) {
            Ring(size: 10)
                .padding(.trailing, 3)
        }
    }

    /// A pinned pair's line wears the mark every pinned row does (RowCross):
    /// the minus that puts the pair down, or with Settings › Spaces & Pins ›
    /// A pinned row's cross deletes the pin, the cross that deletes it. It
    /// had the cross, which only put the pair down, whatever the setting
    /// said (idea 1559).
    private var closeButton: some View {
        let pinned = tab.pin != nil, deletes = pinned && prefs.pinCrossDeletes
        let shows = hovering && RowCross.shows(pinned: pinned, asleep: tab.asleep, deletes: prefs.pinCrossDeletes)
        return Image(systemName: RowCross.symbol(pinned: pinned, deletes: prefs.pinCrossDeletes))
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(greys.muted)
            .frame(width: 15, height: 15)
            .background(shows ? Palette.ink.opacity(0.07) : .clear, in: Circle())
            .opacity(shows ? 1 : 0)
            .overlay {
                CloseClick(armed: shows, tab: tab.id) { deletes ? browser.deletePin(tab) : browser.close(tab) }
                    .frame(width: 26, height: stacked ? height : Self.pillHeight)
            }
    }
}

/// A split's layout in small, its pages as cells, the one at `lit` filled:
/// on each line of a split whose pages are stacked, where that page is, as
/// the stage has it.
struct SplitMap: View {
    let split: TabSplit
    let lit: Int
    var live = false

    static let size = CGSize(width: 15, height: 11)

    var body: some View {
        let laid = split.geometry(in: Self.size, gutter: 1.5)
        ZStack(alignment: .topLeading) {
            ForEach(laid.pages.indices, id: \.self) { index in
                let frame = laid.pages[index]
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(index == lit ? Palette.ink.opacity(live ? 0.7 : 0.45) : Palette.ink.opacity(0.12))
                    .frame(width: max(0, frame.width), height: max(0, frame.height))
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}
