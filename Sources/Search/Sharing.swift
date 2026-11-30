import AppKit
import SwiftUI

// File › Share…: the page, wherever the Mac would send it — Mail, Messages,
// AirDrop, Notes, anything else registered. Safari has a button for this on
// its toolbar; this app has no toolbar, so it lives in the File menu instead.

extension Browser {
    /// With no button to open under, the picker opens from the top right
    /// corner of the page, about where Safari keeps its Share button: just
    /// under the row when the tabs are across the top, and beside the
    /// column's page otherwise. The window's own corner is the fallback.
    func share() {
        guard let url = active?.address, let window = self.window ?? Links.window,
              let view = active?.built.flatMap({ $0.window === window ? $0 : nil }) ?? window.contentView
        else { return }
        // A few points in from the corner, so the arrow points at the page
        // rather than at its edge. Flipped or not, the picker hangs below.
        let inset: CGFloat = 12
        let y = view.isFlipped ? inset : view.bounds.maxY - inset
        let anchor = NSRect(x: view.bounds.maxX - inset, y: y, width: 1, height: 1)
        NSSharingServicePicker(items: [url]).show(relativeTo: anchor, of: view, preferredEdge: view.isFlipped ? .maxY : .minY)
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
