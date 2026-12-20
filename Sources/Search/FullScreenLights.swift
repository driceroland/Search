import AppKit
import SwiftUI

/// The window's three buttons in full screen, where they sit in a window:
/// the column's corner, or the start of the tabs across the top (idea 1679).
/// FullScreenReveal hides the native title bar while these are shown.
/// These are AppKit's buttons made apart from any title bar
/// (NSWindow.standardWindowButton(_:for:)), which act on the window they
/// are in: close closes it and zoom leaves full screen (measured in a
/// probe on macOS 26, 2 Dec 2026). Minimize is off, as it is in the bar
/// macOS brings down. Only with Settings › Window buttons beside the tabs in
/// full screen on (Browser.ownLights); the menu bar comes down as before.
struct FullScreenLights: NSViewRepresentable {
    /// One above the other, as in the column of icons (Lights, vertical).
    var vertical: Bool

    func makeNSView(context: Context) -> Row {
        Row(vertical: vertical)
    }

    func updateNSView(_ row: Row, context: Context) {
        if row.vertical != vertical {
            row.vertical = vertical
            row.needsLayout = true
        }
    }

    final class Row: NSView {
        var vertical: Bool
        var buttons: [NSButton] {
            controls.map(\.button)
        }
        private let controls: [(button: NSButton, glyph: Glyph?)]
        private var hoverArea: NSTrackingArea?

        private final class Glyph: NSImageView {
            override func hitTest(_ point: NSPoint) -> NSView? {
                nil
            }
        }

        /// Two corners pointing inward, as on the native Exit Full Screen button.
        private static let exitFullScreenGlyph: NSImage = {
            let image = NSImage(size: NSSize(width: 9, height: 9), flipped: false) { rect in
                let corners = NSBezierPath()
                let inset: CGFloat = 0.35
                corners.move(to: NSPoint(x: rect.minX, y: rect.midY + inset))
                corners.line(to: NSPoint(x: rect.midX - inset, y: rect.midY + inset))
                corners.line(to: NSPoint(x: rect.midX - inset, y: rect.maxY))
                corners.close()
                corners.move(to: NSPoint(x: rect.maxX, y: rect.midY - inset))
                corners.line(to: NSPoint(x: rect.midX + inset, y: rect.midY - inset))
                corners.line(to: NSPoint(x: rect.midX + inset, y: rect.minY))
                corners.close()
                NSColor.black.setFill()
                corners.fill()
                return true
            }
            image.isTemplate = true
            return image
        }()

        init(vertical: Bool) {
            self.vertical = vertical
            let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
            let size = NSImage.SymbolConfiguration(pointSize: 7, weight: .bold)
            let close = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?.withSymbolConfiguration(size)
            let symbols: [(NSWindow.ButtonType, NSImage?)] = [
                (.closeButton, close),
                (.miniaturizeButton, nil),
                (.zoomButton, Self.exitFullScreenGlyph),
            ]
            controls = symbols.compactMap { type, image in
                guard let button = NSWindow.standardWindowButton(type, for: style) else {
                    return nil
                }
                if type == .miniaturizeButton {
                    button.isEnabled = false
                }
                guard let image else {
                    return (button, nil)
                }
                let glyph = Glyph(frame: .zero)
                glyph.image = image
                glyph.contentTintColor = .black.withAlphaComponent(0.7)
                glyph.imageScaling = .scaleNone
                glyph.isHidden = true
                glyph.setAccessibilityElement(false)
                return (button, glyph)
            }
            super.init(frame: .zero)
            for (button, glyph) in controls {
                addSubview(button)
                if let glyph {
                    addSubview(glyph, positioned: .above, relativeTo: button)
                }
            }
        }

        required init?(coder: NSCoder) {
            fatalError()
        }

        override var isFlipped: Bool {
            true
        }

        /// AppKit's spacing between the three, as Lights read it off the
        /// window's own at first layout. 20 if none. Not asked of the window
        /// here: in full screen it answers with these three. They got their
        /// own 20, not macOS's 23 (macOS 27.2.1, #2135). Order: see
        /// Lights.spacing(in:).
        private var spacing: CGFloat {
            guard let window, let spacing = Lights.spacing(in: window) else {
                return 20
            }
            return spacing
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            showGlyphs(false)
            needsLayout = true
        }

        /// AppKit supplies group hover in the title bar. The standalone
        /// controls need their own tracking area, including the gaps.
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            updateHoverArea()
        }

        private func updateHoverArea() {
            let rect = Lights.hoverRect(controls.map(\.button.frame))?.intersection(bounds)
            let group = rect.flatMap { $0.isEmpty ? nil : $0 }
            guard group != hoverArea?.rect else {
                return
            }
            if let hoverArea {
                removeTrackingArea(hoverArea)
            }
            hoverArea = group.map {
                NSTrackingArea(
                    rect: $0,
                    options: [.mouseEnteredAndExited, .activeAlways],
                    owner: self
                )
            }
            if let hoverArea {
                addTrackingArea(hoverArea)
            }
            if let group, let window {
                showGlyphs(group.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)))
            } else {
                showGlyphs(false)
            }
        }

        override func mouseEntered(with event: NSEvent) {
            showGlyphs(true)
        }
        override func mouseExited(with event: NSEvent) {
            showGlyphs(false)
        }

        private func showGlyphs(_ shown: Bool) {
            for (_, glyph) in controls {
                glyph?.isHidden = !shown
            }
        }

        /// The close button's centre where Lights puts it in a window: 26
        /// points in from the room's start (the column's, on either side),
        /// down the strip's middle, or, stacked, Lights.stackTop down.
        override func layout() {
            super.layout()
            let gap = spacing
            for (index, control) in controls.enumerated() {
                let (button, glyph) = control
                let size = button.frame.size
                let centre = vertical
                    ? CGPoint(x: Lights.centre.x, y: Lights.stackTop + CGFloat(index) * gap)
                    : CGPoint(x: Lights.centre.x + CGFloat(index) * gap, y: bounds.midY)
                button.setFrameOrigin(NSPoint(
                    x: (centre.x - size.width / 2).rounded(),
                    y: (centre.y - size.height / 2).rounded()
                ))
                glyph?.frame = button.frame
            }
            updateHoverArea()
        }
    }
}
