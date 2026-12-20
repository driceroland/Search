import AppKit
import SwiftUI

// Profiles in one window (idea 419; #726, #459): off unless turned on in
// Settings › Spaces & Pins, and only with more than one profile.
//
// Each profile still has a window of its own (Profiles.swift): its pages
// never end up under another profile's sign-ins. So choosing a space of
// another profile doesn't change the window's profile. That profile's
// window takes this one's place instead — the same frame on the same
// screen, its column folded or not as this one's — and this one is
// ordered out, kept as it is, its pages loaded: coming back is instant
// and nothing reloads. In full screen it is the browsers that move
// instead: the window on screen stays, in full screen, and the two
// profiles trade windows, each browser with its pages as they were —
// still two windows, never two profiles in one. Ordered out in full
// screen, a window leaves its full-screen space behind (idea 670), and
// taking it out of full screen first animated every switch. Together
// they are one merged window: one of them on screen, the others tucked
// behind it, out of Mission Control, ⌘` and the Window menu, as if there
// were one.
//
// Closing the one on screen closes the merged window: the tucked ones go
// with it, and ⇧⌘T brings them back together. The last window closed is
// kept whole, as the one window always was, its tucked ones with it. A
// relaunch brings back one window per merged window, the profile you were
// in on screen. Turned off, the tucked windows come out as windows of
// their own.
//
// Every profile's spaces are listed, profile by profile, in the space's
// menu; ⌃1–⌃9 count through them in that order; and a swipe past the
// window's first or last space goes on to the profile before or after.

@MainActor
enum OneWindow {
    /// Turned on, with more than one profile to put in it.
    static var on: Bool {
        Shared.prefs.profilesInOneWindow && Profiles.shared.several
    }

    /// The other windows of its merged window.
    static func siblings(of browser: Browser) -> [Browser] {
        guard let id = browser.mergeID else {
            return []
        }
        return Browsers.all.filter { $0 !== browser && $0.mergeID == id && !$0.isPopup }
    }

    /// The one of its merged window that isn't tucked: on screen, or closed
    /// and kept. Nil for a window of its own.
    static func head(of browser: Browser) -> Browser? {
        guard browser.mergeID != nil else {
            return nil
        }
        return ([browser] + siblings(of: browser)).first { !$0.tucked }
    }

    /// Every merged window as it should be: exactly one of it untucked, and
    /// a window left on its own no longer merged.
    static func tidy() {
        var seen = Set<UUID>()
        for browser in Browsers.all {
            guard let id = browser.mergeID, seen.insert(id).inserted else {
                continue
            }
            let group = [browser] + siblings(of: browser)
            if group.count == 1 {
                browser.mergeID = nil
                if browser.tucked {
                    untuck(browser)
                }
                continue
            }
            if !group.contains(where: { !$0.tucked }), let first = group.first {
                untuck(first)
            }
        }
    }

    /// Back on screen as a window of its own, where it was.
    static func untuck(_ browser: Browser) {
        browser.tucked = false
        guard let window = browser.window else {
            return
        }
        // Out at its own size and layout, not the full-screen ones a fit gave it.
        unfit(window)
        browser.fullScreen = window.styleMask.contains(.fullScreen)
        window.isExcludedFromWindowsMenu = false
        if !(Store.testing && NSApp.isHidden) {
            onActiveSpace(window, after: nil) { window.orderFront(nil) }
        }
    }

    /// Each window `fit` changed, by the frame it had of its own before:
    /// put back once out of full screen (unfitTucked), and what is written
    /// down and cascaded from meanwhile (ownFrame). Kept from the first
    /// fit only; dropped once the window is brought in (place) or closed.
    private static var ownFrames: [ObjectIdentifier: NSRect] = [:]

    /// `window`, out of sight, at the content size of `onScreen`'s: a merged
    /// window's tucked ones kept at its size in full screen, so a trade
    /// (Browsers.rehost) moves each live view on at the size it had —
    /// relaid out at another, its web view and all, the first frame jolted.
    /// Never ordered in, never one in full screen; its top left stays
    /// where it was.
    static func fit(_ window: NSWindow, to onScreen: NSWindow) {
        guard window !== onScreen,
              !window.styleMask.contains(.fullScreen),
              let size = onScreen.contentView?.frame.size,
              let content = window.contentView?.frame.size,
              content != size else {
            return
        }
        let id = ObjectIdentifier(window)
        if ownFrames[id] == nil {
            ownFrames[id] = window.frame
        }
        var frame = window.frame
        frame.origin.y += frame.height
        frame.size.width += size.width - content.width
        frame.size.height += size.height - content.height
        frame.origin.y -= frame.height
        window.setFrame(frame, display: false)
    }

    /// Every tucked window of `browser`'s merged window at its size, while
    /// it is on screen in full screen: once there, and as it changes size.
    static func fitTucked(around browser: Browser) {
        guard !browser.tucked, let window = browser.window, window.styleMask.contains(.fullScreen) else {
            return
        }
        for sibling in siblings(of: browser) where sibling.tucked {
            guard let tucked = sibling.window, !tucked.styleMask.contains(.fullScreen) else {
                continue
            }
            fit(tucked, to: window)
            // Its layout the full-screen one it will come into.
            sibling.fullScreen = true
        }
    }

    /// Out of full screen: every tucked window of `browser`'s merged window
    /// back at its own frame, as it was before any fit.
    static func unfitTucked(around browser: Browser) {
        for sibling in siblings(of: browser) where sibling.tucked {
            guard let window = sibling.window else {
                continue
            }
            unfit(window)
            sibling.fullScreen = window.styleMask.contains(.fullScreen)
        }
    }

    /// `window` back at the frame it had before `fit`, if fit changed it.
    static func unfit(_ window: NSWindow) {
        guard let frame = ownFrames.removeValue(forKey: ObjectIdentifier(window)) else {
            return
        }
        window.setFrame(frame, display: false)
    }

    /// `window`'s own frame: the one it had before a fit, while fitted.
    static func ownFrame(of window: NSWindow) -> NSRect {
        ownFrames[ObjectIdentifier(window)] ?? window.frame
    }

    /// `window` no longer fitted: brought in at another's frame, or closed.
    static func dropOwnFrame(_ window: NSWindow) {
        ownFrames[ObjectIdentifier(window)] = nil
    }

    /// `show` orders `window` in on the desktop (macOS Space) you are
    /// looking at: the one `old` is on, as `old` is in front of you. A
    /// window ordered out keeps the desktop it was last on, and ordered in
    /// again went back there — a profile's window came back on the desktop
    /// where it was last left, and each switch threw you from one desktop to
    /// the other until every profile's window had been dragged to the same
    /// one. Only for the order-in: afterwards the window keeps its desktop
    /// as any other, and clicking Search in the Dock goes to it. `old` not
    /// on the desktop you're on (switched by a script while you are
    /// elsewhere), nothing is moved.
    static func onActiveSpace(_ window: NSWindow, after old: NSWindow?, show: () -> Void) {
        let kept = window.collectionBehavior
        guard old?.isOnActiveSpace ?? true else {
            return show()
        }
        let joining = joiningActiveSpace(kept)
        window.collectionBehavior = joining
        show()
        // Put back once macOS has placed it, unless something else changed it since.
        DispatchQueue.main.async {
            if window.collectionBehavior == joining {
                window.collectionBehavior = kept
            }
        }
    }

    /// `behavior` with the window moved to the active desktop when ordered
    /// in: none of the ways of being on every desktop, which exclude it.
    static func joiningActiveSpace(_ behavior: NSWindow.CollectionBehavior) -> NSWindow.CollectionBehavior {
        var behavior = behavior
        behavior.remove([.canJoinAllSpaces, .stationary])
        behavior.insert(.moveToActiveSpace)
        return behavior
    }

    /// The windows' side of a profile switch (Browsers.bring): `window`
    /// takes `old`'s place, at its frame, and `old` goes out of sight.
    /// `leaving`: `old`'s browser is still the one tucked away; `coming`:
    /// `window`'s is still the one on screen — both asked again once macOS
    /// has finished a turn into or out of full screen, since another
    /// switch may have come meanwhile.
    ///
    /// A window is never ordered out in full screen: it would keep its
    /// full-screen space, black in Mission Control, and a swipe went from
    /// one profile's to the next as windows apart (idea 670). So with `old`
    /// in full screen nothing is ordered in or out: `rehost` trades the
    /// browsers between the two windows (Browsers.rehost), and `old` stays
    /// on screen, in full screen, with `window`'s browser in it — no
    /// animation, no second full-screen space. Without `rehost`, the
    /// fallback: the one leaving comes out of full screen first, on
    /// screen, and the one coming goes into it in its place, macOS's
    /// animation both ways.
    static func swap(
        _ window: NSWindow,
        over old: NSWindow?,
        leaving: @escaping () -> Bool,
        coming: @escaping () -> Bool,
        rehost: (() -> Void)? = nil
    ) {
        guard let old, old.styleMask.contains(.fullScreen) else {
            return place(window, over: old, full: false, leaving: leaving)
        }
        if let rehost {
            return rehost()
        }
        FullScreenTurn.after(old, entering: false) {
            // Switched back meanwhile: it stays, out of full screen.
            guard leaving() else {
                return
            }
            if coming() {
                place(window, over: old, full: true, leaving: leaving)
            } else {
                old.orderOut(nil)
            }
        }
        old.toggleFullScreen(nil)
    }

    /// `window` over `old`, at its frame, then `old` out of sight once
    /// `window` is there and while `leaving` holds. `full`: `window` goes
    /// into full screen; a window still in it (from before idea 670) comes
    /// out of it otherwise.
    private static func place(_ window: NSWindow, over old: NSWindow?, full: Bool, leaving: @escaping () -> Bool) {
        // At old's frame from now on, not the one it had before a fit.
        dropOwnFrame(window)
        let isFull = window.styleMask.contains(.fullScreen)
        let target = old.flatMap { !isFull && !full ? $0.frame : nil }
        if let old, !isFull {
            window.setFrame(old.frame, display: false)
        }
        // Held there as it comes in (FrameHold, idea 1704).
        if let target {
            FrameHold.hold(window, at: target)
        }
        // On the desktop `old` is on, not the one `window` was last on.
        onActiveSpace(window, after: old) {
            if let old, old.isVisible {
                window.order(.above, relativeTo: old.windowNumber)
            }
            window.makeKeyAndOrderFront(nil)
        }
        if let target, window.frame != target {
            window.setFrame(target, display: true)
        }
        guard full != isFull else {
            // Straight over it, then it steps out from under: no gap between.
            old?.orderOut(nil)
            return
        }
        // Into full screen or out of it, macOS's own way, and the one left
        // steps out once it is done.
        let frame = old?.frame
        FullScreenTurn.after(window, entering: full) {
            if !full, let frame {
                window.setFrame(frame, display: true)
            }
            if leaving() {
                old?.orderOut(nil)
            }
        }
        window.toggleFullScreen(nil)
    }
}

extension Browsers {
    /// A space of another profile chosen in `current`: that profile's window
    /// takes its place, at that space, its rows gliding in from the side
    /// `arriving` says (SpaceSwipe.ready). The space is taken and the rows
    /// set aside before the window comes: in full screen it is on screen in
    /// the same frame (rehost), and it showed the space it was last in, its
    /// rows in place, for a frame before they went (a quick swipe).
    /// The window that shows it now.
    @discardableResult
    static func join(space id: UUID, from current: Browser, arriving step: Int? = nil) -> Browser {
        let profile = Spaces.profile(of: id)
        guard profile != current.profileID else {
            current.enter(id)
            return current
        }
        let next = sibling(of: current, in: profile, at: id)
        // Back: wearing its own space's colour again, not the one it last
        // went to (Browser.switchSpace).
        if next.spaceHeading != nil {
            next.spaceHeading = nil
            next.mixWash(next.spaceSwipe)
        }
        if next.prefs.usesSpaces {
            next.quietArrival = (id, Date())
            next.enter(id)
        }
        if let step {
            SpaceSwipe.ready(next, step: step)
        }
        bring(next, over: current)
        if step != nil {
            SpaceSwipe.arrive(next)
        }
        return next
    }

    /// Another profile chosen in `current` (its badge, the Profile menu):
    /// its window takes this one's place, at the space it was last in.
    @discardableResult
    static func join(profile id: UUID, from current: Browser) -> Browser {
        if let next = OneWindow.siblings(of: current).first(where: { $0.profileID == id }) {
            bring(next, over: current)
            return next
        }
        let next = sibling(of: current, in: id, at: lastSpace(profile: id))
        bring(next, over: current)
        return next
    }

    /// The window of `profile` in `current`'s merged window: the one already
    /// there, a window of that profile standing on its own, on screen or
    /// out of sight (it joins), or a new one, made out of sight at `space`.
    static func sibling(of current: Browser, in profile: UUID, at space: UUID) -> Browser {
        let group = current.mergeID ?? UUID()
        current.mergeID = group
        current.window?.animationBehavior = .none
        if let there = OneWindow.siblings(of: current).first(where: { $0.profileID == profile }) {
            return there
        }
        if let alone = all.last(where: { other in
            other.profileID == profile && (other.isOpen || other.tucked) && other.regularWindow && other.mergeID == nil
                && other.window?.styleMask.contains(.fullScreen) != true
        }) {
            alone.mergeID = group
            alone.window?.animationBehavior = .none
            return alone
        }
        let made = Browser(record: WindowRecord(space: space))
        made.mergeID = group
        made.tucked = true
        open(made, frame: current.window?.frame)
        return made
    }

    /// `next` takes `current`'s place: its frame on its screen, full screen
    /// or not, the column folded or not; `current` goes out of sight, kept
    /// as it is.
    static func bring(_ next: Browser, over current: Browser) {
        guard next !== current else {
            return
        }
        next.tucked = false
        current.tucked = true
        next.shut = false
        next.folded = current.folded
        // A folded column that was out stays out: the pointer that brought
        // it is still on it, after a swipe to another profile above all, and
        // put away here it waited for the pointer to go back to the edge.
        // The new window's own watch takes it in once the pointer leaves.
        next.peeking = current.folded && current.peeking
        next.floatingSidebarHeld = next.peeking && current.floatingSidebarHeld
        current.floatingSidebarHeld = false
        guard let window = next.window else {
            becameKey(next)
            return
        }
        let old = current.window
        let probe = Store.testing && NSApp.isHidden
        // In full screen the browsers trade windows (OneWindow.swap): `old`
        // stays on screen, next's from now on, in the Window menu.
        let trade = !probe && old?.styleMask.contains(.fullScreen) == true
        // Out of full screen, in at its own window's layout: never a
        // full-screen one kept from while it was tucked (no room left for
        // the title bar). A trade lays it out for full screen (rehost).
        if !trade {
            next.fullScreen = window.styleMask.contains(.fullScreen)
        }
        let (onScreen, behind) = trade ? (old, window) : (window, old)
        window.animationBehavior = .none
        onScreen?.isExcludedFromWindowsMenu = false
        old?.animationBehavior = .none
        behind?.isExcludedFromWindowsMenu = true
        if probe {
            // A hidden probe: nothing is ordered in (see show), only out.
            old?.orderOut(nil)
        } else {
            OneWindow.swap(
                window,
                over: old,
                leaving: { current.tucked },
                coming: { !next.tucked },
                rehost: trade ? { rehost(next, over: current) } : nil
            )
        }
        becameKey(next)
        save()
    }

    /// Profiles in one window turned off: every tucked window comes out as
    /// a window of its own, a step down and to the right of where it was.
    static func unmerge() {
        for browser in all where browser.mergeID != nil {
            browser.mergeID = nil
            guard browser.tucked, let window = browser.window else {
                browser.tucked = false
                continue
            }
            // From its own frame, not the full-screen size a fit gave it.
            OneWindow.unfit(window)
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(
                x: window.frame.minX,
                y: window.frame.maxY
            )))
            OneWindow.untuck(browser)
        }
        save()
    }
}

/// Waits for a window to have gone into full screen, or out, once — or
/// for a few seconds, if macOS gives up on the way without a word.
@MainActor
private final class FullScreenTurn {
    private static var waiting: [FullScreenTurn] = []
    private var token: NSObjectProtocol?
    private var then: (@MainActor () -> Void)?

    static func after(_ window: NSWindow, entering: Bool, then: @escaping @MainActor () -> Void) {
        let turn = FullScreenTurn()
        turn.then = then
        let name = entering ? NSWindow.didEnterFullScreenNotification : NSWindow.didExitFullScreenNotification
        turn.token = NotificationCenter.default
            .addObserver(forName: name, object: window, queue: .main) { [weak turn] _ in
                MainActor.assumeIsolated { turn?.done() }
            }
        waiting.append(turn)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak turn] in turn?.done() }
    }

    private func done() {
        if let token {
            NotificationCenter.default.removeObserver(token)
        }
        token = nil
        let run = then
        then = nil
        FullScreenTurn.waiting.removeAll { $0 === self }
        run?()
    }
}

extension Browser {
    /// Profiles in one window, in a window it applies to.
    var merges: Bool {
        OneWindow.on && regularWindow
    }

    /// Every space this window can go to, in order: its profile's, and with
    /// profiles in one window every profile's, profile by profile.
    var everySpace: [Space] {
        guard merges else {
            return spaces
        }
        return Profiles.shared.list.flatMap { $0.id == profileID ? spaces : Spaces.read(profile: $0.id) }
    }

    /// With profiles in one window, the profile before this window's (-1) or
    /// after it (1), in the order of the list; nil at either end.
    func profileBeyond(_ step: Int) -> UUID? {
        guard merges else {
            return nil
        }
        let list = Profiles.shared.list
        guard let at = list.firstIndex(where: { $0.id == profileID }),
              list.indices.contains(at + step) else {
            return nil
        }
        return list[at + step].id
    }

    /// Past this window's first space, the profile before's last; past its
    /// last, the next profile's first.
    func spaceBeyond(_ step: Int) -> UUID? {
        guard let profile = profileBeyond(step) else {
            return nil
        }
        let theirs = Spaces.read(profile: profile)
        return step > 0 ? theirs.first?.id : theirs.last?.id
    }

    /// Whether a swipe draws the page after the one at `at`: a space of
    /// its own, or past the last the card for a new one — unless another
    /// profile's spaces come next.
    func drawsPage(after at: Int) -> Bool {
        at < spaces.count && (at + 1 < spaces.count || makingSpace || (profileBeyond(1) == nil && !spacesWrap))
    }
}

/// A profile's window taking another's place keeps that place as it comes
/// in (ideas 1704, 1672). Ordered in at the frame of the one it replaces,
/// it was then sized again by something of macOS's or SwiftUI's own as it
/// came on screen (the frame SwiftUI keeps for its window, or a filled or
/// tiled window's frame put back by macOS), so the window went small and
/// grew back, or stayed smaller, on each profile switch. For a moment after
/// it comes in, any change of size or place it didn't get from a hand on
/// its edge is undone at once, in the same turn, before it is drawn.
@MainActor
enum FrameHold {
    private static var held: [ObjectIdentifier: (frame: NSRect, until: TimeInterval, watch: NSObjectProtocol)] = [:]
    /// How long the place is held: a window's own turn of coming in.
    static let span: TimeInterval = 0.8

    static func hold(_ window: NSWindow, at frame: NSRect, for span: TimeInterval = FrameHold.span) {
        let key = ObjectIdentifier(window)
        release(key)
        let until = ProcessInfo.processInfo.systemUptime + span
        let watch = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: window,
            queue: nil
        ) { [weak window] _ in
            MainActor.assumeIsolated {
                guard let window else {
                    return
                }
                restore(window)
            }
        }
        held[key] = (frame, until, watch)
        DispatchQueue.main.asyncAfter(deadline: .now() + span) { [weak window] in
            guard let window,
                  let kept = held[ObjectIdentifier(window)],
                  kept.until <= ProcessInfo.processInfo.systemUptime + 0.01 else {
                return
            }
            restore(window)
            release(ObjectIdentifier(window))
        }
    }

    /// The window back where it is held, unless the hold is over or the
    /// change is the person's own (a pull on an edge, full screen).
    static func restore(_ window: NSWindow) {
        let key = ObjectIdentifier(window)
        guard let kept = held[key] else {
            return
        }
        guard ProcessInfo.processInfo.systemUptime <= kept.until,
              !window.inLiveResize,
              !window.styleMask.contains(.fullScreen)
        else {
            release(key)
            return
        }
        if window.frame != kept.frame {
            window.setFrame(kept.frame, display: true)
        }
    }

    static func isHeld(_ window: NSWindow) -> Bool {
        held[ObjectIdentifier(window)] != nil
    }

    private static func release(_ key: ObjectIdentifier) {
        if let watch = held.removeValue(forKey: key)?.watch {
            NotificationCenter.default.removeObserver(watch)
        }
    }
}
