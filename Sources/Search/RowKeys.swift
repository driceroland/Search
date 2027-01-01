import AppKit

/// ⌘1–⌘9 on the rows of Search Tabs (⌘K) and the new tab field (⌘T), as
/// Raycast does (Settings › The ⌘T field › Row numbers while ⌘ is held).
/// ⌘ held alone for a moment puts the numbers on the rows, and the keys
/// take them while the list is up. With no list, ⌘1–⌘9 switch tabs.
extension Browser {
    /// How long ⌘ is held alone before the numbers show: a chord is quicker,
    /// so ⌘C, ⌘V or a quick ⌘K walk never flashes them.
    static var rowNumbersDelay: TimeInterval = 0.4
    /// The keys held now, asked when the wait is over. A seam for the tests.
    static var heldNow: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }

    private static let chordKeys: NSEvent.ModifierFlags = [.command, .shift, .option, .control]

    /// Search Tabs or the new tab field is up with rows, and the digits are theirs.
    var rowKeysLive: Bool {
        guard prefs.rowKeys, fieldShowing, editingTab == nil, !offers.isEmpty else { return false }
        return summoning || launching || active?.isBlank ?? true
    }

    /// The number on each row while they show. ⌘9 is the last key.
    func rowNumber(_ index: Int) -> Int? {
        typing.rowNumbers && index < 9 && rowKeysLive ? index + 1 : nil
    }

    /// ⌘N with the list up: its row, as a click on it. A number past the
    /// last row does nothing, rather than switch tabs under the list.
    func takeRow(_ number: Int) {
        hideRowNumbers()
        guard number >= 1, number <= offers.count else { return }
        take(offers[number - 1])
    }

    /// The modifier keys changed: ⌘ alone starts the wait, anything else
    /// puts the numbers away.
    func rowKeysFlags(_ flags: NSEvent.ModifierFlags) {
        guard flags.intersection(Self.chordKeys) == .command, rowKeysLive else {
            hideRowNumbers()
            return
        }
        soonRowNumbers()
    }

    /// A key pressed. ⌘K again walks the list with ⌘ still down, and the
    /// numbers stay, or come once the wait is over. Any other key with ⌘
    /// is a chord, and puts them away.
    func rowKeysKeyDown(_ event: NSEvent) {
        guard prefs.rowKeys else { return }
        let flags = event.modifierFlags.intersection(Self.chordKeys)
        if flags == .command, let combo = KeyCombo(event: event),
           combo == ShortcutStore.shared.key(for: "tabs.search") {
            soonRowNumbers()
        } else if flags.contains(.command) {
            hideRowNumbers()
        }
    }

    func hideRowNumbers() {
        typing.rowNumbersSoon?.cancel()
        typing.rowNumbersSoon = nil
        if typing.rowNumbers { typing.rowNumbers = false }
    }

    private func soonRowNumbers() {
        guard !typing.rowNumbers, typing.rowNumbersSoon == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            typing.rowNumbersSoon = nil
            guard rowKeysLive, Self.heldNow().intersection(Self.chordKeys) == .command else { return }
            typing.rowNumbers = true
        }
        typing.rowNumbersSoon = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rowNumbersDelay, execute: work)
    }
}
