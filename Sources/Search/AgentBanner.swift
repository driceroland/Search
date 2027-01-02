import SwiftUI

// What the window shows of a coding agent (AgentControl). When one
// connects, the question, rising from the foot of the window with the
// page's own questions, in the window it asked in only. Never anything over
// the page after that: while it is allowed, the tab it is working in wears
// a dot on its icon's corner (AgentMark), moving with it from tab to tab and
// gone once it is idle; Stop is on a card at the foot of the column, drawn
// as "Update ready" is — or on a pill at the far end of the strip when the
// tabs are across the top — and in File › Stop Agent, all for as long as it
// is connected, and gone with it. Not on the tab's row, where it covered
// the title.
//
// Neither the question nor its buttons take the keys: Return never allows,
// and nothing an agent sends reaches these buttons, which only a click of
// yours presses: a press through Accessibility, with no mouse event in the
// window behind it, is ignored (AgentRules.isClick). Mouse events made up by
// another process trusted with Accessibility and input are out of scope.

struct AgentBar: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        Group {
            // Which window it asked in is the session's to say, once it has
            // said hello: watched there, not here. One question at a time.
            ForEach(agents.sessions) { session in
                AgentSessionBar(session: session, browser: browser)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.settle, value: agents.sessions.map(\.id))
    }
}

private struct AgentSessionBar: View {
    @ObservedObject var session: AgentSession
    let browser: Browser

    var body: some View {
        if session.browser === browser, session.consent.state == .asking {
            AgentQuestion(session: session)
        }
    }
}

/// Connected, in the chrome: a card at the foot of the column, drawn as
/// "Update ready" is (`.row`), a mark there when the column is icons only
/// (`.icon`), or a pill at the far end of the strip, as the update's
/// (`.door`). One for each agent allowed in the window, each with the Stop
/// for that agent alone.
struct AgentStatus: View {
    enum Style { case row, icon, door }
    @ObservedObject var browser: Browser
    let style: Style
    /// Between one agent's and the next's.
    var spacing: CGFloat = 2
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        let shown = agents.shown(in: browser)
        if !shown.isEmpty {
            let faces = ForEach(shown) { AgentStatusFace(session: $0, style: style, prefs: browser.prefs) }
            if style == .door {
                HStack(spacing: spacing) { faces }
            } else {
                VStack(spacing: spacing) { faces }
            }
        }
    }

    /// The card's height in the column: a row's, and a line more for
    /// "Allowed earlier".
    static func cardHeight(row: CGFloat, auto: Bool) -> CGFloat { row + (auto ? 12 : 0) }
}

private struct AgentStatusFace: View {
    @ObservedObject var session: AgentSession
    let style: AgentStatus.Style
    @ObservedObject var prefs: Preferences
    @Environment(\.greys) private var greys
    @State private var hovering = false

    var body: some View {
        if session.consent.state == .allowed {
            switch style {
            case .icon:
                Button { AgentControl.shared.stopSession(session) } label: {
                    Image(systemName: "stop.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                        .background(ClickSpot { [session] in session.stopButton = $0 })
                }
                .buttonStyle(.plain)
                .shortcutHelp("\(AgentWords.short(session)). Click to stop it.", "file.stopAgent")
            case .row: card
            case .door: pill
            }
        }
    }

    /// Working: the accent colour; quiet, muted.
    private var mark: some View {
        Image(systemName: "cursorarrow.rays")
            .foregroundStyle(session.busy ? Color.accentColor : Palette.muted)
    }

    private var stop: some View {
        CardButton(title: "Stop", act: { [session] in AgentControl.shared.stopSession(session) }) {
            ClickSpot { [session] in session.stopButton = $0 }
        }
        .shortcutHelp("Disconnect it. Its tabs stay where they are.", "file.stopAgent")
    }

    /// Let in without asking: always said, said out loud for a few seconds.
    private var earlier: some View {
        Text("Allowed earlier")
            .font(.system(size: 10, weight: session.justAdmitted ? .medium : .regular))
            .foregroundStyle(session.justAdmitted ? Palette.ink : Palette.muted.opacity(0.8))
            .lineLimit(1)
    }

    /// The column's: its name alone, short enough for the narrowest column.
    private var card: some View {
        HStack(spacing: 8) {
            // The icon goes first when the column is too narrow for both:
            // the name is what must be read whole. Narrower still, as the
            // column goes down to Metrics.sideMin, the icon stands for it
            // alone rather than a cut name; the name is in the card's help.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    mark.font(.system(size: 12))
                    words
                }
                words
                mark.font(.system(size: 12))
            }
            Spacer(minLength: 0)
            stop
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: AgentStatus.cardHeight(row: prefs.sideRow, auto: session.auto))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(hovering ? greys.hover : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onHover { hovering = $0 }
        .help(AgentWords.short(session) + ". Stop disconnects it; its tabs stay.")
        .animation(Motion.quick, value: hovering)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(session.displayName)
                .truncationMode(.middle)
                .font(.system(size: prefs.sideTitle))
                .lineLimit(1)
                .foregroundStyle(hovering ? Palette.ink.opacity(0.7) : Palette.muted)
            if session.auto { earlier }
        }
    }

    /// The strip's: the update's pill, with Stop at its end.
    private var pill: some View {
        HStack(spacing: 4) {
            mark.font(.system(size: 10, weight: .medium))
            Text(session.displayName)
                .truncationMode(.middle)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(hovering ? Palette.ink : Palette.ink.opacity(0.75))
            if session.auto {
                Text("·").font(.system(size: 11)).foregroundStyle(Palette.muted)
                earlier
            }
            stop.padding(.leading, 2)
        }
        .padding(.leading, 8)
        .padding(.trailing, 2)
        .padding(.vertical, 2)
        .background(Palette.ground.opacity(hovering ? 1 : 0.6), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .contentShape(Capsule())
        .fixedSize()
        .onHover { hovering = $0 }
        .help(AgentWords.short(session) + ". Stop disconnects it; its tabs stay.")
        .animation(Motion.quick, value: hovering)
    }
}

/// Subscribe only on agent tabs. After Stop the original hollow mark
/// remains, but the tab no longer belongs to a connected session.
struct AgentTabName: View {
    let tab: Tab
    let colour: Color
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        if let session = agents.owner(of: tab) {
            let name = session.displayName
            Text(name)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(colour)
                .frame(maxWidth: 76)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 2)
                .padding(.horizontal, 5)
                .background(colour.opacity(0.09), in: Capsule())
                // The name is its own word; the program is macOS's.
                .help("\(name)\n\(session.program)")
                .accessibilityLabel("Agent \(name)")
        }
    }
}

/// On the icon's corner of an agent's tab, the row's layout never changing
/// for it: while the agent works there, a small dot in the accent colour;
/// otherwise, for as long as the tab is open, a fainter hollow ring, so a
/// tab an agent opened is always told from yours. Each ringed with the row's
/// ground so it reads on any icon.
struct AgentMark: View {
    @ObservedObject var tab: Tab

    var body: some View {
        if tab.agentWorking {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 6, height: 6)
                .padding(1.5)
                .background(Circle().fill(Palette.ground))
                .offset(x: 3, y: 3)
                .allowsHitTesting(false)
                .help("A coding agent is working in this tab")
                .transition(.opacity)
        } else if tab.agent {
            Circle()
                .strokeBorder(Palette.muted, lineWidth: 1)
                .frame(width: 5.5, height: 5.5)
                .padding(1.5)
                .background(Circle().fill(Palette.ground))
                .offset(x: 3, y: 3)
                .allowsHitTesting(false)
                .help("Opened by a coding agent")
        }
    }
}

/// File › Stop Agent: there while one is connected, and stopping every
/// one when there are several; each card's or pill's Stop is for its own.
struct StopAgentMenuItem: View {
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        let allowed = agents.allowed
        Button(allowed.count > 1 ? "Stop All Agents" : "Stop \(allowed.first?.client ?? "Agent")") {
            AgentControl.shared.stopSession()
        }
        .shortcut("file.stopAgent")
        .disabled(allowed.isEmpty)
    }
}

/// What the line says.
enum AgentWords {
    @MainActor
    static func line(_ session: AgentSession) -> String {
        session.busy ? "\(session.displayName) is using Search" : "\(session.displayName), idle"
    }

    /// In the strip, where there is room for one short line.
    @MainActor
    static func short(_ session: AgentSession) -> String {
        session.auto ? "\(line(session)) · Allowed earlier, until it quits" : line(session)
    }
}

/// "Claude Code wants to use Search": Allow Once, Allow Until It Quits, or
/// Don't Allow. The same for every agent.
struct AgentQuestion: View {
    @ObservedObject var session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "cursorarrow.rays")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("“\(session.client)” wants to use Search")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Ticked only by a fresh click on it, as Allow is pressed.
            Toggle("Let it see my open tabs", isOn: Binding(
                get: { session.wantsTabs },
                set: { _ in AgentControl.shared.toggleTabs(event: NSApp.currentEvent) }))
                .toggleStyle(.checkbox)
                .background(ClickSpot { AgentControl.shared.tabsBox = $0 })
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink)
                .padding(.leading, 23)
            Text(AgentQuestion.choices(keep: session.process != nil))
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 23)
            // The two that allow on a line of their own: four don't fit on
            // one, and a no is never beside the longer yes.
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if session.process != nil {
                    Button { AgentControl.shared.answer(session, allow: true, keep: true, event: NSApp.currentEvent) } label: {
                        Text("Allow Until It Quits")
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                            .contentShape(Capsule())
                            .background(ClickSpot { AgentControl.shared.keepButton = $0 })
                    }
                    .help("Covers the program that started it, as it is running now\(session.program.isEmpty ? "" : " (\(session.program))"): "
                        + "whatever that program starts and calls “\(session.client)” is let in. Opened again, it is asked again.")
                }
                Button { AgentControl.shared.answer(session, allow: true, event: NSApp.currentEvent) } label: {
                    Text("Allow Once")
                        .foregroundStyle(Palette.ground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Palette.ink, in: Capsule())
                        .background(ClickSpot { AgentControl.shared.allowButton = $0 })
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.ink)
            .buttonStyle(.plain)
            HStack(spacing: 12) {
                Spacer(minLength: 8)
                // This one and every agent waiting its turn, and nobody new
                // for a few seconds: always there, for a client that asks
                // again each time it is told no.
                Button { AgentControl.shared.answer(session, allow: false, all: true, event: NSApp.currentEvent) } label: {
                    Text("Don't Allow All")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .background(ClickSpot { AgentControl.shared.refuseAllButton = $0 })
                }
                .help("Refuse this agent and every one waiting to ask, and take no new ones for a few seconds.")
                Button { AgentControl.shared.answer(session, allow: false, event: NSApp.currentEvent) } label: {
                    Text("Don't Allow")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .background(ClickSpot { AgentControl.shared.refuseButton = $0 })
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.ink)
            .buttonStyle(.plain)
        }
        .frame(maxWidth: 420, alignment: .leading)
        .padding(16)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 6)
        .padding(.horizontal, 16)
    }

    /// What each yes means, said before either is pressed.
    static func choices(keep: Bool) -> String {
        "Allow Once: asked again next time, or after 5 idle minutes."
            + (keep ? " Allow Until It Quits: the program that started it can connect again under this name without asking, "
                + "in this profile and without your open tabs, until you press Stop, or it or Search quits." : "")
    }

    /// The name is the program's own word for itself; this is macOS's.
    private var detail: String { AgentQuestion.detail(program: session.program, askedFor: session.askedFor) }

    /// Where it will work, said either way: an agent that named no space or
    /// profile works in the window in front, and the question says so
    /// rather than saying nothing (#2147).
    static func detail(program: String, askedFor: String?) -> String {
        let from = program.isEmpty ? "" : "From \(program) on this Mac. "
        let place = askedFor.map { "It asked to work in \($0). " }
            ?? "It didn't say where to work, so it works in this window's space and profile. "
        return from + place + "It works in tabs of its own, until you press Stop. "
            + "It never sees passwords, card numbers, private tabs or Settings."
    }
}

/// An AppKit view the size of the control it sits behind, so a click can be
/// checked to have landed on that control (AgentRules.isClick). It takes no
/// clicks itself.
private struct ClickSpot: NSViewRepresentable {
    let made: (NSView) -> Void

    final class Spot: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> NSView {
        let view = Spot()
        made(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
