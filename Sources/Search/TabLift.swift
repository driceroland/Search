import AppKit
import SwiftUI

/// A tab carried off its row. The row can't follow the hand there: it is
/// drawn inside the tabs' own run and window, and a drag that left them
/// showed nothing until it was let go (see Browser.dragOut). This is a small
/// window of its own that goes with the pointer instead, the tab's icon and
/// title.
@MainActor
final class TabLift {
    static let shared = TabLift()

    private let model = Model()
    private var panel: Panel?
    /// The pointer's place on the tab, from the panel's top left corner.
    private static let hold = CGPoint(x: Panel.margin + 30, y: Panel.margin + 15)

    /// The loose Arc row's face and where the hand picked it up, captured
    /// once. The same card follows both axes, including across the column's
    /// edge; its presentation is independent of whether the drop can tear.
    struct RowFace: Equatable {
        let width: CGFloat
        let height: CGFloat
        let titleSize: CGFloat
        let markSize: CGFloat
        let dark: Bool
        let grab: CGPoint
    }

    private init() {}

    /// Under way, for the tests.
    var carrying: Bool { model.tab != nil }
    /// Which tab it shows, for the tests.
    var shown: Tab.ID? { model.tab?.id }
    /// What it draws, for the tests.
    var content: NSView? { panel?.contentView }

    func carry(_ tab: Tab, browser: Browser, at point: NSPoint, row: RowFace? = nil) {
        let changed = model.tab?.id != tab.id || model.row != row
        if changed {
            model.row = row
            model.tab = tab
            model.icons = browser.prefs.glyph == .icons
        }
        let panel = panel ?? Panel(model: model)
        self.panel = panel
        if changed { panel.appearance = browser.window?.effectiveAppearance }
        let size = row.map { CGSize(width: $0.width + 2 * Panel.margin, height: $0.height + 2 * Panel.margin) } ?? Panel.size
        let hold = row.map { CGPoint(x: $0.grab.x + Panel.margin, y: $0.grab.y + Panel.margin) } ?? TabLift.hold
        if panel.frame.size != size { panel.setContentSize(size) }
        panel.setFrameOrigin(NSPoint(x: point.x - hold.x, y: point.y + hold.y - size.height))
        if !panel.isVisible { panel.orderFront(nil) }
    }

    func put() {
        guard carrying else { return }
        panel?.orderOut(nil)
        model.tab = nil
        model.row = nil
    }

    fileprivate final class Model: ObservableObject {
        @Published var tab: Tab?
        @Published var icons = true
        @Published var row: RowFace?
    }

    /// With room for the tab's shadow.
    private final class Panel: NSPanel {
        static let margin: CGFloat = 24
        static let size = CGSize(width: Lifted.width + margin * 2, height: Lifted.line + margin * 2)

        init(model: Model) {
            super.init(contentRect: NSRect(origin: .zero, size: Panel.size),
                       styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            becomesKeyOnlyIfNeeded = true
            hidesOnDeactivate = false
            ignoresMouseEvents = true
            isOpaque = false
            backgroundColor = .clear
            hasShadow = false
            isReleasedWhenClosed = false
            animationBehavior = .none
            level = .floating
            collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle, .transient]
            let host = NSHostingView(rootView: Lifted(model: model).padding(Panel.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
            host.sizingOptions = []
            host.autoresizingMask = [.width, .height]
            contentView = host
        }

        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }
}

private struct Lifted: View {
    static let width: CGFloat = 180
    static let line: CGFloat = 30

    @ObservedObject var model: TabLift.Model

    var body: some View {
        if let tab = model.tab { Face(tab: tab, icons: model.icons, row: model.row) }
    }

    /// The tear-out pill and selected-looking Arc row have the same label
    /// arrangement, but keep their own ink, dimensions and ground.
    private struct Face: View {
        @ObservedObject var tab: Tab
        let icons: Bool
        let row: TabLift.RowFace?

        private var label: some View {
            HStack(spacing: row == nil ? 7 : 8) {
                Mark(icon: icons ? tab.icon : nil, letter: tab.monogram, size: row?.markSize ?? 15,
                     dim: row == nil && tab.asleep)
                Text(row == nil ? tab.title : tab.label)
                    .font(.system(size: row?.titleSize ?? 12, weight: row == nil ? .regular : .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, row == nil ? 9 : 10)
            .frame(width: row?.width ?? Lifted.width, height: row?.height ?? Lifted.line, alignment: .leading)
        }

        var body: some View {
            if let row {
                // A solid ground beneath the row's wash keeps that same
                // grey when the card crosses a page of any colour.
                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                label
                    .background {
                        shape.fill(Palette.ground)
                            .overlay { shape.fill(Color.white.opacity(row.dark ? 0.16 : 0.92)) }
                    }
                    .overlay {
                        shape.strokeBorder(row.dark ? Color.white.opacity(0.12) : Color.black.opacity(0.06), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(row.dark ? 0.22 : 0.10), radius: 5, y: 2)
            } else {
                label
                    .background(Palette.ground)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
            }
        }
    }
}
