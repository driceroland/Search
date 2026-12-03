import AppKit
import WebKit

/// A menu item that runs a closure. NSMenuItem wants a target and a
/// selector; being both itself is simpler here than a second object to
/// keep alive alongside it.
final class ActionMenuItem: NSMenuItem {
    private let act: () -> Void

    init(_ title: String, act: @escaping () -> Void) {
        self.act = act
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { act() }
}

/// Move destinations used by both the tab context menu and the M shortcut.
@MainActor
struct TabMoves {
    let browser: Browser
    let tab: Tab

    struct Item {
        let title: String
        var symbol: String? = nil
        var enabled = true
        var divider = false
        let run: () -> Void
    }

    private var tabs: [Tab] {
        browser.isPickedAmongOthers(tab) ? browser.pickedTabs : [tab]
    }

    var groups: [Item] {
        guard browser.prefs.usesTabGroups, tabs.allSatisfy({ $0.pin == nil && !$0.shy && !$0.bench }) else { return [] }
        let moving = browser.carried(with: tab)
        var items = [Item(title: "New Group") {
            browser.addTabGroup(containing: [tab] + moving.filter { $0 !== tab })
        }]
        for (index, group) in browser.tabGroups.enumerated() {
            items.append(Item(title: group.name, enabled: moving.contains { $0.groupID != group.id }, divider: index == 0) {
                browser.move(moving, toGroup: group.id)
            })
        }
        if moving.contains(where: { $0.groupID != nil }) {
            items.append(Item(title: "Remove from Group", divider: true) { browser.move(moving, toGroup: nil) })
        }
        return items
    }

    var folders: [Item] {
        let moving = tabs
        guard browser.prefs.showsPinFolders, moving.allSatisfy(browser.takesFolder), !browser.pinFolders.isEmpty else { return [] }
        func move(to folder: UUID?) {
            if moving.count == 1 { browser.movePin(tab, into: folder) }
            else { browser.movePins(moving, into: folder) }
        }
        var items = PinFolderMenu.entries(browser.pinFolders).map { entry in
            Item(title: entry.title, enabled: moving.contains { $0.pinFolder != entry.folder.id }) { move(to: entry.folder.id) }
        }
        if moving.contains(where: { $0.pinFolder != nil }) {
            items.append(Item(title: "Remove from Folder", divider: true) { move(to: nil) })
        }
        return items
    }

    var spaces: [Item] {
        let moving = tabs
        guard browser.showsSpaces, moving.allSatisfy({ !$0.bench && !$0.everywhere &&
            $0.address.flatMap(Browser.extensionHost(of:)) == nil }) else { return [] }
        func move(to space: UUID, then: (() -> Void)? = nil) {
            if moving.count == 1 { browser.move(tab, toSpace: space, then: then) }
            else { browser.move(moving, toSpace: space, then: then) }
        }
        var items = browser.spaces.filter { $0.id != browser.spaceID }.map { space in
            Item(title: space.name, symbol: space.symbol) { move(to: space.id) }
        }
        items.append(Item(title: "New Space…", divider: !items.isEmpty) {
            browser.askForSpace { space in move(to: space.id) { browser.switchSpace(to: space.id) } }
        })
        return items
    }

    var windows: [Item] {
        let moving = tabs
        guard !browser.privateWindow, moving.allSatisfy({ $0.pin == nil && !$0.bench }) else { return [] }
        let others = Browsers.all.filter { other in
            other.isOpen && moving.allSatisfy { browser.acceptsMove(of: $0, to: other) }
        }
        var items: [Item] = []
        if moving.count == 1 {
            items.append(Item(title: others.isEmpty ? "Move to New Window" : "New Window", enabled: browser.tabs.count > 1) {
                browser.moveToWindow(tab, nil)
            })
        }
        for (index, other) in others.enumerated() {
            items.append(Item(title: other.windowName, divider: moving.count == 1 && index == 0) {
                for page in moving { browser.moveToWindow(page, other) }
            })
        }
        return items
    }
}

extension Browser {
    func movePageMenu() -> NSMenu {
        let menu = NSMenu(title: "Move Page")
        let picked = pickedTabs
        guard let active else { return menu }
        let tab = picked.contains(where: { $0 === active }) ? active : picked.first ?? active
        let moves = TabMoves(browser: self, tab: tab)
        menu.autoenablesItems = false
        for (title, items) in [("Move to Group", moves.groups), ("Move to Folder", moves.folders),
                               ("Move to Space", moves.spaces), ("Move to Window", moves.windows)] where !items.isEmpty {
            menu.addItem(.sectionHeader(title: title))
            for item in items {
                if item.divider { menu.addItem(.separator()) }
                let choice = ActionMenuItem(item.title, act: item.run)
                choice.isEnabled = item.enabled
                menu.addItem(choice)
            }
        }
        return menu
    }

    func showMovePageMenu() {
        let menu = movePageMenu()
        guard !menu.items.isEmpty else { return announce("No available destinations for these tabs") }
        showPageActionMenu(menu)
    }

    func showPinnedExtensionsMenu() {
        guard #available(macOS 15.4, *) else { return announce("Extensions require macOS 15.4 or later") }
        guard let active else { return }
        let extensions = Extensions.shared
        let menu = NSMenu(title: "Pinned Extensions")
        for button in extensions.pinnedButtons {
            guard let context = extensions.contexts[button.id], extensions.seen(active, for: context),
                  context.action(for: extensions.adapter(for: active))?.isEnabled == true else { continue }
            let item = ActionMenuItem(button.name) { extensions.press(button.id, in: self) }
            item.image = button.icon
            menu.addItem(item)
        }
        guard !menu.items.isEmpty else { return announce("No pinned extensions available on this page") }
        showPageActionMenu(menu)
    }

    private func showPageActionMenu(_ menu: NSMenu) {
        guard let view = window?.contentView else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: view.bounds.midX, y: view.bounds.midY), in: view)
    }
}
