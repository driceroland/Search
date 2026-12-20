import AppKit
import QuartzCore
import WebKit

/// A page scrolled by two fingers in a window that is drawn but never seen,
/// each display frame timed (Bench "scrollframes"), and the same against a
/// bare WKWebView in a window of its own beside it ("bare"), for the
/// difference Search's own window makes. "pageload" times a page's load in
/// either.
///
/// Staged as FoldFrames stages (far off every screen, ordered in although
/// the app is hidden, its pages told they aren't covered): Core Animation
/// and WebKit draw at the display's pace and nothing shows. What this can't
/// see is the window server's own work putting the window on a screen —
/// blur behind the window, rounded clips over the page: a window on no
/// screen is composited onto none. Those are counted (census), not timed.
@MainActor
enum ScrollFrames {
    private static var bareWindow: NSWindow?
    private static var bare: WKWebView?

    /// The web view measured: the bare one, or the tab in front's.
    private static func target(_ browser: Browser, _ request: [String: Any]) -> WKWebView? {
        request["bare"] as? Bool == true ? bare : browser.active?.built
    }

    static func run(_ browser: Browser, _ request: [String: Any], _ answer: @escaping ([String: Any]) -> Void) {
        guard NSApp.isHidden else {
            answer(["error": "scrollframes needs a probe started hidden"])
            return
        }
        guard let window = browser.window else {
            answer(["error": "no window"])
            return
        }
        guard FoldFrames.stage(window) else {
            answer(["error": "the window would have shown"])
            return
        }
        switch request["action"] as? String ?? "scroll" {
        case "census":
            var out = FoldFrames.census(window)
            out["glass"] = GlassPanes.report(window)
            out["page"] = browser.active?.built.map { web in
                let r = web.convert(web.bounds, to: nil)
                return [r.minX, r.minY, r.width, r.height].map { Double($0) }
            } ?? []
            answer(out)
        case "bare":
            makeBare(like: window)
            guard let bare,
                  let text = request["url"] as? String,
                  let url = URL(string: text)
            else {
                answer(["error": "bare needs a url"])
                return
            }
            // The size of the page in front, so both lay the page out alike.
            if let size = browser.active?.built?.frame.size, size.width > 100, let host = bareWindow {
                host.setFrame(NSRect(origin: host.frame.origin, size: size), display: false)
            }
            bare.load(URLRequest(url: url))
            answer(["bare": true, "size": [Double(bare.frame.width), Double(bare.frame.height)]])
        case "load":
            load(browser, request, answer)
        default:
            guard let web = target(browser, request), let host = web.window else {
                answer(["error": "no page"])
                return
            }
            Muter.set(true, on: web)
            uncover(web)
            scroll(web, in: host, request, answer)
        }
    }

    /// A borderless, opaque window the browser's size, far off every screen,
    /// holding a WKWebView with nothing of Search's in it: its own process
    /// pool, a store that keeps nothing, media waiting for a click and muted.
    private static func makeBare(like window: NSWindow) {
        guard bareWindow == nil else {
            return
        }
        let size = window.contentView?.bounds.size ?? NSSize(width: 1400, height: 900)
        let far = NSRect(x: -20000, y: -26000, width: size.width, height: size.height)
        let host = NSWindow(contentRect: far, styleMask: [.borderless], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.alphaValue = 0
        host.canHide = false
        host.setFrame(far, display: false)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        let web = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
        web.autoresizingMask = [.width, .height]
        host.contentView = web
        host.orderBack(nil)
        if NSScreen.screens.contains(where: { $0.frame.intersects(host.frame) }) {
            host.orderOut(nil)
            return
        }
        host.alphaValue = 1
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        if web.responds(to: occlusion) {
            typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
            unsafeBitCast(web.method(for: occlusion), to: Setter.self)(web, occlusion, false)
        }
        Muter.set(true, on: web)
        bareWindow = host
        bare = web
    }

    /// The page's load, from the request to its load event: the page's own
    /// navigation timing, and the wall clock to WebKit's isLoading going
    /// false. In the tab in front (Search's way, Tab.go) or the bare view.
    private static func load(
        _ browser: Browser,
        _ request: [String: Any],
        _ answer: @escaping ([String: Any]) -> Void
    ) {
        guard let text = request["url"] as? String,
              let url = URL(string: text)
        else {
            answer(["error": "load needs a url"])
            return
        }
        let bareOne = request["bare"] as? Bool == true
        if bareOne, let window = browser.window {
            makeBare(like: window)
        }
        if !bareOne, let tab = browser.active, !tab.muted {
            tab.toggleMute()
        }
        let start = CACurrentMediaTime()
        if bareOne {
            bare?.load(URLRequest(url: url))
        } else {
            browser.active?.go(to: url)
        }
        let limit = request["limit"] as? Double ?? 30
        var sawLoading = false
        @MainActor func poll() {
            guard let web = target(browser, request) else {
                answer(["error": "no page"])
                return
            }
            Muter.set(true, on: web)
            uncover(web)
            if web.isLoading {
                sawLoading = true
            }
            let waited = CACurrentMediaTime() - start
            if (sawLoading || waited > 2) && !web.isLoading || waited > limit {
                let wall = waited * 1000
                let js = """
                (function(){var n=performance.getEntriesByType('navigation')[0]||{};
                var p=performance.getEntriesByName('first-contentful-paint')[0];
                return JSON.stringify({ttfb:n.responseStart||0,dcl:n.domContentLoadedEventEnd||0,load:n.loadEventEnd||0,
                fcp:p?p.startTime:0,res:performance.getEntriesByType('resource').length,url:location.href});})()
                """
                web.evaluateJavaScript(js) { value, _ in
                    var out: [String: Any] = ["wallMs": (wall * 10).rounded() / 10, "timedOut": waited > limit]
                    if let s = value as? String,
                       let d = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] {
                        out.merge(d) { a, _ in a }
                    }
                    answer(out)
                }
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { MainActor.assumeIsolated { poll() } }
        }
        poll()
    }

    /// A page built after the window was staged is still told it may be
    /// covered, and a covered page's frames and timers are held back.
    private static func uncover(_ web: WKWebView) {
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        guard web.responds(to: occlusion) else {
            return
        }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(web.method(for: occlusion), to: Setter.self)(web, occlusion, false)
    }

    private final class Ticker: NSObject {
        var tick: (CFTimeInterval) -> Void = { _ in }
        @objc func fire(_ link: CADisplayLink) {
            tick(link.timestamp)
        }
    }

    /// One fling's events, one a display frame: the fingers down, `drag`
    /// moves of `step` points, lifted, then the glide.
    private static func fling(_ sign: Double, drag: Int, step: Double, glide: Int) -> [(
        phase: Int64,
        momentum: Int64,
        dy: Double
    )] {
        var events: [(Int64, Int64, Double)] = [(1, 0, 0)]
        for _ in 0..<drag {
            events.append((2, 0, sign * step))
        }
        events.append((4, 0, 0))
        for n in 0..<glide {
            events.append((0, n == 0 ? 1 : 2, sign * step * 1.3 * pow(0.94, Double(n))))
        }
        events.append((0, 3, 0))
        return events
    }

    private static func scroll(
        _ web: WKWebView,
        in window: NSWindow,
        _ request: [String: Any],
        _ answer: @escaping ([String: Any]) -> Void
    ) {
        let flings = max(1, request["flings"] as? Int ?? 6)
        let step = request["step"] as? Double ?? 28
        var script: [(phase: Int64, momentum: Int64, dy: Double)] = []
        for n in 0..<flings {
            // Down twice for every once back up, so the page goes on down.
            let sign: Double = n % 3 == 2 ? 1 : -1
            script += fling(sign, drag: 10, step: step, glide: 45)
            // A beat between flings, as fingers take.
            script += Array(repeating: (phase: Int64(-1), momentum: Int64(0), dy: 0.0), count: 12)
        }
        let middle = web.convert(NSPoint(x: web.bounds.midX, y: web.bounds.midY), to: nil)
        let over = CGPoint(x: middle.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - middle.y)
        func send(_ phase: Int64, _ momentum: Int64, _ dy: Double) {
            guard let cg = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 1,
                wheel1: Int32(dy.rounded()),
                wheel2: 0,
                wheel3: 0
            ) else {
                return
            }
            cg.location = over
            cg.setIntegerValueField(CGEventField(rawValue: 88)!, value: 1) // continuous
            cg.setIntegerValueField(CGEventField(rawValue: 99)!, value: phase)
            cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
            cg.setIntegerValueField(CGEventField(rawValue: 96)!, value: Int64(dy.rounded()))
            cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: dy)
            if let event = NSEvent(cgEvent: cg) {
                web.scrollWheel(with: event)
            }
        }
        // The page's own frames: each requestAnimationFrame and scrollY.
        web.evaluateJavaScript("""
        (function(){window.scrollTo(0,0);window.__sf={t:[],y:[],on:true};function f(t){if(!window.__sf.on)return;window.__sf.t.push(t);window.__sf.y.push(window.scrollY);requestAnimationFrame(f);}requestAnimationFrame(f);return 1;})()
        """)
        // Where the page stands as the window has it, from its layers in
        // this process (WebKit composites in the app's process on macOS).
        func signature() -> Double {
            guard let top = web.layer else {
                return 0
            }
            var sum = 0.0
            var count = 0
            func walk(_ layer: CALayer) {
                count += 1
                guard count < 4000 else {
                    return
                }
                sum += Double(layer.bounds.origin.y) + Double(layer.position.y) * 0.001
                for sub in layer.sublayers ?? [] {
                    walk(sub)
                }
            }
            walk(top)
            return sum
        }
        // Layers outside the page that change, frame to frame: Search's
        // window redrawn or moved while only the page should move.
        var last: [ObjectIdentifier: [Double]] = [:]
        var churn = 0, churnFrames = 0
        var redrawers: [String: Int] = [:]
        func lookOutside() {
            guard let top = window.contentView?.superview?.layer else {
                return
            }
            var now: [ObjectIdentifier: [Double]] = [:]
            var here = 0
            func walk(_ layer: CALayer) {
                if layer === web.layer {
                    return
                }
                let contents = layer.contents
                    .map { Double(UInt(bitPattern: Unmanaged.passUnretained($0 as AnyObject).toOpaque())) } ?? 0
                let state = [
                    Double(layer.position.x),
                    Double(layer.position.y),
                    Double(layer.bounds.width),
                    Double(layer.bounds.height),
                    Double(layer.opacity),
                    layer.isHidden ? 1 : 0,
                    contents,
                ]
                let id = ObjectIdentifier(layer)
                now[id] = state
                if let was = last[id], was != state {
                    here += 1
                    var owner = "-"
                    var l: CALayer? = layer
                    while let at = l {
                        if let d = at.delegate {
                            owner = String(describing: type(of: d))
                            break
                        }
                        l = at.superlayer
                    }
                    redrawers[owner, default: 0] += 1
                }
                for sub in layer.sublayers ?? [] {
                    walk(sub)
                }
            }
            walk(top)
            if !last.isEmpty, here > 0 {
                churn += here
                churnFrames += 1
            }
            last = now
        }
        var ticks: [CFTimeInterval] = []
        var sigs: [Double] = []
        var sentAt: [Int] = []
        var index = 0
        var passes: [Double] = []
        var woke: CFAbsoluteTime = 0
        let wake = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.afterWaiting.rawValue,
            true,
            CFIndex.min
        ) { _, _ in
            woke = CFAbsoluteTimeGetCurrent()
        }
        let sleep = CFRunLoopObserverCreateWithHandler(
            nil,
            CFRunLoopActivity.beforeWaiting.rawValue,
            true,
            CFIndex.max
        ) { _, _ in
            guard woke > 0 else {
                return
            }
            passes.append((CFAbsoluteTimeGetCurrent() - woke) * 1000)
            woke = 0
        }
        let observers = [wake, sleep].compactMap { $0 }
        let ticker = Ticker()
        let link = (NSScreen.main ?? NSScreen.screens[0]).displayLink(
            target: ticker,
            selector: #selector(Ticker.fire(_:))
        )
        let cpu0 = cpu()
        var after = 0
        var finished = false
        ticker.tick = { at in
            MainActor.assumeIsolated {
                guard !finished else {
                    return
                }
                ticks.append(at)
                sigs.append(signature())
                if request["churn"] as? Bool != false {
                    lookOutside()
                }
                if index < script.count {
                    let e = script[index]
                    if e.phase >= 0 {
                        send(e.phase, e.momentum, e.dy)
                    }
                    sentAt.append(ticks.count - 1)
                    index += 1
                    return
                }
                after += 1
                guard after > 40 else {
                    return
                }
                finished = true
                link.invalidate()
                for observer in observers {
                    CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
                }
                let cpu1 = cpu()
                finish(
                    web: web,
                    ticks: ticks,
                    sigs: sigs,
                    passes: passes,
                    cpuMs: (cpu1 - cpu0) * 1000,
                    churn: churn,
                    churnFrames: churnFrames,
                    redrawers: redrawers,
                    answer
                )
            }
        }
        for observer in observers {
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        // Half a second for the page to settle where it is, then the flings.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { link.add(to: .main, forMode: .common) }
    }

    private static func pct(_ xs: [Double], _ p: Double) -> Double {
        let s = xs.sorted()
        return s.isEmpty ? 0 : (s[min(s.count - 1, Int(Double(s.count - 1) * p + 0.5))] * 10).rounded() / 10
    }

    private static func finish(
        web: WKWebView,
        ticks: [CFTimeInterval],
        sigs: [Double],
        passes: [Double],
        cpuMs: Double,
        churn: Int,
        churnFrames: Int,
        redrawers: [String: Int],
        _ answer: @escaping ([String: Any]) -> Void
    ) {
        // The frames the page moved on, as the window has it, and the gaps
        // between them while it was moving (from its first move to its last).
        var moves: [CFTimeInterval] = []
        for i in 1..<max(1, sigs.count) where sigs[i] != sigs[i - 1] {
            moves.append(ticks[i])
        }
        let gaps = zip(moves, moves.dropFirst()).map { ($1 - $0) * 1000 }.filter { $0 < 150 }
        let tickGaps = zip(ticks, ticks.dropFirst()).map { ($1 - $0) * 1000 }
        let frameMs = pct(tickGaps, 0.5)
        let median = pct(gaps, 0.5)
        let long = gaps.filter { $0 > max(median, frameMs) * 1.5 }.count
        let movingSecs = moves.count > 1 ? (moves.last! - moves.first!) : 0
        web
            .evaluateJavaScript(
                "(function(){var s=window.__sf;if(!s)return '';s.on=false;return JSON.stringify(s);})()"
            ) { value, _ in
                MainActor.assumeIsolated {
                    var page: [String: Any] = [:]
                    if let text = value as? String,
                       let d = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                       let t = d["t"] as? [Double],
                       let y = d["y"] as? [Double],
                       t.count > 2 {
                        var moved: [Double] = []
                        for i in 1..<y.count where y[i] != y[i - 1] {
                            moved.append(t[i])
                        }
                        let g = zip(moved, moved.dropFirst()).map { $1 - $0 }.filter { $0 < 150 }
                        let m = pct(g, 0.5)
                        page = [
                            "rafs": t.count,
                            "moves": moved.count,
                            "median": m,
                            "p95": pct(g, 0.95),
                            "worst": pct(g, 1),
                            "long": g.filter { $0 > m * 1.5 }.count,
                            "travel": (y.max() ?? 0) - (y.min() ?? 0),
                        ]
                    }
                    let pidKey = NSSelectorFromString("_webProcessIdentifier")
                    let pid = web.responds(to: pidKey) ? (web.value(forKey: "_webProcessIdentifier") as? Int ?? 0) : 0
                    answer([
                        "webPid": pid,
                        "ticks": ticks.count,
                        "frameMs": frameMs,
                        "moves": moves.count,
                        "movesPerSec": movingSecs > 0 ? (Double(moves.count) / movingSecs * 10).rounded() / 10 : 0,
                        "median": median,
                        "p95": pct(gaps, 0.95),
                        "worst": pct(gaps, 1),
                        "long": long,
                        "passes": passes.count,
                        "busyMs": (passes.reduce(0, +) * 10).rounded() / 10,
                        "passP95": pct(passes, 0.95),
                        "longestPass": pct(passes, 1),
                        "cpuMs": (cpuMs * 10).rounded() / 10,
                        "churn": churn,
                        "churnFrames": churnFrames,
                        "redrawers": redrawers,
                        "page": page,
                    ])
                }
            }
    }

    private static func cpu() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let t = { (v: timeval) in Double(v.tv_sec) + Double(v.tv_usec) / 1e6 }
        return t(usage.ru_utime) + t(usage.ru_stime)
    }
}
