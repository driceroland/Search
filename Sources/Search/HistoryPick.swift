enum HistoryPick {
    static func checkbox(
        order: [String],
        key: String,
        command: Bool,
        shift: Bool,
        picked: inout Set<String>,
        anchor: inout String?
    ) {
        guard let end = order.firstIndex(of: key) else { return }
        if shift {
            let startKey = anchor ?? picked.min(by: { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }) ?? key
            let start = order.firstIndex(of: startKey) ?? end
            let span = Set(order[min(start, end)...max(start, end)])
            picked = picked.union(span)
            if anchor == nil { anchor = order[min(start, end)] }
            return
        }
        if command {
            if picked.contains(key) { picked.remove(key) } else { picked.insert(key) }
            anchor = key
            return
        }
        if picked.contains(key) { picked.remove(key) } else { picked.insert(key) }
        anchor = key
    }
}

@MainActor
enum HistoryPickKeys {
    struct Handlers {
        var picked: () -> Bool = { false }
        var remove: () -> Void = {}
    }

    static var handlers = Handlers()
}