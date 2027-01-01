import Foundation

/// Previous and Next Visited Tab: a jump list of the tabs you were on,
/// walked one press at a time with nothing on screen. Unlike a quick ⌃Tab,
/// which goes back to the tab before and then comes again, a second press
/// goes one further back. A tab is in the trail once, where you last were on it,
/// so back walks to tabs further away rather than between the same two.
/// Going to a tab any other way after walking back drops the steps ahead,
/// as a page's Back and Forward do.
struct TabJumps {
    private(set) var trail: [UUID] = []
    /// Where the tab on screen is in the trail.
    private(set) var index = -1
    static let limit = 100

    /// A tab gone to. One reached by `step` is already where the trail is,
    /// and changes nothing.
    mutating func visit(_ id: UUID) {
        if trail.indices.contains(index), trail[index] == id { return }
        trail = Array(trail.prefix(index + 1).filter { $0 != id }) + [id]
        if trail.count > Self.limit { trail.removeFirst(trail.count - Self.limit) }
        index = trail.count - 1
    }

    /// The next tab back (or ahead) that `usable` takes: one open in this
    /// window's row. A tab closed, or in another space, is passed over and
    /// kept, for when its space is back. Nil at either end, and the trail
    /// stays where it was. Going to the tab found is then no new visit: it
    /// is already where the trail is.
    mutating func step(back: Bool, usable: (UUID) -> Bool) -> UUID? {
        let ahead = back ? Array(trail.indices.prefix(max(index, 0)).reversed()) : Array(trail.indices.dropFirst(index + 1))
        guard let at = ahead.first(where: { usable(trail[$0]) }) else { return nil }
        index = at
        return trail[at]
    }

    /// A tab taken from ⌘K's list: the trail goes there as `step` would,
    /// keeping the steps ahead. False for a tab not in it.
    @discardableResult
    mutating func go(to id: UUID) -> Bool {
        guard let at = trail.firstIndex(of: id) else { return false }
        index = at
        return true
    }

    /// The tabs Previous Visited Tab goes to, the nearest first.
    func backList(usable: (UUID) -> Bool) -> [UUID] {
        trail.prefix(max(index, 0)).reversed().filter(usable)
    }

    /// The tabs Next Visited Tab goes to, the nearest first.
    func forwardList(usable: (UUID) -> Bool) -> [UUID] {
        trail.dropFirst(index + 1).filter(usable)
    }
}
