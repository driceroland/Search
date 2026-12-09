import Darwin
import ImageIO
import SwiftUI
import WebKit

/// A local preview has its own document origin, data store, and navigation
/// policy. WebKit receives rendered bytes; it never receives a file URL.
struct LocalMarkdownPreview: NSViewRepresentable {
    var draft: MarkdownDocument.Draft
    var url: URL
    var fullWidth: Bool
    var openLink: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeWebView()
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.update(self, view: view)
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.cancel()
        view.stopLoading()
        view.navigationDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKURLSchemeHandler {
        private var previous: LocalMarkdownPreview?
        private var render: Task<Void, Never>?
        private let renderer = LocalPreviewRenderer()
        private(set) var diagramWorker: LocalMermaidWorker?
        private var diagrams: LocalMermaid.Results = [:]
        private var displayedFile: URL?
        private var restoreScroll: (navigation: WKNavigation, offset: Double)?
        private(set) var document: LocalPreviewDocument?

        func makeWebView() -> WKWebView {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            config.defaultWebpagePreferences.allowsContentJavaScript = false
            config.preferences.javaScriptCanOpenWindowsAutomatically = false
            config.setURLSchemeHandler(self, forURLScheme: LocalPreviewDocument.scheme)
            let view = WKWebView(frame: .zero, configuration: config)
            view.allowsLinkPreview = false
            view.navigationDelegate = self
            return view
        }

        func update(_ preview: LocalMarkdownPreview, view: WKWebView) {
            let initial = previous == nil
            let unchanged = previous?.url == preview.url && previous?.fullWidth == preview.fullWidth
                && previous?.draft === preview.draft
            previous = preview
            guard !unchanged else { return }
            render?.cancel()
            diagramWorker?.stop()
            diagramWorker = nil
            if displayedFile != preview.url { diagrams.removeAll() }
            render = Task { [renderer, diagrams, weak self, weak view] in
                if !initial { try? await Task.sleep(for: .milliseconds(140)) }
                guard !Task.isCancelled,
                      let page = await renderer.render(text: preview.draft.text, url: preview.url, fullWidth: preview.fullWidth, cached: diagrams),
                      !Task.isCancelled, let self, let view else { return }
                await self.show(page, file: preview.url, in: view)
                guard !Task.isCancelled else { return }
                var seen = Set<Data>()
                let needed = page.diagrams.filter { source in
                    let key = Data(source.utf8)
                    return seen.insert(key).inserted && diagrams[key] == nil
                }
                self.diagrams = diagrams.filter { seen.contains($0.key) }
                guard !needed.isEmpty else { return }
                let worker = LocalMermaidWorker()
                self.diagramWorker = worker
                let results = await worker.render(needed)
                guard !Task.isCancelled else { return }
                self.diagramWorker = nil
                self.diagrams.merge(results) { _, new in new }
                guard !results.isEmpty, let enhanced = await renderer.enhance(page, with: results),
                      !Task.isCancelled else { return }
                await self.show(enhanced, file: preview.url, in: view)
            }
        }

        private func show(_ page: LocalPreviewDocument, file: URL, in view: WKWebView) async {
            var offset = 0.0
            if displayedFile == file {
                // Host-only scroll bookkeeping; no document script or message bridge.
                if let restoreScroll { offset = restoreScroll.offset }
                else {
                    let position = try? await view.callAsyncJavaScript("return window.scrollY", arguments: [:],
                                                                         in: nil, contentWorld: .defaultClient)
                    offset = position as? Double ?? 0
                }
            }
            guard !Task.isCancelled else { return }
            document = page
            displayedFile = file
            restoreScroll = nil
            if let nav = view.load(URLRequest(url: page.url)), offset > 0 {
                restoreScroll = (nav, offset)
            }
        }

        func cancel() {
            render?.cancel()
            render = nil
            diagramWorker?.stop()
            diagramWorker = nil
            diagrams.removeAll()
            document = nil
            previous = nil
            restoreScroll = nil
            displayedFile = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let restoreScroll, restoreScroll.navigation === navigation else { return }
            self.restoreScroll = nil
            webView.callAsyncJavaScript("window.scrollTo(0, offset)", arguments: ["offset": restoreScroll.offset],
                                        in: nil, in: .defaultClient, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url, let document else { decisionHandler(.cancel); return }
            if action.targetFrame?.isMainFrame == true,
               (action.navigationType == .other && url == document.url ||
                action.navigationType == .linkActivated && document.isAnchor(url)) {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame,
               ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                previous?.openLink(url)
            }
        }

        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
            guard let url = task.request.url, let resource = document?.resource(at: url) else {
                task.didFailWithError(URLError(.resourceUnavailable))
                return
            }
            task.didReceive(URLResponse(url: url, mimeType: resource.mime, expectedContentLength: resource.data.count,
                                        textEncodingName: resource.mime == "text/html" ? "utf-8" : nil))
            task.didReceive(resource.data)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
            // Delivery is synchronous from an immutable in-memory snapshot.
        }
    }
}

/// A parser that's inside an OS read or regex cannot always stop immediately.
/// Keep at most one such parse running for this view, even while typing.
private actor LocalPreviewRenderer {
    func render(text: String, url: URL, fullWidth: Bool, cached: LocalMermaid.Results) -> LocalPreviewDocument? {
        guard !Task.isCancelled else { return nil }
        var page = LocalPreviewDocument.render(text: text, url: url, fullWidth: fullWidth)
        page.apply(cached)
        return page
    }

    func enhance(_ document: LocalPreviewDocument, with results: LocalMermaid.Results) -> LocalPreviewDocument? {
        guard !Task.isCancelled else { return nil }
        var page = document
        page.apply(results)
        // A distinct navigation, still inside the same immutable resource origin.
        page.url = page.url.deletingLastPathComponent().appendingPathComponent("rendered")
        return page
    }
}

struct LocalPreviewDocument {
    static let scheme = "search-md-preview"
    fileprivate(set) var url: URL
    fileprivate(set) var html: String
    fileprivate var images: [URL: Resource]
    let diagrams: [String]
    fileprivate var remainingBytes: Int
    fileprivate var remainingPixels: Int

    struct Resource {
        let mime: String
        let data: Data
    }

    func isAnchor(_ candidate: URL) -> Bool {
        guard var parts = URLComponents(url: candidate, resolvingAgainstBaseURL: false), parts.fragment != nil else { return false }
        parts.fragment = nil
        return parts.url == url
    }

    func resource(at candidate: URL) -> Resource? {
        if candidate == url || isAnchor(candidate) { return Resource(mime: "text/html", data: Data(html.utf8)) }
        return images[candidate]
    }

    static func render(text: String, url: URL, fullWidth: Bool) -> Self {
        let pageURL = URL(string: "\(scheme)://\(UUID().uuidString.lowercased())/document")!
        let assets = LocalRasterAssets(document: url, origin: pageURL)
        var diagrams = [String]()
        var fenceCount = 0
        let page: Markdown.Page
        if fitsPreview(text) {
            // TextKit drafts can be backed by a fragmented NSString. Convert
            // once for the parser, after debounce, size checks and cancellation.
            var source = text
            source.makeContiguousUTF8()
            page = Markdown.page(source, base: nil, local: .init(image: assets.image, code: { language, source in
                guard language?.lowercased() == "mermaid" else { return code(language: language, text: source) }
                fenceCount += 1
                let block = "<pre><code>\(Markdown.escape(source))</code></pre>"
                guard fenceCount <= LocalMermaid.maxBlocks, LocalMermaid.admits(source) else {
                    return "<figure><figcaption>Mermaid diagram source · outside preview support</figcaption>\(block)</figure>"
                }
                let index = diagrams.count
                diagrams.append(source)
                return "<figure data-mermaid=\"\(index)\"><figcaption>Mermaid diagram source</figcaption>\(block)</figure>"
            }))
        } else {
            page = Markdown.Page(title: "Preview paused", html: "<p>The preview limit is 5 MiB or 50,000 lines. Your source is available in Edit.</p>")
        }
        let title = page.title.map { "<h1>\(Markdown.escape($0))</h1>" } ?? ""
        let html = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(scheme):; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
        <meta name="color-scheme" content="light dark"><meta http-equiv="x-dns-prefetch-control" content="off">
        <style>
        :root { color-scheme: light dark; --line: color-mix(in srgb, CanvasText 20%, transparent);
          --panel: color-mix(in srgb, CanvasText 5%, Canvas); }
        body { margin: 0; padding: 1.5em clamp(16px, 3vw, 32px) 5em;
          font: 16px/1.55 -apple-system, sans-serif; overflow-wrap: anywhere; }
        main { margin-inline: auto; max-inline-size: \(fullWidth ? "none" : "708px"); }
        h1,h2,h3,h4,h5,h6 { line-height: 1.24; margin: 1.5em 0 .5em; } main > :first-child { margin-top: 0; }
        a { color: LinkText; } img { max-width: 100%; height: auto; }
        blockquote { margin-inline: 0; border-inline-start: 3px solid var(--line); padding-inline-start: 1em; }
        code { font: .9em ui-monospace, monospace; background: var(--panel); padding: .12em .28em; border-radius: 3px; }
        pre { padding: .85em 1em; background: var(--panel); border-radius: 6px; overflow: auto; }
        pre code { padding: 0; background: none; line-height: 1.5; }
        figure { margin: 1em 0; } figcaption { font-size: .85em; font-weight: 600; }
        figure summary { font-size: .85em; cursor: pointer; }
        @media(prefers-color-scheme: dark) { img.mermaid { filter: invert(1) hue-rotate(180deg); } }
        .office-wide { overflow-x: auto; } table { border-collapse: collapse; }
        td,th { border: 1px solid var(--line); padding: .35em .7em; } th { background: var(--panel); }
        li:has(> input[type=checkbox]:first-child) { list-style: none; } ul,ol { padding-inline-start: 1.8em; }
        .keyword { color: #7334a2; } @media(prefers-color-scheme: dark) { .keyword { color: #d0a4ef; } }
        </style></head><body><main>\(title)\(page.html)</main></body></html>
        """
        return Self(url: pageURL, html: html, images: assets.images, diagrams: diagrams,
                    remainingBytes: assets.remainingBytes, remainingPixels: assets.remainingPixels)
    }

    /// Replace only parser-authored figure slots. Raw source is already
    /// escaped; neither Mermaid output nor parse diagnostics become HTML.
    fileprivate mutating func apply(_ results: LocalMermaid.Results) {
        guard !results.isEmpty else { return }
        for (index, source) in diagrams.enumerated() {
            guard !Task.isCancelled, let result = results[Data(source.utf8)],
                  let start = html.range(of: "<figure data-mermaid=\"\(index)\">"),
                  let end = html.range(of: "</figure>", range: start.upperBound..<html.endIndex) else { continue }
            let block = "<pre><code>\(Markdown.escape(source))</code></pre>"
            let body: String
            switch result {
            case .invalid:
                body = "<figcaption>Couldn’t render Mermaid diagram</figcaption>\(block)"
            case let .picture(png, width, pixels):
                guard png.count <= remainingBytes, pixels <= remainingPixels else { continue }
                remainingBytes -= png.count
                remainingPixels -= pixels
                let address = url.deletingLastPathComponent().appendingPathComponent("diagram-\(index)")
                images[address] = Resource(mime: "image/png", data: png)
                body = """
                    <img class="mermaid" src="\(address.absoluteString)" width="\(width)" alt="Mermaid diagram" aria-describedby="mermaid:source:\(index)">
                    <details><summary>Mermaid diagram source</summary><div id="mermaid:source:\(index)">\(block)</div></details>
                    """
            }
            html.replaceSubrange(start.lowerBound..<end.upperBound, with: "<figure>\(body)</figure>")
        }
    }

    /// A paste can exceed the file-open limit. Count lines before the parser
    /// allocates blocks for them, and don't truncate what the editor keeps.
    private static func fitsPreview(_ text: String) -> Bool {
        let bytes = text.utf8
        guard bytes.count <= LocalText.largest else { return false }
        guard bytes.count >= 50_000 else { return true }
        var lines = 1
        var previous: UInt8 = 0
        for byte in bytes {
            if byte == 13 || (byte == 10 && previous != 13) {
                lines += 1
                if lines > 50_000 { return false }
            }
            previous = byte
        }
        return true
    }

    private static let keywords = try! NSRegularExpression(pattern:
        #"\b(?:actor|async|await|break|case|class|const|def|else|enum|false|for|func|function|if|import|in|let|nil|null|return|struct|switch|true|var|while)\b"#)

    private static func code(language: String?, text: String) -> String {
        let escaped = Markdown.escape(text)
        switch language?.lowercased() {
        case "swift", "javascript", "js", "typescript", "ts", "python", "py", "json":
            guard escaped.utf8.count <= 128 * 1024 else { return "<pre><code>\(escaped)</code></pre>" }
            let colored = keywords.stringByReplacingMatches(in: escaped, range: NSRange(escaped.startIndex..., in: escaped),
                                                             withTemplate: "<span class=\"keyword\">$0</span>")
            return "<pre><code>\(colored)</code></pre>"
        default:
            return "<pre><code>\(escaped)</code></pre>"
        }
    }
}

enum LocalAssetScope {
    /// Compare the already-open directory to the volume's mount point and to
    /// broad folders by device and inode. Case variants and APFS firmlink
    /// spellings must grant exactly the same access as their ordinary names.
    static func allowsSubdirectories(fd: Int32, folder: URL,
                                     home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let path = folder.path.lowercased()
        guard !["/", "/users", "/volumes"].contains(path),
              folder.deletingLastPathComponent().path.lowercased() != "/volumes" else { return false }
        var opened = stat()
        var volume = statfs()
        var root = stat()
        guard fstat(fd, &opened) == 0, fstatfs(fd, &volume) == 0 else { return false }
        let result = withUnsafeBytes(of: &volume.f_mntonname) { bytes in
            stat(bytes.bindMemory(to: CChar.self).baseAddress!, &root)
        }
        guard result == 0, root.st_dev == opened.st_dev, root.st_ino != opened.st_ino else { return false }
        for broad in [home.path, "/Users", "/Volumes", "/"] {
            var info = stat()
            if stat(broad, &info) == 0, opened.st_dev == info.st_dev, opened.st_ino == info.st_ino { return false }
        }
        return true
    }
}

/// A snapshot of raster bytes, not a filesystem-backed WebKit scheme. Open
/// relative to one directory descriptor and disallow symlinks in *every*
/// path component, including during the open itself.
private final class LocalRasterAssets {
    private static let maxFileBytes = 4 * 1024 * 1024
    private(set) var remainingBytes = 16 * 1024 * 1024
    private(set) var remainingPixels = 32_000_000
    private let directory: Int32
    private let folder: URL
    private lazy var nested = LocalAssetScope.allowsSubdirectories(fd: directory, folder: folder)
    private let origin: URL
    private var attempted: Set<String> = []
    private var paths: [String: URL] = [:]
    private(set) var images: [URL: LocalPreviewDocument.Resource] = [:]

    init(document: URL, origin: URL) {
        self.origin = origin
        folder = document.deletingLastPathComponent()
        guard document.isFileURL, ["", "localhost"].contains(document.host?.lowercased() ?? "") else {
            directory = -1
            return
        }
        var path = folder.path
        // macOS spells its temporary directory both /var/... and /private/var/....
        if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") || path == "/tmp" || path == "/var" {
            path = "/private" + path
        }
        directory = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
    }

    deinit { if directory >= 0 { close(directory) } }

    func image(_ address: String) -> String? {
        guard directory >= 0, !Task.isCancelled,
              let parts = URLComponents(string: address), parts.scheme == nil, parts.host == nil,
              parts.query == nil, parts.fragment == nil else { return nil }
        let path = parts.path
        let components = path.split(separator: "/").filter { $0 != "." }
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !components.contains(".."), components.count == 1 || nested else { return nil }
        if let cached = paths[path] { return cached.absoluteString }
        guard remainingBytes > 0, remainingPixels > 0 else { return nil }
        let ext = (path as NSString).pathExtension.lowercased()
        let format: (type: String, mime: String, signature: [UInt8])
        switch ext {
        case "png": format = ("public.png", "image/png", [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10])
        case "jpg", "jpeg": format = ("public.jpeg", "image/jpeg", [0xff, 0xd8, 0xff])
        case "gif": format = ("com.compuserve.gif", "image/gif", Array("GIF8".utf8))
        case "webp": format = ("org.webmproject.webp", "image/webp", Array("RIFF".utf8))
        default: return nil
        }
        guard attempted.count < 64, attempted.insert(path).inserted else { return nil }
        let fd = openat(directory, path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        let limit = min(Self.maxFileBytes, remainingBytes)
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= limit else { return nil }
        remainingBytes -= Int(info.st_size)
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? handle.read(upToCount: Int(info.st_size) + 1), data.count == info.st_size,
              data.starts(with: format.signature), ext != "webp" || data.dropFirst(8).starts(with: "WEBP".utf8),
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(source) as String? == format.type, CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, (1...8192).contains(width),
              let height = properties[kCGImagePropertyPixelHeight] as? Int, (1...8192).contains(height),
              width * height <= min(16_000_000, remainingPixels) else { return nil }
        remainingPixels -= width * height
        let url = origin.deletingLastPathComponent().appendingPathComponent("image-\(images.count)")
        images[url] = .init(mime: format.mime, data: data)
        paths[path] = url
        return url.absoluteString
    }
}
