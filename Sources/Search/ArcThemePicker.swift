import AppKit
import SwiftUI

// A space's theme the way Arc's "Edit Theme Color…" picks it: a field of
// dots where each of the space's colours is a dot you drag (across for hue,
// down for depth), swatches under it, a wave for the grain and a dial for
// how strongly the colour is laid on. The full picker (SpaceLookPicker) is
// one click away, for gradients' directions and presets.

/// The picker Colour… opens: Arc's with ArcLook, the classic one without.
struct SpacePickerChoice: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    let id: UUID
    var body: some View {
        if prefs.arcLook { ArcThemePicker(browser: browser, prefs: prefs, id: id) }
        else { SpaceLookPicker(browser: browser, id: id) }
    }
}

struct ArcThemePicker: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    let id: UUID
    @State private var classic = false
    /// Which dot the swatches set.
    @State private var picked = 0
    @AppStorage(Grain.windowKey, store: Store.settings) private var grain = 0.0

    static let width: CGFloat = 300
    static let field = CGSize(width: 268, height: 220)

    static let swatches = ["#EDE3DC", "#F48FB1", "#9C5C9E", "#EF5363", "#FF7F50",
                           "#F5D05E", "#00D98B", "#4FB3D9", "#5C5A8A"]
    static let pages: [[String]] = [
        swatches,
        ["#3DAA3F", "#2ADB66", "#0EA5A4", "#38BDF8", "#6366F1", "#B566DF", "#D9468F", "#F25E6B", "#EAAF5A"],
        ["#1F2937", "#475569", "#94A3B8", "#E5E7EB", "#7C5C3B", "#C2A57A", "#14532D", "#1E3A8A", "#7F1D1D"],
    ]
    @State private var page = 0

    private var space: Space { browser.spaces.first { $0.id == id } ?? browser.space }

    /// The dots while one is dragged: drawn and painted from here, and
    /// written once on letting go. Written at every step, the drag read and
    /// rewrote the spaces' file, its backup and iCloud's record each frame.
    @State private var draft: [String]?

    /// The space as it would be with the draft, for the picker's own ground.
    private var previewLook: SpaceLook? {
        guard let draft else { return space.look }
        var shown = space
        shown.gradient = SpaceGradient(colours: draft.count == 1 ? [draft[0], draft[0]] : draft,
                                       angle: space.gradient?.angle ?? SpaceGradient.defaultAngle,
                                       grain: space.gradient?.grain ?? false, grainAmount: space.gradient?.grainAmount)
        return shown.look
    }

    /// The colours as dots: one dot for a flat colour (a gradient of two alike).
    private var colours: [String] {
        if let draft { return draft }
        let all = space.gradient.flatMap { $0.usable ? $0.colours : nil } ?? [Self.swatches[6]]
        if all.count == 2, all[0].uppercased() == all[1].uppercased() { return [all[0]] }
        return all
    }

    private func save(_ dots: [String]) {
        let stored = dots.count == 1 ? [dots[0], dots[0]] : dots
        browser.editGradient(id) { $0.colours = stored }
    }

    var body: some View {
        if classic {
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation(Motion.settle) { classic = false } } label: {
                    Label("Back", systemImage: "chevron.left").font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.muted)
                .padding([.top, .leading], 14)
                SpaceLookPicker(browser: browser, id: id)
            }
        } else {
            VStack(spacing: 14) {
                modes
                ZStack {
                    dotField
                    VStack {
                        Spacer()
                        countButtons.padding(.bottom, 10)
                    }
                }
                .frame(width: Self.field.width, height: Self.field.height)
                swatchRow
                HStack(spacing: 14) {
                    GrainWave(value: $grain)
                    StrengthDial(strength: Binding(get: { space.strength ?? .subtle },
                                                   set: { browser.setSpaceStrength(id, to: $0) }))
                }
                Button("More options…") { withAnimation(Motion.settle) { classic = true } }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .padding(16)
            .frame(width: Self.width)
            // As Arc's: the picker is painted the colour being picked, live,
            // with its strength and grain, so you see the space as you set it.
            .background {
                ZStack {
                    Palette.frame
                    SpaceWash(look: previewLook)
                        .animation(Motion.quick, value: colours)
                }
                .ignoresSafeArea()
            }
            .environment(\.colorScheme, .dark)
        }
    }

    // MARK: light, dark, the Mac's

    private var modes: some View {
        HStack(spacing: 6) {
            mode(.system, "sparkles", "Follow the Mac")
            mode(.light, "sun.max.fill", "Light")
            mode(.dark, "moon.fill", "Dark")
        }
    }

    private func mode(_ look: Look, _ symbol: String, _ name: String) -> some View {
        Button { prefs.look = look } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(prefs.look == look ? Color.white.opacity(0.2) : .clear))
                .foregroundStyle(Color.white.opacity(prefs.look == look ? 1 : 0.7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    // MARK: the field

    private var dotField: some View {
        let size = Self.field
        return ZStack {
            Canvas { context, box in
                let step: CGFloat = 9
                var y = step / 2
                while y < box.height {
                    var x = step / 2
                    while x < box.width {
                        context.fill(Path(ellipseIn: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)),
                                     with: .color(Color.white.opacity(0.22)))
                        x += step
                    }
                    y += step
                }
            }
            .allowsHitTesting(false)

            // The dots joined, as Arc's are, when there's more than one.
            if colours.count > 1 {
                Path { path in
                    let points = colours.map { Self.position(of: $0, in: size) }
                    path.move(to: points[0])
                    for point in points.dropFirst() { path.addLine(to: point) }
                }
                .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
                .allowsHitTesting(false)
            }

            ForEach(Array(colours.enumerated()), id: \.offset) { at, hex in
                let point = Self.position(of: hex, in: size)
                Circle()
                    .fill(Color(hex: hex))
                    .frame(width: at == picked ? 40 : 30, height: at == picked ? 40 : 30)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 4))
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                    .position(point)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                picked = at
                                var dots = colours
                                dots[at] = Self.colour(at: drag.location, in: size)
                                draft = dots
                            }
                            .onEnded { _ in
                                if let draft { save(draft) }
                                draft = nil
                            }
                    )
                    .animation(Motion.settle, value: picked)
                    .accessibilityLabel("Colour \(at + 1)")
            }
        }
        .frame(width: size.width, height: size.height)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.1)))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var countButtons: some View {
        HStack(spacing: 18) {
            Button {
                guard colours.count > 1 else { return }
                var dots = colours
                dots.removeLast()
                picked = min(picked, dots.count - 1)
                save(dots)
            } label: { Image(systemName: "minus") }
                .disabled(colours.count <= 1)
                .accessibilityLabel("One colour fewer")
            Button {
                guard colours.count < SpaceGradient.most else { return }
                var dots = colours
                dots.append(Self.turned(dots.last ?? Self.swatches[6], by: 0.12))
                picked = dots.count - 1
                save(dots)
            } label: { Image(systemName: "plus") }
                .disabled(colours.count >= SpaceGradient.most)
                .accessibilityLabel("One colour more")
        }
        .font(.system(size: 13, weight: .semibold))
        .buttonStyle(.plain)
        .foregroundStyle(Color.white.opacity(0.8))
    }

    private var swatchRow: some View {
        HStack(spacing: 6) {
            pager("chevron.left", -1)
            ForEach(Self.pages[page], id: \.self) { hex in
                Button {
                    var dots = colours
                    dots[min(picked, dots.count - 1)] = hex
                    save(dots)
                } label: {
                    Circle().fill(Color(hex: hex))
                        .frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(hex)
            }
            pager("chevron.right", 1)
        }
    }

    private func pager(_ symbol: String, _ step: Int) -> some View {
        Button { withAnimation(Motion.quick) { page = (page + step + Self.pages.count) % Self.pages.count } } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.7)).frame(width: 14, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(step < 0 ? "Fewer colours" : "More colours")
    }

    // MARK: colour ⇄ place

    /// Across: hue, all the way round. Down: from pale to deep.
    static func position(of hex: String, in size: CGSize) -> CGPoint {
        let c = NSColor(Color(hex: hex)).usingColorSpace(.sRGB) ?? .systemGreen
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Depth runs 0 (pale: low saturation, bright) to 1 (deep: saturated, darker).
        let depth = min(1, max(0, (s - 0.15) / 0.85 * 0.7 + (1 - b) / 0.5 * 0.3))
        let inset: CGFloat = 20
        return CGPoint(x: inset + h * (size.width - 2 * inset), y: inset + depth * (size.height - 2 * inset - 30))
    }

    static func colour(at point: CGPoint, in size: CGSize) -> String {
        let inset: CGFloat = 20
        let h = min(1, max(0, (point.x - inset) / (size.width - 2 * inset)))
        let depth = min(1, max(0, (point.y - inset) / (size.height - 2 * inset - 30)))
        let s = 0.15 + depth * 0.8
        let b = 1 - depth * 0.32
        return hexString(NSColor(hue: h, saturation: s, brightness: b, alpha: 1))
    }

    static func turned(_ hex: String, by turn: CGFloat) -> String {
        let c = NSColor(Color(hex: hex)).usingColorSpace(.sRGB) ?? .systemGreen
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return hexString(NSColor(hue: (h + turn).truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, alpha: 1))
    }

    static func hexString(_ colour: NSColor) -> String {
        let c = colour.usingColorSpace(.sRGB) ?? colour
        func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }
}

// MARK: - the wave: grain

/// Arc's squiggle: the more grain, the taller and busier the wave. Drag the
/// capsule along it.
struct GrainWave: View {
    @Binding var value: Double
    @State private var held: Double?
    private let width: CGFloat = 196
    private let height: CGFloat = 52

    var body: some View {
        let shown = held ?? value
        ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.12)).frame(height: 22)
            Canvas { context, box in
                let amplitude = 4 + shown * 14
                let waves = 4 + shown * 4
                var path = Path()
                let usable = box.width - 16
                for i in 0...200 {
                    let t = CGFloat(i) / 200
                    let x = 8 + t * usable
                    let y = box.height / 2 + sin(t * .pi * 2 * waves) * amplitude
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(path, with: .color(Color.white.opacity(0.55)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
            Capsule()
                .fill(.white)
                .frame(width: 22, height: height - 4)
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .offset(x: 8 + CGFloat(shown) * (width - 38))
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in held = min(1, max(0, Double((drag.location.x - 19) / (width - 38)))) }
                .onEnded { _ in
                    if let held { value = held }
                    held = nil
                }
        )
        .animation(Motion.settle, value: shown)
        .accessibilityElement()
        .accessibilityLabel("Grain")
        .accessibilityValue("\(Int(shown * 100)) percent")
        .accessibilityAdjustableAction { direction in
            value = min(1, max(0, value + (direction == .increment ? 0.05 : -0.05)))
        }
    }
}

// MARK: - the dial: strength

/// How strongly the colour is laid on, Subtle to Bold: turn it (drag up or
/// down, or across), or click a step.
struct StrengthDial: View {
    @Binding var strength: SpaceStrength
    @State private var start: Int?
    private let steps = SpaceStrength.allCases
    private let size: CGFloat = 56

    private var index: Int { steps.firstIndex(of: strength) ?? 0 }
    /// From 225° (down-left) round to -45° (down-right), as a knob turns.
    private func angle(_ at: Int) -> Angle {
        .degrees(225 - Double(at) / Double(max(1, steps.count - 1)) * 270)
    }

    var body: some View {
        ZStack {
            ForEach(0..<13, id: \.self) { tick in
                let on = Double(tick) / 12 <= Double(index) / Double(max(1, steps.count - 1)) + 0.001
                let a = Angle.degrees(225 - Double(tick) / 12 * 270).radians
                Circle()
                    .fill(Color.white.opacity(on ? 0.9 : 0.3))
                    .frame(width: 3, height: 3)
                    .offset(x: cos(a) * size / 2, y: -sin(a) * size / 2)
            }
            Circle()
                .fill(Color.black.opacity(0.18))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
                .frame(width: size - 14, height: size - 14)
            Capsule()
                .fill(.white)
                .frame(width: 5, height: 14)
                .shadow(color: .black.opacity(0.3), radius: 1.5)
                .offset(y: -(size - 14) / 2 + 9)
                .rotationEffect(.degrees(90) - angle(index))
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { drag in
                    if start == nil { start = index }
                    let moved = (drag.translation.width - drag.translation.height) / 26
                    let next = min(steps.count - 1, max(0, (start ?? 0) + Int(moved.rounded())))
                    if steps[next] != strength { strength = steps[next] }
                }
                .onEnded { _ in start = nil }
        )
        .onTapGesture { strength = steps[(index + 1) % steps.count] }
        .animation(Motion.settle, value: strength)
        .help("Strength: \(strength.name)")
        .accessibilityElement()
        .accessibilityLabel("Strength")
        .accessibilityValue(strength.name)
        .accessibilityAdjustableAction { direction in
            let next = min(steps.count - 1, max(0, index + (direction == .increment ? 1 : -1)))
            strength = steps[next]
        }
    }
}
