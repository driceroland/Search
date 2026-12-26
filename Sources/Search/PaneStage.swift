import AppKit
import Combine
import SwiftUI
import WebKit

// Split View's stage, while the switch is on: one AppKit view that holds
// every page on screen, one to four, and is never rebuilt — not from one tab
// to the next, not from one page to two or more. Each page keeps a StageView of its
// own (see Stage.swift), so everything that stage learned about taking a
// page back holds here too. With the switch off none of this exists, and the
// window's stage is the one it always was.
//
// The dividers are this view's own: one between each two pages, each follows
// the pointer, lays the pages out as it goes, and tells the split once, when
// the button comes up. Nothing is
// published while it moves — not to the window, the row or the menus.

/// The stage, for SwiftUI. Its identity never changes; what it shows does.
struct PaneStageView: NSViewRepresentable {
    let tabs: [Tab]
    let split: TabSplit?
    let focused: Tab.ID?
    /// A divider let go: each lane's share, and with pages stacked each
    /// page's share of its lane (TabSplit.across).
    let commit: (UUID, [Double], [Double]?) -> Void
    let focus: (Tab) -> Void
    let frames: ([Tab.ID: CGRect]) -> Void
    let action: (PaneStage.Action) -> Void
    let hover: (Tab.ID?) -> Void
    var find: Browser? = nil
    /// The accounts hanging from the sign-in box the caret is in, if any.
    var accounts: (browser: Browser, asked: Browser.Suggesting)? = nil
    /// Apple Passwords' code card, hanging from the same box, if it is up.
    var pairing: (browser: Browser, pairing: Browser.ApplePairing)? = nil
    /// Each page's corners, as a card (see CardEdge).
    var corner: CGFloat = 0
    /// The top two square, under the rows above the page inside the card
    /// (Toolbar).
    var squareTop = false
    /// Room at the top of each page for its own toolbar (PaneToolbar).
    var paneHead: CGFloat = 0
    /// The page filling the screen, if one is (see SplitStage.immersed).
    var immersed: Tab.ID? = nil
    /// Leave the stage and its card ground clear so a full-window Home
    /// background shows seamlessly behind a blank tab (#1807).
    var transparent = false

    func makeNSView(context: Context) -> PaneStage { PaneStage() }

    func updateNSView(_ stage: PaneStage, context: Context) {
        stage.corner = corner
        stage.squareTop = squareTop
        stage.paneHead = paneHead
        stage.transparent = transparent
        stage.immersedID = immersed
        stage.onCommit = commit
        stage.onFocus = focus
        stage.onFrames = frames
        stage.onAction = action
        stage.onHover = hover
        stage.show(tabs, split: split, focused: focused)
        stage.showFind(find)
        stage.showAccounts(accounts)
        stage.showPairing(pairing)
    }
}

final class PaneStage: NSView {
    /// Each page's corners, as a card (see CardEdge): with the tabs down the
    /// side, each page on the stage is a card of its own, with the window's
    /// ground in the gutter between two.
    var corner: CGFloat = 0 {
        didSet {
            guard corner != oldValue else { return }
            for slot in slots { slot.corner = corner }
            paint()
            needsLayout = true
        }
    }
    /// The cards' top corners square, the rows above the page inside the
    /// card (Toolbar's CardHead) rounding the card's own above them; the
    /// page's edge along its top is the line between the rows and the page.
    /// Room at the top of each page for its own toolbar, which SplitStage
    /// draws there (PaneToolbar): the page starts under it, square-topped.
    var paneHead: CGFloat = 0 {
        didSet { if paneHead != oldValue { needsLayout = true } }
    }
    var squareTop = false {
        didSet {
            guard squareTop != oldValue else { return }
            paint()
            needsLayout = true
        }
    }
    /// Leave the stage clear while a full-window Home background paints
    /// behind a blank tab (#1807).
    var transparent = false {
        didSet {
            guard transparent != oldValue else { return }
            paint()
            needsLayout = true
        }
    }
    /// The ground under each page's card, a layer of the stage's own behind
    /// the page — never the page's, which is cut to its corners. It cast a
    /// soft shadow round the card, which read as a blurred grey ring where
    /// the white of the page met the window's grey: the card's edge is the
    /// slot's own hairline, one pixel wide, and nothing soft.
    private var shadows: [CALayer] = []

    /// The window's card as ⌘S moves the column (ContentView's CardClip):
    /// how much smaller it is than this stage, across and down from the
    /// top left, and its corners. The pages are laid out once at their new
    /// size and cut to the card on each frame, so their edges never run
    /// past the window's.
    private var cardSize: (() -> CGSize)?
    private var cardCorner: CGFloat?

    func clip(card: (() -> CGSize)?, corner: CGFloat) {
        cardSize = card
        cardCorner = corner
        // In this pass's layout, once the stage is where this frame has it
        // (see StageView.clip).
        needsLayout = true
    }

    /// Each page cut to the card, and its ground, edge and corners with it.
    private func applyCard() {
        guard let corner = cardCorner else { return }
        let cardShort = cardSize.map { size in
            let card = size()
            return CGSize(width: max(0, bounds.width - card.width), height: max(0, bounds.height - card.height))
        } ?? .zero
        let card = CGRect(x: 0, y: 0, width: max(0, bounds.width - cardShort.width),
                          height: max(0, bounds.height - cardShort.height))
        let whole = cardShort.width < 0.25 && cardShort.height < 0.25
        let hairline = 1 / max(1, window?.backingScaleFactor ?? 2)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, slot) in slots.enumerated() {
            let seen = slot.frame.intersection(card)
            let short = seen.isNull ? .zero
                : CGSize(width: slot.frame.width - seen.width, height: slot.frame.height - seen.height)
            // Only the pages along the top sit under the rows inside the
            // card; one stacked below another has its own round corners.
            slot.clip(short: short, corner: corner, squareTop: paneHead > 0 || (squareTop && slot.frame.minY < 0.5))
            // The edge would be cut on the card's far sides: none while
            // the card is short of the page, on an unused slot holding a PiP
            // view, or while a full-window Home background paints through.
            let activeSlot = index < tabs.count && shown(index)
            slot.layer?.borderWidth = corner > 0 && whole && activeSlot && !transparent ? hairline : 0
            if index < shadows.count {
                let shadow = shadows[index]
                if !seen.isNull { shadow.frame = seen }
                shadow.cornerRadius = corner
            }
        }
        CATransaction.commit()
    }
    var onCommit: ((UUID, [Double], [Double]?) -> Void)?
    var onFocus: ((Tab) -> Void)?
    /// Where each page is, from the top left, each time that changes — never
    /// while the divider is being dragged.
    var onFrames: (([Tab.ID: CGRect]) -> Void)?
    /// The divider's menu.
    var onAction: ((Action) -> Void)?
    /// The page under the pointer, as it changes; nil off the stage.
    var onHover: ((Tab.ID?) -> Void)?
    private var hovered: Tab.ID?

    enum Action { case swap, even, separate, closeBoth }

    /// Between the pages: room for the divider, and to keep it off the left
    /// page's scroll bar.
    static let gutter: CGFloat = 7
    /// Narrower than this, a page is no use: the pair shows the focused page
    /// alone until there is room again, and stays a pair.
    static let narrowest: CGFloat = 250
    /// And shorter than this, for pages one above the other.
    static let lowest: CGFloat = 160
    /// The least room a page has, across and down.
    static let least = CGSize(width: narrowest, height: lowest)
    /// How close to even the divider has to come to settle there.
    static let snap: CGFloat = 15
    /// And how far past it the pointer goes before it lets go.
    static let unsnap: CGFloat = 20

    fileprivate var tabs: [Tab] = []
    fileprivate var split: TabSplit?
    private var focused: Tab.ID?
    private var findBar: FindHost?
    private var findWidth: CGFloat?

    /// The controls belong to the stage so they stay above WebKit, below
    /// window panels, and follow every layout of the focused page.
    func showFind(_ browser: Browser?) {
        guard let browser else {
            findBar?.removeFromSuperview()
            findBar = nil
            findWidth = nil
            return
        }
        if findBar == nil {
            let bar = FindHost(rootView: FindBar(browser: browser))
            bar.rootView.onPillFrame = { [weak bar] in bar?.pillFrame = $0 }
            findBar = bar
            addSubview(bar, positioned: .above, relativeTo: nil)
        }
        needsLayout = true
    }

    private var accountList: AccountHost?
    private var accountsFor: Tab.ID?
    private var pairingCard: PairingHost?
    private var pairingFor: Tab.ID?

    /// Apple Passwords' code card under a sign-in box (ApplePairingCard),
    /// above the pages for the reason the accounts are.
    func showPairing(_ pairing: (browser: Browser, pairing: Browser.ApplePairing)?) {
        guard let pairing else {
            pairingCard?.removeFromSuperview()
            pairingCard = nil
            pairingFor = nil
            return
        }
        var view = ApplePairingCard(browser: pairing.browser, apple: pairing.browser.applePasswords, pairing: pairing.pairing)
        if pairingCard == nil {
            let host = PairingHost(rootView: FromTopLeft(content: view))
            host.sizingOptions = []
            pairingCard = host
            addSubview(host, positioned: .above, relativeTo: nil)
        }
        guard let host = pairingCard else { return }
        view.onFrame = { [weak host] in host?.card = $0 }
        host.rootView = FromTopLeft(content: view)
        host.spot = pairing.pairing.spot
        pairingFor = pairing.pairing.tab
        needsLayout = true
    }

    /// The accounts under a sign-in box, for the same reason: drawn by
    /// SwiftUI over the stage, they were under WebKit's pages and never
    /// seen, though the list was up and a click on the box did nothing.
    func showAccounts(_ accounts: (browser: Browser, asked: Browser.Suggesting)?) {
        guard let accounts else {
            accountList?.removeFromSuperview()
            accountList = nil
            accountsFor = nil
            return
        }
        var view = AccountList(browser: accounts.browser, asked: accounts.asked)
        if accountList == nil {
            let host = AccountHost(rootView: FromTopLeft(content: view))
            host.sizingOptions = []
            accountList = host
            addSubview(host, positioned: .above, relativeTo: nil)
        }
        guard let host = accountList else { return }
        view.onFrame = { [weak host] in host?.card = $0 }
        host.spot = accounts.asked.spot
        host.rootView = FromTopLeft(content: view)
        accountsFor = accounts.asked.tab
        needsLayout = true
    }
    fileprivate var slots: [StageView] = []
    /// Between the first two pages: always there, so what is laid over or
    /// under the pages has one place to be put against.
    fileprivate let divider = PaneDivider()
    /// Between the second and third, the third and fourth, as there are pages.
    private var moreDividers: [PaneDivider] = []
    /// Each divider, the one after page `index` at `index`.
    fileprivate var dividers: [PaneDivider] { [divider] + moreDividers }
    private var watching: [AnyCancellable] = []
    private var watched: [ObjectIdentifier] = []
    private var queued = false
    private var monitor: Any?
    private var told: [Tab.ID: CGRect] = [:]
    /// Where the pages are while a divider is held (see dividerMoved).
    private var held: [Tab.ID: CGRect] = [:]
    /// The pages whose own background is off for a resize, and when it
    /// comes back (see backPages).
    private let unbacked = NSHashTable<WKWebView>.weakObjects()
    private var rebacking: DispatchWorkItem?

    /// Each lane's share, and each page's share of its lane, while a
    /// divider is held; nil otherwise.
    private struct Live { var sizes: [Double]; var across: [Double] }
    private var live: Live?
    /// The divider held.
    private var liveSeam: TabSplit.Seam?
    private var snapped = false
    /// Just let go of: the pair then told of it is no move to show.
    fileprivate var dragged = false
    /// Which change is the latest: a picture that arrives for an older one
    /// is let go.
    fileprivate var generation = 0
    /// The pictures standing in for pages while they move.
    fileprivate var pictures: [NSView] = []
    fileprivate var motionLog: [(NSView, CGRect, CGRect)] = []

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        divider.stage = self
        addSubview(divider)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    override func updateLayer() {
        layer?.backgroundColor = Palette.NS.ground.cgColor
    }

    // MARK: - what is shown

    func show(_ tabs: [Tab], split: TabSplit?, focused: Tab.ID?) {
        // A change the eye should follow — a page arriving beside another,
        // one leaving, the two swapping, the divider moving by itself — is
        // shown moving (see `animate`). Anything else, a tab switch among
        // them, is a cut, as it always was.
        guard let move = motion(to: tabs, split: split), window != nil else {
            // The same pages again — SwiftUI asking once more — leave a move
            // under way alone; different ones cut it short.
            if tabs.map(\.id) != self.tabs.map(\.id) || split?.sizes != self.split?.sizes
                || split?.lanes != self.split?.lanes || split?.across != self.split?.across {
                generation += 1
                clearPictures()
            }
            return apply(tabs, split: split, focused: focused)
        }
        let before = placed()
        let leaving = self.tabs.filter { before[$0.id] != nil }
        generation += 1
        let ticket = generation
        capture(leaving) { [weak self] pictures in
            guard let self, ticket == self.generation else { return }
            self.clearPictures()
            self.apply(tabs, split: split, focused: focused)
            self.layoutSubtreeIfNeeded()
            self.animate(move, from: before, pictures: pictures)
        }
    }

    private func apply(_ tabs: [Tab], split: TabSplit?, focused: Tab.ID?) {
        let ids = tabs.map(ObjectIdentifier.init)
        if ids != watched {
            watched = ids
            // A tab going from blank to a page, to sleep or to the floating
            // window changes what its slot holds; the tab says so, not the
            // window. Put right once per turn of the run loop, however many
            // of its values changed in it.
            watching = tabs.map { tab in
                tab.objectWillChange.sink { [weak self] _ in self?.queue() }
            }
        }
        self.tabs = tabs
        self.split = split
        self.focused = focused
        if let live, split == nil || live.sizes.count != shape.lanes.count || live.across.count != tabs.count {
            self.live = nil
        }
        refill()
    }

    private func queue() {
        guard !queued else { return }
        queued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            queued = false
            refill()
        }
    }

    /// The page a tab puts on the stage: none while it is blank, one of
    /// Search's own pages, asleep or floating, as Page decides it (see
    /// Stage.swift).
    private func page(_ tab: Tab) -> NSView? {
        !tab.isWeb || tab.asleep || tab.floating ? nil : tab.web
    }

    private func refill() {
        while slots.count < tabs.count {
            let slot = StageView()
            slot.corner = corner
            addSubview(slot, positioned: .below, relativeTo: divider)
            slots.append(slot)
            let shadow = CALayer()
            shadow.actions = ["bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
            layer?.insertSublayer(shadow, at: 0)
            shadows.append(shadow)
        }
        while moreDividers.count < max(0, tabs.count - 2) {
            let more = PaneDivider()
            more.stage = self
            more.index = moreDividers.count + 1
            more.card = corner > 0
            addSubview(more, positioned: .above, relativeTo: divider)
            moreDividers.append(more)
        }
        // Which page each slot holds is put right with where the slots are,
        // in layout(), not here: told from SwiftUI's update, a page filling
        // the screen took the other one off a frame before the stage grew
        // to give it the room.
        paint()
        needsLayout = true
        watchClicks()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    /// The cards' edges and shadows, in this appearance's colours; nothing
    /// without corners, where the pages fill the stage as they always did.
    private func paint() {
        let card = corner > 0 && !transparent
        for line in dividers { line.card = card }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let edge = NSColor.labelColor.withAlphaComponent(CardEdge.edge).cgColor
            let ground = Palette.NS.ground.cgColor
            layer?.backgroundColor = (card || transparent) ? NSColor.clear.cgColor : ground
            let hairline = 1 / max(1, window?.backingScaleFactor ?? 2)
            for (index, slot) in slots.enumerated() {
                let activeSlot = index < tabs.count && shown(index)
                slot.layer?.borderWidth = card && activeSlot ? hairline : 0
                slot.layer?.borderColor = edge
            }
            // In this flipped stage, the cards' bottom is the maximum y.
            let corners: CACornerMask = squareTop ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
                : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            for shadow in shadows {
                shadow.isHidden = !card
                shadow.backgroundColor = ground
                shadow.cornerRadius = corner
                shadow.cornerCurve = .continuous
                shadow.maskedCorners = corners
            }
        }
    }

    /// What each slot was last told to show.
    private var fed: [ObjectIdentifier?] = []

    /// Each slot its page, told only when that changes: which pages are on
    /// screen depends on the tabs and on the room, and both can change.
    private func feed() {
        while fed.count < slots.count { fed.append(nil) }
        for (index, slot) in slots.enumerated() {
            let wanted = index < tabs.count && shown(index) ? page(tabs[index]) : nil
            let id = wanted.map(ObjectIdentifier.init)
            guard fed[index] != id else { continue }
            fed[index] = id
            slot.show(wanted)
        }
    }

    // MARK: - where things go

    /// How the pages on the stage are laid out: their split's lanes, or a
    /// row of them where the split doesn't match what is shown.
    fileprivate var shape: TabSplit {
        let ids = tabs.map(\.id)
        if let split, split.tabs == ids { return split }
        return TabSplit(tabs: ids)
    }

    /// Room for every page of `shape`, none under its least.
    private func fits(_ shape: TabSplit) -> Bool {
        shape.fits(in: bounds.size, gutter: Self.gutter, least: Self.least)
    }

    /// Two or more pages on the stage, with room enough for all.
    private var paired: Bool {
        tabs.count >= 2 && immersed == nil && fits(shape)
    }

    /// Where the pages and dividers go now, a divider held included.
    private var geometry: TabSplit.Geometry {
        shape.geometry(in: bounds.size, gutter: Self.gutter, least: Self.least,
                       sizes: live?.sizes, across: live?.across)
    }

    /// A page lent to WebKit's full screen window: its slot has the stage.
    /// As the window says it, with its chrome, not from the tab: read from
    /// the tab, the other page went (or came back) a turn before the column
    /// and the card did, one more jump.
    var immersedID: Tab.ID? = nil {
        didSet { if immersedID != oldValue { needsLayout = true } }
    }
    fileprivate var immersed: Int? {
        if let id = immersedID { return tabs.firstIndex { $0.id == id } }
        // On its way out, the page keeps the stage until WebKit has it back:
        // WebKit shrinks its window to the placeholder's frame, and with a
        // pane's half of the window it was seen shrinking over the desktop.
        return tabs.firstIndex { $0.built?.fullscreenState == .exitingFullscreen }
    }

    /// The page kept the stage on its way out (see immersed), watched so the
    /// stage is laid out again once WebKit has given it back.
    private var leaving: NSKeyValueObservation?

    /// Whether the page in this slot is on screen.
    private func shown(_ index: Int) -> Bool {
        if tabs.count < 2 { return true }
        if let immersed { return index == immersed }
        if fits(shape) || bounds.width == 0 { return true }
        return tabs[index].id == (focused ?? tabs[0].id)
    }

    override func layout() {
        super.layout()
        if immersedID == nil, leaving == nil, let index = immersed, let web = tabs[index].built {
            leaving = web.observe(\.fullscreenState, options: [.new]) { [weak self] web, _ in
                MainActor.assumeIsolated {
                    guard let self, web.fullscreenState == .notInFullscreen else { return }
                    self.leaving = nil
                    self.needsLayout = true
                }
            }
        }
        let area = bounds
        var frames: [CGRect] = Array(repeating: .zero, count: tabs.count)
        var grew = false // see backPages
        let lines = dividers
        if paired {
            let laid = geometry
            frames = laid.pages
            for (index, line) in lines.enumerated() {
                guard index < laid.seams.count else { line.isHidden = true; continue }
                let seam = laid.seams[index]
                line.parts = seam.seam
                line.upright = seam.upright
                line.frame = seam.frame
                line.isHidden = false
            }
        } else {
            for index in tabs.indices where shown(index) { frames[index] = area }
            for line in lines { line.isHidden = true }
        }
        // Each page under its own toolbar: everything placed over a page
        // (find, accounts, what SwiftUI draws) follows the page, not the bar.
        if paneHead > 0 {
            for index in frames.indices where frames[index].height > paneHead {
                frames[index].origin.y += paneHead
                frames[index].size.height -= paneHead
            }
        }
        for (index, slot) in slots.enumerated() {
            let frame = index < frames.count ? frames[index] : .zero
            let visible = index < tabs.count && shown(index) && frame.width > 0
            let heldPiP = !visible && (slot.hasHeldPictureInPicture || slot.subviews.contains { StageView.inPictureInPicture($0) })
            slot.isHidden = !visible && !heldPiP
            // Grown, by a page not already covered for it by ⌘S's cover.
            if visible, slot.frame.width > 0,
               frame.width > slot.frame.width + 0.5 || frame.height > slot.frame.height + 0.5,
               !((page(tabs[index]) as? WKWebView).map { FoldCover.coming.contains($0) } ?? false) {
                grew = true
            }
            let targetFrame = heldPiP ? area : frame
            if slot.frame != targetFrame { slot.frame = targetFrame }
            if heldPiP { slot.layer?.borderWidth = 0 }
            if index < shadows.count {
                // Pages run the stage's full height, so its flip is no matter.
                let shadow = shadows[index]
                shadow.frame = frame
                shadow.isHidden = transparent || corner == 0 || !visible
                // A page stacked below another rounds its top too.
                shadow.maskedCorners = paneHead > 0 || (squareTop && frame.minY < 0.5)
                    ? [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
                    : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            }
            // No line round the page the keys go to: as a card or edge to
            // edge, it read as a stray frame on one page of two (Drice,
            // 18 Nov 2026). The page clicked last is the one they go to.
        }
        applyCard()
        // A window made too narrow for two takes the other page off, and
        // gives it back once there is room.
        feed()
        if grew { backPages() }
        if let bar = findBar {
            let page = focused.flatMap { id in tabs.firstIndex { $0.id == id } }
                .flatMap { frames.indices.contains($0) ? frames[$0] : nil }
            bar.isHidden = page == nil || page?.width == 0
            if let page, page.width > 0 {
                if findWidth != page.width {
                    findWidth = page.width
                    bar.rootView.availableWidth = page.width
                }
                let width = min(390, page.width)
                bar.frame = CGRect(x: page.maxX - width, y: page.minY,
                                   width: width, height: min(60, page.height))
            }
        }
        if let host = pairingCard {
            // As the accounts below: over the page the box is on.
            let page = pairingFor.flatMap { id in tabs.firstIndex { $0.id == id } }
                .flatMap { frames.indices.contains($0) ? frames[$0] : nil }
            host.isHidden = page == nil || page?.width == 0
            if let page, host.frame != page { host.frame = page }
        }
        if let host = accountList {
            // Over the page the box is on, as large as it: the list places
            // itself under the box from that page's top-left.
            let page = accountsFor.flatMap { id in tabs.firstIndex { $0.id == id } }
                .flatMap { frames.indices.contains($0) ? frames[$0] : nil }
            host.isHidden = page == nil || page?.width == 0
            if let page, host.frame != page { host.frame = page }
        }
        var now: [Tab.ID: CGRect] = [:]
        for (index, tab) in tabs.enumerated() where shown(index) { now[tab.id] = frames[index] }
        // While a divider is held, kept for dividerMoved, which tells
        // SwiftUI only when it draws one of the pages.
        guard live == nil else { held = now; return }
        if now != told {
            told = now
            let frames = now
            DispatchQueue.main.async { [weak self] in self?.onFrames?(frames) }
        }
    }

    // MARK: - a divider, held

    /// The shares drawn now, of the lanes along the axis and of the pages in
    /// each lane, from where the pages are: so the pages don't jump when the
    /// hand first moves, whatever room the least sizes took from the shares.
    private func drawnShares() -> Live {
        let shape = self.shape
        let laid = geometry
        let wide = shape.axis == .horizontal
        let along = (wide ? bounds.width : bounds.height) - CGFloat(max(0, shape.lanes.count - 1)) * Self.gutter
        var sizes = shape.sizes
        var across = shape.across
        guard along > 0, laid.pages.count == tabs.count else { return Live(sizes: sizes, across: across) }
        for lane in shape.lanes.indices {
            let range = shape.places(inLane: lane)
            guard let first = range.first else { continue }
            sizes[lane] = Double((wide ? laid.pages[first].width : laid.pages[first].height) / along)
            let cross = (wide ? bounds.height : bounds.width) - CGFloat(max(0, range.count - 1)) * Self.gutter
            guard cross > 0 else { continue }
            for place in range {
                across[place] = Double((wide ? laid.pages[place].height : laid.pages[place].width) / cross)
            }
        }
        return Live(sizes: sizes, across: across)
    }

    fileprivate func dividerBegan(_ seam: TabSplit.Seam) {
        guard tabs.count >= 2 else { return }
        // Of two side by side, as kept, as it always was.
        live = shape.isRow && tabs.count == 2 ? Live(sizes: shape.sizes, across: shape.across) : drawnShares()
        liveSeam = seam
        if let pair = neighbours(seam, in: live!) {
            snapped = abs(pair.first - (pair.first + pair.second) / 2) < 0.0001
        }
    }

    /// The two shares either side of a divider, and where they are kept.
    private func neighbours(_ seam: TabSplit.Seam, in live: Live) -> (first: Double, second: Double)? {
        switch seam {
        case .lanes(let i):
            guard i + 1 < live.sizes.count else { return nil }
            return (live.sizes[i], live.sizes[i + 1])
        case .pages(let lane, let k):
            let range = shape.places(inLane: lane)
            let at = range.lowerBound + k
            guard range.contains(at + 1), at + 1 < live.across.count else { return nil }
            return (live.across[at], live.across[at + 1])
        }
    }

    /// The divider's line, between two lanes or two pages of one: where the
    /// first of the two starts, how much room the two share, the room all
    /// the shares are of, and the least either may have, along the way the
    /// divider moves.
    private func span(_ seam: TabSplit.Seam, in live: Live) -> (start: CGFloat, both: CGFloat, room: CGFloat, least: CGFloat)? {
        let shape = self.shape
        let wide = shape.axis == .horizontal
        switch seam {
        case .lanes(let i):
            guard i + 1 < live.sizes.count else { return nil }
            let room = (wide ? bounds.width : bounds.height) - CGFloat(max(0, shape.lanes.count - 1)) * Self.gutter
            let start = CGFloat(live.sizes[..<i].reduce(0, +)) * room + CGFloat(i) * Self.gutter
            let both = CGFloat(live.sizes[i] + live.sizes[i + 1]) * room
            return (start, both, room, wide ? Self.narrowest : Self.lowest)
        case .pages(let lane, let k):
            let range = shape.places(inLane: lane)
            let at = range.lowerBound + k
            guard range.contains(at + 1), at + 1 < live.across.count else { return nil }
            let room = (wide ? bounds.height : bounds.width) - CGFloat(max(0, range.count - 1)) * Self.gutter
            let before = live.across[range.lowerBound..<at].reduce(0, +)
            let start = CGFloat(before) * room + CGFloat(k) * Self.gutter
            let both = CGFloat(live.across[at] + live.across[at + 1]) * room
            return (start, both, room, wide ? Self.lowest : Self.narrowest)
        }
    }

    /// The two shares either side of a divider, set.
    private func set(_ seam: TabSplit.Seam, first: Double, second: Double, in live: inout Live) {
        switch seam {
        case .lanes(let i):
            live.sizes[i] = first
            live.sizes[i + 1] = live.sizes.count == 2 ? 1 - first : second
        case .pages(let lane, let k):
            let at = shape.places(inLane: lane).lowerBound + k
            live.across[at] = first
            live.across[at + 1] = second
        }
    }

    fileprivate func dividerMoved(to point: CGPoint) {
        guard var shares = live, let seam = liveSeam, let line = span(seam, in: shares), line.room > 0 else { return }
        let wide = shape.axis == .horizontal
        // Between lanes, the way the lanes go; between two pages of a lane,
        // the other way.
        let lengthwise: Bool
        if case .lanes = seam { lengthwise = wide } else { lengthwise = !wide }
        let at = lengthwise ? point.x : point.y
        var first = min(max(at - Self.gutter / 2 - line.start, line.least), line.both - line.least)
        let even = line.both / 2
        if snapped {
            if abs(first - even) > Self.unsnap { snapped = false } else { first = even }
        } else if abs(first - even) <= Self.snap {
            snapped = true
            first = even
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        let a = Double(first / line.room), b = Double((line.both - first) / line.room)
        guard neighbours(seam, in: shares)?.first != a else { return }
        set(seam, first: a, second: b, in: &shares)
        live = shares
        // Laid out now, not on the next pass: the pages are to keep up with
        // the hand.
        needsLayout = true
        layoutSubtreeIfNeeded()
        // A page SwiftUI draws (Settings, History, an empty page) has
        // no view on the stage to resize: it's placed from the frames the
        // stage tells, which waited for the button to come up, so it kept
        // its old width while the divider moved off and left the ground in
        // between. Told now, as the stage lays out, it follows the hand.
        // Two web pages tell nothing, as before, unless each has its own
        // toolbar (paneHead), which follows the hand the same way.
        if held != told, paneHead > 0 || tabs.indices.contains(where: { shown($0) && page(tabs[$0]) == nil }) {
            told = held
            onFrames?(held)
        }
    }

    fileprivate func dividerEnded() {
        guard let shares = live else { return }
        let id = split?.id
        let stacked = !shape.isFlat
        live = nil
        liveSeam = nil
        // Already where the hand left it: the split being told is no move.
        dragged = true
        needsLayout = true
        if let id { onCommit?(id, shares.sizes, stacked ? shares.across : nil) }
    }

    // MARK: - the pages' own colour behind them while they resize

    /// Behind each page while the stage's pages change size — the divider
    /// held, the window resized, the column's edge let go — the page's own colour,
    /// until half a second after the last change. WebKit draws a page at its
    /// new size a frame or more after its view is resized, and the room it
    /// hadn't drawn yet showed the web view's own background, dark grey in
    /// dark mode: a strip at a white page's edge chasing the hand. That
    /// background is WebKit's to draw and has no public switch on macOS, so
    /// it's turned off with `_setDrawsBackground:` (private, checked for
    /// first) and the stage's slot shows `underPageBackgroundColor` there
    /// instead, as Safari does. Nothing runs while nothing resizes.
    ///
    /// Only for a page that grows: one that shrinks has nothing undrawn. And
    /// not for ⌘S, whose own cover lies over the room a page grows into
    /// (Browser.cover). Switched off and on, the background had WebKit paint
    /// the whole page twice and the page drawn clear, blended over what is
    /// under it, all through the column's slide, and the window server
    /// stuttered over it (idea 847: 1.0.16).
    private func backPages() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for (index, slot) in slots.enumerated() {
                let web = index < tabs.count ? page(tabs[index]) as? WKWebView : nil
                slot.layer?.backgroundColor = web?.underPageBackgroundColor.cgColor
                if let web, !unbacked.contains(web), Self.drawsBackground(web, false) { unbacked.add(web) }
            }
        }
        rebacking?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.unbackPages() }
        rebacking = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// Each page drawing its own background again, as it always does.
    private func unbackPages() {
        rebacking?.cancel()
        rebacking = nil
        for web in unbacked.allObjects { _ = Self.drawsBackground(web, !ClearPages.on) }
        unbacked.removeAllObjects()
        for slot in slots { slot.layer?.backgroundColor = nil }
        // The glass may leave the pages out of its blur again (GlassPanes).
        GlassPanes.unsettle(window)
    }

    /// WebKit's switch for the background a web view draws where its page
    /// isn't drawn; false where this WebKit doesn't have it.
    private static func drawsBackground(_ web: WKWebView, _ on: Bool) -> Bool {
        guard web.responds(to: NSSelectorFromString("_setDrawsBackground:")) else { return false }
        web.setValue(on, forKey: "drawsBackground")
        return true
    }

    /// Double-clicked, or asked by VoiceOver: the two lanes or pages either
    /// side of the divider shared at `fraction`, the share of their room
    /// the first has (a half, even), or that a step either way.
    fileprivate func setShare(_ fraction: Double, at seam: TabSplit.Seam) {
        guard let id = split?.id else { return }
        var shares = Live(sizes: shape.sizes, across: shape.across)
        guard let pair = neighbours(seam, in: shares) else { return }
        let both = pair.first + pair.second
        let least: Double
        switch seam {
        case .lanes: least = TabSplit.least(shares.sizes.count)
        case .pages(let lane, _): least = TabSplit.least(shape.places(inLane: lane).count)
        }
        let first = min(max(fraction * both, least), both - least)
        set(seam, first: first, second: both - first, in: &shares)
        onCommit?(id, TabSplit.clamp(shares.sizes), shape.isFlat ? nil : shares.across)
    }

    /// Where the divider stands, as the share of the two either side of it
    /// the first one has.
    fileprivate func currentShare(at seam: TabSplit.Seam) -> Double {
        guard let pair = neighbours(seam, in: Live(sizes: shape.sizes, across: shape.across)),
              pair.first + pair.second > 0 else { return 0.5 }
        return pair.first / (pair.first + pair.second)
    }

    fileprivate var pageCount: Int { tabs.count }

    fileprivate func act(_ action: Action) { onAction?(action) }

    // MARK: - a click on a page focuses it

    /// With two pages up, a click in the one without the keys gives them to
    /// it, and is still the page's click. Watched rather than taken: the
    /// click belongs to WebKit.
    private func watchClicks() {
        let wanted = tabs.count >= 2 && window != nil
        if wanted, monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                self?.clicked(event)
                return event
            }
        } else if !wanted, let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func clicked(_ event: NSEvent) {
        guard let window, event.window === window, paired else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        // What is over the stage — the field, the find bar, a panel — is not
        // the page: a click there moves nothing.
        if let hit = window.contentView?.hitTest(event.locationInWindow), hit !== self,
           !hit.isDescendant(of: self) { return }
        for (index, slot) in slots.enumerated() where index < tabs.count && slot.frame.contains(point) {
            let tab = tabs[index]
            guard tab.id != focused else { return }
            DispatchQueue.main.async { [weak self] in self?.onFocus?(tab) }
            return
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watchClicks()
    }

    /// Keeps `stages` pointing only at the window the stage is in.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { unbackPages() } // see backPages
        if let window, Self.stages.object(forKey: window) === self { Self.stages.removeObject(forKey: window) }
        if let newWindow { Self.stages.setObject(self, forKey: newWindow) }
    }

    /// Each window's stage, so a tab switch can reach it before SwiftUI does.
    static let stages = NSMapTable<NSWindow, PaneStage>.weakToWeakObjects()

    /// Puts the picked tab on the stage right away instead of waiting for
    /// SwiftUI to update the whole window. WebKit paints the page meanwhile,
    /// and both still reach the screen in the same frame. Only one page
    /// replacing another is handled here. Everything else is left to SwiftUI.
    func show(now tab: Tab, fading: Bool = false) {
        guard window != nil, tabs.count == 1, split == nil, immersedID == nil,
              page(tab) != nil || (fading && tab.isBlank && tabs.first?.isWeb == true) else { return }
        // Another space's page: the one going fades into it, as the rows
        // slide, rather than giving way to it in a single frame.
        if fading, !Motion.reduced, tabs.first !== tab, let layer {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = Motion.spaceFade
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "space")
        }
        // The usual way in, so a move under way is cut short as any change of
        // pages cuts it: one page to another is never a move.
        show([tab], split: nil, focused: tab.id)
        layoutSubtreeIfNeeded()
    }

    // MARK: - the page under the pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited,
                                                              .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        let under = paired ? slots.indices.first { $0 < tabs.count && slots[$0].frame.contains(point) }.map { tabs[$0].id } : nil
        hover(under)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hover(nil)
    }

    private func hover(_ id: Tab.ID?) {
        guard hovered != id else { return }
        hovered = id
        onHover?(id)
    }
}

/// Between two pages: a narrow gutter that takes the pointer, with a small
/// pill in its middle (see Grip) — faint at rest, longer and darker under the
/// pointer and while held. As cards, the gap is what parts the pages; edge to
/// edge, a hairline down the gutter does. Dragged, the pages follow it;
/// double-clicked, they are made even. It never takes the keys: the page
/// keeps them.
final class PaneDivider: NSView {
    weak var stage: PaneStage?
    /// The page it follows: the first divider is after the first page.
    var index = 0
    /// What it parts: two lanes, or two pages of one lane (TabSplit.Seam).
    var parts: TabSplit.Seam = .lanes(0)
    /// Upright, between pages side by side; lying down, between pages one
    /// above the other.
    var upright = true {
        didSet {
            guard upright != oldValue else { return }
            needsLayout = true
            window?.invalidateCursorRects(for: self)
        }
    }
    private var cursor: NSCursor { upright ? .resizeLeftRight : .resizeUpDown }
    /// The pages are cards (see PaneStage.paint): no hairline then.
    var card = false {
        didSet { if card != oldValue { needsDisplay = true } }
    }

    private let pill = CALayer()
    private let seam = CALayer()
    private var hovering = false
    private var dwell: DispatchWorkItem?
    private var dragging = false
    private var lit: Bool { hovering || dragging }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(seam)
        layer?.addSublayer(pill)
        for part in [pill, seam] {
            part.actions = ["bounds": NSNull(), "position": NSNull(), "backgroundColor": NSNull(), "hidden": NSNull()]
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateLayer() {
        paint()
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            pill.backgroundColor = (lit ? Palette.NS.muted : Palette.NS.faint).cgColor
            seam.backgroundColor = Palette.NS.hairline.cgColor
        }
        seam.isHidden = card
    }

    override func layout() {
        super.layout()
        place()
    }

    private func place() {
        if upright {
            let length = min(bounds.height, lit ? Grip.lit : Grip.rest)
            pill.frame = CGRect(x: (bounds.width - Grip.width) / 2, y: (bounds.height - length) / 2,
                                width: Grip.width, height: length)
            seam.frame = CGRect(x: (bounds.width - 1) / 2, y: 0, width: 1, height: bounds.height)
        } else {
            let length = min(bounds.width, lit ? Grip.lit : Grip.rest)
            pill.frame = CGRect(x: (bounds.width - length) / 2, y: (bounds.height - Grip.width) / 2,
                                width: length, height: Grip.width)
            seam.frame = CGRect(x: 0, y: (bounds.height - 1) / 2, width: bounds.width, height: 1)
        }
        pill.cornerRadius = Grip.width / 2
    }

    private func light(_ on: Bool) {
        guard hovering != on else { return }
        hovering = on
        // Only this change moves; the pill keeps still while the window or
        // the pages are being resized.
        let still = pill.actions
        pill.actions = nil
        CATransaction.begin()
        CATransaction.setAnimationDuration(Motion.reduced ? 0 : 0.14)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        place()
        paint()
        CATransaction.commit()
        pill.actions = still
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: cursor)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        // A moment's rest first, so passing over it doesn't flicker.
        dwell?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.light(true) }
        dwell = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    override func mouseExited(with event: NSEvent) {
        dwell?.cancel()
        if !dragging { light(false) }
    }

    override func mouseDown(with event: NSEvent) {
        guard let stage else { return }
        if event.clickCount == 2 {
            stage.setShare(0.5, at: parts)
            return
        }
        dragging = true
        dwell?.cancel()
        light(true)
        stage.dividerBegan(parts)
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragging, let stage else { return }
        cursor.set()
        stage.dividerMoved(to: stage.convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        stage?.dividerEnded()
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        hovering = !inside
        light(inside)
    }

    // MARK: - its menu

    /// What can be done with the pair, from the page area itself: the tabs
    /// may be folded away.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let all = (stage?.pageCount ?? 2) > 2 ? "Close All" : "Close Both"
        for (title, action) in [("Swap Pages", PaneStage.Action.swap), ("Even Out", .even),
                                ("Separate", .separate), (all, .closeBoth)] {
            let item = NSMenuItem(title: title, action: #selector(chose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action
            menu.addItem(item)
            if action == .even { menu.addItem(.separator()) }
        }
        return menu
    }

    @objc private func chose(_ item: NSMenuItem) {
        guard let action = item.representedObject as? PaneStage.Action else { return }
        stage?.act(action)
    }

    // MARK: - VoiceOver

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .splitter }
    override func accessibilityLabel() -> String? { "Divider between the pages" }
    override func accessibilityValue() -> Any? { Int(((stage?.currentShare(at: parts) ?? 0.5) * 100).rounded()) }
    override func accessibilityPerformIncrement() -> Bool {
        stage.map { $0.setShare($0.currentShare(at: parts) + 0.05, at: parts) } != nil
    }
    override func accessibilityPerformDecrement() -> Bool {
        stage.map { $0.setShare($0.currentShare(at: parts) - 0.05, at: parts) } != nil
    }
}

// MARK: - moving, not jumping

extension PaneStage {
    enum Move: Equatable {
        /// A page coming in beside the one on screen.
        case enter(Tab.ID)
        /// One of two going, the other taking the room.
        case leave(Tab.ID)
        case swap
        /// The divider moved by itself: evened out, or from VoiceOver.
        case resize
    }

    /// What the change from what is shown to `tabs` is, to the eye; nil for
    /// a cut.
    fileprivate func motion(to next: [Tab], split next2: TabSplit?) -> Move? {
        let old = tabs.map(\.id), new = next.map(\.id)
        defer { dragged = false }
        let coming = next2.flatMap { $0.tabs == new ? $0 : nil } ?? TabSplit(tabs: new)
        guard fits(shape), fits(coming), immersedID == nil, !old.isEmpty else { return nil }
        // One page more, the others as they were: the new one arriving.
        if new.count == old.count + 1, old.allSatisfy(new.contains), let other = new.first(where: { !old.contains($0) }) {
            return .enter(other)
        }
        // One page fewer: that one going, the others taking its room.
        if old.count >= 2, new.count == old.count - 1, new.allSatisfy(old.contains),
           let other = old.first(where: { !new.contains($0) }) {
            return .leave(other)
        }
        if old.count >= 2, old == Array(new.reversed()) { return .swap }
        if old.count >= 2, old == new, !dragged, let was = split, let now = next2, was.id == now.id {
            let moved = { (a: [Double], b: [Double]) in a.count == b.count && zip(a, b).contains { abs($0 - $1) > 0.001 } }
            if was.lanes != now.lanes || moved(was.sizes, now.sizes) || moved(was.across, now.across) { return .resize }
        }
        return nil
    }

    /// Where each page on screen is now.
    fileprivate func placed() -> [Tab.ID: CGRect] {
        var out: [Tab.ID: CGRect] = [:]
        for (index, tab) in tabs.enumerated() where index < slots.count && !slots[index].isHidden {
            out[tab.id] = slots[index].frame
        }
        return out
    }

    /// Pictures of the pages on screen, as they are. WebKit takes them in a
    /// frame or so; one slower than a twentieth of a second, and the change
    /// is a cut instead of a wait. Under Reduce Motion they are still
    /// taken, for the dissolve. A test run makes the move anyway, with
    /// stand-ins for the pictures still to come: a page just arrived in a
    /// window on no screen can keep WebKit waiting for seconds, and so can
    /// a busy machine.
    fileprivate func capture(_ pages: [Tab], _ done: @escaping ([Tab.ID: NSImage]) -> Void) {
        var pictures: [Tab.ID: NSImage] = [:]
        var sizes: [Tab.ID: NSSize] = [:]
        var waiting = pages.count
        var finished = false
        func finish() {
            guard !finished else { return }
            finished = true
            done(pictures)
        }
        guard waiting > 0 else { return finish() }
        for tab in pages {
            guard let web = tab.built, web.window === window, !web.isHidden else {
                waiting -= 1
                if waiting == 0 { finish() }
                continue
            }
            let size = web.bounds.size
            sizes[tab.id] = size
            web.takeSnapshot(with: nil) { image, _ in
                MainActor.assumeIsolated {
                    // A test run's window is on no screen, and WebKit pictures
                    // nothing there: a plain stand-in, so what moves can
                    // still be followed (see Bench, split motion).
                    if let image { pictures[tab.id] = image }
                    else if Store.testing { pictures[tab.id] = PaneStage.standIn(size) }
                    waiting -= 1
                    if waiting == 0 { finish() }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if !finished {
                if Store.testing {
                    for (id, size) in sizes where pictures[id] == nil { pictures[id] = PaneStage.standIn(size) }
                } else {
                    pictures = [:]
                }
            }
            finish()
        }
    }

    private static func standIn(_ size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        Palette.NS.hairline.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()
        return image
    }

    /// Contract the departing cell and gutter to their outside edge.
    struct PairReveal: Equatable {
        let from: CGRect
        let to: CGRect

        init?(gone: CGRect, kept: CGRect) {
            guard !gone.isEmpty, !kept.isEmpty else { return nil }
            let sharesHeight = max(gone.minY, kept.minY) < min(gone.maxY, kept.maxY)
            let sharesWidth = max(gone.minX, kept.minX) < min(gone.maxX, kept.maxX)
            if sharesHeight, gone.maxX <= kept.minX {
                from = CGRect(x: gone.minX, y: gone.minY, width: kept.minX - gone.minX, height: gone.height)
                to = CGRect(x: from.minX, y: from.minY, width: 0, height: from.height)
            } else if sharesHeight, kept.maxX <= gone.minX {
                from = CGRect(x: kept.maxX, y: gone.minY, width: gone.maxX - kept.maxX, height: gone.height)
                to = CGRect(x: from.maxX, y: from.minY, width: 0, height: from.height)
            } else if sharesWidth, gone.maxY <= kept.minY {
                from = CGRect(x: gone.minX, y: gone.minY, width: gone.width, height: kept.minY - gone.minY)
                to = CGRect(x: from.minX, y: from.minY, width: from.width, height: 0)
            } else if sharesWidth, kept.maxY <= gone.minY {
                from = CGRect(x: gone.minX, y: kept.maxY, width: gone.width, height: gone.maxY - kept.maxY)
                to = CGRect(x: from.minX, y: from.maxY, width: from.width, height: 0)
            } else { return nil }
        }
    }

    /// Reveal the live survivor by retracting the stationary departing picture's
    /// mask. The survivor's old picture covers its initial WebKit layout only.
    private func revealPair(_ reveal: PairReveal, gone: CGRect, kept: CGRect,
                            departing: NSImage?, surviving: NSImage?) {
        func picture(frame: CGRect, page: CGRect, image: NSImage?) -> MovingPicture {
            let view = MovingPicture(frame: frame, image: image,
                                     pictureOrigin: CGPoint(x: page.minX - frame.minX, y: page.minY - frame.minY))
            view.layer?.cornerRadius = corner
            view.layer?.cornerCurve = .continuous
            if paneHead > 0 || (squareTop && page.minY < 0.5) {
                view.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            }
            return view
        }
        let top = subviews.last { $0 is PaneDivider } ?? divider
        let cover = picture(frame: reveal.from, page: gone, image: departing)
        cover.layer?.backgroundColor = Palette.NS.ground.cgColor
        let mask = CALayer()
        mask.backgroundColor = NSColor.black.cgColor
        mask.frame = cover.bounds
        cover.layer?.mask = mask
        addSubview(cover, positioned: .above, relativeTo: top)
        pictures.append(cover)

        let still = surviving.map { image in
            let view = picture(frame: kept, page: kept, image: image)
            addSubview(view, positioned: .above, relativeTo: cover)
            pictures.append(view)
            return view
        }
        motionLog = [(cover, reveal.from, reveal.to)]
        let ticket = generation
        drawn(within: 0.04) { [weak self] in
            guard let self, ticket == self.generation, cover.superview === self else { return }
            let startBounds = mask.bounds, startPosition = mask.position
            let local = reveal.to.offsetBy(dx: -reveal.from.minX, dy: -reveal.from.minY)
            // Never leave an obsolete second copy of the live survivor.
            still?.removeFromSuperview()
            self.pictures.removeAll { $0 === still }
            CATransaction.begin()
            CATransaction.setCompletionBlock { MainActor.assumeIsolated {
                cover.removeFromSuperview()
                self.pictures.removeAll { $0 === cover }
            } }
            CATransaction.setDisableActions(true)
            mask.frame = local
            let duration = Motion.seconds(0.20)
            func travel(_ key: String, _ from: Any, _ to: Any) -> CABasicAnimation {
                let a = CABasicAnimation(keyPath: key)
                a.fromValue = from
                a.toValue = to
                a.duration = duration
                return a
            }
            // One clock keeps both mask properties and cleanup in sync.
            let group = CAAnimationGroup()
            group.animations = [travel("bounds", NSValue(rect: startBounds), NSValue(rect: mask.bounds)),
                                travel("position", NSValue(point: startPosition), NSValue(point: mask.position))]
            group.duration = duration
            group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            group.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            mask.add(group, forKey: "pairReveal")
            CATransaction.commit()
        }
    }

    /// The pictures moved from where the pages were to where they are now,
    /// over pages already laid out at their new size — laid out once, never
    /// frame by frame — and faded to the live pages as they settle. Cropped,
    /// never squashed: a picture keeps its size and shows what fits.
    ///
    /// On ⌘S's spring (Motion.glide), run by Core Animation at 120 Hz.
    /// Opening and closing are one move played either way: the page on
    /// screen slides aside to uncover the new one, or over the one going.
    fileprivate func animate(_ move: Move, from before: [Tab.ID: CGRect], pictures: [Tab.ID: NSImage]) {
        let after = placed()
        let reduced = Motion.reduced
        if !reduced, case .leave(let id) = move, before.count == 2, after.count == 1,
           let gone = before[id], let keptID = after.keys.first, let kept = before[keptID],
           let reveal = PairReveal(gone: gone, kept: kept) {
            revealPair(reveal, gone: gone, kept: kept, departing: pictures[id], surviving: pictures[keptID])
            return
        }
        // Over the dividers, so a divider is uncovered with its page.
        let top = subviews.last { $0 is PaneDivider } ?? divider
        // The page going lowest, those moving over it.
        let order = pictures.sorted { a, b in (after[a.key] == nil ? 0 : 1) < (after[b.key] == nil ? 0 : 1) }
        var moving: [(MovingPicture, CGRect?)] = []
        for (id, image) in order {
            guard let start = before[id] else { continue }
            // Past the picture, a page that grows shows its own colour.
            var fill = Palette.NS.ground.cgColor
            if let tab = tabs.first(where: { $0.id == id }), let web = page(tab) as? WKWebView {
                effectiveAppearance.performAsCurrentDrawingAppearance { fill = web.underPageBackgroundColor.cgColor }
            }
            let view = MovingPicture(frame: start, image: image)
            view.layer?.backgroundColor = fill
            // Moving as a card, when the pages are cards.
            view.layer?.cornerRadius = corner
            view.layer?.cornerCurve = .continuous
            // Under the rows inside the card, its top square as the page's is
            // (the clip is flipped, as the stage is).
            if squareTop { view.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner] }
            addSubview(view, positioned: .above, relativeTo: top)
            self.pictures.append(view)
            moving.append((view, after[id]))
        }
        motionLog = moving.map { view, end in (view, view.frame, end ?? view.frame) }
        // A page just closed has let go of its view before it could be
        // pictured. The ground stands in its place until the fade.
        var cover: NSView?
        if case .leave(let id) = move, pictures[id] == nil, let place = before[id], !reduced {
            let ground = NSView(frame: place)
            ground.wantsLayer = true
            ground.layer?.backgroundColor = Palette.NS.ground.cgColor
            ground.layer?.cornerRadius = corner
            ground.layer?.cornerCurve = .continuous
            addSubview(ground, positioned: .above, relativeTo: top)
            if let lowest = moving.first?.0 { addSubview(ground, positioned: .below, relativeTo: lowest) }
            self.pictures.append(ground)
            cover = ground
        }
        // The arriving page on its own colour until WebKit draws it.
        var arriving: StageView?
        if case .enter(let id) = move, let index = tabs.firstIndex(where: { $0.id == id }), index < slots.count {
            let slot = slots[index]
            arriving = slot
            if let web = page(tabs[index]) as? WKWebView, slot.layer?.backgroundColor == nil {
                effectiveAppearance.performAsCurrentDrawingAppearance {
                    slot.layer?.backgroundColor = web.underPageBackgroundColor.cgColor
                }
            }
        }
        let ticket = generation
        let done = { [weak self] in
            for (view, _) in moving { view.removeFromSuperview() }
            cover?.removeFromSuperview()
            guard let self else { return }
            self.pictures.removeAll { view in moving.contains { $0.0 === view } || view === cover }
            // Unless backPages holds it for a resize.
            if let slot = arriving, ticket == self.generation, self.rebacking == nil {
                slot.layer?.backgroundColor = nil
            }
        }
        // Under Reduce Motion nothing travels, it all dissolves.
        if reduced {
            let lines: [PaneDivider]
            if case .enter = move { lines = dividers.filter { !$0.isHidden } } else { lines = [] }
            arriving?.alphaValue = 0
            for line in lines { line.alphaValue = 0 }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Motion.seconds(0.15)
                arriving?.animator().alphaValue = 1
                for line in lines { line.animator().alphaValue = 1 }
                for (view, _) in moving { view.animator().alphaValue = 0 }
            }, completionHandler: { MainActor.assumeIsolated { done() } })
            return
        }
        arriving?.alphaValue = 1
        // Larger splits also close on the short easing, fading while moving.
        let leaving: Bool
        if case .leave = move { leaving = true } else { leaving = false }
        let light = Motion.light || leaving
        let fadeFrom: CFTimeInterval = leaving ? 0.03 : (light ? 0.1 : 0.2)
        let fadeFor: CFTimeInterval = leaving ? 0.13 : (light ? 0.08 : 0.15)
        func travel(_ path: String, _ from: Any, _ to: Any) -> CAAnimation {
            let animation: CABasicAnimation
            if light {
                animation = CABasicAnimation(keyPath: path)
                animation.duration = 0.16
                animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            } else {
                let spring = CASpringAnimation(keyPath: path)
                let (response, damping) = Motion.glideSpring
                spring.mass = 1
                spring.stiffness = pow(2 * .pi / response, 2)
                spring.damping = 4 * .pi * damping / response
                spring.duration = spring.settlingDuration
                animation = spring
            }
            animation.fromValue = from
            animation.toValue = to
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            return animation
        }
        // Done once the pictures have both arrived and faded.
        var left = 2
        let finish = { left -= 1; if left == 0 { done() } }
        let began = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { finish() } }
        for (view, end) in moving {
            // Leaving: stays put, covered by the page taking its room.
            guard let layer = view.layer, let end else { continue }
            let bounds = layer.bounds, position = layer.position
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.frame = end
            CATransaction.commit()
            layer.add(travel("bounds", NSValue(rect: bounds), NSValue(rect: layer.bounds)), forKey: "travelBounds")
            layer.add(travel("position", NSValue(point: position), NSValue(point: layer.position)), forKey: "travelPosition")
        }
        CATransaction.commit()
        // The fade waits for WebKit to draw the pages at their new size.
        // Uncovered sooner, a page that grew showed its tiles coming in.
        drawn(within: leaving ? 0.05 : 0.33) {
            CATransaction.begin()
            CATransaction.setCompletionBlock { MainActor.assumeIsolated { finish() } }
            let start = max(CACurrentMediaTime(), began + fadeFrom)
            func fade(_ layer: CALayer?, from: Double) {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = from
                fade.toValue = 0
                fade.beginTime = start
                fade.duration = fadeFor
                fade.fillMode = .forwards
                fade.isRemovedOnCompletion = false
                fade.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
                layer?.add(fade, forKey: "settle")
            }
            // The cover goes as the fade starts, on the same clock.
            // The closed WebView has already gone; fade its opaque cover
            // too, rather than snapping it transparent at the first frame.
            fade(cover?.layer, from: leaving ? 1 : 0)
            for (view, _) in moving { fade(view.layer, from: 1) }
            CATransaction.commit()
        }
    }

    /// Calls back once WebKit has drawn each page on screen at its size, or
    /// after the given deadline, whichever comes first. Closing a pane uses
    /// a shorter wait so a late snapshot cannot extend the quick travel.
    private func drawn(within wait: TimeInterval, _ then: @escaping () -> Void) {
        let pages = tabs.indices.compactMap { index -> WKWebView? in
            guard shown(index), let web = page(tabs[index]) as? WKWebView, web.window === window else { return nil }
            return web
        }
        var waiting = pages.count
        var called = false
        let call = {
            guard !called else { return }
            called = true
            then()
        }
        guard waiting > 0 else { return call() }
        // The whole page, drawn tiny: it waits for all of it, copies little.
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = 8
        for web in pages {
            web.takeSnapshot(with: config) { _, _ in
                MainActor.assumeIsolated {
                    waiting -= 1
                    if waiting == 0 { call() }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { call() }
    }

    fileprivate func clearPictures() {
        for view in pictures { view.removeFromSuperview() }
        pictures.removeAll()
    }

    /// Each divider on screen, in the stage from its top-left: for the bench.
    var dividerFrames: [[Double]] {
        dividers.filter { !$0.isHidden && $0.superview != nil }.map { line in
            [line.frame.minX, line.frame.minY, line.frame.width, line.frame.height].map { Double($0) }
        }
    }

    /// Each page on screen, in the stage from its top-left, in the split's
    /// order: for the bench.
    var pageFrames: [[Double]] {
        tabs.indices.compactMap { index in
            guard index < slots.count, !slots[index].isHidden else { return nil }
            let r = slots[index].frame
            return [r.minX, r.minY, r.width, r.height].map { Double($0) }
        }
    }

    /// Divider `index` held, carried to `point` in the stage and let go, as
    /// the hand does it: for the bench.
    func dragDivider(_ index: Int, to point: CGPoint) {
        let lines = dividers.filter { !$0.isHidden }
        guard lines.indices.contains(index) else { return }
        dividerBegan(lines[index].parts)
        dividerMoved(to: point)
        dividerEnded()
    }

    /// The pictures moving now, where each started and where it is going,
    /// and where it is this moment: for the bench.
    var motionNow: [[String: [Double]]] {
        motionLog.compactMap { view, start, end in
            guard view.superview != nil else { return nil }
            let now: CGRect
            if let mask = view.layer?.mask {
                // The pair's page is stationary; the observable motion is
                // the departing clip, in the stage's coordinates.
                now = (mask.presentation()?.frame ?? mask.frame).offsetBy(dx: view.frame.minX, dy: view.frame.minY)
            } else {
                now = view.layer?.presentation()?.frame ?? view.frame
            }
            func box(_ r: CGRect) -> [Double] { [r.minX, r.minY, r.width, r.height].map { Double($0) } }
            return ["from": box(start), "to": box(end), "now": box(now)]
        }
    }
}

/// A page's picture while it moves: a clip with the picture pinned to its
/// top-left. Only the clip moves, nothing in it is redrawn.
private final class MovingPicture: NSView {
    init(frame: NSRect, image: NSImage?, pictureOrigin: CGPoint = .zero) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.masksToBounds = true
        guard let image else { return }
        let picture = NSImageView(frame: CGRect(origin: pictureOrigin, size: image.size))
        picture.image = image
        picture.imageScaling = .scaleNone
        picture.imageAlignment = .alignTopLeft
        picture.wantsLayer = true
        picture.layerContentsRedrawPolicy = .never
        addSubview(picture)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var autoresizesSubviews: Bool { get { false } set {} }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The find bar's box over the page's corner is wider and taller than its
/// pill; a press where the pill isn't goes to the page under it, rather than
/// to the box, which would have kept the click or carried the window off.
private final class FindHost: NSHostingView<FindBar> {
    var pillFrame = CGRect.zero

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Native controls keep their own hits while SwiftUI animates the pill.
        let hit = super.hitTest(point)
        guard hit === self else { return hit }
        let inside = convert(point, from: superview)
        // SwiftUI buttons can be hit on the hosting view itself.
        return Capsule().path(in: pillFrame).contains(inside) ? hit : nil
    }
}

/// A card that places itself by its offset from the page's top-left, in a
/// host as large as the page. A hosting view centres what it holds: the
/// card alone, offset from the centre, came out down and to the right of
/// its box — off the page for a box half way down — and the click meant for
/// it went to the page. Pinned to the top-left, the offset is from there.
struct FromTopLeft<Content: View>: View {
    static var space: String { "PaneStage.card" }
    let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .coordinateSpace(.named(Self.space))
    }
}

/// The accounts' box is the whole page, so the list can hang anywhere on it;
/// the list itself is a small card under the sign-in box. A press on the
/// card picks an account; anywhere else it is the page's, as if the box
/// weren't there — the sign-in box itself above all.
/// The code card's host: as large as the page, but only the card takes a
/// click; the rest of the page is the page's.
final class PairingHost: NSHostingView<FromTopLeft<ApplePairingCard>> {
    /// The sign-in box, from the page's top-left (Browser.ApplePairing.spot).
    var spot = CGRect.zero
    /// Where the card is drawn, from the host's top-left (ApplePairingCard.onFrame).
    var card = CGRect.zero

    override func hitTest(_ point: NSPoint) -> NSView? {
        let inside = convert(point, from: superview)
        // Only the card, where it really is: its height follows its state
        // (the code box, a second line of words, Try again).
        return RoundedRectangle(cornerRadius: 10, style: .continuous).path(in: card).contains(inside)
            ? super.hitTest(point) : nil
    }
}

final class AccountHost: NSHostingView<FromTopLeft<AccountList>> {
    /// The sign-in box, from the page's top-left (Browser.Suggesting.spot).
    var spot = CGRect.zero
    /// Where the card is drawn, from the host's top-left (AccountList.onFrame).
    var card = CGRect.zero
    /// The list up now, for the bench.
    static weak var shown: AccountHost?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { Self.shown = self }
    }

    // Never the keys' view: a press on a row leaves the caret in the page's
    // box, as Safari's list does, so no blur of the box can take the list
    // down under the hand before the row's click is through.
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let inside = convert(point, from: superview)
        // Only the card, where it really is.
        return RoundedRectangle(cornerRadius: 10, style: .continuous).path(in: card).contains(inside)
            ? super.hitTest(point) : nil
    }
}

/// The accounts under a sign-in box and Apple Passwords' code card over a
/// page that isn't on a PaneStage: a site's sized pop-up (PopupWindowView).
/// Drawn by SwiftUI over the page, they were under WebKit's page there, as
/// they once were over the stage (#667): the list was up, nobody saw it,
/// and a click under the box went to the page (idea 1107). Each is a host
/// of its own, laid over the page as large as it, taking a click only on
/// its card.
struct CardsOverPage: View {
    @ObservedObject var browser: Browser
    let tab: Tab.ID

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let asked = browser.suggestionShown, asked.tab == tab {
                AccountsOver(browser: browser, asked: asked)
            }
            if let pairing = browser.applePairing, pairing.tab == tab {
                PairingOver(browser: browser, pairing: pairing)
            }
        }
    }
}

private struct AccountsOver: NSViewRepresentable {
    let browser: Browser
    let asked: Browser.Suggesting

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AccountHost, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height, width.isFinite, height.isFinite else { return nil }
        return CGSize(width: width, height: height)
    }

    func makeNSView(context: Context) -> AccountHost {
        let host = AccountHost(rootView: FromTopLeft(content: AccountList(browser: browser, asked: asked)))
        host.sizingOptions = []
        return host
    }

    func updateNSView(_ host: AccountHost, context: Context) {
        var view = AccountList(browser: browser, asked: asked)
        view.onFrame = { [weak host] in host?.card = $0 }
        host.spot = asked.spot
        host.rootView = FromTopLeft(content: view)
    }
}

private struct PairingOver: NSViewRepresentable {
    let browser: Browser
    let pairing: Browser.ApplePairing

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PairingHost, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height, width.isFinite, height.isFinite else { return nil }
        return CGSize(width: width, height: height)
    }

    func makeNSView(context: Context) -> PairingHost {
        let host = PairingHost(rootView: FromTopLeft(content: card))
        host.sizingOptions = []
        return host
    }

    func updateNSView(_ host: PairingHost, context: Context) {
        var view = card
        view.onFrame = { [weak host] in host?.card = $0 }
        host.rootView = FromTopLeft(content: view)
        host.spot = pairing.spot
    }

    private var card: ApplePairingCard {
        ApplePairingCard(browser: browser, apple: browser.applePasswords, pairing: pairing)
    }
}

extension PaneStage {
    /// The account list's card and its host, in the window, from its
    /// top-left: for the bench, which asks whether the card hangs under the
    /// box it was drawn for.
    static func accountCard() -> (card: CGRect, host: CGRect)? {
        guard let host = AccountHost.shown, let window = host.window, !host.isHidden else { return nil }
        func top(_ r: CGRect) -> CGRect {
            let w = host.convert(r, to: nil)
            return CGRect(x: w.minX, y: window.frame.height - w.maxY, width: w.width, height: w.height)
        }
        return (top(host.card), top(host.bounds))
    }
}
