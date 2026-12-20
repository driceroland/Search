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
        guard !icon.isTemplate, let shade = shade(of: icon), shade.cover < ownGround else {
            return nil
        }
        let ground = dark ? darkGround : lightGround
        guard contrast(shade.mean, ground) < least else {
            return nil
        }
        guard (dark ? shade.lightShare : shade.darkShare) < readable else {
            return nil
        }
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
        if let known = shades.object(forKey: icon) {
            return known.value
        }
        let measured = measure(icon)
        shades.setObject(Box(measured), forKey: icon)
        return measured
    }

    /// How many times an icon was measured, for the tests.
    private(set) static var measured = 0

    private final class Box: NSObject {
        let value: Shade?
        init(_ value: Shade?) {
            self.value = value
        }
    }

    private static let shades = NSMapTable<NSImage, Box>.weakToStrongObjects()

    /// The live pin's border with Pinned squares in colour, held by the icon
    /// itself, so a new icon starts afresh and the picture goes with the old
    /// one; watched by the squares wearing that icon only.
    @MainActor
    final class Border: ObservableObject {
        enum State {
            case idle
            case making(Task<CGImage?, Never>)
            /// The picture, nil for an icon with no colour to give.
            case made(CGImage?)
        }
        @Published fileprivate(set) var state = State.idle
    }

    static func entry(for icon: NSImage) -> Border {
        if let known = objc_getAssociatedObject(icon, &borderKey) as? Border {
            return known
        }
        let entry = Border()
        objc_setAssociatedObject(icon, &borderKey, entry, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return entry
    }

    /// Not a weak-keyed table: that keeps a gone icon's picture until it next
    /// grows or shrinks.
    private static var borderKey: UInt8 = 0

    /// The border, made once per icon and only while the switch is on: a
    /// 5×5 mesh gradient of the icon's colours, 128×128, row 0 the top.
    /// 1. Read the icon at 64 px on its longer side; convert each pixel to
    ///    OKLab, drop those under 10% opacity and trim the clear margins, so
    ///    the colours reach the mesh's edges.
    /// 2. Give each of 5×5 points spread evenly over the icon, corners
    ///    included, the mean of the pixels weighted by opacity and a
    ///    Gaussian of distance (σ 0.19): nearer, more opaque pixels count more.
    /// 3. Lay the mesh 30% past each side of the square and fill the part the
    ///    square shows by bilinear interpolation of the four points round
    ///    each pixel, then convert back to sRGB.
    /// The icon is drawn here; the rest, a few milliseconds, off the main
    /// thread. Squares that share the icon wait for the same one.
    static func border(of icon: NSImage) async -> CGImage? {
        let entry = entry(for: icon)
        let task: Task<CGImage?, Never>
        switch entry.state {
        case .made(let picture):
            return picture
        case .making(let running):
            task = running
        case .idle:
            bordersMade += 1
            task = Task {
                let size = icon.size
                guard size.width > 0, size.height > 0 else {
                    return nil
                }
                let fit = 64 / max(size.width, size.height)
                let width = max(1, Int((size.width * fit).rounded())), height = max(
                    1,
                    Int((size.height * fit).rounded())
                )
                guard let pixels = pixels(of: icon, width: width, height: height) else {
                    return nil
                }
                return await Task
                    .detached(priority: .userInitiated) {
                        meshGradient(pixels, width: width, height: height)
                    }.value
            }
            entry.state = .making(task)
        }
        let made = await task.value
        if case .making = entry.state {
            entry.state = .made(made)
        }
        return made
    }

    /// How many borders were started, for the tests.
    private(set) static var bordersMade = 0

    /// The mean relative luminance of its pixels that are more there than
    /// not, drawn at 32×32 (a pinned square's icon on a Retina screen), so
    /// a thin stroke isn't blurred into the grey around it.
    private static func measure(_ icon: NSImage) -> Shade? {
        measured += 1
        let side = 32
        guard let pixels = pixels(of: icon, width: side, height: side) else {
            return nil
        }
        var total = 0.0, weight = 0.0, light = 0.0, darkWeight = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.5 else {
                continue
            }
            // Premultiplied: back to the colour itself first.
            func channel(_ value: UInt8) -> Double {
                let c = min(1, Double(value) / 255 / alpha)
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            let lum = 0.2126 * channel(pixels[index]) + 0.7152 * channel(pixels[index + 1]) + 0.0722 *
                channel(pixels[index + 2])
            total += lum * alpha
            weight += alpha
            // A clear colour stands out from either grey square by its hue
            // with less luminance apart (Spotify's green, WhatsApp's), but
            // not a yellow as light as the square itself.
            let rgb = [pixels[index], pixels[index + 1], pixels[index + 2]].map { min(1, Double($0) / 255 / alpha) }
            let vivid = (rgb.max() ?? 0) - (rgb.min() ?? 0) >= 0.3
            if contrast(lum, darkGround) >= (vivid ? 1.3 : 2) {
                light += alpha
            }
            if contrast(lum, lightGround) >= (vivid ? 1.3 : 2) {
                darkWeight += alpha
            }
        }
        guard weight > 0 else {
            return nil
        }
        let opaque = Double(stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] > 127 }.count)
        return Shade(
            mean: total / weight,
            lightShare: light / weight,
            darkShare: darkWeight / weight,
            cover: opaque / Double(side * side)
        )
    }

    /// The icon drawn premultiplied into sRGB at the given size, row 0 the top.
    private static func pixels(of icon: NSImage, width: Int, height: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { raw in
            guard let context = context(raw, width: width, height: height) else {
                return false
            }
            var rect = CGRect(x: 0, y: 0, width: width, height: height)
            guard let image = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
                return false
            }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    /// A premultiplied sRGB bitmap over the given bytes.
    private nonisolated static func context(
        _ raw: UnsafeMutableRawBufferPointer,
        width: Int,
        height: Int
    ) -> CGContext? {
        CGColorSpace(name: CGColorSpace.sRGB).flatMap {
            CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: $0,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }
    }

    /// Steps 1 to 3 of `border(of:)`, from the icon's premultiplied pixels,
    /// off the main thread. nil when no pixel is opaque enough.
    private nonisolated static func meshGradient(_ pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        var sampled: [(at: SIMD2<Double>, colour: SIMD3<Double>, alpha: Double)] = []
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha >= 0.1 else {
                continue
            }
            func channel(_ offset: Int) -> Double {
                min(1, Double(pixels[index + offset]) / 255 / alpha)
            }
            let lab = OKLab(r: channel(0), g: channel(1), b: channel(2))
            sampled.append(([Double(index / 4 % width), Double(index / 4 / width)], [lab.L, lab.a, lab.b], alpha))
        }
        guard let first = sampled.first?.at else {
            return nil
        }
        // Pixel centres across the box round the pixels kept, 0…1 each way.
        let low = sampled.reduce(first) { pointwiseMin($0, $1.at) }
        let span = sampled.reduce(first) { pointwiseMax($0, $1.at) } - low + 1
        for k in sampled.indices {
            sampled[k].at = (sampled[k].at - low + 0.5) / span
        }

        let points = 5, sigma = 0.19
        let mesh: [SIMD3<Double>] = (0..<points * points).map { point in
            let p = SIMD2<Double>(Double(point % points), Double(point / points)) / Double(points - 1)
            // Over the unit square the smallest weight is about 1e-12 of an opaque pixel's: no underflow.
            var sum = SIMD3<Double>.zero, weight = 0.0
            for pixel in sampled {
                let d = pixel.at - p
                let w = pixel.alpha * exp(-(d * d).sum() / (2 * sigma * sigma))
                sum += pixel.colour * w
                weight += w
            }
            return sum / weight
        }

        let side = 128, spread = 0.3, cells = Double(points - 1)
        var picture = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                // The pixel's place on the mesh, in cells.
                let uv = ((SIMD2(Double(x), Double(y)) + 0.5) / Double(side) + spread) / (1 + 2 * spread) * cells
                let i = min(Int(uv.x), points - 2), j = min(Int(uv.y), points - 2)
                let fu = uv.x - Double(i), fv = uv.y - Double(j)
                let top = mesh[j * points + i] * (1 - fu) + mesh[j * points + i + 1] * fu
                let foot = mesh[(j + 1) * points + i] * (1 - fu) + mesh[(j + 1) * points + i + 1] * fu
                let lab = top * (1 - fv) + foot * fv
                let (r, g, b) = OKLab(L: lab.x, a: lab.y, b: lab.z).srgb
                for (channel, value) in [r, g, b].enumerated() {
                    picture[(y * side + x) * 4 + channel] = UInt8((value * 255).rounded())
                }
            }
        }
        return picture.withUnsafeMutableBytes { context($0, width: side, height: side)?.makeImage() }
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
