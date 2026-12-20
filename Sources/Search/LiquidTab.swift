import AppKit
import SwiftUI

// The tab you are on under a pane of Liquid Glass (Settings › Appearance ›
// Tabs › Liquid Glass tab), from macOS 26. Off unless turned on; off, the
// live tab wears its grey and glides from row to row as it always has.
//
// On, the live tab's grey is left out, its reading fill kept, and the
// ground still says where it is (LiveMatch, LiveLensKey). A pane of glass
// is laid under the rows in its place, so the tab's icon and title stand
// on the glass, sharp. A second pane, over the rows, is there only while
// the glass moves and as much as it moves: it bends the titles and icons
// it passes on its way, the way Liquid Glass bends what is under it, and
// is gone by the time the glass has landed rather than lying over the
// tab's own title. Both are held to the room the rows scroll in, so a tab
// scrolled out of sight takes its glass with it, never over the pins or
// the foot.
//
// The tabs of the column with titles, of the row across the top and the
// pinned squares (unless Glass on pinned squares is off), which have a pane
// of their own over the grid. A pinned square in colour keeps its own
// ground, as do the column as icons only and two pages split.
//
// Both panes are moved by one spring of their own (LensMotion) rather than
// by an animation: what they have is a speed, and the speed shows. The
// glass stretches a little along the way it goes, overshoots a little, and
// settles. Standing still, it stays on its tab as the rows scroll; caught
// mid-glide by a scroll, it carries on to where its tab now is. To another
// space it doesn't travel: it is there, as the grey is (LivePill.id). With
// Reduce Motion on it doesn't move at all. The clock runs only while it
// moves, from the screen the window is on.

extension EnvironmentValues {
    /// Whether the live tab is a pane of Liquid Glass (see LiquidTab.swift).
    var liquidTabs: Bool {
        get { self[LiquidTabsKey.self] }
        set { self[LiquidTabsKey.self] = newValue }
    }
}

private struct LiquidTabsKey: EnvironmentKey {
    static let defaultValue = false
}

enum LiquidTab {
    /// Liquid Glass is the Mac's from macOS 26; before that the setting
    /// isn't offered.
    static var available: Bool {
        if #available(macOS 26, *) {
            return true
        }
        return false
    }

    /// A live pinned square stands on glass instead of its grey when the
    /// glass is on and Glass on pinned squares with it; in colour (Arc's
    /// look) it keeps its own ground and border.
    static func glassOnPin(liquid: Bool, pins: Bool, colours: Bool) -> Bool {
        liquid && pins && !colours
    }

    /// How far past the room the glass may reach where it spills (liveLens):
    /// more than its rim, less than the column's margin beside the rows (10)
    /// or the top row's room above and below its tabs.
    static let spill: CGFloat = 4

    /// The edges the glass reaches past, from the ways it spills.
    static func reach(_ spills: Axis.Set) -> Edge.Set {
        var edges: Edge.Set = []
        if spills.contains(.horizontal) {
            edges.formUnion(.horizontal)
        }
        if spills.contains(.vertical) {
            edges.formUnion(.vertical)
        }
        return edges
    }
}

/// Where a live tab's ground is, said by the ground itself.
struct LiveLensMark {
    let tab: AnyHashable
    let anchor: Anchor<CGRect>
}

/// Every live ground in a row of tabs, the one on screen among them. A
/// space swiped in brings its own live tab along for a moment; the lens
/// keeps to the window's (liveLens).
struct LiveLensKey: PreferenceKey {
    static let defaultValue: [LiveLensMark] = []
    static func reduce(value: inout [LiveLensMark], nextValue: () -> [LiveLensMark]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    /// The live tab's glass, under the rows and over them while it moves,
    /// held to this view's bounds: the room the rows scroll in. Across the
    /// way the rows don't scroll (`spills`) it may reach a few points past
    /// them: a tab as wide as the room had its glass's rim shaved off a
    /// point at each end, jagged, and whole again only while pressed in
    /// (#2125).
    func liveLens(_ browser: Browser, motion: LensMotion, spills: Axis.Set = []) -> some View {
        backgroundPreferenceValue(LiveLensKey.self) { marks in
            if !marks.isEmpty {
                GeometryReader { geo in
                    let active: AnyHashable? = browser.activeID
                    if let mark = marks.first(where: { $0.tab == active }) ?? marks.first {
                        let aim = LensAim(rect: geo[mark.anchor], tab: mark.tab, space: browser.spaceID)
                        LiquidPane(motion: motion, over: false)
                            .onAppear { motion.aim(aim.rect, tab: aim.tab, space: aim.space) }
                            .onChange(of: aim) { _, now in motion.aim(now.rect, tab: now.tab, space: now.space) }
                    }
                }
                .lensClip(spills)
            }
        }
        .overlayPreferenceValue(LiveLensKey.self) { marks in
            if !marks.isEmpty {
                LiquidPane(motion: motion, over: true)
                    .lensClip(spills)
            }
        }
    }

    /// A rectangular clip is enough. Include the rim in the clip, then
    /// give the rows their original size back.
    private func lensClip(_ spills: Axis.Set) -> some View {
        let edges = LiquidTab.reach(spills)
        return padding(edges, LiquidTab.spill)
            .clipped()
            .padding(edges, -LiquidTab.spill)
            .allowsHitTesting(false)
    }
}

private struct LensAim: Equatable {
    let rect: CGRect
    let tab: AnyHashable
    let space: AnyHashable
}

/// The glass's spring: its middle and its size, each pulled toward where the
/// live tab is, with a speed of its own. One for each row of tabs.
@MainActor
final class LensMotion: NSObject {
    /// Both panes follow the same tick. Moving their glass directly keeps
    /// the spring out of SwiftUI's layout of the rows and their anchors.
    fileprivate weak var overlay: LensRoom?
    /// The pane's own view, for a clock from the screen it is on. A pane
    /// made anew mid-glide (the rows grown into a scroll) takes the clock
    /// along once it is in the window: left on the old pane, gone from the
    /// window, it never ticked again, and the glass waited on it for good,
    /// standing where it was while the rows scrolled under it (#1514).
    fileprivate weak var underlay: LensRoom? {
        didSet {
            guard underlay !== oldValue else {
                return
            }
            stop()
            if underlay != nil, !settled {
                start()
            }
        }
    }

    private var tab: AnyHashable?
    private var space: AnyHashable?
    /// midX, midY, width, height: where it is, where it is going, how fast.
    private var at = SIMD4<Double>.zero
    private var to = SIMD4<Double>.zero
    private var speed = SIMD4<Double>.zero
    private var settled: Bool {
        at == to && speed == .zero
    }
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0

    /// How hard it is pulled, and how much of its speed it loses: three
    /// quarters of what would stop it without overshooting, so it overshoots
    /// a touch and settles at once. Less, and the wobble was the thing to
    /// watch rather than the tab.
    private static let pull = 320.0
    private static let damping = 27.0

    func aim(_ rect: CGRect, tab: AnyHashable, space: AnyHashable) {
        let target = SIMD4(Double(rect.midX), Double(rect.midY), Double(rect.width), Double(rect.height))
        let changedTab = self.tab != nil && self.tab != tab
        let sameSpace = self.space == space
        self.tab = tab
        self.space = space
        if link == nil, to == target, settled {
            return
        }
        to = target
        // A scroll or resize carries a resting pane with it. During a
        // glide it changes the destination without losing the velocity.
        if sameSpace, changedTab || link != nil, underlay != nil, !Motion.reduced {
            if link == nil {
                start()
            }
        } else {
            settle()
        }
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    private func settle() {
        stop()
        at = to
        speed = .zero
        show()
    }

    private func start() {
        guard let view = underlay else {
            return
        }
        last = 0
        let link = view.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = last == 0 ? 1.0 / 120 : min(1.0 / 30, now - last)
        last = now
        advance(by: dt)
    }

    func advance(by dt: TimeInterval) {
        guard link != nil else {
            return
        }
        speed += (Self.pull * (to - at) - Self.damping * speed) * dt
        at += speed * dt
        for i in 0..<4 {
            if abs(to[i] - at[i]) > 0.25 || abs(speed[i]) > 4 {
                show()
                return
            }
        }
        settle()
    }

    fileprivate func show() {
        let frame = CGRect(x: at[0] - at[2] / 2, y: at[1] - at[3] / 2, width: at[2], height: at[3])
        let fast = (speed[0] * speed[0] + speed[1] * speed[1]).squareRoot()
        let s = min(0.12, fast / 10000)
        let moving = min(1, fast / 600)
        let stretch = abs(speed[1]) >= abs(speed[0])
            ? CGSize(width: 1 - s * 0.6, height: 1 + s)
            : CGSize(width: 1 + s, height: 1 - s * 0.6)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        underlay?.place(frame, stretch: stretch, opacity: 1)
        overlay?.place(frame, stretch: stretch, opacity: moving)
        CATransaction.commit()
    }
}

private struct LiquidPane: NSViewRepresentable {
    let motion: LensMotion
    let over: Bool
    @Environment(\.colorScheme) private var scheme

    func makeNSView(context: Context) -> LensRoom {
        let room = LensRoom()
        room.motion = motion
        room.over = over
        room.light = !over && scheme == .light
        return room
    }

    func updateNSView(_ room: LensRoom, context: Context) {
        room.light = !over && scheme == .light
    }
}

/// A fixed room in the rows' coordinates. Only its pane travels. The room
/// above the titles is empty at rest, so it never bends the live title.
private final class LensRoom: NSView {
    weak var motion: LensMotion?
    var over = false
    var light = false {
        didSet {
            if light != oldValue {
                tint()
            }
        }
    }
    override var isFlipped: Bool {
        true
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
    private var pane: NSView?
    private var rim: CAShapeLayer?
    private let radius: CGFloat = 9

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let window {
            rim?.contentsScale = window.backingScaleFactor
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // A new room is made before the old one leaves. Only take the
        // clock on arrival, never on update or departure (#1514).
        guard let motion else {
            return
        }
        guard window != nil else {
            // A view's display link stops ticking off screen but keeps
            // its target alive. Leave a successor's clock alone.
            if motion.underlay === self {
                motion.underlay = nil
            }
            if motion.overlay === self {
                motion.overlay = nil
            }
            return
        }
        if over {
            motion.overlay = self
        } else {
            motion.underlay = self
        }
        motion.show()
    }

    private func tint() {
        guard #available(macOS 26, *), let glass = pane as? NSGlassEffectView else {
            return
        }
        glass.tintColor = light ? NSColor(white: 0, alpha: 0.07) : nil
        if light {
            // Above AppKit's material, at the window's scale: the same
            // half-point strokeBorder as the light tab wore in SwiftUI.
            let rim = CAShapeLayer()
            self.rim = rim
            rim.contentsScale = window?.backingScaleFactor ?? 1
            rim.zPosition = 1
            rim.fillColor = nil
            rim.strokeColor = NSColor(white: 0, alpha: 0.12).cgColor
            rim.lineWidth = 0.5
            glass.layer?.addSublayer(rim)
            outline(glass.bounds)
        } else {
            rim?.removeFromSuperlayer()
            rim = nil
        }
    }

    private func outline(_ bounds: CGRect) {
        guard let rim else {
            return
        }
        rim.frame = bounds
        rim.path = RoundedRectangle(cornerRadius: radius, style: .continuous)
            .inset(by: rim.lineWidth / 2).path(in: bounds).cgPath
    }

    func place(_ frame: CGRect, stretch: CGSize, opacity: CGFloat) {
        guard #available(macOS 26, *) else {
            return
        }
        guard !frame.isEmpty, opacity > 0 else {
            // Keep the spare pane for the next glide, out of the view
            // hierarchy so it costs no backdrop or filter at rest.
            if pane?.superview != nil {
                pane?.removeFromSuperview()
            }
            return
        }
        if pane == nil {
            let glass = NSGlassEffectView(frame: frame)
            glass.wantsLayer = true
            glass.style = .clear
            glass.cornerRadius = radius
            addSubview(glass)
            pane = glass
            tint()
        }
        guard let pane else {
            return
        }
        if pane.superview == nil {
            pane.frame = frame
            addSubview(pane)
        }
        guard let layer = pane.layer else {
            return
        }
        // A new frame asks AppKit to lay the glass out again. Between
        // equal-sized tabs the whole glide fits in the same transform as
        // the stretch. Settle on the actual frame, also used when scrolling.
        let current = pane.frame
        let resized = current.size != frame.size
        let resting = stretch == CGSize(width: 1, height: 1)
        if resized || (resting && current.origin != frame.origin) {
            pane.frame = frame
            if resized {
                outline(pane.bounds)
            }
        }
        if layer.opacity != Swift.Float(opacity) {
            layer.opacity = Swift.Float(opacity)
        }
        if resting {
            if !layer.affineTransform().isIdentity {
                layer.setAffineTransform(.identity)
            }
            return
        }
        let origin = resized ? frame.origin : current.origin
        // AppKit owns the anchor. Stretch around the centre just as
        // scaleEffect does, even when the layer is anchored at a corner.
        let dx = (0.5 - layer.anchorPoint.x) * frame.width * (1 - stretch.width)
        let dy = (0.5 - layer.anchorPoint.y) * frame.height * (1 - stretch.height)
        layer.setAffineTransform(CGAffineTransform(
            a: stretch.width,
            b: 0,
            c: 0,
            d: stretch.height,
            tx: frame.minX - origin.x + dx,
            ty: frame.minY - origin.y + dy
        ))
    }
}
