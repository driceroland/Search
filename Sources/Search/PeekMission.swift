import SwiftUI

/// How the Peeks spread comes in and goes away. The peeks themselves move
/// from their fan over the page out to the cards of the grid, a beat apart
/// on the window's own spring; they fly back together, faster than they
/// came, so the way back never waits on the last one. Reduce Motion puts
/// them in their places at once.
private enum PeekMissionMotion {
    /// Card `order`'s way in, the cards after the sixth setting off with it
    /// so a window full of peeks still lands inside a breath.
    static func enter(_ order: Int) -> Animation? {
        Motion.settle.map { $0.delay(Double(min(max(order, 0), 6)) * 0.022) }
    }

    /// The dim behind the peeks, slower than a hover and faster than a card.
    static var dim: Animation? {
        Motion.reduced ? nil : .easeOut(duration: 0.2)
    }

    /// The card faces and the labels arriving once the peeks are on their way.
    static var chrome: Animation? {
        Motion.reduced ? nil : .easeOut(duration: 0.16).delay(0.06)
    }

    /// Every peek leaves on the same quick curve, with no stagger.
    static var leave: Animation? {
        Motion.quick
    }

    /// How long the peeks take to leave before the grid is let go.
    static var leaveTime: Double {
        Motion.reduced ? 0 : 0.16
    }

    /// Close All Peeks: each card is drawn into the button at the top, a wave
    /// behind `order`'s card, shrinking and fading as it reaches it.
    static func vanish(_ order: Int) -> Animation? {
        guard !Motion.reduced else {
            return nil
        }
        return .timingCurve(0.77, 0, 0.175, 1, duration: 0.24)
            .delay(Double(min(max(order, 0), vanishSteps)) * vanishStagger)
    }

    static let vanishSteps = 8
    static let vanishStagger: Double = 0.012
    /// Until the last card has reached the Close All Peeks button.
    static var vanishTotal: Double {
        Motion.reduced ? 0 : 0.24 + Double(vanishSteps) * vanishStagger + 0.06
    }
}

/// Where the Close All Peeks button sits, for the cards to vanish into it.
private struct PeekMissionCloseAllFrame: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

/// The fan of a peek stack over the page: the size of a panel, and where each
/// page lies under the one in front. The Mission Control starts from these
/// same places, so the peeks themselves can move from one to the other.
private struct PeekStackGeometry {
    let pageRect: CGRect
    let pinch: CGFloat
    let fill: Bool
    let fillCorner: CGFloat

    var panelW: CGFloat {
        pageRect.width * 0.82
    }
    var panelH: CGFloat {
        pageRect.height * 0.86
    }
    var pageSize: CGSize {
        CGSize(width: max(1, panelW - 38), height: max(1, panelH))
    }
    var knobScale: CGFloat {
        1 + 0.04 * pinch
    }

    /// Where `depth` sits: the top one in the middle; each under it down and
    /// left, a little smaller, as PeekLayer always drew the stack.
    func transform(depth: Int) -> (center: CGPoint, scale: CGFloat, brightness: Double) {
        if fill {
            return (CGPoint(x: pageRect.midX, y: pageRect.midY), 1, 0)
        }
        let step = CGFloat(min(depth, 4))
        let offsetX = 21 - step * 15
        let offsetY = step * 15
        let scale = knobScale * (1 - step * 0.02)
        let center = CGPoint(x: pageRect.midX + offsetX - 19 * scale, y: pageRect.midY + offsetY)
        return (center, scale, -0.02 * Double(step))
    }

    /// The centre of the top panel's column of buttons, `height` tall.
    func knobsCenter(height: CGFloat) -> CGPoint {
        let scale = knobScale
        return CGPoint(
            x: pageRect.midX + 21 + (panelW / 2 - 14) * scale,
            y: pageRect.midY + (-panelH / 2 + height / 2) * scale
        )
    }
}

/// The grid the peeks move to: cards of one size fitted to the whole window,
/// grouped under the tab each stack was opened from and flowed into rows
/// across it. Card frames are in window coordinates; each live peek sits
/// inside its card's preview.
struct PeekMissionLayout {
    struct Slot {
        let preview: CGRect
        let order: Int
    }

    struct StackSlot: Identifiable {
        let owner: Tab
        let pages: [Tab] // top of the stack first, as the cards read
        let header: CGPoint // top-left of the tab's pill
        let headerWidth: CGFloat // the group's width, where a long title ends
        let cards: [CGRect] // one for each page
        var id: Tab.ID {
            owner.id
        }
    }

    static let cardPad: CGFloat = 8
    static let footerHeight: CGFloat = 32
    static let headerHeight: CGFloat = 26
    /// Room kept clear above and below the grid: the Back to peek button
    /// sits in the top one, and the scroll indicator runs beside the grid.
    static let topSpace: CGFloat = 64
    static let bottomSpace: CGFloat = 28

    let stacks: [StackSlot]
    let slots: [Tab.ID: Slot]
    let previewSize: CGSize
    /// How far the grid can scroll: zero while every card fits. Below the
    /// readable card width the grid keeps its cards legible and scrolls.
    let maxScroll: CGFloat

    init(stacks input: [PeekStack], size: CGSize, pageRatio: CGFloat) {
        let stacks = input.filter { !$0.pages.isEmpty }
        guard !stacks.isEmpty, size.width > 0, size.height > 0 else {
            self.stacks = []
            self.slots = [:]
            self.previewSize = .zero
            self.maxScroll = 0
            return
        }
        let marginX: CGFloat = 36
        let availW = max(1, size.width - marginX * 2)
        let availH = max(1, size.height - Self.topSpace - Self.bottomSpace)
        let gap: CGFloat = 16
        let headerGap: CGFloat = 10
        let stackGap: CGFloat = 28
        let rowGap: CGFloat = 22
        let maxCardW = min(300, availW)
        // Smaller than a card in the tab switcher is too small to read; past
        // this many peeks the grid scrolls instead of shrinking further.
        let minCardW = min(maxCardW, 176)

        struct Group {
            let cols: Int
            let width: CGFloat
            let height: CGFloat
        }

        struct Plan {
            let cardW: CGFloat
            let cardH: CGFloat
            let preview: CGSize
            let groups: [Group]
            let rows: [[Int]]
            let rowHeights: [CGFloat]
            let totalH: CGFloat
        }

        func makePlan(_ cardW: CGFloat) -> Plan {
            let previewW = max(1, cardW - Self.cardPad * 2)
            let previewH = previewW * pageRatio
            let cardH = Self.cardPad * 2 + previewH + 8 + Self.footerHeight
            let maxCols = max(1, Int((availW + gap) / (cardW + gap)))
            let groups: [Group] = stacks.map { stack in
                let count = stack.pages.count
                let cols = min(count, maxCols)
                let rows = Int(ceil(Double(count) / Double(cols)))
                return Group(
                    cols: cols,
                    width: CGFloat(cols) * cardW + CGFloat(cols - 1) * gap,
                    height: Self.headerHeight + headerGap + CGFloat(rows) * cardH + CGFloat(rows - 1) * gap
                )
            }
            // Groups flow left to right and wrap into rows, so a few stacks
            // of one peek sit side by side instead of down one column.
            var rows: [[Int]] = []
            var row: [Int] = []
            var rowW: CGFloat = 0
            for (index, group) in groups.enumerated() {
                let needed = row.isEmpty ? group.width : rowW + stackGap + group.width
                if !row.isEmpty, needed > availW {
                    rows.append(row)
                    row = [index]
                    rowW = group.width
                } else {
                    row.append(index)
                    rowW = needed
                }
            }
            if !row.isEmpty {
                rows.append(row)
            }
            let rowHeights = rows.map { indices in
                indices.map { groups[$0].height }.max() ?? 0
            }
            let totalH = rowHeights.reduce(0, +) + CGFloat(max(0, rows.count - 1)) * rowGap
            return Plan(
                cardW: cardW,
                cardH: cardH,
                preview: CGSize(width: previewW, height: previewH),
                groups: groups,
                rows: rows,
                rowHeights: rowHeights,
                totalH: totalH
            )
        }

        // The widest cards that fit both across and down: more peeks mean
        // smaller cards, down to the readable floor; past that the grid
        // keeps its smallest cards and scrolls.
        var low = minCardW
        var high = maxCardW
        var chosen = makePlan(low)
        if makePlan(high).totalH <= availH {
            chosen = makePlan(high)
        } else {
            for _ in 0..<18 {
                let mid = (low + high) / 2
                let plan = makePlan(mid)
                if plan.totalH <= availH {
                    chosen = plan
                    low = mid
                } else {
                    high = mid
                }
            }
        }

        let scrolls = chosen.totalH > availH
        var built: [StackSlot] = []
        var slots: [Tab.ID: Slot] = [:]
        let y = scrolls ? Self.topSpace : Self.topSpace + (availH - chosen.totalH) / 2
        var rowY = y
        var order = 0
        for (rowIndex, indices) in chosen.rows.enumerated() {
            let widths = indices.map { chosen.groups[$0].width }
            let rowWidth = widths.reduce(0, +) + CGFloat(max(0, widths.count - 1)) * stackGap
            var x = (size.width - rowWidth) / 2
            for (place, stackIndex) in indices.enumerated() {
                let stack = stacks[stackIndex]
                let group = chosen.groups[stackIndex]
                let pages = Array(stack.pages.reversed())
                var cards: [CGRect] = []
                for (index, page) in pages.enumerated() {
                    let col = index % group.cols
                    let row = index / group.cols
                    let card = CGRect(
                        x: x + CGFloat(col) * (chosen.cardW + gap),
                        y: rowY + Self.headerHeight + headerGap + CGFloat(row) * (chosen.cardH + gap),
                        width: chosen.cardW,
                        height: chosen.cardH
                    )
                    cards.append(card)
                    let preview = CGRect(
                        x: card.minX + Self.cardPad,
                        y: card.minY + Self.cardPad,
                        width: chosen.preview.width,
                        height: chosen.preview.height
                    )
                    slots[page.id] = Slot(preview: preview, order: order)
                    order += 1
                }
                built.append(StackSlot(
                    owner: stack.owner,
                    pages: pages,
                    header: CGPoint(x: x, y: rowY),
                    headerWidth: group.width,
                    cards: cards
                ))
                x += widths[place] + stackGap
            }
            rowY += chosen.rowHeights[rowIndex] + rowGap
        }
        self.stacks = built
        self.slots = slots
        self.previewSize = chosen.preview
        self.maxScroll = scrolls ? max(0, Self.topSpace + chosen.totalH + Self.bottomSpace - size.height) : 0
    }
}

/// One peek taking part in the layer: its tab, where it sits in the fan, and
/// its place in the grid. Parked peeks are mounted only while the Mission
/// Control is up, and come in from a little small as the front stack flies out.
private struct PeekItem: Identifiable {
    let tab: Tab
    let depth: Int
    let stackOrder: Int
    let isTop: Bool
    let isParked: Bool
    let order: Int
    var id: Tab.ID {
        tab.id
    }
}

/// The peek over the page: the stack in front over the page's part of the
/// window, and the Mission Control every peek in the window, from the button
/// beside the peek. The cards are the peek pages themselves, live, moved and
/// scaled from their places in the fan into the grid and back. A Back to peek
/// button sits at the top of the window; a click anywhere beside the cards,
/// Escape or ⌘W does the same.
struct PeekLayer: View {
    @ObservedObject var browser: Browser
    /// What the window's own chrome takes around the page: the fan lives in
    /// what is left, the Mission Control across the whole window.
    var pageInsets = EdgeInsets()
    @State private var missionMounted = false
    @State private var entered = false
    @State private var closeTicket = 0
    @State private var hovered: Tab.ID?
    @State private var scrollOffset: CGFloat = 0
    @State private var closingAll = false
    @State private var closeAllTicket = 0
    @State private var closeAllFrame: CGRect = .zero
    @State private var vanishPoint: CGPoint = .zero

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let pageRect = CGRect(
                x: pageInsets.leading,
                y: pageInsets.top,
                width: max(1, size.width - pageInsets.leading - pageInsets.trailing),
                height: max(1, size.height - pageInsets.top - pageInsets.bottom)
            )
            let fill = browser.peekFill
            let stack = PeekStackGeometry(
                pageRect: pageRect,
                pinch: browser.peekPinch,
                fill: fill,
                fillCorner: browser.asCards ? Metrics.cardRadius : 0
            )
            let stacks = (missionMounted || browser.peekMission) ? browser.peekStacks : []
            let ratio = stack.pageSize.height / max(stack.pageSize.width, 1)
            let layout = PeekMissionLayout(stacks: stacks, size: size, pageRatio: ratio)
            let scroll = min(max(scrollOffset, 0), layout.maxScroll)
            let front = browser.peekBelow + [browser.peekTab].compactMap { $0 }
            let showPages = browser.peekInFront || missionMounted
            let items = liveItems(front: front, stacks: stacks, layout: layout, show: showPages)
            ZStack(alignment: .topLeading) {
                dim(pageRect: pageRect, size: size)
                    .zIndex(0)
                if missionMounted {
                    PeekMissionChrome(
                        browser: browser,
                        layout: layout,
                        hovered: hovered,
                        scroll: scroll,
                        closingAll: closingAll,
                        vanishPoint: vanishPoint
                    )
                    .opacity(entered ? 1 : 0)
                    .animation(entered ? PeekMissionMotion.chrome : PeekMissionMotion.leave, value: entered)
                    .zIndex(1)
                }
                ForEach(items) { item in
                    livePage(
                        item,
                        stack: stack,
                        layout: layout,
                        fill: fill,
                        scroll: scroll,
                        closingAll: closingAll,
                        vanishPoint: vanishPoint
                    )
                }
                if missionMounted {
                    PeekMissionControls(
                        browser: browser,
                        layout: layout,
                        hovered: $hovered,
                        entered: entered,
                        scroll: scroll,
                        closingAll: closingAll,
                        vanishPoint: vanishPoint
                    )
                    .zIndex(10)
                    HStack(spacing: 8) {
                        PeekMissionBack(browser: browser)
                            .opacity(closingAll ? 0 : 1)
                            .allowsHitTesting(!closingAll)
                            .animation(PeekMissionMotion.leave, value: closingAll)
                        PeekMissionCloseAll(closingAll: closingAll, action: { closeAllAnimated(in: size) })
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 14)
                    .opacity(entered ? 1 : 0)
                    .allowsHitTesting(entered)
                    .animation(entered ? PeekMissionMotion.chrome : PeekMissionMotion.leave, value: entered)
                    .zIndex(11)
                    if layout.maxScroll > 0 {
                        scrollIndicator(size: size, layout: layout, scroll: scroll)
                            .opacity(entered && !closingAll ? 1 : 0)
                            .animation(entered ? PeekMissionMotion.chrome : PeekMissionMotion.leave, value: entered)
                            .animation(PeekMissionMotion.leave, value: closingAll)
                            .zIndex(9)
                    }
                    if let window = browser.window, layout.maxScroll > 0, !closingAll {
                        PeekMissionWheel(
                            offset: $scrollOffset,
                            limit: layout.maxScroll,
                            windowNumber: window.windowNumber
                        )
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .zIndex(20)
                    }
                }
                if showPages, browser.peekInFront, browser.peekTab != nil, !fill {
                    knobs(stack: stack)
                        .zIndex(12)
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "peekMission")
            .onPreferenceChange(PeekMissionCloseAllFrame.self) { frame in
                if !closingAll, frame != .zero, closeAllFrame != frame {
                    closeAllFrame = frame
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            if browser.peekMission {
                missionOpen()
            }
        }
        .onChange(of: browser.peekMission) { _, open in
            if open {
                missionOpen()
            } else {
                missionClose()
            }
        }
        .onDisappear { closeTicket += 1 }
    }

    /// The dim over the page, or over the whole window with the peeks out.
    @ViewBuilder
    private func dim(pageRect: CGRect, size: CGSize) -> some View {
        if browser.peekInFront || missionMounted || browser.peekMission {
            let mission = browser.peekMission
            let target = mission ? CGRect(origin: .zero, size: size) : pageRect
            let opacity: Double = mission ? 0.32 : (browser.peekInFront ? 0.22 : 0)
            Color.black.opacity(opacity)
                .contentShape(Rectangle())
                .onTapGesture {
                    if browser.peekMission {
                        if !closingAll {
                            browser.closePeekMission()
                        }
                    } else {
                        browser.dismissPeek()
                    }
                }
                .frame(width: max(0, target.width), height: max(0, target.height))
                .position(x: target.midX, y: target.midY)
                .allowsHitTesting(mission || browser.peekInFront)
                .animation(mission ? PeekMissionMotion.dim : PeekMissionMotion.leave, value: browser.peekMission)
        }
    }

    private func liveItems(front: [Tab], stacks: [PeekStack], layout: PeekMissionLayout, show: Bool) -> [PeekItem] {
        guard show else {
            return []
        }
        var items: [PeekItem] = []
        for (index, tab) in front.enumerated() {
            let depth = front.count - 1 - index
            items.append(PeekItem(
                tab: tab,
                depth: depth,
                stackOrder: index,
                isTop: depth == 0,
                isParked: false,
                order: layout.slots[tab.id]?.order ?? index
            ))
        }
        guard missionMounted else {
            return items
        }
        let frontOwner = browser.peekFrom
        let frontIDs = Set(front.map(\.id))
        for stack in stacks where stack.owner.id != frontOwner {
            for (index, tab) in stack.pages.enumerated() where !frontIDs.contains(tab.id) {
                let order = layout.slots[tab.id]?.order ?? items.count
                items.append(PeekItem(
                    tab: tab,
                    depth: 0,
                    stackOrder: -1,
                    isTop: false,
                    isParked: true,
                    order: order
                ))
            }
        }
        return items
    }

    /// A peek page itself, either in the fan or scaled into its card.
    private func livePage(
        _ item: PeekItem,
        stack: PeekStackGeometry,
        layout: PeekMissionLayout,
        fill: Bool,
        scroll: CGFloat,
        closingAll: Bool,
        vanishPoint: CGPoint
    ) -> some View {
        let tab = item.tab
        let mission = item.isParked || browser.peekMission
        let useFill = !mission && fill
        let slot = layout.slots[tab.id]
        let missionScale: CGFloat = {
            guard let slot, stack.pageSize.width > 0 else {
                return 1
            }
            return slot.preview.width / stack.pageSize.width
        }()
        let placement: (center: CGPoint, scale: CGFloat, brightness: Double)
        if closingAll, slot != nil {
            placement = (vanishPoint, missionScale * 0.05, 0)
        } else if mission, let slot {
            let reveal: CGFloat = item.isParked ? (entered ? 1 : 0.92) : 1
            placement = (
                CGPoint(x: slot.preview.midX, y: slot.preview.midY - scroll),
                missionScale * reveal,
                0
            )
        } else {
            placement = stack.transform(depth: item.depth)
        }
        let baseSize = useFill ? stack.pageRect.size : stack.pageSize
        let corner: CGFloat
        if mission {
            corner = 7 / max(missionScale, 0.05)
        } else if useFill {
            corner = stack.fillCorner
        } else {
            corner = 12
        }
        let border: CGFloat = mission ? max(0.8, 1 / max(missionScale, 0.05)) : 1
        let shadowOpacity: Double = mission ? 0 : 0.25
        let opacity: Double = closingAll ? 0 : (item.isParked ? (entered ? 1 : 0) : 1)
        let interactive = !mission && item.isTop && browser.peekInFront
        return PeekLivePage(
            tab: tab,
            baseSize: baseSize,
            corner: corner,
            border: border,
            shadowOpacity: shadowOpacity,
            brightness: placement.brightness,
            scale: placement.scale,
            opacity: opacity,
            center: placement.center,
            // Above the card faces (1); parked peeks under the
            // front stack's own pages (3 and up), never under
            // the ground that would hide them.
            zIndex: item.isParked ? 2 : 3 + Double(item.stackOrder),
            interactive: interactive,
            peekMission: browser.peekMission,
            entered: entered,
            closingAll: closingAll,
            isParked: item.isParked,
            order: item.order
        )
    }

    @ViewBuilder
    private func knobs(stack: PeekStackGeometry) -> some View {
        let count = 2 + (browser.prefs.splitView ? 1 : 0) + (browser.prefs.peekMissionControl ? 1 : 0)
        let height = CGFloat(count) * 28 + CGFloat(count - 1) * 8
        let center = stack.knobsCenter(height: height)
        PeekStackKnobs(browser: browser)
            .scaleEffect(stack.knobScale)
            .position(x: center.x, y: center.y)
            .opacity(browser.peekMission || missionMounted ? 0 : 1)
            .allowsHitTesting(!browser.peekMission && !missionMounted)
            .animation(Motion.quick, value: missionMounted)
            .animation(Motion.quick, value: browser.peekMission)
    }

    /// The thin bar beside an overflowing grid, showing how much is below.
    private func scrollIndicator(size: CGSize, layout: PeekMissionLayout, scroll: CGFloat) -> some View {
        let track = max(1, size.height - PeekMissionLayout.topSpace - PeekMissionLayout.bottomSpace)
        let thumb = max(32, track * track / max(track + layout.maxScroll, 1))
        let travel = max(0, track - thumb)
        let progress = layout.maxScroll > 0 ? min(1, max(0, scroll / layout.maxScroll)) : 0
        return Capsule()
            .fill(Palette.muted.opacity(0.35))
            .frame(width: 4, height: thumb)
            .position(
                x: size.width - 14,
                y: PeekMissionLayout.topSpace + thumb / 2 + travel * progress
            )
            .allowsHitTesting(false)
    }

    /// Close All Peeks: every card is drawn into the button at the top, in a
    /// short wave, and once the last has gone the peeks are closed together.
    /// Reduce animations closes them at once.
    private func closeAllAnimated(in size: CGSize) {
        guard !closingAll else {
            return
        }
        guard !Motion.reduced else {
            browser.closeAllPeeks()
            return
        }
        // Keep the bin's place for the whole flight: the button squashes,
        // and re-measuring it mid-flight would move every card's target.
        vanishPoint = closeAllFrame == .zero
            ? CGPoint(x: size.width / 2 + 70, y: 30)
            : CGPoint(x: closeAllFrame.midX, y: closeAllFrame.midY)
        closeAllTicket += 1
        let ticket = closeAllTicket
        closingAll = true
        DispatchQueue.main.asyncAfter(deadline: .now() + PeekMissionMotion.vanishTotal) {
            guard closingAll, closeAllTicket == ticket else {
                return
            }
            // `closingAll` stays true until the next Mission Control: flipping
            // it back before the pages are gone would show them for a frame.
            browser.closeAllPeeks()
        }
    }

    /// Laid out: the peeks move out to the grid from where they were, and
    /// parked ones come in a little smaller; the cards and labels arrive once
    /// they are on their way. Opened again while leaving, they turn back from
    /// where they are.
    private func missionOpen() {
        closeTicket += 1
        guard !missionMounted else {
            if closingAll {
                closeAllTicket += 1
                closingAll = false
                vanishPoint = .zero
            }
            entered = true
            return
        }
        closeAllTicket += 1
        closingAll = false
        vanishPoint = .zero
        scrollOffset = 0
        entered = false
        missionMounted = true
        guard !Motion.reduced else {
            entered = true
            return
        }
        DispatchQueue.main.async {
            guard browser.peekMission, missionMounted else {
                return
            }
            entered = true
        }
    }

    /// Put away: the peeks fly back to their fan together, faster than they
    /// came, and only then are the parked ones and the card faces let go.
    private func missionClose() {
        closeTicket += 1
        hovered = nil
        guard missionMounted else {
            return
        }
        entered = false
        guard !Motion.reduced else {
            missionMounted = false
            return
        }
        let ticket = closeTicket
        DispatchQueue.main.asyncAfter(deadline: .now() + PeekMissionMotion.leaveTime) {
            guard !browser.peekMission, closeTicket == ticket else {
                return
            }
            missionMounted = false
            entered = false
        }
    }
}

/// One live peek page, in the fan or scaled into its card. A view of its own
/// so it follows its own tab: the skeleton goes when the page paints, a
/// failure offers Try again, and the page is there as it loads.
private struct PeekLivePage: View {
    @ObservedObject var tab: Tab
    let baseSize: CGSize
    let corner: CGFloat
    let border: CGFloat
    let shadowOpacity: Double
    let brightness: Double
    let scale: CGFloat
    let opacity: Double
    let center: CGPoint
    let zIndex: Double
    let interactive: Bool
    let peekMission: Bool
    let entered: Bool
    let closingAll: Bool
    let isParked: Bool
    let order: Int

    var body: some View {
        let missionAnimation: Animation? = isParked
            ? nil
            : (peekMission ? PeekMissionMotion.enter(order) : PeekMissionMotion.leave)
        let enteredAnimation: Animation? = isParked
            ? (entered ? PeekMissionMotion.enter(order) : PeekMissionMotion.leave)
            : nil
        let closingAnimation: Animation? = closingAll ? PeekMissionMotion.vanish(order) : nil
        Page(tab: tab)
            .background(Palette.ground)
            .overlay {
                if !tab.painted && tab.failure == nil {
                    PeekSkeleton().transition(.opacity.animation(Motion.quick))
                }
                if let failure = tab.failure {
                    Trouble(
                        message: failure,
                        address: tab.failedAt ?? tab.address,
                        back: tab.canGoBack ? { tab.back() } : nil
                    ) { tab.reload() }
                        .transition(.opacity)
                }
            }
            .animation(Motion.quick, value: tab.failure)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: border)
            )
            .shadow(color: .black.opacity(shadowOpacity), radius: 30, y: 10)
            .frame(width: max(1, baseSize.width), height: max(1, baseSize.height))
            .brightness(brightness)
            .scaleEffect(scale)
            .opacity(opacity)
            .position(x: center.x, y: center.y)
            .zIndex(zIndex)
            .allowsHitTesting(interactive)
            .animation(missionAnimation, value: peekMission)
            .animation(enteredAnimation, value: entered)
            .animation(closingAnimation, value: closingAll)
    }
}

/// The card faces and the tab labels under the live peeks.
private struct PeekMissionChrome: View {
    @ObservedObject var browser: Browser
    let layout: PeekMissionLayout
    let hovered: Tab.ID?
    let scroll: CGFloat
    let closingAll: Bool
    let vanishPoint: CGPoint

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.stacks) { stack in
                let firstOrder = stack.pages.first.flatMap { layout.slots[$0.id]?.order } ?? 0
                let headerCenter = CGPoint(
                    x: stack.header.x + min(stack.headerWidth, 220) / 2,
                    y: stack.header.y + PeekMissionLayout.headerHeight / 2 - scroll
                )
                PeekMissionHeader(owner: stack.owner, count: stack.pages.count, maxWidth: stack.headerWidth)
                    .scaleEffect(closingAll ? 0.35 : 1)
                    .opacity(closingAll ? 0 : 1)
                    .offset(
                        x: stack.header.x + (closingAll ? vanishPoint.x - headerCenter.x : 0),
                        y: stack.header.y - scroll + (closingAll ? vanishPoint.y - headerCenter.y : 0)
                    )
                    .animation(closingAll ? PeekMissionMotion.vanish(firstOrder) : nil, value: closingAll)
                ForEach(Array(stack.pages.enumerated()), id: \.element.id) { index, page in
                    if index < stack.cards.count {
                        let card = stack.cards[index]
                        let order = layout.slots[page.id]?.order ?? index
                        let center = CGPoint(x: card.midX, y: card.midY - scroll)
                        PeekMissionCardFace(
                            page: page,
                            width: card.width,
                            height: card.height,
                            preview: layout.previewSize,
                            hovered: hovered == page.id
                        )
                        .scaleEffect(closingAll ? 0.05 : 1)
                        .opacity(closingAll ? 0 : 1)
                        .offset(
                            x: card.minX + (closingAll ? vanishPoint.x - center.x : 0),
                            y: card.minY - scroll + (closingAll ? vanishPoint.y - center.y : 0)
                        )
                        .animation(closingAll ? PeekMissionMotion.vanish(order) : nil, value: closingAll)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

private struct PeekMissionHeader: View {
    @ObservedObject var owner: Tab
    let count: Int
    let maxWidth: CGFloat

    var body: some View {
        HStack(spacing: 7) {
            Mark(icon: owner.icon, letter: owner.monogram, size: 16)
            Text(owner.label)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Text("\(count) \(count == 1 ? "peek" : "peeks")")
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Palette.ground, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
        .frame(maxWidth: maxWidth, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The ground, border and footer around a live peek in the grid.
private struct PeekMissionCardFace: View {
    @ObservedObject var page: Tab
    let width: CGFloat
    let height: CGFloat
    let preview: CGSize
    let hovered: Bool

    private var host: String? {
        guard let host = page.address?.host()?.replacingOccurrences(of: "www.", with: ""),
              !host.isEmpty else {
            return nil
        }
        return host.lowercased() == page.label.lowercased() ? nil : host
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .frame(width: preview.width, height: preview.height)
            HStack(alignment: .top, spacing: 7) {
                Mark(icon: page.icon, letter: page.monogram, size: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(page.label)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if let host {
                        Text(host)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(1)
                    }
                }
                if page.muted {
                    Image(systemName: "speaker.slash.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Palette.muted)
                }
            }
            .frame(height: PeekMissionLayout.footerHeight, alignment: .topLeading)
        }
        .padding(PeekMissionLayout.cardPad)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(hovered ? Palette.ink.opacity(0.28) : Palette.hairline, lineWidth: 1)
        )
        .shadow(
            color: .black.opacity(hovered ? 0.30 : 0.22),
            radius: hovered ? 22 : 16,
            y: hovered ? 10 : 7
        )
        .animation(Motion.quick, value: hovered)
        .accessibilityHidden(true)
    }
}

/// The buttons over each live peek in the grid: the whole card picks it, and
/// its × closes just that peek. Only the buttons are here; the pages and card
/// faces are layers of their own.
private struct PeekMissionControls: View {
    @ObservedObject var browser: Browser
    let layout: PeekMissionLayout
    @Binding var hovered: Tab.ID?
    let entered: Bool
    let scroll: CGFloat
    let closingAll: Bool
    let vanishPoint: CGPoint

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.stacks) { stack in
                ForEach(Array(stack.pages.enumerated()), id: \.element.id) { index, page in
                    if index < stack.cards.count {
                        let card = stack.cards[index]
                        let order = layout.slots[page.id]?.order ?? index
                        let center = CGPoint(x: card.midX, y: card.midY - scroll)
                        let target = closingAll ? vanishPoint : center
                        cardControls(page, card: card)
                            .scaleEffect(closingAll ? 0.05 : 1)
                            .opacity(closingAll ? 0 : 1)
                            .position(x: target.x, y: target.y)
                            .animation(closingAll ? PeekMissionMotion.vanish(order) : nil, value: closingAll)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(entered && !closingAll)
    }

    private func cardControls(_ page: Tab, card: CGRect) -> some View {
        ZStack(alignment: .topTrailing) {
            Button { browser.bringPeekToFront(page) } label: {
                Color.clear
                    .frame(width: card.width, height: card.height)
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PeekMissionPress(pressed: 0.98))
            .accessibilityLabel("Bring \(page.label) to the front")
            .accessibilityValue(page === browser.peekTab ? "In front" : "")

            Button { browser.removePeekPage(page) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 20, height: 20)
                    .background(Palette.ground, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
            }
            .buttonStyle(PeekMissionPress(pressed: 0.9))
            .help("Close this peek")
            .accessibilityLabel("Close \(page.label)")
            .padding(14)
            .scaleEffect(hovered == page.id ? 1 : 0.85)
            .opacity(hovered == page.id ? 1 : 0)
            .allowsHitTesting(hovered == page.id)
        }
        .frame(width: card.width, height: card.height)
        .overlay(alignment: .topLeading) {
            if page === browser.peekTab {
                Text("In front")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Palette.ground.opacity(0.94), in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                    .padding(14)
                    .opacity(entered ? 1 : 0)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { inside in
            if inside {
                if hovered != page.id {
                    hovered = page.id
                }
            } else if hovered == page.id {
                hovered = nil
            }
        }
        .animation(Motion.quick, value: hovered)
    }
}

/// The way back to the stacked peek from the Mission Control, at the top of
/// the window. Clicking anywhere beside the cards does the same, as do Escape
/// and ⌘W; this is the visible one.
private struct PeekMissionBack: View {
    @ObservedObject var browser: Browser
    @State private var hovering = false

    var body: some View {
        Button { browser.closePeekMission() } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .semibold))
                Text("Back to peek")
                    .font(.system(size: 12.5, weight: .medium))
                Text("esc")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Palette.hover, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(hovering ? Palette.hover : Palette.ground, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        }
        .buttonStyle(PeekMissionPress(pressed: 0.97))
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .help("Back to peek (esc)")
        .accessibilityLabel("Back to peek")
        .accessibilityValue("Returns to the stacked peek")
    }
}

/// Puts every peek in the window away, in front and waiting alike. Pressed,
/// it is the bin every card is drawn into: it takes a quick gulp as they go.
private struct PeekMissionCloseAll: View {
    let closingAll: Bool
    let action: () -> Void
    @State private var hovering = false
    @State private var gulp = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "trash")
                    .font(.system(size: 10, weight: .semibold))
                Text("Close All Peeks")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(Color.red.opacity(hovering ? 1 : 0.86))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(hovering ? Palette.hover : Palette.ground, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .background(GeometryReader { proxy in
                Color.clear.preference(
                    key: PeekMissionCloseAllFrame.self,
                    value: proxy.frame(in: .named("peekMission"))
                )
            })
        }
        .buttonStyle(PeekMissionPress(pressed: 0.97))
        .scaleEffect(gulp && !Motion.reduced ? 0.9 : 1)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .onChange(of: closingAll) { _, closing in
            guard closing, !Motion.reduced else {
                return
            }
            withAnimation(.easeOut(duration: 0.12)) { gulp = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                guard closingAll else {
                    return
                }
                withAnimation(Motion.settle) { gulp = false }
            }
        }
        .help("Close every peek in this window")
        .accessibilityLabel("Close all peeks")
    }
}

/// The column of buttons beside the peek in front.
private struct PeekStackKnobs: View {
    @ObservedObject var browser: Browser

    var body: some View {
        VStack(spacing: 8) {
            PeekKnob("xmark", help: "Close (esc)") { browser.dismissPeek() }
            // ⌥ on it keeps the page beside this one, with Split View on, as
            // the button under it does.
            PeekKnob("arrow.up.left.and.arrow.down.right", help: "Open as a tab (⌘O or ⌘↩)") {
                browser.keepPeek(beside: NSEvent.modifierFlags.contains(.option))
            }
            if browser.prefs.splitView {
                PeekKnob("rectangle.split.2x1", help: "Keep beside this page (⌥⌘↩)") { browser.keepPeek(beside: true) }
            }
            if browser.prefs.peekMissionControl {
                PeekKnob("rectangle.3.group", help: "Every peek (Mission Control)") { browser.openPeekMission() }
            }
        }
    }
}

private struct PeekKnob: View {
    let symbol: String
    let help: String
    let act: () -> Void
    @State private var hovering = false

    init(_ symbol: String, help: String, act: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.act = act
    }

    var body: some View {
        Button(action: act) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 28, height: 28)
                .background(hovering ? Palette.hover : Palette.ground, in: Circle())
                .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hovering = $0 }
    }
}

/// A scroll wheel or two fingers over an overflowing grid moves it vertically.
/// A local monitor rather than a wrapping ScrollView, so the live peek pages
/// keep the window's own coordinates and the cards fly to and from the fan
/// the same way whether they fit or not.
private struct PeekMissionWheel: NSViewRepresentable {
    @Binding var offset: CGFloat
    let limit: CGFloat
    let windowNumber: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.limit = limit
        coordinator.windowNumber = windowNumber
        coordinator.offset = min(max(0, offset), limit)
        coordinator.apply = { offset = $0 }
        coordinator.start()
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator {
        var limit: CGFloat = 0
        var windowNumber: Int = 0
        var offset: CGFloat = 0
        var apply: ((CGFloat) -> Void)?
        private var monitor: Any?

        func start() {
            guard monitor == nil else {
                return
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, self.limit > 0, event.window?.windowNumber == self.windowNumber else {
                    return event
                }
                // The event's deltas already follow the Mac's scrolling
                // direction; subtracting moves the grid with the fingers, as
                // the native scroll views do (see RoomyField.scrollWheel).
                var delta = -event.scrollingDeltaY
                if !event.hasPreciseScrollingDeltas {
                    delta *= WheelGlide.line
                }
                guard delta != 0 else {
                    return event
                }
                let current = min(max(0, self.offset), self.limit)
                let next = min(max(0, current + delta), self.limit)
                if next != self.offset {
                    self.offset = next
                    self.apply?(next)
                }
                return nil
            }
        }

        func stop() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }
    }
}

/// A button that dips a little under the press, as the rest of Search does.
private struct PeekMissionPress: ButtonStyle {
    let pressed: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressed : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}
