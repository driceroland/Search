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
    /// The menu waits for this, and an extension can list hundreds of actions
    /// with a huge picture each: past the deadline, one for the whole menu,
    /// groups go without a shared icon.
    @MainActor
    func showExtensionIcons(until deadline: Date = Date(timeIntervalSinceNow: 0.1)) {
        // WebKit extension actions target themselves. Leave the browser's own commands alone.
        for item in items where item.target === item {
            if let submenu = item.submenu {
                if item.image == nil {
                    item.image = submenu.sharedActionIcon(until: deadline)
                }
                submenu.showExtensionIcons(until: deadline)
            }
            if item.image != nil {
                item.showImageAlways()
            }
        }
    }

    // WebKit groups multiple actions without an icon. A submenu title can belong to
    // another extension, so only reuse an icon the actions themselves agree on.
    private func sharedActionIcon(until deadline: Date) -> NSImage? {
        let actions = items.filter { !$0.isSeparatorItem }
        guard actions.count > 1, let first = actions.first?.image, Date() < deadline,
              let drawn = first.asDrawnInMenu,
              actions.dropFirst().allSatisfy({ $0.image === first || (Date() < deadline && $0.image?.asDrawnInMenu == drawn) }) else {
            return nil
        }
        return first
    }
}

private extension NSImage {
    // What it looks like at a menu's size. An extension's picture can be
    // thousands of pixels wide, tens of megabytes each when written out whole,
    // and this runs before the menu comes up.
    var asDrawnInMenu: Data? {
        let side = 32
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32),
            let context = NSGraphicsContext(bitmapImageRep: rep), let pixels = rep.bitmapData else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        context.flushGraphics()
        return Data(bytes: pixels, count: rep.bytesPerRow * side)
    }
}
