import AppKit
import SwiftUI
import WebKit

// The window as glass, as Arc and Zen have it: the ground the page's card
// and the column sit on lets what is behind the window through, blurred,
// under a tint and a grain. Only for whoever turns it on (Settings ›
// Appearance › Window › Glass); off, nothing here is drawn and the window
// is as opaque as it always was.
//
// In either layout. The glass is laid once, under everything, as the
// window's ground; the column and the bookmarks bar, which paint a ground
// of their own, leave it out while there is glass, and the page stays as
// opaque as it always is. Not in full screen, where there is nothing
// behind the window to see, and not for a folded column (see glassUnder),
// which is out over the page when it shows at all, where the desktop would
// show through the page.
//
// The layers, bottom up: the Mac's own blur of what is behind the window,
// the tint and the grain. The tint is the space's own colour or gradient:
// the wash the column, the strip and the bars lay over a solid ground is
// far too faint to read on glass, so on glass they leave it out and the
// glass wears the colour instead, once, under all of them. With Liquid
// Glass, Transparency adjusts a neutral backing beneath the space's colour.
// Frosted glass fades the tint as Transparency rises.
// Transparency and Grain are chosen where the colour is, in the space's
// Colour… (see SpaceLookPicker), and hold for every space; with spaces off,
// where there is no Colour…, in Settings under Glass.

extension Browser {
    /// Whether this window is glass right now.
    var glassy: Bool { prefs.glass && !fullScreen }

    /// Whether the column lies on the glass, and so leaves out a ground of
    /// its own: not while it is folded, when it is out over the page
    /// whenever it shows, sliding out or back in included.
    var glassUnder: Bool { glassy && !folded }

    /// The column on its way off the glass with ⌘S, over the page that
    /// already has its room, sliding or fading: it brings the glass along,
    /// a pane of its own. Left to the window's, it had none while the page
    /// waited to be drawn, and the page, white, showed through it; folded,
    /// mid-slide, it took the opaque ground of a column out over the page,
    /// and snapped from glass to a flat colour (idea 1317). Frosted either
    /// way: Liquid Glass of its own would bend the page under it.
    var columnGlass: Bool { glassy && leavingOnGlass }

    /// Whether the column lays its own opaque ground and wash.
    var columnGround: Bool { !glassUnder && !columnGlass }

    /// The column wearing the glass while it leaves, or back to what it
    /// wears at rest: at once, or `after` the slide.
    func leaveOnGlass(_ on: Bool, after delay: TimeInterval = 0) {
        leaveTicket += 1
        let ticket = leaveTicket
        let set = { [weak self] in
            guard let self, ticket == self.leaveTicket, self.leavingOnGlass != on else { return }
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { self.leavingOnGlass = on }
        }
        if delay <= 0 { set() } else { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { set() } } }
    }

    /// The window under the views: clear for glass, otherwise the colour of
    /// the ground, so a resize or a slide never shows another colour at the
    /// edge for a frame.
    func paintGround(_ window: NSWindow?) {
        guard let window else { return }
        if glassy {
            window.isOpaque = false
            window.backgroundColor = .clear
        } else {
            window.isOpaque = true
            window.backgroundColor = asCards ? Palette.NS.frame : Palette.NS.ground
        }
    }
}

/// The glass the card and the column sit on, tinted with the space's
/// colour or gradient (its menu › Colour…), under the Grain.
struct GlassGround: View {
    @ObservedObject var prefs: Preferences
    let look: SpaceLook?
    /// The Mac's frosted blur whatever the style (see Browser.columnGlass).
    var frosted = false
    @Environment(\.washStrength) private var strength
    @Environment(\.washRoom) private var room
    @Environment(\.colorScheme) private var scheme

    /// The colour at the middle of Transparency, the default: half of what
    /// the clear half of the slider runs down from.
    static let mostTint = 0.31
    /// The colour at Transparency nought: all but solid, for a window you
    /// want to see through hardly at all (oasis).
    static let solidTint = 0.92

    /// How much of the colour lies on the glass. The clear half of the
    /// slider is as it always was, the default at its middle unchanged; the
    /// other half goes on from there to all but solid.
    static func tintOpacity(clear: Double, style: GlassStyle) -> Double {
        if style.usesLiquidGlass { return mostTint }
        let clear = min(1, max(0, clear))
        if clear >= 0.5 { return (1 - clear) * mostTint }
        let half = 0.5 * mostTint
        return half + (solidTint - half) * (0.5 - clear) / 0.5
    }
    /// Keep bright wallpaper from washing out the dark sidebar at full
    /// transparency. The backing changes independently of the space tint.
    private var backingOpacity: Double {
        let minimum = scheme == .dark ? 0.50 : 0.08
        return minimum + (Self.solidTint - minimum) * (1 - prefs.glassClear)
    }

    /// Grain at one: past the gradient's faint grain, and no further than
    /// still reads as glass rather than as noise.
    static let mostGrain = 0.113

    var body: some View {
        ZStack {
            material
            if prefs.glassStyle.usesLiquidGlass {
                Palette.frame.opacity(backingOpacity)
            }
            tint.opacity(Self.tintOpacity(clear: prefs.glassClear, style: prefs.glassStyle))
            // Glass tuning (experimental, GlassTune.swift): your colour,
            // then lighter or darker, over the tint and under the grain.
            let tune = prefs.activeGlassTune
            if tune.tintAmount > 0 {
                tune.tintColour.opacity(tune.tintAmount * GlassTune.mostTint)
            }
            if tune.brightness > 0 {
                Color.white.opacity(tune.brightness * GlassTune.mostLight)
            } else if tune.brightness < 0 {
                Color.black.opacity(-tune.brightness * GlassTune.mostDark)
            }
            if prefs.glassGrain > 0 {
                Image(nsImage: Grain.tile)
                    .resizable(resizingMode: .tile)
                    .opacity(prefs.glassGrain * Self.mostGrain)
            }
        }
        .allowsHitTesting(false)
        .animation(Motion.quick, value: look)
    }

    @ViewBuilder private var material: some View {
        if !frosted, prefs.glassStyle == .liquid, #available(macOS 26, *) {
            LiquidGlass(tune: prefs.activeGlassTune)
        } else {
            // The window's own ground leaves the page's card out of its blur
            // (GlassPanes); the column's, out over the page, doesn't.
            BehindWindow(holed: !frosted, tune: prefs.activeGlassTune)
        }
    }

    /// Toned as the wash tones it (Subtle, Rich or Vivid), so a space keeps
    /// the hue it has without glass.
    @ViewBuilder private var tint: some View {
        let dark = scheme == .dark
        switch look {
        case .colour(let colour)? where Spaces.wash(colour, dark: dark) != nil:
            Spaces.toned(colour, strength, dark: dark)
        case .gradient(let gradient)?:
            GeometryReader { geo in
                let ends = gradient.points(frame: geo.frame(in: .global), room: room)
                LinearGradient(stops: gradient.stops(strength: strength, dark: dark), startPoint: ends.start, endPoint: ends.end)
            }
            .id(gradient)
            .transition(.opacity)
        default:
            if !prefs.glassStyle.usesLiquidGlass { Palette.frame }
        }
    }
}

/// What is behind the window, blurred by the Mac. Kept active when the
/// window isn't key, as Arc keeps it: glass that turned grey whenever
/// another app came forward would be a different window each time.
private struct BehindWindow: NSViewRepresentable {
    var holed = false
    var tune = GlassTune.standard

    func makeNSView(context: Context) -> NSView {
        let view: NSView = holed ? GlassPanes() : GlassPanes.pane()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        if let panes = view as? GlassPanes {
            panes.tune = tune
            panes.unsettle()
        } else {
            (view as? TunedEffectView)?.tune = tune
        }
    }
}

/// The window's glass, blurred everywhere but under the page.
///
/// The blur is the window server's: each time anything in its area is
/// drawn again, what is behind the window is read and blurred afresh. Laid
/// whole under the window, that was the whole page's area for every frame
/// a page scrolled or played, under a card that hides it all (reported:
/// glass with the page as a card lagged on an M1 MacBook Air, WindowServer
/// the top user of the GPU, and was smooth with both off). So the blur
/// is four panes around a hole under the page, the hole
/// well inside the page's opaque card (`inset` past its round corners), and
/// a page scrolling no longer touches the blur at all, short of the band at
/// the card's edge.
///
/// It looks the same: the hole is only ever where an opaque page covers
/// it. Whenever anything moves — the window resized, the column sliding,
/// the card closing in, a tab switched — the blur is whole again at once,
/// and the hole is cut again only once everything has stood still for a
/// moment, measured as Core Animation will draw it. No page in a single
/// stage (Split View, Search's own pages, a page that draws no ground of
/// its own, full screen) leaves the blur whole.
final class GlassPanes: NSView {
    /// Past the card's round corners (Metrics.cardRadius), and a little
    /// more for the hairline at its edge.
    static let inset: CGFloat = 16
    /// How long everything must stand still before the hole is cut.
    static let calm: TimeInterval = 0.3

    private let panes = (0..<4).map { _ in GlassPanes.pane() }
    /// Glass tuning, for each pane (GlassTune.swift).
    var tune = GlassTune.standard {
        didSet { for pane in panes { pane.tune = tune } }
    }
    private var settleTicket = 0
    /// The hole, in this view's coordinates; nil while the blur is whole.
    private(set) var hole: CGRect?
    private static let all = NSHashTable<GlassPanes>.weakObjects()

    static func pane() -> TunedEffectView {
        let view = TunedEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        for pane in panes { addSubview(pane) }
        Self.all.add(self)
        whole()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Something in the window moved: whole now, a hole once it is still.
    /// For the bench: each glass in the window, its hole and its panes.
    static func report(_ window: NSWindow?) -> [[String: Any]] {
        all.allObjects.filter { $0.window === window }.map { glass in
            let box = { (r: CGRect) in [r.minX, r.minY, r.width, r.height].map { Double($0) } }
            return ["bounds": box(glass.bounds), "hole": glass.hole.map(box) ?? [], "why": why,
                    "panes": glass.panes.map { box($0.frame) },
                    // Glass tuning: each pane's backdrop, as it is drawn.
                    "tuned": glass.panes.map { GlassTuner.report($0) }]
        }
    }

    static func unsettle(_ window: NSWindow?) {
        for glass in all.allObjects where glass.window === window { glass.unsettle() }
    }

    func unsettle() {
        settleTicket += 1
        if hole != nil { whole() }
        let ticket = settleTicket
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.calm) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, ticket == self.settleTicket else { return }
                self.cut()
            }
        }
    }

    override func layout() {
        super.layout()
        unsettle()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        unsettle()
    }

    private func whole() {
        hole = nil
        panes[0].frame = bounds
        for pane in panes.dropFirst() { pane.frame = .zero }
    }

    private func cut() {
        guard let found = Self.opaquePage(in: window, under: self) else { whole(); return }
        let rect = found.insetBy(dx: Self.inset, dy: Self.inset).intersection(bounds)
        guard rect.width > 40, rect.height > 40 else { whole(); return }
        hole = rect
        // Top and bottom the whole width; left and right between them.
        panes[0].frame = CGRect(x: 0, y: 0, width: bounds.width, height: rect.minY)
        panes[1].frame = CGRect(x: 0, y: rect.maxY, width: bounds.width, height: bounds.height - rect.maxY)
        panes[2].frame = CGRect(x: 0, y: rect.minY, width: rect.minX, height: rect.height)
        panes[3].frame = CGRect(x: rect.maxX, y: rect.minY, width: bounds.width - rect.maxX, height: rect.height)
    }

    /// The page on show in the window's one stage, in `view`'s coordinates
    /// as Core Animation places it (the slide's offsets included), when it
    /// is there whole, opaque and drawing its own ground; nil otherwise.
    /// Why the last cut left the blur whole, for the bench.
    private(set) static var why = ""

    static func opaquePage(in window: NSWindow?, under view: NSView) -> CGRect? {
        why = "no window"
        guard let window, !window.styleMask.contains(.fullScreen), let content = window.contentView,
              let mine = view.layer else { return nil }
        // The window's stage holds a slot (a StageView) for each page on
        // show: one, unless two are side by side in Split View.
        var stages: [StageView] = []
        func walk(_ v: NSView) {
            if let stage = v as? StageView {
                if !stage.isHidden, stage.frame.width > 0, stage.frame.height > 0 { stages.append(stage) }
                return
            }
            for sub in v.subviews { walk(sub) }
        }
        walk(content)
        why = "\(stages.count) stages"
        guard stages.count == 1, let stage = stages.first, !stage.isHiddenOrHasHiddenAncestor,
              stage.layer?.mask == nil, let stageLayer = stage.layer else { return nil }
        why = "page"
        let pages = stage.subviews.compactMap { $0 as? WKWebView }.filter { !$0.isHidden && $0.alphaValue >= 1 }
        guard let page = pages.last, page.frame.contains(stage.bounds.insetBy(dx: 1, dy: 1)),
              page.value(forKey: "drawsBackground") as? Bool != false else { return nil }
        // Seen fully: nothing between it and the window faded.
        var layer: CALayer? = stageLayer
        while let at = layer {
            if at.opacity < 1 || at.isHidden { why = "faded \(type(of: at.delegate as Any))"; return nil }
            layer = at.superlayer
        }
        why = ""
        return mine.convert(stageLayer.bounds, from: stageLayer)
    }
}

/// The glass's kind: the Mac's frosted blur, or Liquid Glass.
enum GlassStyle: String, CaseIterable, Identifiable {
    case frosted, liquid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .frosted: return "Frosted"
        case .liquid: return "Liquid"
        }
    }

    /// Liquid Glass is the Mac's from macOS 26; before that there is only
    /// frosted, and the choice isn't offered.
    var usesLiquidGlass: Bool { self == .liquid && Self.liquidAvailable }

    static var liquidAvailable: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }
}

/// Liquid Glass, macOS 26's: one pane of it under the whole window, square
/// at its edges, which the window's own corners round.
@available(macOS 26, *)
private struct LiquidGlass: NSViewRepresentable {
    var tune = GlassTune.standard

    func makeNSView(context: Context) -> TunedGlassView {
        let view = TunedGlassView()
        view.style = .regular
        view.cornerRadius = 0
        view.tune = tune
        return view
    }

    func updateNSView(_ view: TunedGlassView, context: Context) { view.tune = tune }
}
