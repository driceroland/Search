import Foundation
import SwiftUI

// Folders among the pinned rows, as the column and the menus use them (see
// PinFolders.swift for what they are and where they are kept). Only rows of
// this space's own go in one; the row's order on disk is the order drawn.

/// One line of the pinned rows as the column draws it.
enum PinRowLine: Identifiable {
    case folder(PinFolder, depth: Int)
    case pin(Tab, depth: Int)
    /// A live folder's post (LiveFolders.swift).
    case item(FeedItem, folder: UUID, depth: Int)

    var id: UUID {
        switch self {
        case .folder(let folder, _): folder.id
        case .pin(let tab, _): tab.id
        case .item(let item, _, _): item.id
        }
    }

    var depth: Int {
        switch self {
        case .folder(_, let depth), .pin(_, let depth), .item(_, _, let depth): depth
        }
    }

    /// For the bench: what it is, how far in, and what it says.
    @MainActor var described: [Any] {
        switch self {
        case .folder(let folder, let depth): ["folder", depth, folder.name, folder.collapsed]
        case .pin(let tab, let depth): ["pin", depth, tab.name ?? tab.title, false]
        case .item(let item, _, let depth): ["item", depth, item.title, false]
        }
    }
}

extension Browser {
    /// This space's pin folders. None in a private window, which keeps no
    /// pins: its home space's folders showed there, empty (#1930).
    var pinFolders: [PinFolder] { privateWindow ? [] : PinFolders.folders(spaceID) }

    /// Whether the pinned rows are drawn in folders now: the switch on, the
    /// rows shown, and a folder to draw. With none, the rows are drawn as
    /// they always were.
    var showsPinFolderRows: Bool { prefs.showsPinFolders && !pinFolders.isEmpty && !hidesPins }

    /// The pinned rows as drawn, folders and all.
    func pinRowLines() -> [PinRowLine] {
        Browser.pinRowLines(listedPins, folders: pinFolders, showing: activeID, keeps: prefs.folderKeeps)
    }

    /// `showing`: the tab in front, drawn even inside a folded folder.
    /// `keeps`: Settings › Spaces & Pins › Open pins stay under a folded
    /// folder; the pins open there (Tab.keptInView), or only the one used
    /// last, are drawn under its heading too. Off, nothing is worked out
    /// for it.
    static func pinRowLines(_ rows: [Tab], folders: [PinFolder], showing: Tab.ID?, keeps: FolderKeeps = .none) -> [PinRowLine] {
        let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var kept: Set<UUID> = keeps == .none ? [] : Set(rows.filter(\.keptInView).map(\.id))
        if keeps == .last {
            kept = PinTree.lastKept(kept, pins: rows.map { ($0.id, $0.everywhere ? nil : $0.pinFolder, $0.looked ? $0.touched : nil) },
                                    folders: folders, showing: showing)
        }
        return PinTree.lines(pins: rows.map { ($0.id, $0.everywhere ? nil : $0.pinFolder) },
                             folders: folders, showing: showing, kept: kept, pinID: { byID[$0]?.pinID ?? $0 })
            .compactMap { line -> PinRowLine? in
                switch line {
                case .folder(let folder, let depth): return .folder(folder, depth: depth)
                case .pin(let id, let depth): return byID[id].map { .pin($0, depth: depth) }
                case .item(let item, let folder, let depth): return .item(item, folder: folder, depth: depth)
                }
            }
    }

    /// A folded folder's pages as its peek lists them (PinTree.peek), none
    /// while Settings › Spaces & Pins › Peek into folded folders is off. A
    /// page on screen is being looked at now, as the session counts it.
    func folderPeek(_ id: UUID) -> [Tab] {
        guard prefs.pinFolderPeek, showsPinFolderRows else { return [] }
        let rows = listedPins.filter { !$0.everywhere }
        let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let visible = visibleTabIDs
        let now = Date()
        let pins = rows.map { tab -> (id: UUID, folder: UUID?, looked: Date?) in
            let looked: Date? = visible.contains(tab.id) ? now : (tab.looked ? tab.touched : nil)
            return (tab.id, tab.pinFolder, looked)
        }
        return PinTree.peek(id, pins: pins, folders: pinFolders).compactMap { byID[$0] }
    }

    /// A row's pins with the rows in the order their folders draw them:
    /// the squares as they are, the rows every space shows first (see
    /// keepBlocks), then this space's own in folder order, then the rest.
    static func arrangedPins(_ row: [Tab], folders: [PinFolder]) -> [Tab] {
        let pinned = row.filter { $0.pin != nil && !$0.shy }
        let loose = row.filter { $0.pin == nil || $0.shy }
        let rows = pinned.filter(\.listed)
        let own = rows.filter { !$0.everywhere }
        let byID = Dictionary(own.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let ordered = PinTree.orderedIDs(own.map { ($0.id, $0.pinFolder) }, folders: folders,
                                         pinID: { byID[$0]?.pinID ?? $0 }).compactMap { byID[$0] }
        return pinned.filter { !$0.listed } + rows.filter(\.everywhere) + ordered + loose
    }

    /// The row put in folder order, when it isn't.
    func arrangePinFolders() {
        guard prefs.pinFolders else { return }
        let row = Browser.arrangedPins(tabs, folders: pinFolders)
        rearrangeTabs(row)
    }

    func savePinFolders(_ folders: [PinFolder]) {
        // A private window sees none (pinFolders), so whatever it would
        // write is the home space's folders less all of them.
        guard !privateWindow else { return }
        objectWillChange.send()
        PinFolders.set(spaceID, folders, from: self)
    }

    /// Whether a pin can go in a folder: a row of this space's own.
    func takesFolder(_ tab: Tab) -> Bool {
        // A split pinned whole stays at the top of the rows: a folder's
        // lines hold one page each.
        tab.pin != nil && tab.listed && !tab.everywhere && !tab.shy && pinnedPair(of: tab) == nil
    }

    /// New Folder: inside `parent`, or beside `tab` in the folder it is in,
    /// holding it. Its name arrives selected, as a new group's does, unless
    /// `rename` is false. Nil when no folder may be made there.
    @discardableResult
    func newPinFolder(named name: String = "New Folder", in parent: UUID? = nil, holding tab: Tab? = nil,
                      rename: Bool = true) -> UUID? {
        guard !privateWindow else { return nil }
        var folders = pinFolders
        if let tab, !takesFolder(tab) { return nil }
        let asked = parent != nil
        var parent = parent ?? tab?.pinFolder
        if let at = parent, !folders.contains(where: { $0.id == at }) { parent = nil }
        // Beside a pin in the deepest folder there is: one level up. Asked
        // for inside that folder: none.
        if let at = parent, !PinTree.canMake(in: at, in: folders) {
            if asked { return nil }
            parent = folders.first { $0.id == at }?.parent
        }
        guard PinTree.canMake(in: parent, in: folders) else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let made = PinFolder(id: UUID(), name: trimmed.isEmpty ? "New Folder" : trimmed, parent: parent)
        folders.append(made)
        savePinFolders(folders)
        if let tab {
            movePin(tab, into: made.id)
        } else {
            arrangePinFolders()
            writeSession(now: true)
        }
        if rename { editingPinFolder = made.id }
        return made.id
    }

    func renamePinFolder(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var folders = pinFolders
        guard !trimmed.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = String(trimmed.prefix(200))
        savePinFolders(folders)
    }

    func setPinFolderColor(_ id: UUID, to index: Int) {
        guard Spaces.colours.indices.contains(index) else { return }
        var folders = pinFolders
        let color = index == 0 ? nil : index
        guard let at = folders.firstIndex(where: { $0.id == id }), folders[at].color != color else { return }
        folders[at].color = color
        savePinFolders(folders)
    }

    /// Folded or opened, here and in every window.
    func setPinFolderFolded(_ id: UUID, _ folded: Bool) {
        var folders = pinFolders
        guard let index = folders.firstIndex(where: { $0.id == id }), folders[index].collapsed != folded else { return }
        folders[index].collapsed = folded
        if !prefs.sidebar {
            withAnimation(Motion.glide) { savePinFolders(folders) }
        } else {
            savePinFolders(folders)
        }
    }

    func togglePinFolder(_ id: UUID) {
        guard let folder = pinFolders.first(where: { $0.id == id }) else { return }
        setPinFolderFolded(id, !folder.collapsed)
    }

    /// All folder IDs in the subtree rooted at `id` (the folder itself plus
    /// every nested subfolder inside it).
    func pinFolderSubtree(_ id: UUID) -> Set<UUID> {
        PinTree.subtree(id, in: pinFolders).union([id])
    }

    /// Whether `id` or any nested subfolder inside it currently holds a pinned tab.
    func hasPins(inFolder id: UUID) -> Bool {
        let subtree = pinFolderSubtree(id)
        return tabs.contains { $0.pin != nil && $0.pinFolder.map(subtree.contains) == true }
    }

    /// Delete Folder: by default what it held (subfolders and pins) moves up
    /// into its parent folder and no pin is closed. With `deletingPins: true`
    /// (#2006), the folder, any nested subfolders, and every pinned tab inside
    /// them are deleted together as one batch for ⇧⌘T.
    func deletePinFolder(_ id: UUID, deletingPins: Bool = false) {
        let folders = pinFolders
        guard let gone = folders.first(where: { $0.id == id }) else { return }
        if !deletingPins {
            if editingPinFolder == id { editingPinFolder = nil }
            LiveFolders.forget(id)
            savePinFolders(PinTree.removing(id, folders: folders, pins: []).folders)
            for tab in tabs where tab.pinFolder == id { tab.pinFolder = gone.parent }
            arrangePinFolders()
            writeSession(now: true)
            return
        }
        let subtree = pinFolderSubtree(id)
        if let editing = editingPinFolder, subtree.contains(editing) { editingPinFolder = nil }
        for removed in subtree { LiveFolders.forget(removed) }
        savePinFolders(folders.filter { !subtree.contains($0.id) })
        let doomed = tabs.filter { $0.pin != nil && $0.pinFolder.map(subtree.contains) == true }
        let onScreen = visibleTabIDs
        closingTogether(.tabs) { _ in
            // Close background pins first so nothing inside the folder wakes
            // only to be closed right after.
            for tab in doomed where !onScreen.contains(tab.id) && tabs.contains(where: { $0.id == tab.id }) {
                deletePin(tab)
            }
            for tab in doomed where onScreen.contains(tab.id) && tabs.contains(where: { $0.id == tab.id }) {
                deletePin(tab)
            }
        }
        arrangePinFolders()
        writeSession(now: true)
    }

    /// A folder into another (nil: the top), if it fits there.
    func movePinFolder(_ id: UUID, into parent: UUID?) {
        guard let folder = pinFolders.first(where: { $0.id == id }), folder.parent != parent else { return }
        movePinFolder(id, to: .init(parent: parent))
    }

    /// Resolve the visible tab to a permanent sibling pin. A split is one
    /// target and stays together, even when it is the last row.
    func movePinFolder(_ id: UUID, to place: PinTree.FolderPlace) {
        let folders = pinFolders
        let siblings = listedPins.filter { $0.pinFolder == place.parent }
        var previous = siblings.last?.pinID
        if let pin = place.pin {
            guard let index = siblings.firstIndex(where: { $0.id == pin }) else { return }
            if place.after {
                let split = pinnedPair(of: siblings[index])
                previous = split.flatMap { pair in siblings.last { pair.contains($0.id) } }?.pinID ?? siblings[index].pinID
            } else {
                previous = siblings.prefix(index).last?.pinID
            }
        }
        let moved = PinTree.moving(id, to: place, in: folders, afterPin: previous)
        guard moved != folders else { return }
        undoableMove {
            savePinFolders(moved)
            arrangePinFolders()
            writeSession(now: true)
        }
    }

    /// Pinned rows let go right above a folder, in the one it is in (#2911).
    func movePins(_ pins: [Tab], above target: UUID) {
        let ids = Set(pins.map(\.id))
        let moving = tabs.filter { ids.contains($0.id) && takesFolder($0) }
        guard let last = moving.last?.pinID, let parent = pinFolders.first(where: { $0.id == target }).map(\.parent) else { return }
        // Not listedPins, which has none with the tabs across the top.
        let siblings = tabs.filter {
            $0.pin != nil && $0.listed && !$0.everywhere && !$0.shy && $0.pinFolder == parent && !ids.contains($0.id)
        }
        let keys = Set(siblings.compactMap(\.pinID))
        undoableMove {
            // The gap it stands in once the pins carried have left theirs.
            let left = PinTree.leaving(Set(moving.compactMap(\.pinID)), in: Pins.defs(spaceID), folders: pinFolders)
            let key = left.first { $0.id == target }?.afterPin.flatMap { keys.contains($0) ? $0 : nil }
            if let key, let over = siblings.last(where: { $0.pinID == key }) {
                movePins(moving, into: parent, anchor: over.id, after: true)
            } else {
                movePins(moving, into: parent, anchor: siblings.first?.id)
            }
            savePinFolders(PinTree.putting(last, above: target, after: key, siblings: keys, in: pinFolders))
            arrangePinFolders()
            writeSession(now: true)
        }
    }

    /// A pinned row into a folder (nil: the top), beside `anchor`, or at the
    /// end of that folder's pins (see movePins).
    func movePin(_ tab: Tab, into folder: UUID?, anchor: Tab.ID? = nil, after: Bool = false) {
        movePins([tab], into: folder, anchor: anchor, after: after)
    }

    /// A pin let go at a place the column worked out (PinTree.place).
    /// Carried with the other rows picked with it (see carried), they all
    /// go, in their order (idea 1092).
    func movePin(_ tab: Tab, to place: PinTree.Place) {
        if let folder = place.before { return movePins(carried(with: tab), above: folder) }
        movePins(carried(with: tab), into: place.folder, anchor: place.anchor, after: place.after)
    }
}

extension Browser {
    /// The strip has no separate row setting. Keep squares and shared pins
    /// ahead of this space's tree, using just one representative per split.
    var topPinLines: [PinRowLine]? {
        guard !prefs.sidebar, offersPinFolders else { return nil }
        let folders = pinFolders
        guard !folders.isEmpty else { return nil }
        let pins = drawnTabs.filter { $0.pin != nil }
        let squares = pins.filter { !$0.listed || $0.everywhere }
        let rows = pins.filter { $0.listed && !$0.everywhere }
        return squares.map { PinRowLine.pin($0, depth: 0) }
            + Browser.pinRowLines(rows, folders: folders, showing: activeID, keeps: prefs.folderKeeps)
    }

    var offersPinFolders: Bool {
        regularWindow && !hidesPins && prefs.showsPinFolders
    }

    func canFilePin(_ tab: Tab) -> Bool {
        canEnterFolder(tab) || (!prefs.sidebar && tab.pin != nil && !tab.everywhere && !tab.shy && split(for: tab) == nil)
    }

    /// A square and the move into a folder change together, as one undo.
    /// Reject stale menu targets before changing the kind of any pin.
    func filePins(_ pins: [Tab], into folder: UUID? = nil, _ change: () -> Void) {
        guard offersPinFolders, !pins.isEmpty, pins.allSatisfy({ canFilePin($0) }) else { return }
        if let folder, !pinFolders.contains(where: { $0.id == folder && !$0.isLive }) { return }
        let current = Set(tabs.map(ObjectIdentifier.init))
        guard pins.allSatisfy({ current.contains(ObjectIdentifier($0)) }) else { return }
        guard pins.allSatisfy({ $0.pin != nil }) else { return change() }
        undoableMove(.folder) {
            for tab in pins where tab.pin != nil && !tab.listed {
                if editingPin == tab.id { editingPin = nil }
                tab.listed = true
            }
            // movePins settles the order and writes the session once.
            change()
        }
    }

    /// Resolve only on release. Transpose the measured strip into the same
    /// coordinates the sidebar uses, ignoring drops between neighbours.
    /// Pinned tabs always settle within the pin run; unpinned web tabs are
    /// accepted only when dropped directly onto a folder heading or a pin
    /// already inside a folder.
    func landTopPin(_ tab: Tab, at point: CGPoint?, frames: [UUID: CGRect]) -> Bool {
        guard let point, let lines = topPinLines, !lines.isEmpty else { return false }
        let isPinned = lines.contains(where: { $0.id == tab.id })
        guard isPinned || canFilePin(tab) else { return false }
        var folders: [UUID: UUID?] = [:]
        var measured: [(line: PinTree.Line, frame: CGRect)] = []
        var firstRect: CGRect?
        for line in lines {
            guard let rect = frames[line.id] else { continue }
            if firstRect == nil { firstRect = rect }
            let frame = CGRect(x: 0, y: rect.minX, width: 1, height: rect.width)
            switch line {
            case .pin(let pin, let depth):
                folders[pin.id] = pin.pinFolder
                measured.append((.pin(pin.id, depth: depth), frame))
            case .folder(let folder, let depth):
                measured.append((.folder(folder, depth: depth), frame))
            case .item(let item, let folder, let depth):
                measured.append((.item(item, folder: folder, depth: depth), frame))
            }
        }
        guard let first = measured.first, let start = firstRect,
              (start.minY - 12...start.maxY + 12).contains(point.y) else { return false }
        let pins = carried(with: tab)
        // An unpinned tab dropped outside the pin run (or onto a loose pin)
        // falls through to normal strip reordering, splits, or groups.
        if !isPinned {
            guard let hit = measured.first(where: { point.x >= $0.frame.minY && point.x <= $0.frame.maxY }) else { return false }
            let targetFolder: UUID?
            switch hit.line {
            case .folder(let folder, _) where !folder.isLive:
                targetFolder = folder.id
            case .pin(let id, _):
                targetFolder = folders[id] ?? nil
            default:
                return false
            }
            guard let targetFolder else { return false }
            filePins(pins, into: targetFolder) {
                putInFolder(pins, into: targetFolder)
            }
            return true
        }
        // Leave a reachable leading edge even when scrolled all the way left.
        var x = point.x
        if case .folder = first.line, x < start.minX + start.width / 4 { x = start.minX - 1 }
        guard var place = PinTree.place(y: x, lines: measured, folders: folders, carrying: tab.id) else { return true }
        if let folder = place.before {
            if pins.allSatisfy({ canFilePin($0) }) {
                filePins(pins, into: place.folder) { movePins(pins, above: folder) }
                return true
            }
            // One that can't stand among folders (a square, say): first in
            // the row, past its leading edge only.
            guard x < first.frame.minX else { return true }
            let top = measured.first { if case .pin(let id, 0) = $0.line { return id != tab.id }; return false }
            place = PinTree.Place(folder: nil)
            if case .pin(let id, _)? = top?.line { place.anchor = id }
        }
        if let id = place.anchor, let anchor = tabs.first(where: { $0.id == id }), !takesFolder(anchor) {
            if pins.allSatisfy({ $0.pinFolder == nil }), let at = displayedTabs.firstIndex(where: { $0.id == id }) {
                moveDisplayedTab(tab, to: at)
            } else if pins.contains(where: { $0.pinFolder != nil }) {
                filePins(pins, into: nil) {
                    movePins(pins, into: nil)
                }
            }
            return true
        }
        if !pins.allSatisfy({ canFilePin($0) }) {
            let lastPin = displayedTabs.lastIndex(where: { $0.pin != nil }) ?? 0
            if let id = place.anchor, let at = displayedTabs.firstIndex(where: { $0.id == id }) {
                moveDisplayedTab(tab, to: at)
            } else if place.folder == nil {
                moveDisplayedTab(tab, to: lastPin)
            }
            return true
        }
        guard !pins.contains(where: { $0.id == place.anchor }),
              place.anchor != nil || place.folder == nil || pins.contains(where: { $0.pinFolder != place.folder }) else { return true }
        filePins(pins, into: place.folder) {
            movePins(pins, into: place.folder, anchor: place.anchor, after: place.after)
        }
        return true
    }
}
