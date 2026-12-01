import AppKit
import SwiftUI

// The window's glass tuned by hand (Settings › Appearance › Window › Glass
// tuning, experimental, savannah): how much the glass blurs and how
// saturated what shows through it is, how light or dark it lies, and a
// colour of your own over it. Off unless turned on; off, the glass is the
// Mac's own, as it always was, and what was chosen is kept for when it is
// on again.
//
// Blur and saturation are the Mac's own: the filters on the backdrop layer
// under NSVisualEffectView (gaussianBlur, colorSaturate) and under
// NSGlassEffectView (glassBackground) are scaled from what the Mac set them
// to. Those are Core Animation's, not AppKit's promise, so this is
// experimental: a macOS that names them differently leaves the glass as
// it is. Brightness and the colour are drawn over the glass (GlassGround).

/// What the glass is tuned to. Each knob at its default leaves the glass
/// as the Mac draws it.
struct GlassTune: Equatable {
    /// Times the Mac's own blur, 0 to 2.
    var blur = 1.0
    /// Times the Mac's own saturation, 0 (grey) to 2.
    var saturation = 1.0
    /// Darker below 0, lighter above, -1 to 1.
    var brightness = 0.0
    /// How much of `tint` lies over the glass, 0 to 1.
    var tintAmount = 0.0
    /// "#RRGGBB".
    var tint = "#3B82F6"

    static let standard = GlassTune()
    static let settingsKey = "window.glass.tune"
    /// The switch that makes the tuning count (experimental).
    static let onKey = "window.glass.tuning.on"
    static let idPrefix = "window.glass.tune."
    static let tintID = idPrefix + "tint"
    static let resetID = idPrefix + "reset"

    /// A brightness of 1 lays this much white; -1 this much black.
    static let mostLight = 0.35
    static let mostDark = 0.5
    /// A tint amount of 1 lays this much of the colour.
    static let mostTint = 0.6

    var isStandard: Bool { self == .standard }

    var tintColour: Color { Color(nsColor: Self.colour(hex: tint) ?? .systemBlue) }

    static func read(_ store: UserDefaults) -> GlassTune {
        let stored = store.dictionary(forKey: settingsKey) ?? [:]
        var tune = GlassTune()
        for knob in GlassKnob.allCases {
            if let value = stored[knob.rawValue] as? Double, knob.range.contains(value) { tune[knob] = value }
        }
        if let hex = stored["tint"] as? String, colour(hex: hex) != nil { tune.tint = hex.uppercased() }
        return tune
    }

    /// What is stored: only what differs from the default.
    var stored: [String: Any] {
        var out: [String: Any] = [:]
        for knob in GlassKnob.allCases where self[knob] != GlassTune.standard[knob] { out[knob.rawValue] = self[knob] }
        if tint != GlassTune.standard.tint { out["tint"] = tint }
        return out
    }

    subscript(knob: GlassKnob) -> Double {
        get {
            switch knob {
            case .blur: return blur
            case .saturation: return saturation
            case .brightness: return brightness
            case .tintAmount: return tintAmount
            }
        }
        set {
            let value = min(knob.range.upperBound, max(knob.range.lowerBound, newValue))
            switch knob {
            case .blur: blur = value
            case .saturation: saturation = value
            case .brightness: brightness = value
            case .tintAmount: tintAmount = value
            }
        }
    }

    static func colour(hex: String) -> NSColor? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, text.allSatisfy(\.isHexDigit), let value = UInt32(text, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    static func hex(_ colour: NSColor) -> String? {
        guard let rgb = colour.usingColorSpace(.sRGB) else { return nil }
        func byte(_ c: CGFloat) -> Int { Int((min(1, max(0, c)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }
}

/// A slider of Glass tuning.
enum GlassKnob: String, CaseIterable, Identifiable {
    case blur, saturation, brightness, tintAmount

    var id: String { GlassTune.idPrefix + rawValue }

    init?(settingsID: String) {
        guard settingsID.hasPrefix(GlassTune.idPrefix) else { return nil }
        self.init(rawValue: String(settingsID.dropFirst(GlassTune.idPrefix.count)))
    }

    var title: String {
        switch self {
        case .blur: return "Blur"
        case .saturation: return "Saturation"
        case .brightness: return "Brightness"
        case .tintAmount: return "Colour strength"
        }
    }

    var detail: String {
        switch self {
        case .blur: return "How much what is behind the window is blurred"
        case .saturation: return "How colourful what shows through is"
        case .brightness: return "Darker to the left, lighter to the right"
        case .tintAmount: return "How much of your colour lies over the glass"
        }
    }

    var range: ClosedRange<Double> { self == .brightness ? -1...1 : 0...(self == .tintAmount ? 1 : 2) }

    /// As the slider says it: a percentage of the Mac's own, or of the most.
    func label(_ value: Double) -> String {
        switch self {
        case .blur, .saturation: return "\(Int((value * 100).rounded()))%"
        case .brightness: return value == 0 ? "0" : String(format: "%+d", Int((value * 100).rounded()))
        case .tintAmount: return "\(Int((value * 100).rounded()))%"
        }
    }
}

/// Scales the Mac's blur and saturation on the backdrop layers under a
/// view. Each layer remembers what the Mac set (its base) and what was set
/// here last, so a filter the Mac puts back, on a change of appearance or
/// a new window, is taken as the new base rather than scaled twice.
@MainActor
enum GlassTuner {
    static func apply(_ tune: GlassTune, under view: NSView) {
        guard let root = view.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        walk(root) { layer in
            guard String(describing: type(of: layer)) == "CABackdropLayer",
                  let filters = layer.filters as? [NSObject] else { return }
            for filter in filters {
                switch filter.value(forKey: "name") as? String {
                case "gaussianBlur":
                    scale(layer, "gaussianBlur", "inputRadius", by: tune.blur)
                case "colorSaturate":
                    scale(layer, "colorSaturate", "inputAmount", by: tune.saturation)
                case "glassBackground":
                    scale(layer, "glassBackground", "inputBlurRadius", by: tune.blur)
                    scale(layer, "glassBackground", "inputBlurFillBlurRadius", by: tune.blur)
                    scale(layer, "glassBackground", "inputFaceColorMatrixSaturation", by: tune.saturation)
                default: break
                }
            }
        }
        CATransaction.commit()
    }

    /// Now, and once more on the next turn, after AppKit's own pass. A
    /// pass already waiting isn't asked for twice.
    static func retune<V: NSView>(_ view: V, _ tune: @escaping (V) -> GlassTune) {
        apply(tune(view), under: view)
        guard !waiting.contains(ObjectIdentifier(view)) else { return }
        waiting.insert(ObjectIdentifier(view))
        DispatchQueue.main.async { [weak view] in
            MainActor.assumeIsolated {
                guard let view else { return }
                waiting.remove(ObjectIdentifier(view))
                apply(tune(view), under: view)
            }
        }
    }

    private static var waiting = Set<ObjectIdentifier>()

    /// For the bench: each backdrop's blur and saturation under a view.
    static func report(_ view: NSView) -> [[String: Double]] {
        guard let root = view.layer else { return [] }
        var out: [[String: Double]] = []
        walk(root) { layer in
            guard String(describing: type(of: layer)) == "CABackdropLayer" else { return }
            var row: [String: Double] = [:]
            for (name, path) in [("blur", "filters.gaussianBlur.inputRadius"), ("saturation", "filters.colorSaturate.inputAmount"),
                                 ("liquidBlur", "filters.glassBackground.inputBlurRadius"),
                                 ("liquidSaturation", "filters.glassBackground.inputFaceColorMatrixSaturation")] {
                if let value = (layer.value(forKeyPath: path) as? NSNumber)?.doubleValue { row[name] = value }
            }
            if !row.isEmpty { out.append(row) }
        }
        return out
    }

    private static func walk(_ layer: CALayer, _ body: (CALayer) -> Void) {
        body(layer)
        for sub in layer.sublayers ?? [] { walk(sub, body) }
    }

    private static func scale(_ layer: CALayer, _ filter: String, _ input: String, by factor: Double) {
        let path = "filters.\(filter).\(input)"
        guard let current = (layer.value(forKeyPath: path) as? NSNumber)?.doubleValue else { return }
        let baseKey = "savannah.base.\(filter).\(input)"
        let lastKey = "savannah.last.\(filter).\(input)"
        let last = (layer.value(forKey: lastKey) as? NSNumber)?.doubleValue
        var base = (layer.value(forKey: baseKey) as? NSNumber)?.doubleValue ?? current
        if let last, abs(last - current) > 1e-9 { base = current }
        let wanted = base * factor
        layer.setValue(base, forKey: baseKey)
        layer.setValue(wanted, forKey: lastKey)
        if abs(wanted - current) > 1e-9 { layer.setValue(wanted, forKeyPath: path) }
    }
}

/// The Mac's frosted pane, with Glass tuning laid on its backdrop each
/// time AppKit may have set it up again. AppKit builds the backdrop and its
/// filters in updateLayer, the first time the pane is drawn with a size:
/// after layout, so a pane first given a size by a resize (GlassPanes cuts
/// its hole only then) came up untuned until something else moved. Tuned
/// after updateLayer as well as after layout, and once more a turn later.
final class TunedEffectView: NSVisualEffectView {
    var tune = GlassTune.standard {
        didSet { if tune != oldValue { retune() } }
    }

    func retune() { GlassTuner.retune(self) { $0.tune } }

    override func updateLayer() {
        super.updateLayer()
        GlassTuner.apply(tune, under: self)
    }

    override func layout() {
        super.layout()
        retune()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        retune()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        retune()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        retune()
    }
}

/// Liquid Glass, tuned the same way. Its layers are drawn by a hosting
/// view inside it, after its own layout: tuned again a turn later.
@available(macOS 26, *)
final class TunedGlassView: NSGlassEffectView {
    var tune = GlassTune.standard {
        didSet { if tune != oldValue { retune() } }
    }

    func retune() { GlassTuner.retune(self) { $0.tune } }

    override func layout() {
        super.layout()
        retune()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        retune()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        retune()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        retune()
    }
}
