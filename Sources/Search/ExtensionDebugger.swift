import AppKit
import WebKit

// chrome.debugger, for the extensions that drive a page through Chrome's
// DevTools protocol: Claude in Chrome looks at a tab, clicks, types and runs
// script there with it. WebKit has no such protocol for an extension, so the
// few commands they send are answered here with what WebKit does have:
// - Page.captureScreenshot: the web view's own snapshot.
// - Runtime.evaluate: the page's own world, outside its Content Security
//   Policy, as in Chrome.
// - Input.*: AppKit events handed to the web view, so the page sees them as
//   a person's (isTrusted), not as script's. A right click is one too, but
//   the menu it would open is emptied and closed as it opens (PageView's
//   quietMenu): open, its loop would hold the whole app until dismissed.
// The rest of what they send to set up (Page.enable, Network.enable…) is
// answered empty; anything else is refused by name, as Chrome refuses a
// command it doesn't know. Console and network events are told back once
// Runtime or Network is enabled (see Events, below).
//
// Only a tab the extension sees, with an http(s), file or blank page, and
// never a private one: as in Chrome, where the debugger stays out of
// incognito and of the browser's own pages. The extension must have asked
// for "debugger" (gates, ExtensionShims.swift).

@available(macOS 15.4, *)
@MainActor
enum ExtensionDebugger {
    struct Failed: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    /// Whether the debugger may hold this tab.
    static func check(_ tab: Tab) throws {
        if tab.shy { throw Failed("Cannot access a private tab") }
        let scheme = tab.address?.scheme?.lowercased() ?? "about"
        guard ["http", "https", "file", "about"].contains(scheme) else {
            throw Failed("Cannot access contents of url \"\(tab.address?.absoluteString ?? "")\". Extension manifest must request permission to access this host.")
        }
    }

    static func send(_ method: String, _ params: [String: Any], to tab: Tab, in browser: Browser?, from extensionID: String) async throws -> Any {
        try check(tab)
        // A tab in the background has no window, so no size and no paint:
        // it waits in the room off every screen until its tab is picked, as
        // Chrome keeps drawing a background tab for its debugger.
        PageRoom.shared.house(tab, driven: true)
        let web = tab.web
        switch method {
        case "Runtime.enable", "Network.enable":
            turn(String(method.prefix { $0 != "." }), on: true, tab, for: extensionID)
            return [String: Any]()
        case "Runtime.disable", "Network.disable":
            turn(String(method.prefix { $0 != "." }), on: false, tab, for: extensionID)
            return [String: Any]()
        case "Page.enable", "Page.disable",
             "Network.setBypassServiceWorker", "Emulation.setFocusEmulationEnabled", "Page.stopScreencast",
             "Input.cancelDragging", "Log.enable", "Log.disable", "DOM.enable", "DOM.disable":
            return [String: Any]()
        case "Page.bringToFront":
            browser?.activateForExtension(tab)
            return [String: Any]()
        case "Page.getFrameTree":
            return ["frameTree": ["frame": frame(of: web, tab: tab)]]
        case "Page.captureScreenshot":
            return try await screenshot(web, params)
        case "Runtime.evaluate":
            return try await evaluate(web, params)
        case "Input.dispatchMouseEvent":
            try await mouse(web, params)
            return [String: Any]()
        case "Input.dispatchKeyEvent":
            try key(web, params)
            return [String: Any]()
        case "Input.insertText":
            try insert(web, params["text"] as? String ?? "")
            return [String: Any]()
        default:
            throw Failed("{\"code\":-32601,\"message\":\"'\(method)' wasn't found\"}")
        }
    }

    // MARK: - Events

    // Chrome tells a debugger what the page logs, throws and loads once it
    // has enabled Runtime or Network; WebKit tells nobody. So, while one
    // listens, a script in the page's own world — where its console, fetch
    // and XMLHttpRequest are — reports them as Chrome would word them, and
    // they go to the extension on its port (ExtensionWatch). The page could
    // post the same, so what comes is only ever told as the tab of the web
    // view that posted it, and only the five kinds of event Chrome sends.

    /// Who listens to a tab, and for what: by extension, "Runtime", "Network".
    private final class Watch {
        weak var tab: Tab?
        var on: [String: Set<String>] = [:]
        init(_ tab: Tab) { self.tab = tab }
        var domains: Set<String> { on.values.reduce(into: []) { $0.formUnion($1) } }
    }
    private static var watches: [Watch] = []

    private final class Recorder: NSObject, WKScriptMessageHandler {
        static let name = "searchDebugger"
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            MainActor.assumeIsolated { ExtensionDebugger.heard(message) }
        }
    }
    private static let recorder = Recorder()
    /// Where the recorder's handler is. Never taken off and put back while
    /// it is wanted: the handler a page's script holds would then be a dead
    /// one, and the console it wraps would tell nobody.
    private static let listening = NSHashTable<WKUserContentController>.weakObjects()

    static let told: Set<String> = ["Runtime.consoleAPICalled", "Runtime.exceptionThrown",
                                    "Network.requestWillBeSent", "Network.responseReceived", "Network.loadingFailed"]

    /// A domain turned on or off for one extension, or all of them (nil, as
    /// the debugger lets go). The page up now is told at once; the next ones
    /// get the script with the tab's others (Tab.arm).
    static func turn(_ domain: String?, on: Bool, _ tab: Tab, for extensionID: String) {
        watches.removeAll { $0.tab == nil }
        let watch = watches.first { $0.tab === tab } ?? {
            let made = Watch(tab)
            watches.append(made)
            return made
        }()
        var domains = watch.on[extensionID] ?? []
        if let domain { if on { domains.insert(domain) } else { domains.remove(domain) } } else { domains = [] }
        watch.on[extensionID] = domains.isEmpty ? nil : domains
        if watch.on.isEmpty { watches.removeAll { $0 === watch } }
        tab.rearm()
        guard let web = tab.built else { return }
        let controller = web.configuration.userContentController
        guard let source = script(watch.domains) else {
            controller.removeScriptMessageHandler(forName: Recorder.name, contentWorld: .page)
            listening.remove(controller)
            return
        }
        if !listening.contains(controller) {
            controller.removeScriptMessageHandler(forName: Recorder.name, contentWorld: .page)
            controller.add(recorder, contentWorld: .page, name: Recorder.name)
            listening.add(controller)
        }
        if on { web.evaluateJavaScript(source, in: nil, in: .page) }
    }

    static func detach(_ tab: Tab, for extensionID: String) { turn(nil, on: false, tab, for: extensionID) }

    /// The tab's next documents' recorder, while anyone listens to it.
    static func scripts(for tab: Tab) -> [WKUserScript] {
        guard !watches.isEmpty, let source = script(watches.first(where: { $0.tab === tab })?.domains ?? []) else { return [] }
        return [Armed.script(source, .atDocumentStart, mainFrameOnly: false, in: .page)]
    }

    private static func heard(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let method = body["method"] as? String, told.contains(method),
              let params = body["params"] as? [String: Any], let web = message.webView,
              let watch = watches.first(where: { $0.tab?.built === web }), let tab = watch.tab else { return }
        let domain = String(method.prefix { $0 != "." })
        for (id, domains) in watch.on where domains.contains(domain) {
            ExtensionWatch.tellDebugger(id, ["tab": tab.id.uuidString, "method": method, "params": params])
        }
    }

    /// The recorder, with only what is listened for: nothing is wrapped for
    /// a domain nobody enabled. Each part goes in once per document, however
    /// often it is run. shortcut: frames already up when a domain is enabled
    /// are told only from their next document; Chrome tells them at once.
    nonisolated static func script(_ domains: Set<String>) -> String? {
        guard !domains.isEmpty else { return nil }
        return "(() => { const __console = \(domains.contains("Runtime")), __network = \(domains.contains("Network"));\n" + recorderSource + "\n})();"
    }

    private nonisolated static let recorderSource = """
    const box = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(Recorder.name);
    if (!box) return;
    const post = box.postMessage.bind(box);
    const tell = (method, params) => { try { post({ method, params }); } catch (e) {} };
    const once = (key) => { const k = Symbol.for(key); if (window[k]) return false;
      try { Object.defineProperty(window, k, { value: true }); } catch (e) {} return true; };
    // WebKit's frames, "name@url:line:column", as Chrome's, counted from 0.
    const frames = (stack, skip) => ({ callFrames: String(stack || "").split("\\n").slice(skip).map((l) => /^(.*?)@(.*):(\\d+):(\\d+)$/.exec(l))
      .filter(Boolean).map((m) => ({ functionName: m[1], url: m[2], lineNumber: m[3] - 1, columnNumber: m[4] - 1, scriptId: "0" })) });
    // Chrome's RemoteObject, as far as the extension reads it: a value, or
    // for an object a description it can show.
    const remote = (v) => {
      const t = typeof v;
      if (v === null) return { type: "object", subtype: "null", value: null };
      if (t === "string" || t === "number" || t === "boolean") return { type: t, value: v };
      let d;
      try { d = v instanceof Error ? String(v) + (v.stack ? "\\n" + v.stack : "") : t === "object" ? JSON.stringify(v) : String(v); } catch (e) {}
      const o = { type: t, description: d ?? Object.prototype.toString.call(v) };
      if (v instanceof Error) { o.subtype = "error"; o.className = v.name; }
      return o;
    };
    if (__console && once("search.debugger.console")) {
      for (const [name, type] of [["log", "log"], ["info", "info"], ["warn", "warning"], ["error", "error"], ["debug", "debug"],
                                  ["dir", "dir"], ["table", "table"], ["trace", "trace"], ["assert", "assert"]]) {
        const original = console[name];
        if (typeof original !== "function") continue;
        console[name] = function (...args) {
          if (!(name === "assert" && args[0])) {
            const shown = name === "assert" ? (args.length > 1 ? args.slice(1) : ["Assertion failed"]) : args;
            tell("Runtime.consoleAPICalled", { type, args: shown.map(remote), executionContextId: 1, timestamp: Date.now(),
              stackTrace: frames(new Error().stack, 1) });
          }
          return original.apply(this, args);
        };
      }
      let thrown = 0;
      const exception = (text, value, url, line, column) => {
        const exception = remote(value);
        tell("Runtime.exceptionThrown", { timestamp: Date.now(), exceptionDetails: { exceptionId: ++thrown, text,
          url: url || location.href, lineNumber: Math.max(0, (line || 1) - 1), columnNumber: Math.max(0, (column || 1) - 1),
          exception, stackTrace: frames(value && value.stack, 0), executionContextId: 1 } });
      };
      addEventListener("error", (e) => { if (e instanceof ErrorEvent) exception("Uncaught", e.error ?? e.message, e.filename, e.lineno, e.colno); });
      addEventListener("unhandledrejection", (e) => exception("Uncaught (in promise)", e.reason, "", 0, 0));
    }
    if (__network && once("search.debugger.network")) {
      const loader = Math.random().toString(36).slice(2, 10);
      let n = 0;
      const now = () => ({ timestamp: performance.now() / 1000, wallTime: Date.now() / 1000 });
      const absolute = (u) => { try { return new URL(String(u), location.href).href; } catch (e) { return String(u); } };
      const begin = (url, method, type) => {
        const requestId = loader + "." + ++n;
        tell("Network.requestWillBeSent", { requestId, loaderId: loader, documentURL: location.href, type, initiator: { type: "script" },
          request: { url, method: String(method || "GET").toUpperCase(), headers: {} }, ...now() });
        return requestId;
      };
      const answered = (requestId, url, status, statusText, mimeType, type) => tell("Network.responseReceived",
        { requestId, loaderId: loader, type, response: { url, status, statusText: statusText || "", headers: {}, mimeType: mimeType || "" }, ...now() });
      const failed = (requestId, aborted, type) => tell("Network.loadingFailed",
        { requestId, type, errorText: aborted ? "net::ERR_ABORTED" : "net::ERR_FAILED", canceled: aborted, ...now() });
      const fetch0 = window.fetch;
      if (typeof fetch0 === "function") {
        window.fetch = function fetch(input, init) {
          let id;
          try { id = begin(absolute(input instanceof Request ? input.url : input), (init && init.method) || (input instanceof Request ? input.method : "GET"), "Fetch"); } catch (e) {}
          // A promise of its own, so one the page leaves unhandled still is.
          return fetch0.apply(this, arguments).then(
            (r) => { if (id) answered(id, r.url, r.status, r.statusText, (r.headers.get("content-type") || "").split(";")[0], "Fetch"); return r; },
            (e) => { if (id) failed(id, e && e.name === "AbortError", "Fetch"); throw e; });
        };
      }
      const X = XMLHttpRequest.prototype, open0 = X.open, send0 = X.send, opened = new WeakMap();
      X.open = function open(method, url) { opened.set(this, [method, absolute(url)]); return open0.apply(this, arguments); };
      X.send = function send() {
        const o = opened.get(this);
        if (o) {
          const id = begin(o[1], o[0], "XHR"), xhr = this;
          let aborted = false;
          xhr.addEventListener("abort", () => { aborted = true; }, { once: true });
          xhr.addEventListener("loadend", () => xhr.status
            ? answered(id, xhr.responseURL || o[1], xhr.status, xhr.statusText, (xhr.getResponseHeader("content-type") || "").split(";")[0], "XHR")
            : failed(id, aborted, "XHR"), { once: true });
        }
        return send0.apply(this, arguments);
      };
      // Everything else the page loads (its document, scripts, styles,
      // pictures), as it finishes: the browser's own timeline, which has a
      // status where WebKit keeps one.
      const kinds = { script: "Script", link: "Stylesheet", css: "Stylesheet", img: "Image", image: "Image", video: "Media", audio: "Media" };
      try {
        const observer = new PerformanceObserver((list) => {
          for (const e of list.getEntries()) {
            if (e.initiatorType === "fetch" || e.initiatorType === "xmlhttprequest") continue;
            const type = e.entryType === "navigation" ? "Document" : kinds[e.initiatorType] || "Other";
            const id = begin(e.name, "GET", type);
            if (e.responseStatus) answered(id, e.name, e.responseStatus, "", "", type);
          }
        });
        for (const type of ["navigation", "resource"]) observer.observe({ type, buffered: true });
      } catch (e) {}
    }
    """

    // MARK: - Page

    private static func frame(of web: WKWebView, tab: Tab) -> [String: Any] {
        let url = web.url
        let origin = url.flatMap { u in u.scheme.map { s in "\(s)://\(u.host() ?? "")" + (u.port.map { ":\($0)" } ?? "") } } ?? "null"
        // A new page, a new loader, as Chrome tells a screenshot taken across
        // a navigation from one that wasn't.
        let loader = web.backForwardList.currentItem.map { String(UInt(bitPattern: ObjectIdentifier($0).hashValue)) } ?? "0"
        return ["id": tab.id.uuidString, "loaderId": loader, "url": url?.absoluteString ?? "about:blank",
                "securityOrigin": origin, "mimeType": "text/html", "domainAndRegistry": ""]
    }

    private static func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }

    /// Chrome's size: device pixels, the clip's scale on top.
    private static func screenshot(_ web: WKWebView, _ params: [String: Any]) async throws -> [String: Any] {
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = true
        let zoom = web.pageZoom
        var width = web.bounds.width
        if let clip = params["clip"] as? [String: Any], let x = number(clip["x"]), let y = number(clip["y"]),
           let w = number(clip["width"]), let h = number(clip["height"]), w > 0, h > 0 {
            config.rect = CGRect(x: x * zoom, y: y * zoom, width: w * zoom, height: h * zoom)
            width = w * zoom * (number(clip["scale"]) ?? 1)
        }
        // In points: the image is that many times the screen's scale wide.
        config.snapshotWidth = NSNumber(value: Double(width))
        let image = try await web.takeSnapshot(configuration: config)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw Failed("Unable to capture screenshot") }
        let rep = NSBitmapImageRep(cgImage: cg)
        let jpeg = (params["format"] as? String ?? "png") != "png"
        let quality = (number(params["quality"]) ?? 80) / 100
        guard let data = jpeg ? rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
                              : rep.representation(using: .png, properties: [:]) else { throw Failed("Unable to capture screenshot") }
        return ["data": data.base64EncodedString()]
    }

    // MARK: - Runtime.evaluate

    /// The value as Chrome gives it with returnByValue: its type, and the
    /// value as JSON makes it.
    private static let pack = """
    const __pack = (v) => { const t = typeof v; if (v === undefined) return { t };
      try { return { t, v: JSON.parse(JSON.stringify(v) ?? "null") }; } catch (e) { return { t, v: String(v) }; } };
    """

    /// Claude in Chrome wraps what it runs as `<checks>_<id>:{<code>;break _<id>}`
    /// to keep the value of the code's last statement; split, the code alone
    /// can be tried as one expression.
    nonisolated static func split(_ expression: String) -> (prefix: String, code: String) {
        guard let regex = try? Regex(#"^([\s\S]*?)(_[0-9a-f]{32}):\{([\s\S]*);break \2\}$"#),
              let match = try? regex.wholeMatch(in: expression),
              let prefix = match.output[1].substring, let code = match.output[3].substring else { return ("", expression) }
        return (String(prefix), String(code))
    }

    private static func parses(_ web: WKWebView, _ body: String) async -> Bool {
        (try? await web.callAsyncJavaScript("return 0;\n" + body, contentWorld: .page)) != nil
    }

    /// Where the code's statements may end, at its top level: after a `;` or
    /// a line break outside brackets, strings and comments. A guess (regular
    /// expressions and template literals' `${}` are read as plain text):
    /// each place is tried by WebKit's own parser before anything runs.
    nonisolated static func ends(_ code: String) -> [String.Index] {
        var found: [String.Index] = []
        var depth = 0
        var quote: Character? = nil
        var i = code.startIndex
        while i < code.endIndex {
            let c = code[i]
            let next = code.index(after: i)
            if let q = quote {
                if c == "\\" { i = next < code.endIndex ? code.index(after: next) : next; continue }
                if c == q { quote = nil }
            } else if c == "/", next < code.endIndex, code[next] == "/" {
                i = code[next...].firstIndex(of: "\n") ?? code.endIndex
                continue
            } else if c == "/", next < code.endIndex, code[next] == "*" {
                i = code[code.index(after: next)...].range(of: "*/")?.upperBound ?? code.endIndex
                continue
            } else if c == "\"" || c == "'" || c == "`" {
                quote = c
            } else if "([{".contains(c) {
                depth += 1
            } else if ")]}".contains(c) {
                depth = max(0, depth - 1)
            } else if depth == 0, c == ";" || c == "\n" {
                found.append(next)
            }
            i = next
        }
        return found
    }

    /// Chrome runs it as a console does: the last statement's value, top-level
    /// await, no Content Security Policy. WebKit's script runs outside the
    /// policy but as a function body, which has no last value. So, in order:
    /// - one expression (await or not): returned;
    /// - statements: the longest last part that is one expression is
    ///   returned, the rest run before it;
    /// - else, without await: eval, which keeps the last value; under a
    ///   policy that refuses eval, run as a body;
    /// - else run as an async body.
    /// shortcut: the last two give undefined unless the code says `return`;
    /// rare enough once the split above is tried.
    private static func evaluate(_ web: WKWebView, _ params: [String: Any]) async throws -> [String: Any] {
        let expression = params["expression"] as? String ?? ""
        var (prefix, code) = split(expression)
        // Claude in Chrome sends the code as a block, `{<code>\n}`: opened,
        // its last expression can be found.
        if code.hasPrefix("{"), code.hasSuffix("\n}") {
            let inner = String(code.dropFirst().dropLast(2))
            if await parses(web, "(async () => {\n\(inner)\n});") { code = inner }
        }
        var run: String? = nil
        if await parses(web, "(async () => (\n\(code)\n));") {
            run = "\(prefix)\nlet __v = (\n\(code)\n);"
        } else {
            for end in ends(code).suffix(8) {
                let head = String(code[..<end]), tail = String(code[end...])
                guard !tail.trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ";"))).isEmpty,
                      await parses(web, "(async () => (\n\(tail)\n));"),
                      await parses(web, "(async () => {\n\(head)\nreturn (\n\(tail)\n);\n});") else { continue }
                run = "let __v = await (async () => {\n\(prefix)\n\(head)\nreturn (\n\(tail)\n);\n})();"
                break
            }
        }
        if run == nil, await parses(web, "(function () {\n\(code)\n});") {
            run = """
            let __v;
            try { __v = (0, eval)(__e); }
            catch (__x) {
              // Refused by the page's policy, or a `return` at the top, which
              // only a function takes (it parsed as one, above): as a body.
              if (!(__x instanceof EvalError || (__x instanceof SyntaxError && /^Return statements/.test(__x.message)))) throw __x;
              __v = (() => {\n\(prefix)\n\(code)\n})();
            }
            """
        }
        if run == nil { run = "let __v = await (async () => {\n\(prefix)\n\(code)\n})();" }
        let body = """
        \(pack)
        try {
        \(run ?? "")
        if (__w && __v && typeof __v.then === "function") __v = await __v;
        return __pack(__v);
        } catch (e) {
          return { x: true, t: typeof e, v: (e !== null && typeof e === "object") ? undefined : e,
                   d: String(e && e.stack ? (String(e) + "\\n" + e.stack) : e) };
        }
        """
        let answer = try await web.callAsyncJavaScript(body, arguments: ["__e": expression, "__w": params["awaitPromise"] as? Bool ?? false],
                                                       contentWorld: .page) as? [String: Any] ?? [:]
        let type = answer["t"] as? String ?? "undefined"
        if answer["x"] as? Bool == true {
            var exception: [String: Any] = ["type": type, "description": answer["d"] as? String ?? ""]
            if type == "object" { exception["subtype"] = "error"; exception["className"] = "Error" }
            if let value = answer["v"], !(value is NSNull) { exception["value"] = value }
            return ["result": exception,
                    "exceptionDetails": ["exceptionId": 1, "text": "Uncaught", "lineNumber": 0, "columnNumber": 0, "exception": exception]]
        }
        var result: [String: Any] = ["type": type]
        if let value = answer["v"] { result["value"] = value }
        if type == "object", answer["v"] is NSNull { result["subtype"] = "null" }
        return ["result": result]
    }

    // MARK: - Input

    /// Chrome's modifier bits: Alt 1, Ctrl 2, Meta 4, Shift 8.
    private static func flags(_ value: Any?) -> NSEvent.ModifierFlags {
        let bits = (value as? NSNumber)?.intValue ?? 0
        var flags: NSEvent.ModifierFlags = []
        if bits & 1 != 0 { flags.insert(.option) }
        if bits & 2 != 0 { flags.insert(.control) }
        if bits & 4 != 0 { flags.insert(.command) }
        if bits & 8 != 0 { flags.insert(.shift) }
        return flags
    }

    /// Keys go to the page only from the window's first responder.
    private static func focus(_ web: WKWebView) throws -> NSWindow {
        guard let window = web.window else { throw Failed("The tab isn't on screen") }
        if let responder = window.firstResponder as? NSView, responder === web || responder.isDescendant(of: web) {} else {
            window.makeFirstResponder(web)
        }
        return window
    }

    private static func mouse(_ web: WKWebView, _ p: [String: Any]) async throws {
        let window = try focus(web)
        let zoom = web.pageZoom
        let x = (number(p["x"]) ?? 0) * zoom, y = (number(p["y"]) ?? 0) * zoom
        let point = web.convert(NSPoint(x: x, y: web.isFlipped ? y : web.bounds.height - y), to: nil)
        let modifiers = flags(p["modifiers"])
        let kind = p["type"] as? String ?? ""
        let button = p["button"] as? String ?? "none"

        if kind == "mouseWheel" {
            let screen = window.convertPoint(toScreen: point)
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                   wheel1: Int32(-(number(p["deltaY"]) ?? 0)), wheel2: Int32(-(number(p["deltaX"]) ?? 0)), wheel3: 0)
            else { throw Failed("Could not make the scroll") }
            cg.location = CGPoint(x: screen.x, y: top - screen.y)
            cg.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.windowNumber))
            cg.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.windowNumber))
            cg.flags = CGEventFlags(rawValue: UInt64(modifiers.rawValue))
            guard let event = NSEvent(cgEvent: cg) else { throw Failed("Could not make the scroll") }
            web.scrollWheel(with: event)
            return
        }

        let held = ((p["buttons"] as? NSNumber)?.intValue ?? 0) != 0
        let type: NSEvent.EventType
        switch (kind, button) {
        case ("mousePressed", "right"): type = .rightMouseDown
        case ("mouseReleased", "right"): type = .rightMouseUp
        case ("mousePressed", "middle"): type = .otherMouseDown
        case ("mouseReleased", "middle"): type = .otherMouseUp
        case ("mousePressed", _): type = .leftMouseDown
        case ("mouseReleased", _): type = .leftMouseUp
        case ("mouseMoved", _): type = held ? .leftMouseDragged : .mouseMoved
        default: throw Failed("{\"code\":-32602,\"message\":\"Invalid parameters\",\"data\":\"Failed to deserialize params.type\"}")
        }
        let down = type == .leftMouseDown || type == .otherMouseDown || type == .rightMouseDown || type == .leftMouseDragged
        guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers,
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: (p["clickCount"] as? NSNumber)?.intValue ?? (down ? 1 : 0),
                                             pressure: down ? 1 : 0) else { throw Failed("Could not make the click") }
        switch type {
        case .rightMouseDown:
            (web as? PageView)?.quietMenu = Date()
            web.rightMouseDown(with: event)
        case .rightMouseUp: web.rightMouseUp(with: event)
        case .leftMouseDown: web.mouseDown(with: event)
        case .leftMouseUp: web.mouseUp(with: event)
        case .otherMouseDown: web.otherMouseDown(with: event)
        case .otherMouseUp: web.otherMouseUp(with: event)
        case .leftMouseDragged: web.mouseDragged(with: event)
        default: web.mouseMoved(with: event)
        }
        // WebKit places the pointer where the Mac's own is, not where a
        // made-up move says, in any window, key and on screen or not: the
        // page hears no move of this one, and the next real look at the
        // pointer takes back any :hover it gave. So the page's own hover
        // events, so its menus open; CSS :hover can't follow without moving
        // your pointer.
        if type == .mouseMoved {
            let script = """
            const el = document.elementFromPoint(__x, __y), key = Symbol.for("search.debugger.hover");
            const last = window[key]?.deref(); if (el === last) return;
            const o = { bubbles: true, cancelable: true, composed: true, clientX: __x, clientY: __y, view: window };
            const chain = (n) => { const a = []; for (; n; n = n.parentElement) a.push(n); return a; };
            const left = chain(last), entered = chain(el);
            const fire = (n, type, extra) => n.dispatchEvent(new (type.startsWith("pointer") ? PointerEvent : MouseEvent)(type, { ...o, ...extra }));
            if (last) {
              fire(last, "pointerout", { relatedTarget: el }); fire(last, "mouseout", { relatedTarget: el });
              for (const n of left) if (!entered.includes(n)) { fire(n, "pointerleave", { bubbles: false, relatedTarget: el }); fire(n, "mouseleave", { bubbles: false, relatedTarget: el }); }
            }
            if (el) {
              fire(el, "pointerover", { relatedTarget: last }); fire(el, "mouseover", { relatedTarget: last });
              for (const n of entered.reverse()) if (!left.includes(n)) { fire(n, "pointerenter", { bubbles: false, relatedTarget: last }); fire(n, "mouseenter", { bubbles: false, relatedTarget: last }); }
              fire(el, "pointermove", {}); fire(el, "mousemove", {});
            }
            window[key] = el ? new WeakRef(el) : undefined;
            """
            _ = try? await web.callAsyncJavaScript(script, arguments: ["__x": x / zoom, "__y": y / zoom], contentWorld: .page)
        }
    }

    /// The Mac's key code and what the key types, for the keys that type no
    /// letter, by DOM name.
    private static let specials: [String: (UInt16, String)] = [
        "Enter": (36, "\r"), "Tab": (48, "\t"), "Backspace": (51, "\u{7F}"), "Escape": (53, "\u{1B}"), " ": (49, " "),
        "Delete": (117, "\u{F728}"), "ArrowLeft": (123, "\u{F702}"), "ArrowRight": (124, "\u{F703}"),
        "ArrowDown": (125, "\u{F701}"), "ArrowUp": (126, "\u{F700}"), "Home": (115, "\u{F729}"), "End": (119, "\u{F72B}"),
        "PageUp": (116, "\u{F72C}"), "PageDown": (121, "\u{F72D}"),
    ]
    /// US layout: the character a key types unshifted, by Mac key code.
    private static let layout: [Character: UInt16] = {
        let row = Array("asdfhgzxcv\u{0}bqweryt123465=97-80]ou[ip\u{0}lj'k;\\,/nm.\u{0}\u{0}`")
        var map: [Character: UInt16] = [:]
        for (i, c) in row.enumerated() where c != "\u{0}" { map[c] = UInt16(i) }
        return map
    }()

    private static func key(_ web: WKWebView, _ p: [String: Any]) throws {
        let kind = p["type"] as? String ?? "keyDown"
        let text = p["text"] as? String ?? ""
        if kind == "char" { try insert(web, text); return }
        let window = try focus(web)
        let name = p["key"] as? String ?? ""
        let special = specials[name]
        let typed = !text.isEmpty ? text : special?.1 ?? (name.count == 1 ? name : "")
        let bare = (p["unmodifiedText"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? typed
        let code = special?.0 ?? name.lowercased().first.flatMap { layout[$0] } ?? 0
        let modifiers = flags(p["modifiers"])
        guard let event = NSEvent.keyEvent(with: kind == "keyUp" ? .keyUp : .keyDown, location: .zero, modifierFlags: modifiers,
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, characters: typed, charactersIgnoringModifiers: bare.lowercased(),
                                           isARepeat: p["autoRepeat"] as? Bool ?? false, keyCode: code) else { throw Failed("Could not make the key") }
        if kind == "keyUp" { web.keyUp(with: event); return }
        if modifiers.contains(.command) { _ = web.performKeyEquivalent(with: event) } else { web.keyDown(with: event) }
        // Chrome's editing commands (selectAll, copy, paste…), which a key
        // made up by an extension doesn't trigger by itself on a Mac.
        for command in p["commands"] as? [String] ?? [] {
            let selector = NSSelectorFromString(command + ":")
            if web.responds(to: selector) { web.perform(selector, with: nil) }
        }
    }

    private static func insert(_ web: WKWebView, _ text: String) throws {
        guard !text.isEmpty else { return }
        _ = try focus(web)
        web.insertText(text)
    }
}

