import SwiftUI
import WebKit

/// Everything below the strip: the page, the line that says it is coming, and
/// the sentence that says it never did.
///
/// The tab is watched from here rather than from the window. A tab is a class,
/// so going from blank to loaded changes nothing about the value the window
/// hands down — SwiftUI sees the same reference, re-runs nothing, and the page
/// arrives in WebKit without ever being put on screen. Watching it here is
/// what turns that into a redraw.
/// The wall behind a blank tab, Settings › Themes. A view of its own so
/// that only a blank tab watches the settings: every page doing it drew
/// itself again at each change of any setting, the column's width dragged
/// through included.
private struct BlankWall: View {
    @ObservedObject private var prefs = Shared.prefs

    var body: some View {
        if prefs.homeTheme != .off {
            HomeBackground(theme: prefs.homeTheme, tuning: prefs.homeTuning, image: prefs.homeThemeImage)
        }
    }
}

struct Page: View {
    @ObservedObject var tab: Tab
    /// False where the page itself is held elsewhere (see PaneStage.swift)
    /// and only what goes over it is wanted here.
    var holdsPage = true
    /// The page's corners, as a card on the window's frame (see CardEdge).
    var corner: CGFloat = 0
    /// Its top two square, under the row above the page inside the card
    /// (Toolbar).
    var squareTop = false
    /// The window, for a tab showing one of Search's own pages, which are
    /// drawn here in the web page's place (see InternalPages.swift).
    var browser: Browser?

    var body: some View {
        ZStack {
            // A blank tab owns no page to paint over this, and a tab that
            // gets one is no longer blank, so the wall goes with the load.
            // Split panes draw their layers through here too.
            // Cut to the card's corners itself, as Search's own pages are:
            // the card's clip doesn't reach under the page's AppKit view.
            if tab.isBlank && browser?.homeBehindChrome != true {
                BlankWall()
                    .clipShape(Metrics.cardOutline(corner, squareTop: squareTop))
            }
            // A tab put down with ⌘W has no view, and asking for one here
            // would build an empty one a frame before the stage moves on.
            //
            // Nor is a floating page asked for. Handing the same view over
            // before and after the float changes nothing SwiftUI can see, so
            // the stage was never told to take it back when it landed, and
            // the tab stayed empty. Nothing, then the page, is a change.
            if holdsPage {
                WebStage(page: !tab.isWeb || tab.asleep || tab.floating ? nil : tab.web, corner: corner)
            }

            if let page = tab.page, let browser {
                InternalPageView(browser: browser, tab: tab, page: page, corner: corner, squareTop: squareTop)
            }
            if let document = tab.markdown {
                LocalMarkdownView(tab: tab, document: document)
                    .id(ObjectIdentifier(document))
                    .clipShape(Metrics.cardOutline(corner, squareTop: squareTop))
            }

            // In a stack of its own, so that going to another tab takes the
            // picture off at once: the stage is one Page from tab to tab
            // (App.swift), and the fade meant for a page coming in under its
            // own picture played over the next tab, a ghost of the last
            // one's page over a new tab (idea 1563).
            ZStack {
                if let cover = tab.cover {
                    // The page as it was left, while it is rebuilt underneath —
                    // anchored where the page itself starts, and never in the
                    // way of a click meant for the page. Up at once, since what
                    // it covers is not fit to be seen (a page waking up, or one
                    // landing from the floating window); off with a fade.
                    Image(nsImage: cover)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        // No smaller than nothing: a picture taken in a window of
                        // another shape would otherwise ask for its own size, and
                        // push the column aside until the page woke (#664).
                        .frame(
                            minWidth: 0,
                            maxWidth: .infinity,
                            minHeight: 0,
                            maxHeight: .infinity,
                            alignment: .topLeading
                        )
                        .clipped()
                        .allowsHitTesting(false)
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            .transaction(value: tab.id) { $0.animation = nil }

            if tab.reader, Shared.prefs.readerFollowsLook {
                // One for each tab: the look it shows is the one the tab's
                // article wears.
                ReaderLook(tab: tab)
                    .id(tab.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .transition(.opacity)
            }

            if tab.floating {
                // The tab is not empty, its page is simply elsewhere. Saying so
                // is kinder than a white rectangle.
                Text("This page is playing in the floating window.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.ground)
                    .transition(.opacity)
            }

            if tab.away {
                // Its page went to another window, picked there (see
                // Twins.takeLivePage): the picture of it dimmed, and a way to
                // have it back. Anywhere on it does, as the button does.
                VStack(spacing: 10) {
                    Text("Showing in another window")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.ink)
                    Button("Bring here") { browser?.select(tab, taking: true) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.ground.opacity(tab.cover == nil ? 1 : 0.75))
                .contentShape(Rectangle())
                .onTapGesture { browser?.select(tab, taking: true) }
                .transition(.opacity)
            }

            if let failure = tab.failure {
                Trouble(
                    message: failure,
                    address: tab.failedAt ?? tab.address,
                    back: tab.canGoBack ? { tab.back() } : nil
                ) { tab.reload() }
                    .transition(.opacity)
            }

            Swiping(pulling: tab.pulling)
        }
        .animation(Motion.quick, value: tab.page?.kind)
        .animation(Motion.quick, value: tab.failure)
        .animation(Motion.quick, value: tab.floating)
        .animation(Motion.quick, value: tab.away)
        .animation(Motion.quick, value: tab.reader)
        .animation(Motion.timed(.easeOut(duration: 0.2)), value: tab.cover == nil)
    }
}

/// What a sideways swipe puts over the page: the disc, or the list a held
/// one opens. The page's own stage, and a small window's (Little.swift).
struct Swiping: View {
    @ObservedObject var pulling: Pulling

    var body: some View {
        let pull = pulling.pull
        ZStack {
            if let pull, pull.stops != nil {
                // In the disc's place, grown from its own edge: it sits in a
                // frame as wide as the window, and grown from that frame's
                // middle it would slide in from the middle.
                HistoryList(pull: pull)
                    .id(pull.back)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(
                            scale: 0.92,
                            anchor: pull.back ? .leading : .trailing
                        )),
                        removal: .opacity.combined(with: .scale(scale: 0.96, anchor: pull.back ? .leading : .trailing))
                    ))
            } else if let pull {
                Disc(pull: pull)
                    // A disc for each edge, never one that changes edges: a
                    // view whose alignment flips is a view that glides the
                    // whole way across the window to get there.
                    .id(pull.back)
                    // A short fade and a little growth, both ways. Anything
                    // longer is still arriving when a quick flick has already
                    // let go.
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
        .animation(Motion.timed(.easeOut(duration: 0.16)), value: pull == nil)
    }
}

/// The disc a sideways swipe brings in from the edge.
///
/// White, with a hairline, like everything else that floats over a page. A
/// line of ink winds round it as the fingers go and closes at the point where
/// letting go would mean it. Turn back and it unwinds. Let go while it is
/// closed and the disc leaves with the page.
///
/// It follows the fingers directly, with no spring between: a spring reads
/// as lag on a quick flick, and a quick flick is how most people swipe.
private struct Disc: View {
    let pull: Pull

    var body: some View {
        // The fingers can travel as far as they like; the disc stops short.
        let reach = 150 * (1 - exp(-pull.travel / 110))
        let grown = min(1, pull.travel / 110)
        let scale: CGFloat = pull.going ? 1.08 : 0.86 + 0.14 * grown

        ZStack {
            Circle()
                .fill(Palette.ground)
            Circle()
                .strokeBorder(Palette.hairline, lineWidth: 1)
            // How far there is to go, wound round the edge, closed when it
            // is armed.
            Circle()
                .trim(from: 0, to: grown)
                .stroke(Palette.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(0.75)
            // Back from a small window's first page closes it, and says so.
            Image(systemName: pull.leaves ? "xmark" : pull.back ? "arrow.left" : "arrow.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.ink.opacity(0.4 + 0.6 * grown))
        }
        .overlay(alignment: .topTrailing) {
            if pull.newTab, !pull.leaves {
                Image(systemName: "plus")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Palette.ground)
                    .frame(width: 17, height: 17)
                    .background(Palette.ink, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.ground, lineWidth: 1.5))
                    .offset(x: 2, y: -2)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 52, height: 52)
        .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
        .scaleEffect(scale)
        .opacity(pull.going ? 0 : 1)
        // Whole from the first point, a little way in from the edge, drawn
        // further in as the fingers go — and a step further on its way out
        // with the page.
        .offset(x: (pull.back ? 1 : -1) * (10 + reach * 0.2 + (pull.going ? 12 : 0)))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: pull.back ? .leading : .trailing)
        .allowsHitTesting(false)
        .animation(Motion.timed(.easeOut(duration: 0.22)), value: pull.going)
    }
}

/// A swipe held once armed: the pages that way, in place of the disc, at
/// the same edge. The one letting go would open is lit, and stays where the
/// disc was while the list slides under it with the fingers (see
/// PageView.climb). Let go, it fades where it is.
private struct HistoryList: View {
    let pull: Pull

    /// A row and the gap under it.
    private static let pitch: CGFloat = 30

    var body: some View {
        let reach = 150 * (1 - exp(-pull.travel / 110))
        let count = pull.stops?.count ?? 0
        // The lit row's middle on the disc's line, the list around it.
        let slide = -(CGFloat(pull.picked) - CGFloat(count - 1) / 2) * HistoryList.pitch
        VStack(spacing: 2) {
            ForEach(Array((pull.stops ?? []).enumerated()), id: \.offset) { index, stop in
                HStack(spacing: 8) {
                    icon(stop.url)
                        .frame(width: 14, height: 14)
                    Text(stop.title.isEmpty ? (stop.url.host() ?? stop.url.absoluteString) : stop.title)
                        .font(.system(size: 12.5))
                        .foregroundStyle(index == pull.picked ? Palette.ink : Palette.ink.opacity(0.75))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if pull.newTab, index == pull.picked {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Palette.ink.opacity(0.75))
                    }
                }
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Palette.ink.opacity(index == pull.picked ? 0.10 : 0))
                )
            }
        }
        .padding(5)
        .frame(width: 240)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: 18, y: 6)
        .scaleEffect(pull.going ? 0.96 : 1)
        .opacity(pull.going ? 0 : 1)
        .offset(x: (pull.back ? 1 : -1) * (10 + reach * 0.2), y: slide)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: pull.back ? .leading : .trailing)
        .allowsHitTesting(false)
        .animation(Motion.timed(.spring(response: 0.22, dampingFraction: 0.9)), value: pull.picked)
        .animation(Motion.timed(.easeOut(duration: 0.26)), value: pull.going)
    }

    @ViewBuilder
    private func icon(_ url: URL) -> some View {
        if let image = Favicons.shared.cached(for: url) {
            Image(nsImage: image).resizable().interpolation(.high)
        } else {
            Image(systemName: "globe")
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
        }
    }
}

/// The one place a page is allowed to be. Tabs hand their web view over when
/// they become the live one and get it back untouched when they don't — no
/// reload, no lost scroll position, no forgotten form.
struct WebStage: NSViewRepresentable {
    let page: NSView?
    var corner: CGFloat = 0
    /// How far the page's top lies under a line drawn over it (LittleView),
    /// which WebKit keeps the page's start out from under. Set by every
    /// stage that shows the page, so one that has none (0) takes it back off.
    var top: CGFloat = 0

    // The hosted page's previous bounds are not an ideal size for this layout.
    // Accept the offered room so a window can shrink around its browser chrome.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: StageView, context: Context) -> CGSize? {
        guard let width = proposal.width,
              let height = proposal.height,
              width.isFinite,
              height.isFinite else {
            return nil
        }
        return CGSize(width: width, height: height)
    }

    func makeNSView(context: Context) -> StageView {
        StageView()
    }

    func updateNSView(_ view: StageView, context: Context) {
        view.corner = corner
        view.show(page)
        if #available(macOS 26, *), let web = page as? WKWebView, web.obscuredContentInsets.top != top {
            web.obscuredContentInsets = NSEdgeInsets(top: top, left: 0, bottom: 0, right: 0)
        }
    }
}

final class StageView: NSView {
    /// The stage runs under the window's hidden title bar, edge to edge, as
    /// the page and a docked Web Inspector do: nothing above them is chrome
    /// to keep clear of. Left to AppKit, a side-docked inspector inherited
    /// the title bar's safe area and lost the top of its tab row to it.
    override var safeAreaInsets: NSEdgeInsets {
        NSEdgeInsetsZero
    }

    /// What this stage has been told to show, and the only thing it keeps.
    ///
    /// It used to track that *and* what it was holding, and reconcile the two.
    /// One divergence between them — a page taken by the floating window, a tab
    /// closed at the wrong moment, an update that arrived out of order — and
    /// the stage would sit there holding nothing while believing it held
    /// something. That is the white page, and it came back every time from a
    /// different direction because the bookkeeping had many ways to slip.
    ///
    /// Now there is one fact and one rule: show `wanted`, and put that right on
    /// every layout. Nothing to fall out of step with.
    private weak var wanted: NSView?

    /// A page on its way out to the floating window (Browser.lift), kept
    /// here unseen under the one on show until the little window takes it,
    /// or it turns out to have nothing playing. Taken out of every window
    /// as the tab changed, the page let go of the layers it had drawn and
    /// built them all again in the little window, its video last; going out
    /// by switching tabs still jumped where ⇧⌘P didn't. Kept in a window,
    /// it goes out the way ⇧⌘P sends it.
    private weak var parting: NSView?

    /// A page on its way back from full screen, once chosen (see `bringHome`).
    private var homecoming: NSKeyValueObservation?

    /// The page whose video was full screen, its placeholder here, when
    /// another tab was shown in front of it (idea 936). Chosen again while
    /// still full screen, it has only that placeholder here, which WebKit
    /// draws white: the stage was a white screen, the video gone from it.
    private weak var leftFullScreen: WKWebView?

    /// A page WebKit has brought home from full screen while another tab is
    /// on show (Preferences.keepsWindow, or ⌃Tab from the video). It lands
    /// here under its placeholder, which WebKit takes away only once the
    /// page has painted again. Taken out of the window at once, it never
    /// painted, the placeholder stayed for good, and every blank tab showed
    /// that picture under its wall until Search was quit. So it is kept,
    /// unseen, until the placeholder goes, or for a moment at most.
    private weak var landing: WKWebView?
    /// The page lent to full screen from here while another tab was shown:
    /// the only one WebKit brings home behind it.
    private weak var awayFromHere: WKWebView?
    private var landingSince: Date?
    private static let landingLimit: TimeInterval = 2

    /// How a page is asked to end its full screen: as its own button does.
    /// Its own property for the tests, which can't go full screen.
    var endFullScreen: (WKWebView) -> Void = { web in
        web.evaluateInSearch("if (document.fullscreenElement) document.exitFullscreen(); void 0")
    }

    /// How the window gets its column back from a page that fills the screen
    /// (see Tab.immersed). The tests' too.
    var chromeBack: (WKWebView) -> Void = { web in
        Browsers.all.lazy.flatMap(\.tabs).first { $0.built === web }?.immersed = false
    }

    /// Settings › Keep the window in use during full screen. Its own property for the tests.
    var keepsWindow: () -> Bool = { Shared.prefs.keepsWindow }

    /// How macOS is asked to go to the video's Space. Its own property for the tests, which can't go full screen.
    var bringFront: (WKWebView) -> Void = { web in
        web.window?.makeKeyAndOrderFront(nil)
    }

    /// Pages on a call — camera, microphone or screen in use — kept here
    /// unseen under the one on show when you go to another tab, as long as
    /// the call lasts. Taken out of the window, a page is one WebKit counts
    /// as out of sight: its timers held to once a second, its animation
    /// frames stopped. A call site that hands the camera on from a loop of
    /// its own (Google Meet takes about 45 pictures a second from it, by
    /// ImageCapture) stalls with it, and on a Meet call the others saw your
    /// picture frozen until you came back to the tab, where Safari and
    /// Chrome keep sending. Kept in the window, the page carries on as it
    /// did in front. Only pages on a call: any other tab still leaves the
    /// window, and is slowed and put to sleep as before.
    private var calls: [ObjectIdentifier: CallWatch] = [:]

    /// Whether this page is using the camera, the microphone or the screen.
    /// Muted counts: a camera turned off from the call's own button is a
    /// call still going.
    static func onCall(_ view: NSView) -> Bool {
        guard let web = view as? WKWebView else {
            return false
        }
        if web.cameraCaptureState != .none || web.microphoneCaptureState != .none {
            return true
        }
        if #available(macOS 15.4, *) {
            return ExtensionCapture.screen(web)
        }
        return false
    }

    /// Whether this page has a video out in macOS's picture in picture (or is
    /// entering it). Kept in the window unseen like a page on a call: detached
    /// from its window and paused, WebKit demotes and can suspend its process,
    /// leaving macOS's picture in picture window stuck with unresponsive buttons.
    static func inPictureInPicture(_ view: NSView) -> Bool {
        (view as? PageView)?.inPictureInPicture == true
    }

    private static func shouldHold(_ view: NSView) -> Bool {
        onCall(view) || inPictureInPicture(view)
    }

    /// Whether this page is one kept here unseen for its call.
    func holdsCall(_ view: NSView) -> Bool {
        calls[ObjectIdentifier(view)]?.web === view
    }

    /// Whether this page is kept here unseen for macOS picture in picture.
    func holdsPictureInPicture(_ view: NSView) -> Bool {
        view.superview === self && view !== wanted && Self.inPictureInPicture(view)
    }

    /// Whether any unseen page here is kept for macOS picture in picture.
    var hasHeldPictureInPicture: Bool {
        subviews.contains { holdsPictureInPicture($0) }
    }

    /// Re-evaluate held background views after a page leaves picture in picture.
    func updateHeld() {
        settle()
        superview?.needsLayout = true
    }

    func keep(_ page: NSView) {
        guard page.superview === self else {
            return
        }
        parting = page
    }

    func letGo(_ page: NSView) {
        guard parting === page else {
            return
        }
        parting = nil
        if page.superview === self, page !== wanted {
            if Self.shouldHold(page) {
                hold(page)
                return
            }
            SecureInput.resign(page)
            page.removeFromSuperview()
            SecureInput.scheduleRelease()
        }
        page.alphaValue = 1
    }

    /// The Web Inspector each page off show had docked beside it. WebKit
    /// docks it once, on show; a page coming back without it was laid out
    /// short, beside an empty space. Weak both ways: a closed tab's page
    /// takes its entry with it, and an inspector is kept by WebKit while it
    /// is open, never by this.
    private static let docks = NSMapTable<NSView, NSView>.weakToWeakObjects()

    /// Round, as the page's card is (see CardEdge): the web view is cut to
    /// the corners by this view's own layer, which a clip of SwiftUI's isn't
    /// always carried down to.
    var corner: CGFloat = 0 {
        didSet {
            guard corner != oldValue, !cardDriven else {
                return
            }
            wantsLayer = true
            layer?.cornerRadius = corner
            layer?.cornerCurve = .continuous
            layer?.masksToBounds = corner > 0
        }
    }

    /// The window's page card, once the window drives it (ContentView's
    /// CardClip): the card can be smaller than the page while ⌘S moves the
    /// column, the page laid out once at its new size and the card closing
    /// in or opening out over it, and a clip of SwiftUI's never reached the
    /// web view, which ran past the window's edge with its round corners.
    /// So the card is cut here, frame by frame: by the layer's own round
    /// corners when it is the whole page, as at rest, and by a mask its
    /// size, from the page's top corner, while it is smaller.
    private var cardDriven = false
    /// The card's size, asked whenever this view is cut to it; nil is the
    /// card at rest, the whole of the page.
    private var cardSize: (() -> CGSize)?
    /// How much smaller than this view the card is, across and down.
    private var cardShort = CGSize.zero
    private var cardCorner: CGFloat = 0
    /// The row above the page inside the card (Toolbar): only the bottom
    /// corners round.
    private var cardSquareTop = false
    /// Made once and kept: no layer is made while the card moves.
    private lazy var cardMask: CALayer = {
        let mask = CALayer()
        mask.backgroundColor = NSColor.black.cgColor
        mask.cornerCurve = .continuous
        return mask
    }()

    func clip(card: (() -> CGSize)?, corner: CGFloat, squareTop: Bool = false) {
        cardDriven = true
        cardSize = card
        cardShort = .zero
        cardCorner = corner
        cardSquareTop = squareTop
        // Cut once this view is laid out in this same pass, where it is
        // put for this frame: cut before, under Reduce Motion, the page was
        // cut to its new card a frame before it moved there.
        needsLayout = true
    }

    /// Cut by a stage of two pages, which works out each page's share.
    func clip(short: CGSize, corner: CGFloat, squareTop: Bool = false) {
        cardDriven = true
        cardSize = nil
        cardShort = short
        cardCorner = corner
        cardSquareTop = squareTop
        applyCard()
    }

    private func applyCard() {
        guard cardDriven else {
            return
        }
        if let card = cardSize?() {
            cardShort = CGSize(width: max(0, bounds.width - card.width), height: max(0, bounds.height - card.height))
        }
        wantsLayer = true
        guard let layer else {
            return
        }
        // The page's bottom is the layer's minimum y unless the view is
        // flipped, and so are its bottom corners.
        let bottom: CACornerMask = isFlipped ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        let corners: CACornerMask = cardSquareTop ? bottom : [
            .layerMinXMinYCorner,
            .layerMaxXMinYCorner,
            .layerMinXMaxYCorner,
            .layerMaxXMaxYCorner,
        ]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if cardShort.width < 0.25, cardShort.height < 0.25 {
            if layer.mask != nil {
                layer.mask = nil
            }
            layer.cornerRadius = cardCorner
            layer.cornerCurve = .continuous
            layer.maskedCorners = corners
            layer.masksToBounds = cardCorner > 0
        } else {
            layer.cornerRadius = 0
            layer.masksToBounds = false
            let size = CGSize(
                width: max(0, bounds.width - cardShort.width),
                height: max(0, bounds.height - cardShort.height)
            )
            cardMask.cornerRadius = cardCorner
            cardMask.maskedCorners = corners
            cardMask.frame = CGRect(
                x: 0,
                y: isFlipped ? 0 : bounds.height - size.height,
                width: size.width,
                height: size.height
            )
            if layer.mask !== cardMask {
                layer.mask = cardMask
            }
        }
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        applyCard()
        if let wanted,
           window != nil,
           wanted.alphaValue >= 1,
           subviews.count == 1,
           subviews[0] === wanted,
           landing == nil,
           parting == nil,
           awayFromHere == nil,
           leftFullScreen == nil,
           calls.isEmpty,
           ((wanted as? WKWebView)?.fullscreenState ?? .notInFullscreen) == .notInFullscreen {
            if wanted.frame != bounds {
                wanted.frame = bounds
            }
        } else {
            settle()
            fitInspectors()
        }
        // The glass under the window leaves the page out only while it
        // stands still (GlassPanes).
        if GlassPanes.hasPanes(in: window) {
            GlassPanes.unsettle(window)
        }
    }

    /// WebKit docks an inspector beside the page in this view, but clips it
    /// to the window's contentLayoutRect, below the title bar. As the stage
    /// runs up under the hidden title bar, a side-docked inspector was left
    /// with a strip of the window's background above its tab bar. It fills
    /// the stage's height here; docked underneath it already does and keeps
    /// its height. WebKit lays it out again whenever the window's
    /// contentLayoutRect or the page's frame changes, so the frame is
    /// followed rather than only laid out once.
    private func fitInspector(_ view: NSView) {
        guard view.superview === self, Self.isInspector(view) else {
            return
        }
        let frame = view.frame
        // A bottom dock spans the whole stage across; a side dock is narrower.
        guard frame.width < bounds.width - 0.5 else {
            return
        }
        let full = CGRect(x: frame.minX, y: bounds.minY, width: frame.width, height: bounds.height)
        if frame != full {
            view.frame = full
        }
    }

    private func fitInspectors() {
        for view in subviews where Self.isInspector(view) {
            fitInspector(view)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitInspectors()
    }

    @objc private func inspectorMoved(_ note: Notification) {
        guard let view = note.object as? NSView else {
            return
        }
        fitInspector(view)
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        guard Self.isInspector(subview) else {
            return
        }
        subview.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(inspectorMoved(_:)),
            name: NSView.frameDidChangeNotification,
            object: subview
        )
        fitInspector(subview)
    }

    /// A key the page didn't use, stopped here. WebKit gives such a key back
    /// to the view's superclass, which walks it up from the page, and the
    /// page's own view never sees it again: nothing in PageView is asked.
    /// Nothing above a page wants a plain key either, since Search's own are
    /// taken by the window's key monitor before the page sees them and the
    /// menus take theirs as key equivalents, so it goes all the way up and
    /// falls off the end of the responder chain, where macOS plays its
    /// "can't do that" sound. A page that reads the arrows itself without
    /// taking them from the page, as a game or a map does, beeped on every
    /// press (#402); Safari keeps them quiet. The stage is the page's frame,
    /// and the first thing of ours the key meets, so it stops here.
    override func keyDown(with event: NSEvent) {
        guard wanted != nil else {
            return super.keyDown(with: event)
        }
    }

    func show(_ page: NSView?) {
        if let page, page === parting {
            parting = nil
            page.alphaValue = 1
        }
        if let page, page === landing || page === awayFromHere {
            landing = nil
            landingSince = nil
            awayFromHere = nil
        }
        if let leaving = wanted, leaving !== page, let dock = subviews.first(where: Self.isInspector) {
            Self.docks.setObject(dock, forKey: leaving)
            dock.removeFromSuperview()
        }
        let chosen = page !== wanted
        if chosen, let leaving = wanted as? PageView {
            InWindowFullScreen.leave(leaving)
        }
        if chosen,
           let leaving = wanted as? WKWebView,
           leaving.fullscreenState != .notInFullscreen,
           subviews.contains(where: Self.isPlaceholder) {
            leftFullScreen = leaving
            awayFromHere = leaving
        }
        if leftFullScreen?.fullscreenState == .notInFullscreen {
            leftFullScreen = nil
        }
        wanted = page
        if chosen {
            bringHome()
        }
        settle()
    }

    /// The page wanted here, if WebKit's full-screen window has it and
    /// another tab was shown here in the meantime: its placeholder, kept
    /// under that tab, is all there is of it here. Or none is left at all.
    private var stranded: WKWebView? {
        guard let web = wanted as? WKWebView,
              web.fullscreenState != .notInFullscreen,
              (web as? PageView)?.usesInWindowFullScreen != true,
              web.superview !== self else {
            return nil
        }
        guard web === leftFullScreen || !subviews.contains(where: Self.isPlaceholder) else {
            return nil
        }
        return web
    }

    /// A tab whose video is still full screen in a Space of its own, chosen
    /// again from another tab. The window's chrome steps aside for a page
    /// filling the screen (see Tab.immersed), and here there is nothing to
    /// show and, with the column gone, nothing left to click. So the column
    /// stays whatever becomes of the video, and the page is taken back here
    /// once WebKit has let go of it, whenever that is.
    /// With Settings › Keep the window in use during full screen on, choosing
    /// the tab brings the video to the front and the page still comes back
    /// here whenever WebKit lets go of it.
    private func bringHome() {
        homecoming = nil
        guard let web = stranded else {
            return
        }
        homecoming = web.observe(\.fullscreenState, options: [.new]) { [weak self] web, _ in
            MainActor.assumeIsolated {
                guard let self else {
                    return
                }
                switch web.fullscreenState {
                case .notInFullscreen:
                    self.homecoming = nil
                    if self.leftFullScreen === web {
                        self.leftFullScreen = nil
                    }
                    self.settle()
                    // WebKit gave the keys back to a page in no window.
                    if let window = self.window, web.superview === self, window.firstResponder === window {
                        window.makeFirstResponder(web)
                    }
                case .inFullscreen:
                    // Chosen while still on its way in: only now is it there
                    // to come back from.
                    self.release(web)
                default:
                    break
                }
            }
        }
        release(web)
    }

    /// The column back, after this layout. And full screen ended, if it was
    /// from this window that the tab was chosen: from the video's own Space,
    /// a link it opened or a popup closing itself lands on the same tab, with
    /// the video still being watched, and it stays until it is left.
    /// With the window kept in use, making the video's window key takes
    /// macOS to its Space while the video stays full screen.
    private func release(_ web: WKWebView) {
        let keepsWindow = self.keepsWindow()
        guard !keepsWindow || web.fullscreenState == .inFullscreen else {
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.stranded === web else {
                return
            }
            if keepsWindow {
                if web.fullscreenState == .inFullscreen {
                    self.bringFront(web)
                }
                return
            }
            self.chromeBack(web)
            if self.window?.isKeyWindow == true {
                self.endFullScreen(web)
            }
        }
    }

    private func settle() {
        // A video filling the screen has its page lent to WebKit's own
        // window, with a placeholder left here in its place. The chrome
        // stepping aside lays this stage out again in that same moment, and
        // taking the page back then left the screen black with the sound
        // still playing. WebKit puts it back itself on the way out, at the
        // placeholder's frame: kept at this stage's size, the chrome having
        // come back before that (see Tab.immersed), the page comes home at
        // its own size and is laid out once.
        if let web = wanted as? WKWebView,
           web.fullscreenState != .notInFullscreen,
           (web as? PageView)?.usesInWindowFullScreen != true {
            for view in subviews where view !== web && Self.isPlaceholder(view) && view.frame != bounds {
                view.frame = bounds
            }
            // Nothing of its own here: the last tab's page, left as it was,
            // stood at its old size in a stage grown to the whole window,
            // with an empty band beside it where the column had been. Nor
            // the tab shown in front of it while it filled the screen.
            if homecoming != nil || Shared.prefs.keepsWindow {
                clearUnwanted()
            }
            return
        }

        clearUnwanted()
        placeWanted()
    }

    /// Anything here that isn't wanted, out. Only ever what is actually
    /// ours: a page may be somewhere else on purpose. Except the Web
    /// Inspector docked beside the page: WebKit puts it here, next to the
    /// web view, and shrinks the page to make room. Taken out on the next
    /// resize, it left the page shrunk beside nothing (#91).
    private func clearUnwanted() {
        let docked = inspecting
        // A placeholder is only ever kept for a page still on its way into,
        // in or out of full screen: where WebKit brings it home. With none
        // such, nor a page just home that WebKit is still painting, it is a
        // picture left behind, whatever path left it, and it goes.
        let overdue = landingOverdue
        let homeHere = awayFromHere.map { $0.superview === self } ?? false
        let stale = !anyPageAway() && (!homeHere || overdue)
        var landed = false
        for view in subviews where view !== wanted && !(docked && Self.isInspector(view)) {
            if Self.isPlaceholder(view), stale {
                view.removeFromSuperview()
                continue
            }
            // Another tab in front while this page fills the screen: WebKit
            // brings the page home to its placeholder, so that stays, under
            // the tab in front, and so does the page on its way back. Taken
            // away, it left WebKit nowhere to put the page as it came out of
            // full screen — ⌃Tab and ⌘1–⌘9 end it as they leave (#1042) —
            // and the tab came back white, the video out of it (idea 936).
            // Once home it is put away as any tab behind is (see the
            // fullscreenState watch in Tab.build).
            if Self.isPlaceholder(view) {
                continue
            }
            if let page = view as? WKWebView, page.fullscreenState != .notInFullscreen {
                // A tab switched away from while entering still needs a
                // frame to finish entry before WebKit can take it out again.
                if (page as? PageView)?.usesInWindowFullScreen == true {
                    hold(page)
                }
                continue
            }
            // Unseen, and still drawn: WebKit asks whether its view is in a
            // window and not hidden, not whether anything shows of it.
            if view === parting {
                SecureInput.resign(view)
                view.alphaValue = 0
                SecureInput.scheduleRelease()
                continue
            }
            if Self.shouldHold(view) {
                hold(view)
                continue
            }
            // Home from full screen behind the tab on show, its placeholder
            // still here: left in the window, unseen, to paint (see landing).
            if let page = view as? WKWebView,
               page === awayFromHere,
               subviews.contains(where: Self.isPlaceholder),
               !overdue {
                land(page)
                continue
            }
            if view === landing {
                landed = true
                landing = nil
                landingSince = nil
            }
            if view === awayFromHere {
                awayFromHere = nil
            }
            SecureInput.resign(view)
            view.removeFromSuperview()
            SecureInput.scheduleRelease()
        }
        // WebKit gave the keys back to the page that came home; gone again,
        // they go to the page on show.
        if landed, let window, let wanted, wanted.superview === self, window.firstResponder === window {
            window.makeFirstResponder(wanted)
        }
        // Calls that ended, or pages that went elsewhere, are watched no more.
        for (key, watch) in calls {
            guard let web = watch.web, web.superview === self, web !== wanted, Self.onCall(web) else {
                watch.stop()
                calls[key] = nil
                continue
            }
        }
    }

    private func placeWanted() {
        guard let wanted, window != nil else {
            return
        }
        let docked = inspecting
        if wanted.superview === self,
           wanted.alphaValue == 0,
           wanted !== parting,
           (wanted as? PageView)?.unpainted != true {
            // Back from being kept for its call: seen again, and over the
            // others — the order of a view's subviews, changed without
            // taking anything out of the window.
            wanted.alphaValue = 1
            sortSubviews({ a, b, context in
                guard let context else {
                    return .orderedSame
                }
                let front = Unmanaged<NSView>.fromOpaque(context).takeUnretainedValue()
                if a === front {
                    return .orderedDescending
                }
                if b === front {
                    return .orderedAscending
                }
                return .orderedSame
            }, context: Unmanaged.passUnretained(wanted).toOpaque())
        }
        if wanted.superview !== self {
            // A web view can have only one superview, so taking it back is how
            // it is taken back.
            wanted.removeFromSuperview()
            // Seen — unless it has yet to draw, and would be seen white.
            wanted.alphaValue = (wanted as? PageView)?.unpainted == true ? 0 : 1
            addSubview(wanted)
            if docked, let dock = Self.docks.object(forKey: wanted) {
                addSubview(dock, positioned: .below, relativeTo: wanted)
            }
            Self.docks.removeObject(forKey: wanted)
            // Full size, which WebKit, with its inspector back, cuts down to
            // make room for it again at the stage's size now.
            wanted.frame = bounds
            // A web view coming back into a window sometimes keeps the last
            // picture it had — which, after a while out of one, is nothing.
            // Asking it to draw again is cheap and is what brings it back.
            wanted.needsLayout = true
            wanted.needsDisplay = true
            wanted.layer?.setNeedsDisplay()
        }
        // With the inspector docked, WebKit lays the page and it out side by
        // side as this view changes size; setting the page's frame here would
        // cover the inspector.
        if !(docked && subviews.contains(where: Self.isInspector)) {
            wanted.frame = bounds
        }
    }

    /// A page on a call or in macOS picture in picture, kept: unseen, at the
    /// stage's size, and never the one the keys go to. Out of the window, a
    /// page loses the keys by itself; kept in it, a page that had them would
    /// go on taking what you type in the tab in front.
    private func hold(_ view: NSView) {
        view.alphaValue = 0
        if !(inspecting && subviews.contains(where: Self.isInspector)) {
            view.frame = bounds
        }
        SecureInput.resign(view)
        SecureInput.scheduleRelease()
        guard Self.onCall(view) else {
            return
        }
        let key = ObjectIdentifier(view)
        guard calls[key]?.web !== view, let web = view as? WKWebView else {
            return
        }
        calls[key]?.stop()
        calls[key] = CallWatch(web) { [weak self] in self?.settle() }
    }

    /// A page come home from full screen, kept: unseen, and never the one
    /// the keys or a click go to. Looked at again once its time is up.
    private func land(_ page: WKWebView) {
        page.alphaValue = 0
        if let window,
           let responder = window.firstResponder as? NSView,
           responder === page || responder.isDescendant(of: page) {
            if let wanted,
               wanted.superview === self {
                window.makeFirstResponder(wanted)
            } else {
                window.makeFirstResponder(nil)
            }
        }
        guard landing !== page else {
            return
        }
        landing = page
        landingSince = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.landingLimit + 0.05) { [weak self] in
            self?.needsLayout = true
        }
    }

    /// Whether any tab's page is in, or on its way into or out of, WebKit's
    /// full screen: the only time a placeholder stands for something. A
    /// closed tab's page is no tab's: its placeholder stood for nothing, and
    /// stayed under every blank tab until Search was quit. The tests' too.
    var anyPageAway: () -> Bool = {
        Browsers.all.contains {
            $0.tabs.contains { tab in
                guard let web = tab.built else {
                    return false
                }
                return !web.usesInWindowFullScreen && web.fullscreenState != .notInFullscreen
            }
        }
    }

    /// Whether the page come home has waited too long for WebKit.
    private var landingOverdue: Bool {
        guard let landingSince else {
            return false
        }
        return Date().timeIntervalSince(landingSince) >= Self.landingLimit
    }

    /// WebKit's placeholder gone: the page that came home is put away.
    override func willRemoveSubview(_ subview: NSView) {
        super.willRemoveSubview(subview)
        if Self.isInspector(subview) {
            NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: subview)
        }
        // Not while this stage itself goes: a view being let go of takes its
        // subviews out, and can't be referred to, even weakly, any more.
        guard window != nil, Self.isPlaceholder(subview) else {
            return
        }
        DispatchQueue.main.async { [weak self] in self?.needsLayout = true }
    }

    /// Nothing reaches a page kept unseen: a click, a scroll or a drop
    /// there goes to the page on show.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if let parting, let hit, hit === parting || hit.isDescendant(of: parting) {
            return nil
        }
        if let landing, landing !== wanted, let hit, hit === landing || hit.isDescendant(of: landing) {
            guard let wanted, wanted.superview === self else {
                return nil
            }
            return wanted.hitTest(convert(point, from: superview))
        }
        if let hit,
           let held = subviews
               .first(where: { (holdsCall($0) || holdsPictureInPicture($0)) && (hit === $0 || hit.isDescendant(of: $0)) }),
           held !== wanted {
            guard let wanted, wanted.superview === self else {
                return nil
            }
            return wanted.hitTest(convert(point, from: superview))
        }
        if hit === self, wanted == nil, hasHeldPictureInPicture {
            return nil
        }
        return hit
    }

    /// Whether the page on show has its Web Inspector up. WebKit answers only
    /// through names outside its public framework, asked for before use (see
    /// Inspector.swift).
    private var inspecting: Bool {
        guard let web = wanted as? WKWebView else {
            return false
        }
        let get = NSSelectorFromString("_inspector")
        guard web.responds(to: get),
              let inspector = web.perform(get)?.takeUnretainedValue() as? NSObject else {
            return false
        }
        let visible = NSSelectorFromString("isVisible")
        guard inspector.responds(to: visible) else {
            return false
        }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(inspector.method(for: visible), to: Getter.self)(inspector, visible)
    }

    /// What WebKit leaves in a page's place while it fills the screen.
    private static func isPlaceholder(_ view: NSView) -> Bool {
        String(describing: type(of: view)).contains("FullScreenPlaceholder")
    }

    private static func isInspector(_ view: NSView) -> Bool {
        String(describing: type(of: view)).hasPrefix("WKInspector")
    }
}

/// Tells a stage when a page it keeps for its call stops capturing, so the
/// page leaves the window as any tab behind does. WebKit's camera and
/// microphone states are public and observable; its screen's is asked for
/// by name, only where it answers to it.
final class CallWatch: NSObject {
    private static let keys = ["cameraCaptureState", "microphoneCaptureState", "_displayCaptureState"]
    private(set) weak var web: WKWebView?
    private var watching: [String] = []
    private let changed: () -> Void

    init(_ web: WKWebView, changed: @escaping () -> Void) {
        self.web = web
        self.changed = changed
        super.init()
        for key in Self.keys where key.hasPrefix("_") == false || web.responds(to: NSSelectorFromString(key)) {
            web.addObserver(self, forKeyPath: key, options: [], context: nil)
            watching.append(key)
        }
    }

    func stop() {
        if let web {
            for key in watching {
                web.removeObserver(self, forKeyPath: key)
            }
        }
        watching = []
    }

    deinit { stop() }

    override func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        DispatchQueue.main.async { [weak self] in self?.changed() }
    }
}

/// Hands back the NSWindow once there is one. SwiftUI has no opinion about
/// traffic lights or title bars, and both need settling by hand here.
struct WindowSetup: NSViewRepresentable {
    let ready: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        Probe(ready: ready)
    }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Probe: NSView {
        let ready: (NSWindow) -> Void

        init(ready: @escaping (NSWindow) -> Void) {
            self.ready = ready
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError()
        }

        /// Here only to learn the window, never to be clicked: set behind or
        /// over something that spans the whole window — Fold's layer does,
        /// since its band runs along the top — a view that answered would
        /// take every click meant for the page and the tabs.
        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else {
                return
            }
            // The window is still being put together at this point; anything
            // set now gets overwritten a moment later. Only if the view is
            // still in it then: a window traded away again in the meantime
            // (Browsers.rehost) belongs to another browser's view by now.
            DispatchQueue.main.async {
                if self.window === window {
                    self.ready(window)
                }
            }
        }
    }
}

/// Drag to move, double-click to fill the screen. Lifted from the canvas app —
/// with the title bar hidden the interface swallows the clicks a title bar
/// would have handled, and they have to be put back.
struct DragStrip: NSViewRepresentable {
    /// How much of the leading edge belongs to the tabs. A representable is a
    /// real view sitting under everything SwiftUI draws on top of it, and a
    /// real view takes the click first — so the run the tabs occupy is refused
    /// here and falls through to them.
    var reserved: CGFloat = 0
    /// How much of the top belongs to whatever is drawn there, measured from
    /// the top edge. The column of tabs uses this the way the strip uses the
    /// leading run.
    var below: CGFloat = 0
    /// The run at the trailing end that belongs to a button.
    var trailing: CGFloat = 0
    /// How tall the things in the reserved runs are, centred in the strip:
    /// above and below them the strip is title bar again, where a press
    /// moves the window and a double-click does what a title bar's does.
    /// Nil, the runs are theirs all the way up and down. The tabs are 28
    /// points in a 52-point strip, and the 12 above and below each were the
    /// one stretch of the top of the window nothing could take hold of.
    var band: CGFloat? = nil
    /// Stands in for the title bar's own double-click, in a strip that is
    /// empty tab-row rather than title bar: the empty space below or after
    /// the tabs, where a double-click opens a new tab instead of zooming the
    /// window.
    var onDoubleClick: (() -> Void)? = nil
    /// What a right-click on the strip brings up, if anything: the
    /// column's own menu (ColumnMenu), made when it is asked for.
    var menu: (() -> NSMenu?)? = nil
    /// The strip lies over a page (Fold's band along the top): what the page
    /// has to press there, a field, a button, a link, text, takes the press
    /// itself, and the strip moves the window only over the rest (idea 928).
    var overPage = false
    /// Whether a press-drag on the strip moves the window: not in the empty
    /// column under the tabs with Settings' Move the window by its top
    /// only (#2475).
    var moves = true
    /// A right-click asked about by the bench (`columnmenu`), where there
    /// is no event: the strips answer the hit test as they would for one.
    @MainActor static var probingRightClick = false

    /// Whether the pointer at `point` (in the window's coordinates) is over
    /// something in the title bar a press would pick up rather than the
    /// window: what a press there would land on is neither a strip, which
    /// moves the window itself, nor the title bar's own (the lights).
    /// Below the title bar macOS never drags the window, so nothing there.
    @MainActor static func holdsWindow(at point: NSPoint, in window: NSWindow) -> Bool {
        guard !window.styleMask.contains(.fullScreen), let frame = window.contentView?.superview else {
            return false
        }
        let bar = window.standardWindowButton(.closeButton)?.superview?.superview
        let band = bar.map(\.frame.height) ?? (window.frame.height - window.contentLayoutRect.height)
        guard point.y >= window.frame.height - band else {
            return false
        }
        guard let hit = frame.hitTest(frame.convert(point, from: nil)) else {
            return false
        }
        if hit is Strip {
            return false
        }
        if let bar, hit.isDescendant(of: bar) {
            return false
        }
        return true
    }

    /// See Strip.hover: for the bench.
    @MainActor static func hover(_ window: NSWindow, at point: NSPoint) -> Bool {
        Strip.hover(window, at: point)
    }

    func makeNSView(context: Context) -> Strip {
        Strip()
    }

    func updateNSView(_ view: Strip, context: Context) {
        view.reserved = reserved
        view.below = below
        view.trailing = trailing
        view.band = band
        view.onDoubleClick = onDoubleClick
        view.rightMenu = menu
        view.overPage = overPage
        view.moves = moves
    }

    final class Strip: NSView {
        var reserved: CGFloat = 0 {
            didSet {
                if reserved != oldValue {
                    aimCursor()
                }
            }
        }
        var below: CGFloat = 0 {
            didSet {
                if below != oldValue {
                    aimCursor()
                }
            }
        }
        var trailing: CGFloat = 0 {
            didSet {
                if trailing != oldValue {
                    aimCursor()
                }
            }
        }
        var band: CGFloat? {
            didSet {
                if band != oldValue {
                    aimCursor()
                }
            }
        }

        /// Whether `inside` (the strip's own, from the bottom) is in a
        /// reserved run's band: theirs, not the strip's.
        private func reservedAt(_ inside: NSPoint) -> Bool {
            guard inside.x < reserved || inside.x > bounds.width - trailing else {
                return false
            }
            guard let band else {
                return true
            }
            return abs(inside.y - bounds.height / 2) <= band / 2
        }
        var onDoubleClick: (() -> Void)?
        var rightMenu: (() -> NSMenu?)?
        var overPage = false {
            didSet {
                if !overPage {
                    passing = []
                }
            }
        }
        var moves = true

        /// Where, in the window's coordinates, the page under the band has
        /// something of its own to press: the field, button, link or text the
        /// pointer was last over, as the page said (see PageUnder). The
        /// strip leaves those to the page. Amazon's search box lies flush
        /// with the top of its page, and a press-drag to select its text
        /// moved the window instead (idea 928); Arc selects the text.
        var passing: [NSRect] = [] {
            didSet {
                if passing != oldValue {
                    aimCursor()
                }
            }
        }
        /// The point a question to the page is out for, and the one asked
        /// for while it was, to ask next: one at a time, however fast the
        /// pointer moves.
        private var asking = false
        private var askNext: NSPoint?
        /// The page `passing` belongs to, which the press is handed to.
        weak var page: WKWebView?

        private var pressed: NSEvent?
        private var moved = false
        private var over = false
        /// How many strips the pointer is over, per window: the strips
        /// overlap (the corner's lies in the row's).
        private static var hovered: [ObjectIdentifier: Int] = [:]

        /// The strip moves the window and answers the double-click itself.
        /// Left to say yes, AppKit takes drags on too in the title bar the
        /// strip sits in. Double-clicks are claimed with our own click
        /// recognizer below: since idea 744 kept the window movable over the
        /// strip, AppKit's title bar double-click recognizer on NSThemeFrame
        /// fired alongside mouseUp, zooming twice (back to where it started)
        /// or zooming the window when double-clicking empty tab space for a
        /// new tab.
        override var mouseDownCanMoveWindow: Bool {
            false
        }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            installDoubleClick()
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            installDoubleClick()
        }

        private func installDoubleClick() {
            let recognizer = NSClickGestureRecognizer(target: self, action: #selector(handleDoubleClick(_:)))
            recognizer.numberOfClicksRequired = 2
            recognizer.delaysPrimaryMouseButtonEvents = false
            addGestureRecognizer(recognizer)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            let inside = convert(point, from: superview)
            guard !reservedAt(inside) else {
                return nil
            }
            if !passing.isEmpty,
               let page,
               let holder = page.superview,
               page.window === window,
               !page.isHiddenOrHasHiddenAncestor {
                let at = convert(inside, to: nil)
                // Handed to the page itself: let through, SwiftUI's window
                // answers for itself rather than for the page lying lower
                // than the band.
                if passing.contains(where: { $0.contains(at) }) {
                    return page.hitTest(holder.convert(at, from: nil))
                }
            }
            // A right-click over the rows, with a menu to give: the strip
            // lies behind them, so it is asked only where no row, heading
            // or button took it first — the gaps between them.
            let right = NSApp.currentEvent?.type == .rightMouseDown || DragStrip.probingRightClick
            // AppKit measures up from the bottom; the reservation is from the top.
            guard bounds.height - inside.y >= below || (right && rightMenu != nil) else {
                return nil
            }
            return super.hitTest(point)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            rightMenu?() ?? super.menu(for: event)
        }

        /// The window is not movable while the pointer is over something in
        /// the title bar a press would pick up — a tab, a button in the row:
        /// macOS starts a title bar's drag before the app sees the press, so
        /// a tab picked up in the row carried the window off unless the
        /// window was unmovable already (#668). Everywhere else it is
        /// movable, the strip's own empty run, the lights and everything
        /// under the title bar included, for Window › Move & Resize, tiling
        /// and window managers (#286). It was unmovable over the whole of
        /// every strip, the column of tabs included, and a window manager
        /// worked from the title bar — Swish's swipes are made there — found
        /// a window that said it couldn't be moved (idea 744).
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas {
                removeTrackingArea(area)
            }
            addTrackingArea(NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                owner: self
            ))
        }

        override func mouseEntered(with event: NSEvent) {
            aim(event.locationInWindow)
        }
        override func mouseMoved(with event: NSEvent) {
            aim(event.locationInWindow)
        }
        override func mouseExited(with event: NSEvent) {
            hold(false)
            passing = []
            aimed = nil
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            hold(false)
            super.viewWillMove(toWindow: newWindow)
        }

        private func aim(_ point: NSPoint) {
            guard let window else {
                return
            }
            if overPage {
                ask(point)
            }
            aimed = point
            hold(DragStrip.holdsWindow(at: point, in: window))
        }

        /// Where the pointer was last over the band: the page's answer comes
        /// after the move that asked for it, and the window is held or let
        /// go again by it there, for a press that comes before any next move.
        private var aimed: NSPoint?

        /// Asks the page under `point` (the window's) whether it has
        /// something to press there, and keeps the answer in `passing`.
        /// Asked as the pointer moves over the band, so the answer is there
        /// before the press; a page that has nothing there, or no page, and
        /// the band is title bar.
        private func ask(_ point: NSPoint) {
            guard !asking else {
                askNext = point
                return
            }
            guard let window, PageUnder.web(in: window, at: point) != nil else {
                passing = []
                page = nil
                return
            }
            asking = true
            PageUnder.ask(in: window, at: point) { [weak self] web, rect in
                guard let self else {
                    return
                }
                self.asking = false
                if let web, let rect {
                    self.page = web
                    self.passing = [rect]
                } else {
                    self.passing = []
                }
                if let aimed = self.aimed, let window = self.window, self.askNext == nil {
                    self.hold(DragStrip.holdsWindow(at: aimed, in: window))
                }
                if let next = self.askNext {
                    self.askNext = nil
                    self.ask(next)
                }
            }
        }

        private func hold(_ on: Bool) {
            guard let window, on != over else {
                return
            }
            over = on
            let id = ObjectIdentifier(window)
            let count = max(0, (Strip.hovered[id] ?? 0) + (on ? 1 : -1))
            Strip.hovered[id] = count == 0 ? nil : count
            window.isMovable = Strip.movable(window)
        }

        /// What AppKit itself said, in the last hover, of a single press
        /// there: that it would move the window (for the bench).
        static var titleDrag: Bool?

        /// AppKit's own word on whether a single press at `point` starts the
        /// window's drag, where it gives one (a private method: the bench
        /// only).
        static func appKitDrags(_ window: NSWindow, at point: NSPoint) -> Bool? {
            let sel = NSSelectorFromString("_shouldStartWindowDragForEvent:")
            guard window.responds(to: sel),
                  let press = NSEvent.mouseEvent(
                      with: .leftMouseDown,
                      location: point,
                      modifierFlags: [],
                      timestamp: ProcessInfo.processInfo.systemUptime,
                      windowNumber: window.windowNumber,
                      context: nil,
                      eventNumber: 0,
                      clickCount: 1,
                      pressure: 1
                  )
            else {
                return nil
            }
            typealias Ask = @convention(c) (AnyObject, Selector, NSEvent) -> Bool
            return unsafeBitCast(window.method(for: sel), to: Ask.self)(window, sel, press)
        }

        /// Windows whose page has something to press under the pointer in
        /// AppKit's title bar, below every strip (see holdForPage).
        private static var pageHeld: Set<ObjectIdentifier> = []

        /// The page in a window's title bar: where the pointer is there (nil
        /// once it has left), whether a question to the page is out and for
        /// where, and the page's last answer, in the window's coordinates,
        /// and where it was asked for.
        private struct Zone {
            var at: NSPoint?
            var asking = false
            var asked: NSPoint?
            var box: NSRect?
            var answered: NSPoint?

            /// Held where the last answer says the page has something, and
            /// wherever the page has not answered yet: Amazon's page, busy,
            /// took longer than a moving pointer to answer (bench, hidden,
            /// over 0.4 s), and a press in that time is the page's rather
            /// than the window's. Let go only where the page said it has
            /// nothing.
            func holds(_ point: NSPoint) -> Bool {
                box?.contains(point) == true || answered != point
            }
        }
        private static var zones: [ObjectIdentifier: Zone] = [:]

        private static func setHeld(_ on: Bool, _ window: NSWindow) {
            let id = ObjectIdentifier(window)
            guard on != pageHeld.contains(id) else {
                return
            }
            if on {
                pageHeld.insert(id)
            } else {
                pageHeld.remove(id)
            }
            window.isMovable = movable(window)
        }

        /// Movable unless the pointer is over a strip's held part or over the
        /// page in the title bar.
        static func movable(_ window: NSWindow) -> Bool {
            let id = ObjectIdentifier(window)
            return hovered[id] == nil && !pageHeld.contains(id)
        }

        /// The page in the title bar. With the tabs in the column the page
        /// goes up to the window's top, and AppKit takes the top 32 points of
        /// a window with a see-through title bar as title bar: a single press
        /// anywhere there, on whatever view, starts the window's drag, before
        /// the view under it hears of the press, while the window is movable
        /// (NSWindow _shouldStartWindowDragForEvent:: movable, see-through,
        /// not full screen, in the title bar's frame). Amazon's search box
        /// starts 11 points down its page, under the band (Fold.top, 12
        /// points), and most of it lay in those 32: a press-drag to select its
        /// text moved the window though the band handed its own part to the
        /// page (idea 935). So, as for a tab in the row (#668), the window is
        /// unmovable while the pointer is over what the page has to press
        /// there, asked of the page as the band asks it (PageUnder), at each
        /// move the page hears (PointerGate), and until the page has
        /// answered (Zone.holds). The last answer holds the window at once
        /// while the pointer stays over the same thing; over empty page,
        /// once the page has said so, the window is movable, for window
        /// managers (idea 744), as over the band.
        static func holdForPage(_ page: NSView, at point: NSPoint) {
            guard let window = page.window else {
                return
            }
            let id = ObjectIdentifier(window)
            var inside = false
            if point.y >= window.contentLayoutRect.maxY,
               !window.styleMask.contains(.fullScreen),
               let frame = window.contentView?.superview,
               let hit = frame.hitTest(frame.convert(point, from: nil)) {
                inside = hit === page || hit.isDescendant(of: page)
            }
            var zone = zones[id] ?? Zone()
            guard inside else {
                if zone.at != nil {
                    zone.at = nil
                    zones[id] = zone
                }
                setHeld(false, window)
                return
            }
            zone.at = point
            zones[id] = zone
            setHeld(zone.holds(point), window)
            askZone(window)
        }

        /// Asks the page about where the pointer is in its title bar, one
        /// question at a time, and holds or lets go the window by the answer.
        private static func askZone(_ window: NSWindow) {
            let id = ObjectIdentifier(window)
            guard var zone = zones[id], !zone.asking, let at = zone.at else {
                return
            }
            zone.asking = true
            zone.asked = at
            zones[id] = zone
            PageUnder.ask(in: window, at: at) { [weak window] _, box in
                guard var zone = zones[id] else {
                    return
                }
                zone.asking = false
                zone.box = box
                zone.answered = zone.asked
                zones[id] = zone
                guard let window else {
                    zones[id] = nil
                    return
                }
                guard let now = zone.at else {
                    return
                }
                setHeld(zone.holds(now), window)
                if now != zone.asked {
                    askZone(window)
                }
            }
        }

        /// The pointer has left the page: nothing of it holds the window.
        static func releaseForPage(_ window: NSWindow?) {
            guard let window else {
                return
            }
            let id = ObjectIdentifier(window)
            zones[id]?.at = nil
            setHeld(false, window)
        }

        /// The bench's hover (`hit … hover`): the pointer put at `point` over
        /// every strip under it, whether the window is movable then, and the
        /// pointer taken away again. A hidden probe's window has no pointer.
        static func hover(_ window: NSWindow, at point: NSPoint) -> Bool {
            var under: [Strip] = []
            func walk(_ view: NSView) {
                if let strip = view as? Strip,
                   !strip.isHiddenOrHasHiddenAncestor,
                   strip.bounds.contains(strip.convert(point, from: nil)) {
                    under.append(strip)
                }
                for sub in view.subviews {
                    walk(sub)
                }
            }
            var pages: [NSView] = []
            func pagesUnder(_ view: NSView) {
                if view is PageView,
                   !view.isHiddenOrHasHiddenAncestor,
                   view.bounds.contains(view.convert(point, from: nil)) {
                    pages.append(view)
                }
                for sub in view.subviews {
                    pagesUnder(sub)
                }
            }
            if let frame = window.contentView?.superview {
                walk(frame)
                pagesUnder(frame)
            }
            for strip in under {
                strip.aim(point)
            }
            for page in pages {
                holdForPage(page, at: point)
            }
            let movable = window.isMovable
            titleDrag = appKitDrags(window, at: point)
            for strip in under {
                strip.hold(false)
                strip.aimed = nil
            }
            releaseForPage(window)
            return movable
        }

        /// A title bar's pointer is the arrow. The strip had no say in it,
        /// so the I-beam a page or a field last set came along onto the
        /// title bar and stayed through the whole drag of the window (#1094).
        /// Only over the run the strip takes clicks in (see hitTest).
        override func resetCursorRects() {
            let room = NSRect(
                x: reserved,
                y: 0,
                width: max(0, bounds.width - trailing - reserved),
                height: max(0, bounds.height - below)
            )
            // Not over what the page takes (see passing): its own pointer there.
            var runs = [room]
            for pass in passing.map({ convert($0, from: nil) }) {
                runs = runs.flatMap { run -> [NSRect] in
                    guard run.intersects(pass) else {
                        return [run]
                    }
                    return [
                        NSRect(x: run.minX, y: run.minY, width: max(0, pass.minX - run.minX), height: run.height),
                        NSRect(x: pass.maxX, y: run.minY, width: max(0, run.maxX - pass.maxX), height: run.height),
                    ]
                }
            }
            for run in runs where run.width > 0 && run.height > 0 {
                addCursorRect(run, cursor: .arrow)
            }
            // Above and below the reserved runs' band, the whole width.
            guard let band, below == 0 else {
                return
            }
            let edge = max(0, (bounds.height - band) / 2)
            guard edge > 0 else {
                return
            }
            addCursorRect(NSRect(x: 0, y: 0, width: bounds.width, height: edge), cursor: .arrow)
            addCursorRect(NSRect(x: 0, y: bounds.height - edge, width: bounds.width, height: edge), cursor: .arrow)
        }

        private func aimCursor() {
            window?.invalidateCursorRects(for: self)
        }

        override func mouseDown(with event: NSEvent) {
            pressed = event
            moved = false
            NSCursor.arrow.set()
        }

        /// Here the window is let go for the one drag, handed to the system's
        /// own window drag so it snaps and tiles as any window does.
        override func mouseDragged(with event: NSEvent) {
            guard moves, let window, let pressed, !moved else {
                return
            }
            let dx = event.locationInWindow.x - pressed.locationInWindow.x
            let dy = event.locationInWindow.y - pressed.locationInWindow.y
            // A little slack, so a shaky click is still a click.
            if abs(dx) < 3 && abs(dy) < 3 {
                return
            }
            moved = true
            window.isMovable = true
            window.performDrag(with: pressed)
            window.isMovable = Strip.movable(window)
        }

        /// A double-click does what a title bar's does, unless this strip
        /// stands for empty tab row instead, in which case it opens a new
        /// tab, the same as the button it is standing in for. Claimed via
        /// NSClickGestureRecognizer rather than mouseUp so AppKit's own
        /// NSThemeFrame title bar recognizer does not fire on the same click
        /// while the window stays movable for window managers (idea 744).
        @objc private func handleDoubleClick(_ recognizer: NSClickGestureRecognizer) {
            guard !moved else {
                return
            }
            performDoubleClick(at: recognizer.location(in: self))
        }

        /// Runs the strip's double-click action at a point in the strip's own
        /// coordinates. Also called by `bench hit … double` on a hidden probe.
        func performDoubleClick(at inside: NSPoint) {
            guard let window else {
                return
            }
            // Above or below the tabs is title bar, not empty tab row.
            let onTabRow = onDoubleClick != nil && inside.x >= reserved && inside.x <= bounds.width - trailing
            switch DoubleClick.decide(
                onTabRow: onTabRow,
                likeTitleBar: Shared.prefs.tabRowDoubleClickLikeTitleBar,
                system: UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick")
            ) {
            case .newTab:
                onDoubleClick?()
            case .zoom:
                window.zoom(nil)
            case .minimize:
                window.miniaturize(nil)
            case .nothing:
                break
            }
        }
    }

    /// What a double-click on a strip does.
    enum DoubleClick: Equatable {
        case newTab, zoom, minimize, nothing

        /// On empty tab row, a new tab, unless Settings › Tabs › "Double-click
        /// beside the tabs acts as the title bar" is on (idea 1447); then,
        /// and anywhere else on the strip, what System Settings › Desktop &
        /// Dock says for a title bar (`AppleActionOnDoubleClick`). Unset or
        /// "Maximize" fills the screen.
        static func decide(onTabRow: Bool, likeTitleBar: Bool, system: String?) -> DoubleClick {
            if onTabRow && !likeTitleBar {
                return .newTab
            }
            switch system {
            case "Minimize":
                return .minimize
            case "None":
                return .nothing
            default:
                return .zoom
            }
        }
    }
}

/// What a page has under a point of the band along the top of the window
/// (see DragStrip.overPage): whether a press there is the page's.
enum PageUnder {
    /// The page shown under `point` (the window's), the topmost where
    /// pages lie over each other. Looked for among the window's views: a
    /// hit test through the band ends at SwiftUI's own view, which answers
    /// for everything drawn in it rather than for a page lying lower.
    @MainActor static func web(in window: NSWindow, at point: NSPoint) -> WKWebView? {
        guard let root = window.contentView?.superview ?? window.contentView else {
            return nil
        }
        var found: WKWebView?
        func walk(_ view: NSView) {
            guard !view.isHidden, view.alphaValue > 0.01 else {
                return
            }
            if let web = view as? WKWebView {
                if web.convert(web.bounds, to: nil).contains(point) {
                    found = web
                }
                return
            }
            for sub in view.subviews {
                walk(sub)
            }
        }
        walk(root)
        return found
    }

    /// Asks the page under `point` (the window's) what a press there is
    /// for, and hands back that page and the box of it, in the window's
    /// coordinates, or nil where the page has nothing (or there is no page).
    @MainActor static func ask(
        in window: NSWindow,
        at point: NSPoint,
        _ done: @escaping @MainActor (WKWebView?, NSRect?) -> Void
    ) {
        guard let web = web(in: window, at: point) else {
            done(nil, nil)
            return
        }
        let scale = max(0.01, web.magnification * web.pageZoom)
        let at = web.convert(point, from: nil)
        web.evaluateJavaScript(script(x: at.x / scale, y: at.y / scale), in: nil, in: Web.world) { [weak web] result in
            MainActor.assumeIsolated {
                guard let web, let box = try? result.get() as? [Double], box.count == 4 else {
                    done(nil, nil)
                    return
                }
                let rect = NSRect(
                    x: box[0] * scale,
                    y: box[1] * scale,
                    width: max(0, box[2] - box[0]) * scale,
                    height: max(0, box[3] - box[1]) * scale
                )
                done(web, web.convert(rect, to: nil))
            }
        }
    }

    /// The page's own answer, in its isolated world: the box, in CSS pixels
    /// of the viewport, of what at (x, y) a press is for — a field, a button,
    /// a link, something marked as one or with a hand for a pointer, a frame
    /// or a player, text that can be selected — or null for empty page,
    /// where the band may move the window.
    static func script(x: CGFloat, y: CGFloat) -> String {
        """
        (function (x, y) {
          var el = document.elementFromPoint(x, y);
          while (el && el.shadowRoot) {
            var deeper = el.shadowRoot.elementFromPoint(x, y);
            if (!deeper || deeper === el) break;
            el = deeper;
          }
          if (!el || el === document.documentElement || el === document.body) el = null;
          function box(e) { var r = e.getBoundingClientRect(); return [r.left, r.top, r.right, r.bottom]; }
          var takes = 'input,textarea,select,button,a[href],label,summary,iframe,embed,object,video,audio,canvas,' +
            '[contenteditable]:not([contenteditable="false"]),[role="button"],[role="link"],[role="textbox"],' +
            '[role="searchbox"],[role="combobox"],[role="tab"],[role="menuitem"],[role="checkbox"],[role="switch"],' +
            '[role="slider"],[draggable="true"],[onclick]';
          if (el) {
            var hit = el.closest(takes);
            if (hit) return box(hit);
            if (el.isContentEditable) return box(el);
            for (var e = el; e && e !== document.body; e = e.parentElement) {
              var c = getComputedStyle(e).cursor;
              if (c && c !== 'auto' && c !== 'default') return box(e);
            }
          }
          // Text: the character under the point, where it can be selected.
          var caret = document.caretRangeFromPoint ? document.caretRangeFromPoint(x, y) : null;
          var node = caret && caret.startContainer;
          if (node && node.nodeType === 3 && /\\S/.test(node.data)) {
            var holder = node.parentElement;
            if (holder && getComputedStyle(holder).userSelect !== 'none' && getComputedStyle(holder).webkitUserSelect !== 'none') {
              var span = document.createRange();
              span.selectNodeContents(node);
              var rects = span.getClientRects();
              for (var i = 0; i < rects.length; i++) {
                var r = rects[i];
                if (x >= r.left - 1 && x <= r.right + 1 && y >= r.top - 1 && y <= r.bottom + 1) return [r.left, r.top, r.right, r.bottom];
              }
            }
          }
          return null;
        })(\(x), \(y))
        """
    }
}

/// The three buttons as they look when the app is not the one you are using.
///
/// macOS does draw its own in that state, but in a light window they come out
/// nearly white on white — Apple's own choice, and the reason a pale window
/// looks like it has lost its controls while a dark one does not. So the
/// system's are put away and these are drawn in exactly their place, read from
/// the real buttons rather than guessed at.
///
/// It lives inside the title bar rather than in the window's content, because
/// the title bar draws above everything the app puts on screen.
final class RestingLights: NSView {
    /// Set again each time the title bar is laid out — every change of
    /// screen, key window or size — and redrawn only when they moved.
    var spots: [CGRect] = [] {
        didSet {
            guard spots != oldValue else {
                return
            }
            needsDisplay = true
            updateTrackingAreas()
        }
    }

    private var tracking: NSTrackingArea?

    /// The pointer over the buttons: macOS lights them up, colours and
    /// signs, even with the app in the background, and these drawn on top
    /// left grey circles over them, half covering what macOS drew (#1838,
    /// seen on Sequoia in every layout). They step aside while it is there.
    ///
    /// Where the pointer is comes from the screen's own reading, current
    /// whichever app is in front, and from the enter and exit the tracking
    /// area hands over: the window's own reading is the last event the app
    /// had, which with the app behind can be from before the pointer came,
    /// and the circles stayed over the lit buttons on Sequoia (#2484).
    override func draw(_ dirty: NSRect) {
        let pointer = window.map { convert($0.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil) }
        guard !over, RestingLights.drawn(spots: spots, pointer: pointer) else {
            return
        }
        Palette.NS.resting.setFill()
        for spot in spots {
            NSBezierPath(ovalIn: spot).fill()
        }
    }

    /// Whether the circles are drawn with the pointer at `pointer`: not
    /// while it is over the buttons, the gaps between them included, as
    /// macOS lights all three at once.
    static func drawn(spots: [CGRect], pointer: NSPoint?) -> Bool {
        guard let pointer, let group = Lights.hoverRect(spots) else {
            return true
        }
        return !group.contains(pointer)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        tracking = nil
        // A new area hands over its own enter; until then, the screen's reading.
        over = false
        guard let group = Lights.hoverRect(spots) else {
            return
        }
        let area = NSTrackingArea(rect: group, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    /// The pointer inside the buttons' group, as the tracking area said.
    private(set) var over = false {
        didSet {
            if over != oldValue {
                needsDisplay = true
            }
        }
    }
    /// Back with the app behind again: an exit missed while hidden is no
    /// reason to leave the buttons bare.
    override func viewDidUnhide() {
        super.viewDidUnhide()
        over = false
    }
    override func mouseEntered(with event: NSEvent) {
        over = true
        needsDisplay = true
    }
    override func mouseExited(with event: NSEvent) {
        over = false
        needsDisplay = true
    }

    /// Never in the way of a click: the real buttons are underneath, and they
    /// come back the moment the app does.
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
