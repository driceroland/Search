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
        if #available(macOS 27, *) {
            preferredImageVisibility = .visible
        }
        #endif
    }

    /// Whether the menu draws its image: it has one, and, from macOS 27,
    /// asked for it to show. For the bench and the tests.
    var drawsImage: Bool {
        guard image != nil else {
            return false
        }
        #if compiler(>=6.4)
        if #available(macOS 27, *) {
            return preferredImageVisibility == .visible
        }
        #endif
        return true
    }
}
