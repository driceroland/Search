import SwiftUI

/// What a symbol does of its own while pointed at, on top of IconBounce:
/// History's clock hands wind slowly back, Archive's lid lifts, Settings'
/// gear turns, Downloads' arrow drops through its circle, Bookmarks'
/// ribbon sways, and Every space side by side's three panes draw apart.
/// Each is drawn as the symbol is at rest, so nothing shifts as it starts.
enum IconMotion: Equatable {
    case clockBack, lid, spin, drop, tilt, split

    init?(symbol: String) {
        switch symbol {
        case "clock": self = .clockBack
        case "archivebox": self = .lid
        case "gearshape": self = .spin
        case "arrow.down.circle": self = .drop
        case "bookmark": self = .tilt
        case "rectangle.split.3x1": self = .split
        default: return nil
        }
    }

    /// Seconds for one turn of a motion that runs on while pointed at;
    /// nil for one that goes to a place and holds there.
    var period: Double? {
        switch self {
        case .clockBack: 3
        case .spin: 4
        case .drop: 1.4
        case .tilt: 0.9
        case .lid, .split: nil
        }
    }
}

/// A symbol, moving as IconMotion says for it while `hovering`; any other
/// symbol, or `on` false, is the plain Image. Still under Reduce animations
/// or Reduce Motion (IconBounce.still).
struct MovingSymbol: View {
    let symbol: String
    let size: CGFloat
    var weight: Font.Weight = .regular
    let hovering: Bool
    var on = true

    private var font: Font { .system(size: size, weight: weight) }
    private var motion: IconMotion? { on ? IconMotion(symbol: symbol) : nil }
    private var moving: Bool { hovering && !IconBounce.still(on: on) }

    var body: some View {
        if let motion, let period = motion.period {
            HoverPhase(running: moving, period: period) { phase in
                drawn(motion, phase)
            }
        } else if motion == .lid {
            Lid(symbol: symbol, font: font, open: moving)
        } else if motion == .split {
            SplitPanes(scale: size / 11, apart: moving)
        } else {
            Image(systemName: symbol).font(font)
        }
    }

    @ViewBuilder private func drawn(_ motion: IconMotion, _ phase: Double) -> some View {
        switch motion {
        case .clockBack:
            ClockFace(font: font, phase: phase)
        case .spin:
            Image(systemName: symbol).font(font)
                .rotationEffect(.degrees(360 * phase))
        case .drop:
            DroppingArrow(symbol: symbol, font: font, phase: phase)
        case .tilt:
            // Hung from its top, as a ribbon is.
            Image(systemName: symbol).font(font)
                .rotationEffect(.degrees(6 * sin(2 * .pi * phase)), anchor: .top)
        case .lid, .split:
            Image(systemName: symbol).font(font)
        }
    }
}

/// Turns, counted from 0 at rest, while `running`: a whole number at rest.
/// Let go, it eases to the nearest whole turn rather than jumping there.
private struct HoverPhase<Content: View>: View {
    let running: Bool
    let period: Double
    @ViewBuilder var content: (Double) -> Content

    @State private var since: Date?
    @State private var settled: Double = 0

    var body: some View {
        TimelineView(.animation(paused: since == nil)) { context in
            content(phase(at: context.date))
        }
        .onAppear { if running { since = Date() } }
        .onChange(of: running) { _, now in
            if now {
                settled = settled.rounded()
                since = Date()
            } else if since != nil {
                let reached = phase(at: Date())
                withAnimation(.easeOut(duration: 0.3)) {
                    since = nil
                    settled = reached.rounded()
                }
            }
        }
    }

    private func phase(at date: Date) -> Double {
        guard let since else { return settled }
        return settled + date.timeIntervalSince(since) / period
    }
}

/// The clock: the circle's own ring, and its two hands drawn over it where
/// the symbol has them (the minute hand up, the hour hand to 9), winding
/// backwards: the minute hand a turn a period, the hour hand a twelfth.
private struct ClockFace: View {
    let font: Font
    let phase: Double

    /// Where the symbol's hands meet and how long and thick they are, as
    /// fractions of its box (measured from SF Symbols' clock).
    private static let pivot = UnitPoint(x: 0.496, y: 0.513)
    private static let minute: CGFloat = 0.281
    private static let hour: CGFloat = 0.213
    private static let line: CGFloat = 0.0525

    var body: some View {
        Image(systemName: "circle").font(font)
            .overlay {
                GeometryReader { box in
                    let side = box.size.height
                    ZStack {
                        Hand(pivot: Self.pivot, length: Self.minute * side)
                            .stroke(style: StrokeStyle(lineWidth: Self.line * side, lineCap: .round))
                            .rotationEffect(.degrees(-360 * phase), anchor: Self.pivot)
                        Hand(pivot: Self.pivot, length: Self.hour * side)
                            .stroke(style: StrokeStyle(lineWidth: Self.line * side, lineCap: .round))
                            .rotationEffect(.degrees(-90 - 30 * phase), anchor: Self.pivot)
                    }
                }
            }
    }

    /// A hand from the pivot straight up.
    private struct Hand: Shape {
        let pivot: UnitPoint
        let length: CGFloat

        func path(in rect: CGRect) -> Path {
            let from = CGPoint(x: rect.minX + pivot.x * rect.width, y: rect.minY + pivot.y * rect.height)
            var path = Path()
            path.move(to: from)
            path.addLine(to: CGPoint(x: from.x, y: from.y - length))
            return path
        }
    }
}

/// Downloads: the ring stays; the arrow inside drops out through its
/// bottom, comes back in from the top and rests a moment, each period.
private struct DroppingArrow: View {
    let symbol: String
    let font: Font
    let phase: Double

    /// Inside the ring's stroke, as a fraction of the box.
    private static let inside: CGFloat = 0.68

    var body: some View {
        Image(systemName: "circle").font(font)
            .overlay {
                GeometryReader { box in
                    let travel = box.size.height * 0.56
                    Image(systemName: symbol).font(font)
                        .frame(width: box.size.width, height: box.size.height)
                        .mask(window)
                        .offset(y: travel * Self.drop(phase))
                        .mask(window)
                }
            }
    }

    private var window: some View {
        GeometryReader { box in
            Circle()
                .frame(width: box.size.width * Self.inside, height: box.size.height * Self.inside)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The arrow's place for a phase, in travels: 0 at rest, falling to 1
    /// (out of sight below), then from -1 (out of sight above) back to 0.
    static func drop(_ phase: Double) -> CGFloat {
        let t = phase - phase.rounded(.down)
        if t < 0.45 {
            let u = t / 0.45
            return u * u
        } else if t < 0.9 {
            let u = (t - 0.45) / 0.45
            return -(1 - u) * (1 - u)
        }
        return 0
    }
}

/// Archive: the box's lid, its top third, lifts and tips back from its
/// left end while pointed at; the box below stays.
private struct Lid: View {
    let symbol: String
    let font: Font
    let open: Bool

    /// Where the lid ends and the box begins, as a fraction of the height.
    private static let cut: CGFloat = 0.33

    var body: some View {
        ZStack {
            Image(systemName: symbol).font(font)
                .mask { part(top: false) }
            Image(systemName: symbol).font(font)
                .mask { part(top: true) }
                .rotationEffect(.degrees(open ? -7 : 0), anchor: UnitPoint(x: 0.06, y: Self.cut))
                .offset(y: open ? -1 : 0)
        }
        .animation(.easeOut(duration: 0.18), value: open)
    }

    private func part(top: Bool) -> some View {
        GeometryReader { box in
            Rectangle()
                .frame(height: box.size.height * (top ? Self.cut : 1 - Self.cut))
                .frame(maxHeight: .infinity, alignment: top ? .top : .bottom)
        }
    }
}

/// Every space side by side: rectangle.split.3x1 drawn as three panes
/// sharing their edges, as the symbol is; pointed at, the outer two draw
/// away from the middle and each pane rounds its own corners.
struct SplitPanes: View {
    /// The symbol's size over 11 points, the size it is drawn at by Door.
    var scale: CGFloat = 1
    let apart: Bool

    /// The symbol's box, its stroke's centre line at each edge and
    /// divider, its line and its corners' radius, at 11 points medium
    /// (measured from SF Symbols' rectangle.split.3x1).
    private static let box = CGSize(width: 15.5, height: 12)
    private static let edges: [CGFloat] = [1.83, 5.75, 9.63, 13.58]
    private static let top: CGFloat = 1.58
    private static let bottom: CGFloat = 10.42
    private static let line: CGFloat = 1
    private static let radius: CGFloat = 1
    private static let gap: CGFloat = 1.25

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<3, id: \.self) { pane in
                let left = Self.edges[pane], right = Self.edges[pane + 1]
                let outerLeft = pane == 0, outerRight = pane == 2
                let r = Self.radius * scale
                UnevenRoundedRectangle(
                    topLeadingRadius: outerLeft || apart ? r : 0,
                    bottomLeadingRadius: outerLeft || apart ? r : 0,
                    bottomTrailingRadius: outerRight || apart ? r : 0,
                    topTrailingRadius: outerRight || apart ? r : 0,
                    style: .continuous
                )
                .stroke(lineWidth: Self.line * scale)
                .frame(width: (right - left) * scale, height: (Self.bottom - Self.top) * scale)
                .offset(x: left * scale + (apart ? CGFloat(pane - 1) * Self.gap * scale : 0),
                        y: Self.top * scale)
            }
        }
        .frame(width: Self.box.width * scale, height: Self.box.height * scale, alignment: .topLeading)
        .animation(.easeOut(duration: 0.18), value: apart)
    }
}
