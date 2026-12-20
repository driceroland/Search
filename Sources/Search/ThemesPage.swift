import SwiftUI

/// The Themes page: pick a family, then its preset, then tune it. Every
/// preview is the same renderer as the blank tab, drawn once small and kept.
struct ThemesPage: View {
    @ObservedObject var prefs: Preferences
    /// The family on show. A family with nothing chosen yet (an image not
    /// picked) can be on show without being on the wall.
    @State private var family: HomeTheme.Family
    /// How wide the preview is, as wide as the page allows, for the
    /// families' picker and the cards. Not measured around the picker,
    /// whose segments would hold it wide.
    @State private var width: CGFloat = 0

    init(prefs: Preferences) {
        self.prefs = prefs
        _family = State(initialValue: prefs.homeTheme.family)
    }

    private let thumb = CGSize(width: 160, height: 100)
    private let columns = Array(repeating: GridItem(.fixed(160 + 6), spacing: 14, alignment: .top), count: 3)
    /// Where the page is too narrow for three, as many as fit.
    private let fewer = [GridItem(.adaptive(minimum: 160 + 6, maximum: 160 + 6), spacing: 14, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            mock

            // A pop-up where the four segments would run off the card. By the preview's width (see
            // mock): the segments' ideal width counts each as the widest.
            Group {
                if width >= 470 {
                    families.pickerStyle(.segmented)
                } else {
                    families.pickerStyle(.menu).fixedSize()
                }
            }

            switch family {
            case .off:
                Text("The blank tab stays plain.")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted)
            case .solid:
                solid
            case .gradient:
                gradient
            case .image:
                image
            }

            if family != .off && (family != .image || HomeBackground.load(prefs.homeThemeImage) != nil) {
                sliders
                behindSwitch
            }
        }
    }

    private var families: some View {
        Picker("", selection: Binding(get: { family }, set: choose)) {
            ForEach(HomeTheme.Family.allCases) { Text($0.title).tag($0) }
        }
        .labelsHidden()
    }

    // MARK: - the live preview

    /// The window in small: the tabs where yours are, the address field in
    /// the middle, and the chosen theme behind it. It is the blank tab's own
    /// renderer, so it changes when a theme is picked or a slider let go.
    private var mock: some View {
        let size = CGSize(width: 480, height: 300)
        let side = prefs.sidebar
        let right = prefs.sidePosition == .right
        return ZStack {
            Palette.ground
            if prefs.homeTheme != .off {
                HomeBackground(theme: prefs.homeTheme, tuning: prefs.homeTuning, image: prefs.homeThemeImage)
            }
            field(in: size, side: side)
            tabs(side: side, right: right)
        }
        .frame(maxWidth: size.width) // Narrower where the page is
        .frame(height: size.height)
        .background(GeometryReader { box in
            Color.clear
                .onAppear { width = box.size.width }
                .onChange(of: box.size.width) { _, now in width = now }
        })
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .accessibilityHidden(true)
    }

    /// The blank tab's field in small, on the same glass as the real one and
    /// placed, sized and cleared as the Field line has it, so a picture can be
    /// fitted around it here.
    private func field(in size: CGSize, side: Bool) -> some View {
        let t = HomeBackground.behind(prefs) ? prefs.homeTuning : HomeTuning()
        let s = t.fieldSize.scale
        let shape = RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
        // The real field's Upper is 24% down the page, under the tab bar when there is one.
        let bar: CGFloat = side ? 0 : 26
        let upper = t.fieldPosition == .upper
        return shape.fill(Palette.ground.opacity(1 - t.fieldClarity * 0.7))
            .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 1))
            .overlay(
                Text("Search or enter address")
                    .font(.system(size: 11 * s)).foregroundStyle(Palette.muted)
            )
            .frame(width: 220 * s, height: 30 * s)
            .padding(.top, upper ? bar + (size.height - bar) * 0.24 : 0)
            .frame(maxHeight: .infinity, alignment: upper ? .top : .center)
            .animation(Motion.quick, value: t)
    }

    @ViewBuilder
    private func tabs(side: Bool, right: Bool) -> some View {
        let bar = RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Palette.muted.opacity(0.35))
        let fill = prefs.homeThemeBehindSidebar
            ? Palette.ground.opacity(HomeBackground.chromeTint)
            : Palette.ground
        if side {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(0..<4, id: \.self) { _ in bar.frame(height: 8) }
                Spacer()
            }
            .padding(10)
            .frame(width: 70)
            .frame(maxHeight: .infinity)
            .background(fill)
            .overlay(alignment: right ? .leading : .trailing) {
                Rectangle().fill(Palette.hairline).frame(width: 1)
            }
            .frame(maxWidth: .infinity, alignment: right ? .trailing : .leading)
        } else {
            HStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { _ in bar.frame(width: 56, height: 10) }
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .frame(maxWidth: .infinity)
            .background(fill)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Palette.hairline).frame(height: 1)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    // MARK: - choosing

    private func choose(_ next: HomeTheme.Family) {
        family = next
        switch next {
        case .off:
            prefs.homeTheme = .off
        case .image:
            // On the wall only once there is a picture to put there.
            if HomeBackground.load(prefs.homeThemeImage) != nil {
                prefs.homeTheme = .custom
            }
        default:
            if prefs.homeTheme.family != next {
                prefs.homeTheme = next.first
            }
        }
    }

    private func preview(_ theme: HomeTheme, _ tuning: HomeTuning? = nil) -> some View {
        HomeBackground(theme: theme, tuning: tuning ?? prefs.homeTuning, image: prefs.homeThemeImage, thumbnail: true)
    }

    private func grid(_ cards: [some View]) -> some View {
        LazyVGrid(
            columns: width >= 470 ? columns : fewer, // Wraps when narrow
            alignment: .leading,
            spacing: 14
        ) {
            ForEach(cards.indices, id: \.self) { cards[$0] }
        }
    }

    private func card(_ title: String, on: Bool, preview: some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                preview
                    .frame(width: thumb.width, height: thumb.height)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(
                        Palette.hairline,
                        lineWidth: 1
                    ))
                    .padding(3)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(on ? Color.accentColor : .clear, lineWidth: 2.5)
                    )
                Text(title)
                    .font(.system(size: 11.5, weight: on ? .medium : .regular))
                    .foregroundStyle(on ? Palette.ink : Palette.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: - families

    private var solid: some View {
        let swatches = ["#E8DFD0", "#F3D9CF", "#D9E4D3", "#D3DFEA", "#E4D8EC", "#2B2B2E"]
        return HStack(spacing: 10) {
            ForEach(swatches, id: \.self) { hex in
                Button {
                    prefs.homeTuning.solid = hex
                    prefs.homeTheme = .solid
                } label: {
                    Circle().fill(Color(hex: hex)).frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(
                            prefs.homeTuning.solid == hex && prefs.homeTheme == .solid
                                ? Palette.ink : Palette.hairline,
                            lineWidth: 1.5
                        ))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Colour \(hex)")
            }
            ColorPicker("Colour", selection: Binding(
                get: { Color(hex: prefs.homeTuning.solid) },
                set: {
                    prefs.homeTuning.solid = $0.hex
                    prefs.homeTheme = .solid
                }
            ), supportsOpacity: false)
        }
    }

    private var gradient: some View {
        VStack(alignment: .leading, spacing: 12) {
            grid(GradientPreset.allCases.map { preset in
                var t = prefs.homeTuning
                (t.gradientA, t.gradientB, t.angle) = preset.colours
                return card(
                    preset.title,
                    on: prefs.homeTheme == .gradient && prefs.homeTuning.gradientA == preset.colours.a
                        && prefs.homeTuning.gradientB == preset.colours.b,
                    preview: preview(.gradient, t)
                ) {
                    (prefs.homeTuning.gradientA, prefs.homeTuning.gradientB, prefs.homeTuning.angle) = preset.colours
                    prefs.homeTheme = .gradient
                }
            })
            HStack(spacing: 16) {
                ColorPicker("From", selection: Binding(
                    get: { Color(hex: prefs.homeTuning.gradientA) },
                    set: {
                        prefs.homeTuning.gradientA = $0.hex
                        prefs.homeTheme = .gradient
                    }
                ), supportsOpacity: false)
                ColorPicker("To", selection: Binding(
                    get: { Color(hex: prefs.homeTuning.gradientB) },
                    set: {
                        prefs.homeTuning.gradientB = $0.hex
                        prefs.homeTheme = .gradient
                    }
                ), supportsOpacity: false)
            }
            ThemeSlider(title: "Angle", value: prefs.homeTuning.angle, range: 0...360, unit: "°") {
                prefs.homeTuning.angle = $0
                prefs.homeTheme = .gradient
            }
        }
    }

    private var image: some View {
        HStack(alignment: .top, spacing: 16) {
            Group {
                if HomeBackground.load(prefs.homeThemeImage) != nil {
                    HomeBackground(
                        theme: .custom,
                        tuning: prefs.homeTuning,
                        image: prefs.homeThemeImage,
                        thumbnail: true
                    )
                } else {
                    Palette.wash.overlay(Image(systemName: "photo").foregroundStyle(Palette.muted))
                }
            }
            .frame(width: 176, height: 114)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            VStack(alignment: .leading, spacing: 8) {
                Pill("Choose Image…") {
                    // Cancelled, or not copied: what was there stays.
                    guard let kept = HomeTheme.choose() else {
                        return
                    }
                    let old = prefs.homeThemeImage
                    prefs.homeThemeImage = kept
                    if old != kept {
                        HomeTheme.forget(old)
                    }
                    prefs.homeTheme = .custom
                }
                if prefs.homeThemeImage != nil {
                    Pill("Remove") {
                        HomeTheme.forget(prefs.homeThemeImage)
                        prefs.homeThemeImage = nil
                        if prefs.homeTheme == .custom {
                            prefs.homeTheme = .off
                        }
                    }
                }
                Text("A copy is kept inside Search.")
                    .font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
        }
    }

    // MARK: - tuning

    @ViewBuilder
    private var sliders: some View {
        VStack(alignment: .leading, spacing: 8) {
            ThemeSlider(title: "Intensity", value: prefs.homeTuning.intensity * 100, range: 0...100, unit: "%") {
                prefs.homeTuning.intensity = $0 / 100
            }
            fieldLine
        }
    }

    /// Where the blank tab's field stands, how big it is and how much of the
    /// picture shows through it, on one line: Settings rows are capped (#2398).
    /// Lined up under Intensity, its controls where that slider starts.
    private var fieldLine: some View {
        HStack(spacing: 10) {
            Text("Field")
                .font(.system(size: 12)).foregroundStyle(Palette.muted)
                .frame(width: 64, alignment: .leading)
            Picker("Field position", selection: $prefs.homeTuning.fieldPosition) {
                Text("Centre").tag(FieldPosition.centre)
                Text("Upper").tag(FieldPosition.upper)
            }
            .help("Where the field stands on a blank tab")
            Picker("Field size", selection: $prefs.homeTuning.fieldSize) {
                Text("S").tag(FieldSize.small).accessibilityLabel("Small")
                Text("M").tag(FieldSize.medium).accessibilityLabel("Medium")
                Text("L").tag(FieldSize.large).accessibilityLabel("Large")
            }
            .help("The field's size")
            ThemeSlider(
                title: "Field transparency",
                value: prefs.homeTuning.fieldClarity * 100,
                range: 0...100,
                unit: "%",
                showsTitle: false
            ) {
                prefs.homeTuning.fieldClarity = $0 / 100
            }
            .help("How much of the background shows through the field")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize(horizontal: false, vertical: true)
    }

    private var behindSwitch: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Show behind the tabs")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.ink)
                Text("Extends the background behind the sidebar or tab bar on a blank tab.")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            Switch(on: $prefs.homeThemeBehindSidebar)
        }
        .frame(maxWidth: 480)
        .padding(.top, 2)
    }
}

/// A slider that is let go before it is applied: dragging it would draw the
/// whole background again at every step, and one drawing is enough.
private struct ThemeSlider: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let unit: String
    /// Off where a line already names what it sets (the Field line).
    var showsTitle = true
    let commit: (Double) -> Void
    @State private var held: Double?

    var body: some View {
        HStack(spacing: 10) {
            if showsTitle {
                Text(title)
                    .font(.system(size: 12)).foregroundStyle(Palette.muted)
                    .frame(width: 64, alignment: .leading)
            }
            Slider(value: Binding(get: { held ?? value }, set: { held = $0 }), in: range) { editing in
                if !editing, let done = held {
                    commit(done)
                    held = nil
                }
            }
            .accessibilityLabel(title)
            Text("\(Int((held ?? value).rounded()))\(unit)")
                .font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.muted)
                .frame(width: 40, alignment: .trailing)
        }
    }
}
