import SwiftUI

extension View {
    /// Shows a tab's memory in place of its title once the pointer has rested
    /// on it for a moment (Settings › Tabs › Memory).
    func tabMemoryTitle(_ tab: Tab, enabled: Bool, hovering: Bool, memory: Binding<String?>) -> some View {
        modifier(TabMemoryTitle(tab: tab, enabled: enabled, hovering: hovering, memory: memory))
    }
}

private struct TabMemoryTitle: ViewModifier {
    @ObservedObject var tab: Tab
    let enabled: Bool
    let hovering: Bool
    @Binding var memory: String?

    /// Long enough not to flash while the pointer crosses a row, short
    /// enough that resting on one is answered.
    private static let rest: TimeInterval = 1

    @State private var waiting: DispatchWorkItem?

    func body(content: Content) -> some View {
        content
            .onChange(of: hovering, initial: true) { _, over in wait(over) }
            .onChange(of: enabled) { _, _ in wait(hovering) }
            .onChange(of: tab.asleep) { _, _ in wait(hovering) }
            // The row can stand for another tab (Browser.rowKey).
            .onChange(of: tab.id) { _, _ in wait(hovering) }
            .onDisappear { stop() }
    }

    private func wait(_ over: Bool) {
        stop()
        guard over, enabled else {
            return
        }
        // The work item is kept, so leaving the tab before the second is up
        // cancels the read rather than showing a number for a tab the
        // pointer has left.
        let tab = tab
        let memory = $memory
        let item = DispatchWorkItem {
            MainActor.assumeIsolated {
                // Asking for tab.web would wake a sleeping page just to
                // measure it.
                guard tab.isWeb, !tab.asleep, let web = tab.built else {
                    return
                }
                memory.wrappedValue = WebProcess.memory(of: web)
            }
        }
        waiting = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rest, execute: item)
    }

    /// The pointer left, the setting went off, or the row stands for another
    /// tab: the number goes at once, so the title is back before the pointer
    /// is off the row.
    private func stop() {
        waiting?.cancel()
        waiting = nil
        if memory != nil {
            memory = nil
        }
    }
}
