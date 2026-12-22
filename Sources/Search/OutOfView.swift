import AppKit
import WebKit

// Settings › Video › Automatically pop out the playing video when… › I
// scroll down the page, and › Another app covers the video, which counts
// a window covering it as well as Search's whole window out of sight.
//
// The video you are watching comes out once almost half of it (45%) is out
// of sight — scrolled away up the page, or under another window — and goes
// back into its page when less than that is. Leaving its tab, or Search's
// window going out of sight as a whole, is Browser.leaving's and appLeft's.
//
// Scrolled away, it goes into macOS's picture in picture whichever floating
// video is chosen: Search's own window takes the whole page along with the
// video (Float.swift), and the rest of the page is what you scrolled down to
// read. Covered by another window, it goes where Settings says.
//
// macOS says when none of a window can be seen (its occlusion state), never
// how much of it, and nothing at all when another app's window moves over
// it. So while a video plays, twice a second, the page is asked where its
// video is and the windows over it are measured. Nothing runs while nothing
// plays.

@MainActor
final class OutOfView {
    nonisolated static let scrollKey = "float.scrolled"

    /// Either switch on.
    static var on: Bool { Shared.prefs.floatsScrolled || Shared.prefs.floatsAway }
    /// This much of the video out of sight, or more, it comes out; less, it
    /// goes back. Just under half: out by the time half of it is.
    nonisolated static let hidden = 0.45

    /// Whether a video with `seen` of it in sight (from `seen(_:within:)`)
    /// is out of sight enough to come out.
    nonisolated static func away(_ seen: Double) -> Bool { 1 - seen >= hidden - 0.000_1 }

    enum Why: String { case scrolled, covered }

    /// The video this window's watch took out: from which tab, why, where it
    /// and its page's view were in the window, and when it was asked to go.
    private struct Out {
        let tab: Tab.ID
        let why: Why
        let at: CGRect
        let view: CGRect
        let since: Date
        /// Seen floating or in picture in picture.
        var went = false
        /// Brought back with picture in picture's button or ⇧⌘P.
        var byHand = false

        /// Once seen in its page again, it is back or never left: it went,
        /// or had the time to.
        var settled: Bool { went || byHand || Date().timeIntervalSince(since) > 2 }
    }
    private var out: Out?
    /// A video brought back by hand while still out of sight, or one that
    /// would not come out: left in its page until it has been in sight again,
    /// rather than sent straight back out.
    private var kept: Tab.ID?
    /// Looks in a row that found it out of sight: one alone may be a
    /// fling of the scroll wheel or the page settling.
    private var under = 0
    private var asking = false

    private static var timer: Timer?

    /// What the watch did, on a test run: "scrolled", "covered", "back".
    static var did: [String] = []
    /// Windows over the browser's on a test run, as fractions of its frame
    /// from its top left (the bench's `outofview`): a hidden probe's window
    /// has none, and is on no screen anyone sees.
    static var benchOver: [CGRect]?

    /// Something started playing, or a switch was turned on: watch, unless
    /// already watching.
    static func wake() {
        guard timer == nil, on else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { OutOfView.tick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func tick() {
        guard on else {
            // Turned off with a video out: it stays out until its tab is
            // chosen again, like any other, and is no longer held.
            for browser in Browsers.all { browser.outOfView.forget() }
            return stop()
        }
        var watching = false
        for browser in Browsers.all {
            if browser.outOfView.look(in: browser) { watching = true }
        }
        // Nothing playing and nothing out, anywhere: until something plays
        // (Tab.playingVideo, Tab.heard).
        if !watching { stop() }
    }

    private static func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Whether this watch holds the tab's video in picture in picture for
    /// its page scrolled away: coming back to the tab leaves it there, as
    /// the page in it is still scrolled away (Browser.select).
    func holds(_ id: Tab.ID) -> Bool { out?.tab == id && out?.why == .scrolled }

    /// The tab's video asked back by picture in picture's button or ⇧⌘P
    /// (Browser), which its page then goes to. One closed is not: it pauses,
    /// and the page stays where you were reading.
    func broughtBack(_ id: Tab.ID) {
        if out?.tab == id { out?.byHand = true }
    }

    private func forget() {
        out = nil
        kept = nil
        under = 0
    }

    // MARK: - one look

    /// One look at this window. Whether there is anything left to watch.
    func look(in browser: Browser) -> Bool {
        // A hidden test run's window, on no screen, is measured only
        // against the bench's make-believe windows (`outofview`).
        if Store.testing, Self.benchOver == nil { return false }
        if let out { return look(at: out, in: browser) }
        // A parked space's tabs play on too, and wake nothing when chosen
        // again (Browser.select wakes the watch).
        let playing = browser.floating != nil || browser.pictured != nil
            || (browser.tabs + browser.parkedTabs).contains { $0.playingVideo || $0.noisy }
        guard playing, let tab = browser.active, tab.playingVideo || tab.noisy, let page = tab.built,
              let window = browser.window, Self.inSight(window),
              !browser.floater.showing, !browser.hasPictureInPicture, browser.spaceFloat.pending == nil,
              page.fullscreenState == .notInFullscreen,
              tab.pageAddress?.host().map(Grounded.holds) != true else { return playing }
        measure(page, in: window) { [weak self, weak browser, weak tab] sight in
            guard let self, let browser, let tab, browser.active === tab else { return }
            let why = Self.why(sight, scrolls: browser.prefs.floatsScrolled, covers: browser.prefs.floatsAway)
            if self.kept == tab.id {
                if why == nil { self.kept = nil }
                return
            }
            guard let why else {
                self.under = 0
                return
            }
            self.under += 1
            guard self.under >= 2, self.out == nil, !browser.floater.showing, !browser.hasPictureInPicture else { return }
            let picture = why == .scrolled || browser.prefs.floatStyle == .system
            // macOS has one picture in picture: not taken from another window.
            if picture, Browsers.all.contains(where: { $0.hasPictureInPicture }) { return }
            self.under = 0
            self.out = Out(tab: tab.id, why: why, at: sight.at, view: sight.view, since: Date())
            if Store.testing {
                Self.did.append(why.rawValue)
                // A test run puts no picture in picture on anybody's screen.
                if picture { return }
            }
            browser.liftOutOfView(tab, intoPicture: picture)
        }
        return true
    }

    /// The video this watch took out: back once less of it than `hidden` is
    /// out of sight.
    private func look(at out: Out, in browser: Browser) -> Bool {
        let floating = browser.floating == out.tab, pictured = browser.pictured == out.tab
        guard floating || pictured else {
            guard out.settled else { return true }
            // Back in its page, or it would not come out. Either way another
            // tab's video may go now, whichever tab is in front.
            self.out = nil
            kept = out.tab
            if out.byHand, out.why == .scrolled, let tab = browser.active, tab.id == out.tab {
                tab.built?.evaluateInSearch(Self.toVideo)
            }
            return true
        }
        self.out?.went = true
        // Another tab in front: the video is its own tab's to bring back when
        // that is chosen again (Browser.select), or, held, to leave out.
        guard let tab = browser.active, tab.id == out.tab else { return true }
        guard let window = browser.window, Self.inSight(window) else { return true }
        if floating {
            // In Search's window the page went too: the place the video
            // left, in the page as it was scrolled then.
            let sight = Self.sight(window.convertToScreen(out.at), within: window.convertToScreen(out.view),
                                   screens: Self.screens(window), over: Self.over(window))
            if Self.why(sight, scrolls: browser.prefs.floatsScrolled, covers: browser.prefs.floatsAway) == nil {
                back(out, in: browser, tab)
            }
            return true
        }
        // In picture in picture its page stays in the tab, and is asked, but
        // not while the video may still be held in sight for its way out
        // (NativePiP.inSight), which would look like it scrolled back.
        guard let page = tab.built, Date().timeIntervalSince(out.since) > NativePiP.flight else { return true }
        measure(page, in: window) { [weak self, weak browser, weak tab] sight in
            guard let self, let browser, let tab, browser.active === tab, self.out?.tab == tab.id,
                  Self.why(sight, scrolls: browser.prefs.floatsScrolled, covers: browser.prefs.floatsAway) == nil else { return }
            self.back(out, in: browser, tab)
        }
        return true
    }

    private func back(_ out: Out, in browser: Browser, _ tab: Tab) {
        self.out = nil
        if Store.testing { Self.did.append("back") }
        if browser.floating == out.tab { browser.land() }
        if browser.pictured == out.tab { browser.unpicture(tab) }
    }

    private static func inSight(_ window: NSWindow) -> Bool {
        window.occlusionState.contains(.visible) && !window.isMiniaturized && !Browser.windowAway(window)
    }

    // MARK: - measuring

    /// How much of the video can be seen, from 0 to 1, and where it is.
    struct Sight {
        /// Inside the page as scrolled, and under no other window.
        let seen: Double
        /// Inside the page as scrolled, wherever its window is and
        /// whatever is over it.
        let inPage: Double
        /// Not hidden by another window or a screen's edge. What is scrolled
        /// away counts as clear: that is `inPage`'s to say.
        let clear: Double
        /// The video and its page's view, in the window's coordinates.
        var at: CGRect = .zero
        var view: CGRect = .zero
    }

    /// Why the video should come out, with the switches on, or nil. Both on,
    /// what the two hide together counts, and it is scrolled away if the
    /// page alone hides that much.
    nonisolated static func why(_ sight: Sight, scrolls: Bool, covers: Bool) -> Why? {
        switch (scrolls, covers) {
        case (true, true): return away(sight.seen) ? (away(sight.inPage) ? .scrolled : .covered) : nil
        case (true, false): return away(sight.inPage) ? .scrolled : nil
        case (false, true): return away(sight.clear) ? .covered : nil
        case (false, false): return nil
        }
    }

    /// Where the video is, asked of the page: how much of it can be seen,
    /// and where it is in the window.
    private func measure(_ page: PageView, in window: NSWindow, then: @escaping (Sight) -> Void) {
        guard !asking else { return }
        asking = true
        page.evaluateInSearch(Self.place) { [weak self, weak page, weak window] answer in
            MainActor.assumeIsolated {
                self?.asking = false
                guard let page, let window, let box = answer as? [Double], box.count == 6, box[4] > 0 else { return }
                // CSS pixels to the view's points: the page's zoom.
                let scale = page.bounds.width / box[4]
                var rect = CGRect(x: box[0] * scale, y: box[1] * scale, width: box[2] * scale, height: box[3] * scale)
                if !page.isFlipped { rect.origin.y = page.bounds.height - rect.maxY }
                let at = page.convert(rect, to: nil), view = page.convert(page.bounds, to: nil)
                var sight = Self.sight(window.convertToScreen(at), within: window.convertToScreen(view),
                                       screens: Self.screens(window), over: Self.over(window))
                sight.at = at
                sight.view = view
                then(sight)
            }
        }
    }

    /// The page scrolled to the video that was sent out of it
    /// (NativePiP.script), and to no other: not in a page opened since.
    static let toVideo = """
    (function () {
      var v = window.__officePictured;
      if (!v || !v.isConnected) return false;
      v.scrollIntoView({ block: 'center', behavior: 'smooth' });
      return true;
    })();
    """

    /// The video you are watching, in CSS pixels from the page's top left,
    /// and the page's size: the one in picture in picture, or else the
    /// largest of those floating on their own would take (Isolate.real).
    /// Nil with none.
    static let place = Isolate.real + """
    (function () {
      var only = window.__officeFloatOnly;
      window.__officeFloatOnly = null;
      var unseen = window.__officeFloatUnseen || function () { return false; };
      var videos = document.querySelectorAll('video'), best = null, area = 0;
      for (var i = 0; i < videos.length; i++) {
        var v = videos[i];
        if (v.webkitPresentationMode === 'picture-in-picture') { best = v; break; }
        if ((v.paused && !unseen(v)) || v.ended || v.readyState < 2) continue;
        if (only && !only(v)) continue;
        var box = v.getBoundingClientRect();
        if (box.width * box.height > area) { area = box.width * box.height; best = v; }
      }
      if (!best) return null;
      var b = best.getBoundingClientRect();
      if (b.width <= 0 || b.height <= 0) return null;
      return [b.left, b.top, b.width, b.height, window.innerWidth, window.innerHeight];
    })();
    """

    /// How much of `video` can be seen, from 0 to 1: inside `view` (the
    /// page's part of the window, as scrolled), on a screen, and under none
    /// of `over`. All in screen coordinates. Counted on a grid, which is
    /// finer than the threshold needs and never trips over windows that overlap.
    nonisolated static func seen(_ video: CGRect, within view: CGRect, screens: [CGRect], over: [CGRect], steps: Int = 24) -> Double {
        guard video.width > 0, video.height > 0, steps > 0 else { return 0 }
        var count = 0
        for i in 0..<steps {
            for j in 0..<steps {
                let point = CGPoint(x: video.minX + (Double(i) + 0.5) * video.width / Double(steps),
                                    y: video.minY + (Double(j) + 0.5) * video.height / Double(steps))
                if view.contains(point), screens.contains(where: { $0.contains(point) }),
                   !over.contains(where: { $0.contains(point) }) { count += 1 }
            }
        }
        return Double(count) / Double(steps * steps)
    }

    /// What can be seen of `video` in its page's `view`, in screen coordinates.
    nonisolated static func sight(_ video: CGRect, within view: CGRect, screens: [CGRect], over: [CGRect]) -> Sight {
        let inSight = seen(video, within: view, screens: screens, over: over)
        // The page alone: a window half past a screen's edge isn't scrolled.
        let inPage = seen(video, within: view, screens: [view], over: [])
        // What the page shows and yet can't be seen is the windows' doing;
        // what is scrolled away isn't, wherever that would be on screen.
        return Sight(seen: inSight, inPage: inPage, clear: 1 - (inPage - inSight))
    }

    private static func screens(_ window: NSWindow) -> [CGRect] {
        benchOver != nil ? [window.frame] : NSScreen.screens.map(\.frame)
    }

    /// The windows in front of this one on screen, in screen coordinates:
    /// other apps' and Search's own, but not the floating video, which floats
    /// over the page it came from, nor what floats over every window (the
    /// Dock, the menu bar, notifications), nor picture in picture's.
    private static func over(_ window: NSWindow) -> [CGRect] {
        if let bench = benchOver {
            let frame = window.frame
            return bench.map {
                CGRect(x: frame.minX + $0.minX * frame.width, y: frame.maxY - $0.maxY * frame.height,
                       width: $0.width * frame.width, height: $0.height * frame.height)
            }
        }
        let options: CGWindowListOption = [.optionOnScreenAboveWindow, .excludeDesktopElements]
        guard window.windowNumber > 0,
              let list = CGWindowListCopyWindowInfo(options, CGWindowID(window.windowNumber)) as? [[String: Any]] else { return [] }
        // The window's own see-through strips and tips ride on it.
        let riding = Set((window.childWindows ?? []).map(\.windowNumber))
        return list.filter { !riding.contains($0[kCGWindowNumber as String] as? Int ?? 0) }.compactMap(frame)
    }

    /// One window's frame from the window server's list, in screen
    /// coordinates, or nil for one that doesn't cover anything you watch.
    static func frame(_ info: [String: Any]) -> CGRect? {
        let layer = info[kCGWindowLayer as String] as? Int ?? 0
        let alpha = info[kCGWindowAlpha as String] as? Double ?? 1
        let pid = info[kCGWindowOwnerPID as String] as? Int ?? 0
        let owner = info[kCGWindowOwnerName as String] as? String
        let mine = pid == Int(ProcessInfo.processInfo.processIdentifier)
        guard layer >= 0, layer < Int(CGWindowLevelForKey(.dockWindow)), alpha > 0.05,
              owner != "PIPAgent", !(mine && layer != 0),
              let bounds = info[kCGWindowBounds as String] as? [String: Any],
              let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
        // The window server counts down from the top of the main screen.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }
}
