import AppKit
import SwiftUI

// File › Share…, the site card and a tab's right-click menu: send a page's
// address wherever the Mac would — AirDrop, Mail, Messages, Notes, anything
// else registered (#1833).

extension Browser {
    /// Overridden in tests so native share pickers can be verified without
    /// presenting UI on screen.
    @MainActor static var presentShare: (([URL], NSRect, NSView, NSRectEdge) -> Void)?

    /// Shares `tab`'s address (or the active tab's when nil) through the
    /// native macOS Share sheet, without switching away from the active tab.
    func share(_ tab: Tab? = nil, atPointer: Bool = false) {
        let target = tab ?? active
        guard let target, target.isWeb, let url = target.address else { return }
        shareURLs([url], page: target === active ? target.built : nil, atPointer: atPointer)
    }

    /// Shares the web addresses of several picked tabs through the native
    /// macOS Share sheet (#1833).
    func share(_ tabs: [Tab], atPointer: Bool = false) {
        let urls = tabs.compactMap { $0.isWeb ? $0.address : nil }
        guard !urls.isEmpty else { return }
        shareURLs(urls, page: nil, atPointer: atPointer)
    }

    private func shareURLs(_ urls: [URL], page: NSView?, atPointer: Bool) {
        guard let window = self.window ?? Links.window,
              let view = (atPointer ? window.contentView : page.flatMap({ $0.window === window ? $0 : nil }) ?? window.contentView)
        else { return }
        let inset: CGFloat = 12
        let anchor: NSRect
        if atPointer, window.frame.contains(NSEvent.mouseLocation) {
            let inWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
            let local = view.convert(inWindow, from: nil)
            let x = min(max(local.x, view.bounds.minX + inset), max(view.bounds.minX + inset, view.bounds.maxX - inset))
            let y = min(max(local.y, view.bounds.minY + inset), max(view.bounds.minY + inset, view.bounds.maxY - inset))
            anchor = NSRect(x: x, y: y, width: 1, height: 1)
        } else {
            // A few points in from the top-right corner, so the arrow points at
            // the page rather than at its edge. Flipped or not, the picker hangs below.
            let y = view.isFlipped ? inset : view.bounds.maxY - inset
            anchor = NSRect(x: view.bounds.maxX - inset, y: y, width: 1, height: 1)
        }
        let edge: NSRectEdge = view.isFlipped ? .maxY : .minY
        if let present = Self.presentShare {
            present(urls, anchor, view, edge)
        } else {
            NSSharingServicePicker(items: urls).show(relativeTo: anchor, of: view, preferredEdge: edge)
        }
    }
}

struct CopiedAddressToast: View {
    let address: URL
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Text(text)
                .font(.system(size: 12, weight: .semibold))
            ShareLink(item: address) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 28, height: 26)
                    .background(Color(red: 0.31, green: 0.49, blue: 0.73).opacity(0.34),
                                in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help("Share copied URL")
            .accessibilityLabel("Share copied URL")
        }
        .foregroundStyle(.white)
        .padding(.leading, 11)
        .padding([.trailing, .vertical], 6)
        .background(Color(red: 0.04, green: 0.16, blue: 0.31), in: RoundedRectangle(cornerRadius: 11))
        .shadow(color: .black.opacity(0.20), radius: 10, y: 3)
    }
}
