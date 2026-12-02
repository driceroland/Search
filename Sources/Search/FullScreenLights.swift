import AppKit
import SwiftUI

/// The window's three buttons in full screen, where they sit in a window:
/// the column's corner, or the start of the tabs across the top (idea 1679).
/// macOS keeps its own in the bar that comes down with the menu bar, so
/// these are AppKit's buttons made apart from any title bar
/// (NSWindow.standardWindowButton(_:for:)), which act on the window they
/// are in: close closes it and zoom leaves full screen (measured in a
/// probe on macOS 26, 2 Dec 2026). Minimize is off, as it is in the bar
/// macOS brings down. Only with Settings › Window buttons beside the tabs in
/// full screen on (Browser.ownLights); the menu bar comes down as before.
struct FullScreenLights: NSViewRepresentable {
    /// One above the other, as in the column of icons (Lights, vertical).
    var vertical: Bool

    func makeNSView(context: Context) -> Row { Row(vertical: vertical) }

    func updateNSView(_ row: Row, context: Context) {
        if row.vertical != vertical {
            row.vertical = vertical
            row.needsLayout = true
        }
    }

    final class Row: NSView {
        var vertical: Bool
        let buttons: [NSButton]

        init(vertical: Bool) {
            self.vertical = vertical
            let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
            buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
                .compactMap { NSWindow.standardWindowButton($0, for: style) }
            super.init(frame: .zero)
            for button in buttons { addSubview(button) }
            if buttons.count == 3 { buttons[1].isEnabled = false }
        }

        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }

        /// AppKit's spacing between the three, read off the window's own,
        /// as Lights does, along whichever way Lights has laid them; 20
        /// where they can't be read.
        private var spacing: CGFloat {
            guard let window, let close = window.standardWindowButton(.closeButton),
                  let mini = window.standardWindowButton(.miniaturizeButton) else { return 20 }
            let measured = max(abs(mini.frame.minX - close.frame.minX), abs(mini.frame.minY - close.frame.minY))
            return (16...32).contains(measured) ? measured : 20
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            needsLayout = true
        }

        /// The close button's centre where Lights puts it in a window: 26
        /// points in from the room's start (the column's, on either side),
        /// down the strip's middle, or, stacked, Lights.stackTop down.
        override func layout() {
            super.layout()
            let gap = spacing
            for (index, button) in buttons.enumerated() {
                let size = button.frame.size
                let centre = vertical
                    ? CGPoint(x: Lights.centre.x, y: Lights.stackTop + CGFloat(index) * gap)
                    : CGPoint(x: Lights.centre.x + CGFloat(index) * gap, y: bounds.midY)
                button.setFrameOrigin(NSPoint(x: (centre.x - size.width / 2).rounded(),
                                              y: (centre.y - size.height / 2).rounded()))
            }
        }
    }
}
