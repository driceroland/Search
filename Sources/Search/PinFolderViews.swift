import SwiftUI

// A pin folder's heading among the pinned rows (see PinFolders.swift): a
// fold mark, a folder and its name, set in by how deep it is. A click folds
// or opens it; its menu renames, nests, makes one inside, or deletes it.
// With icons only, the name's first letter and the fold mark, the name in
// its tooltip, as a group's heading has it.

struct PinFolderHeading: View {
    @Environment(\.greys) private var greys
    @ObservedObject var browser: Browser
    /// For the row's size: a tab's own, roomier tabs and all.
    @ObservedObject var prefs: Preferences
    let folder: PinFolder
    let depth: Int
    var compact = false
    /// Not to be pressed: another space's rows passing in a swipe.
    var interactive = true
    /// A pin carried over it would go in.
    var target = false

    @State private var draft = ""
    @State private var hovering = false
    @State private var choosingColor = false
    @State private var spot = FolderPeek.Spot()
    @FocusState private var focused: Bool

    /// Set in by each level, as a group's tabs are under its name.
    static let indent: CGFloat = 14

    /// A heading's height: a tab row's, so a folder sits among the pins as
    /// one more of them; with icons only, a group heading's.
    static func height(_ prefs: Preferences, compact: Bool) -> CGFloat {
        compact ? GroupHeading.compactHeight : prefs.sideRow
    }

    /// The width a tab row gives its site's icon (SideRow's Mark).
    private var mark: CGFloat { prefs.roomyTabs ? 17 : 15 }

    private var editing: Bool { interactive && browser.editingPinFolder == folder.id }

    var body: some View {
        Group {
            if compact { short } else { long }
        }
        .background(RoundedRectangle(cornerRadius: compact ? 6 : (prefs.usesArcSidebar ? 10 : 9), style: .continuous)
            .fill(target ? greys.wash : (hovering ? greys.hover : (compact ? greys.tile : .clear))))
        .contentShape(RoundedRectangle(cornerRadius: compact ? 6 : (prefs.usesArcSidebar ? 10 : 9), style: .continuous))
        .onTapGesture { if interactive && !editing { browser.togglePinFolder(folder.id) } }
        .onHover { on in
            hovering = interactive && on
            // A look inside, folded, when it is asked for (FolderPeek.swift).
            if measured { FolderPeek.hover(on, folder: folder.id, view: spot.view, in: browser) }
        }
        // Only while it can open: off, the heading is what it always was.
        .background { if measured { FolderPeek.Holder(spot: spot) } }
        .onDisappear { if measured { FolderPeek.gone(folder.id, from: browser) } }
        .contextMenu { if interactive { menu } }
        .popover(isPresented: $choosingColor,
                 hangingFrom: prefs.sidePosition == .right ? .leading : .trailing) {
            ColourSwatches(selected: folder.paletteIndex ?? 0) {
                browser.setPinFolderColor(folder.id, to: $0)
            }
            .padding(16)
        }
        .accessibilityLabel(folder.name)
        .accessibilityValue(folder.paletteIndex.map { Spaces.colourNames[$0] } ?? "")
        .accessibilityHint(folder.collapsed ? "Folded folder" : "Folder")
    }

    private var short: some View {
        HStack(spacing: 2) {
            Text(folder.name.first.map { String($0).uppercased() } ?? "•")
                .font(.system(size: 9.5, weight: .semibold))
            Image(systemName: "chevron.down")
                .font(.system(size: 6.5, weight: .bold))
                .rotationEffect(.degrees(folder.collapsed ? -90 : 0))
        }
        .foregroundStyle(titleColour(hovering: hovering))
        .frame(maxWidth: .infinity)
        .frame(height: GroupHeading.compactHeight)
        // The peek says its name, and more.
        .help(peeks ? "" : folder.collapsed ? "\(folder.name) — folded" : (tip.isEmpty ? folder.name : "\(folder.name) — \(tip)"))
        .popover(isPresented: Binding(get: { editing }, set: { if !$0 { browser.editingPinFolder = nil } }),
                 hangingFrom: browser.prefs.sidePosition == .right ? .leading : .trailing) {
            field
                .frame(width: 160)
                .padding(10)
                .onAppear {
                    draft = folder.name
                }
        }
    }

    private var long: some View {
        let arc = prefs.usesArcSidebar
        return HStack(spacing: arc ? 10 : 6) {
            if arc {
                Group {
                    if GitHubPRs.isInbox(folder.feed) {
                        GitHubMark(size: mark * 0.85)
                    } else {
                        Image(systemName: glyph)
                            .font(.system(size: mark * 0.85, weight: .medium))
                    }
                }
                .foregroundStyle(folder.paletteIndex.map { Spaces.colours[$0] } ?? titleColour(hovering: hovering))
                .frame(width: mark, height: mark)
                if editing {
                    field
                } else {
                    Text(folder.name)
                        .font(.system(size: prefs.sideTitle, weight: .medium))
                        .foregroundStyle(titleColour(hovering: hovering))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: prefs.roomyTabs ? 9.5 : 8.5, weight: .semibold))
                    .rotationEffect(.degrees(folder.collapsed ? 0 : 90))
                    .frame(width: 10)
                HStack(spacing: 8) {
                    // The folder where a tab's icon is, as large; its name as a tab's title.
                    Group {
                        if GitHubPRs.isInbox(folder.feed) {
                            GitHubMark(size: mark * 0.8)
                        } else {
                            Image(systemName: glyph)
                                .font(.system(size: mark * 0.8))
                        }
                    }
                    .foregroundStyle(folder.paletteIndex.map { Spaces.colours[$0] } ?? titleColour(hovering: false))
                    .frame(width: mark, height: mark)
                    if editing {
                        field
                    } else {
                        Text(folder.name)
                            .font(.system(size: prefs.sideTitle, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(titleColour(hovering: false))
        .padding(.horizontal, 10)
        .padding(.leading, CGFloat(depth) * Self.indent)
        .overlay(alignment: .leading) {
            if arc, depth > 0 {
                PinFolderIndentGuides(depth: depth, mark: mark)
            }
        }
        .frame(height: Self.height(prefs, compact: false))
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(tip)
        .onChange(of: editing) { _, now in
            if now {
                draft = folder.name
            }
        }
        .onAppear {
            if editing {
                draft = folder.name
            }
        }
    }

    /// Peek into folded folders on, for a heading that is pressed: where it
    /// is, for its list (FolderPeek.swift).
    private var measured: Bool { interactive && prefs.pinFolderPeek }

    /// Its list can open, folded with pages of its own: the list names it.
    private var peeks: Bool { measured && !browser.folderPeek(folder.id).isEmpty }

    /// A live folder's mark is the feed's, open or folded alike.
    private var glyph: String {
        if folder.isLive { return "dot.radiowaves.up.forward" }
        return folder.collapsed ? "folder" : "folder.fill"
    }

    /// Soft grey by default; full ink with Settings › Appearance › Tabs ›
    /// High contrast text, as a tab's title is.
    private func titleColour(hovering: Bool) -> Color {
        if prefs.highContrastText { return Palette.ink }
        if prefs.usesArcSidebar { return hovering ? Palette.ink.opacity(0.92) : Palette.ink.opacity(0.76) }
        return hovering ? Palette.ink.opacity(0.7) : Palette.muted
    }

    /// A live folder's feed, or that its last fetch failed: nothing louder.
    private var tip: String {
        guard let feed = folder.feed else { return "" }
        if LiveFolders.failed.contains(folder.id) {
            return LiveFolders.why[folder.id].map { "Couldn’t refresh — \($0)" } ?? "Couldn’t refresh"
        }
        return feed.host() ?? feed.absoluteString
    }

    private var field: some View {
        TextField("Folder name", text: $draft)
            .textFieldStyle(.plain)
            .font(.system(size: prefs.sideTitle, weight: .medium))
            .keepsNameKeys($focused, while: { editing }, end: commit)
            .onSubmit(commit)
            .onExitCommand { browser.editingPinFolder = nil }
    }

    private func commit() {
        browser.renamePinFolder(folder.id, to: draft)
        browser.editingPinFolder = nil
    }

    @ViewBuilder
    private var menu: some View {
        let folders = browser.pinFolders
        Button("Rename Folder") { browser.editingPinFolder = folder.id }
        Button(folder.collapsed ? "Expand Folder" : "Collapse Folder") { browser.togglePinFolder(folder.id) }
        Button("Colour…") { choosingColor = true }
        if folder.isLive {
            Button("Refresh") { LiveFolders.refresh(folder.id, in: browser.spaceID) }
            if GitHubPRs.isInbox(folder.feed) {
                Button("Set GitHub Token…") {
                    GitHubPRs.askToken { saved in
                        if saved { LiveFolders.refresh(folder.id, in: browser.spaceID) }
                    }
                }
                if GitHubToken.hint() != nil {
                    Button("Forget GitHub Token") { GitHubToken.forget() }
                }
            }
        } else {
            Button("New Folder Inside") { browser.newPinFolder(in: folder.id) }
                .disabled(!PinTree.canMake(in: folder.id, in: folders))
            Button("New Live Folder Inside…") { LiveFolders.ask(for: browser, in: folder.id) }
                .disabled(!PinTree.canMake(in: folder.id, in: folders))
        }
        Menu("Move Folder To") {
            Button("Top of Pinned Rows") { browser.movePinFolder(folder.id, into: nil) }
                .disabled(folder.parent == nil)
            let others = PinFolderMenu.entries(folders).filter { $0.folder.id != folder.id }
            if !others.isEmpty { Divider() }
            ForEach(others, id: \.folder.id) { entry in
                Button(entry.title) { browser.movePinFolder(folder.id, into: entry.folder.id) }
                    .disabled(folder.parent == entry.folder.id || !PinTree.canMove(folder.id, into: entry.folder.id, in: folders))
            }
        }
        if browser.showsSpaces && browser.prefs.showsPinFolders {
            Menu("Move Folder to Space") {
                ForEach(browser.spaces.filter { $0.id != browser.spaceID }) { space in
                    Button {
                        browser.move(pinFolder: folder.id, toSpace: space.id)
                    } label: {
                        Label(space.name, systemImage: space.symbol)
                    }
                }
                if browser.spaces.count > 1 { Divider() }
                Button("New Space…") {
                    browser.askForSpace { space in
                        browser.move(pinFolder: folder.id, toSpace: space.id) {
                            browser.switchSpace(to: space.id)
                        }
                    }
                }
            }
            .help("Pages moved to a Space with different sign-ins reopen there.")
        }
        Divider()
        Button("Delete Folder") { browser.deletePinFolder(folder.id) }
        if !folder.isLive && browser.hasPins(inFolder: folder.id) {
            Button("Delete Folder and Pins") { browser.deletePinFolder(folder.id, deletingPins: true) }
        }
    }
}

extension PinFolder {
    /// An index from a newer palette stays in the file but draws as None.
    var paletteIndex: Int? {
        guard let color, color > 0, Spaces.colours.indices.contains(color) else { return nil }
        return color
    }
}

/// Subtle vertical indent lines drawn inside nested Arc-style pin folders.
struct PinFolderIndentGuides: View {
    let depth: Int
    let mark: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(0..<depth, id: \.self) { level in
                Rectangle()
                    .fill(Palette.hairline.opacity(0.7))
                    .frame(width: 1)
                    .padding(.leading, 10 + mark / 2 + CGFloat(level) * PinFolderHeading.indent)
            }
        }
        .allowsHitTesting(false)
    }
}

/// One piece of a folder's background. As in GroupBand, bridge the gap
/// between rows without changing the size or hit area of any of them.
struct PinFolderBand: Equatable {
    let folder: UUID
    let color: Int
    let first: Bool
    var last = true

    /// Walk the visible rows once. A nested folder with a color of its
    /// own replaces its parent's tint until the next sibling. Use depth
    /// rather than parent IDs: a folded branch can still show its active pin.
    static func pieces(_ lines: [PinRowLine]) -> [UUID: Self] {
        var stack: [(depth: Int, folder: UUID, color: Int)] = []
        var pieces: [UUID: Self] = [:]
        var previous: UUID?
        for line in lines {
            while let top = stack.last, top.depth >= line.depth { stack.removeLast() }
            if case .folder(let folder, let depth) = line, let color = folder.paletteIndex {
                stack.append((depth, folder.id, color))
            }
            guard let top = stack.last else { previous = nil; continue }
            let joins = previous.flatMap { pieces[$0]?.folder } == top.folder
            if joins, let previous { pieces[previous]?.last = false }
            pieces[line.id] = Self(folder: top.folder, color: top.color, first: !joins)
            previous = line.id
        }
        return pieces
    }

    @ViewBuilder
    func background(compact: Bool, dark: Bool, gap: CGFloat) -> some View {
        if let opacity = Spaces.wash(color, dark: dark) {
            let radius: CGFloat = compact ? 6 : 9
            UnevenRoundedRectangle(topLeadingRadius: first ? radius : 0,
                                   bottomLeadingRadius: last ? radius : 0,
                                   bottomTrailingRadius: last ? radius : 0,
                                   topTrailingRadius: first ? radius : 0, style: .continuous)
                .fill(Spaces.colours[color].opacity(opacity))
                .padding(.bottom, last ? 0 : -gap)
                .allowsHitTesting(false)
        }
    }
}

/// One post of a live folder (LiveFolders.swift): its title, set in under
/// the folder's heading. A click opens it in a new tab; it is never a pin,
/// and nothing carries it. With icons only, a tile with the post's title in
/// its tooltip.
struct FeedItemRow: View {
    @Environment(\.greys) private var greys
    @Environment(\.colorScheme) private var scheme
    let browser: Browser
    @ObservedObject var prefs: Preferences
    let item: FeedItem
    let depth: Int
    var compact = false
    var interactive = true

    @State private var hovering = false

    private var isPullRequest: Bool { item.state != nil || item.role != nil }

    /// The colour of the inbox role's small tag: review blue, assigned
    /// orange, authored violet, involved grey.
    private var roleColour: Color {
        let dark = scheme == .dark
        switch item.role {
        case .review: return Color(hex: dark ? "#58a6ff" : "#0969da")
        case .assigned: return Color(hex: dark ? "#f0883e" : "#bc4c00")
        case .authored: return Color(hex: dark ? "#ab7df8" : "#8250df")
        case .involved: return Color(hex: dark ? "#9198a1" : "#59636e")
        case nil: return Palette.muted
        }
    }

    /// "owner/repo#123", for a GitHub pull request's tooltip.
    private var pullName: String {
        guard let path = PullRequestStatus.path(for: item.link) else { return item.link.absoluteString }
        let parts = path.split(separator: "/")
        guard parts.count >= 4, parts[2] == "pull" else { return item.link.absoluteString }
        return "\(parts[0])/\(parts[1])#\(parts[3])"
    }

    private var stateWord: String? {
        guard let state = item.state else { return nil }
        switch state {
        case .open: return "Open"
        case .draft: return "Draft"
        case .merged: return "Merged"
        case .closed: return "Closed"
        }
    }

    private var tip: String {
        guard isPullRequest else { return compact ? item.title : item.link.absoluteString }
        return [item.title, item.role?.detail, stateWord, pullName].compactMap { $0 }.joined(separator: " · ")
    }

    private var readAloud: String {
        guard isPullRequest else { return item.title }
        return [item.title, item.role?.detail, stateWord].compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        Group {
            if compact {
                if let state = item.state {
                    PullRequestSign(state: state)
                        .frame(width: Metrics.iconTile, height: Metrics.iconTile)
                } else {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11))
                        .frame(width: Metrics.iconTile, height: Metrics.iconTile)
                }
            } else {
                HStack(spacing: 8) {
                    if let state = item.state {
                        PullRequestSign(state: state)
                            .frame(width: 15, height: 15)
                    } else {
                        Image(systemName: "doc.text")
                            .font(.system(size: 10))
                            .frame(width: 15)
                    }
                    Text(item.title)
                        .font(.system(size: prefs.sideTitle))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if let role = item.role {
                        Text(role.label)
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(roleColour)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(roleColour.opacity(scheme == .dark ? 0.2 : 0.12)))
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 10)
                .padding(.leading, CGFloat(depth) * PinFolderHeading.indent)
                .frame(height: prefs.sideRow)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(prefs.highContrastText || hovering ? Palette.ink : Palette.ink.opacity(0.75))
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(hovering ? greys.hover : .clear))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onTapGesture { if interactive { browser.openFeedItem(item) } }
        .onHover { hovering = interactive && $0 }
        .help(tip)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(readAloud)
        .accessibilityAddTraits(.isLink)
    }
}

/// The folders as a menu lists them: in drawn order, each set in under the
/// one that holds it.
enum PinFolderMenu {
    struct Entry { let folder: PinFolder; let title: String }

    /// A live folder is left out: nothing is moved into one.
    static func entries(_ folders: [PinFolder]) -> [Entry] {
        let open = folders.filter { !$0.isLive }.map { folder -> PinFolder in
            var folder = folder
            folder.collapsed = false
            return folder
        }
        return PinTree.lines(pins: [], folders: open).compactMap { line in
            guard case .folder(let folder, let depth) = line else { return nil }
            return Entry(folder: folder, title: String(repeating: "    ", count: depth) + folder.name)
        }
    }
}

/// Where each line of the pinned rows was drawn, for where a pin let go
/// among them goes. Kept outside SwiftUI's state: measuring redraws nothing.
final class PinLineFrames {
    var rects: [UUID: CGRect] = [:]
}
