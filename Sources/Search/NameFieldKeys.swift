import SwiftUI
import AppKit

/// A new group's or folder's name field, given the keys: they stay with it
/// until a click, a key or its own end takes them. Given them once, as the
/// heading arrived, it could lose them unasked as the heading settled in the
/// column or the right-click menu closed (on macOS 27 a field moved within
/// its window lets go of its editing, see Omnibox's takeKeysBack): the name
/// then sat there with nothing to type into it. So it asks again a moment
/// later, and takes them back when they go with nobody asking for them.
enum NameFieldKeys {
    /// When the keys were last given, on the events' clock: the click that
    /// opened the menu asking for the name is older, and takes nothing.
    private static var askedAt: TimeInterval = 0

    /// Now, and twice again while the heading settles, unless some text
    /// field has the keys by then.
    static func take(_ focused: FocusState<Bool>.Binding, while editing: @escaping () -> Bool) {
        askedAt = ProcessInfo.processInfo.systemUptime
        for delay in [0.0, 0.3, 0.7] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard editing() else { return }
                if delay > 0 {
                    if NSApp.keyWindow?.firstResponder is NSText { return }
                    // Asked again from false, so SwiftUI hands the keys over anew.
                    focused.wrappedValue = false
                }
                focused.wrappedValue = true
            }
        }
    }

    /// The keys gone while still editing: back, unless a click or a key
    /// (Tab, another field's shortcut) took them. Taken by those, the name
    /// typed is kept and the editing ends (`end`), as a click away from a
    /// row's address ends that, rather than leave a field nothing types in.
    static func lost(_ focused: FocusState<Bool>.Binding, while editing: @escaping () -> Bool,
                     end: @escaping () -> Void) {
        guard editing() else { return }
        let event = NSApp.currentEvent.flatMap { $0.timestamp > askedAt ? $0 : nil }
        switch event?.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown:
            DispatchQueue.main.async { if editing() { end() } }
        default:
            // Only ever towards the field: never false again, which would
            // bring this back round.
            DispatchQueue.main.async {
                guard editing(), !(NSApp.keyWindow?.firstResponder is NSText) else { return }
                focused.wrappedValue = true
            }
        }
    }
}

extension View {
    /// A name field drawn only while it is being edited: the keys as it
    /// appears, kept as NameFieldKeys keeps them.
    func keepsNameKeys(_ focused: FocusState<Bool>.Binding, while editing: @escaping () -> Bool,
                       end: @escaping () -> Void) -> some View {
        self.focused(focused)
            .onAppear { NameFieldKeys.take(focused, while: editing) }
            .onChange(of: focused.wrappedValue) { _, now in
                if !now { NameFieldKeys.lost(focused, while: editing, end: end) }
            }
    }
}
