import AppKit

// From macOS 27 AppKit decides whether a menu item's image shows, and
// typically hides it, unless the item asks for it (NSMenuItem.h,
// preferredImageVisibility). Search's own menus whose pictures say which
// row is which — a site's icon, a space's icon — ask for theirs; plain
// symbols in ordinary menus are left to AppKit (idea 1644).
extension NSMenuItem {
    /// Its image shown whatever AppKit would choose. Nothing before macOS 27.
    func showImageAlways() {
        #if compiler(>=6.4)
        if #available(macOS 27, *) { preferredImageVisibility = .visible }
        #endif
    }

    /// Whether the menu draws its image: it has one, and, from macOS 27,
    /// asked for it to show. For the bench and the tests.
    var drawsImage: Bool {
        guard image != nil else { return false }
        #if compiler(>=6.4)
        if #available(macOS 27, *) { return preferredImageVisibility == .visible }
        #endif
        return true
    }
}

extension NSMenu {
    @MainActor
    func showExtensionIcons() {
        // WebKit extension actions target themselves. Leave the browser's own commands alone.
        for item in items where item.target === item {
            if let submenu = item.submenu {
                if item.image == nil {
                    item.image = submenu.sharedActionIcon
                }
                submenu.showExtensionIcons()
            }
            if item.image != nil {
                item.showImageAlways()
            }
        }
    }

    // WebKit groups multiple actions without an icon. A submenu title can belong to
    // another extension, so only reuse an icon the actions themselves agree on.
    private var sharedActionIcon: NSImage? {
        let actions = items.filter { !$0.isSeparatorItem }
        guard actions.count > 1, let first = actions.first?.image,
              let data = first.tiffRepresentation,
              actions.dropFirst().allSatisfy({ $0.image?.tiffRepresentation == data }) else {
            return nil
        }
        return first
    }
}
