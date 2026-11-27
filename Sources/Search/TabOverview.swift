import AppKit
import SwiftUI

/// In-stage grid overlay displaying open tabs in the active space as Safari-style
/// preview cards. Uses cached `overviewThumbnail` images when available and
/// falls back to `TabOverviewFallbackView` without waking sleeping tabs.
struct TabOverviewOverlay: View {
    @ObservedObject var browser: Browser
    var topHairline = false

    @State private var hoveredID: Tab.ID?
    @State private var columnsCount = 1

    private static let columnSpacing: CGFloat = 22
    private static let rowSpacing: CGFloat = 26
    private static let minCardWidth: CGFloat = 205
    private static let maxCardWidth: CGFloat = 320
    private static let maxColumns = 5
    private static let headerHeight: CGFloat = 22

    var body: some View {
        if browser.tabOverview {
            let allTabs = browser.displayedTabs
            let tabs = browser.filteredOverviewTabs
            let isFiltering = !browser.tabOverviewQuery.isEmpty
            let showsNewTabTile = !isFiltering || !tabs.isEmpty
            let totalTiles = tabs.count + (showsNewTabTile ? 1 : 0)

            GeometryReader { geometry in
                let horizontalPadding: CGFloat = min(40, max(20, geometry.size.width * 0.035))
                let topPadding: CGFloat = 28
                let bottomPadding: CGFloat = 32
                let gridWidth = max(180, geometry.size.width - horizontalPadding * 2)
                let layout = Self.gridLayout(for: max(1, totalTiles), availableWidth: gridWidth)
                let gridItems = Array(
                    repeating: GridItem(.fixed(layout.cardWidth), spacing: Self.columnSpacing, alignment: .top),
                    count: layout.columns
                )

                ZStack(alignment: .topTrailing) {
                    Palette.frame
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { browser.closeTabOverview() }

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
                            ScrollView(.vertical, showsIndicators: true) {
                                LazyVGrid(columns: gridItems, alignment: .center, spacing: Self.rowSpacing) {
                                    ForEach(tabs) { tab in
                                        let split = browser.split(for: tab)
                                        let partner = split.flatMap { pair in
                                            browser.tabs.first { $0.id == pair.partner(of: tab.id) }
                                        }
                                        let isActive = tab.id == browser.activeID
                                            || (split?.contains(browser.activeID ?? UUID()) == true)
                                        let isSelected = tab.id == browser.tabOverviewSelectedID

                                        TabOverviewCard(
                                            tab: tab,
                                            partner: partner,
                                            width: layout.cardWidth,
                                            previewHeight: layout.previewHeight,
                                            headerHeight: Self.headerHeight,
                                            isActive: isActive,
                                            isSelected: isSelected,
                                            isHovered: hoveredID == tab.id,
                                            onHover: { hovering in
                                                if hovering {
                                                    hoveredID = tab.id
                                                } else if hoveredID == tab.id {
                                                    hoveredID = nil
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
                                            action: { browser.newTabFromOverview() }
                                        )
                                    }
                                }
                                .padding(.horizontal, horizontalPadding)
                                .padding(.top, topPadding)
                                .padding(.bottom, bottomPadding)
                                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
                                .background(
                                    Color.clear
                                        .contentShape(Rectangle())
                                        .onTapGesture { browser.closeTabOverview() }
                                )
                            }
                            .onChange(of: browser.tabOverviewSelectedID) { _, id in
                                guard let id else { return }
                                withAnimation(Motion.quick) {
                                    proxy.scrollTo(id, anchor: .center)
                                }
                            }
                        }
                    }

                    if isFiltering {
                        searchPill(shownCount: tabs.count, totalCount: allTabs.count)
                            .padding(.top, 14)
                            .padding(.trailing, 18)
                    }
                }
                .overlay(alignment: .top) {
                    if topHairline {
                        Rectangle()
                            .fill(Palette.hairline)
                            .frame(height: 1)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
                .onChange(of: layout.columns, initial: true) { _, next in
                    if columnsCount != next {
                        columnsCount = next
                        browser.tabOverviewColumns = next
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func searchPill(shownCount: Int, totalCount: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.muted)
            Text(browser.tabOverviewQuery)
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
        availableWidth: CGFloat
    ) -> (columns: Int, cardWidth: CGFloat, previewHeight: CGFloat, contentWidth: CGFloat) {
        let count = max(1, tabCount)
        let fitColumns = max(1, min(maxColumns, Int((availableWidth + columnSpacing) / (minCardWidth + columnSpacing))))
        let columns = min(count, fitColumns)
        let rawWidth = (availableWidth - CGFloat(columns - 1) * columnSpacing) / CGFloat(columns)
        let cardWidth = min(maxCardWidth, max(150, floor(rawWidth)))
        let previewHeight = (cardWidth * 0.62).rounded()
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

            Button(action: onSelect) {
                ZStack {
                    if let partner {
                        HStack(spacing: 2) {
                            TabOverviewThumbnail(tab: tab, iconSize: 24)
                            TabOverviewThumbnail(tab: partner, iconSize: 24)
                        }
                    } else {
                        TabOverviewThumbnail(tab: tab, iconSize: 32)
                    }
                }
                .frame(width: width, height: previewHeight)
                .background(Palette.ground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                )
                .shadow(
                    color: .black.opacity(isHovered || isSelected ? 0.16 : 0.08),
                    radius: isHovered || isSelected ? 12 : 6,
                    y: isHovered || isSelected ? 4 : 2
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Color.clear
                .frame(height: headerHeight)

            Button(action: action) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Palette.ground.opacity(hovered ? 0.85 : 0.50))
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(hovered ? Palette.ink.opacity(0.28) : Palette.hairline, lineWidth: 1)
                    Image(systemName: "plus")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(hovered ? Palette.ink : Palette.muted)
                }
                .frame(width: width, height: previewHeight)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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

/// Stateful per-gesture ownership, threshold, and cooldown guard for trackpad
/// pinch-to-open / pinch-to-dismiss so WKWebView always receives complete
/// gesture lifecycles when starting from a page, while dismiss gestures are
/// consumed in full.
struct OverviewPinchState {
    static let openThreshold: CGFloat = 0.18
    static let dismissThreshold: CGFloat = 0.18
    static let zoomPassThreshold: CGFloat = 0.015
    static let cooldown: TimeInterval = 0.40

    private(set) var startedOpen = false
    private(set) var yieldedToPage = false
    private(set) var pendingOpen = false
    private(set) var accumulated: CGFloat = 0
    private(set) var triggered = false
    private(set) var consumingMomentum = false
    private(set) var lastTriggerTime: TimeInterval = -.greatestFiniteMagnitude

    mutating func handle(
        phase: NSEvent.Phase,
        by amount: CGFloat,
        overviewOpen: Bool,
        canOpen: Bool,
        now: TimeInterval,
        open: () -> Void,
        dismiss: () -> Void
    ) -> Bool {
        switch phase {
        case .mayBegin:
            return overviewOpen

        case .began:
            startedOpen = overviewOpen
            consumingMomentum = startedOpen
            pendingOpen = false
            accumulated = 0
            yieldedToPage = !startedOpen && !canOpen
            triggered = now - lastTriggerTime < Self.cooldown
            return startedOpen

        case .changed:
            if startedOpen {
                if !triggered {
                    accumulated += amount
                    if accumulated >= Self.dismissThreshold {
                        triggered = true
                        lastTriggerTime = now
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        dismiss()
                    }
                }
                return true
            }

            if !triggered && !yieldedToPage {
                guard canOpen else {
                    yieldedToPage = true
                    return false
                }
                accumulated += amount
                if accumulated > Self.zoomPassThreshold {
                    yieldedToPage = true
                    return false
                }
                if accumulated <= -Self.openThreshold {
                    pendingOpen = true
                    triggered = true
                }
            }
            return false

        case .stationary:
            return startedOpen

        case .ended, .cancelled:
            let consume = startedOpen
            if startedOpen, phase == .ended, !triggered, accumulated >= Self.dismissThreshold {
                lastTriggerTime = now
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                dismiss()
            } else if !startedOpen, phase == .ended, pendingOpen, !yieldedToPage, canOpen {
                lastTriggerTime = now
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                open()
            }
            startedOpen = false
            yieldedToPage = false
            pendingOpen = false
            accumulated = 0
            triggered = false
            return consume

        default:
            return startedOpen
        }
    }

    mutating func handleMomentum(phase momentum: NSEvent.Phase) -> Bool {
        guard consumingMomentum else { return false }
        if momentum.contains(.ended) || momentum.contains(.cancelled) {
            consumingMomentum = false
        }
        return true
    }
}

