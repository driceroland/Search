import SwiftUI

// Spaces, paged through: in the column, two fingers sideways go from one to
// the next, the rows following them, as in Arc; in the bar across the top,
// the same up and down, the row of tabs following them — or a mouse wheel's
// notch, one space at a time, or the mouse's back and forward buttons with
// the pointer over the tabs. With Wrap spaces at the ends on, past the
// last comes the first and before the first the last (Browser.spacesWrap);
// otherwise past the last a new one is made in place, and with only one
// space that card still comes. The space's icon turns over as it goes
// (see SpaceDot).

/// The swipe between spaces. It reads the trackpad's own scroll events
/// before anything else sees them, and takes only a gesture that starts over
/// the tabs and sets off clearly along the spaces' axis — sideways in the
/// column, up or down in the bar; everything else (scrolling the tabs, a
/// long row of them sideways) goes on as it would have.
@MainActor
final class SpaceSwipe {
    static let shared = SpaceSwipe()

    private(set) weak var browser: Browser?
    private var monitor: Any?
    private var buttons: Any?
    private var interrupts: Any?
    private var pointer: Any?
    private enum Axis { case undecided, across, along }
    private var axis = Axis.undecided
    private var tracking = false
    /// The glide after a swipe that was taken, which is taken too.
    private var gliding = false
    private var gathered = CGSize.zero
    /// A mouse's wheel over the tabs, as steps between spaces: each notch
    /// one, however quickly they come (SpaceWheel.swift).
    private var wheel = WheelSteps()
    /// Until when a new gesture is let go by: the hand that just brought a
    /// space is often still moving, and its next stroke would take one more.
    private var resting = Date.distantPast
    /// A gesture let go by while resting, kept whole, glide included.
    private var ignoring = false
    /// A gesture begun while resting: let go by only once it shows it goes
    /// back the way the last space came (see moved).
    private var early = false
    /// Which way the last space came: 1 the next, -1 the one before.
    private var lastStep = 0
    /// Where the fingers had the rows lately, for how fast they were going
    /// as they let go (fingerSpeed).
    private var trail: [(at: CFTimeInterval, x: CGFloat)] = []
    /// That speed, in points a second, for the slide that follows (bring);
    /// nil for a slide the fingers didn't start.
    private var letGoSpeed: CGFloat?
    /// When two fingers last moved over the tabs (pressed).
    private var fingersAt: CFTimeInterval = 0
    /// True once the fingers have the rows, a slide they found under way
    /// stopped where it had them (moved), and the rows' place as they did.
    private var holding = false
    private var base: CGFloat = 0
    /// Two fingers resting on the trackpad, moving or not: the hand about
    /// to go on, so the space on its way in isn't taken yet (landSoon).
    private var fingersDown = false
    /// The space on its way in, to be taken a moment after its rows stop.
    private var landing: DispatchWorkItem?
    /// How far the stroke has gone toward the card for a new space (arm),
    /// shown or not.
    private var pulled: CGFloat?
    /// When this stroke began heading for the card, for how long it has.
    private var headed: CFTimeInterval?
    /// The ring is up for this stroke: it was slow enough to mean it.
    private var ringUp = false
    /// A look again, for fingers that slowed and then held still.
    private var ringCheck: DispatchWorkItem?

    /// How long a stroke heads for the card before its ring comes, and
    /// how slow it is going then. A quick stroke only flashed it.
    static let ringWait: CFTimeInterval = 0.2
    static let ringSpeed: CGFloat = 500

    /// Not quite in place: drawn in place, the map still showing (land).
    static let hair: CGFloat = 0.001

    /// How long after a space comes before another can.
    static let rest: TimeInterval = 0.4
    /// How long after a stroke a stroke the other way is the hand coming
    /// back, let go by (began): for all of `rest`, a quick stroke back to
    /// the space just left often did nothing.
    static let back: TimeInterval = 0.2

    /// How far the fingers have to go for the next space to come: 50
    /// points in the column; in a bar only 52 tall, most of its height, so
    /// that scrolling the page with the pointer a little high doesn't.
    static func enough(for browser: Browser) -> CGFloat {
        browser.prefs.sidebar ? 50 : Metrics.strip * 0.6
    }

    /// A page of the spaces: the column's width, or the bar's height.
    static func page(_ browser: Browser) -> CGFloat {
        browser.prefs.sidebar ? browser.prefs.columnWidth : Metrics.strip
    }

    func start(for browser: Browser) {
        // Not a window made out of sight (Browser.makeBeyond): its column,
        // appearing mid-stroke, took the stroke from the window on screen,
        // whose rows stayed out and its colour mixed (OneWindowSwipeTests).
        if !browser.tucked || self.browser == nil { self.browser = browser }
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            MainActor.assumeIsolated { SpaceSwipe.shared.turnsRun(event) || SpaceSwipe.shared.takes(event) } ? nil : event
        }
        buttons = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .swipe]) { event in
            MainActor.assumeIsolated { SpaceSwipe.shared.pressed(event) } ? nil : event
        }
        // ⌃1–⌃9 go on from the space on its way in (Browser.goToSpace).
        interrupts = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .tabletProximity]) { event in
            MainActor.assumeIsolated { PenPan.note(event) }
            if event.type == .tabletProximity { return event }
            if event.type != .keyDown || !event.modifierFlags.contains(.control) {
                MainActor.assumeIsolated { SpaceSwipe.shared.interrupted() }
            }
            return event
        }
        // The pointer setting off once the rows stand still: the hand is
        // going for a tab, not on to another space (landSoon).
        pointer = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
            MainActor.assumeIsolated { PenPan.note(event) }
            if abs(event.deltaX) + abs(event.deltaY) > 2 {
                MainActor.assumeIsolated { SpaceSwipe.shared.reached() }
            }
            return event
        }
    }

    /// The mouse's back and forward buttons over the tabs: the space before,
    /// or the one after. Over the page they stay the page's back and forward
    /// (PageView.otherMouseDown). Past the last space, as with the wheel,
    /// the card for a new one.
    ///
    /// Most mice send them as buttons 3 and 4. A Logitech mouse set up with
    /// Logi Options+, Logitech's own driver, doesn't: it turns them into the
    /// swipe a trackpad sends for going back or forward a page — deltaX 1
    /// for back, -1 for forward, which is how Safari reads it. A swipe of
    /// that kind over the tabs is taken the same way, whoever sends it.
    private func pressed(_ event: NSEvent) -> Bool {
        switch event.type {
        case .otherMouseDown where event.buttonNumber == 3:
            return go(-1, event) || Self.ownPageStep(Browsers.browser(for: window(of: event)), back: true)
        case .otherMouseDown where event.buttonNumber == 4:
            return go(1, event) || Self.ownPageStep(Browsers.browser(for: window(of: event)), back: false)
        case .swipe where event.deltaX != 0:
            return swiped(event.deltaX, event) || Self.ownPageStep(Browsers.browser(for: window(of: event)), back: event.deltaX > 0)
        default: return false
        }
    }

    /// The mouse's back and forward buttons (or Logi Options+'s swipe for
    /// them) away from the tabs, on one of Search's own pages, Settings,
    /// History and the rest: Back and Forward between them, as the arrows
    /// by reload go. Those pages have no PageView to take the buttons, so
    /// they went nowhere. Not with the page in a pair or under a peek,
    /// where the pointer may be over the other page. True when it stepped.
    static func ownPageStep(_ browser: Browser?, back: Bool) -> Bool {
        guard let browser, !browser.peekInFront, let tab = browser.active, tab.page != nil,
              browser.split(for: tab) == nil else { return false }
        if back {
            guard tab.canGoBack else { return false }
            browser.back()
        } else {
            guard tab.canGoForward else { return false }
            browser.forward()
        }
        return true
    }

    /// A swipe between pages. The same stroke over the tabs, sent again as
    /// one (Settings › Trackpad), took a second space after the first: only
    /// a swipe no fingers are moving the rows for counts — a mouse's, as
    /// Logitech's driver sends. The stroke's glide is the fingers' too: a
    /// swipe told as it ended, a second or more after a quick stroke let
    /// go, slid the rows on to the space after (idea 834).
    private func swiped(_ deltaX: CGFloat, _ event: NSEvent) -> Bool {
        guard CACurrentMediaTime() - fingersAt > 0.6 else { return true }
        return go(deltaX > 0 ? -1 : 1, event)
    }

    /// The bench's swipe between pages, told which window and where (feed).
    func feedSwipe(_ deltaX: CGFloat, carrier event: NSEvent, in window: NSWindow, at point: NSPoint) -> Bool {
        fed = (window, point)
        defer { fed = nil }
        return swiped(deltaX, event)
    }

    /// One space on (1) or back (-1), from a button or a swipe over the tabs.
    private func go(_ step: Int, _ event: NSEvent) -> Bool {
        guard let browser = Browsers.browser(for: window(of: event)), !browser.isPopup, browser.showsSpaces,
              !browser.spacesSpread,
              !browser.folded || browser.peeking, overTabs(event, in: browser), !overEditing(event) else { return false }
        self.browser = browser
        let here = shown(browser)
        if columnPageStep(browser, step, from: here) { return true }
        let target = browser.spaceIndex(here, step: step)
        if let other = beyond(browser, target) {
            leave(browser, for: other, step: step)
        } else if target >= 0, target <= furthest(browser) {
            slide(browser, to: target, from: here, step: step)
        }
        return true
    }

    /// Bookmarks, Downloads and History before the first space (ColumnPage): a
    /// step their way, or any step while one is up, is theirs. Before
    /// another profile's space too, being nearer. Going round, past the
    /// first is the last, and only their buttons bring them.
    private func columnPageStep(_ browser: Browser, _ step: Int, from here: Int) -> Bool {
        browser.columnPageStep(step, atFirstSpace: here == 0 && !browser.spacesWrap && !browser.makingSpace)
    }

    /// The furthest page a stroke or a notch can bring: the card for a new
    /// space past the last one, but not while there is only one space. Spaces
    /// just turned on, a stroke over the tabs brought a nameless card that
    /// looked like a second space nobody made; New Space… still opens it.
    /// A stroke of the fingers (`stroke`) does reach it with one space, but
    /// only a long, deliberate one (ended, alone): with no way past the one
    /// space, the swipe Settings offers for spaces sprang back and seemed
    /// broken (#1610). A wheel's notch or a mouse's button has no length to
    /// tell a stray one by, and stays short of it.
    /// Going round (Browser.spacesWrap), never: past the last is the first.
    private func furthest(_ browser: Browser, stroke: Bool = false) -> Int {
        if browser.spacesWrap { return browser.spaces.count - 1 }
        return browser.spaces.count > 1 || browser.makingSpace || stroke ? browser.spaces.count : browser.spaces.count - 1
    }

    /// How many times `enough` a stroke takes to bring the card for a new
    /// space: twice past the last of several, three times past the only one.
    static func toCard(alone: Bool) -> CGFloat { alone ? 3 : 2 }

    /// How far a stroke toward the card has to go, in the fingers' points.
    static func cardTravel(for browser: Browser) -> CGFloat {
        toCard(alone: browser.spaces.count == 1) * enough(for: browser)
    }

    /// With profiles in one window, past this window's first space or its
    /// last: the space of the profile that comes before or after.
    private func beyond(_ browser: Browser, _ target: Int) -> UUID? {
        if target < 0 { return browser.spaceBeyond(-1) }
        if target >= browser.spaces.count, !browser.makingSpace { return browser.spaceBeyond(1) }
        return nil
    }

    /// Off to another profile's space: this window's rows go the way the
    /// fingers went, and that profile's window takes this one's place, its
    /// rows coming in from the other side (see OneWindow.swift).
    private func leave(_ browser: Browser, for space: UUID, step: Int) {
        // The switch under a picture still to come (ColumnCarry.afterTurn).
        guard ColumnCarry.pending == nil else { return }
        let width = SpaceSwipe.page(browser)
        land(browser)
        browser.spaceStep = step
        resting = Date().addingTimeInterval(SpaceSwipe.rest)
        lastStep = step
        let arrived = {
            SpaceSwipe.switchProfile(browser, to: space, arriving: step)
            guard let next = Browsers.front, next !== browser, next.spaceID == space else { return }
            self.browser = next
            // Drawn ready for the next stroke on from there.
            DispatchQueue.main.async { [weak next] in next?.lookBeyond() }
        }
        // In full screen the column slides out on Core Animation, through
        // the switch's long turn; the switch a turn later, once it is on screen.
        if ColumnCarry.start(browser, step: step, speed: letGoSpeed) {
            ColumnCarry.afterTurn(browser, arrived)
            return
        }
        // These rows slide out and that profile's tabs glide in once its
        // window has taken this one's place (#2026). Carried into place
        // beside these (PeekBeyond), its window came in with nothing left
        // to glide and the switch read as a jump (Browser.drawsBeyond,
        // OneWindowSwipeTests).
        carry(browser, to: CGFloat(-step) * width, then: arrived)
    }

    /// `browser` gone to another profile's space `space`, its rows `step`'s
    /// way, with no animation: the rows leaving back in place, unless they
    /// stay out (rowsStayOut).
    static func switchProfile(_ browser: Browser, to space: UUID, arriving step: Int) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            let window = browser.window
            browser.switchSpace(to: space, arriving: step)
            let revealing = window.flatMap(Browsers.slot(of:))?.revealing == true
            if !rowsStayOut(tucked: browser.tucked, revealing: revealing) { browser.spaceSwipe = 0 }
        }
    }

    /// A trade in full screen (Browsers.rehost) left the leaving view showing
    /// over the coming one: its rows stay out until that view is hidden or
    /// moved, which puts them back. Back in place while it shows, they came
    /// in again for a frame or two.
    static func rowsStayOut(tucked: Bool, revealing: Bool) -> Bool { tucked && revealing }

    /// Where the rows leaving wait out of sight under ColumnCarry's picture:
    /// four pages on, the way the step sends them, where the map parks a page
    /// (SwipeShift) — and past every space's page, so none comes in place
    /// from a space in the middle (⌃1–⌃9 from there).
    static func parked(_ browser: Browser, step: Int) -> CGFloat {
        -CGFloat(step) * CGFloat(max(4, browser.spaces.count + 1)) * page(browser)
    }

    /// Another profile's window about to come in place of this one (leave,
    /// and ⌃1–⌃9 or the menu through Browser.goToSpace; Browsers.join): its
    /// rows a page over, on the side `step` says, before it is on screen.
    /// With Reduce Motion they stay where they are.
    static func ready(_ next: Browser, step: Int) {
        next.spaceStep = step
        guard !Motion.reduced else { return }
        next.spaceSwipe = CGFloat(step) * page(next) * profileGap
    }

    /// How far another profile's rows come from, a page's worth: further
    /// than the next space's of the same profile (the rows leaving go a
    /// whole page first), never so far as to seem another place. From a
    /// whole page, with the whole page out before it, a profile seemed far
    /// off.
    static let profileGap: CGFloat = 0.4

    /// Its window come: the rows glide in from there, as a space's of the
    /// same profile do.
    static func arrive(_ next: Browser) {
        guard next.spaceSwipe != 0 else { return }
        let slot = next.window.flatMap(Browsers.slot(of:))
        // Once the window's first frame with it is drawn: the glide's first
        // steps came after that frame's long work, and stood still through it.
        NextFrame.after(next.window?.contentView) {
            slot?.revealComing()
            // Switched away again meanwhile: nothing to glide.
            guard !next.tucked else {
                next.spaceSwipe = 0
                return
            }
            // Then the view left in its window goes (Browsers.rehost).
            SwipeGlide.start(next, to: 0, done: { slot?.endMove() })
        }
    }

    /// Space `id` brought in from the side `step` says: its page in front at
    /// once (Browser.showAhead), its rows — drawn ahead, beside these —
    /// carried into place a frame at a time from wherever the fingers left
    /// them, and only once they stand there the space itself, its rows
    /// drawn where those just stopped. Taking the space first and then
    /// moving its rows, the column made over its whole row before the
    /// first frame of the slide, and the slide began with a jolt.
    ///
    /// In the column the rows are the map's (SideBar.others), and the space
    /// is taken only once they stand still with no fingers moving them: a
    /// stroke begun while they slide carries them on from there, to the
    /// space after, and nothing is built until the hand is done. Taken as
    /// each came, a quick run across the spaces stalled at every one, up to
    /// a fifth of a second for a long space, and its next stroke waited.
    func bring(_ browser: Browser, _ id: UUID, step: Int) {
        // Landing clears the heading and preview. Finish the previous
        // switch before giving the next one its colour and address.
        if browser.prefs.sidebar {
            SwipeGlide.pause()
            // One that came from further along is taken before going on.
            if let coming = browser.spaceComing, let at = browser.spaces.firstIndex(where: { $0.id == coming }),
               !browser.naturalSlot(browser.comingSlot, of: at, from: taken(browser)) {
                land(browser)
            }
        } else {
            SwipeGlide.stop()
        }
        if browser.spaceHeading != id { withAnimation(Motion.quick) { browser.spaceHeading = id } }
        let width = SpaceSwipe.page(browser)
        resting = Date().addingTimeInterval(SpaceSwipe.rest)
        lastStep = step
        browser.spaceStep = step
        guard !browser.prefs.sidebar else { return glide(browser, to: id, step: step, width: width) }
        browser.spaceComing = id
        // From further along: the bar's row beside drawn again for it.
        let jumps = browser.spaces.firstIndex { $0.id == id } != browser.spaceIndex(taken(browser), step: step)
        if jumps { browser.mapDrawn.value += 1 }
        browser.showAhead(id)
        SwipeGlide.start(browser, to: -CGFloat(step) * width, speed: letGoSpeed, land: {
            if jumps { browser.mapDrawn.value += 1 }
            browser.spaceComing = nil
            browser.pageAhead = nil
            browser.makingSpace = false
            browser.switchSpace(to: id)
            // Its rows are the column's own now, and their place is its.
            return 0
        })
    }

    /// Along the map to space `id`: the one beside the space it shows, or
    /// back to its own; one from further along (⌃1–⌃9) is drawn beside it
    /// (Browser.mapSlot).
    private func glide(_ browser: Browser, to id: UUID, step: Int, width: CGFloat) {
        let here = taken(browser), from = shown(browser)
        guard let to = browser.spaces.firstIndex(where: { $0.id == id }) else { return }
        // A page on from where the rows are now, the way they go: round the
        // end too, where the map already draws the first after the last.
        let fromSlot = from == here ? 0 : browser.comingSlot
        let slot = to == here ? 0 : to == from ? fromSlot : fromSlot + step
        // On a reversal the heading comes home but no space changes hands.
        let back = to == here
        let coming = back ? nil : id
        let moved = browser.spaceComing != coming || browser.comingSlot != slot
        browser.spaceComing = coming
        browser.comingSlot = slot
        // Drawn out of its order: the map is drawn again, even mid-swipe.
        if moved, !browser.naturalSlot(slot, of: to, from: here) { browser.mapDrawn.value += 1 }
        landing?.cancel()
        // Its page comes halfway: put in front as they set off, the
        // stage's work (and a page asleep woken) stalled the slide's first
        // frames, and on a run across the spaces each one's page was loaded
        // on the way; put there as they stopped, the page fell behind them.
        SwipeGlide.start(browser, to: -CGFloat(slot) * width, speed: letGoSpeed, halfway: { [weak browser] in
            guard let browser, browser.spaceComing == id || id == browser.spaceID else { return }
            browser.showAhead(id)
        }) { [weak self, weak browser] in
            guard let self, let browser, browser.spaceComing == id || id == browser.spaceID else { return }
            // Back on its own space: its heading was only the way back; at
            // rest spaceID is its own heading (switchSpace clears it on a
            // real switch).
            if back, browser.spaceComing == nil, browser.spaceHeading == id { browser.spaceHeading = nil }
            // Web pages and New Tab crossfade halfway. Wait for the rows
            // to stop before building internal pages (#1845): a long
            // Settings page held the slide a third of a second.
            browser.aheadDrawn.value += 1
            self.landSoon(browser)
        }
    }

    /// The space on its way in taken once the hand has been still a moment,
    /// or as the pointer sets off (reached): taken the moment its rows
    /// stopped, a quarter of a second of work for a long space, a stroke
    /// begun just after waited for it — and a third of a second after, a
    /// quick next stroke still ran into it, and started late or not at all.
    /// Its rows in the map are drawn as the column's will be, so nothing
    /// shows it.
    private func landSoon(_ browser: Browser) {
        landing?.cancel()
        guard browser.spaceComing != nil else { return }
        // A second blank preview has no fade of its own. The first fade
        // may also have finished while the fingers held the rows.
        if browser.pageAhead?.isBlank == true, browser.blankFade == nil, !fingersHold(browser) {
            return land(browser)
        }
        // For the pointer's moves to be told (reached).
        browser.window?.acceptsMouseMovedEvents = true
        let work = DispatchWorkItem { [weak self, weak browser] in
            guard let self, let browser, !self.fingersDown, !(self.tracking && self.holding) else { return }
            self.land(browser)
        }
        landing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// The pointer moved: the space on its way in taken, once its rows
    /// stand still and no fingers are on them.
    private func reached() {
        guard let browser, browser.spaceComing != nil, SwipeGlide.idle, !fingersDown, !tracking else { return }
        land(browser)
    }

    /// A key or a click: the space on its way in taken first, for it to
    /// be the one they act on.
    private func interrupted() {
        if let browser { land(browser) }
    }

    /// The space on its way in, taken: its rows the column's own, from
    /// where the map had them — still on their way, if they were.
    func land(_ browser: Browser) {
        guard let id = browser.spaceComing else { return }
        landing?.cancel()
        let width = SpaceSwipe.page(browser)
        let shift = CGFloat(browser.comingSlot) * width
        browser.spaceComing = nil
        browser.comingSlot = 0
        browser.pageAhead = nil
        if browser.makingSpace { browser.makingSpace = false }
        browser.switchSpace(to: id)
        browser.spaceSwipe += shift
        SwipeGlide.rebase(by: shift)
        base += shift
        // Its rows in the map a turn longer, a hair off their place and drawn
        // on it: the column's own scroll to its tab in front can come a pass
        // after the space, and shown at once, they were where the last space
        // left them for a frame, and then jumped.
        if browser.spaceSwipe == 0, SwipeGlide.idle, !holding {
            browser.spaceSwipe = SpaceSwipe.hair
            DispatchQueue.main.async { [weak browser] in
                guard let browser, browser.spaceSwipe == SpaceSwipe.hair else { return }
                browser.spaceSwipe = 0
            }
        }
    }

    /// The space the column has, and the one it shows: the one on its way
    /// in, if one is. One past the last while the card for a new one is up.
    private func taken(_ browser: Browser) -> Int {
        browser.makingSpace ? browser.spaces.count : (browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0)
    }

    private func shown(_ browser: Browser) -> Int {
        guard !browser.makingSpace, let id = browser.spaceComing else { return taken(browser) }
        return browser.spaces.firstIndex { $0.id == id } ?? taken(browser)
    }

    /// For the bench: ⌃1–⌃9 slide in a hidden window too, where they'd
    /// otherwise switch at once (Browser.goToSpace).
    static var glidesHidden = false

    /// The rows carried on to `offset`, where the next space's lie, and then
    /// `arrived`. With Reduce Motion on nothing travels: `arrived` at once,
    /// and the space is simply there, as a swipe let go short already
    /// snaps back without moving (Motion.settle).
    private func carry(_ browser: Browser, to offset: CGFloat, then arrived: @escaping () -> Void) {
        guard !Motion.reduced else { return arrived() }
        // A frame at a time: animated by SwiftUI, the rows made for where the map parks a page a whole page away, off to the right.
        SwipeGlide.start(browser, to: offset, speed: letGoSpeed, done: arrived)
    }

    /// Where the tabs are: the column, or the bar across the top.
    private func overTabs(_ event: NSEvent, in browser: Browser) -> Bool {
        guard let window = window(of: event), window === browser.window else { return false }
        let point = point(of: event)
        if browser.prefs.sidebar {
            return browser.prefs.sidePosition == .right
                ? point.x >= window.frame.width - browser.prefs.columnWidth
                : point.x < browser.prefs.columnWidth
        }
        return point.y > window.frame.height - Metrics.strip
    }

    /// A mouse's wheel up or down over the run of tabs across the top, when
    /// it holds more than it shows: given to the run's scroll view sideways
    /// (WheelSteps.sideways, idea 1702). True when it was.
    func turnsRun(_ event: NSEvent) -> Bool {
        guard let window = window(of: event), let over = Browsers.browser(for: window) else { return false }
        let point = point(of: event)
        let run = over.topRun
        // The run's frame is SwiftUI's, from the window's top left.
        let flipped = CGPoint(x: point.x, y: window.frame.height - point.y)
        guard WheelSteps.sideways(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                                  precise: event.hasPreciseScrollingDeltas, phase: event.phase,
                                  momentum: event.momentumPhase, sidebar: over.prefs.sidebar,
                                  overflowing: run.overflowing, overRun: run.frame.contains(flipped)),
              let content = window.contentView,
              let scroller = Self.scrollView(at: content.convert(point, from: nil), in: content) else { return false }
        Self.shift(scroller, by: WheelSteps.runShift(dy: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas))
        return true
    }

    /// Moves a scroll view's content sideways `by` points, within its ends.
    static func shift(_ scroller: NSScrollView, by: CGFloat) {
        guard let document = scroller.documentView else { return }
        let clip = scroller.contentView
        var origin = clip.bounds.origin
        origin.x = WheelSteps.runOrigin(at: origin.x, by: by, content: document.frame.width, shown: clip.bounds.width)
        guard origin.x != clip.bounds.origin.x else { return }
        clip.scroll(to: origin)
        scroller.reflectScrolledClipView(clip)
    }

    /// The scroll view that goes sideways under a point of `content`.
    static func scrollView(at point: NSPoint, in content: NSView) -> NSScrollView? {
        var view = content.hitTest(point)
        while let at = view {
            if let scroller = at as? NSScrollView,
               let document = scroller.documentView, document.frame.width > scroller.contentView.bounds.width + 0.5 {
                return scroller
            }
            view = at.superview
        }
        return nil
    }

    /// Over the field being typed in, the address in the column or a tab's
    /// name: a long one is moved along with two fingers, sideways as a space
    /// is gone to, so it keeps them. The window's field editor tells which
    /// field it is; a page's own fields are under the page, not the tabs.
    private func overEditing(_ event: NSEvent) -> Bool {
        guard let window = window(of: event), let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
              let field = editor.delegate as? NSTextField, field.window === window else { return false }
        return field.convert(field.bounds, to: nil).contains(point(of: event))
    }

    /// The bench's way in (Bench "spacestroke"): a trackpad's scroll
    /// events, made up off any window, read as the monitor reads the real
    /// ones, told which window they are over and where.
    func feed(_ event: NSEvent, in window: NSWindow, at point: NSPoint) -> Bool {
        fed = (window, point)
        defer { fed = nil }
        return takes(event)
    }
    private var fed: (window: NSWindow, point: NSPoint)?
    private func window(of event: NSEvent) -> NSWindow? { fed?.window ?? event.window }
    private func point(of event: NSEvent) -> NSPoint { fed?.point ?? event.locationInWindow }

    /// True for an event the swipe keeps for itself.
    private func takes(_ event: NSEvent) -> Bool {
        // The window the fingers are over, at the start of a gesture or a
        // turn of the wheel; the rest of a gesture stays with it.
        let wheeled = WheelSteps.isWheel(precise: event.hasPreciseScrollingDeltas, phase: event.phase, momentum: event.momentumPhase)
        if event.phase == .began || wheeled, let over = Browsers.browser(for: window(of: event)) {
            browser = over
        }
        guard let browser, browser.showsSpaces, !browser.folded || browser.peeking else { return false }
        // With every space side by side the column is under the panels: a
        // stroke there scrolls them, and brings no space (SpacesSpread).
        if browser.spacesSpread, wheeled || event.phase == .began {
            if event.phase == .began { tracking = false }
            return false
        }
        // A mouse wheel over the tabs: a notch along the spaces' axis — up or down
        // in the bar, sideways in the column — brings one space. In the column
        // only a notch more sideways than up or down: scrolling the tabs is
        // never taken for it. A sideways notch brings the space two fingers
        // swiping the same way would: a wheel turned that way sends the
        // opposite sign to their stroke's, so its dx is read the other way.
        // Every notch one space, turned however quickly, and a wheel its
        // driver smooths into points (Logi Options+) the same (WheelSteps):
        // a spin used to bring one, and then wait for the wheel to rest.
        if wheeled {
            // A pen's pan carries the spaces the way it carries the page (PenPan).
            let pen = PenPan.isPen(event)
            let along = WheelSteps.along(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, sidebar: browser.prefs.sidebar, pen: pen)
            guard along != 0, overTabs(event, in: browser), !overEditing(event) else { return false }
            let step = wheel.feed(along, notched: !event.hasPreciseScrollingDeltas, pen: pen, at: CACurrentMediaTime())
            guard step != 0 else { return true }
            let here = shown(browser)
            if columnPageStep(browser, step, from: here) { return true }
            let target = browser.spaceIndex(here, step: step)
            if let other = beyond(browser, target) {
                leave(browser, for: other, step: step)
            } else if target >= 0, target <= furthest(browser) {
                slide(browser, to: target, from: here, step: step)
            }
            return true
        }
        // The glide after a stroke taken is the stroke's still: a swipe
        // between pages told as it ends is that same stroke (swiped).
        if !event.momentumPhase.isEmpty {
            if gliding { fingersAt = CACurrentMediaTime() }
            return gliding
        }
        if tracking || event.phase == .began { fingersAt = CACurrentMediaTime() }
        switch event.phase {
        case .mayBegin:
            fingersDown = true
            return false
        case .began:
            fingersDown = true
            gliding = false
            ignoring = false
            // Only a gesture that starts over the tabs, and not over a field
            // being typed in: there it moves along the text (RoomyField).
            guard overTabs(event, in: browser), !overEditing(event) else {
                tracking = false
                return false
            }
            began()
            if ignoring { return true }
            return moved(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
        case .changed:
            if ignoring { return true }
            guard tracking else { return false }
            return moved(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY)
        case .ended, .cancelled:
            fingersDown = false
            // Fingers lifted without going anywhere: the space can come.
            if !tracking, SwipeGlide.idle { landSoon(browser) }
            if ignoring {
                ignoring = false
                gliding = true
                return true
            }
            guard tracking else { return false }
            let taken = axis == .across
            ended(cancelled: event.phase == .cancelled)
            gliding = taken
            return taken
        default:
            return false
        }
    }

    // MARK: - the gesture, apart from where its events come from (the bench drives these)

    func began(at now: Date = Date()) {
        // The fingers take the rows from wherever a slide has them: in the
        // column, once they move them (moved), the space on its way in not
        // taken yet; in the bar, taken now.
        if browser?.prefs.sidebar != true { SwipeGlide.stop() }
        holding = false
        axis = .undecided
        gathered = .zero
        trail = []
        // Just after a space came, the hand's next stroke is let go by if
        // it goes back the way it came (moved): that is the hand coming back.
        // On the same way it is the next space, quickly — every stroke let
        // go by for 0.4 s, a quick run across the spaces stalled at each.
        early = now <= resting.addingTimeInterval(SpaceSwipe.back - SpaceSwipe.rest)
        ignoring = false
        tracking = true
        dropRing()
        // Another profile's space past either end, drawn for the fingers to
        // bring in when Browser.drawsBeyond is on (PeekBeyond): read now,
        // while the stroke is still deciding which way it goes.
        browser?.lookBeyond()
        // That profile's window, made out of sight now rather than as the
        // fingers let go (Browser.makeBeyond).
        DispatchQueue.main.async { [weak browser] in browser?.makeBeyond() }
    }

    /// The ring gone, and the stroke's count of it started again.
    private func dropRing() {
        pulled = nil
        headed = nil
        ringUp = false
        ringCheck?.cancel()
        ringCheck = nil
        browser?.cardPull.value = nil
    }

    /// The fingers mean it: headed for the card a moment, and going slowly
    /// now, or not moving at all.
    private func deliberate() -> Bool {
        guard let headed else { return false }
        let now = CACurrentMediaTime()
        guard now - headed >= SpaceSwipe.ringWait else { return false }
        guard let last = trail.last, now - last.at < 0.05 else { return true }
        return abs(fingerSpeed()) < SpaceSwipe.ringSpeed
    }

    /// The ring toward the card for a new space (CardRing): how far the
    /// stroke has gone of the way that brings it, from the very number
    /// ended() decides by, so the ring, its fill and the tap can't disagree
    /// with what letting go does. Closed, the trackpad taps once, as a
    /// dragged tab does crossing into place; turned back and closed again,
    /// it taps again.
    private func arm(_ browser: Browser) {
        let travel = gathered.width
        let pull: CGFloat? = toCard(travel, in: browser)
            ? min(1, abs(travel) / SpaceSwipe.cardTravel(for: browser)) : nil
        let was = pulled
        pulled = pull
        // The firmer of the Mac's taps, the one a force click's second
        // level gives: the light one was lost under a moving stroke. It
        // taps whether the ring is up or not.
        if pull == 1, (was ?? 0) < 1 {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        if pull == nil {
            headed = nil
            ringCheck?.cancel()
        } else if headed == nil {
            headed = CACurrentMediaTime()
            lookAgain()
        }
        // Only for a stroke slow enough to mean it: a quick one brought the
        // ring in and out of focus in a blink, a smudge and nothing more.
        // Once up, it stays for the stroke, turned back and on again.
        if !ringUp, pull != nil, deliberate() { ringUp = true }
        let shown = ringUp ? pull : nil
        if browser.cardPull.value != shown { browser.cardPull.value = shown }
    }

    /// Looks again in a moment while the ring isn't up, as fingers held
    /// still send nothing to look by.
    private func lookAgain() {
        ringCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.tracking, !self.ringUp, self.headed != nil, let browser = self.browser else { return }
                self.arm(browser)
                if !self.ringUp { self.lookAgain() }
            }
        }
        ringCheck = check
        let wait = headed.map { max(0.03, SpaceSwipe.ringWait - (CACurrentMediaTime() - $0)) } ?? 0.05
        DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.01, execute: check)
    }

    /// True while the gesture is this one's to take. The spaces lie
    /// sideways in the column and one above the other in the bar.
    @discardableResult
    func moved(dx: CGFloat, dy: CGFloat) -> Bool {
        guard tracking, let browser else { return false }
        let (step, aside) = browser.prefs.sidebar ? (dx, dy) : (dy, dx)
        gathered.width += step
        gathered.height += aside
        if axis == .undecided {
            guard abs(gathered.width) + abs(gathered.height) > 6 else { return false }
            // A quick stroke is seldom quite level: at one and a half
            // times as far across as up or down, it was often taken for a
            // scroll of the rows.
            axis = abs(gathered.width) > abs(gathered.height) * 1.2 ? .across : .along
            // Scrolling the rows: those of the space on its way in.
            if axis == .along { land(browser) }
        }
        guard axis == .across else { return false }
        if early {
            early = false
            // Fingers to the left bring the next space (ended).
            let step = gathered.width < 0 ? 1 : -1
            if step != lastStep {
                ignoring = true
                tracking = false
                return true
            }
        }
        // Bookmarks or Downloads on screen: the rows stay aside, and the
        // stroke only says which way the pages go as it ends.
        if browser.columnPage != nil {
            holding = true
            return true
        }
        if !holding {
            holding = true
            // Scrolled since the map drew this space: drawn again, as the
            // column is now.
            if browser.mapScroll(fits: browser.mapDrew.fits) != browser.mapDrew.scrolled { browser.mapDrawn.value += 1 }
            SwipeGlide.pause()
            // From where they are, not jumping the few points it took to
            // tell which way the fingers go.
            base = browser.spaceSwipe == 0 ? 0 : browser.spaceSwipe - resisted(gathered.width, in: browser)
        }
        browser.spaceSwipe = oneAtATime(base + resisted(gathered.width, in: browser), in: browser)
        arm(browser)
        let now = CACurrentMediaTime()
        trail.append((now, browser.spaceSwipe))
        trail.removeAll { now - $0.at > 0.08 }
        return true
    }

    /// How fast the fingers were carrying the rows over their last moves.
    private func fingerSpeed() -> CGFloat {
        guard let first = trail.first, let last = trail.last, last.at - first.at > 0.008 else { return 0 }
        return (last.x - first.x) / CGFloat(last.at - first.at)
    }

    /// Along the spaces' axis, whichever it is — for the bench.
    @discardableResult
    func moved(along travel: CGFloat) -> Bool {
        guard let browser else { return false }
        return browser.prefs.sidebar ? moved(dx: travel, dy: 0) : moved(dx: 0, dy: travel)
    }

    func ended(cancelled: Bool = false) {
        let held = holding
        tracking = false
        holding = false
        dropRing()
        guard let browser, axis == .across, held else { return }
        let travel = gathered.width
        let speed = fingerSpeed()
        let here = shown(browser)
        // Far enough, or a flick: short, but quick and still going that way
        // as the fingers let go. Only the distance counted, and a quick
        // stroke, over before it had gone far, snapped back as if not made.
        let flick = abs(travel) >= 12 && abs(speed) > 400 && (speed < 0) == (travel < 0)
        // The card for a new space takes a longer stroke, and no flick;
        // longer still past the only space (furthest).
        let far = toCard(travel, in: browser)
            ? abs(travel) >= SpaceSwipe.cardTravel(for: browser)
            : abs(travel) >= SpaceSwipe.enough(for: browser) || flick
        // Fingers to the left, or up, bring what is next.
        let step = travel < 0 ? 1 : -1
        if browser.columnPage != nil {
            if far, !cancelled { _ = columnPageStep(browser, step, from: here) }
            return
        }
        if far, !cancelled, columnPageStep(browser, step, from: here) {
            // The rows, given a little past the first space, back in place.
            if Motion.reduced { browser.spaceSwipe = 0 } else { SwipeGlide.start(browser, to: 0, speed: speed) }
            return
        }
        let target = cancelled || !far ? here : browser.spaceIndex(here, step: step)
        if target != here, let other = beyond(browser, target) {
            letGoSpeed = speed
            leave(browser, for: other, step: step)
            letGoSpeed = nil
            return
        }
        guard target != here, target >= 0, target <= furthest(browser, stroke: true) else {
            cardComing(browser, false)
            // Resume a reversal too. Its halfway callback restores the
            // original page even though no new space is coming.
            if Motion.reduced {
                browser.spaceSwipe = 0
            } else if !browser.makingSpace,
                      browser.spaceComing != nil || browser.spaceHeading == browser.spaceID {
                letGoSpeed = speed
                bring(browser, browser.spaceComing ?? browser.spaceID, step: lastStep)
                letGoSpeed = nil
            } else {
                SwipeGlide.start(browser, to: 0, speed: speed)
            }
            return
        }
        letGoSpeed = speed
        slide(browser, to: target, from: here, step: step)
        letGoSpeed = nil
    }

    /// Whether fingers have `browser`'s rows now (WashMix).
    func fingersHold(_ browser: Browser) -> Bool { tracking && holding && self.browser === browser }

    /// One space a stroke, as letting go brings (ended): the rows go as far
    /// as the space beside the one shown and, past it, give only a little
    /// more, as at either end. Pulled on, they brought the space after into
    /// sight, a third of it and more, and letting go took the one between.
    private func oneAtATime(_ offset: CGFloat, in browser: Browser) -> CGFloat {
        guard !browser.makingSpace else { return offset }
        let page = SpaceSwipe.page(browser)
        // Where the space shown lies: its own place, or the one on its way in.
        let rest = browser.spaceComing == nil ? 0 : -CGFloat(browser.comingSlot) * page
        let along = offset - rest
        let over = abs(along) - page
        guard over > 0 else { return offset }
        let give = SpaceSwipe.oneStepGive(page)
        return rest + (along < 0 ? -1 : 1) * (page + give * over / (over + give))
    }

    /// How much further than the next space the rows can be pulled: a
    /// little, so that they give rather than stop dead, and never so far
    /// that the space after shows past the page's own margin.
    static func oneStepGive(_ page: CGFloat) -> CGFloat { min(12, page * 0.1) }

    /// Nothing that way: the rows give a little, and come back. Toward the
    /// card for a new space they go heavily, for it not to come by chance.
    /// Going round, there is always something that way.
    private func resisted(_ travel: CGFloat, in browser: Browser) -> CGFloat {
        let here = shown(browser)
        let blocked = !browser.spacesWrap
            && ((travel > 0 && here == 0 && browser.profileBeyond(-1) == nil) || (travel < 0 && here >= furthest(browser, stroke: true)))
        return blocked ? Self.blockedGive(travel, sidebar: browser.prefs.sidebar)
            : toCard(travel, in: browser) ? travel * 0.6 : travel
    }

    /// How far the rows follow fingers going where there is no space: a
    /// quarter of the way sideways in the column, as a page gives at its
    /// end; not at all in the bar across the top, only as tall as its tabs,
    /// where a quarter took the whole row up or down out of it and back
    /// (reported: "you can scroll tabs vertically").
    nonisolated static func blockedGive(_ travel: CGFloat, sidebar: Bool) -> CGFloat { sidebar ? travel / 4 : 0 }

    /// Fingers going from the last space toward the card for a new one.
    private func toCard(_ travel: CGFloat, in browser: Browser) -> Bool {
        travel < 0 && !browser.spacesWrap && !browser.makingSpace && shown(browser) == browser.spaces.count - 1
            && beyond(browser, browser.spaces.count) == nil
    }

    /// The pages carry on the way the fingers went until the next one is
    /// where this one was; then it becomes the one on screen, in the same
    /// frame and without anything moving — it was already there. One past
    /// the last space is the card for a new one. `step`: the way they go,
    /// when not the way the spaces' order says (round from the last).
    func slide(_ browser: Browser, to target: Int, from here: Int, step forced: Int? = nil) {
        let width = SpaceSwipe.page(browser)
        let step = forced ?? (target > here ? 1 : -1)
        cardComing(browser, target == browser.spaces.count)
        if browser.makingSpace, target != browser.spaces.count {
            browser.cancelSpaceCreation()
            // Off the card now, the rows where they are: left on it until
            // the space behind it was taken, a moment after its rows
            // stopped, the next stroke back started from the card again,
            // and brought that same space back.
            browser.makingSpace = false
            // The card took the keys, but returning to the same space
            // skips the focus request in Browser.enter.
            if browser.spaces[target].id == browser.spaceID, browser.active?.isBlank == true {
                browser.askFocus()
            }
            let shift = CGFloat(browser.spaces.count - taken(browser)) * width
            browser.spaceSwipe -= shift
            SwipeGlide.rebase(by: -shift)
            base -= shift
        }
        let away = CGFloat(-step)
        browser.spaceStep = step
        resting = Date().addingTimeInterval(SpaceSwipe.rest)
        lastStep = step
        // Another space: its page in front the moment the fingers let go,
        // its rows carried on into place from where they left them, and the
        // space taken once they stand there (bring). The card for a new
        // space, as before.
        if target < browser.spaces.count, !Motion.reduced {
            bring(browser, browser.spaces[target].id, step: step)
            return
        }
        // From the space the column shows, taken first.
        land(browser)
        // Carried there a frame at a time, as a space's rows are (bring):
        // carried as one animation to their end, the last space's rows took
        // where they stop for the place they park, out of sight four pages
        // on, and were animated there, passing back across the column, whole,
        // as the card came in.
        let arrived = {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                if target == browser.spaces.count {
                    browser.makingSpace = true
                } else {
                    browser.makingSpace = false
                    browser.switchSpace(to: browser.spaces[target].id)
                }
                self.cardComing(browser, false)
                browser.spaceSwipe = 0
            }
        }
        if Motion.reduced { return arrived() }
        SwipeGlide.start(browser, to: away * width, speed: letGoSpeed, done: arrived)
    }

    /// The card on its way in, or not: the map drawn again, going round or
    /// not (Browser.spacesWrap).
    private func cardComing(_ browser: Browser, _ on: Bool) {
        guard browser.cardComing != on else { return }
        browser.cardComing = on
        browser.mapDrawn.value += 1
    }
}

// MARK: - the card

/// A new space, made where the next one would have been: its name, its
/// icon, and on its way. Escape, Cancel or two fingers back leave it.
struct NewSpaceCard: View {
    @ObservedObject var browser: Browser
    /// In the bar across the top: one row, the height of the tabs.
    var inline = false
    @State private var name = ""
    @State private var icon = "briefcase"
    @State private var choosing = false
    /// Signed in where the other spaces are, or starting afresh.
    @State private var shared = true
    @State private var hovering = false
    @FocusState private var typing: Bool
    /// Its parts drawn: once the card has landed and is the one on screen
    /// (#1757), never while the fingers are still bringing it.
    @State private var shown = false

    private var saying: String {
        shared ? "Signed in wherever your other spaces are." : "Its own cookies and sign-ins, starting from none."
    }

    var body: some View {
        Group {
            if inline {
                // The bar's row: the icon, the name, the sign-ins, and on its way.
                HStack(spacing: 8) {
                    pick(size: 13, box: CGSize(width: 28, height: 26))
                        .modifier(CardPiece(shown: shown, step: 0))
                    field
                        .frame(width: 170)
                        .modifier(CardPiece(shown: shown, step: 1))
                    Segmented(options: [(true, "Signed in"), (false, "Signed out")], selection: $shared)
                        .fixedSize()
                        .help(saying)
                        .modifier(CardPiece(shown: shown, step: 2))
                    Pill("Cancel") { cancel() }
                        .modifier(CardPiece(shown: shown, step: 3))
                    Pill("Create", filled: true) { create() }
                        .modifier(CardPiece(shown: shown, step: 3))
                    if let folder = browser.spaceFromFolder {
                        from(folder, inline: true)
                            .modifier(CardPiece(shown: shown, step: 4))
                    }
                }
                .frame(height: Metrics.strip)
            } else {
                VStack(spacing: 12) {
                    pick(size: 20, box: CGSize(width: 44, height: 40))
                        .modifier(CardPiece(shown: shown, step: 0))
                    VStack(spacing: 4) {
                        Text("New space")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                        Text("Its own tabs.")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.muted)
                            .multilineTextAlignment(.center)
                    }
                    .modifier(CardPiece(shown: shown, step: 1))
                    field
                        .modifier(CardPiece(shown: shown, step: 2))
                    // Most people want Google and the rest to know them here too;
                    // some want a clean slate.
                    VStack(spacing: 6) {
                        Segmented(options: [(true, "Signed in"), (false, "Signed out")], selection: $shared, wide: true)
                        Text(saying)
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.muted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .modifier(CardPiece(shown: shown, step: 3))
                    HStack(spacing: 8) {
                        Pill("Cancel") { cancel() }
                        Pill("Create", filled: true) { create() }
                    }
                    .modifier(CardPiece(shown: shown, step: 4))
                    if let folder = browser.spaceFromFolder {
                        from(folder, inline: false)
                            .modifier(CardPiece(shown: shown, step: 5))
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear { icon = browser.freeIcon }
        // Made from a bookmarks folder: its name to start from.
        .onChange(of: browser.spaceFromFolder?.id, initial: true) { _, id in
            if id != nil, let folder = browser.spaceFromFolder { name = folder.title }
        }
        // The card is drawn during the swipe. Only the landed card takes the keys.
        .onChange(of: browser.makingSpace, initial: true) { _, making in
            guard making else { shown = false; return }
            DispatchQueue.main.async {
                guard browser.makingSpace else { return }
                shown = true
                typing = true
            }
        }
        .onExitCommand(perform: cancel)
    }

    /// The bookmarks folder the space is made from, at the card's foot:
    /// the folder alone, as the bookmarks show it closed, and its name.
    private func from(_ folder: Bookmark, inline: Bool) -> some View {
        let links = Browser.links(in: folder.children ?? []).count
        return Group {
            if inline {
                Image(systemName: "folder")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .frame(width: 26, height: 26)
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "folder")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(Palette.muted)
                    Text(folder.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.top, 4)
            }
        }
        .help("From the folder “\(folder.title)”: \(links == 1 ? "its link becomes a pinned row" : "its \(links) links become pinned rows")")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("From the bookmarks folder \(folder.title)")
    }

    /// The space's icon, and a click on it for the others: they aren't all
    /// laid out in the card.
    private func pick(size: CGFloat, box: CGSize) -> some View {
        Button { choosing = true } label: {
            Image(systemName: icon)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(width: box.width, height: box.height)
                .background(
                    RoundedRectangle(cornerRadius: inline ? 8 : 10, style: .continuous)
                        .fill(hovering || choosing ? Palette.hover : .clear)
                )
                .contentShape(Rectangle())
                .id(icon)
                .transition(.opacity)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(inline ? "New space — choose its icon" : "Choose an icon")
        .popover(isPresented: $choosing, hangingFrom: .bottom) { icons }
    }

    private var field: some View {
        TextField(inline ? "New space" : "Name", text: $name)
            .textFieldStyle(.plain)
            .font(.system(size: inline ? 12.5 : 13))
            .padding(.horizontal, 10)
            .frame(height: inline ? 26 : 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.wash))
            .focused($typing)
            .onSubmit(create)
    }

    /// Every icon, a few to a row, the chosen one on a grey of its own;
    /// picking one puts the list away.
    private var icons: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 6), spacing: 4) {
            ForEach(Array(zip(Spaces.icons, Spaces.iconNames)), id: \.0) { symbol, name in
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(symbol == icon ? Palette.ink : Palette.muted)
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(symbol == icon ? Palette.wash : .clear)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(Motion.quick) { icon = symbol }
                        choosing = false
                        typing = true
                    }
                    .help(name)
            }
        }
        .padding(10)
    }

    private func create() {
        let named = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !named.isEmpty else { typing = true; return }
        browser.addSpace(named: named, icon: icon, sharesSignIns: shared)
    }

    /// Back to the space it was made from, the way it came.
    private func cancel() {
        browser.cancelSpaceCreation()
        let back = browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0
        SpaceSwipe.shared.slide(browser, to: back, from: browser.spaces.count)
    }
}

/// How far a stroke toward the card for a new space has gone, 0 to 1 (1:
/// letting go brings it), or nil while no stroke heads there. Kept apart,
/// as the swipe's offset is, so only the ring draws again at each event.
final class CardPull: ObservableObject {
    @Published var value: CGFloat?
}

/// The ring a stroke toward the card for a new space brings in at the
/// column's edge, as a sideways swipe brings its disc in at the page's
/// (Stage.swift's Disc): a + on white, a line of ink winding round it as
/// the fingers go and unwinding as they turn back. Closed where letting go
/// brings the card, it fills, the + turned to white on ink, as the
/// trackpad taps (SpaceSwipe.arm).
struct CardRing: View {
    @ObservedObject var pull: CardPull
    /// The edge the card comes in from.
    var edge: Alignment = .trailing

    var body: some View {
        ZStack {
            if let grown = pull.value {
                let armed = grown >= 1
                ZStack {
                    Circle()
                        .fill(armed ? Palette.ink : Palette.ground)
                    Circle()
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                    // Following the fingers, with no animation between: a
                    // spring reads as lag on a quick stroke.
                    Circle()
                        .trim(from: 0, to: grown)
                        .stroke(Palette.ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(0.75)
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(armed ? Palette.ground : Palette.ink.opacity(0.4 + 0.6 * grown))
                }
                .frame(width: 40, height: 40)
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                .scaleEffect(Motion.reduced ? 1 : armed ? 1.06 : 0.86 + 0.14 * grown)
                .animation(Motion.timed(.easeOut(duration: 0.16)), value: armed)
                // Out of focus as it goes, smaller and clear, as the Saved
                // line; with Reduce Motion it only fades.
                .transition(Motion.reduced ? .opacity
                            : .modifier(active: RingFocus(blur: 6, scale: 0.85, opacity: 0),
                                        identity: RingFocus(blur: 0, scale: 1, opacity: 1)))
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge)
        .allowsHitTesting(false)
        .animation(Motion.timed(.easeOut(duration: 0.26)), value: pull.value == nil)
    }
}

private struct RingFocus: ViewModifier {
    let blur: CGFloat
    let scale: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: blur).scaleEffect(scale).opacity(opacity)
    }
}

/// A part of the card for a new space coming in once the stroke has
/// brought it, each a beat after the one above, out of focus to sharp; with
/// nothing drawn while the fingers are still on the way.
private struct CardPiece: ViewModifier {
    let shown: Bool
    let step: Int

    func body(content: Content) -> some View {
        content
            .blur(radius: shown ? 0 : 4)
            .scaleEffect(shown ? 1 : 0.94)
            .offset(y: shown ? 0 : 6)
            .opacity(shown ? 1 : 0)
            .animation(shown ? Motion.settle?.delay(Double(step) * 0.05) : nil, value: shown)
    }
}

/// How far a swipe between spaces has carried the rows (`Browser.spaceSwipe`).
final class SwipeOffset: ObservableObject {
    @Published var value: CGFloat = 0
}

/// Which way a swipe between spaces has carried the rows, -1, 0 or 1
/// (`Browser.swipeSide`): what decides whether a neighbour's rows are drawn.
/// Kept apart, for the pages alone (SwipeSided): published by the browser,
/// each swipe's start and end drew the whole window again, every row with
/// it, and the rows waited up to a tenth of a second to follow the fingers.
final class SwipeSide: ObservableObject {
    @Published var value = 0
}

/// Out of sight while a swipe is under way.
struct SwipeHides: ViewModifier {
    @ObservedObject var side: SwipeSide

    func body(content: Content) -> some View {
        content.opacity(side.value == 0 ? 1 : 0)
            .environment(\.pageInSight, side.value == 0)
    }
}

/// The card for a new space beside the last, while the fingers bring it.
/// Its own view, told only what it needs: drawn by the column, in a closure
/// holding all of it, each swipe's start built the column's graph over
/// again, about 30 ms before the rows moved.
struct SwipeCard: View {
    @ObservedObject var side: SwipeSide
    let browser: Browser
    var at = 0
    var width: CGFloat = 0
    /// In the bar across the top: one row, coming up from below.
    var inline = false

    var body: some View {
        if inline, side.value < 0 {
            NewSpaceCard(browser: browser, inline: true)
                .fixedSize()
                .allowsHitTesting(false)
                .modifier(SwipeShift(offset: browser.spaceSwipeOffset, by: Metrics.strip))
        } else if !inline, side.value < 0, at + 1 >= browser.spaces.count, browser.drawsPage(after: at) {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                NewSpaceCard(browser: browser)
                Spacer(minLength: 0)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .padding(.horizontal, 10)
            .frame(width: width, alignment: .topLeading)
            .modifier(SwipeShift(offset: browser.spaceSwipeOffset, by: width, across: true))
        }
    }
}

/// Content made again only as the swipe turns to another side.
struct SwipeSided<Content: View>: View {
    @ObservedObject var side: SwipeSide
    @ViewBuilder var content: (Int) -> Content

    var body: some View { content(side.value) }
}

/// Moves what it is put on with the swipe, `by` further, along one axis: the
/// one view that redraws as the fingers go.
struct SwipeShift: ViewModifier {
    @ObservedObject var offset: SwipeOffset
    var by: CGFloat = 0
    var across = false
    /// A page's width, for a page of the map: out of the way, standing
    /// still, while nothing moves or while it is a whole page or more away.
    var park: CGFloat?
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        let shift = place
        return content.offset(x: across ? shift : 0, y: across ? 0 : shift)
            // Parked, hidden as well as out of the way: it lay over the
            // page, under it, and whatever moved in its rows — the ring of a
            // tab loading — drew the window again at every frame, for as
            // long as the tab took (idea 847).
            .opacity(parked ? 0 : 1)
            .environment(\.pageInSight, !parked)
    }

    private var parked: Bool {
        guard let park else { return false }
        return offset.value == 0 || abs(offset.value + by) >= park
    }

    private var place: CGFloat {
        let shift = offset.value + by
        if let park, parked { return 4 * park }
        // On the screen's own pixels: moved by fractions of one, the titles
        // were drawn afresh at each frame, a little further between two
        // pixels, and flickered as the rows went slowly by.
        return (shift * scale).rounded() / scale
    }
}

/// The rows carried the rest of the way into place after a space has come
/// — let go of mid-swipe, or with ⌃1–⌃9 — on a spring, a frame at a time,
/// set as the fingers set them. Not a SwiftUI animation: in one, the rows
/// just given another space's tabs (Browser.rowKey) were caught changing —
/// their titles faded over, and the ground of the tab in front glided after
/// its row, out of step with it.
///
/// Critically damped, as Arc's and Dia's spaces move: under way gently with
/// ⌃1–⌃9, or on at the fingers' own speed as they let go, slowing into place
/// and never past it, settled in about a fifth of a second. Eased out over
/// a fixed 0.22 s, it set off at its fastest whatever the fingers had been
/// doing, and the rows whipped across rather than travelled.
@MainActor
final class SwipeGlide: NSObject {
    private static var current: SwipeGlide?

    private let browser: Browser
    private var from: CGFloat
    private var to: CGFloat
    private let speed: CGFloat?
    /// What to do as the rows come within a few points of their place,
    /// once: the space taken there (SpaceSwipe.bring), its rows' place
    /// handed back. Taken only once they stood still, the step that takes
    /// it fell late — a stroke begun before had to wait for it first.
    private var land: (() -> CGFloat)?
    /// What to do once the rows are halfway there, once (SpaceSwipe.glide).
    private var halfway: (() -> Void)?
    private let done: () -> Void
    private var began: CFTimeInterval?
    private var stepped: CFTimeInterval = 0
    private var link: CADisplayLink?
    /// Steps it on when no frame comes: a window that isn't drawn — a hidden
    /// one, as the bench's — gets none, and the rows stayed out of place.
    private var watch: Timer?
    /// Preference key for Settings › Appearance › Motion › Snappier space switches (#2216).
    nonisolated static let snappyKey = "motion.snappySpaces"

    /// Off by default; when on, click/shortcut space switches use the tighter spring.
    static var snappy = false

    /// How quickly the spring pulls, a second: most of the way in a tenth
    /// of a second, within a point of its place in a fifth. At 20, a slide
    /// took 0.4 s, and at 26 a third of a second: it felt slow, and the
    /// next stroke often had to wait for it.
    nonisolated static let defaultPull: Double = 34
    nonisolated static let snappyPull: Double = 42
    nonisolated static let defaultKick: Double = 0.5
    nonisolated static let snappyKick: Double = 0.8

    /// Spring stiffness `w` and starting velocity `v0` for a glide of distance `x0`.
    /// Trackpad swipes (`speed != nil`) always keep the default spring; click and
    /// key switches (`speed == nil`) use the tighter spring when `snappy` is on (#2216).
    nonisolated static func spring(x0: Double, speed: CGFloat?, snappy: Bool) -> (w: Double, v0: Double) {
        if let speed {
            return (defaultPull, Double(speed))
        }
        let w = snappy ? snappyPull : defaultPull
        let kick = snappy ? snappyKick : defaultKick
        return (w, -kick * w * x0)
    }

    /// Remaining distance at elapsed time `t` along the critically-damped spring.
    nonisolated static func offset(at t: Double, x0: Double, speed: CGFloat?, snappy: Bool) -> Double {
        let (w, v0) = spring(x0: x0, speed: speed, snappy: snappy)
        let x = (x0 + (v0 + w * x0) * t) * exp(-w * t)
        return x * x0 < 0 ? 0 : x
    }

    private init(_ browser: Browser, to: CGFloat, speed: CGFloat?, land: (() -> CGFloat)?,
                 halfway: (() -> Void)?, done: @escaping () -> Void) {
        self.browser = browser
        from = browser.spaceSwipe
        self.to = to
        self.speed = speed
        self.land = land
        self.halfway = halfway
        self.done = done
    }

    /// How many slides have set off, for the bench ("spacestroke").
    static var started = 0

    /// From where the rows are now to `to`, setting off at `speed` points a
    /// second — the fingers' own; without, at half the spring's own pace —
    /// `halfway` once half the way is behind them, `land` as they come
    /// within a few points of it, and then `done`.
    static func start(_ browser: Browser, to: CGFloat = 0, speed: CGFloat? = nil,
                      land: (() -> CGFloat)? = nil, halfway: (() -> Void)? = nil, done: @escaping () -> Void = {}) {
        stop()
        started += 1
        let glide = SwipeGlide(browser, to: to, speed: speed, land: land, halfway: halfway, done: done)
        guard let view = browser.window?.contentView else {
            glide.finish()
            return
        }
        current = glide
        let link = view.displayLink(target: glide, selector: #selector(frame))
        // As fast as the screen goes, for the moment it lasts:
        // left to choose, the system stepped it at 60 or less on a 120 Hz
        // screen, and the rows moved in visible steps.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        glide.link = link
        link.add(to: .main, forMode: .common)
        let watch = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak glide] _ in
            MainActor.assumeIsolated {
                guard let glide, CACurrentMediaTime() - glide.stepped > 0.05 else { return }
                glide.step(at: CACurrentMediaTime())
            }
        }
        glide.watch = watch
        RunLoop.main.add(watch, forMode: .common)
    }

    /// The fingers have the rows now, or another slide does: this one
    /// done at once, where it was going — a space on its way in comes.
    static func stop() {
        guard let glide = current else { return }
        current = nil
        glide.end()
        glide.finish()
    }

    /// No slide under way.
    static var idle: Bool { current == nil }

    /// The fingers have the rows: this one stopped where it had them, and
    /// nothing more done.
    static func pause() {
        current?.end()
        current = nil
    }

    /// The rows' place moved by `shift` under it, the same frame as the
    /// rows: a space taken while it slides (SpaceSwipe.land).
    static func rebase(by shift: CGFloat) {
        guard let glide = current else { return }
        glide.from += shift
        glide.to += shift
    }

    /// In its place: landed, if it hadn't, and done.
    private func finish() {
        if let halfway {
            self.halfway = nil
            halfway()
        }
        if let land {
            self.land = nil
            to = land()
        }
        browser.spaceSwipe = to
        done()
    }

    private func end() {
        link?.invalidate()
        watch?.invalidate()
    }

    @objc private func frame(_ link: CADisplayLink) { step(at: link.timestamp) }

    private func step(at now: CFTimeInterval) {
        stepped = CACurrentMediaTime()
        // Timed from the first frame, not from the call: the frame that
        // brings a space comes late, and timed from before it, the rows
        // jumped most of the way in at once.
        let began = self.began ?? now
        self.began = began
        let t = now - began
        // How far from its place, and how fast it closes in: x(t) =
        // (x0 + (v0 + ωx0)t)e^(−ωt), its speed (v0 − ω(v0 + ωx0)t)e^(−ωt).
        // Not set off by the fingers (⌃1–⌃9, the menu, the mouse's
        // buttons): under way at once, gently. From rest, the first moment
        // barely moved and the key seemed not to have been taken; at the
        // spring's whole pace, the rows whipped off.
        let x0 = Double(from - to)
        let (w, v0) = Self.spring(x0: x0, speed: speed, snappy: Self.snappy)
        let fade = exp(-w * t)
        var x = (x0 + (v0 + w * x0) * t) * fade
        let v = (v0 - w * (v0 + w * x0) * t) * fade
        // A flick faster than the spring would have it goes all the way and
        // stops there, rather than past its place and back.
        if x * x0 < 0 { x = 0 }
        if abs(x) <= abs(x0) / 2, let halfway {
            self.halfway = nil
            halfway()
        }
        if abs(x) < 3, let land {
            self.land = nil
            to = land()
        }
        browser.spaceSwipe = to + CGFloat(x)
        guard x == 0 || (abs(x) < 1 && abs(v) < 30) || t > 0.8 else { return }
        end()
        if Self.current === self { Self.current = nil }
        finish()
    }
}

/// Something to do once a view's window draws at its own pace again: two
/// frames in a row a frame apart, the long one after a switch behind them —
/// or a quarter of a second on if none come (a window not drawn, the
/// bench's). On the first frame alone, the switch's long frame sometimes
/// still came after it, and a glide begun there stood still through it.
@MainActor
private final class NextFrame: NSObject {
    private static var waiting: [NextFrame] = []
    private var then: (() -> Void)?
    private var link: CADisplayLink?
    private var last: CFTimeInterval?

    static func after(_ view: NSView?, then: @escaping () -> Void) {
        let wait = NextFrame()
        wait.then = then
        waiting.append(wait)
        if let link = view?.displayLink(target: wait, selector: #selector(tick)) {
            link.add(to: .main, forMode: .common)
            wait.link = link
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak wait] in wait?.done() }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let frame = max(link.targetTimestamp - link.timestamp, 1.0 / 120)
        defer { last = now }
        guard let last, now - last <= frame * 1.5 else { return }
        done()
    }

    private func done() {
        link?.invalidate()
        link = nil
        let run = then
        then = nil
        NextFrame.waiting.removeAll { $0 === self }
        run?()
    }
}

