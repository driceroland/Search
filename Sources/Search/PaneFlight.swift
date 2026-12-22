import AppKit
import SwiftUI

// A page of a split minimized from its toolbar (PaneToolbar): the page leaves
// the stage, and its button turns into the tab's favicon, glides to the right
// end of the tab's row in the sidebar and lands there as the button that brings
// the page back. With no right end to a tab (icons only, a pinned square), it
// lands on its icon. With Reduce Motion or Reduce animations on nothing flies:
// the button is simply there. The page itself stays loaded, as a tab behind another
// does (TabSplit.hidden), so it comes back as it was, scrolled where it was.

/// One page on its way to its mark.
struct PaneTrip: Identifiable {
    let id = UUID()
    let tab: Tab
    /// The button's frame, in the window's top-left points.
    let from: CGRect
    let duration: Double
    let began = Date()
}

/// Where each page's minimize button and each tab's mark are. Held, not drawn
/// from: the marks move as the row does, and a flight follows them there.
@MainActor
final class PaneSpots {
    enum Kind { case button, mark }

    final class Spot: NSView {
        var tab: Tab.ID?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    private struct Held { weak var view: Spot? }
    private var held: [Kind: [Tab.ID: Held]] = [:]

    func put(_ view: Spot, _ kind: Kind, for tab: Tab.ID) {
        view.tab = tab
        if held[kind]?[tab]?.view === view { return }
        held[kind] = (held[kind] ?? [:]).filter { $0.value.view != nil }
        held[kind]?[tab] = Held(view: view)
    }

    /// Its frame in its window's top-left points; nil while it isn't in
    /// sight: scrolled out of the column, folded away with it, or not drawn.
    func frame(_ kind: Kind, of tab: Tab.ID) -> CGRect? {
        guard let view = held[kind]?[tab]?.view, view.tab == tab,
              let content = view.window?.contentView,
              !view.isHiddenOrHasHiddenAncestor, !view.visibleRect.isEmpty else { return nil }
        let rect = view.convert(view.bounds, to: nil)
        let frame = CGRect(x: rect.minX, y: content.bounds.height - rect.maxY, width: rect.width, height: rect.height)
        return frame.intersects(content.bounds) ? frame : nil
    }
}

/// Behind a button or a mark: says where it is.
struct PaneSpot: NSViewRepresentable {
    let spots: PaneSpots
    let kind: PaneSpots.Kind
    let tab: Tab.ID

    func makeNSView(context: Context) -> PaneSpots.Spot { PaneSpots.Spot() }
    func updateNSView(_ view: PaneSpots.Spot, context: Context) { spots.put(view, kind, for: tab) }
}

extension Browser {
    /// The minimize button on a page's toolbar, or Minimize this split tab in
    /// its tab's menu (Settings › Tabs › Enable minimizing Split Tabs): the page off the stage, the
    /// others taking its room, until its mark in the sidebar is clicked.
    /// The last page on the stage stays.
    func minimizePane(_ tab: Tab) {
        guard canMinimize(tab) else { return }
        // Off before its page is: the page closes a moment behind it, the
        // button on the row not there until it lands.
        guard let from = paneSpots.frame(.button, of: tab.id), !Motion.reduced, window?.isVisible == true else {
            return closeMinimized(tab)
        }
        let trip = PaneTrip(tab: tab, from: from, duration: PaneFlight.duration(light: Motion.light))
        paneTrips.append(trip)
        DispatchQueue.main.asyncAfter(deadline: .now() + PaneFlight.lead) { [weak self] in
            // Gone to in the meantime, it stays (see activeID).
            guard let self, paneTrips.contains(where: { $0.id == trip.id }) else { return }
            closeMinimized(tab)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + trip.duration) { [weak self] in
            self?.paneTrips.removeAll { $0.id == trip.id }
        }
    }

    /// Not the last page on the stage, those about to leave it counted as
    /// gone.
    func canMinimize(_ tab: Tab) -> Bool {
        prefs.minimizesSplitTabs && settledSplit(of: tab)?.canHide(tab.id) == true
    }

    /// Its button is on its way to the sidebar.
    func isMinimizing(_ id: Tab.ID) -> Bool { paneTrips.contains { $0.tab.id == id } }

    /// The tab's split once every page on its way out has left.
    private func settledSplit(of tab: Tab) -> TabSplit? {
        guard var pair = split(for: tab) else { return nil }
        for trip in paneTrips { pair.hide(trip.tab.id) }
        return pair
    }

    private func closeMinimized(_ tab: Tab) {
        guard split(for: tab)?.canHide(tab.id) == true else {
            paneTrips.removeAll { $0.tab.id == tab.id }
            return
        }
        if activeID == tab.id {
            if tab.isBlank { tab.draft = typed }
            // Never to one that is leaving too: that would keep it.
            guard let next = settledSplit(of: tab)?.partner(of: tab.id).flatMap({ id in tabs.first { $0.id == id } }) else { return }
            focusPane(next)
        }
        tab.touch()
        hidePane(tab.id)
    }

    /// Whether a tab wears the button that brings its page back: from the
    /// moment it has landed there.
    func wearsMaximize(_ tab: Tab, in hidden: Set<Tab.ID>) -> Bool {
        hidden.contains(tab.id) && !isMinimizing(tab.id)
    }
}

enum PaneFlight {
    /// The part of the trip the button takes to become the favicon.
    static let turn: CGFloat = 0.24
    static let swell: CGFloat = 1.4
    /// How long the page stays after its button has set off.
    static let lead = 0.2
    static let size: CGFloat = 15

    static func duration(light: Bool) -> Double { light ? 0.38 : 0.6 }

    /// How far along the way it is at `t` (0…1): still while it turns into
    /// the favicon, then easing out and in.
    static func glide(_ t: CGFloat) -> CGFloat {
        let x = min(1, max(0, (t - turn) / (1 - turn)))
        return x * x * (3 - 2 * x)
    }

    /// How much of the favicon has become the maximize button at `way` along:
    /// all of it before it lands.
    static func landed(_ way: CGFloat) -> CGFloat {
        let x = min(1, max(0, (way - 0.6) / 0.35))
        return x * x * (3 - 2 * x)
    }

    /// Along a curve that bows up a little, never out of the window's top.
    static func point(from: CGPoint, to: CGPoint, at way: CGFloat) -> CGPoint {
        let bow = min(60, hypot(to.x - from.x, to.y - from.y) * 0.15)
        let bend = CGPoint(x: (from.x + to.x) / 2, y: max(6, min(from.y, to.y) - bow))
        let u = 1 - way
        return CGPoint(x: u * u * from.x + 2 * u * way * bend.x + way * way * to.x,
                       y: u * u * from.y + 2 * u * way * bend.y + way * way * to.y)
    }
}

/// Over the whole window, taking no clicks: the favicons on their way.
struct PaneFlightLayer: View {
    @ObservedObject var browser: Browser

    var body: some View {
        GeometryReader { box in
            let origin = box.frame(in: .global).origin
            ZStack(alignment: .topLeading) {
                ForEach(browser.paneTrips) { trip in
                    TimelineView(.animation) { context in
                        flying(trip, at: CGFloat(min(1, max(0, context.date.timeIntervalSince(trip.began) / trip.duration))),
                               origin: origin)
                    }
                }
            }
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func flying(_ trip: PaneTrip, at t: CGFloat, origin: CGPoint) -> some View {
        let turned = min(1, t / PaneFlight.turn)
        let way = PaneFlight.glide(t)
        let from = CGPoint(x: trip.from.midX, y: trip.from.midY)
        // Wherever the mark has got to; with none in sight (the column folded
        // away, the row scrolled out of it) it goes out where it is.
        let mark = browser.paneSpots.frame(.mark, of: trip.tab.id)
        let at = mark.map { PaneFlight.point(from: from, to: CGPoint(x: $0.midX, y: $0.midY), at: way) } ?? from
        let landing = (mark?.width ?? PaneFlight.size) / PaneFlight.size
        let turning = PaneFlight.landed(way)
        let swollen = 0.6 + (PaneFlight.swell - 0.6) * turned
        return ZStack {
            Image(systemName: MaximizeMark.minimize)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.muted)
                .opacity(1 - turned)
            Mark(icon: browser.prefs.glyph == .icons ? trip.tab.icon : nil, letter: trip.tab.monogram, size: PaneFlight.size)
                .shadow(color: .black.opacity(0.18 * (1 - way)), radius: 4, y: 2)
                .scaleEffect(swollen + (landing - swollen) * way)
                .opacity(turned * (1 - turning))
            MaximizeMark(size: PaneFlight.size)
                .background(Palette.ground.opacity(0.9), in: RoundedRectangle(cornerRadius: PaneFlight.size * 0.27, style: .continuous))
                .scaleEffect(swollen + (landing - swollen) * way)
                .opacity(turning)
        }
        .opacity(mark == nil ? 1 - way : 1)
        .position(x: at.x - origin.x, y: at.y - origin.y)
    }
}

/// The button that brings a minimized page back, in the sidebar.
struct MaximizeMark: View {
    static let minimize = "arrow.down.right.and.arrow.up.left"
    static let maximize = "arrow.up.left.and.arrow.down.right"

    let size: CGFloat

    var body: some View {
        Image(systemName: Self.maximize)
            .font(.system(size: size * 0.56, weight: .semibold))
            .foregroundStyle(Palette.ink.opacity(0.75))
            .frame(width: size, height: size)
            .background(Palette.ink.opacity(0.09), in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}
