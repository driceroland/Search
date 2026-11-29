import AppKit
import SwiftUI

/// Snapshot kept during close animations after `browser.tabOverview` flips false.
struct TabOverviewClosingSnapshot {
    let tabs: [Tab]
    let totalCount: Int
    let query: String
    let activeID: Tab.ID?
    let selectedID: Tab.ID?
    let anchorID: Tab.ID?
}

/// High-frequency GPU animation driver for Tab Overview (`progress` 0 = full stage, 1 = full grid)
/// isolated from `Browser` so 60/120Hz `.changed` ticks never invalidate `ContentView`.
@MainActor
final class TabOverviewMotion: ObservableObject {
    static let settleDuration: TimeInterval = 0.32
    static let settleCurve: Animation = .timingCurve(0.22, 1.0, 0.36, 1.0, duration: settleDuration)

    @Published var progress: CGFloat = 0
    @Published var isInteracting = false
    @Published var isSettling = false
    @Published var anchorTabID: Tab.ID?
    @Published var hoveredTabID: Tab.ID?
    @Published var closingSnapshot: TabOverviewClosingSnapshot?
    var generation: UInt64 = 0
}

/// In-stage grid overlay displaying open tabs in the active space as Safari-style
/// preview cards driven by a single-plane GPU camera zoom anchored on the active
/// or selected card.
struct TabOverviewOverlay: View {
    @ObservedObject var browser: Browser
    @ObservedObject var motion: TabOverviewMotion
    var topHairline = false

    @State private var columnsCount = 1

    private static let columnSpacing: CGFloat = 22
    private static let rowSpacing: CGFloat = 26
    private static let topPadding: CGFloat = 28
    private static let bottomPadding: CGFloat = 32
    private static let minCardWidth: CGFloat = 205
    private static let maxCardWidth: CGFloat = 320
    private static let maxColumns = 5
    private static let headerHeight: CGFloat = 22
    private static let headerSpacing: CGFloat = 7
    private static let cardCornerRadius: CGFloat = 10

    init(browser: Browser, topHairline: Bool = false) {
        self.browser = browser
        self.motion = browser.overviewMotion
        self.topHairline = topHairline
    }

    init(browser: Browser, motion: TabOverviewMotion, topHairline: Bool = false) {
        self.browser = browser
        self.motion = motion
        self.topHairline = topHairline
    }

    var body: some View {
        let showing = browser.tabOverview
            || motion.isInteracting
            || motion.isSettling
            || motion.closingSnapshot != nil
            || motion.progress > 0.001
        ZStack {
            if showing {
                let allTabs = browser.displayedTabs
                let liveTabs = browser.filteredOverviewTabs
                let tabs = motion.closingSnapshot?.tabs ?? liveTabs
                let totalCount = motion.closingSnapshot?.totalCount ?? allTabs.count
                let query = motion.closingSnapshot?.query ?? browser.tabOverviewQuery
                let isFiltering = !query.isEmpty
                let showsNewTabTile = !isFiltering || !tabs.isEmpty
                let totalTiles = tabs.count + (showsNewTabTile ? 1 : 0)
                let currentActiveID = motion.closingSnapshot?.activeID ?? browser.activeID
                let currentSelectedID = motion.closingSnapshot?.selectedID ?? browser.tabOverviewSelectedID
                let anchorID = motion.anchorTabID
                    ?? motion.closingSnapshot?.anchorID
                    ?? currentSelectedID
                    ?? currentActiveID
                    ?? tabs.first?.id
                let progress = Self.clampedProgress(motion.progress)

                GeometryReader { geometry in
                    let stageSize = Self.sanitizedStageSize(geometry.size)
                    let horizontalPadding = Self.horizontalPadding(for: stageSize.width)
                    let gridWidth = max(180, stageSize.width - horizontalPadding * 2)
                    let stageAspect = Self.stageAspectRatio(for: stageSize)
                    let layout = Self.gridLayout(
                        for: max(1, totalTiles),
                        availableWidth: gridWidth,
                        aspectRatio: stageAspect
                    )
                    let gridItems = Array(
                        repeating: GridItem(.fixed(layout.cardWidth), spacing: Self.columnSpacing, alignment: .top),
                        count: layout.columns
                    )
                    let anchorIndex = anchorID.flatMap { id in tabs.firstIndex(where: { $0.id == id }) } ?? 0
                    let camera = Self.cameraTransform(
                        anchorIndex: anchorIndex,
                        totalTiles: max(1, totalTiles),
                        stageSize: stageSize,
                        aspectRatio: stageAspect,
                        progress: progress
                    )

                    ZStack(alignment: .topTrailing) {
                        Palette.frame
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .opacity(1.0)
                            .contentShape(Rectangle())
                            .onTapGesture { browser.closeTabOverview() }

                        Group {
                            if tabs.isEmpty && isFiltering {
                                VStack(spacing: 10) {
                                    Text("No matching tabs")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Palette.ink)
                                    Button("Clear Filter") {
                                        browser.setTabOverviewQuery("")
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(Palette.muted)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(Palette.ground.opacity(0.85), in: Capsule())
                                    .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                ScrollViewReader { proxy in
                                    ScrollView(.vertical, showsIndicators: progress >= 0.999 && !motion.isInteracting) {
                                        LazyVGrid(columns: gridItems, alignment: .center, spacing: Self.rowSpacing) {
                                            ForEach(tabs) { tab in
                                                let split = browser.split(for: tab)
                                                let partner = split.flatMap { pair in
                                                    browser.tabs.first { $0.id == pair.partner(of: tab.id) }
                                                }
                                                let isActive = tab.id == currentActiveID
                                                    || (split?.contains(currentActiveID ?? UUID()) == true)
                                                let isSelected = tab.id == currentSelectedID

                                                TabOverviewCard(
                                                    tab: tab,
                                                    partner: partner,
                                                    width: layout.cardWidth,
                                                    previewHeight: layout.previewHeight,
                                                    headerHeight: Self.headerHeight,
                                                    cornerRadius: Self.cardCornerRadius * progress,
                                                    chromeProgress: progress,
                                                    preferStageSnapshot: tab.id == anchorID || isActive || motion.hoveredTabID == tab.id,
                                                    isActive: isActive,
                                                    isSelected: isSelected,
                                                    isHovered: motion.hoveredTabID == tab.id,
                                                    onHover: { hovering in
                                                        if hovering {
                                                            motion.hoveredTabID = tab.id
                                                            if !tab.asleep && tab.built != nil {
                                                                tab.captureOverviewStageSnapshotIfNeeded()
                                                            }
                                                            if let partner, !partner.asleep && partner.built != nil {
                                                                partner.captureOverviewStageSnapshotIfNeeded()
                                                            }
                                                        } else if motion.hoveredTabID == tab.id {
                                                            motion.hoveredTabID = nil
                                                        }
                                                    },
                                                    onSelect: { browser.pickFromTabOverview(tab) },
                                                    onClose: { browser.closeFromTabOverview(tab) }
                                                )
                                                .id(tab.id)
                                            }

                                            if showsNewTabTile {
                                                TabOverviewNewTabCard(
                                                    width: layout.cardWidth,
                                                    previewHeight: layout.previewHeight,
                                                    headerHeight: Self.headerHeight,
                                                    cornerRadius: Self.cardCornerRadius * progress,
                                                    chromeProgress: progress,
                                                    action: { browser.newTabFromOverview() }
                                                )
                                            }
                                        }
                                        .padding(.horizontal, horizontalPadding)
                                        .padding(.top, Self.topPadding)
                                        .padding(.bottom, Self.bottomPadding)
                                        .frame(maxWidth: .infinity, minHeight: stageSize.height, alignment: .top)
                                        .background(
                                            Color.clear
                                                .contentShape(Rectangle())
                                                .onTapGesture { browser.closeTabOverview() }
                                        )
                                    }
                                    .onAppear {
                                        if let id = anchorID ?? currentSelectedID ?? currentActiveID {
                                            proxy.scrollTo(id, anchor: .center)
                                        }
                                    }
                                    .onChange(of: browser.tabOverviewSelectedID) { _, id in
                                        guard browser.tabOverview, let id else { return }
                                        withAnimation(Motion.quick) {
                                            proxy.scrollTo(id, anchor: .center)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(width: stageSize.width, height: stageSize.height)
                        .opacity(1.0)
                        .compositingGroup()
                        .scaleEffect(camera.scale, anchor: .center)
                        .offset(x: camera.offsetX, y: camera.offsetY)

                        if isFiltering {
                            searchPill(query: query, shownCount: tabs.count, totalCount: totalCount)
                                .padding(.top, 14)
                                .padding(.trailing, 18)
                                .opacity(Double(progress))
                        }
                    }
                    .overlay(alignment: .top) {
                        if topHairline {
                            Rectangle()
                                .fill(Palette.hairline)
                                .frame(height: 1)
                                .opacity(1.0)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .onChange(of: layout.columns, initial: true) { _, next in
                        if columnsCount != next {
                            columnsCount = next
                            browser.tabOverviewColumns = next
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.identity)
            }
        }
        .transition(.identity)
        .allowsHitTesting(browser.tabOverview && !motion.isInteracting)
    }

    private static func cameraTransform(
        anchorIndex: Int,
        totalTiles: Int,
        stageSize: CGSize,
        aspectRatio: CGFloat,
        progress: CGFloat
    ) -> (scale: CGFloat, offsetX: CGFloat, offsetY: CGFloat) {
        let safeStage = sanitizedStageSize(stageSize)
        guard safeStage.width > 1, safeStage.height > 1 else { return (1, 0, 0) }
        let cardRect = targetCardRect(for: anchorIndex, total: totalTiles, in: safeStage, aspectRatio: aspectRatio)
        let safeCardW = cardRect.width.isFinite && cardRect.width > 1 ? cardRect.width : safeStage.width
        let rawScale0 = min(6.0, max(1.0, safeStage.width / safeCardW))
        let scale0 = rawScale0.isFinite && rawScale0 > 0 ? rawScale0 : 1.0
        let zoomPower = max(0, 1 - clampedProgress(progress))
        let rawScale = pow(scale0, zoomPower)
        let scale = rawScale.isFinite && rawScale > 0 ? rawScale : 1.0
        let rawOffsetX = (cardRect.midX - safeStage.width * 0.5) * (progress - scale)
        let rawOffsetY = (cardRect.midY - safeStage.height * 0.5) * (progress - scale)
        let offsetX = rawOffsetX.isFinite ? rawOffsetX : 0
        let offsetY = rawOffsetY.isFinite ? rawOffsetY : 0
        return (scale, offsetX, offsetY)
    }

    private static func clampedProgress(_ raw: CGFloat) -> CGFloat {
        guard raw.isFinite else { return 0 }
        return min(1, max(0, raw))
    }

    private static func sanitizedStageSize(_ raw: CGSize) -> CGSize {
        let w = raw.width.isFinite && raw.width > 1 ? raw.width : 1
        let h = raw.height.isFinite && raw.height > 1 ? raw.height : 1
        return CGSize(width: w, height: h)
    }

    private static func stageAspectRatio(for stageSize: CGSize) -> CGFloat {
        guard stageSize.width.isFinite, stageSize.width > 1,
              stageSize.height.isFinite, stageSize.height > 1 else {
            return 0.62
        }
        let ratio = stageSize.height / stageSize.width
        return ratio.isFinite && ratio > 0 ? ratio : 0.62
    }

    private static func horizontalPadding(for stageWidth: CGFloat) -> CGFloat {
        let safeW = stageWidth.isFinite && stageWidth > 0 ? stageWidth : 1
        return min(40, max(20, safeW * 0.035))
    }

    /// Computes the preview rect of card `index` inside the grid using the same
    /// padding, spacing, and column math as `gridLayout(for:availableWidth:aspectRatio:)`.
    static func targetCardRect(
        for index: Int,
        total: Int,
        in stageSize: CGSize,
        aspectRatio: CGFloat = 0.62
    ) -> CGRect {
        let safeStage = sanitizedStageSize(stageSize)
        let horizontalPadding = horizontalPadding(for: safeStage.width)
        let gridWidth = max(180, safeStage.width - horizontalPadding * 2)
        let safeTotal = max(1, total)
        let layout = gridLayout(for: safeTotal, availableWidth: gridWidth, aspectRatio: aspectRatio)
        let cols = max(1, layout.columns)
        let clampedIndex = max(0, min(safeTotal - 1, index))
        let row = clampedIndex / cols
        let col = clampedIndex % cols

        let startX = (safeStage.width - layout.contentWidth) * 0.5
        let rawX = startX + CGFloat(col) * (layout.cardWidth + columnSpacing)
        let rowStride = headerHeight + headerSpacing + layout.previewHeight + rowSpacing
        let rawPreviewY = topPadding + CGFloat(row) * rowStride + headerHeight + headerSpacing

        let totalRows = max(1, (safeTotal + cols - 1) / cols)
        let totalHeight = topPadding
            + CGFloat(totalRows) * (headerHeight + headerSpacing + layout.previewHeight)
            + CGFloat(max(0, totalRows - 1)) * rowSpacing
            + bottomPadding
        let maxScroll = max(0, totalHeight - safeStage.height)
        let scrollOffset: CGFloat
        if maxScroll > 0 {
            let desired = rawPreviewY + layout.previewHeight * 0.5 - safeStage.height * 0.5
            scrollOffset = min(maxScroll, max(0, desired))
        } else {
            scrollOffset = 0
        }
        let rawY = rawPreviewY - scrollOffset

        let x = rawX.isFinite ? rawX : 0
        let y = rawY.isFinite ? rawY : 0
        let w = layout.cardWidth.isFinite && layout.cardWidth > 0 ? layout.cardWidth : 1
        let h = layout.previewHeight.isFinite && layout.previewHeight > 0 ? layout.previewHeight : 1
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func searchPill(query: String, shownCount: Int, totalCount: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.muted)
            Text(query)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.head)
            Text("\(shownCount)/\(totalCount)")
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
            Button {
                browser.setTabOverviewQuery("")
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
            }
            .buttonStyle(.plain)
            .help("Clear Filter (Esc)")
            .accessibilityLabel("Clear Tab Overview filter")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: 260, alignment: .leading)
        .background(Palette.ground.opacity(0.94), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing)))
    }

    static func gridLayout(
        for tabCount: Int,
        availableWidth: CGFloat,
        aspectRatio: CGFloat = 0.62
    ) -> (columns: Int, cardWidth: CGFloat, previewHeight: CGFloat, contentWidth: CGFloat) {
        let count = max(1, tabCount)
        let safeWidth = availableWidth.isFinite && availableWidth > 1 ? availableWidth : 180
        let fitColumns = max(1, min(maxColumns, Int((safeWidth + columnSpacing) / (minCardWidth + columnSpacing))))
        let columns = min(count, fitColumns)
        let rawWidth = (safeWidth - CGFloat(columns - 1) * columnSpacing) / CGFloat(columns)
        let cardWidth = min(maxCardWidth, max(150, floor(rawWidth.isFinite ? rawWidth : 150)))
        let safeAspect = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 0.62
        let rawPreview = cardWidth * safeAspect
        let previewHeight = rawPreview.isFinite && rawPreview > 0 ? rawPreview : 93
        let contentWidth = CGFloat(columns) * cardWidth + CGFloat(columns - 1) * columnSpacing
        return (columns, cardWidth, previewHeight, contentWidth)
    }
}

/// A single Safari-style tab card in `TabOverviewOverlay`.
private struct TabOverviewCard: View {
    @ObservedObject var tab: Tab
    let partner: Tab?
    let width: CGFloat
    let previewHeight: CGFloat
    let headerHeight: CGFloat
    let cornerRadius: CGFloat
    let chromeProgress: CGFloat
    let preferStageSnapshot: Bool
    let isActive: Bool
    let isSelected: Bool
    let isHovered: Bool
    let onHover: (Bool) -> Void
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var closeHovered = false

    private var caption: String {
        if let partner {
            return "\(tab.label) · \(partner.label)"
        }
        return tab.label
    }

    private var borderColor: Color {
        if isSelected { return Palette.ink.opacity(0.70) }
        if isActive { return Color.accentColor.opacity(0.85) }
        if isHovered { return Palette.ink.opacity(0.28) }
        return Palette.hairline
    }

    private var borderWidth: CGFloat {
        (isSelected || isActive) ? 2 : 1
    }

    var body: some View {
        let safeCorner = cornerRadius.isFinite && cornerRadius >= 0 ? cornerRadius : 0
        let safeChrome = chromeProgress.isFinite ? Double(min(1, max(0, chromeProgress))) : 1.0

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Mark(icon: tab.icon, letter: tab.monogram, size: 13, dim: tab.asleep)
                Text(caption)
                    .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(tab.asleep && !isActive ? Palette.muted : Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                if tab.muted || partner?.muted == true {
                    Image(systemName: "speaker.slash.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.muted)
                } else if tab.asleep {
                    Image(systemName: "moon.zzz")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.muted)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(closeHovered ? Palette.ink : Palette.muted)
                        .frame(width: 18, height: 18)
                        .background(
                            (closeHovered ? Palette.wash : Palette.ground.opacity(0.85)),
                            in: Circle()
                        )
                        .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .onHover { closeHovered = $0 }
                .opacity(isHovered || isSelected ? 1 : 0)
                .allowsHitTesting(isHovered || isSelected)
                .help("Close \(caption)")
                .accessibilityLabel("Close \(caption)")
            }
            .frame(height: headerHeight)
            .padding(.horizontal, 2)
            .opacity(safeChrome)

            Button(action: onSelect) {
                ZStack {
                    if let partner {
                        HStack(spacing: 2) {
                            TabOverviewThumbnail(tab: tab, iconSize: 24, fallbackOpacity: safeChrome, preferStageSnapshot: preferStageSnapshot)
                            TabOverviewThumbnail(tab: partner, iconSize: 24, fallbackOpacity: safeChrome, preferStageSnapshot: preferStageSnapshot)
                        }
                    } else {
                        TabOverviewThumbnail(tab: tab, iconSize: 32, fallbackOpacity: safeChrome, preferStageSnapshot: preferStageSnapshot)
                    }
                }
                .onAppear {
                    if tab.overviewThumbnail == nil {
                        tab.hydrateOverviewThumbnailFromPictureIfNeeded()
                    }
                    if let partner, partner.overviewThumbnail == nil {
                        partner.hydrateOverviewThumbnailFromPictureIfNeeded()
                    }
                }
                .frame(width: width, height: previewHeight)
                .background(Palette.ground)
                .clipShape(RoundedRectangle(cornerRadius: safeCorner, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: safeCorner, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                        .opacity(safeChrome)
                )
                .shadow(
                    color: .black.opacity((isHovered || isSelected ? 0.16 : 0.08) * safeChrome),
                    radius: isHovered || isSelected ? 12 : 6,
                    y: isHovered || isSelected ? 4 : 2
                )
                .contentShape(RoundedRectangle(cornerRadius: safeCorner, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Switch to \(caption)")
            .accessibilityValue(isActive ? "Active" : isSelected ? "Selected" : "")
        }
        .frame(width: width, alignment: .topLeading)
        .onHover(perform: onHover)
        .animation(Motion.quick, value: isHovered)
        .animation(Motion.quick, value: isSelected)
    }
}

/// Clean `+` card tile at the end of the grid to open a new tab and dismiss Tab Overview.
private struct TabOverviewNewTabCard: View {
    let width: CGFloat
    let previewHeight: CGFloat
    let headerHeight: CGFloat
    let cornerRadius: CGFloat
    let chromeProgress: CGFloat
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        let safeCorner = cornerRadius.isFinite && cornerRadius >= 0 ? cornerRadius : 0
        let safeChrome = chromeProgress.isFinite ? Double(min(1, max(0, chromeProgress))) : 1.0

        VStack(alignment: .leading, spacing: 7) {
            Color.clear
                .frame(height: headerHeight)

            Button(action: action) {
                ZStack {
                    RoundedRectangle(cornerRadius: safeCorner, style: .continuous)
                        .fill(Palette.ground.opacity(hovered ? 0.85 : 0.50))
                    RoundedRectangle(cornerRadius: safeCorner, style: .continuous)
                        .strokeBorder(hovered ? Palette.ink.opacity(0.28) : Palette.hairline, lineWidth: 1)
                    Image(systemName: "plus")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(hovered ? Palette.ink : Palette.muted)
                }
                .opacity(safeChrome)
                .frame(width: width, height: previewHeight)
                .contentShape(RoundedRectangle(cornerRadius: safeCorner, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .help("New Tab")
            .accessibilityLabel("New Tab")
        }
        .frame(width: width, alignment: .topLeading)
        .animation(Motion.quick, value: hovered)
    }
}

/// Stateful per-gesture ownership, interactive progress, threshold, and cooldown
/// guard for 60/120Hz trackpad pinch-to-open / pinch-to-dismiss.
struct OverviewPinchState {
    static let dragDistance: CGFloat = 0.32
    static let openCommitProgress: CGFloat = 0.35
    static let dismissCommitProgress: CGFloat = 0.65
    static let immediateDismissProgress: CGFloat = 0.02
    static let zoomPassThreshold: CGFloat = 0.015
    static let cooldown: TimeInterval = 0.40

    private(set) var startedOpen = false
    private(set) var yieldedToPage = false
    private(set) var interactiveOpenBegan = false
    private(set) var interactiveCloseBegan = false
    private(set) var accumulated: CGFloat = 0
    private(set) var triggered = false
    private(set) var consumingMomentum = false
    private(set) var hapticFired = false
    private(set) var hapticFireCount = 0
    private(set) var lastTriggerTime: TimeInterval = -.greatestFiniteMagnitude

    private mutating func fireHapticIfNeeded() {
        guard !hapticFired else { return }
        hapticFired = true
        hapticFireCount += 1
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    mutating func handle(
        phase: NSEvent.Phase,
        by amount: CGFloat,
        overviewOpen: Bool,
        canOpen: Bool,
        now: TimeInterval,
        currentProgress: CGFloat,
        onPreparePinchInSnapshot: () -> Void = {},
        onBeginOpenInteractive: () -> Void,
        onBeginCloseInteractive: () -> Void,
        onProgress: (CGFloat) -> Void,
        onCancelInteractiveOpen: () -> Void,
        onCommitOpen: () -> Void,
        onImmediateDismiss: () -> Void,
        onCommitClose: () -> Void,
        onCancelClose: () -> Void
    ) -> Bool {
        if phase == .mayBegin {
            return overviewOpen
        }

        if phase == .began {
            startedOpen = overviewOpen
            consumingMomentum = startedOpen
            interactiveOpenBegan = false
            interactiveCloseBegan = false
            hapticFired = false
            accumulated = 0
            yieldedToPage = !startedOpen && !canOpen
            triggered = now - lastTriggerTime < Self.cooldown
            if !startedOpen && !triggered && canOpen {
                onPreparePinchInSnapshot()
            }
            return startedOpen
        }

        if phase == .changed {
            let delta = amount.isFinite ? amount : 0
            if startedOpen {
                if !triggered {
                    accumulated += delta
                    if accumulated > 0 {
                        if !interactiveCloseBegan {
                            interactiveCloseBegan = true
                            onBeginCloseInteractive()
                        }
                        let rawNext = 1 - accumulated / Self.dragDistance
                        let next = rawNext.isFinite ? min(1, max(0, rawNext)) : 1
                        if next <= Self.dismissCommitProgress {
                            fireHapticIfNeeded()
                        } else if hapticFired {
                            hapticFired = false
                        }
                        if next <= Self.immediateDismissProgress {
                            triggered = true
                            interactiveCloseBegan = false
                            lastTriggerTime = now
                            fireHapticIfNeeded()
                            onImmediateDismiss()
                        } else {
                            onProgress(next)
                        }
                    } else {
                        hapticFired = false
                        if interactiveCloseBegan {
                            interactiveCloseBegan = false
                            onCancelClose()
                        }
                    }
                }
                return true
            }

            if !triggered && !yieldedToPage {
                guard canOpen else {
                    yieldedToPage = true
                    hapticFired = false
                    if interactiveOpenBegan {
                        interactiveOpenBegan = false
                        onCancelInteractiveOpen()
                    }
                    return false
                }
                accumulated += delta
                if accumulated > Self.zoomPassThreshold {
                    yieldedToPage = true
                    hapticFired = false
                    if interactiveOpenBegan {
                        interactiveOpenBegan = false
                        onCancelInteractiveOpen()
                    }
                    return false
                }
                if accumulated < 0 {
                    if !interactiveOpenBegan {
                        interactiveOpenBegan = true
                        onBeginOpenInteractive()
                    }
                    let rawNext = -accumulated / Self.dragDistance
                    let next = rawNext.isFinite ? min(1, max(0, rawNext)) : 0
                    if next >= Self.openCommitProgress {
                        fireHapticIfNeeded()
                    } else if hapticFired {
                        hapticFired = false
                    }
                    onProgress(next)
                } else {
                    hapticFired = false
                    if interactiveOpenBegan {
                        interactiveOpenBegan = false
                        onProgress(0)
                        onCancelInteractiveOpen()
                    }
                }
            }
            return false
        }

        if phase == .stationary {
            return startedOpen
        }

        if phase.contains(.ended) || phase.contains(.cancelled) {
            let consume = startedOpen
            let isCleanEnd = phase.contains(.ended) && !phase.contains(.cancelled)
            if startedOpen {
                if !triggered {
                    if isCleanEnd && interactiveCloseBegan && currentProgress <= Self.dismissCommitProgress {
                        lastTriggerTime = now
                        fireHapticIfNeeded()
                        onCommitClose()
                    } else if interactiveCloseBegan || currentProgress < 0.999 {
                        onCancelClose()
                    }
                }
            } else if interactiveOpenBegan {
                if isCleanEnd && !triggered && !yieldedToPage && canOpen,
                   currentProgress >= Self.openCommitProgress {
                    lastTriggerTime = now
                    fireHapticIfNeeded()
                    onCommitOpen()
                } else {
                    onCancelInteractiveOpen()
                }
            } else if !overviewOpen && currentProgress > 0.001 {
                onCancelInteractiveOpen()
            }
            startedOpen = false
            yieldedToPage = false
            interactiveOpenBegan = false
            interactiveCloseBegan = false
            hapticFired = false
            accumulated = 0
            triggered = false
            return consume
        }

        return startedOpen
    }

    mutating func cancelIfInteracting(
        overviewOpen: Bool,
        currentProgress: CGFloat,
        resetToPage: () -> Void,
        resetToGrid: () -> Void
    ) {
        if startedOpen || interactiveCloseBegan || (overviewOpen && currentProgress < 0.999) {
            resetToGrid()
        } else if interactiveOpenBegan || (!overviewOpen && currentProgress > 0.001) {
            resetToPage()
        }
        startedOpen = false
        yieldedToPage = false
        interactiveOpenBegan = false
        interactiveCloseBegan = false
        hapticFired = false
        accumulated = 0
        triggered = false
        consumingMomentum = false
    }

    mutating func handleMomentum(phase momentum: NSEvent.Phase) -> Bool {
        guard consumingMomentum else { return false }
        if momentum.contains(.ended) || momentum.contains(.cancelled) {
            consumingMomentum = false
        }
        return true
    }
}

