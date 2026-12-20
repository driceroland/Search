// A plain WKWebView, no window ever shown, given the same trackpad gestures
// and mouse wheel notches as Tests/scroll_chain_menu.py gives Search through
// the bench, over the same menu page: what WebKit itself does (idea 1492).
//
//   swiftc -O Tests/ScrollPlain/main.swift -o build/scroll-plain && build/scroll-plain URL
// Prints one JSON line per page: the menu's and the page's scroll after a
// gesture past the menu's end, after a second, and after 30 notches.
import AppKit
import WebKit

let base = CommandLine.arguments[1]
NSApplication.shared.setActivationPolicy(.prohibited)
let window = NSWindow(
    contentRect: NSRect(x: -20000, y: -20000, width: 1280, height: 800),
    styleMask: [.borderless],
    backing: .buffered,
    defer: false
)
let web = WKWebView(frame: window.contentView!.bounds, configuration: WKWebViewConfiguration())
window.contentView!.addSubview(web)

final class Loaded: NSObject, WKNavigationDelegate {
    var done: (() -> Void)?
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        done?()
        done = nil
    }
}
let loaded = Loaded()
web.navigationDelegate = loaded

func over() -> CGPoint {
    let middle = web.convert(NSPoint(x: web.bounds.midX, y: web.bounds.midY), to: nil)
    return CGPoint(x: middle.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - middle.y)
}
/// As the bench's "wheel": a trackpad's phases, in points.
func pad(_ phase: Int64, _ y: Double) {
    guard let cg = CGEvent(
        scrollWheelEvent2Source: nil,
        units: .pixel,
        wheelCount: 2,
        wheel1: Int32(y),
        wheel2: 0,
        wheel3: 0
    ) else {
        return
    }
    cg.location = over()
    cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
    cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: y)
    cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(y))
    if let e = NSEvent(cgEvent: cg) {
        web.scrollWheel(with: e)
    }
}
/// As the bench's "notches": a wheel that steps in lines.
func notch() {
    guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0)
    else {
        return
    }
    cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
    cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -1)
    cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -1)
    cg.location = over()
    if let e = NSEvent(cgEvent: cg) {
        web.scrollWheel(with: e)
    }
}

func later(_ s: Double, _ f: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f)
}
func state(_ f: @escaping (String) -> Void) {
    web
        .evaluateJavaScript("JSON.stringify([document.getElementById('menu').scrollTop, scrollY])") { v, _ in
            f(v as? String ?? "?")
        }
}
func reset(_ f: @escaping () -> Void) {
    web.evaluateJavaScript("document.getElementById('menu').scrollTop = 0; scrollTo(0, 0); 1") { _, _ in later(0.4, f) }
}
func gesture(_ dy: Double, steps: Int, ms: Double, _ f: @escaping () -> Void) {
    pad(128, 0)
    pad(1, 0)
    for n in 1...steps {
        later(ms / 1000 * Double(n) / Double(steps)) {
            pad(2, dy / Double(steps))
            if n == steps {
                pad(4, 0)
            }
        }
    }
    later(ms / 1000 + 0.6, f)
}

var queries = ["", "?contain", "?contain&listener", "?listener"]
func next() {
    guard !queries.isEmpty else {
        exit(0)
    }
    let q = queries.removeFirst()
    loaded.done = {
        later(0.5) {
            reset {
                gesture(-1500, steps: 15, ms: 300) {
                    state { first in
                        gesture(-400, steps: 8, ms: 200) {
                            state { second in
                                reset {
                                    for n in 0..<30 {
                                        later(0.05 + Double(n) * 0.06) { notch() }
                                    }
                                    later(0.05 + 30 * 0.06 + 0.6) {
                                        state { notches in
                                            print(
                                                "{\"page\": \"\(q.isEmpty ? "plain" : q)\", \"first\": \(first), \"second\": \(second), \"notches\": \(notches)}"
                                            )
                                            next()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    web.load(URLRequest(url: URL(string: base + q)!))
}
next()
later(120) { exit(2) }
NSApplication.shared.run()
