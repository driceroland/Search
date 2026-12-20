import AppKit
import SwiftUI

/// A tab's existing drag gesture asks these passive markers what is under the
/// pointer. They never receive a mouse event or create a second drag session.
struct SplitDropZone: NSViewRepresentable {
    enum Kind: Equatable { case stage, strip }

    let browser: Browser
    let tab: Tab?
    let kind: Kind

    func makeNSView(context: Context) -> Marker {
        let view = Marker()
        view.browser = browser
        view.tab = tab
        view.kind = kind
        TabDrag.shared.register(view)
        return view
    }

    func updateNSView(_ view: Marker, context: Context) {
        view.browser = browser
        view.tab = tab
        view.kind = kind
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Marker, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    static func dismantleNSView(_ view: Marker, coordinator: ()) {
        TabDrag.shared.unregister(view)
    }

    final class Marker: NSView {
        weak var browser: Browser?
        weak var tab: Tab?
        var kind: Kind = .strip

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}

/// The half a carried pair lets go of, once it has been shown: the pair's
/// own item dims the half that stays (see SplitTabItem, IconPair). Apart
/// from TabDrag, so a split shown over a page redraws no pair in the row.
@MainActor
final class PairSeparation: ObservableObject {
    static let shared = PairSeparation()
    @Published fileprivate(set) var leaving: Tab.ID?
    private init() {}
}

/// A tab carried down the column and held over the middle of another tab:
/// let go, the two become a split, side by side in one row. Which half the
/// carried tab takes is where the hand is across the row, the left half or
/// the right, and it can be moved from one to the other before letting go.
/// Apart from TabDrag for the same reason as PairSeparation: only the rows'
/// hints watch it.
@MainActor
final class TabMerge: ObservableObject {
    static let shared = TabMerge()

    struct Shown: Equatable {
        let browserID: ObjectIdentifier
        let targetID: Tab.ID
        let sourceID: Tab.ID
        let onLeft: Bool
    }

    @Published fileprivate(set) var shown: Shown?
    private init() {}
}

/// Only the Stage observes `preview`; the browser's tab row stays still while
/// the pointer moves across a page. A marker is weakly kept and checked in
/// the source window before it can become a target.
@MainActor
final class TabDrag: ObservableObject {
    static let shared = TabDrag()

    /// The side of a page a carried tab goes to: left or right of it, side
    /// by side, or above or below it, stacked (TabSplit.Edge).
    typealias Side = TabSplit.Edge

    struct Preview: Equatable {
        let browserID: ObjectIdentifier
        let targetID: Tab.ID
        let side: Side
        /// The tab being carried, to name it in the half it would take.
        var sourceID: Tab.ID? = nil
    }

    enum Drop {
        case stage(Tab, edge: TabSplit.Edge)
        case strip(Tab?)
        /// Onto another tab in the column: the two side by side.
        case onto(Tab, onLeft: Bool)
        case outside
        case cancelled
    }

    @Published private(set) var preview: Preview?
    @Published private(set) var cancelledID: Tab.ID?
    /// The page a carried tab is over, anywhere on it, when that page could
    /// be split with it: its edges are shown as the places that split it
    /// (see SplitDropHint), before the hand has reached one or stopped.
    /// Over the middle nothing splits, and nothing used to say where would.
    @Published private(set) var over: Over?

    struct Over: Equatable {
        let browserID: ObjectIdentifier
        let targetID: Tab.ID
        /// Over a split the carried tab isn't in: the sides of the whole
        /// split it could go on, which are marked around all its pages.
        var whole: Set<Side>? = nil
    }

    private final class WeakMarker {
        weak var view: SplitDropZone.Marker?
        init(_ view: SplitDropZone.Marker) {
            self.view = view
        }
    }

    private var markers: [ObjectIdentifier: WeakMarker] = [:]
    private weak var sourceBrowser: Browser?
    private weak var gestureTab: Tab?
    private weak var sourceTab: Tab?
    private var target: Drop = .outside
    /// The half of a pair let go of before `before` (nil: at the end), once
    /// the hand has rested over that place: a pair comes apart only where
    /// that was shown, as a page splits only where its split was.
    private var separation: (leaving: Tab.ID, before: Tab.ID?)?
    /// The tab the press that picked this one up put away (#625): a tab in
    /// the column opens as the button goes down, so carried onto the page it
    /// meets its own page and splits nothing. Once the hand is over that
    /// page, the one that was there before comes back, to split with, as it
    /// was before the press when tabs opened on letting go.
    private var putAway: Tab.ID?
    private var escapeMonitor: Any?
    /// The drag is down the column, where tabs can be dropped onto tabs.
    private var inColumn = false

    /// A page's sides split it, a band of either side two fifths of its
    /// width, and no narrower than this: only a strip down the middle,
    /// crossed on the way elsewhere, splits nothing. A quarter of the width
    /// was too little: a split often showed only once the tab was right at
    /// the page's edge (idea 1392).
    nonisolated static let band: CGFloat = 120
    nonisolated static let bandShare: CGFloat = 0.4

    /// The band of either side of a page `width` wide that splits it: as
    /// drawn (SplitDropHint) and as read (match), never more than half.
    nonisolated static func band(for width: CGFloat) -> CGFloat {
        min(width / 2, max(band, width * bandShare))
    }

    /// The side of a page from `minX` to `maxX` that a hand at `x` would
    /// split, nil over the middle. The side already shown keeps `slack`
    /// more before it lets go.
    /// Left or right only, along a line from `minX` to `maxX`.
    nonisolated static func side(at x: CGFloat, from minX: CGFloat, to maxX: CGFloat, shown: Side? = nil) -> Side? {
        guard x >= minX, x <= maxX else {
            return nil
        }
        let band = band(for: maxX - minX)
        if x <= minX + band + (shown == .left ? slack : 0) {
            return .left
        }
        if x >= maxX - band - (shown == .right ? slack : 0) {
            return .right
        }
        return nil
    }
    /// How far out of the band the pointer goes before a shown split lets go.
    nonisolated static let slack: CGFloat = 20

    /// The band along a page's top or bottom that stacks a page there, as
    /// Arc's do: under a fifth of its height, no less than `downBand`, never
    /// more than half. Much narrower than the sides', which split it side
    /// by side, the way most pages are split: a tab carried in from the
    /// column at a row's height, or to the middle for a window of its own,
    /// passes over the top of the page and shouldn't stack it there.
    nonisolated static let downBand: CGFloat = 64
    nonisolated static let downShare: CGFloat = 0.18

    nonisolated static func downBand(for height: CGFloat) -> CGFloat {
        min(height / 2, max(downBand, height * downShare))
    }

    /// Whether a page `height` tall has room for two, one above the other.
    nonisolated static func stacks(height: CGFloat) -> Bool {
        height >= 2 * 160 + 7
    }

    /// The side of a page `frame` (in screen points, its top the maximum y)
    /// that a hand at `point` would put a page on, nil over the middle: the
    /// band it is deepest... least deep into, of the sides' bands it is in.
    /// The side already shown keeps `slack` more before it lets go.
    /// `stacks`: the top and bottom count too.
    nonisolated static func edge(
        at point: CGPoint,
        in frame: CGRect,
        shown: Side? = nil,
        stacks: Bool = true,
        allowed: Set<Side>? = nil
    ) -> Side? {
        guard point.x >= frame.minX,
              point.x <= frame.maxX,
              point.y >= frame.minY,
              point.y <= frame.maxY else {
            return nil
        }
        let across = band(for: frame.width)
        let down = downBand(for: frame.height)
        var sides: [(Side, CGFloat, CGFloat)] = [
            (.left, point.x - frame.minX, across),
            (.right, frame.maxX - point.x, across),
        ]
        if stacks {
            sides += [(.top, frame.maxY - point.y, down), (.bottom, point.y - frame.minY, down)]
        }
        if let allowed {
            sides = sides.filter { allowed.contains($0.0) }
        }
        let inside = sides.compactMap { side, depth, band -> (Side, CGFloat)? in
            let reach = band + (shown == side ? slack : 0)
            return depth <= reach ? (side, depth / max(1, band)) : nil
        }
        // The side shown wins a tie, so the hand on a corner doesn't flicker.
        return inside.min { a, b in a.1 == b.1 ? a.0 == shown : a.1 < b.1 }?.0
    }
    /// The pointer at rest in a band — moved less than this in `still` — is
    /// what shows the split. No fixed wait, and no flicker from a tab
    /// carried straight across.
    static let settle: CGFloat = 6
    nonisolated static let still: TimeInterval = 0.09
    /// How long a carried pair's half rests over another tab before it is
    /// shown coming apart: longer than a split over a page, since the hand
    /// slows to a crawl right there on its way to moving the pair a place.
    static let parting: TimeInterval = 0.3
    /// How long after the press that opened it a drag still counts as that
    /// press's: a hand may hold a tab a while before it sets off.
    static let pressed: TimeInterval = 10
    /// The middle of a row down the column, this share of its height above
    /// and below its centre, is what takes a tab onto it; the rest of the row
    /// is where the carried tab goes past it to move a place (see
    /// Carried.slot(pointer:)), which waits for the hand to be through it.
    static let ontoShare: CGFloat = 0.25

    /// Where the pointer has been lately, for whether it has settled.
    private var trail: [(point: NSPoint, at: TimeInterval)] = []
    /// A look again once the pointer may have come to rest.
    private var recheck: DispatchWorkItem?

    private init() {}

    func register(_ view: SplitDropZone.Marker) {
        markers[ObjectIdentifier(view)] = WeakMarker(view)
    }

    func unregister(_ view: SplitDropZone.Marker) {
        markers[ObjectIdentifier(view)] = nil
    }

    /// `column`: carried down the column, where a tab held over the middle of
    /// another becomes a split with it (see TabMerge).
    func update(browser: Browser, tab: Tab, translation: CGSize, column: Bool = false) -> Bool {
        guard browser.prefs.splitView else {
            return false
        }
        if sourceBrowser !== browser || gestureTab !== tab {
            let pointer = pointer(in: browser)
            let origin = NSPoint(x: pointer.x - translation.width, y: pointer.y + translation.height)
            begin(browser: browser, tab: tab, at: origin)
        }
        guard cancelledID != tab.id else {
            return true
        }
        guard sourceTab != nil else {
            return false
        }
        let point = pointer(in: browser)
        bringBack(browser: browser, at: point)
        let now = ProcessInfo.processInfo.systemUptime
        trail.append((point, now))
        trail.removeAll { now - $0.at > 0.5 }
        inColumn = column
        return look(browser: browser, at: point)
    }

    /// The split under the pointer, shown once the pointer has settled in an
    /// edge band, or kept while it is still near the one shown.
    @discardableResult
    private func look(browser: Browser, at point: NSPoint) -> Bool {
        guard let sourceTab else {
            return false
        }
        if inColumn, let onto = ontoRow(browser: browser, source: sourceTab, at: point) {
            if over != nil {
                over = nil
            }
            if preview != nil {
                preview = nil
            }
            if separation != nil {
                showSeparation(nil)
            }
            target = .onto(onto.tab, onLeft: onto.onLeft)
            let wanted = TabMerge.Shown(
                browserID: ObjectIdentifier(browser),
                targetID: onto.tab.id,
                sourceID: sourceTab.id,
                onLeft: onto.onLeft
            )
            let merge = TabMerge.shared
            if merge.shown == wanted {
                return true
            }
            // Already shown on this tab: the other half follows the hand at
            // once, with no wait.
            if merge.shown?.targetID == wanted.targetID && merge.shown?.sourceID == wanted.sourceID {
                merge.shown = wanted
                return true
            }
            if merge.shown != nil {
                merge.shown = nil
            }
            guard settled(at: point) else {
                recheck?.cancel()
                let work = DispatchWorkItem { [weak self, weak browser] in
                    guard let self, let browser, self.sourceBrowser === browser else {
                        return
                    }
                    self.look(browser: browser, at: self.pointer(in: browser))
                }
                recheck = work
                DispatchQueue.main.asyncAfter(deadline: .now() + TabDrag.still, execute: work)
                return true
            }
            merge.shown = wanted
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            return true
        }
        if TabMerge.shared.shown != nil {
            TabMerge.shared.shown = nil
        }
        let page = splittablePage(browser: browser, source: sourceTab, at: point)
        let now = page.map { page in
            Over(
                browserID: ObjectIdentifier(browser),
                targetID: page.id,
                whole: sides(browser: browser, source: sourceTab, page: page)
            )
        }
        if over != now {
            over = now
        }
        let matched = match(browser: browser, source: sourceTab, at: point)
        target = matched
        if case .strip(let place) = matched {
            if preview != nil {
                preview = nil
            }
            separate(sourceTab, before: place, browser: browser, at: point)
            return false
        }
        if separation != nil {
            showSeparation(nil)
        }
        guard case .stage(let page, let edge) = matched else {
            recheck?.cancel()
            if preview != nil {
                preview = nil
            }
            return false
        }
        let wanted = Preview(
            browserID: ObjectIdentifier(browser),
            targetID: page.id,
            side: edge,
            sourceID: sourceTab.id
        )
        if preview == wanted {
            return true
        }
        guard settled(at: point) else {
            // Look again once it may have stopped: a hand at rest sends
            // nothing more to look at.
            recheck?.cancel()
            let work = DispatchWorkItem { [weak self, weak browser] in
                guard let self, let browser, self.sourceBrowser === browser else {
                    return
                }
                self.look(browser: browser, at: self.pointer(in: browser))
            }
            recheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + TabDrag.still, execute: work)
            return true
        }
        preview = wanted
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        return true
    }

    /// A carried pair's half over another tab, or past the last: the half
    /// that stays dims once the hand rests there, with the same tick as a
    /// split shown over a page. Carried along without stopping, or nudged
    /// past the pair's own edge on the way to its new place, it shows
    /// nothing, and the pair is let go of as one (#883).
    private func separate(_ half: Tab, before place: Tab?, browser: Browser, at point: NSPoint) {
        if let separation, separation.leaving == half.id, separation.before == place?.id {
            return
        }
        if separation != nil {
            showSeparation(nil)
        }
        // Known for less than that, the hand has only just set off: a
        // single point isn't a hand at rest.
        let now = ProcessInfo.processInfo.systemUptime
        let known = trail.first.map { now - $0.at >= TabDrag.parting } ?? false
        guard known, settled(at: point, for: TabDrag.parting) else {
            recheck?.cancel()
            let work = DispatchWorkItem { [weak self, weak browser] in
                guard let self, let browser, self.sourceBrowser === browser else {
                    return
                }
                self.look(browser: browser, at: self.pointer(in: browser))
            }
            recheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + TabDrag.parting + 0.02, execute: work)
            return
        }
        showSeparation((half.id, place?.id))
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func showSeparation(_ shown: (leaving: Tab.ID, before: Tab.ID?)?) {
        separation = shown
        if PairSeparation.shared.leaving != shown?.leaving {
            PairSeparation.shared.leaving = shown?.leaving
        }
    }

    private func settled(at point: NSPoint, for still: TimeInterval = TabDrag.still) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let recent = trail.filter { now - $0.at <= still }
        // Nothing new for a while: at rest.
        guard let first = recent.first else {
            return true
        }
        return recent.allSatisfy { hypot($0.point.x - point.x, $0.point.y - point.y) < TabDrag.settle }
            && hypot(first.point.x - point.x, first.point.y - point.y) < TabDrag.settle
    }

    func finish(browser: Browser, tab: Tab) -> (source: Tab, drop: Drop, point: NSPoint) {
        let source = sourceTab ?? tab
        let point = pointer(in: browser)
        var result: Drop
        if cancelledID == tab.id {
            result = .cancelled
        } else if sourceBrowser === browser && gestureTab === tab,
                  let shown = TabMerge.shared.shown,
                  shown.sourceID == source.id,
                  shown.browserID == ObjectIdentifier(browser),
                  let onto = browser.tabs.first(where: { $0.id == shown.targetID }) {
            // Onto a tab only where that was shown, on the side shown.
            result = .onto(onto, onLeft: shown.onLeft)
        } else if sourceBrowser === browser && gestureTab === tab {
            result = match(browser: browser, source: source, at: point)
            if case .onto = result {
                result = .outside
            }
            // A split only where one was shown.
            if case .stage(let page, let edge) = result,
               preview != Preview(
                   browserID: ObjectIdentifier(browser),
                   targetID: page.id,
                   side: edge,
                   sourceID: sourceTab?.id
               ) {
                result = .outside
            }
            // A pair apart only where that was shown.
            if case .strip(let place) = result,
               separation.map({ $0.leaving == source.id && $0.before == place?.id }) != true {
                result = .outside
            }
        } else {
            result = .outside
        }
        clear()
        return (source, result, point)
    }

    /// The drag callback is delivered with a window-local NSEvent. Use that
    /// event as the source of truth: synthesized drags need not move macOS's
    /// global mouse location at the same time.
    /// A test's hand, in screen points: a window off every screen gets its
    /// events from the test, and the gesture hears them once AppKit's event
    /// is no longer current, so neither would say where the hand is.
    static var testPointer: NSPoint?

    func pointer(in browser: Browser) -> NSPoint {
        if Store.testing, let point = TabDrag.testPointer {
            return point
        }
        if let window = browser.window,
           let event = NSApp.currentEvent,
           event.window === window,
           event.type == .leftMouseDragged || event.type == .leftMouseUp {
            return window.convertToScreen(NSRect(origin: event.locationInWindow, size: .zero)).origin
        }
        return NSEvent.mouseLocation
    }

    private func begin(browser: Browser, tab: Tab, at origin: NSPoint) {
        clear()
        cancelledID = nil
        sourceBrowser = browser
        gestureTab = tab
        sourceTab = sourceHalf(browser: browser, gesture: tab, at: origin)
        // Opened by this very press: the tab on screen before it, if it is
        // still open. A press long ago, or one that opened nothing, leaves
        // the page as it is.
        let now = ProcessInfo.processInfo.systemUptime
        if let opened = TabPress.openedAt,
           now - opened < TabDrag.pressed,
           let came = browser.cameFrom,
           came.at >= opened,
           let before = came.id,
           browser.visibleTabIDs.contains(tab.id),
           !browser.visibleTabIDs.contains(before),
           browser.tabs.contains(where: { $0.id == before }) {
            putAway = before
        }
        // Escape is the drag's only while the button is down. A gesture
        // taken away mid-drag never says it ended, and its monitor stayed
        // to eat the next Escape anywhere, one meant for a video's full
        // screen too, which then took two.
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53,
                  NSEvent.pressedMouseButtons & 1 != 0,
                  let self,
                  self.gestureTab != nil else {
                return event
            }
            self.cancel()
            return nil
        }
    }

    /// The tab a drop would take when the drag picked up `tab`: of a pair,
    /// the half under the hand. Nil until the drag has been updated.
    func source(of tab: Tab) -> Tab? {
        gestureTab === tab ? sourceTab : nil
    }

    /// The gesture carrying `tab` was taken away mid-drag (see CarryGuard):
    /// what it showed goes, and its Escape with it.
    func callOff(_ tab: Tab) {
        guard gestureTab === tab else {
            return
        }
        clear()
    }

    func cancel() {
        // The monitor goes first: a drag whose tab has gone has nothing to
        // cancel, and kept, its monitor would go on asking.
        removeMonitor()
        guard let gestureTab else {
            return
        }
        cancelledID = gestureTab.id
        preview = nil
        over = nil
        TabMerge.shared.shown = nil
        showSeparation(nil)
        target = .cancelled
        removeMonitor()
    }

    /// The hand over the carried tab's own page (or its pair's): the page
    /// that was on screen before the press comes back, once.
    private func bringBack(browser: Browser, at point: NSPoint) {
        guard let back = putAway, let source = sourceTab, let window = browser.window else {
            return
        }
        let own = browser.split(for: source)?.tabs ?? [source.id]
        markers = markers.filter { $0.value.view != nil }
        let overOwn = markers.values.compactMap(\.view).contains { view in
            view.kind == .stage && view.browser === browser && view.window === window
                && !view.isHiddenOrHasHiddenAncestor
                && view.tab.map { own.contains($0.id) } == true
                && window.convertToScreen(view.convert(view.bounds, to: nil)).contains(point)
        }
        guard overOwn else {
            return
        }
        putAway = nil
        if let tab = browser.tabs.first(where: { $0.id == back }) {
            browser.select(tab)
        }
    }

    private func clear() {
        recheck?.cancel()
        recheck = nil
        trail = []
        preview = nil
        over = nil
        if TabMerge.shared.shown != nil {
            TabMerge.shared.shown = nil
        }
        inColumn = false
        showSeparation(nil)
        sourceBrowser = nil
        gestureTab = nil
        sourceTab = nil
        putAway = nil
        target = .outside
        removeMonitor()
    }

    private func removeMonitor() {
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
        }
        escapeMonitor = nil
    }

    /// The page under the hand, anywhere on it, that the carried tab could
    /// be split with.
    private func splittablePage(browser: Browser, source: Tab, at point: NSPoint) -> Tab? {
        guard let window = browser.window, !overTabs(browser: browser, at: point) else {
            return nil
        }
        markers = markers.filter { $0.value.view != nil }
        return markers.values.compactMap(\.view).first { view in
            view.kind == .stage && view.browser === browser && view.window === window
                && !view.isHiddenOrHasHiddenAncestor
                && view.tab.map { takes(browser: browser, source: source, page: $0) } == true
                && window.convertToScreen(view.convert(view.bounds, to: nil)).contains(point)
        }?.tab
    }

    /// The hand over the column or the strip, whatever lies under them.
    private func overTabs(browser: Browser, at point: NSPoint) -> Bool {
        guard let window = browser.window else {
            return false
        }
        return markers.values.compactMap(\.view).contains { view in
            view.kind == .strip && view.browser === browser && view.window === window && !view
                .isHiddenOrHasHiddenAncestor
                && window.convertToScreen(view.convert(view.bounds, to: nil)).contains(point)
        }
    }

    private func match(browser: Browser, source: Tab, at point: NSPoint) -> Drop {
        guard let window = browser.window else {
            return .outside
        }
        markers = markers.filter { $0.value.view != nil }
        let candidates = markers.values.compactMap(\.view).filter { view in
            view.browser === browser && view.window === window && !view.isHiddenOrHasHiddenAncestor
                && window.convertToScreen(view.convert(view.bounds, to: nil)).contains(point)
        }
        // The column out over the page (Fold.swift) lies over the page's
        // edge: a tab carried along it to a new place splits nothing there
        // (idea 1025). Its strip's marker says the hand is on the column.
        let overTabs = candidates.contains { $0.kind == .strip }
        if !overTabs, let stage = candidates.first(where: { view in
            view.kind == .stage && view.tab.map { takes(browser: browser, source: source, page: $0) } == true
        }), let page = stage.tab {
            var frame = window.convertToScreen(stage.convert(stage.bounds, to: nil))
            var allowed: Set<Side>? = nil
            // A page of a split the carried tab isn't in: the split is one
            // place, and its outer edges are where the tab goes. A tab of a
            // split carries its whole split with it.
            if let sides = sides(browser: browser, source: source, page: page) {
                if let pair = browser.split(for: page) {
                    frame = wholeFrame(of: pair, browser: browser, window: window) ?? frame
                }
                allowed = sides
            }
            // The side shown keeps a little more room before it lets go.
            let shown = preview.flatMap {
                pair(of: $0.targetID, browser: browser) == pair(
                    of: page.id,
                    browser: browser
                ) ? $0.side : nil
            }
            if let edge = TabDrag.edge(
                at: point,
                in: frame,
                shown: shown,
                stacks: TabDrag.stacks(height: frame.height),
                allowed: allowed
            ) {
                // Over the same split, the page named is the one shown, so
                // moving between its pages doesn't show it again.
                if let shown = preview,
                   shown.side == edge,
                   allowed != nil,
                   pair(of: shown.targetID, browser: browser) == pair(of: page.id, browser: browser),
                   let same = browser.tabs.first(where: { $0.id == shown.targetID }) {
                    return .stage(same, edge: edge)
                }
                return .stage(page, edge: edge)
            }
        }
        // Not `pair`: a local of that name, even declared down here, hides
        // pair(of:browser:) from the closures above for Swift 6.3 (#2245).
        guard let carried = browser.split(for: source) else {
            return .outside
        }
        if let stripTab = candidates.first(where: { view in
            view.kind == .strip && view.tab.map { !carried.contains($0.id) } == true
        }), let page = stripTab.tab {
            return .strip(page)
        }
        if candidates.contains(where: { view in
            view.kind == .strip && view.tab.map { carried.contains($0.id) } == true
        }) {
            return .outside
        }
        if candidates.contains(where: { $0.kind == .strip && $0.tab == nil }) {
            return .strip(nil)
        }
        return .outside
    }

    /// Whether the carried tab, or the split it is in, can go beside `page`.
    private func takes(browser: Browser, source: Tab, page: Tab) -> Bool {
        if let carried = browser.split(for: source), !carried.contains(page.id) {
            return !browser.groupDropSides(source, onto: page).isEmpty
        }
        return browser.canJoin(source, beside: page)
    }

    /// The sides of the whole split (or page) the carried tab or split can
    /// go on; nil for a page alone, or of the carried tab's own split,
    /// whose every side is the page's own.
    private func sides(browser: Browser, source: Tab, page: Tab) -> Set<Side>? {
        if let carried = browser.split(for: source), !carried.contains(page.id) {
            return browser.groupDropSides(source, onto: page)
        }
        if browser.dropsOnWholeSplit(source, onto: page), let pair = browser.split(for: page) {
            return Set(Side.allCases.filter(pair.takesWhole))
        }
        return nil
    }

    /// The split a page is in, or the page alone.
    private func pair(of id: Tab.ID, browser: Browser) -> [Tab.ID] {
        browser.tabs.first { $0.id == id }.flatMap { browser.split(for: $0)?.tabs } ?? [id]
    }

    /// The whole split's frame on screen: all its pages' together.
    private func wholeFrame(of pair: TabSplit, browser: Browser, window: NSWindow) -> CGRect? {
        let frames = markers.values.compactMap(\.view).filter { view in
            view.kind == .stage && view.browser === browser && view.window === window
                && !view.isHiddenOrHasHiddenAncestor && view.tab.map { pair.contains($0.id) } == true
        }.map { window.convertToScreen($0.convert($0.bounds, to: nil)) }
        guard let first = frames.first else {
            return nil
        }
        return frames.dropFirst().reduce(first) { $0.union($1) }
    }

    /// The tab in the column whose middle the hand is over, that the carried
    /// one could go beside, and which half of it the hand is on. Not the
    /// carried tab, nor a page of its own split, nor a pin: a pin's row is
    /// the pins' to move along (see SideBar's pinned rows).
    private func ontoRow(browser: Browser, source: Tab, at point: NSPoint) -> (tab: Tab, onLeft: Bool)? {
        guard let window = browser.window, source.pin == nil else {
            return nil
        }
        let own = browser.split(for: source)?.tabs ?? [source.id]
        markers = markers.filter { $0.value.view != nil }
        for view in markers.values.compactMap(\.view) {
            guard view.kind == .strip,
                  view.browser === browser,
                  view.window === window,
                  !view.isHiddenOrHasHiddenAncestor,
                  let tab = view.tab,
                  !own.contains(tab.id),
                  tab.pin == nil,
                  browser.canJoin(source, beside: tab) else {
                continue
            }
            let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
            let middle = frame.height * TabDrag.ontoShare
            guard frame.contains(point), abs(point.y - frame.midY) <= middle else {
                continue
            }
            return (tab, point.x < frame.midX)
        }
        return nil
    }

    private func sourceHalf(browser: Browser, gesture: Tab, at point: NSPoint) -> Tab {
        guard let pair = browser.split(for: gesture), let window = browser.window else {
            return gesture
        }
        markers = markers.filter { $0.value.view != nil }
        return markers.values.compactMap(\.view).first { view in
            view.kind == .strip && view.browser === browser && view.window === window
                && view.tab.map({ pair.contains($0.id) }) == true
                && window.convertToScreen(view.convert(view.bounds, to: nil)).contains(point)
        }?.tab ?? gesture
    }
}
