import AppKit
import SwiftUI

/// A pinned square's icon that would all but vanish into it — a pale or
/// bright icon on the light square, a black or navy one on the dark —
/// sits on a small backdrop of the other kind (idea 1454), as Safari puts
/// a dark site icon on a light plate. Worked out once per icon from its
/// own pixels and kept with it; no setting, nothing fetched.
@MainActor
enum IconBackdrop {
    enum Kind: Equatable {
        /// A light plate, for a dark icon on the dark square.
        case light
        /// A dark plate, for a pale icon on the light square.
        case dark
    }

    /// How light the pinned square is, as relative luminance, in each look:
    /// between the resting grey and the live one, on the white or the frame.
    static let lightGround = 0.86
    static let darkGround = 0.035
    /// Below this contrast ratio the icon gets its plate. WCAG asks 3:1 for
    /// icons; most site icons are drawn for a white page and pass well
    /// over 2:1 on it, so only those that really fade get one.
    static let least = 1.9
    /// An icon with this share of its pixels standing out from the square
    /// (2:1, enough to see a shape, or a clear colour) reads already:
    /// Google's coloured G, Spotify's green, Wikipedia's W, a white glyph
    /// on a dark badge. Only an icon that is one tone all over fades.
    static let readable = 0.03
    /// An icon whose own background fills this much of its square carries
    /// its own edge: a plate round it is only a frame, black round a white
    /// tile, white round a black one (a "c" in a circle on its white tile,
    /// X's black tile). Safari plates only icons with nothing behind them.
    static let ownGround = 0.8

    /// What the icon needs on a square of the given look, if anything.
    static func kind(for icon: NSImage, dark: Bool) -> Kind? {
        guard !icon.isTemplate, let shade = shade(of: icon), shade.cover < ownGround else { return nil }
        let ground = dark ? darkGround : lightGround
        guard contrast(shade.mean, ground) < least else { return nil }
        guard (dark ? shade.lightShare : shade.darkShare) < readable else { return nil }
        return dark ? .light : .dark
    }

    /// What was measured of an icon: its mean luminance, the share of it
    /// that stands out on the dark square and on the light one, and how
    /// much of its square it fills.
    struct Shade: Equatable {
        let mean: Double
        let lightShare: Double
        let darkShare: Double
        var cover: Double = 0
    }

    static func contrast(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The icon's luminance, worked out once and kept by the image itself:
    /// the same NSImage is handed to every square wearing it (Favicons).
    /// Weakly, so an icon dropped is forgotten with it. nil when it has
    /// nothing opaque enough to judge.
    static func shade(of icon: NSImage) -> Shade? {
        if let known = shades.object(forKey: icon) { return known.value }
        let measured = measure(icon)
        shades.setObject(Box(measured), forKey: icon)
        return measured
    }

    /// How many times an icon was measured, for the tests.
    private(set) static var measured = 0

    private final class Box: NSObject {
        let value: Shade?
        init(_ value: Shade?) { self.value = value }
    }

    private static let shades = NSMapTable<NSImage, Box>.weakToStrongObjects()

    /// The mean relative luminance of its pixels that are more there than
    /// not, drawn at 32×32 (a pinned square's icon on a Retina screen), so
    /// a thin stroke isn't blurred into the grey around it.
    private static func measure(_ icon: NSImage) -> Shade? {
        measured += 1
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { raw in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            var rect = CGRect(x: 0, y: 0, width: side, height: side)
            guard let image = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var total = 0.0, weight = 0.0, light = 0.0, darkWeight = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.5 else { continue }
            // Premultiplied: back to the colour itself first.
            func channel(_ value: UInt8) -> Double {
                let c = min(1, Double(value) / 255 / alpha)
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            let lum = 0.2126 * channel(pixels[index]) + 0.7152 * channel(pixels[index + 1]) + 0.0722 * channel(pixels[index + 2])
            total += lum * alpha
            weight += alpha
            // A clear colour stands out from either grey square by its hue
            // with less luminance apart (Spotify's green, WhatsApp's), but
            // not a yellow as light as the square itself.
            let rgb = [pixels[index], pixels[index + 1], pixels[index + 2]].map { min(1, Double($0) / 255 / alpha) }
            let vivid = (rgb.max() ?? 0) - (rgb.min() ?? 0) >= 0.3
            if contrast(lum, darkGround) >= (vivid ? 1.3 : 2) { light += alpha }
            if contrast(lum, lightGround) >= (vivid ? 1.3 : 2) { darkWeight += alpha }
        }
        guard weight > 0 else { return nil }
        let opaque = Double(stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] > 127 }.count)
        return Shade(mean: total / weight, lightShare: light / weight, darkShare: darkWeight / weight,
                     cover: opaque / Double(side * side))
    }
}

/// The plate itself, behind a Mark's icon, a little larger than it.
struct IconPlate: View {
    let icon: NSImage
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let kind = IconBackdrop.kind(for: icon, dark: scheme == .dark) {
            RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                .fill(kind == .light ? Color.white.opacity(0.92) : Color.black.opacity(0.72))
                .padding(-size * 0.14)
                .allowsHitTesting(false)
        }
    }
}
