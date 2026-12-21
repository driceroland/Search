import SwiftUI

/// Whether the button around a view is held down, as IconPress tells its
/// label: for IconBounce, which shrinks the icon and not the button's wash.
private struct IconPressedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var iconPressed: Bool {
        get { self[IconPressedKey.self] }
        set { self[IconPressedKey.self] = newValue }
    }
}

/// A plain button that tells its label when it's held down (iconPressed).
struct IconPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.environment(\.iconPressed, configuration.isPressed)
    }
}

/// IconPress, or the plain style the button had, as `on` says.
struct IconPressButton: ViewModifier {
    var on = true

    func body(content: Content) -> some View {
        if on { content.buttonStyle(IconPress()) } else { content.buttonStyle(.plain) }
    }
}

/// The icon alone, livened up (the space bar, the spaces' tray): pointed at, it
/// grows 10% over 100ms; pressed, it shrinks to 90%; let go, it springs
/// past to 105% and back to its own size, 100ms in all. It stays at its own
/// size after the click until the pointer leaves and comes back. Still
/// under Reduce Motion or Reduce animations. The button's style must be
/// IconPress for the press to reach it.
struct IconBounce: ViewModifier {
    let hovering: Bool
    var on = true

    @Environment(\.iconPressed) private var pressed
    @State private var scale: CGFloat = 1
    /// Let go over the button: the hover's growth waits for the next hover.
    @State private var clicked = false

    static let hover: CGFloat = 1.1
    static let press: CGFloat = 0.9
    static let overshoot: CGFloat = 1.05

    private var still: Bool { Self.still(on: on) }

    /// Kept at its own size: turned off for this button, or Reduce
    /// animations (Motion.instant) or the Mac's Reduce Motion is on.
    static func still(on: Bool) -> Bool { !on || Motion.reduced }
    private var rest: CGFloat { hovering && !clicked ? Self.hover : 1 }

    func body(content: Content) -> some View {
        content
            .scaleEffect(still ? 1 : scale)
            .onChange(of: hovering) { _, now in
                if !now { clicked = false }
                guard !pressed else { return }
                withAnimation(still ? nil : .easeOut(duration: 0.1)) { scale = rest }
            }
            .onChange(of: pressed) { _, down in
                guard !still else { return }
                if down {
                    withAnimation(.easeOut(duration: 0.1)) { scale = Self.press }
                } else {
                    clicked = true
                    withAnimation(.easeOut(duration: 0.05)) {
                        scale = Self.overshoot
                    } completion: {
                        // Pressed again meanwhile: that press has it.
                        guard !pressed else { return }
                        withAnimation(.easeInOut(duration: 0.05)) { scale = rest }
                    }
                }
            }
    }
}

extension View {
    /// IconBounce: the icon grows when pointed at, shrinks when pressed and
    /// springs back when let go.
    func iconBounce(hovering: Bool, on: Bool = true) -> some View {
        modifier(IconBounce(hovering: hovering, on: on))
    }
}
