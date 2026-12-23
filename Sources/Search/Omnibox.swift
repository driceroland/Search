import SwiftUI
import AppKit

/// What is typed in a window's field and what answers it (`Browser.typing`):
/// the field and its list watch it, and nothing else has to.
@MainActor
final class FieldState: ObservableObject {
    @Published var typed = ""
    @Published var offers: [Suggestion] = []
    @Published var ending: String?
    @Published var picked: Int?
    /// The row was picked by what was typed (Arc-style tab popup), not by
    /// the arrow keys: Return takes it, and the field keeps what was typed.
    @Published var pickedByTyping = false
    @Published var siteOffer: SearchSite?
}

/// One field, in the middle, and the few places it thinks you mean. It takes
/// addresses and only addresses: type something that isn't a place and it
/// shivers and says so, rather than quietly handing your keystrokes to a
/// search engine.
struct Omnibox: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var typing: FieldState
    @ObservedObject private var prefs: Preferences
    /// Raised over a page by ⌘L, rather than standing on an empty tab.
    let over: Bool

    /// The field's own height — the 22 of text and 14 of air above and below it
    /// that `field` lays out — so the list can sit below it without being
    /// stacked with it.
    private static let fieldHeight: CGFloat = 22 + 14 * 2
    private static let centrePadding: CGFloat = 60

    @State private var shake: CGFloat = 0
    @State private var refused = false
    @State private var wideInitialHeight: CGFloat?

    /// Sized to a pane of a split rather than to the window.
    var fitted = false
    /// The page whose pane this field stands on, with Split View on.
    var tab: Tab.ID?
    /// Only the list, as wide as this, for the address line's field
    /// (AddressLine.swift), which stands where the line is.
    var listOnly: CGFloat?

    /// Centred on the window and nearer its top, as Spotlight's, for
    /// Settings › The field in the middle of the window (idea 753).
    var high = false
    var wideAnchor: CGRect?

    /// The page's card corners, for the cover over a pane (see CardClip):
    /// cut to them, as the page under it is, not square over them. Nought
    /// for a cover over more than a card (the whole window's field).
    var corner: CGFloat = 0
    var squareTop = false
    @Environment(\.blankPreview) private var preview

    init(browser: Browser, over: Bool, fitted: Bool = false, tab: Tab.ID? = nil, listOnly: CGFloat? = nil, high: Bool = false,
         corner: CGFloat = 0, squareTop: Bool = false, wideAnchor: CGRect? = nil) {
        self.high = high
        self.wideAnchor = wideAnchor
        self.corner = corner
        self.squareTop = squareTop
        self.browser = browser
        self.typing = browser.typing
        self.prefs = browser.prefs
        self.over = over
        self.fitted = fitted
        self.tab = tab
        self.listOnly = listOnly
    }

    private var showsList: Bool {
        !preview && (!browser.offers.isEmpty || browser.siteOffer != nil || browser.switcherNote != nil)
    }

    var body: some View {
        let tuning = !over && listOnly == nil ? Self.themedTuning(prefs, high: high) : nil
        Group {
            if let width = listOnly {
                if browser.fieldShowing, showsList {
                    list.frame(width: width)
                }
            } else if prefs.wideCommandField && over && !preview {
                GeometryReader { geometry in
                    if browser.fieldShowing, !browser.editingInline, high || !browser.fieldOnWindow {
                        let origin = geometry.frame(in: .global).origin
                        wideContent(in: geometry.size, anchor: wideAnchor?.offsetBy(dx: -origin.x, dy: -origin.y))
                    }
                }
            } else if fitted || high || tuning != nil {
                GeometryReader { geometry in
                    let layout = Self.fieldLayout(in: geometry.size, tuning: tuning, high: high)
                    content(width: layout.width, top: layout.top, scale: layout.scale)
                }
            } else {
                content(width: Metrics.fieldWidth)
            }
        }
        .allowsHitTesting(browser.fieldShowing)
    }

    static func themedTuning(_ prefs: Preferences, high: Bool) -> HomeTuning? {
        !high && HomeBackground.behind(prefs) ? prefs.homeTuning : nil
    }

    /// The field and the bottom edge the grid and tiles hang from.
    static func fieldLayout(in page: CGSize, tuning: HomeTuning?, high: Bool = false)
    -> (width: CGFloat, top: CGFloat?, bottom: CGFloat, scale: CGFloat) {
        let scale = tuning?.fieldSize.scale ?? 1
        let height = fieldHeight * scale
        let top = high || tuning?.fieldPosition == .upper ? page.height * 0.24 : nil
        let bottom = top.map { $0 + height } ?? (page.height - centrePadding + height) / 2
        return (width(in: page.width, scale: scale), top, bottom, scale)
    }

    /// The field's width in room that wide: its usual width, or the room
    /// less a margin on either side when that is narrower.
    static func width(in room: CGFloat, scale: CGFloat = 1) -> CGFloat {
        min(Metrics.fieldWidth * scale, max(0, room - 28))
    }

    /// Centred on a window that wide, the field and its list stand clear of
    /// a column that wide at the window's side, with a margin (#2254).
    static func clearsColumn(window: CGFloat, column: CGFloat) -> Bool {
        guard column > 0 else { return true }
        return (window - width(in: window)) / 2 >= column + 14
    }

    /// `top`: the field that far down from the top, rather than a little
    /// above the middle.
    private func content(width: CGFloat, top: CGFloat? = nil, scale: CGFloat = 1) -> some View {
        ZStack(alignment: top == nil ? .center : .top) {
            // Keep the container mounted: only the field scales, while the
            // page's cover fades without pulling its edges into view. Not
            // while the address line has the field (AddressLine.swift), nor
            // over a pane while the window has it (Settings › The field in
            // the middle of the window): the pane's, made a moment after the
            // window's, took the keys and went, leaving them to nothing, so
            // ⌘T's and ⌘L's field had no caret (idea 1033).
            if preview || (browser.fieldShowing && !browser.editingInline && (high || !browser.fieldOnWindow)) {
                if over {
                    // Reset the cursor over the dimmed cover and floating tiles
                    // when leaving the address field (#2039).
                    CursorGround()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea(.all, edges: fitted ? [] : .all)
                    // The page is still there, just out of the way.
                    // Or out of sight, for whoever asked (Settings › Hide
                    // the page behind the field).
                    Metrics.cardOutline(corner, squareTop: squareTop)
                        .fill(Palette.ground.opacity(browser.prefs.fieldHidesPage ? 1 : 0.74))
                        // The whole pane still puts the field away: the
                        // page's view, cut round only to the eye, would take
                        // a click in its corners.
                        .contentShape(Rectangle())
                        .ignoresSafeArea(.all, edges: fitted ? [] : .all)
                        .onTapGesture { browser.dismiss() }
                        .transition(.opacity)
                }

                let showsTiles = over && HomeTiles.showing(browser)

                field(scale: scale)
                    .frame(width: width)
                // The list hangs below the field rather than stacking with it,
                // so a list that grows never lifts the field out from under
                // what is being typed. In ⌘T's floating field, site chips sit
                // underneath the list (or directly under the field when the
                // list is empty) so typing never shifts the list up (#1951).
                .overlay(alignment: .top) {
                    // Present or gone, not always-on-and-hidden: the list keeps
                    // the appear and disappear it had, and the overlay is what
                    // keeps that from moving the field.
                    if showsList || showsTiles {
                        VStack(spacing: 12) {
                            if showsList {
                                list
                                    .frame(width: width)
                            }
                            if showsTiles {
                                HomeTiles(browser: browser, floating: true, floatingWidth: width)
                                    .transition(.opacity)
                            }
                        }
                        .offset(y: Self.fieldHeight * scale + (showsList ? 8 : 12))
                    }
                }
                // Lifted a little above centre: dead centre reads as low,
                // because the strip at the top isn't part of what the eye is
                // measuring.
                .padding(.bottom, top == nil ? Self.centrePadding : 0)
                .padding(.top, top ?? 0)
                .transition(.scale(scale: 0.97).combined(with: .opacity))
                // The list's arrival and its leaving are animated from here,
                // briefly: nothing that changes the suggestions does it inside
                // an animation of its own. Its rows follow what was typed or
                // pasted at once — sliding into place on a spring between
                // keystrokes, they trailed behind the field.
                .animation(Motion.quick, value: showsList)
                .animation(Motion.quick, value: showsTiles)
                .animation(Motion.settle, value: refused)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: top == nil || high ? .center : .top)
    }

    static let wideFieldWidth: CGFloat = 760
    static let wideRowHeight: CGFloat = 44

    /// A single card, sized to its room. The list may grow until it reaches
    /// the window edge; the address field itself never shifts during typing.
    static func wideLayout(in size: CGSize, initialHeight: CGFloat, resultsHeight: CGFloat, anchor: CGRect? = nil)
    -> (width: CGFloat, x: CGFloat, top: CGFloat, results: CGFloat) {
        // With the column in sight, a click on its address can grow rightwards from the line.
        // Fall back to the centred card if the anchor is stale or doesn't
        // leave enough room for an address and its suggestions.
        let usable = anchor.flatMap { box in
            box.width > 0 && box.minX >= 0 && box.minY >= 0
                && size.width - box.minX - 14 >= 280
                && size.height - box.minY >= fieldHeight + 60 ? box : nil
        }
        let width = min(wideFieldWidth, max(0, size.width - (usable?.minX ?? 14) - 14))
        let x = usable?.minX ?? (size.width - width) / 2
        let top = usable?.minY ?? max(14, min((size.height - initialHeight) / 2, size.height - fieldHeight - 14))
        let room = max(0, size.height - top - fieldHeight - 15)
        return (width, x, top, min(resultsHeight, room))
    }

    struct WideOfferID: Hashable {
        let suggestion: String
        let repeatedAt: Int?
    }

    struct WideOffer: Identifiable {
        let index: Int
        let offer: Suggestion
        let id: WideOfferID
    }

    static func wideOffers(_ suggestions: [Suggestion]) -> [WideOffer] {
        var seen = Set<String>()
        return suggestions.enumerated().map { index, offer in
            // The scroll view must not confuse two rows if they happen to
            // share a suggestion's id. Otherwise keep its stable identity.
            let repeated = !seen.insert(offer.id).inserted
            return WideOffer(index: index, offer: offer,
                             id: WideOfferID(suggestion: offer.id, repeatedAt: repeated ? index : nil))
        }
    }

    private func wideContent(in size: CGSize, anchor: CGRect?) -> some View {
        let offers = Self.wideOffers(browser.offers)
        let tiles = HomeTiles.showing(browser)
        let rows = browser.offers.count + (browser.siteOffer == nil ? 0 : 1) + (browser.switcherNote == nil ? 0 : 1)
        let resultsHeight = CGFloat(rows) * Self.wideRowHeight + (rows > 0 ? 12 : 0) + (tiles ? 88 : 0)
        let initialHeight = wideInitialHeight ?? (Self.fieldHeight + resultsHeight + (resultsHeight > 0 ? 1 : 0))
        let layout = Self.wideLayout(in: size, initialHeight: initialHeight, resultsHeight: resultsHeight, anchor: anchor)
        return ZStack(alignment: .topLeading) {
            CursorGround()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(.all, edges: fitted ? [] : .all)
            Metrics.cardOutline(corner, squareTop: squareTop)
                .fill(Palette.ground.opacity(prefs.fieldHidesPage ? 1 : 0.74))
                .contentShape(Rectangle())
                .onTapGesture { browser.dismiss() }
            VStack(spacing: 0) {
                field(scale: 1, unified: true)
                if showsList || tiles {
                    Divider()
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 0) {
                                if showsList { offerRows(roomy: true, wideOffers: offers).padding(6) }
                                if tiles {
                                    HomeTiles(browser: browser, floating: true, floatingWidth: layout.width)
                                        .padding(.bottom, 8)
                                }
                            }
                        }
                        .frame(height: layout.results)
                        .onChange(of: browser.picked) { _, selected in
                            if let selected, offers.indices.contains(selected) {
                                proxy.scrollTo(offers[selected].id)
                            }
                        }
                        .onChange(of: browser.offers) { _, _ in
                            if let picked = browser.picked, offers.indices.contains(picked) {
                                proxy.scrollTo(offers[picked].id)
                            }
                        }
                    }
                }
            }
            .frame(width: layout.width)
            .background { PanelGround(glassy: browser.glassy, style: prefs.glassStyle, cornerRadius: 14) }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(refused ? Color.red.opacity(0.35) : Palette.hairline, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.08), radius: 24, y: 8)
            .offset(x: layout.x, y: layout.top)
            .onAppear { wideInitialHeight = initialHeight }
            .onChange(of: browser.fieldMode) { _, _ in
                wideInitialHeight = Self.fieldHeight + resultsHeight + (resultsHeight > 0 ? 1 : 0)
            }
            .onDisappear { wideInitialHeight = nil }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func field(scale: CGFloat, unified: Bool = false) -> some View {
        let clarity = over ? 0 : Self.themedTuning(prefs, high: high)?.fieldClarity ?? 0
        let size = AddressField.defaultSize * scale
        return HStack(spacing: 8) {
            if preview {
                // No AppKit field until activation: even a disabled field
                // can ask the window for first responder on appearance.
                Text(AddressField.blankPlaceholder(size: size))
                    .lineLimit(1)
                    .padding(.leading, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                if let site = browser.siteChip {
                    SiteChip(site: site)
                        .transition(.scale(scale: 0.9, anchor: .leading).combined(with: .opacity))
                }
                AddressField(browser: browser, tab: tab, size: size)
            }
        }
            .animation(Motion.quick, value: browser.siteChip)
            .frame(height: 22 * scale)
            .padding(.horizontal, 22 * scale)
            .padding(.vertical, 14 * scale)
            .background {
                if !unified { ZStack {
                    // A slow, almost invisible breath under the field. It is
                    // the only thing on an empty tab, and a thing that never
                    // moves at all reads as a picture of an app rather than
                    // an app. Not over a theme (Settings › Themes): the wall
                    // moves the eye already, and the ink's haze lay over a
                    // picture as a white or dark smudge (idea 952).
                    UnlessThemed(over: over) { Breath() }

                    // Settings › Themes › Transparency: never past 70%, so
                    // what is typed on it still reads over any picture.
                    PanelGround(glassy: browser.glassy, style: browser.prefs.glassStyle, cornerRadius: 14 * scale)
                        .opacity(1 - clarity * 0.7)
                } }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                    .strokeBorder(
                        refused ? Color.red.opacity(0.35) : Palette.hairline,
                        lineWidth: 1
                    )
                    .opacity(unified ? 0 : 1)
                    .allowsHitTesting(false)
            )
            // Under a see-through field the shadow would show through as a smudge.
            .shadow(color: .black.opacity(unified ? 0 : 0.06 * (1 - clarity)), radius: 24, y: 8)
            .animation(Motion.settle, value: clarity)
            .modifier(Shake(travel: shake))
            .onAppear {
                shake = 0
                refused = false
            }
            .onChange(of: browser.refusals) { _, _ in
                shake = 0
                refused = true
                withAnimation(.easeOut(duration: 0.5)) { shake = 1 }
            }
            .onChange(of: browser.typed) { _, _ in
                withAnimation(Motion.quick) { refused = false }
            }
    }

    /// What it thinks you mean. Places you have been come with their titles;
    /// the handful of well-known addresses it starts life knowing come without
    /// the weight of one.
    ///
    /// It lives below the field, in an overlay, so arriving or leaving never
    /// moves the field — and the transition that carried it in and out before
    /// is kept, only anchored to its own top edge.
    private func offerRows(roomy: Bool = false, wideOffers: [WideOffer] = []) -> some View {
        VStack(spacing: 0) {
            if let site = browser.siteOffer {
                SiteOfferRow(site: site)
                    .frame(height: roomy ? Self.wideRowHeight : nil)
                    .contentShape(Rectangle())
                    .onTapGesture { _ = browser.lockSiteOffer() }
            }
            if roomy {
                ForEach(wideOffers) { row in
                    offerRow(row.offer, index: row.index, roomy: true)
                        .id(row.id)
                }
            } else {
                ForEach(Array(browser.offers.enumerated()), id: \.element.id) { index, offer in
                    offerRow(offer, index: index, roomy: false)
                }
            }
            if let note = browser.switcherNote {
                Text(note)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(height: roomy ? Self.wideRowHeight : nil)
            }
        }
    }

    private func offerRow(_ offer: Suggestion, index: Int, roomy: Bool) -> some View {
        Row(offer: offer, picked: browser.picked == index, roomy: roomy)
            .contentShape(Rectangle())
            .onTapGesture { browser.take(offer) }
    }

    private var list: some View {
        offerRows()
        .padding(6)
        .background { PanelGround(glassy: browser.glassy, style: browser.prefs.glassStyle, cornerRadius: 14) }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.07), radius: 20, y: 6)
        .transition(.scale(scale: 0.98, anchor: .top).combined(with: .opacity))
    }

    /// One row of a list of places, here and under the field in the tab.
    struct Row: View {
        let offer: Suggestion
        /// Where the arrow keys have walked to. The pointer gets its own,
        /// quieter mark, and changes nothing but the look of the row.
        let picked: Bool
        var roomy = false

        @State private var hovering = false

        var body: some View {
            HStack(spacing: 10) {
                // Every row has the same column before its words, so the
                // words line up whatever stands in it.
                Group {
                    switch offer.kind {
                    case .search, .suggested:
                        // The icon of where the words go, when this Mac already
                        // has it: what you typed and what the engine suggests
                        // are both searches sent there, and wear the same mark.
                        // Nothing is fetched for one that isn't known; the
                        // glass is what every search row wears until then.
                        if let icon = Favicons.shared.cached(for: offer.url) {
                            Mark(icon: icon, letter: "", size: 14)
                        } else {
                            symbol("magnifyingglass")
                        }
                    case .command(.openBlankTab):
                        symbol("return")
                    case .command(.extensionButton):
                        symbol("puzzlepiece.extension")
                    case .command:
                        symbol("command")
                    case .searched:
                        // Words you searched this site for before: yours, not
                        // the site's, so a mark of their own.
                        symbol("clock.arrow.circlepath")
                    default:
                        // A place — open, kept or visited — wears its site's
                        // icon, as it does in History and the bookmarks bar:
                        // from what this Mac already keeps, nothing fetched
                        // while typing, and the site's letter until a visit
                        // brings one.
                        Mark(icon: Favicons.shared.cached(for: offer.url), letter: letter, size: 14)
                    }
                }
                .frame(width: 14, height: 14)
                let words = Row.words(for: offer)
                Text(words.lead)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .layoutPriority(1)

                if let after = words.after {
                    Text(after)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
                // A command's key, as Arc's Command Bar shows it.
                if case .command(let command) = offer.kind, let key = command.key {
                    Text(key)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                }
                if offer.kind == .bookmark {
                    // Kept by you, not only visited: the bookmark's mark,
                    // at the end now that the site's icon leads the row.
                    symbol("bookmark")
                } else if offer.kind == .elsewhere {
                    // Open on another device: iCloud Tabs' mark.
                    symbol("laptopcomputer.and.iphone")
                } else if offer.pinned {
                    symbol("pin")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(height: roomy ? Omnibox.wideRowHeight : nil)
            .background {
                if picked {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Palette.wash)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Palette.hover)
                }
            }
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }

        private func symbol(_ name: String) -> some View {
            Image(systemName: name)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.muted)
        }

        /// What the row says, in order: a page's title, then its address in
        /// grey, as an open tab's row already read (idea 1450). Led by the
        /// address, five Google Docs read as five docs.google.com/document/d/…
        /// with their names cut off after them. Without a title, or with one
        /// that is only its address, the address alone. The address loses
        /// the www, as in 1.0.4; the key keeps it, for completing and going
        /// there. Words, commands and other devices' tabs read as before.
        static func words(for offer: Suggestion) -> (lead: String, after: String?) {
            let address = offer.kind == .suggested || offer.kind == .searched ? offer.key : Address.withoutWWW(offer.key)
            let title = offer.title.trimmingCharacters(in: .whitespacesAndNewlines)
            switch offer.kind {
            case .visited, .bookmark, .known:
                let bare = address.hasSuffix("/") ? String(address.dropLast()) : address
                guard !title.isEmpty, title.lowercased() != bare.lowercased() else { return (address, nil) }
                return (title, address)
            default:
                return (address, title.isEmpty ? nil : offer.title)
            }
        }

        /// The site's first letter, as History's lines wear it: an open
        /// tab's row leads with its title, so the address is asked instead.
        private var letter: String {
            let host = offer.url.host().map(Address.withoutWWW) ?? ""
            return host.first.map { String($0).uppercased() } ?? "•"
        }
    }
}

/// A site's icon when this Mac has it, or a glass.
private struct SiteIcon: View {
    let site: SearchSite
    var body: some View {
        let host = site.host.split(separator: "/").first.map(String.init) ?? site.host
        // By where its search goes first, as the rows below it are, so the
        // chip and its rows wear one mark: Wikipedia's icon is kept under
        // en.wikipedia.org, not the wikipedia.org the site is named by.
        if let icon = Favicons.shared.cached(for: site.url(for: "x"))
            ?? Favicons.shared.cached(host) ?? Favicons.shared.cached("www." + host) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 14, height: 14)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        } else {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Palette.muted)
                .frame(width: 14, height: 14)
        }
    }
}

/// The site Tab put in the field: its icon and name, in the field's grey,
/// before what is typed.
private struct SiteChip: View {
    let site: SearchSite
    var body: some View {
        HStack(spacing: 6) {
            SiteIcon(site: site)
            Text(site.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Searching \(site.name)")
    }
}

/// "Search Reddit", first in the list, with the key that takes it.
private struct SiteOfferRow: View {
    let site: SearchSite
    @State private var hovering = false
    var body: some View {
        HStack(spacing: 10) {
            SiteIcon(site: site)
            Text("Search \(site.name)")
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text("Tab")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.muted)
                .padding(.horizontal, 6)
                .frame(height: 18)
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            if hovering { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.hover) }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Search \(site.name), press Tab")
    }
}

/// Its content only where no theme is behind the field: over a page (⌘L) or
/// on a plain blank tab. A view of its own, so only it watches the settings.
private struct UnlessThemed<Content: View>: View {
    let over: Bool
    @ViewBuilder let content: () -> Content
    @ObservedObject private var prefs = Shared.prefs

    var body: some View {
        if over || !themed { content() }
    }

    private var themed: Bool { HomeBackground.behind(prefs) }
}

/// Under a new tab's site chips and tiles when a theme is behind them
/// (Settings › Themes): the window's own ground, mostly opaque, with its
/// hairline, so their ink reads on any picture. On their own they were all
/// but gone wherever the picture was as light, or as dark, as the ink:
/// a light picture with the Mac in dark mode (idea 881).
struct WallBacking<S: InsettableShape>: View {
    let shape: S
    @ObservedObject private var prefs = Shared.prefs

    var body: some View {
        if HomeBackground.behind(prefs) {
            shape.fill(Palette.ground.opacity(0.82))
                .overlay(shape.strokeBorder(Palette.hairline))
        }
    }
}

/// The breath under the field: a soft shape of ink, blurred, moved by Core
/// Animation. Animated by SwiftUI, it was drawn again on the main thread
/// every frame for as long as an empty tab was showing — 18% of a core with
/// the window doing nothing (24 Sep 2026). As a layer's shadow, breathed by
/// Core Animation, it is played in the render server and costs the app
/// nothing; and it is a layer, not a second SwiftUI view to build before
/// the first frame.
private struct Breath: NSViewRepresentable {
    /// As dark as the shape it replaces, 5% ink blurred by 26: a shadow of
    /// the same radius comes out at 0.7 of the darkness at equal strength,
    /// measured on pictures of both (24 Sep 2026), so 7%.
    static let strength: Swift.Float = 0.07

    func makeNSView(context: Context) -> NSView { Lung() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Lung: NSView {
        private let glow = CALayer()
        private var breathed: CGSize = .zero

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            glow.shadowOpacity = Breath.strength
            glow.shadowOffset = .zero
            glow.shadowRadius = 26
            layer?.addSublayer(glow)
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(breathe),
                name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// The ink is the look's: light on a dark window, dark on a light one.
        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            effectiveAppearance.performAsCurrentDrawingAppearance { glow.shadowColor = Palette.NS.ink.cgColor }
        }

        override func layout() {
            super.layout()
            guard bounds.size != breathed, bounds.width > 0 else { return }
            breathed = bounds.size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            glow.bounds = bounds
            glow.position = CGPoint(x: bounds.midX, y: bounds.midY)
            glow.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 26, cornerHeight: 26, transform: nil)
            effectiveAppearance.performAsCurrentDrawingAppearance { glow.shadowColor = Palette.NS.ink.cgColor }
            CATransaction.commit()
            breathe()
        }

        /// From 0.97 to 1.03, from 0.65 to full, 2.6 s each way, for as
        /// long as the field is there. It never stops on its own, so with
        /// Reduce Motion on it doesn't start: the glow holds still, at its
        /// full strength. Asked again when that setting changes, so turning
        /// it on stills a breath already going.
        @objc private func breathe() {
            glow.removeAnimation(forKey: "breath")
            guard !Motion.reduced else { return }
            let size = CABasicAnimation(keyPath: "transform.scale")
            size.fromValue = 0.97
            size.toValue = 1.03
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.65
            fade.toValue = 1.0
            let both = CAAnimationGroup()
            both.animations = [size, fade]
            both.duration = 2.6
            both.autoreverses = true
            both.repeatCount = .infinity
            both.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            glow.add(both, forKey: "breath")
        }
    }
}

/// The field itself, in AppKit.
///
/// SwiftUI's TextField can hold a string and nothing else, and the whole point
/// here is the part you didn't type: the rest of the address, already there and
/// selected, so carrying on typing replaces it and Return accepts it. That
/// needs a real text field and its delegate.
struct AddressField: NSViewRepresentable {
    @ObservedObject var browser: Browser
    @ObservedObject private var typing: FieldState
    /// The pane's page, for a field standing on one (see Coordinator.focus).
    var tab: Tab.ID?
    /// Its type, smaller in the address line (AddressLine.swift).
    fileprivate static let defaultSize: CGFloat = 15.5
    var size: CGFloat

    init(browser: Browser, tab: Tab.ID? = nil, size: CGFloat = AddressField.defaultSize) {
        self.browser = browser
        self.typing = browser.typing
        self.tab = tab
        self.size = size
    }

    /// A field standing on a page's pane is not the one on show while a peek
    /// covers it: the window's field is (see Browser.fieldOverPeek). The
    /// pane's may still be made in the update that moves the field, so it is
    /// kept from taking the keys by where it stands, not by when it was made.
    private var takesKeys: Bool { !(tab != nil && browser.fieldOverPeek) }

    func makeCoordinator() -> Coordinator { Coordinator(browser: browser) }

    /// The field each window made last: the one on show. SwiftUI can make a
    /// new one while the one before is still fading out, in the window and
    /// still told of every request for the keys (from the second ⌘T on a
    /// page, since #718). That one answered after the new one, took the keys
    /// back, and left the window with them: nothing had them.
    private static let shown = NSMapTable<Browser, Field>.weakToWeakObjects()

    /// Whether a field for `tab` is the one on show now, made last: not if it
    /// stands on a page no longer in front while the field on show still
    /// wants the keys. With The field in the middle of the window on, ⌘T from
    /// a page makes the window's field, then the field of the page just left,
    /// in the moment before its pane goes (#2150, #2149). That one was put on
    /// show, the window's was refused the keys, and nothing had them.
    @MainActor static func putsOnShow(_ tab: Tab.ID?, for browser: Browser) -> Bool {
        tab == nil || tab == browser.activeID || shown.object(forKey: browser)?.wanted?() != true
    }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        if takesKeys, Self.putsOnShow(tab, for: browser) { Self.shown.setObject(field, forKey: browser) }
        field.delegate = context.coordinator
        field.wanted = { [weak coordinator = context.coordinator, weak field] in
            guard let coordinator, let field else { return false }
            return coordinator.wantsKeys(field)
        }
        field.isNewTabField = { [weak coordinator = context.coordinator] in
            guard let browser = coordinator?.browser, browser.fieldShowing, !browser.editingInline else { return false }
            return browser.fieldMode == .blank || browser.fieldMode == .newTab
        }
        field.canPasteAndGo = { [weak field] in field?.wanted?() == true }
        field.pasteAndGo = { [weak coordinator = context.coordinator] url in
            coordinator?.browser.submit(address: url)
        }
        field.copyExpandedAddress = { [weak coordinator = context.coordinator] text, selection in
            coordinator?.browser.copiedFieldAddress(text, selection: selection)
        }
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: size)
        field.textColor = Palette.NS.ink
        field.lineBreakMode = .byClipping
        field.cell?.baseWritingDirection = .leftToRight
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        // Scrolls with the caret, so a long address can be read and edited
        // all the way along rather than cut off at the field's edge.
        field.cell?.isScrollable = true
        // SwiftUI picks its own colour for a placeholder, and on a pale ground
        // that colour was near-white.
        let words = Self.placeholderWords(for: browser)
        field.placeholderAttributedString = Self.placeholder(words, size: size)
        field.setAccessibilityLabel(Self.accessibilityName(for: browser))
        context.coordinator.placeheld = words
        return field
    }

    private static let blankPrompt = "Enter a web address"
    fileprivate static func blankPlaceholder(size: CGFloat) -> AttributedString {
        AttributedString(placeholder(blankPrompt, size: size))
    }

    /// What the empty field asks for: with a site put in it with Tab, the
    /// words to search that site for; otherwise an address, and where it
    /// will open, since the field looks the same whichever key raised it.
    /// In the address bar there is no doubt where: it is the tab's own.
    private static func placeholderWords(for browser: Browser) -> String {
        if let site = browser.siteChip { return "Search \(site.name)" }
        if browser.editingInline { return blankPrompt }
        switch browser.fieldMode {
        case .blank: return blankPrompt
        case .newTab: return "New tab: enter a web address"
        case .thisTab: return "This tab: enter a web address"
        case .switcher: return "Switch to an open tab"
        }
    }

    /// The field's name for VoiceOver, which reads it beside what is typed,
    /// after the placeholder has gone.
    private static func accessibilityName(for browser: Browser) -> String {
        switch browser.fieldMode {
        case .blank: return "Address"
        case .newTab: return "Address, new tab"
        case .thisTab: return "Address, this tab"
        case .switcher: return "Switch to an open tab"
        }
    }

    private static func placeholder(_ words: String, size: CGFloat) -> NSAttributedString {
        NSAttributedString(
            string: words,
            attributes: [
                .font: NSFont.systemFont(ofSize: size),
                .foregroundColor: NSColor(Palette.ink.opacity(0.3)),
            ]
        )
    }

    func updateNSView(_ field: Field, context: Context) {
        let coordinator = context.coordinator
        coordinator.browser = browser
        coordinator.tab = tab
        if takesKeys,
           Self.shown.object(forKey: browser)?.wanted?() != true,
           tab == nil || tab == browser.activeID {
            Self.shown.setObject(field, forKey: browser)
        }

        // Only when something other than typing changed it — ⌘L arriving with
        // an address, a walk through the list, a submit clearing it.
        //
        // Comparing against the field's own text instead would undo every
        // backspace: deleting leaves the field shorter than what the browser
        // still considers complete, and the next update would helpfully type
        // it back in. That is a field you cannot shorten, and it reads exactly
        // like one that has stopped responding.
        let want = browser.completed
        if want != coordinator.synced {
            coordinator.synced = want
            field.stringValue = want
            coordinator.select(from: browser.typed.count, in: field)
        }

        let words = Self.placeholderWords(for: browser)
        let resized = field.font?.pointSize != size
        if resized { field.font = .systemFont(ofSize: size) }
        if resized || coordinator.placeheld != words {
            coordinator.placeheld = words
            field.placeholderAttributedString = Self.placeholder(words, size: size)
            field.setAccessibilityLabel(Self.accessibilityName(for: browser))
            DispatchQueue.main.async { coordinator.showPlaceholder(in: field) }
        }

        if coordinator.answered != browser.focusRequest {
            coordinator.answered = browser.focusRequest
            DispatchQueue.main.async { coordinator.focus(field) }
        }
    }

    /// Whether the field on show had the keys a moment ago and is still up,
    /// with what was typed: if so they go back to it, in the next turn of
    /// the run loop, with the caret where it was. For a page that asked for
    /// them by itself (PageView.becomeFirstResponder, idea 495), in the
    /// field's own window.
    @MainActor static func keepsKeys(for browser: Browser, in pageWindow: NSWindow) -> Bool {
        // Only the page beside the field: one gone to WebKit's own full
        // screen window takes the keys there.
        guard browser.fieldShowing, let field = shown.object(forKey: browser), let window = field.window, window === pageWindow,
              let leftAt = field.leftAt, field.currentEditor() == nil else { return false }
        DispatchQueue.main.async { [weak field] in
            guard let field, browser.fieldShowing, field.window === window, field.currentEditor() == nil else { return }
            let attributes = (window.fieldEditor(false, for: field) as? NSTextView)?.selectedTextAttributes
            window.makeFirstResponder(field)
            guard let editor = field.currentEditor() as? NSTextView else { return }
            if let attributes { editor.selectedTextAttributes = attributes }
            let length = (editor.string as NSString).length
            let start = min(leftAt.location, length)
            editor.selectedRange = NSRange(location: start, length: min(leftAt.length, length - start))
        }
        return true
    }

    /// The field, told when it lands in a window.
    ///
    /// SwiftUI makes the view and updates it before it is in one, and with
    /// Split View on it comes only once the stage has said where the page is,
    /// a turn of the run loop later. Asked for the keys before then, the
    /// field had no window to ask: the request went nowhere and nothing asked
    /// again, so ⌘T left a field with no caret and typing that went nowhere
    /// until it was clicked. Now the request waits for the window.
    final class Field: WebsiteAddressField {
        var arrived: (() -> Void)?
        var isNewTabField: (() -> Bool)?
        private var cursorExitArea: NSTrackingArea?
        /// Where the caret was as the field last let go of the keys.
        var leftAt: NSRange?
        /// How the selection looked then, for the keys given back.
        private var leftLook: [NSAttributedString.Key: Any]?
        /// Whether this is still the field that should have the keys: the
        /// one on show, over the page in front. Set by its coordinator.
        var wanted: (() -> Bool)?
        /// The field is being moved, in its own window, with the keys.
        private var movingWithKeys = false
        /// Editing ended without a deliberate move by the user (no click,
        /// Tab/Backtab, Return, Escape, or Home-tile handoff), as happens when
        /// SwiftUI reparents or tears down an animating view on macOS 27 (#1841).
        private var lostWithoutAsking = false
        /// The coordinator explicitly handed focus off (e.g. Tab to Home tiles).
        var handedOff = false

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let cursorExitArea { removeTrackingArea(cursorExitArea) }
            let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            cursorExitArea = area
        }

        override func mouseExited(with event: NSEvent) {
            super.mouseExited(with: event)
            // The page's cursor ground already surrounds the field, so
            // leaving the text editor need not enter another cursor rect.
            guard isNewTabField?() == true, NSCursor.current == .iBeam,
                  !bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            NSCursor.arrow.set()
        }

        override func textDidEndEditing(_ note: Notification) {
            if let editor = note.object as? NSTextView {
                leftAt = editor.selectedRange()
                leftLook = editor.selectedTextAttributes
            }
            let movement = (note.userInfo?[NSText.movementUserInfoKey] as? Int).flatMap(NSTextMovement.init(rawValue:))
            let event = NSApp.currentEvent
            let clicked = event?.type == .leftMouseDown || event?.type == .rightMouseDown || event?.type == .otherMouseDown
            let tabbed = event?.type == .keyDown && event?.keyCode == 48
            let stepped = movement == .tab || movement == .backtab || movement == .return || movement == .cancel
            lostWithoutAsking = !handedOff && !clicked && !tabbed && !stepped
            handedOff = false
            super.textDidEndEditing(note)
            DispatchQueue.main.async { [weak self] in self?.takeKeysBack() }
        }

        // SwiftUI draws the field inside a view of its own while the field's
        // open animation runs, and when it ends it moves the field out of it,
        // within the same window (DisplayList.ViewUpdater, addSubview). On
        // macOS 27 that move ends the field's editing and leaves the keys
        // with the window or an enclosing host view, about 0.35–0.5 s after
        // ⌘T or ⌘L: what was typed from then on went nowhere until a click
        // in the field (idea 1099, #1841). Moved with the keys, or let go of
        // them with nobody asking for them, the field takes them back, the
        // caret where it was. A click, Tab, another text field, or a sheet
        // leaves them with what took them, and a field put away is not wanted.
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            movingWithKeys = newWindow != nil && newWindow === window && currentEditor() != nil
            // A test run can have the move drop the keys, as macOS 27 does,
            // on a Mac whose macOS keeps them (Tests/field_keeps_keys.py).
            if movingWithKeys, Self.dropsKeysOnMove { window?.makeFirstResponder(nil) }
            super.viewWillMove(toWindow: newWindow)
        }

        static var dropsKeysOnMove: Bool {
            Store.testing && Store.settings.bool(forKey: "test.fieldDropsKeysOnMove")
        }

        /// The keys back, if the field lost them unasked: to the window itself,
        /// or to a non-text host/container view when SwiftUI tears down an
        /// earlier view on macOS 27 (#1841).
        func takeKeysBack() {
            let unasked = lostWithoutAsking
            lostWithoutAsking = false
            guard let window, currentEditor() == nil, !isHiddenOrHasHiddenAncestor,
                  let leftAt, wanted?() == true else { return }
            let responder = window.firstResponder
            let stolenUnasked = unasked
                && responder !== self
                && !(responder is NSText)
                && !(responder is NSTextField)
                // A page given the keys on purpose (Split View's pane keys,
                // a key handed on) keeps them: one taking them by itself on
                // a plain new tab is refused in PageView.becomeFirstResponder.
                && !(responder is PageView)
                && window.attachedSheet == nil
            guard responder === window || stolenUnasked else { return }
            window.makeFirstResponder(self)
            guard let editor = currentEditor() as? NSTextView else { return }
            if let leftLook { editor.selectedTextAttributes = leftLook }
            let length = (editor.string as NSString).length
            let start = min(leftAt.location, length)
            editor.selectedRange = NSRange(location: start, length: min(leftAt.length, length - start))
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if movingWithKeys {
                movingWithKeys = false
                takeKeysBack()
            }
            guard window != nil, let arrived else { return }
            self.arrived = nil
            arrived()
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var browser: Browser
        var tab: Tab.ID?
        var answered = -1
        /// The placeholder last given, so it is set again only when a site
        /// goes in or comes out, or another key raises the field.
        var placeheld: String?
        /// The last value pushed in from the browser side, so an update can
        /// tell a change worth applying from one it made itself.
        var synced = ""

        /// A backspace has to be allowed to actually take a letter off. Without
        /// this the field puts the same letter straight back as a completion
        /// and the address can never be shortened.
        private var deleting = false

        init(browser: Browser) {
            self.browser = browser
        }

        /// See AddressField.takesKeys.
        @MainActor private var takesKeys: Bool { !(tab != nil && browser.fieldOverPeek) }

        /// Whether `field` should have the keys: the one on show, over the
        /// page in front, with no tab being renamed.
        @MainActor func wantsKeys(_ field: Field) -> Bool {
            takesKeys && (tab == nil || tab == browser.activeID) && browser.fieldShowing && browser.editingTab == nil
                && !browser.finding && AddressField.shown.object(forKey: browser) === field
        }

        /// The keys to the field, now if it is in a window, or the moment it is.
        @MainActor func focus(_ field: Field) {
            // Only the field of the page in front. With Split View on, ⌘T's
            // request reaches the field over the page just left too, in the
            // moment before it goes: answered there, the keys went with it
            // and were left to the window, which beeps at every key.
            guard takesKeys, tab == nil || tab == browser.activeID else { return }
            // One on its way out has no keys to take.
            guard AddressField.shown.object(forKey: browser) === field else { return }
            guard let window = field.window else {
                field.arrived = { [weak self, weak field] in
                    DispatchQueue.main.async {
                        guard let self, let field, self.browser.fieldShowing else { return }
                        self.focus(field)
                    }
                }
                return
            }
            field.arrived = nil
            window.makeFirstResponder(field)
            guard let editor = field.currentEditor() as? NSTextView else { return }
            defer { browser.fieldFocused(in: window) }
            // The system paints selected text as a block of accent colour,
            // which over this pale field is the loudest thing in the
            // window. A tenth of the ink says "selected" quietly enough.
            editor.selectedTextAttributes = [
                .backgroundColor: NSColor(Palette.ink.opacity(0.12)),
                .foregroundColor: Palette.NS.ink,
            ]
            // A draft come back to its blank tab is carried on, not typed
            // over: the caret after it. An address ⌘L raises is selected whole.
            if browser.active?.isBlank == true, !browser.typed.isEmpty {
                select(from: browser.typed.count, in: field)
            } else {
                editor.selectAll(nil)
            }
        }

        /// A field being typed in shows the placeholder its editor was given
        /// when the typing began, and AppKit has no way to hand that editor
        /// a new one: the field begins editing again, with the caret and
        /// whatever was selected put back where they were.
        @MainActor func showPlaceholder(in field: Field) {
            guard let window = field.window, let editor = field.currentEditor() as? NSTextView,
                  window.firstResponder === editor else { return }
            let selected = editor.selectedRange()
            window.makeFirstResponder(field)
            guard let again = field.currentEditor() as? NSTextView else { return }
            again.selectedTextAttributes = editor.selectedTextAttributes
            let length = (again.string as NSString).length
            let start = min(selected.location, length)
            again.selectedRange = NSRange(location: start, length: min(selected.length, length - start))
        }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            let text = field.stringValue

            browser.typed = text
            guard !deleting, let ending = browser.ending else {
                if deleting { browser.stopCompleting() }
                deleting = false
                synced = browser.completed
                return
            }
            deleting = false

            field.stringValue = text + ending
            synced = field.stringValue
            select(from: text.count, in: field)
        }

        /// The part after the caret, shown as selected, so the next keystroke
        /// replaces it and Return takes it.
        func select(from start: Int, in field: NSTextField) {
            guard let editor = field.currentEditor() as? NSTextView else { return }
            editor.selectedTextAttributes = [
                .backgroundColor: NSColor(Palette.ink.opacity(0.12)),
                .foregroundColor: Palette.NS.ink,
            ]
            let length = field.stringValue.count
            guard start <= length else { return }
            editor.selectedRange = NSRange(location: start, length: length - start)
            // The start in view, not the end: selecting a long completion
            // scrolled the field to its last characters, hiding what was
            // typed and the site it goes to (#1055). The ending stays
            // selected, so the next key still replaces it.
            editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy command: Selector
        ) -> Bool {
            let defaultOrNoPick = browser.picked == nil || browser.blankTabPickedByDefault
            switch command {
            case #selector(NSResponder.insertNewline(_:)):
                browser.submit()
                return true
            case #selector(NSResponder.moveDown(_:)):
                if HomeTiles.showing(browser), HomeTiles.count(browser) > 0,
                   browser.offers.isEmpty || browser.picked == browser.offers.count - 1 {
                    browser.picked = nil
                    (control as? Field)?.handedOff = true
                    NotificationCenter.default.post(name: HomeTiles.focusFirst, object: browser)
                } else {
                    browser.walk(1)
                }
                return true
            case #selector(NSResponder.moveUp(_:)):
                if HomeTiles.showing(browser), HomeTiles.count(browser) > 0,
                   defaultOrNoPick {
                    browser.picked = nil
                    (control as? Field)?.handedOff = true
                    NotificationCenter.default.post(name: HomeTiles.focusLast, object: browser)
                } else {
                    browser.walk(-1)
                }
                return true
            case #selector(NSResponder.moveRight(_:)) where textView.string.isEmpty && browser.typed.isEmpty
                && defaultOrNoPick && HomeTiles.showing(browser) && HomeTiles.count(browser) > 0:
                browser.picked = nil
                (control as? Field)?.handedOff = true
                NotificationCenter.default.post(name: HomeTiles.focusFirst, object: browser)
                return true
            case #selector(NSResponder.moveLeft(_:)) where textView.string.isEmpty && browser.typed.isEmpty
                && defaultOrNoPick && HomeTiles.showing(browser) && HomeTiles.count(browser) > 0:
                browser.picked = nil
                (control as? Field)?.handedOff = true
                NotificationCenter.default.post(name: HomeTiles.focusLast, object: browser)
                return true
            case #selector(NSResponder.insertTab(_:)) where browser.typed.isEmpty && HomeTiles.showing(browser)
                && HomeTiles.count(browser) > 0:
                // Tab from a new tab's empty field (or off the bottom of recent
                // places): to its first site tile (HomeTiles.swift).
                browser.picked = nil
                (control as? Field)?.handedOff = true
                NotificationCenter.default.post(name: HomeTiles.focusFirst, object: browser)
                return true
            case #selector(NSResponder.insertBacktab(_:)) where browser.typed.isEmpty && HomeTiles.showing(browser)
                && HomeTiles.count(browser) > 0:
                browser.picked = nil
                (control as? Field)?.handedOff = true
                NotificationCenter.default.post(name: HomeTiles.focusLast, object: browser)
                return true
            case #selector(NSResponder.deleteWordBackward(_:)),
                 #selector(NSResponder.deleteToBeginningOfLine(_:)):
                // ⌥⌫ or ⌘⌫ over an offered ending lets go of it and takes the
                // last word typed, or the line, as it does with no ending there.
                // Left to the text view they only took the selected ending,
                // which the field then offered again: ⌘⌫ did nothing until a
                // letter was taken with ⌫ (idea 1334).
                deleting = true
                let selected = textView.selectedRange()
                guard browser.ending != nil, selected.length > 0,
                      NSMaxRange(selected) == (textView.string as NSString).length
                else { return false }
                textView.delete(nil)
                deleting = true
                if command == #selector(NSResponder.deleteWordBackward(_:)) {
                    textView.deleteWordBackward(nil)
                } else {
                    textView.deleteToBeginningOfLine(nil)
                }
                return true
            case #selector(NSResponder.deleteBackward(_:)) where textView.string.isEmpty && browser.siteChip != nil:
                // ⌫ on an empty field takes the site out of it.
                browser.siteChip = nil
                return true
            case #selector(NSResponder.deleteBackward(_:)),
                 #selector(NSResponder.deleteForward(_:)),
                 #selector(NSResponder.deleteWordForward(_:)):
                deleting = true
                return false
            default:
                return false
            }
        }
    }
}

/// A one-line field whose text stops a little short of its trailing edge.
///
/// Scrolled to the end of a long query, the field editor put the caret and
/// the last letter right against the field's edge, a fraction of a point in
/// (0.2 to 1 measured), where anything that clips the field there — the row
/// or the pill around it, a wider caret — hid the caret and part of the last
/// letter (idea 736). The text is now laid out, drawn and edited in a rect
/// `margin` short of that edge, so the editor scrolls the caret that far in.
class RoomyField: NSTextField {
    override class var cellClass: AnyClass? {
        get { RoomyFieldCell.self }
        set {}
    }

    /// Two fingers over a long address being edited move along it: sideways,
    /// or up and down, as a mouse's wheel can. AppKit's field doesn't scroll
    /// for them, only for the caret, and passed them on: in the column the
    /// stroke went on to the next space, and the middle of a long address
    /// could only be reached with ← and →, a letter at a time. A field not
    /// being edited, or whose text fits, passes them on as before.
    override func scrollWheel(with event: NSEvent) {
        guard let editor = currentEditor() as? NSTextView, let clip = editor.superview as? NSClipView,
              editor.frame.width > clip.bounds.width else { return super.scrollWheel(with: event) }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        let delta = abs(dx) >= abs(dy) ? dx : dy
        // A notch of the wheel says lines, not points.
        let step = event.hasPreciseScrollingDeltas ? delta : delta * (font?.pointSize ?? 13)
        var bounds = clip.bounds
        bounds.origin.x -= step
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
    }
}

class WebsiteAddressField: RoomyField {
    var pasteAndGo: ((URL) -> Void)?
    var canPasteAndGo: () -> Bool = { true }
    var pasteAndGoPasteboard: () -> NSPasteboard = { .general }
    var copyExpandedAddress: ((String, NSRange) -> String?)?

    fileprivate lazy var addressEditor: AddressEditor = {
        // This initializer builds the text storage and layout machinery.
        let editor = AddressEditor(frame: .zero)
        editor.isFieldEditor = true
        editor.baseWritingDirection = .leftToRight
        editor.field = self
        return editor
    }()

    override func menu(for event: NSEvent) -> NSMenu? {
        // If a contextual click lands on the control before it has the keys,
        // let its native editor build the menu just as for an editing field.
        if pasteAndGo != nil, canPasteAndGo(), currentEditor() == nil {
            window?.makeFirstResponder(self)
        }
        return (currentEditor() as? AddressEditor)?.menu(for: event) ?? super.menu(for: event)
    }
}

private final class AddressEditor: NSTextView {
    weak var field: WebsiteAddressField?

    override func copy(_ sender: Any?) {
        guard let field,
              let text = field.copyExpandedAddress?(string, selectedRange()) else {
            return super.copy(sender)
        }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let native = super.menu(for: event)
        guard let native, let field, field.currentEditor() === self,
              field.pasteAndGo != nil, field.canPasteAndGo(), Self.website(on: field.pasteAndGoPasteboard()) != nil
        else { return native }

        let menu = native.copy() as! NSMenu
        let item = NSMenuItem(title: "Paste and Go", action: #selector(go(_:)), keyEquivalent: "")
        item.target = self
        if let paste = menu.items.firstIndex(where: { $0.action == #selector(NSText.paste(_:)) }) {
            menu.insertItem(item, at: paste + 1)
        } else {
            menu.addItem(item)
        }
        return menu
    }

    @objc private func go(_ sender: NSMenuItem) {
        guard let field, field.currentEditor() === self, field.canPasteAndGo(), let navigate = field.pasteAndGo,
              let url = Self.website(on: field.pasteAndGoPasteboard()) else { return }
        navigate(url)
    }

    private static func website(on pasteboard: NSPasteboard) -> URL? {
        guard let items = pasteboard.pasteboardItems, items.count == 1, let item = items.first,
              let raw = item.string(forType: .URL) ?? item.string(forType: .string) else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let url = Address.url(from: text),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}

final class RoomyFieldCell: NSTextFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        (controlView as? WebsiteAddressField)?.addressEditor ?? super.fieldEditor(for: controlView)
    }

    /// What is kept clear past the caret at the end of the text.
    static let margin: CGFloat = 4

    private static func short(_ rect: NSRect) -> NSRect {
        var inner = rect
        inner.size.width = max(0, inner.width - margin)
        return inner
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        Self.short(super.drawingRect(forBounds: rect))
    }

    // The field editor is laid in the frame it is handed here, not in the
    // drawing rect above.
    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                       delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: Self.short(rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText,
                         delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: Self.short(rect), in: controlView, editor: textObj, delegate: delegate,
                     start: selStart, length: selLength)
    }
}
