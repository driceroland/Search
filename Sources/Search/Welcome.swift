import SwiftUI

/// The first time. Four short pages over the window, in the app's own
/// language: what this is, what to bring over, how to hold it, and whether
/// links from other apps should come here — and a fifth, until an email has
/// been given once, offering the iPhone beta and news by email (OptIn.swift).
/// Nothing is asked twice, and every page can be skipped.
///
/// The first page also holds Sync with iCloud and Handoff, on for a new
/// install (SyncDefault.swift): there, before Skip or Continue, so nobody
/// leaves without having seen them. They take effect when the welcome is
/// left, however it is; nothing goes anywhere while it is up.
struct WelcomePanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences

    @State private var page = 0
    // Sync with iCloud and Handoff, as they will be once the welcome is
    // left (SyncDefault.starts).
    @State private var syncs = SyncDefault.startsNow().sync
    @State private var handsOff = SyncDefault.startsNow().handoff
    @State private var forward = true

    // Bringing things over. Nil until one is picked, which means the first:
    // finding them looks through each browser's folders, and as an initial
    // value that ran every time the panel was made, the first window's
    // included, for a page that isn't showing yet.
    @State private var source: ImportSource?
    @State private var wantsPasswords = true
    @State private var wantsHistory = true
    @State private var wantsBookmarks = true
    @State private var bringing = false
    @State private var brought: String?

    // The default browser.
    @State private var isDefault = Links.isDefault
    @State private var asked = false

    private var importsPasswords: Bool { (source ?? ImportSource.installed().first)?.importsPasswords ?? false }

    /// Read once: the email page stays to the end once it is there, for
    /// its thanks.
    @State private var offersEmail = OptIn.offered()
    /// For pictures: the page to open at, and the email page's state.
    var startPage = 0
    var optInStart: OptInForm.Phase = .idle
    var optInEmail = ""
    @State private var began = false

    /// Set Up Like Arc from the welcome: what it turned on, for its line
    /// and Undo. Nothing changes unless it is pressed.
    @State private var arcSaid: String?
    @ObservedObject private var likeArc = LikeArc.shared

    private var pages: Int { offersEmail ? 5 : 4 }

    /// What each kind brought, as it comes back: the line under its name
    /// and a tick, or what went wrong.
    @State private var got: [Kind: Got] = [:]
    /// The tips past the first few, folded until asked for.
    @State private var moreTips = false

    /// How many welcomes have been shown since launch, for a probe: none
    /// once it has been seen, since the panel, and everything here, is only
    /// made while it is up (App.swift's panels).
    nonisolated(unsafe) static var shown = 0

    var body: some View {
        ZStack {
            Palette.ground.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                // The mark stays put, the same size on every page, while
                // the page under it changes.
                Plate(size: 72)
                    .padding(.bottom, 24)
                    .accessibilityHidden(true)
                // In a short window, a page that doesn't fit scrolls, the
                // mark and the steps staying where they are.
                ViewThatFits(in: .vertical) {
                    shown
                    ScrollView(.vertical) { shown }
                }
                .id(page)
                .transition(Self.turn(forward: forward, reduced: Motion.reduced).transition)
                Spacer(minLength: 16)
                foot
            }
            .padding(40)
        }
        .animation(pageMotion, value: page)
        .transition(.opacity)
        .onAppear {
            guard !began else { return }
            began = true
            Self.shown += 1
            page = min(startPage, pages - 1)
        }
    }

    private var shown: some View {
        ZStack {
            switch page {
            case 0: welcome
            case 1: bring
            case 2: hold
            case 3: links
            default: early
            }
        }
        .frame(maxWidth: 520)
    }

    /// From one page to the next: a short slide the way you're going, or
    /// with Reduce Motion a fade in place; nothing with Reduce animations.
    enum Turn: Equatable {
        case slide(CGFloat)
        case fade

        var transition: AnyTransition {
            switch self {
            case .fade: return .opacity
            case .slide(let x):
                return .asymmetric(insertion: .offset(x: x).combined(with: .opacity),
                                   removal: .offset(x: -x).combined(with: .opacity))
            }
        }
    }

    static func turn(forward: Bool, reduced: Bool) -> Turn {
        reduced ? .fade : .slide(forward ? 40 : -40)
    }

    private var pageMotion: Animation? {
        Motion.instant ? nil : Motion.reduced ? .easeOut(duration: 0.18) : Motion.glide
    }

    // MARK: - the pages

    private var welcome: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                Text("Search")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(Palette.ink)
                Text("A browser with nothing in the way. Four megabytes, the engine already in your Mac, and as little around the page as we could manage.")
                    .font(.system(size: 14.5))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 400)
            }
            devices
                .padding(.top, 10)
        }
    }

    /// Sync with iCloud and Handoff, in sight before anything starts.
    private var devices: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 14) {
                Choice("Sync with iCloud", "Open tabs, pins, spaces, bookmarks and a few settings, on your iPhone and other Macs. End-to-end encrypted, in your own iCloud.", on: $syncs, plain: true)
                Rule(inset: 0)
                Choice("Handoff", "The page in front shows up on your iPhone and iPad.", on: $handsOff, plain: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text("Nothing starts until you leave this welcome. Both are in Settings › General.")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.muted)
                .padding(.horizontal, 4)
        }
        .frame(maxWidth: 440)
    }

    private var bring: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Bring things over.", "Passwords go into your keychain, bookmarks into the menu, and history means the address field already knows where you go. Nothing in the other browser changes.")

            let sources = ImportSource.installed()
            let unreadable = Chromium.unreadable()
            if sources.isEmpty {
                if unreadable.isEmpty {
                    Text("No other browser found on this Mac — nothing to bring.")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    if sources.count > 1 {
                        Segmented(
                            options: sources.map { ($0, $0.name) },
                            // Another browser picked: its rows start from their
                            // switches, not with the last one's counts and ticks.
                            selection: Binding(get: { source ?? sources[0] }, set: { source = $0; got = [:]; brought = nil })
                        )
                        .disabled(bringing)
                    } else {
                        Text("From \(sources[0].name)")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.muted)
                    }
                    // What can come from it at all; spaces and open tabs
                    // are in the full sheet (File › Bring Things Over…).
                    Text("\((source ?? sources[0]).name) can bring: \((source ?? sources[0]).canBringLine.lowercased())")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.faint)
                    if !importsPasswords {
                        Text((source ?? sources[0]).passwordsInPasswordsApp
                             ? "\((source ?? sources[0]).name) keeps passwords in the Passwords app: export them there, then bring in the file below."
                             : "Passwords from \((source ?? sources[0]).name) aren't supported yet.")
                            .font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                    // Each kind on its own row: a switch until they're
                    // brought, then a ring while it comes, and its count and
                    // a tick once it has.
                    VStack(alignment: .leading, spacing: 12) {
                        if importsPasswords {
                            kind(.passwords, "Passwords", "macOS will ask once for that browser's keychain key", on: $wantsPasswords)
                            Rule(inset: 0)
                        }
                        kind(.bookmarks, "Bookmarks", "Folders and all, behind the bookmark button", on: $wantsBookmarks)
                        Rule(inset: 0)
                        kind(.history, "History", "The last few thousand places, for finishing addresses", on: $wantsHistory)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Palette.wash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Big(bringing ? "Bringing…" : "Bring them in", filled: true) { bringAll() }
                    .disabled(bringing || brought != nil || !((importsPasswords && wantsPasswords) || wantsHistory || wantsBookmarks))
                    .opacity(brought != nil ? 0.45 : 1)
            }

            if !unreadable.isEmpty {
                Text(unreadable.map(\.message).joined(separator: "\n"))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Safari, a browser on another Mac, one Search can't read: what
            // it exported, bookmarks, passwords or Safari's own ZIP.
            Pill("From a file another browser exported…") { browser.importFile() }
        }
    }

    /// One kind to bring over.
    enum Kind: CaseIterable { case passwords, bookmarks, history }

    /// What came back for one: its line ("214 passwords"), and whether it
    /// came at all.
    struct Got: Equatable {
        let line: String
        let ok: Bool
    }

    /// Where a kind's row stands.
    enum Row: Equatable {
        /// Before Bring them in: its switch.
        case choosing
        /// Wanted, and still on its way.
        case waiting
        case brought(String)
        case missed(String)
        /// Switched off when the rest were brought.
        case leftOut
    }

    static func row(wanted: Bool, bringing: Bool, finished: Bool, got: Got?) -> Row {
        if let got { return got.ok ? .brought(got.line) : .missed(got.line) }
        guard bringing || finished else { return .choosing }
        return wanted ? .waiting : .leftOut
    }

    private func kind(_ kind: Kind, _ title: String, _ detail: String, on: Binding<Bool>) -> some View {
        let row = Self.row(wanted: on.wrappedValue, bringing: bringing, finished: brought != nil, got: got[kind])
        let line: String
        switch row {
        case .brought(let said), .missed(let said): line = said
        default: line = detail
        }
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5)).foregroundStyle(Palette.ink)
                Text(line).font(.system(size: 11.5))
                    .foregroundStyle(row == .choosing ? Palette.faint : Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            switch row {
            case .choosing:
                Switch(on: on)
            case .leftOut:
                Switch(on: .constant(false)).allowsHitTesting(false)
            case .waiting:
                Ring(size: 12).frame(width: 18, height: 18)
            case .brought:
                Badge(sign: "checkmark", filled: true)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            case .missed:
                Badge(sign: "exclamationmark", filled: false)
                    .transition(.opacity)
            }
        }
        .opacity(row == .leftOut ? 0.45 : 1)
        .animation(Motion.settle, value: row)
    }

    private var hold: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Two ways to hold it.", "Titles down the side, or across the top. The grey slides to the tab you pick either way, and you can change your mind with ⇧⌘S.")
            HStack(spacing: 12) {
                Way(title: "Sidebar", sidebar: true, glyph: prefs.glyph, chosen: prefs.sidebar) {
                    withAnimation(Motion.glide) { prefs.sidebar = true }
                }
                Way(title: "Tab strip", sidebar: false, glyph: prefs.glyph, chosen: !prefs.sidebar) {
                    withAnimation(Motion.glide) { prefs.sidebar = false }
                }
            }
            HStack(spacing: 12) {
                Text("Tabs wear")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                Segmented(options: Glyph.allCases.map { ($0, $0.title) }, selection: $prefs.glyph)
            }
            arcCard
        }
    }

    /// Coming from Arc? One button for Arc's way (LikeArc), optional like
    /// everything here: Continue goes on without it.
    private var arcCard: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Coming from Arc?")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Palette.ink)
                Text(arcSaid ?? "Tabs on the left, spaces, pinned rows, and Arc's habits: tabs that close after 12 hours, peek, the floating video.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if arcSaid != nil, likeArc.undoable(prefs) {
                Big("Undo") {
                    withAnimation(Motion.glide) { likeArc.undo(prefs) }
                    arcSaid = nil
                }
            } else if prefs.looksLikeArc {
                Text(arcSaid == nil ? "Set up like Arc" : "")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.faint)
            } else {
                Big("Set Up Like Arc") {
                    arcSaid = LikeArc.said(withAnimation(Motion.glide) { likeArc.setUp(prefs) })
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .animation(Motion.settle, value: arcSaid)
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Links from other apps.", "A click in Mail, in Slack, in a PDF — macOS sends it to whichever browser is the default. It can be this one.")
            // The ask in a card of its own, ticked once it's done.
            HStack(spacing: 12) {
                if isDefault {
                    Text("Search is the default browser")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: 8)
                    Badge(sign: "checkmark", filled: true)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    Big("Make Search the default", filled: true) {
                        asked = true
                        Links.becomeDefault { _ in isDefault = Links.isDefault }
                    }
                    if asked {
                        Text("macOS asks in its own dialog")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.faint)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 58)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .animation(Motion.settle, value: isDefault)

            // Every tip, the first few in sight and the rest a press away.
            let tips = Self.tips(translator: PageTranslator.available, ai: AI.shipped)
            VStack(alignment: .leading, spacing: 8) {
                Text("A few things worth knowing")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.faint)
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .padding(.top, 6)
                ForEach(Array((moreTips ? tips : Array(tips.prefix(Self.tipsInSight))).enumerated()), id: \.offset) { _, tip in
                    Key(tip.keys, tip.what)
                        .transition(.opacity)
                }
                if !moreTips, tips.count > Self.tipsInSight {
                    Button {
                        withAnimation(Motion.settle) { moreTips = true }
                    } label: {
                        HStack(spacing: 4) {
                            Text("\(tips.count - Self.tipsInSight) more")
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.muted)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }
        }
    }

    /// One tip: the keys, and what they do.
    struct Tip: Equatable {
        let keys: String
        let what: String
    }

    /// How many tips show before "more".
    static let tipsInSight = 6

    /// Every tip, in the order they're shown.
    static func tips(translator: Bool, ai: Bool) -> [Tip] {
        var tips = [
            Tip(keys: "⌘T", what: "A new tab. Type a place, or words to search."),
            Tip(keys: "⌘K", what: "Every open tab, by name."),
            Tip(keys: "⌘,", what: "Settings, including passwords and updates. ⌘F there finds any setting."),
            Tip(keys: "⌃1", what: "Spaces: separate tabs and sign-ins. Turn them on in Settings › Spaces & Pins, or Set Up Like Arc there."),
            Tip(keys: "⌥⌘N", what: "Split a page in two, ⌥-click a tab to put it beside the page, or drag a tab onto a page; ⌃⌘← and ⌃⌘→ go from one page to the other, and ⌥⌘N again puts them apart."),
            Tip(keys: "⌘O", what: "Links from other apps open in a small window; ⌘O keeps one as a tab. Settings › Browsing."),
            Tip(keys: "⌘L", what: "Suggestions from your search engine as you type — off until you turn them on in Settings › Browsing."),
            Tip(keys: "⌘", what: "Held, it can show each tab's number for ⌘1–9. Settings › Tabs."),
            Tip(keys: "⌘,", what: "A painted wall behind the blank tab, if you want one — Settings › Themes. Off until you choose."),
            Tip(keys: "⌘1", what: "Pressed again on its pin, back to where you were."),
            Tip(keys: "⇧⌘P", what: "Float a video in Search's window, or in macOS's picture in picture. Settings › Browsing."),
            Tip(keys: "⌃-click", what: "Claude or ChatGPT in a side panel beside the page: right-click a tab › Open in Side Panel, or View › Side Panel."),
            Tip(keys: "⌘Q", what: "Search can ask before it quits. Settings › General."),
            Tip(keys: "⌘,", what: "Your Apple passwords, under the sign-in field — Settings › Passwords."),
        ]
        if translator {
            tips.append(Tip(keys: "⌃-click", what: "Translate a page into your language, on this Mac — nothing is sent anywhere. Right-click the page › Translate Page."))
        }
        if ai {
            tips.append(Tip(keys: "⌘,", what: "AI summaries and questions about a page — off until you turn it on in Settings › AI."))
        }
        return tips
    }

    /// Light, and skippable like every page: Start browsing goes on
    /// without it (OptIn.swift).
    private var early: some View {
        OptInWelcomePage(start: optInStart, startEmail: optInEmail) { url in
            finish()
            _ = browser.open(url, foreground: true)
        }
    }

    // MARK: - the bottom edge

    private var foot: some View {
        HStack(spacing: 14) {
            steps
            Spacer()
            if page > 0 {
                Button("Back") { forward = false; page -= 1 }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
            }
            if page < pages - 1 {
                Button("Skip") { finish() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
            }
            Big(page < pages - 1 ? "Continue" : "Start browsing", filled: true) {
                if page < pages - 1 { forward = true; page += 1 } else { finish() }
            }
            .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: 520)
    }

    /// The steps along the bottom: one done is a small chip with its sign,
    /// joined to the next; the one you're on, a short bar; one ahead, a dot.
    private var steps: some View {
        HStack(spacing: 4) {
            ForEach(0..<pages, id: \.self) { i in
                let stop = Self.stop(i, at: page)
                if i > 0 {
                    Capsule()
                        .fill(stop == .ahead ? Color.clear : Palette.ink)
                        .frame(width: 8, height: 1.5)
                }
                switch stop {
                case .done:
                    Badge(sign: Self.signs[min(i, Self.signs.count - 1)], filled: true)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                case .here:
                    Capsule().fill(Palette.ink).frame(width: 16, height: 5)
                case .ahead:
                    Circle().fill(Palette.faint.opacity(0.6)).frame(width: 6, height: 6)
                }
            }
        }
        .frame(height: 18)
        .animation(Motion.settle, value: page)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(page + 1) of \(pages)")
    }

    enum Stop: Equatable { case done, here, ahead }

    static func stop(_ i: Int, at page: Int) -> Stop {
        i < page ? .done : i == page ? .here : .ahead
    }

    /// Each page's sign, for its chip once it's done.
    static let signs = ["icloud", "square.and.arrow.down", "sidebar.left", "link", "envelope"]

    // MARK: - doing

    private func bringAll() {
        guard let source = source ?? ImportSource.installed().first else { return }
        // The profile used most recently, without asking: the sheet in
        // Settings › Passwords is where another is chosen.
        let profile = source.usual
        bringing = true
        got = [:]
        var lines: [String] = []
        let group = DispatchGroup()
        // Each row ticks as its own kind comes back, not all at the end.
        func said(_ kind: Kind, _ line: String, ok: Bool = true) {
            lines.append(line)
            withAnimation(Motion.settle) { got[kind] = Got(line: line, ok: ok) }
        }
        if wantsPasswords && source.importsPasswords {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let outcome = Result { try source.read(profile: profile) }
                DispatchQueue.main.async {
                    switch outcome {
                    case .success(let found):
                        let kept = browser.keep(found)
                        ImportRecords.note(source.name, passwords: kept)
                        said(.passwords, "\(kept) passwords" + (found.undecrypted > 0 ? " (\(found.undecrypted) couldn't be decrypted)" : ""))
                    case .failure(Chromium.Trouble.noPassphrase):
                        said(.passwords, "passwords: macOS didn't hand over the key — allow it and try again", ok: false)
                    case .failure(Mozilla.Trouble.primaryPassword):
                        said(.passwords, "passwords: \(source.name) has a primary password — export them from it and bring in the CSV", ok: false)
                    case .failure:
                        said(.passwords, "passwords: nothing readable", ok: false)
                    }
                    group.leave()
                }
            }
        }
        if wantsBookmarks {
            said(.bookmarks, "\(browser.takeBookmarks(from: source, profile: profile).added) bookmarks")
        }
        if wantsHistory {
            group.enter()
            browser.takePlaces(from: source, profile: profile) { count in
                said(.history, "\(count) places")
                group.leave()
            }
        }
        group.notify(queue: .main) {
            bringing = false
            brought = lines.joined(separator: " · ")
            browser.relist()
        }
    }

    private func finish() {
        SyncDefault.welcomeLeft(sync: syncs, handoff: handsOff, prefs: prefs, icloud: ICloudSync.shared)
        prefs.welcomed = true
        withAnimation(Motion.settle) { browser.welcoming = false }
    }

    private func heading(_ title: String, _ line: String) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(Palette.ink)
            Text(line)
                .font(.system(size: 14))
                .foregroundStyle(Palette.muted)
                .lineSpacing(2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 440)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - pieces

    /// The mark alone, at whatever height the page wants — no plate behind
    /// it, the same as everywhere else it's drawn.
    private struct Plate: View {
        let size: CGFloat
        var body: some View {
            Logomark()
                .fill(Palette.ink, style: FillStyle(eoFill: true))
                .aspectRatio(Logomark.canvas.width / Logomark.canvas.height, contentMode: .fit)
                .frame(height: size * 0.56)
        }
    }

    /// A small round sign: a tick when something is done, a chip in the
    /// steps along the bottom.
    private struct Badge: View {
        let sign: String
        let filled: Bool
        var body: some View {
            Image(systemName: sign)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(filled ? Palette.ground : Palette.muted)
                .frame(width: 18, height: 18)
                .background(filled ? Palette.ink : Palette.wash, in: Circle())
        }
    }

    private struct Big: View {
        let title: String
        var filled = false
        let act: () -> Void
        @State private var hovering = false

        init(_ title: String, filled: Bool = false, act: @escaping () -> Void) {
            self.title = title
            self.filled = filled
            self.act = act
        }

        var body: some View {
            Button(action: act) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(filled ? Palette.ground : Palette.ink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(filled ? Palette.ink : (hovering ? Palette.hover : Palette.wash), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
        }
    }

    private struct Choice: View {
        let title: String
        let detail: String
        @Binding var on: Bool
        /// The line under in the darker grey, for one that must be read.
        var plain = false

        init(_ title: String, _ detail: String, on: Binding<Bool>, plain: Bool = false) {
            self.title = title
            self.detail = detail
            _on = on
            self.plain = plain
        }

        var body: some View {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13.5)).foregroundStyle(Palette.ink)
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(plain ? Palette.muted : Palette.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Switch(on: $on)
            }
        }
    }

    /// One of the two ways, as a small drawing of the window.
    private struct Way: View {
        let title: String
        let sidebar: Bool
        let glyph: Glyph
        let chosen: Bool
        let pick: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: pick) {
                VStack(alignment: .leading, spacing: 10) {
                    // The window, in the frame's grey, with the page a
                    // card inside it as Search draws one.
                    Group {
                        if sidebar {
                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 6) {
                                    lights.padding(.bottom, 4)
                                    ForEach(0..<4, id: \.self) { i in
                                        HStack(spacing: 4) {
                                            Wear(glyph: glyph, tab: i)
                                            RoundedRectangle(cornerRadius: 3).fill(i == 0 ? Palette.ground : Palette.hover).frame(height: 9)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .frame(width: 80)
                                page
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 4) {
                                    lights.padding(.trailing, 6)
                                    ForEach(0..<4, id: \.self) { i in
                                        HStack(spacing: 4) {
                                            Wear(glyph: glyph, tab: i)
                                            RoundedRectangle(cornerRadius: 3).fill(i == 0 ? Palette.ground : Palette.hover).frame(width: 22, height: 9)
                                        }
                                        .padding(.trailing, 3)
                                    }
                                }
                                page
                            }
                        }
                    }
                    .padding(8)
                    .frame(height: 150)
                    .background(Palette.frame, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                    HStack {
                        Text(title)
                            .font(.system(size: 13, weight: chosen ? .medium : .regular))
                            .foregroundStyle(chosen ? Palette.ink : Palette.muted)
                        Spacer()
                        if chosen {
                            Badge(sign: "checkmark", filled: true)
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        } else {
                            Circle().strokeBorder(Palette.faint, lineWidth: 1.5).frame(width: 18, height: 18)
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(chosen ? Palette.ground : (hovering ? Palette.hover : .clear))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(chosen ? Palette.ink : Palette.hairline, lineWidth: chosen ? 1.5 : 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
            .animation(Motion.settle, value: chosen)
        }

        private var lights: some View {
            HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in Circle().fill(Palette.faint).frame(width: 5, height: 5) } }
        }

        private var page: some View {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Palette.ground)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        }
    }

    /// What a tab wears in the two small pictures, as Tabs wear has it: a
    /// letter in a faint square, as Mark draws one, or a patch of colour
    /// where a site's own icon would be. Seen before it is chosen: letters
    /// were taken for icons that hadn't loaded (#1271).
    private struct Wear: View {
        let glyph: Glyph
        let tab: Int

        private static let letters = ["G", "M", "Y", "W"]
        private static let tints: [NSColor] = [.systemRed, .systemBlue, .systemGreen, .systemOrange]

        var body: some View {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(glyph == .icons ? Color(nsColor: Wear.tints[tab]).opacity(0.7) : Palette.ink.opacity(0.06))
                .frame(width: 11, height: 11)
                .overlay {
                    if glyph == .letters {
                        Text(Wear.letters[tab])
                            .font(.system(size: 6.5, weight: .medium))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .animation(Motion.quick, value: glyph)
        }
    }

    private struct Key: View {
        let keys: String
        let what: String
        init(_ keys: String, _ what: String) { self.keys = keys; self.what = what }
        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // A key cap: raised a little off the page.
                Text(keys)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .frame(minWidth: 34)
                    .background(Palette.ground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.07), radius: 0, y: 1)
                    .frame(width: 64, alignment: .leading)
                Text(what).font(.system(size: 13)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
