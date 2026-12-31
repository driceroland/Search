import SwiftUI

/// What there is to say when a page never came: Search's mark and the
/// address that failed, a plain sentence, and the ways out. The words come
/// from `Tab.failure` (Search's or the system's), never from the page. A
/// second line in the message is a hint for a failure this doesn't know.
struct Trouble: View {
    let message: String
    /// The address that failed, when there is one: `localhost:2409` in the
    /// sentence says more than "the site".
    var address: URL? = nil
    /// Go back, when there is a page under this one to go back to.
    var back: (() -> Void)? = nil
    let retry: () -> Void

    private var words: Wording { Wording(message) }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 740 && geo.size.height >= 420
            let compact = geo.size.height < 360
            let artWidth = min(310, max(210, geo.size.width * 0.27))
            let contentWidth: CGFloat = wide ? 440 + 44 + artWidth : 460
            ZStack {
                Palette.ground
                HStack(alignment: .center, spacing: wide ? 44 : 0) {
                    column(compact: compact, wide: wide)
                    if wide {
                        TroubleArt()
                            .frame(width: artWidth, height: artWidth * 248 / 320)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: contentWidth, alignment: .leading)
                .padding(.horizontal, wide ? 40 : (compact ? 26 : 36))
                .padding(.vertical, compact ? 22 : 36)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
        }
        .background(Palette.ground)
    }

    private func column(compact: Bool, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            brand(compact: compact)
                .padding(.bottom, compact ? 14 : 28)
            headline(compact: compact, wide: wide)
            words.detail(address: address, size: compact ? 12.5 : 14.5)
                .lineSpacing(compact ? 2 : 4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, compact ? 8 : 16)
            actions
                .padding(.top, compact ? 16 : 28)
        }
        .frame(maxWidth: wide ? .infinity : 460, alignment: .leading)
    }

    private func brand(compact: Bool) -> some View {
        HStack(spacing: 7) {
            Logomark()
                .fill(Palette.ink, style: FillStyle(eoFill: true))
                .aspectRatio(Logomark.canvas.width / Logomark.canvas.height, contentMode: .fit)
                .frame(height: compact ? 12 : 15)
            Text("Search")
                .font(.system(size: compact ? 12 : 12.5, weight: .medium))
                .foregroundStyle(Palette.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Search")
    }

    /// Two tones: the failure in grey, what became of it in ink, as
    /// Cloudflare's missing page sets "Failed to find Worker".
    private func headline(compact: Bool, wide: Bool) -> some View {
        let size: CGFloat = compact ? 21 : (wide ? 34 : 28)
        let lead = Text(words.lead)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(Palette.muted)
        let tail = Text(words.tail)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(Palette.ink)
        let combined: Text = words.lead.isEmpty ? tail : lead + Text("\n") + tail
        return combined
            .lineSpacing(compact ? 1 : 3)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(words.plain)
            .accessibilityAddTraits(.isHeader)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            ActionButton("Try again", symbol: "arrow.clockwise", filled: true, action: retry)
                .shortcutHelp("Try again", "view.reload")
            if let back {
                ActionButton("Go back", symbol: "chevron.left", action: back)
                    .shortcutHelp("Go back", "tabs.back")
            }
        }
    }
}

/// A capsule in the shape of the welcome's buttons and the row's pills,
/// filled in ink for the one worth pressing first.
private struct ActionButton: View {
    let title: String
    let symbol: String
    var filled = false
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, symbol: String, filled: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.filled = filled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(filled ? Palette.ground : Palette.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 9.5)
            .background(
                filled ? Palette.ink.opacity(hovering ? 0.85 : 1)
                       : (hovering ? Palette.hover : Palette.ground),
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(filled ? Color.clear : Palette.hairline, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }

    private struct PressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(configuration.isPressed ? 0.9 : 1)
                .animation(Motion.quick, value: configuration.isPressed)
        }
    }
}

/// The words for a failure, in the two tones the heading is drawn in, and
/// the sentence under it. Looking the messages up here leaves `Tab.failure`
/// — which the tests read from the bench — exactly as it was.
private struct Wording {
    enum Kind {
        case refused, offline, waiting, lost, reconnecting, timeout, insecure, notFound, retrying, crashed, memory, captive, document, other
    }

    let kind: Kind
    let lead: String
    let tail: String
    let plain: String
    let hint: String?

    init(_ message: String) {
        let lines = message.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let first = lines.first ?? message
        plain = first
        hint = lines.count > 1 ? lines[1] : nil
        switch message {
        case "The site refused the connection.":
            kind = .refused; lead = "The site refused"; tail = "the connection."
        case DNSRetryPolicy.offline:
            kind = .offline; lead = "No"; tail = "connection."
        case DNSRetryPolicy.offlineWaiting:
            kind = .waiting; lead = "No"; tail = "connection."
        case DNSRetryPolicy.lost:
            kind = .lost; lead = "The connection"; tail = "was lost."
        case DNSRetryPolicy.lostTrying:
            kind = .reconnecting; lead = "The connection"; tail = "was lost."
        case "The site took too long to answer.":
            kind = .timeout; lead = "The site took"; tail = "too long to answer."
        case "The connection isn't secure.":
            kind = .insecure; lead = "The connection isn't"; tail = "secure."
        case DNSRetryPolicy.gaveUp:
            kind = .notFound; lead = "Couldn't find"; tail = "this site."
        case DNSRetryPolicy.trying:
            kind = .retrying; lead = "Couldn't find"; tail = "this site."
        case "This page kept crashing.":
            kind = .crashed; lead = "This page kept"; tail = "crashing."
        case "This page kept running out of memory.":
            kind = .memory; lead = "This page kept"; tail = "running out of memory."
        case "This Wi-Fi needs you to sign in first.":
            kind = .captive; lead = "This Wi-Fi needs you"; tail = "to sign in first."
        case "Opening the document was cancelled.":
            kind = .document; lead = "Opening the document"; tail = "was cancelled."
        case "The page didn't load.":
            kind = .other; lead = "The page didn't"; tail = "load."
        default:
            kind = .other; lead = ""; tail = first
        }
    }

    /// The sentence under the heading. The address, when it is a web one,
    /// is set in mono in ink in the middle of the sentence, as Cloudflare's
    /// page sets the name of what it couldn't find.
    func detail(address: URL?, size: CGFloat) -> Text {
        let base = { (text: String) in
            Text(text)
                .font(.system(size: size))
                .foregroundStyle(Palette.muted)
        }
        let site = SiteLabel(address)
        func code(_ label: String) -> Text {
            Text(label)
                .font(.system(size: size - 1, weight: .medium, design: .monospaced))
                .foregroundStyle(Palette.ink)
        }
        func withSite(_ before: String, _ after: String, _ fallback: String) -> Text {
            guard let site else { return base(fallback) }
            return base(before) + code(site.text) + base(after)
        }
        switch kind {
        case .refused:
            if site?.local == true {
                return withSite("Nothing answered at ",
                                ". If it's your own server, make sure it's running, then try again.",
                                "Nothing answered at this address. If it's your own server, make sure it's running, then try again.")
            }
            return withSite("The server at ",
                            " refused the connection. It may be down or not accepting requests right now.",
                            "The server refused the connection. It may be down or not accepting requests right now.")
        case .offline:
            return base("Your Mac isn't connected to the internet. Check your Wi-Fi or network connection, then try again.")
        case .waiting:
            return base("Your Mac doesn't seem to be connected to the internet. This page will load on its own when the connection is back.")
        case .lost:
            return withSite("The connection to ",
                            " was cut before the page arrived. Try again in a moment.",
                            "The connection was cut before the page arrived. Try again in a moment.")
        case .reconnecting:
            return withSite("The connection to ",
                            " was cut before the page arrived. It's trying again on its own.",
                            "The connection was cut before the page arrived. It's trying again on its own.")
        case .timeout:
            return withSite("The site at ",
                            " didn't answer in time. It may be busy or temporarily unreachable.",
                            "The site didn't answer in time. It may be busy or temporarily unreachable.")
        case .insecure:
            return withSite("Search couldn't make a secure connection to ",
                            ". The site's certificate may be invalid, expired, or not trusted.",
                            "Search couldn't make a secure connection. The site's certificate may be invalid, expired, or not trusted.")
        case .notFound:
            return withSite("Search couldn't find a site at ",
                            ". Check the address for typos, or make sure you're connected to the internet.",
                            "Search couldn't find this site. Check the address for typos, or make sure you're connected to the internet.")
        case .retrying:
            return withSite("Search couldn't find a site at ",
                            ". It's trying again on its own, and this page will load as soon as the site answers.",
                            "Search couldn't find this site. It's trying again on its own, and this page will load as soon as the site answers.")
        case .crashed:
            return base("The page stopped more than once while loading. Try again; if it keeps happening, the site may be having trouble.")
        case .memory:
            return base("The page ran out of memory more than once. Closing a few other tabs may help, then try again.")
        case .captive:
            return base("Join this Wi-Fi network's sign-in page to get online, then try loading the page again.")
        case .document:
            return base("The document closed before it finished opening. Try opening it again.")
        case .other:
            if let hint { return base(hint) }
            return base("Something went wrong while loading this page. Try again, or check the address.")
        }
    }
}

/// The host and port a failure was for, as it reads in the sentence, and
/// whether it is on this Mac or its own network: `localhost:2409` most
/// often wants a different hint from a site on the internet.
private struct SiteLabel {
    let text: String
    let local: Bool

    init?(_ url: URL?) {
        guard let url else { return nil }
        if let host = url.host(percentEncoded: false), !host.isEmpty {
            let lower = host.lowercased()
            local = lower == "localhost" || lower == "127.0.0.1" || lower == "::1" || lower.hasSuffix(".local")
            let shown = host.contains(":") ? "[\(host)]" : host
            text = url.port.map { "\(shown):\($0)" } ?? shown
        } else if url.isFileURL, !url.lastPathComponent.isEmpty {
            local = true
            text = url.lastPathComponent
        } else {
            return nil
        }
    }
}

/// The drawing beside the words: the hatched mark, with two fixed-length
/// dashed arcs round it on a squircle — the mark's own app-icon format,
/// not a circle. It stands still: a page that failed can stay up for hours
/// in a tab, and a drawing redrawn sixty times a second, or a forever
/// animation, costs the Mac for as long as it shows.
private struct TroubleArt: View {
    var body: some View {
        ZStack {
            Canvas { context, size in
                let orbit = SquircleOrbit.shared
                let canvas = artContext(context, size)
                // Each arc is 10 whole dash periods ([4, 10]) long, so its
                // dashes are never cut short.
                for start in [orbit.perimeter * 0.125, orbit.perimeter * 0.625] {
                    canvas.stroke(orbit.path(from: start - 70, length: 140),
                                  with: .color(Palette.ink.opacity(0.22)),
                                  style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 10]))
                }
            }
            TroubleMark()
        }
        .aspectRatio(320 / 248, contentMode: .fit)
    }
}

/// The static half: the mark, hatched inside and outlined around. The S is
/// a hole, so the hatching stops at its edge as the fill does.
private struct TroubleMark: View {
    var body: some View {
        Canvas { context, size in
            let canvas = artContext(context, size)
            let ink = Palette.ink
            let markRect = CGRect(x: 60, y: 78.6, width: 200, height: 90.8)
            let mark = Logomark().path(in: markRect)
            var hatch = canvas
            hatch.clip(to: mark, style: FillStyle(eoFill: true))
            var lines = Path()
            let top = markRect.minY - 12, bottom = markRect.maxY + 12
            let span = bottom - top
            var x = markRect.minX - span
            while x < markRect.maxX + 12 {
                lines.move(to: CGPoint(x: x, y: bottom))
                lines.addLine(to: CGPoint(x: x + span, y: top))
                x += 8.5
            }
            hatch.stroke(lines, with: .color(ink.opacity(0.20)),
                         style: StrokeStyle(lineWidth: 1, lineCap: .butt))
            canvas.stroke(mark, with: .color(ink.opacity(0.33)),
                          style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
        }
    }
}

/// The artwork's 320 × 248 canvas, scaled to fit and centred.
private func artContext(_ context: GraphicsContext, _ size: CGSize) -> GraphicsContext {
    var context = context
    let scale = min(size.width / 320, size.height / 248)
    context.translateBy(x: (size.width - 320 * scale) / 2, y: (size.height - 248 * scale) / 2)
    context.scaleBy(x: scale, y: scale)
    return context
}

/// The squircle |x / half|^5 + |y / half|^5 = 1, sampled at even distances
/// along it: an angle covers much more of a side than of a corner, so an
/// arc cut by angle stretched and shrank as it went round. Travelling by
/// distance keeps the arcs one size.
private struct SquircleOrbit {
    let points: [CGPoint]
    let step: CGFloat
    let perimeter: CGFloat

    static let shared: SquircleOrbit = {
        let centre = CGPoint(x: 160, y: 124)
        let half: CGFloat = 116
        let exponent: CGFloat = 2 / 5
        func raw(_ angle: CGFloat) -> CGPoint {
            let c = cos(angle), s = sin(angle)
            return CGPoint(x: centre.x + (c < 0 ? -1 : 1) * pow(abs(c), exponent) * half,
                           y: centre.y + (s < 0 ? -1 : 1) * pow(abs(s), exponent) * half)
        }

        let samples = 1024
        var rawPoints = (0..<samples).map { raw(2 * .pi * CGFloat($0) / CGFloat(samples)) }
        rawPoints.append(rawPoints[0])
        var lengths: [CGFloat] = [0]
        for i in 1..<rawPoints.count {
            lengths.append(lengths[i - 1] + hypot(rawPoints[i].x - rawPoints[i - 1].x,
                                                  rawPoints[i].y - rawPoints[i - 1].y))
        }
        let perimeter = lengths[lengths.count - 1]
        let count = Int(perimeter.rounded())
        let step = perimeter / CGFloat(count)
        var points: [CGPoint] = []
        points.reserveCapacity(count)
        var sample = 0
        for i in 0..<count {
            let distance = CGFloat(i) * step
            while sample + 1 < samples, lengths[sample + 1] < distance { sample += 1 }
            let a = rawPoints[sample], b = rawPoints[sample + 1]
            let f = (distance - lengths[sample]) / (lengths[sample + 1] - lengths[sample])
            points.append(CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f))
        }
        return SquircleOrbit(points: points, step: step, perimeter: perimeter)
    }()

    /// The point `distance` along the squircle, wrapping round.
    func point(at distance: CGFloat) -> CGPoint {
        var wrapped = distance.truncatingRemainder(dividingBy: perimeter)
        if wrapped < 0 { wrapped += perimeter }
        let position = wrapped / step
        let index = Int(position) % points.count
        let next = (index + 1) % points.count
        let f = position - floor(position)
        let a = points[index], b = points[next]
        return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }

    /// A stretch of fixed `length`, beginning `start` along the squircle.
    func path(from start: CGFloat, length: CGFloat) -> Path {
        var path = Path()
        let steps = max(24, Int(length * 0.5))
        for i in 0...steps {
            let point = point(at: start + length * CGFloat(i) / CGFloat(steps))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
