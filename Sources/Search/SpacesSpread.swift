import SwiftUI

// Every space's column at once, side by side beside the column, from a button
// at its foot (Preferences.spreadDoor). Each space keeps its own colour, so
// the panels read as the columns they stand for; a gap between each lets the
// window's ground through. A click on a tab goes to it, in its space, and
// puts them away; a click on a space's name goes to that space.

/// The button at the column's foot: the spaces laid out, or put away.
struct SpreadDoor: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences

    init(browser: Browser) {
        self.browser = browser
        self.prefs = browser.prefs
    }

    var body: some View {
        if browser.showsSpaces && prefs.showsSpreadDoor {
            Door(icon: "rectangle.split.3x1", on: browser.spacesSpread,
                 help: browser.spacesSpread ? "Put the spaces away" : "Every space side by side") {
                browser.toggleSpacesSpread()
            }
            .accessibilityLabel("Every space side by side")
        }
    }
}

extension Browser {
    func toggleSpacesSpread() {
        withAnimation(Motion.glide) { spacesSpread.toggle() }
    }

    /// Tab `id` of space `space` in front, and the spaces put away. Its
    /// space taken at once, not slid in: the panels already showed where it
    /// lies.
    func openFromSpread(_ id: UUID, in space: UUID) {
        withAnimation(Motion.glide) { spacesSpread = false }
        if space != spaceID { switchSpace(to: space) }
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        select(tab, floatPrevious: false)
    }

    /// Space `id` to where space `target` is, in the panels: within its own
    /// profile only, as the space's menu moves it.
    func moveSpaceInSpread(_ id: UUID, onto target: UUID) {
        guard id != target, let to = spaces.firstIndex(where: { $0.id == target }),
              let moved = spaces.first(where: { $0.id == id }),
              spaces[to].profileID == moved.profileID else { return }
        moveSpace(id, to: to)
    }

    /// Space `space` on screen, as its button would take it, and the spaces
    /// put away.
    func goFromSpread(to space: UUID) {
        withAnimation(Motion.glide) { spacesSpread = false }
        if space != spaceID { switchSpace(to: space) }
    }
}

/// The tray down the window's edge, then the panels, one per space, all
/// alike, in an order a panel dragged among them changes. Over the column, which
/// is one of the panels while they are out.
struct SpacesSpread: View {
    @ObservedObject var browser: Browser
    /// The panel being dragged to another place, while it is.
    @State private var dragging: UUID?
    var onRight = false
    /// At least the column's width, so none of it shows past the panels.
    var least: CGFloat = 0

    static let panelWidth: CGFloat = 200
    static let gap: CGFloat = 10

    var body: some View {
        HStack(spacing: 0) {
            if onRight {
                panels
                SpreadTray(browser: browser)
            } else {
                SpreadTray(browser: browser)
                panels
            }
        }
        .frame(minWidth: least, maxHeight: .infinity, alignment: onRight ? .trailing : .leading)
        .background(Palette.frame)
        .onExitCommand { browser.toggleSpacesSpread() }
    }

    private var panels: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .center, spacing: SpacesSpread.gap) {
                ForEach(browser.spaces) { space in
                    SpreadPanel(browser: browser, space: space)
                        .frame(width: SpacesSpread.panelWidth)
                        .frame(maxHeight: .infinity)
                        // Where it was taken from, faint while it is carried.
                        .opacity(dragging == space.id ? 0.4 : 1)
                        .onDrag {
                            dragging = space.id
                            return NSItemProvider(object: space.id.uuidString as NSString)
                        }
                        .onDrop(of: [.text], delegate: SpreadDrop(browser: browser, target: space.id, dragging: $dragging))
                }
            }
            .padding(.trailing, SpacesSpread.gap)
            .padding(.leading, onRight ? SpacesSpread.gap : 0)
            .padding(.vertical, Metrics.cardGap)
        }
        .defaultScrollAnchor(onRight ? .trailing : .leading)
        // Let go anywhere else among them: nothing more moves.
        .onDrop(of: [.text], delegate: SpreadDrop(browser: browser, target: nil, dragging: $dragging))
    }
}

/// A panel carried over another: the two change places as it comes, and
/// the order stays where it is let go. Each step is a move of the space's
/// own (Browser.moveSpace): written to spaces.json as the user's order, and
/// so to sync and iCloud, as the space's Move Left and Move Right are.
private struct SpreadDrop: DropDelegate {
    let browser: Browser
    /// The panel under the pointer; nil for the ground between them.
    let target: UUID?
    @Binding var dragging: UUID?

    func dropEntered(info: DropInfo) {
        guard let dragging, let target else { return }
        withAnimation(Motion.settle) { browser.moveSpaceInSpread(dragging, onto: target) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }
}

/// The browser's own places, down the window's edge beside the panels, each
/// a large icon with its name: top to bottom, under the window's buttons.
/// At its foot, where the column has it, the button that puts the panels away.
private struct SpreadTray: View {
    @ObservedObject var browser: Browser

    static let width: CGFloat = 84

    var body: some View {
        VStack(spacing: 4) {
            // The panels are the spaces, so it is the one picked; a click
            // is the spaces' menu, as the space's button at the foot gives.
            TrayButton(icon: "square.on.square", label: "Spaces", on: true) { SpaceMenu.show(for: browser) }
            TrayButton(icon: "bookmark", label: "Bookmarks") { open(.bookmarks) }
            TrayButton(icon: "arrow.down.circle", label: "Downloads") { open(.downloads) }
            TrayButton(icon: "gearshape", label: "Settings") { open(.settings) }
            Spacer(minLength: 0)
            Door(icon: "rectangle.split.3x1", on: true, help: "Put the spaces away") {
                browser.toggleSpacesSpread()
            }
            .accessibilityLabel("Put the spaces away")
            .padding(.bottom, 10)
        }
        // Clear of the window's buttons, which stay in the corner above.
        .padding(.top, browser.fullScreen ? Metrics.cardGap : Metrics.strip + 6)
        .frame(width: SpreadTray.width)
        .frame(maxHeight: .infinity)
    }

    /// One of Search's own pages, in a tab, and the panels put away to show it.
    private func open(_ kind: InternalPage.Kind) {
        withAnimation(Motion.glide) { browser.spacesSpread = false }
        _ = browser.show(InternalPage(kind))
    }
}

/// A place in the tray: a large icon, its name under it.
private struct TrayButton: View {
    let icon: String
    let label: String
    var on = false
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .regular))
                    .frame(height: 22)
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(on || hovering ? Palette.ink : Palette.ink.opacity(0.65))
            .frame(width: SpreadTray.width - 16, height: 56)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(on ? Palette.wash : hovering ? Palette.hover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One space as a column of its own: its name at the top, then its tabs,
/// the one in front on a wash, all on its own colour.
private struct SpreadPanel: View {
    @ObservedObject var browser: Browser
    let space: Space
    @State private var hoveringName = false

    /// Its tabs: the column's own for the space on screen, as it was left
    /// for any other. Blank tabs are left out: there is nothing to go back to.
    private var row: Parked {
        space.id == browser.spaceID
            ? Parked(tabs: browser.tabs, active: browser.activeID, splits: browser.splits, groups: browser.tabGroups)
            : browser.parked[space.id] ?? Parked(tabs: [], active: nil)
    }

    var body: some View {
        let row = self.row
        let tabs = row.tabs.filter { !$0.isBlank }
        VStack(alignment: .leading, spacing: 6) {
            Button { browser.goFromSpread(to: space.id) } label: {
                HStack(spacing: 6) {
                    Image(systemName: space.symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(space.tint ?? Palette.ink)
                    Text(space.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if space.id == browser.spaceID {
                        Text("Here")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(hoveringName ? Palette.hover.opacity(0.6) : .clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringName = $0 }
            .help("Go to \(space.name)")

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(tabs, id: \.id) { tab in
                        SpreadRow(tab: tab, live: tab.id == row.active) {
                            browser.openFromSpread(tab.id, in: space.id)
                        }
                    }
                    if tabs.isEmpty {
                        Text("No tabs")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.muted)
                            .padding(.horizontal, 8)
                            .padding(.top, 4)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Palette.ground)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill((space.tint ?? Palette.ink).opacity(space.tint == nil ? 0.03 : 0.16))
                )
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(space.id == browser.spaceID ? (space.tint ?? Palette.ink).opacity(0.35) : Palette.hairline,
                              lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(space.name)
    }
}

/// A tab in a space's panel: its icon and title, as in the column.
private struct SpreadRow: View {
    @ObservedObject var tab: Tab
    let live: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 7) {
                Mark(icon: tab.icon, letter: tab.monogram, size: 15)
                Text(tab.label)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(live ? Palette.ground.opacity(0.85) : hovering ? Palette.hover.opacity(0.6) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tab.label)
        .accessibilityAddTraits(live ? .isSelected : [])
    }
}
