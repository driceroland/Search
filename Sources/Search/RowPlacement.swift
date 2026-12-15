import SwiftUI

/// A place in the displayed row. Keep IDs, not indices: a tab can close
/// between showing the line and releasing the mouse.
struct RowPlacement: Equatable {
    enum Destination: Equatable {
        case member(GroupDropTarget)
        case loose(before: UUID?)
        case group(before: UUID?)
        case pinFolder(PinTree.Place)
    }
    let destination: Destination
    let line: DropLine
}

/// Measured before applying any offset to the carried item. Down the column
/// these places come directly from the plan, including rows off screen.
struct RowDropLayout {
    let vertical: Bool
    private let bounds: CGRect
    private let sections: [(group: TabGroup, title: CGRect, members: [GroupDropFrame])]
    private let loose: [(key: UUID, value: CGRect)]

    init(vertical: Bool, groups: [TabGroup], frames: [UUID: GroupDropFrame], loose: [UUID: CGRect]) {
        self.vertical = vertical
        func start(_ rect: CGRect) -> CGFloat { vertical ? rect.minY : rect.minX }
        bounds = (frames.values.map(\.rect) + loose.values).reduce(CGRect.null) { $0.union($1) }
        let members = Dictionary(grouping: frames.values.filter { $0.tab != nil }, by: \.group)
        sections = groups.compactMap { group in
            guard let title = frames[group.id]?.rect else { return nil }
            return (group, title, (members[group.id] ?? []).sorted { start($0.rect) < start($1.rect) })
        }
        self.loose = loose.sorted { start($0.value) < start($1.value) }
    }

    func resolve(at point: CGPoint, heading: Bool, memberInset: CGFloat = 0) -> RowPlacement? {
        func start(_ rect: CGRect) -> CGFloat { vertical ? rect.minY : rect.minX }
        func end(_ rect: CGRect) -> CGFloat { vertical ? rect.maxY : rect.maxX }
        func middle(_ rect: CGRect) -> CGFloat { vertical ? rect.midY : rect.midX }
        let position = vertical ? point.y : point.x
        guard !bounds.isNull, vertical ? (bounds.minX...bounds.maxX).contains(point.x)
                                       : (bounds.minY...bounds.maxY).contains(point.y) else { return nil }
        var last: UUID?
        for (group, title, tabs) in sections {
            let foot = tabs.last?.rect ?? title
            last = tabs.last?.tab ?? group.id
            if heading {
                if position < (start(title) + end(foot)) / 2 {
                    return RowPlacement(destination: .group(before: group.id), line: .init(id: group.id, after: false))
                }
            } else if position >= start(title), position <= end(foot) {
                // The margin alongside the children is outside their group.
                // It remains a usable way out when the group fills the column.
                if vertical, position > end(title), point.x < bounds.minX + memberInset { continue }
                // A heading takes a tab at the end, including when folded.
                if !group.collapsed, position >= end(title),
                   let next = tabs.first(where: { position < middle($0.rect) }), let id = next.tab {
                    return RowPlacement(destination: .member(.init(group: group.id, member: id)),
                                        line: .init(id: id, after: false, depth: 1))
                }
                return RowPlacement(destination: .member(.init(group: group.id)),
                                    line: .init(id: last ?? group.id, after: true, depth: 1))
            }
        }
        if heading {
            return last.map { RowPlacement(destination: .group(before: nil), line: .init(id: $0, after: true)) }
        }
        // The model keeps groups together, followed by loose tabs. A gap
        // between groups means ungroup at the first loose tab, not interleave.
        if let next = loose.first(where: { position < middle($0.value) }) {
            return RowPlacement(destination: .loose(before: next.key), line: .init(id: next.key, after: false))
        }
        return (loose.last?.key ?? last).map {
            RowPlacement(destination: .loose(before: nil), line: .init(id: $0, after: true))
        }
    }
}

/// The mark belongs to the stationary place, outside the view that follows
/// the hand. Drawing it does not change the frame used for hit testing.
struct DropLine: Equatable {
    let id: UUID
    let after: Bool
    var depth = 0
}

struct RowDropMark: ViewModifier {
    let line: DropLine?
    let id: UUID
    var compact = false
    var gap: CGFloat = 0

    func body(content: Content) -> some View {
        let after = line?.after == true
        content.overlay(alignment: after ? .bottom : .top) {
            if let line, line.id == id {
                Capsule().fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.leading, compact ? 0 : CGFloat(line.depth) * PinFolderHeading.indent)
                    .padding(.horizontal, 4)
                    .offset(y: (after ? 1 : -1) * gap / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct RowPlacementGesture {
    enum Source {
        case tab(Tab)
        case group(UUID)

        var isHeading: Bool {
            if case .group = self { return true }
            return false
        }
    }

    /// A listed pin or a loose tab without groups keeps its usual drag
    /// unless Option was down at pickup.
    let moves: Bool
    let preview: (CGPoint?, Bool) -> Void
    let commit: (Bool) -> Void

    @MainActor
    init(browser: Browser, source: Source, moves: Bool = true, shown: Binding<RowPlacement?>,
         resolve: @escaping (CGPoint, Bool) -> RowPlacement?) {
        self.moves = moves
        preview = { point, copying in
            let outside = browser.isPastEdge(TabDrag.shared.pointer(in: browser))
            var next = outside ? nil : point.flatMap { resolve($0, copying) }
            switch (source, next?.destination) {
            case (_, nil), (_, .pinFolder): break // The folder resolver checks all carried tabs.
            case (.group(let id), _):
                if copying && !browser.canCopy(browser.tabs(in: id)) { next = nil }
            case (.tab(let tab), let destination):
                lazy var carried = browser.carried(with: tab)
                if copying && !browser.canCopy(carried) { next = nil }
                if case .member = destination, tab.shy || (!browser.selectedTabIDs.isEmpty && carried.contains(where: \.shy)) {
                    next = nil
                }
            }
            if next != shown.wrappedValue { shown.wrappedValue = next }
        }
        commit = { copy in
            guard let place = shown.wrappedValue, !browser.isPastEdge(TabDrag.shared.pointer(in: browser)) else { return }
            withAnimation(Motion.settle) {
                switch source {
                case .group(let group):
                    guard case .group(let before) = place.destination else { return }
                    browser.placeGroup(group, before: before, copying: copy)
                case .tab(let tab):
                    browser.placeTab(tab, at: place.destination, copying: copy)
                }
            }
        }
    }
}
