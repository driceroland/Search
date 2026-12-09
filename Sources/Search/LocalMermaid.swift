import AppKit
import ImageIO
import WebKit

/// Only these plain-text statements reach the bundled engine. In particular,
/// a note cannot configure Mermaid, supply CSS/HTML, link, or load an icon.
enum LocalMermaid {
    static let maxBlocks = 8

    enum Output {
        case picture(png: Data, width: Int, pixels: Int)
        case invalid
    }

    // Swift String equality folds canonically equivalent Unicode spellings.
    // Key the bounded fence bytes so the pixels always match the current source.
    typealias Results = [Data: Output]

    private static let id = #"[A-Za-z][A-Za-z0-9_]{0,39}"#
    private static let label = #"[\p{L}\p{N}][\p{L}\p{M}\p{N} ?,._'-]{0,79}"#
    private static let node = "\(id)(?:\\[\(label)\\]|\\{\(label)\\}|\\(\(label)\\))?"
    private static func rule(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: "\\A(?:\(pattern))\\z")
    }
    private static let flow = rule("(?:\(node)(?: *(?:-->|---)(?:\\|\(label)\\|)? *\(node)){0,8}|subgraph \(id)|end);?")
    private static let sequence = rule("\(id) *(?:->>|-->>|->|-->) *\(id): *\(label)|(?:participant|actor) \(id)(?: as \(label))?|(?:activate|deactivate) \(id)")
    private static let pieHeader = rule("pie(?: showData)?(?: title \(label))?")
    private static let pie = rule("title \(label)|\"\(label)\" *: *[0-9]{1,7}(?:\\.[0-9]{1,4})?")

    static func admits(_ text: String) -> Bool {
        guard (1...8192).contains(text.utf8.count) else { return false }
        let spaces = CharacterSet(charactersIn: " ")
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: spaces) }.filter { !$0.isEmpty }
        guard (2...65).contains(lines.count) else { return false }
        let grammar: NSRegularExpression
        switch lines[0] {
        case "graph LR", "graph RL", "graph TB", "graph TD", "graph BT",
             "flowchart LR", "flowchart RL", "flowchart TB", "flowchart TD", "flowchart BT": grammar = flow
        case "sequenceDiagram": grammar = sequence
        default:
            let header = lines[0]
            guard pieHeader.firstMatch(in: header, range: NSRange(header.startIndex..., in: header)) != nil else { return false }
            grammar = pie
        }
        return lines.dropFirst().allSatisfy {
            $0.utf8.count <= 256 && grammar.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil
        }
    }

    // Foundation inflates the signed app resource off the UI thread, only
    // after the parser has seen a supported fence.
    static func engine() async throws -> String {
        // build.sh ships plain resources in Contents/Resources; SwiftPM
        // supplies a resource bundle when running the executable or tests.
        let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
        guard let url = bundle.url(forResource: "mermaid.tiny", withExtension: "lzfse", subdirectory: "Mermaid"),
              let packed = NSData(contentsOf: url),
              let source = String(data: try packed.decompressed(using: .lzfse) as Data, encoding: .utf8)
        else { throw CocoaError(.fileReadCorruptFile) }
        return source
    }
}

/// A short-lived, offscreen WebKit document. Only host code runs, in a
/// separate content world. No scheme handler, file base, script bridge, or
/// document-provided markup is installed. Only native snapshots leave it.
@MainActor
final class LocalMermaidWorker: NSObject, WKNavigationDelegate {
    private let loadEngine: @Sendable () async throws -> String
    private let timeLimit: Duration
    private let world = WKContentWorld.world(name: "Search.LocalMermaid")
    private var view: WKWebView?
    private var window: NSWindow?
    private var navigation: WKNavigation?
    private var bootstrap = true
    private var work: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var pending: [String] = []
    private var outputs: LocalMermaid.Results = [:]
    private var completion: CheckedContinuation<LocalMermaid.Results, Never>?

    init(timeLimit: Duration = .seconds(5), loadEngine: @escaping @Sendable () async throws -> String = { try await LocalMermaid.engine() }) {
        self.timeLimit = timeLimit
        self.loadEngine = loadEngine
    }

    func render(_ sources: [String]) async -> LocalMermaid.Results {
        await withTaskCancellationHandler {
            pending = sources.prefix(LocalMermaid.maxBlocks).filter(LocalMermaid.admits)
            guard !Task.isCancelled, !pending.isEmpty else { return [:] }
            return await withCheckedContinuation { continuation in
                completion = continuation
                deadline = Task { [weak self, timeLimit] in
                    try? await Task.sleep(for: timeLimit)
                    if !Task.isCancelled { self?.stop() }
                }
                work = Task {
                    guard let script = try? await loadEngine(), !Task.isCancelled else { stop(); return }
                    start(script)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.stop() }
        }
    }

    func stop() {
        work?.cancel()
        deadline?.cancel()
        view?.navigationDelegate = nil
        view?.stopLoading()
        window?.contentView = nil
        view = nil
        window = nil
        pending.removeAll()
        completion?.resume(returning: outputs)
        completion = nil
        outputs.removeAll()
    }

    private func start(_ script: String) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
                                                                 forMainFrameOnly: true, in: world))
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768), configuration: config)
        self.view = view
        view.navigationDelegate = self
        window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window?.contentView = view
        navigation = view.loadHTMLString("""
            <!doctype html><meta charset=utf-8><meta http-equiv="Content-Security-Policy"
            content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
            <meta http-equiv=x-dns-prefetch-control content=off><style>
            body {margin:0;background:white;color:#222;font:16px system-ui}
            #out {display:inline-block;padding:4px} svg {display:block}
            </style><div id=out></div>
            """, baseURL: nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let allow = bootstrap && action.targetFrame?.isMainFrame == true && action.request.url?.absoluteString == "about:blank"
        if allow { bootstrap = false }
        decisionHandler(allow ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard self.navigation === navigation else { return }
        drawNext()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { stop() }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { stop() }

    private func drawNext() {
        guard let view, !pending.isEmpty else { stop(); return }
        let source = pending.removeFirst()
        let key = Data(source.utf8)
        // Never interpolate source into program text. The SVG is confined to
        // the worker; the receiving page gets neither SVG nor error HTML.
        view.callAsyncJavaScript("""
            const out = document.getElementById("out");
            out.replaceChildren();
            mermaid.initialize({startOnLoad:false, securityLevel:"strict", suppressErrorRendering:true,
                htmlLabels:false, maxEdges:64, maxTextSize:8192});
            let svg;
            try {
                ({svg} = await mermaid.render("diagram", source));
            } catch {
                return null;
            }
            if (svg.length > 524288) return null;
            const root = new DOMParser().parseFromString(svg,"image/svg+xml").documentElement;
            if (root.localName !== "svg" || root.querySelector("parsererror,script,foreignObject,image,a,iframe,animate,set")
                || root.querySelectorAll("*").length > 4096) return null;
            const picture = out.appendChild(document.importNode(root,true));
            const box = picture.viewBox.baseVal;
            if (!(box.width > 0 && box.height > 0 && box.width <= 4096 && box.height <= 4096)) return null;
            const scale = Math.min(1,1016/box.width,760/box.height);
            picture.style.maxWidth = "none";
            picture.style.width = Math.ceil(scale*box.width)+"px";
            picture.style.height = Math.ceil(scale*box.height)+"px";
            const rect = out.getBoundingClientRect();
            return [Math.ceil(rect.width),Math.ceil(rect.height)];
            """, arguments: ["source": source], in: nil, in: world) { [weak self] result in
            guard let self, let view = self.view else { return }
            // A lost WebKit evaluation isn't a verdict on this fence's text.
            // Leave it uncached so the next preview update can retry it.
            guard case .success(let value) = result else { self.drawNext(); return }
            guard let size = value as? [Int], size.count == 2,
                  (1...1024).contains(size[0]), (1...768).contains(size[1]) else {
                self.outputs[key] = .invalid
                self.drawNext()
                return
            }
            let capture = WKSnapshotConfiguration()
            capture.rect = CGRect(x: 0, y: 0, width: size[0], height: size[1])
            view.takeSnapshot(with: capture) { [weak self] image, _ in
                guard let self, self.view != nil else { return }
                if let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    self.work = Task {
                        let output = await Self.encode(cg, width: size[0])
                        guard !Task.isCancelled else { return }
                        self.outputs[key] = output
                        self.drawNext()
                    }
                } else { self.drawNext() }
            }
        }
    }

    private nonisolated static func encode(_ image: CGImage, width: Int) async -> LocalMermaid.Output? {
        guard image.width <= 2048, image.height <= 1536,
              let sample = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64,
                                     space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let bytes = sample.data else { return nil }
        // A snapshot of an unpainted backing surface isn't a successful
        // render. Keep the source visible if WebKit handed back blank pixels.
        let bounds = CGRect(x: 0, y: 0, width: 64, height: 64)
        sample.setFillColor(gray: 1, alpha: 1)
        sample.fill(bounds)
        sample.draw(image, in: bounds)
        let gray = UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: 4096)
        guard gray.contains(where: { $0 < 225 }), gray.contains(where: { $0 > 245 }) else { return nil }
        let png = NSMutableData()
        guard let sink = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(sink, image, nil)
        guard CGImageDestinationFinalize(sink), png.length <= 1024 * 1024 else { return nil }
        return .picture(png: png as Data, width: width, pixels: image.width * image.height)
    }
}
