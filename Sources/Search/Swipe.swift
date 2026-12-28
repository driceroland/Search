import AppKit
import WebKit

// Two fingers sideways means back, or forward.
//
// WebKit has a swipe of its own, and it drags the whole page across the window
// with a picture of the last one behind it. This is the other kind: a disc
// comes in from the edge you are pulling from, and past a certain point it is
// armed. Let go then, and the page simply goes back. Let go before, and it
// slips out again. Nothing slides. Only after Back is committed can a still
// cover the wait for the previous page to paint.
//
// The one hard question is whether a sideways swipe belongs to the page — a
// carousel, a wide table, a map, a canvas — or is free to mean something. The
// page is asked, on every sideways wheel event, whether anything under the
// pointer could scroll that way, or whether the page took the event for
// itself. The answer arrives a frame or two after the gesture starts, which
// is before there is anything to show.

enum Swipe {
    /// Whether a sideways scroll may mean back or forward: the Mac's own
    /// Swipe between pages, in System Settings › Trackpad and › Mouse, the
    /// one Safari follows. Search draws its own swipe, with WebKit's turned
    /// off, so it has to ask: a one-finger Magic Mouse scroll swiped with the
    /// setting off, taking a Google Sheet's sideways scroll for a way back
    /// (#464). The Mac answers for the device of the event being handled —
    /// the Mouse's switch for a mouse, the Trackpad's for a trackpad — so it
    /// is asked in scrollWheel, for that event, and never ahead of time or
    /// kept. A test run stands in for the setting (`ui swipepages`), since
    /// the Mac's own is the person's, not a test's.
    @MainActor static var followsTheMac: Bool {
        testing ?? NSEvent.isSwipeTrackingFromScrollEventsEnabled
    }
    /// Set only by a test run (see Bench), never by the browser people use.
    @MainActor static var testing: Bool?

    /// No rubber-banding. Pulling past the top of a page showed a band of
    /// blank ground above it, and nobody who came from Chrome read that as
    /// anything but a fault. WebKit lets a view turn off the bounce along
    /// chosen edges natively through `_setRubberBandingEnabled:`. Top and
    /// bottom never bounce. The sides bounce only on a page pinched in, where
    /// panning on to its edge needs them; at its own size a swipe back is a
    /// pull past the left edge, and the stretch it left behind kept the page
    /// shifted 60 to 120 points to the side (#810, #815). Asked again as each
    /// gesture starts, since a pinch changes the answer (PageView.scrollWheel).
    ///
    /// Turning this off via CSS `overscroll-behavior-y: none` on `html, body`
    /// broke mouse-wheel scrolling entirely on any page that had a non-passive
    /// wheel event listener (WebKit bug rdar://137757208). Native edge
    /// configuration avoids touching the page's styling and prevents the bug.
    /// Top and bottom bounce after all, when asked for in Settings (Prefs.bounces).
    static var bounces = false

    static func calm(_ web: WKWebView) {
        let set = NSSelectorFromString("_setRubberBandingEnabled:")
        guard web.responds(to: set) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, UInt) -> Void
        // _WKRectEdge: one bit per CGRectEdge (_WKRectEdge.h) — the edges
        // that keep their bounce. Left and right, and only pinched in.
        let left: UInt = 1 << 0, right: UInt = 1 << 2   // CGRectMinXEdge, CGRectMaxXEdge
        let top: UInt = 1 << 1, bottom: UInt = 1 << 3   // CGRectMinYEdge, CGRectMaxYEdge
        let sides: UInt = web.magnification > 1 ? left | right : 0
        unsafeBitCast(web.method(for: set), to: Setter.self)(web, set, sides | (bounces ? top | bottom : 0))
    }

    // The same signal WebKit's PendingSwipeTracker checks before waiting for
    // WebCore. It covers nested horizontal scrollers and wheel listeners.
    private typealias HandlesWheel = @convention(c) (UnsafeRawPointer) -> Bool
    private static let handlesWheel: HandlesWheel? = {
        guard let webkit = dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", RTLD_NOW),
              let symbol = dlsym(webkit, "WKPageWillHandleHorizontalScrollEvents") else { return nil }
        return unsafeBitCast(symbol, to: HandlesWheel.self)
    }()

    @MainActor static func canSkipWheelCheck(_ web: PageView) -> Bool? {
        let pinned = NSSelectorFromString("_pinnedState")
        guard web.responds(to: pinned), let handlesWheel, let page = PageView.pageRef(of: web) else { return nil }
        if handlesWheel(page) { return false }
        typealias Edges = @convention(c) (AnyObject, Selector) -> UInt
        let edges = unsafeBitCast(web.method(for: pinned), to: Edges.self)(web, pinned)
        let sides: UInt = (1 << 0) | (1 << 2)
        return edges & sides == sides
    }

    /// Whether a sideways swipe here would scroll something. Said once per
    /// change of mind, and at most ten times a second, so the page is never
    /// made to shout.
    ///
    /// A box at its edge is free only when it was resting there. WebKit
    /// scrolls a sideways box before the page hears of the wheel event, so
    /// a swipe that carried a box to its edge found it there already, and
    /// went back (#1219): the box's own scroll events say it was moving.
    static let watch = """
    (function () {
      if (window.__officeSwipe) return;
      window.__officeSwipe = true;

      var was = null, said = 0;
      // When each box, and the page itself, last moved sideways. Only
      // sideways: a page scrolled down a moment ago can still be swiped,
      // and so can one pinched in whose side bounces under the swipe
      // without its place changing.
      // Each box's sideways place as last read, unclamped: a scroll that
      // left it where it was (every scroll down a page) is done with before
      // the box's width is asked for, which lays the page out.
      var moved = new WeakMap(), at = new WeakMap(), raw = new WeakMap();
      function mark(el) {
        var root = el === document.documentElement, vv = window.visualViewport;
        var x = root ? (vv ? vv.pageLeft : window.scrollX) : el.scrollLeft;
        if (raw.has(el) && raw.get(el) === x) return;
        raw.set(el, x);
        // A side bouncing past its edge is not moving along: held to it.
        var max = root ? document.documentElement.scrollWidth - (vv ? vv.width : window.innerWidth) : el.scrollWidth - el.clientWidth;
        x = Math.max(0, Math.min(Math.max(0, max), x));
        if (at.has(el) && Math.abs(at.get(el) - x) < 1) return;
        at.set(el, x);
        moved.set(el, Date.now());
      }
      var roots = new WeakSet();
      function onScroll(e) {
        var t = e.target;
        mark(t === document || t === document.body ? document.documentElement : t);
      }
      function watchRoot(r) {
        if (!r || !r.host || !r.addEventListener || roots.has(r)) return;
        roots.add(r);
        r.addEventListener('scroll', onScroll, { passive: true, capture: true });
      }
      window.addEventListener('scroll', onScroll, { passive: true, capture: true });
      if (window.visualViewport) {
        window.visualViewport.addEventListener('scroll', function () { mark(document.documentElement); }, { passive: true });
      }
      function rootCanScroll() {
        var html = getComputedStyle(document.documentElement).overflowX;
        var body = document.body ? getComputedStyle(document.body).overflowX : 'visible';
        var effective = html === 'visible' ? body : html;
        return effective !== 'hidden' && effective !== 'clip';
      }

      function held(b) { return b === 'none' || b === 'contain'; }

      function parentOf(el) {
        if (el.parentElement) return el.parentElement;
        var r = el.getRootNode && el.getRootNode();
        if (r && r.host) { watchRoot(r); return r.host; }
        return null;
      }

      function taken(target, deltaX, edges) {
        var el = target;
        if (el && el.nodeType !== 1) el = parentOf(el);
        while (el) {
          var root = el === document.documentElement || el === document.body;
          var can, left, max;
          var vv = window.visualViewport;
          if (root && vv && vv.scale > 1.01) {
            // Pinched in: what is on screen pans across the page even where
            // the page itself can't scroll sideways (overflow-x: hidden), so
            // that is taken until the edge, as in Safari.
            can = true;
            left = vv.pageLeft;
            max = (rootCanScroll() ? document.documentElement.scrollWidth : document.documentElement.clientWidth) - vv.width;
          } else if (root) {
            can = rootCanScroll();
            left = window.scrollX || 0;
            max = document.documentElement.scrollWidth - window.innerWidth;
          } else {
            var cs = getComputedStyle(el);
            var ox = cs.overflowX;
            can = ox === 'auto' || ox === 'scroll';
            left = el.scrollLeft;
            max = el.scrollWidth - el.clientWidth;
            // A grid or panel that asks to hold sideways overscroll (on a
            // horizontal scroller, or sideways-only on any container) keeps
            // swipes inside it, as Chrome reads overscroll-behavior-x. A
            // full-page wrapper with `overscroll-behavior: none` both ways
            // and nothing sideways stays free (idea 1249).
            if (held(cs.overscrollBehaviorX) && ((can && max > 1) || !held(cs.overscrollBehaviorY))) return true;
          }
          if (can && max > 1) {
            if (deltaX > 0 ? left < max - 1 : left > 1) return true;
            edges.push(root ? document.documentElement : el);
          }
          el = parentOf(el);
        }
        return false;
      }

      function resting(edges) {
        var now = Date.now();
        return edges.every(function (el) { return now - (moved.get(el) || 0) > 400; });
      }

      function say(t) {
        var now = Date.now();
        if (t === was && now - said < 100) return;
        was = t; said = now;
        window.webkit.messageHandlers.officeScroll.postMessage({ side: t ? 'taken' : 'free' });
      }

      // A page that sets overscroll-behavior-x to none or contain on its
      // root has said a sideways scroll past its edge goes nowhere, Back
      // included, as Chrome reads it. Google Sheets does: its grid scrolls
      // in its own frames and doesn't always take the wheel event, so a
      // swipe at column A, or one its handler let through, went back (idea 990).
      // Only sideways, though: the same word for both ways, as in
      // `html, body { overscroll-behavior: none }`, is a page that doesn't
      // want to bounce, and Safari still swipes there (idea 1249).
      function rootHolds() {
        var s = getComputedStyle(document.documentElement);
        if (held(s.overscrollBehaviorX) && !held(s.overscrollBehaviorY)) return true;
        if (document.body) {
          var b = getComputedStyle(document.body);
          if (held(b.overscrollBehaviorX) && !held(b.overscrollBehaviorY)) return true;
        }
        return false;
      }

      // Native wheel routing does not include CSS overscroll policy. Share
      // the root's answer with the existing document-ready message. If the
      // root changes during load, go back to asking at the pointer.
      window.__officeSwipeLoading = function () {
        if (document.readyState === 'complete' || window.frames.length || rootHolds()) return false;
        var observer = new MutationObserver(function () {
          observer.disconnect();
          window.webkit.messageHandlers.officeScroll.postMessage({ loadingSwipe: false });
        });
        var options = { attributes: true, attributeFilter: ['style', 'class'] };
        observer.observe(document.documentElement, options);
        if (document.body) observer.observe(document.body, options);
        window.addEventListener('load', function () { observer.disconnect(); }, { once: true });
        return true;
      };

      function deepestAt(x, y) {
        var root = document, el = null;
        while (root && root.elementFromPoint) {
          var hit = root.elementFromPoint(x, y);
          if (!hit || hit === el) break;
          el = hit;
          root = el.shadowRoot;
        }
        return el;
      }

      // Fallback asked at lift (Swipe.heard) when the page never answered a
      // wheel event: checks root and the element under the pointer directly.
      window.__officeSwipeCheck = function (x, y, dx) {
        if (rootHolds()) return true;
        var vv = window.visualViewport;
        var cx = vv && vv.scale > 1.01 ? x / vv.scale : x;
        var cy = vv && vv.scale > 1.01 ? y / vv.scale : y;
        var el = deepestAt(cx, cy) || document.body || document.documentElement;
        if (!el) return false;
        var edges = [];
        return taken(el, dx, edges) || !resting(edges);
      };

      // Listened for only while a swipe may be going on: armed by the app
      // as a gesture first leans sideways (PageView.listenForSwipe), and let go
      // by itself `keep` ms after the last. A wheel
      // listener, even a passive one, has WebKit send every wheel event to
      // the page's main thread, hit-test it and hand it out, and keep the
      // page's event regions up to date as it scrolls: two thirds of what a
      // page in Search spent scrolling over the same page in a bare
      // WKWebView.
      var armed = false, rest = 0;
      function disarm() {
        armed = false;
        window.removeEventListener('wheel', onWheel, { passive: true, capture: true });
      }
      window.__officeSwipeArm = function (keep) {
        clearTimeout(rest);
        if (!keep) { if (armed) disarm(); return; }
        if (!armed) { armed = true; window.addEventListener('wheel', onWheel, { passive: true, capture: true }); }
        rest = setTimeout(disarm, keep);
      };
      function onWheel(e) {
        if (e.deltaX === 0) return;
        var sideways = Math.abs(e.deltaX) > Math.abs(e.deltaY);
        if (rootHolds()) return say(true);
        // Keep edge boxes just for this event's delayed check. Holding
        // the last ones between gestures kept a removed view alive.
        var target = (e.composedPath && e.composedPath()[0]) || e.target;
        var edges = [];
        if (taken(target, e.deltaX, edges)) return say(true);
        // A whiteboard or a map pans with its own wheel handler and nothing
        // under it has overflow to scroll. Its preventDefault is its claim,
        // as Safari and Chrome read it; it can only be seen once every
        // handler has run, and this one runs first. A box's scroll event
        // comes with the next frame, so that is waited for too. A diagonal
        // event that leans vertical still lets the page claim it, never free it.
        setTimeout(function () {
          var claim = e.defaultPrevented || !resting(edges);
          if (sideways || claim) say(claim);
        }, 50);
      }
    })();
    """

    /// Asked as the fingers lift (PageView.heard): settled once every wheel
    /// event before it has been answered, which the 50 ms above allows for.
    /// When the page never answered a wheel event, checks under the pointer
    /// directly before letting a timed-out swipe go back.
    static let heard = """
    if (!waitInApp) await new Promise(function (done) { setTimeout(done, 80); });
    if (check && typeof window.__officeSwipeCheck === 'function') {
      return !!window.__officeSwipeCheck(x, y, dx);
    }
    return false;
    """
}

/// Where a sideways swipe has got to, for the disc that shows it.
struct Pull: Equatable {
    /// Pulling from the left edge, to go back; otherwise from the right.
    var back: Bool
    /// How far the fingers have come, in points, before any damping.
    var travel: CGFloat
    /// Far enough that letting go will do it.
    var armed: Bool
    /// Let go while armed: the page is on its way, and the disc leaves.
    var going: Bool
    /// Held once armed: the pages that way, top to bottom, in place of the
    /// disc, and the one letting go would open (see PageView.openList).
    var stops: [Stop]? = nil
    var picked = 0
    /// Going back from the first page, where back means leaving: the small
    /// window closes rather than the page changing (see PageView.leave).
    var leaves = false
    /// ⌘ held during the swipe: releasing opens the destination page in a new
    /// tab instead of replacing this one (#1924).
    var newTab = false
}

/// A page in the list a held swipe shows.
struct Stop: Equatable {
    var title: String
    var url: URL
}

/// The WebKit history entry, not its URL or the current tab, identifies the
/// page to paint. A view owns its entries. The weak index budgets all views.
@MainActor
final class BackPreview {
    private static let previews = NSHashTable<BackPreview>.weakObjects()
    private var lastUsed = CACurrentMediaTime()
    private static var capturing = false

    private weak var page: PageView?
    private(set) weak var item: WKBackForwardListItem?
    private let key: ObjectIdentifier
    private let size: CGSize
    private(set) var picture: Data?
    private(set) var navigation: WKNavigation?
    private weak var cover: NSImageView?
    private(set) var committed = false

    // A click on a still must not activate a link on the page behind it.
    private final class Cover: NSImageView {
        weak var preview: BackPreview?
        override func mouseDown(with event: NSEvent) { preview?.discard() }
        override func rightMouseDown(with event: NSEvent) { preview?.discard() }
        override func otherMouseDown(with event: NSEvent) { preview?.discard() }
    }

    private init(_ page: PageView, item: WKBackForwardListItem) {
        self.page = page
        self.item = item
        key = ObjectIdentifier(item)
        size = page.bounds.size
    }

    static func discardAll() {
        for preview in previews.allObjects { preview.discard() }
    }

    func touch() { lastUsed = CACurrentMediaTime() }

    // Count only stored pictures. An in-flight capture or a cover already
    // on screen must not disappear just because another tab needs space.
    static func trim(to limit: Int = 8 * 1024 * 1024) {
        let stored = previews.allObjects.filter { preview in
            guard preview.item != nil else { preview.discard(); return false }
            return preview.picture != nil
        }
        var bytes = stored.reduce(0) { $0 + ($1.picture?.count ?? 0) }
        guard bytes > limit else { return }
        for preview in stored.sorted(by: { $0.lastUsed < $1.lastUsed }) {
            bytes -= preview.picture?.count ?? 0
            preview.discard()
            if bytes <= limit { break }
        }
    }

    static func remember(_ page: PageView) {
        guard let item = page.backForwardList.currentItem else { return }
        page.picture(for: item)?.discard()
        guard !capturing, Swipe.followsTheMac, page.documentIn, !page.unpainted,
              let window = page.window, window.isVisible, LoadTurns.inSight(page),
              !page.isHiddenOrHasHiddenAncestor, !page.bounds.isEmpty,
              ["http", "https"].contains(item.url.scheme) else { return }
        let preview = BackPreview(page, item: item)
        page.backPictures[preview.key] = preview
        previews.add(preview)
        // WebKit multiplies snapshotWidth by the backing scale. Bound the
        // temporary bitmap too, even on a full-screen Retina display.
        let config = WKSnapshotConfiguration()
        let scale = min(1, sqrt(1_000_000 / (page.bounds.width * page.bounds.height)))
        config.snapshotWidth = NSNumber(value: Double(page.bounds.width * scale / window.backingScaleFactor))
        config.afterScreenUpdates = false
        capturing = true
        page.takeSnapshot(with: config) { [weak preview] image, _ in
            guard let preview, let page = preview.page, let item = preview.item,
                  page.backForwardList.currentItem === item,
                  let pixels = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                capturing = false
                preview?.discard()
                return
            }
            DispatchQueue.global(qos: .utility).async { [weak preview] in
                let data = NSBitmapImageRep(cgImage: pixels).representation(using: .jpeg, properties: [.compressionFactor: 0.84])
                DispatchQueue.main.async { [weak preview] in
                    capturing = false
                    guard let preview, preview.page?.backPictures[preview.key] === preview else { return }
                    guard let data, data.count <= 512 * 1024 else { preview.discard(); return }
                    preview.picture = data
                    trim()
                }
            }
        }
    }

    /// Show only the exact entry WebKit accepted. No waiting on a cache miss.
    func show(for navigation: WKNavigation) {
        guard let page, let item, page.url == item.url,
              page.bounds.size == size, page.window != nil, !page.isHiddenOrHasHiddenAncestor,
              let picture, let image = NSImage(data: picture) else { discard(); return }
        page.backPreview = self
        self.navigation = navigation
        self.picture = nil
        let cover = Cover(frame: page.bounds)
        cover.preview = self
        cover.imageScaling = .scaleAxesIndependently
        cover.image = image
        cover.setAccessibilityElement(false)
        page.addSubview(cover, positioned: .above, relativeTo: nil)
        self.cover = cover
        // A cancelled navigation or a hung WebContent process must never
        // leave a picture over a live page.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.discard() }
    }

    func didCommit(_ load: WKNavigation?) {
        guard let navigation else { return }
        guard navigation === load, let item, page?.backForwardList.currentItem === item,
              page?.url == item.url else { discard(); return }
        committed = true
    }

    func discard() {
        Self.previews.remove(self)
        picture = nil
        cover?.removeFromSuperview()
        if page?.backPictures[key] === self { page?.backPictures[key] = nil }
        if page?.backPreview === self { page?.backPreview = nil }
    }
}
