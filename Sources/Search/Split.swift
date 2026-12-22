import Foundation

/// Tabs shown side by side, sharing one place in the row. The first tab is
/// the split's place among the others; the rest follow it, next to it.
///
/// Two to four pages (`most`), as Arc lays them out: side by side, one above
/// the other, or both at once — one page on the left and two stacked on its
/// right, or four in a square. The pages stand in lanes along the split's
/// axis (`lanes`, how many pages each lane holds, in order): across for
/// `horizontal`, each lane a column; down for `vertical`, each lane a row.
/// A lane of more than one page stacks them the other way. Every lane of
/// one page is the split there always was, a row of pages side by side,
/// written to the file as it always was (see Session.Split), so a file
/// written with two reads as it always did.
struct TabSplit: Identifiable, Equatable {
    enum Axis: String, Codable {
        /// Side by side, the first on the left.
        case horizontal
        /// One above the other, the first on top.
        case vertical
    }

    /// The most pages one split holds, as Arc's: past four side by side,
    /// each is too narrow to read in most windows.
    static let most = 4

    /// A side of a page, where another page goes beside it.
    enum Edge: String, Equatable, CaseIterable {
        case left, right, top, bottom

        /// Left and right lie across; top and bottom down.
        var across: Bool { self == .left || self == .right }
        /// Before the page: on its left, or above it.
        var before: Bool { self == .left || self == .top }
    }

    let id: UUID
    /// In the order they are read: lane by lane, and in each lane from its
    /// start (left, or top).
    var tabs: [Tab.ID]
    /// The way the lanes go: across, each lane a column, or down, each a row.
    var axis: Axis
    /// How many pages each lane holds, in order, adding up to the pages.
    /// One each, the pages simply go along the axis.
    var lanes: [Int]
    /// Each lane's share of the stage along the axis, in order, adding up to
    /// 1. With a page in each lane, each page's share, as it always was.
    var sizes: [Double]
    /// Each page's share of its lane the other way, in the pages' order,
    /// those of a lane adding up to 1. A page alone in its lane has it all.
    var across: [Double]
    /// The page last focused, to come back to.
    var focused: Tab.ID?
    /// Pages minimized: still in the split, with their place and share kept,
    /// but off the stage until their mark in the sidebar brings them back.
    /// One page at least is always shown.
    private(set) var hidden: Set<Tab.ID> = []

    init(id: UUID = UUID(), tabs: [Tab.ID], axis: Axis = .horizontal,
         sizes: [Double]? = nil, focused: Tab.ID? = nil,
         lanes: [Int]? = nil, across: [Double]? = nil, hidden: Set<Tab.ID> = []) {
        self.id = id
        self.tabs = tabs
        self.axis = axis
        let laid = lanes.flatMap { $0.allSatisfy({ $0 > 0 }) && $0.reduce(0, +) == tabs.count ? $0 : nil }
        self.lanes = laid ?? Array(repeating: 1, count: tabs.count)
        self.sizes = TabSplit.even(self.lanes.count)
        self.across = Array(repeating: 1, count: tabs.count)
        self.focused = focused.flatMap { tabs.contains($0) ? $0 : nil }
        if let sizes, sizes.count == self.lanes.count { self.sizes = TabSplit.clamp(sizes) }
        if let across, across.count == tabs.count { self.across = across }
        settleAcross()
        normalize()
        self.hidden = hidden
        settleHidden()
    }

    init(left: Tab.ID, right: Tab.ID, fraction: Double = 0.5) {
        self.init(tabs: [left, right], sizes: [fraction, 1 - fraction])
    }

    /// The first page: the split's place in the row.
    var left: Tab.ID { tabs[0] }
    /// The last page.
    var right: Tab.ID { tabs[tabs.count - 1] }

    /// The first page's share.
    var fraction: Double {
        get { sizes.first ?? 0.5 }
        set { sizes = TabSplit.clamp([newValue, 1 - newValue]) }
    }

    /// No room for another page.
    var isFull: Bool { tabs.count >= TabSplit.most }

    /// Every page in a lane of its own: a row of pages along the axis, as
    /// every split was before they could be stacked.
    var isFlat: Bool { lanes.allSatisfy { $0 == 1 } }

    /// Side by side and nothing else: the split there always was.
    var isRow: Bool { isFlat && axis == .horizontal }

    /// The pages of lane `lane`, as places in `tabs`.
    func places(inLane lane: Int) -> Range<Int> {
        let start = lanes.prefix(lane).reduce(0, +)
        return start..<(start + (lanes.indices.contains(lane) ? lanes[lane] : 0))
    }

    /// The lane the page at place `index` stands in, and its place in it.
    func lane(of index: Int) -> (lane: Int, at: Int)? {
        var start = 0
        for (lane, count) in lanes.enumerated() {
            if index < start + count { return index >= start ? (lane, index - start) : nil }
            start += count
        }
        return nil
    }

    func contains(_ tab: Tab.ID) -> Bool { tabs.contains(tab) }

    /// The page beside this one: the next to its right, or, for the last,
    /// the one to its left. Of two, the other one. Where the keys go when
    /// this one leaves: a page shown before one that is minimized.
    func partner(of tab: Tab.ID) -> Tab.ID? {
        guard let index = tabs.firstIndex(of: tab), tabs.count > 1 else { return nil }
        if !hidden.isEmpty,
           let shown = tabs[(index + 1)...].first(where: { !hidden.contains($0) })
            ?? tabs[..<index].last(where: { !hidden.contains($0) }) { return shown }
        return index + 1 < tabs.count ? tabs[index + 1] : tabs[index - 1]
    }

    /// Whether `tab` stands before `other` in it (to the left, side by side).
    func isBefore(_ tab: Tab.ID, _ other: Tab.ID?) -> Bool {
        guard let other, let a = tabs.firstIndex(of: tab), let b = tabs.firstIndex(of: other) else { return false }
        return a < b
    }

    /// Every page but this one, in order.
    func others(than tab: Tab.ID) -> [Tab.ID] { tabs.filter { $0 != tab } }

    mutating func replace(_ old: Tab.ID, with new: Tab.ID) {
        tabs = tabs.map { $0 == old ? new : $0 }
        if focused == old { focused = new }
        if hidden.remove(old) != nil { hidden.insert(new) }
    }

    /// A page added beside `neighbour` (after it, or before it), or at the
    /// end: on the side the pages run along, the axis's own (to its right
    /// in a row of pages, below it in a column of them). The pages are made
    /// even, as each one coming in is given an equal share. Nothing when
    /// full, or already in it.
    @discardableResult
    mutating func insert(_ tab: Tab.ID, beside neighbour: Tab.ID? = nil, before: Bool = false) -> Bool {
        guard let neighbour, contains(neighbour) else {
            guard !isFull, !contains(tab) else { return false }
            tabs.append(tab)
            lanes.append(1)
            across.append(1)
            sizes = TabSplit.even(lanes.count)
            normalize()
            return true
        }
        let edge: Edge = axis == .horizontal ? (before ? .left : .right) : (before ? .top : .bottom)
        return insert(tab, beside: neighbour, on: edge)
    }

    /// A page added on `edge` of `neighbour`, as Arc lays a tab dropped on a
    /// page's side: on a side the lanes run along (left or right of a
    /// column), a lane of its own there, the lanes made even; on the other
    /// (above or below a page in its column), into that page's lane, its
    /// pages made even, the other lanes keeping their room. Nothing when
    /// full, or already in it.
    @discardableResult
    mutating func insert(_ tab: Tab.ID, beside neighbour: Tab.ID, on edge: Edge) -> Bool {
        guard !isFull, !contains(tab), let index = tabs.firstIndex(of: neighbour),
              let found = lane(of: index) else { return false }
        let lane = found.lane
        if alongLanes(edge) {
            // A lane of its own, before or after the neighbour's whole lane.
            let range = places(inLane: lane)
            let place = edge.before ? range.lowerBound : range.upperBound
            tabs.insert(tab, at: place)
            across.insert(1, at: place)
            lanes.insert(1, at: edge.before ? lane : lane + 1)
            sizes = TabSplit.even(lanes.count)
        } else {
            let place = index + (edge.before ? 0 : 1)
            tabs.insert(tab, at: place)
            across.insert(0, at: place)
            lanes[lane] += 1
            let range = places(inLane: lane)
            let even = 1 / Double(range.count)
            for i in range { across[i] = even }
        }
        normalize()
        return true
    }

    /// Whether a page can go on `edge` of the whole split, as a tab let go
    /// on the split's outer edge goes: along the lanes always (a lane of
    /// its own at that end); the other way only while every page has a lane
    /// of its own, which all become one lane beside it. A split already
    /// stacked both ways would need a third level for that.
    func takesWhole(_ edge: Edge) -> Bool { !isFull && (alongLanes(edge) || isFlat) }

    /// A page added on `edge` of the whole split (see takesWhole): on the
    /// left of everything, under everything. The lanes are made even.
    @discardableResult
    mutating func insert(_ tab: Tab.ID, onWhole edge: Edge) -> Bool {
        guard takesWhole(edge), !contains(tab) else { return false }
        if alongLanes(edge) {
            if edge.before {
                tabs.insert(tab, at: 0); across.insert(1, at: 0); lanes.insert(1, at: 0)
            } else {
                tabs.append(tab); across.append(1); lanes.append(1)
            }
        } else {
            // The pages there were, along the old axis, are one lane now,
            // across the new one, keeping their shares.
            let count = tabs.count
            let shares = sizes.count == count ? sizes : TabSplit.even(count)
            axis = axis == .horizontal ? .vertical : .horizontal
            if edge.before {
                tabs.insert(tab, at: 0); lanes = [1, count]; across = [1] + shares
            } else {
                tabs.append(tab); lanes = [count, 1]; across = shares + [1]
            }
        }
        sizes = TabSplit.even(lanes.count)
        settleAcross()
        normalize()
        return true
    }

    /// `added` put on `edge` of `base`, both kept as they are laid, as one
    /// split: each read as lanes going the way `edge` puts them side by side
    /// (or one above the other), and those lanes one after the other. Nil
    /// past four pages, or when either is stacked the other way already, a
    /// layout three deep.
    static func combine(_ base: TabSplit, _ added: TabSplit, on edge: Edge) -> TabSplit? {
        guard base.tabs.count + added.tabs.count <= most,
              Set(base.tabs).isDisjoint(with: added.tabs) else { return nil }
        let along: Axis = edge.across ? .horizontal : .vertical
        guard let one = base.lanesGoing(along), let two = added.lanesGoing(along) else { return nil }
        let lanes = edge.before ? two + one : one + two
        return TabSplit(tabs: lanes.flatMap(\.pages), axis: along, focused: added.tabs.first,
                        lanes: lanes.map(\.pages.count), across: lanes.flatMap(\.shares),
                        hidden: base.hidden.union(added.hidden))
    }

    /// Its pages as lanes going along `axis`: its own lanes when it goes
    /// that way; one lane of them all when every page has a lane of its own
    /// the other way; nil when it is stacked both ways.
    private func lanesGoing(_ axis: Axis) -> [(pages: [Tab.ID], shares: [Double])]? {
        if tabs.count == 1 { return [([tabs[0]], [1])] }
        if self.axis == axis {
            return lanes.indices.map { lane in
                let range = places(inLane: lane)
                return (Array(tabs[range]), Array(across[range]))
            }
        }
        guard isFlat else { return nil }
        return [(tabs, sizes.count == tabs.count ? sizes : TabSplit.even(tabs.count))]
    }

    /// Whether a page put on `edge` of another takes a lane of its own
    /// (the side the lanes run along) rather than joining that page's lane.
    func alongLanes(_ edge: Edge) -> Bool { edge.across == (axis == .horizontal) }

    /// A page out of it: the others keep their order and their places, and
    /// its share goes to the others in its lane in proportion, or, alone in
    /// its lane, the lane's to the other lanes. Whether two or more are
    /// left — one alone is no split, and the caller lets it go.
    @discardableResult
    mutating func remove(_ tab: Tab.ID) -> Bool {
        guard let index = tabs.firstIndex(of: tab) else { return tabs.count >= 2 }
        if let lane = lane(of: index)?.lane {
            tabs.remove(at: index)
            if across.indices.contains(index) { across.remove(at: index) }
            lanes[lane] -= 1
            if lanes[lane] == 0 {
                lanes.remove(at: lane)
                if sizes.indices.contains(lane) { sizes.remove(at: lane) }
                if sizes.count != lanes.count { sizes = TabSplit.even(lanes.count) }
                let total = sizes.reduce(0, +)
                if !lanes.isEmpty, total.isFinite, total > 0 { sizes = TabSplit.clamp(sizes.map { $0 / total }) }
            }
        } else {
            tabs.remove(at: index)
            lanes = Array(repeating: 1, count: tabs.count)
            sizes = TabSplit.even(tabs.count)
            across = Array(repeating: 1, count: tabs.count)
        }
        settleAcross()
        normalize()
        if focused == tab { focused = nil }
        hidden.remove(tab)
        settleHidden(near: index)
        return tabs.count >= 2
    }

    /// Every lane and every page in it even.
    mutating func makeEven() {
        sizes = TabSplit.even(lanes.count)
        across = lanes.flatMap { count in Array(repeating: 1 / Double(count), count: count) }
    }

    /// Each lane's pages' shares adding up to 1, none under its least; even
    /// where they don't say.
    private mutating func settleAcross() {
        if across.count != tabs.count { across = Array(repeating: 1, count: tabs.count) }
        for lane in lanes.indices {
            let range = places(inLane: lane)
            guard !range.isEmpty, range.upperBound <= across.count else { continue }
            let given = Array(across[range]).map { $0.isFinite && $0 > 0 ? $0 : 0 }
            let total = given.reduce(0, +)
            let shares = total > 0 ? TabSplit.clamp(given.map { $0 / total }) : TabSplit.even(range.count)
            for (i, share) in zip(range, shares) { across[i] = share }
        }
    }

    /// One shape for each layout: a single lane of several pages is the
    /// same pages along the other axis, a lane each; and the counts always
    /// match the pages.
    private mutating func normalize() {
        if lanes.reduce(0, +) != tabs.count || lanes.contains(where: { $0 <= 0 }) {
            lanes = Array(repeating: 1, count: tabs.count)
            sizes = TabSplit.even(tabs.count)
            across = Array(repeating: 1, count: tabs.count)
        }
        if lanes.count == 1, tabs.count > 1 {
            axis = axis == .horizontal ? .vertical : .horizontal
            let shares = across.count == tabs.count ? TabSplit.clamp(across) : TabSplit.even(tabs.count)
            lanes = Array(repeating: 1, count: tabs.count)
            sizes = shares
            across = Array(repeating: 1, count: tabs.count)
        }
        if sizes.count != lanes.count { sizes = TabSplit.even(lanes.count) }
        if across.count != tabs.count { settleAcross() }
    }

    /// The order turned round: each page where its opposite was, the lanes
    /// and the pages in them mirrored, as Swap Pages turns a row of pages.
    mutating func reverse() {
        tabs.reverse()
        lanes.reverse()
        sizes.reverse()
        across.reverse()
    }

    /// The narrowest share a page has, of `count`: a fifth of the stage
    /// for two, as it always was; a tenth for three or four.
    static func least(_ count: Int) -> Double { count <= 2 ? 0.2 : 0.1 }

    /// No page narrower than its least share; shares that add up to 1.
    static func clamp(_ sizes: [Double]) -> [Double] {
        if sizes.count == 2 {
            let first = min(0.8, max(0.2, sizes[0].isFinite ? sizes[0] : 0.5))
            return [first, 1 - first]
        }
        let finite = sizes.map { $0.isFinite && $0 > 0 ? $0 : 1 }
        let total = finite.reduce(0, +)
        guard total > 0 else { return even(sizes.count) }
        var shares = finite.map { $0 / total }
        guard shares.count > 2 else { return shares }
        // Raise any page under its least share, taking the difference from
        // the pages above it in proportion to what they have over theirs.
        let least = least(shares.count)
        let short = shares.reduce(0) { $0 + max(0, least - $1) }
        guard short > 0 else { return shares }
        let spare = shares.reduce(0) { $0 + max(0, $1 - least) }
        shares = shares.map { share in
            share < least ? least : share - (share - least) / spare * short
        }
        return shares
    }

    static func even(_ count: Int) -> [Double] {
        Array(repeating: 1 / Double(max(1, count)), count: count)
    }
}

// MARK: - pages minimized

extension TabSplit {
    /// The split as the stage shows it: the minimized pages out of it, the
    /// others taking their room as they do when a page leaves. The split
    /// itself keeps every page's place and share for when they are back.
    var shown: TabSplit {
        guard !hidden.isEmpty else { return self }
        var out = self
        for tab in tabs where hidden.contains(tab) { out.remove(tab) }
        return out
    }

    /// Whether a page can be minimized: one other has to stay on the stage.
    func canHide(_ tab: Tab.ID) -> Bool {
        contains(tab) && !hidden.contains(tab) && tabs.count - hidden.count > 1
    }

    @discardableResult
    mutating func hide(_ tab: Tab.ID) -> Bool {
        guard canHide(tab) else { return false }
        hidden.insert(tab)
        if focused == tab { focused = nil }
        return true
    }

    mutating func unhide(_ tab: Tab.ID) { hidden.remove(tab) }

    mutating func unhideAll() { hidden = [] }

    /// The same split, its shares to the last bit, with these pages
    /// minimized and no others, one always left showing.
    func hiding(_ pages: Set<Tab.ID>) -> TabSplit {
        var out = self
        out.hidden = pages
        out.settleHidden()
        return out
    }

    /// Only pages of the split, and never all of them: the one nearest the
    /// place `near` comes back when nothing else is left to show.
    private mutating func settleHidden(near: Int = 0) {
        guard !hidden.isEmpty else { return }
        hidden.formIntersection(tabs)
        if !tabs.isEmpty, hidden.count == tabs.count {
            hidden.remove(focused ?? tabs[min(near, tabs.count - 1)])
        }
    }

    /// The shares a divider left the pages on the stage with (`sizes` and
    /// `across` of `shown`), put on the whole split's: the pages shown share
    /// anew the room they had between them, and the minimized ones keep
    /// theirs.
    mutating func resizeShown(_ sizes: [Double], across shares: [Double]?) {
        let seen = shown
        guard sizes.count == seen.lanes.count, sizes.allSatisfy(\.isFinite) else { return }
        let sizes = TabSplit.clamp(sizes)
        let shares = shares.flatMap { $0.count == seen.tabs.count && $0.allSatisfy(\.isFinite) ? $0 : nil }
        let visible = tabs.indices.filter { !hidden.contains(tabs[$0]) }
        // The pages left are all of one lane, which `shown` turned into
        // lanes the other way (see normalize).
        if seen.axis != axis {
            let room = visible.reduce(0) { $0 + across[$1] }
            for (k, place) in visible.enumerated() { across[place] = sizes[k] * room }
            return settleAcross()
        }
        let left = lanes.indices.filter { lane in places(inLane: lane).contains { !hidden.contains(tabs[$0]) } }
        let room = left.reduce(0) { $0 + self.sizes[$1] }
        for (k, lane) in left.enumerated() { self.sizes[lane] = sizes[k] * room }
        self.sizes = TabSplit.clamp(self.sizes)
        guard let shares else { return }
        for lane in left {
            let places = places(inLane: lane).filter { !hidden.contains(tabs[$0]) }
            let room = places.reduce(0) { $0 + across[$1] }
            for place in places {
                guard let k = visible.firstIndex(of: place) else { continue }
                across[place] = shares[k] * room
            }
        }
        settleAcross()
    }
}

// MARK: - where the pages go

extension TabSplit {
    /// A divider between pages: between two lanes, the whole way across the
    /// stage, or between two pages of one lane, the length of that lane.
    enum Seam: Equatable {
        /// After lane `index`.
        case lanes(Int)
        /// After the page at `index` in lane `lane`.
        case pages(lane: Int, index: Int)
    }

    /// Where every page and divider goes in a stage `size` big, from its top
    /// left, the pages `gutter` apart: each lane its share along the axis,
    /// each page its share of its lane the other way, none narrower than
    /// `least` (its width) or shorter (its height) while there is room for
    /// that, what one is short taken from the others in proportion to what
    /// they have over it. `sizes` and `across` in place of the split's own,
    /// for a divider held.
    struct Geometry: Equatable {
        var pages: [CGRect]
        var seams: [(seam: Seam, frame: CGRect, upright: Bool)]

        static func == (a: Geometry, b: Geometry) -> Bool {
            a.pages == b.pages && a.seams.map(\.frame) == b.seams.map(\.frame)
        }
    }

    func geometry(in size: CGSize, gutter: CGFloat, least: CGSize = .zero,
                  sizes: [Double]? = nil, across: [Double]? = nil) -> Geometry {
        let sizes = sizes.flatMap { $0.count == lanes.count ? $0 : nil } ?? self.sizes
        let across = across.flatMap { $0.count == tabs.count ? $0 : nil } ?? self.across
        let wide = axis == .horizontal
        let along = wide ? size.width : size.height
        let other = wide ? size.height : size.width
        let leastAlong = wide ? least.width : least.height
        let leastOther = wide ? least.height : least.width
        let laneLengths = TabSplit.lengths(sizes, room: along - CGFloat(max(0, lanes.count - 1)) * gutter, least: leastAlong)
        var pages = Array(repeating: CGRect.zero, count: tabs.count)
        var seams: [(Seam, CGRect, Bool)] = []
        var start: CGFloat = 0
        for lane in lanes.indices {
            let range = places(inLane: lane)
            let length = laneLengths[lane]
            let shares = range.map { across.indices.contains($0) ? across[$0] : 1 / Double(range.count) }
            let pageLengths = TabSplit.lengths(shares, room: other - CGFloat(max(0, range.count - 1)) * gutter, least: leastOther)
            var cross: CGFloat = 0
            for (k, place) in range.enumerated() {
                let l = pageLengths[k]
                pages[place] = wide ? CGRect(x: start, y: cross, width: length, height: l)
                    : CGRect(x: cross, y: start, width: l, height: length)
                cross += l
                if k < range.count - 1 {
                    let frame = wide ? CGRect(x: start, y: cross, width: length, height: gutter)
                        : CGRect(x: cross, y: start, width: gutter, height: length)
                    seams.append((.pages(lane: lane, index: k), frame, !wide))
                    cross += gutter
                }
            }
            start += length
            if lane < lanes.count - 1 {
                let frame = wide ? CGRect(x: start, y: 0, width: gutter, height: other)
                    : CGRect(x: 0, y: start, width: other, height: gutter)
                seams.append((.lanes(lane), frame, wide))
                start += gutter
            }
        }
        return Geometry(pages: pages, seams: seams)
    }

    /// Whether every page gets its least room in a stage `size` big.
    func fits(in size: CGSize, gutter: CGFloat, least: CGSize) -> Bool {
        let wide = axis == .horizontal
        let along = wide ? size.width : size.height
        let other = wide ? size.height : size.width
        let leastAlong = wide ? least.width : least.height
        let leastOther = wide ? least.height : least.width
        guard along - CGFloat(max(0, lanes.count - 1)) * gutter >= CGFloat(lanes.count) * leastAlong else { return false }
        return lanes.allSatisfy { count in
            other - CGFloat(max(0, count - 1)) * gutter >= CGFloat(count) * leastOther
        }
    }

    /// Lengths from shares of `room`, none under `least` where there is room
    /// for that: what one is short is taken from the others in proportion
    /// to what they have over theirs. Of two, the first clamped between the
    /// least and the room less the least, as the divider always was.
    static func lengths(_ shares: [Double], room: CGFloat, least: CGFloat) -> [CGFloat] {
        guard !shares.isEmpty else { return [] }
        let room = max(0, room)
        if shares.count == 1 { return [room] }
        if shares.count == 2, room >= 2 * least {
            let first = min(max(room * CGFloat(shares[0]), least), room - least)
            return [first, room - first]
        }
        var lengths = shares.map { room * CGFloat($0) }
        let short = lengths.reduce(0) { $0 + max(0, least - $1) }
        guard short > 0 else { return lengths }
        let spare = lengths.reduce(0) { $0 + max(0, $1 - least) }
        guard spare > 0, room >= CGFloat(shares.count) * least else {
            return Array(repeating: room / CGFloat(shares.count), count: shares.count)
        }
        lengths = lengths.map { $0 < least ? least : $0 - ($0 - least) / spare * short }
        return lengths
    }
}
