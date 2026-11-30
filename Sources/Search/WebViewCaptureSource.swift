import AppKit
import WebKit

/// Captures one tab's page for a Spoof Mode tab share, independently of the
/// tab in front and the browser around it. A page taken off screen (another
/// tab chosen) is kept attached to an invisible window so WebKit goes on
/// drawing it; Search taking it back for display ends that.
@MainActor final class WebViewCaptureSource {
    let framing: WebViewCaptureFraming
    private weak var webView: WKWebView?
    private let initialViewSize: CGSize
    private let initialViewportSize: CGSize
    private let displayScale: CGFloat
    private var backgroundWindow: NSWindow?
    private var cursor: WebViewCaptureCursor?
    private let cursorProvider: @MainActor (WKWebView, CGRect) -> WebViewCaptureCursor?

    init(webView: WKWebView, cursorProvider: @escaping @MainActor (WKWebView, CGRect) -> WebViewCaptureCursor?) throws {
        let rect = Self.viewportRect(webView)
        guard rect.width >= 2, rect.height >= 2 else { throw CaptureError.unavailable }
        self.webView = webView
        self.cursorProvider = cursorProvider
        initialViewSize = webView.bounds.size
        initialViewportSize = rect.size
        displayScale = webView.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
        framing = WebViewCaptureFraming(contentSize: rect.size)
    }

    func frame() async throws -> CGImage {
        guard let webView else { throw CaptureError.unavailable }
        if let backgroundWindow, let window = webView.window, window !== backgroundWindow {
            // Back on screen in the browser: the stand-in window goes.
            backgroundWindow.orderOut(nil)
            self.backgroundWindow = nil
        }
        if webView.window == nil { hostInBackground(webView) }
        var rect = Self.viewportRect(webView)
        rect.size.width = min(rect.width, initialViewportSize.width)
        rect.size.height = min(rect.height, initialViewportSize.height)
        guard rect.width >= 2, rect.height >= 2 else { throw CaptureError.unavailable }
        cursor = webView.window === backgroundWindow ? cursorProvider(webView, rect) ?? cursor : cursorProvider(webView, rect)
        let frameCursor = cursor
        let output = framing.scaledSourceSize(rect.size)
        let configuration = WKSnapshotConfiguration()
        configuration.rect = rect
        configuration.snapshotWidth = NSNumber(value: Double(output.width / displayScale))
        // Waiting for a visible-screen update can stall a background tab.
        configuration.afterScreenUpdates = false
        let snapshot = try await webView.takeSnapshot(configuration: configuration)
        guard let image = snapshot.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let fixed = framing.imageOnFixedCanvas(image, sourceSize: output, cursor: frameCursor) else {
            throw CaptureError.unavailable
        }
        return fixed
    }

    /// Search is about to put this same view back on screen.
    func prepareForDisplay() {
        guard let backgroundWindow else { return }
        if let webView, backgroundWindow.contentView === webView {
            webView.removeFromSuperview()
        }
        backgroundWindow.contentView = nil
        backgroundWindow.close()
        self.backgroundWindow = nil
    }

    func close() { prepareForDisplay() }

    private func hostInBackground(_ webView: WKWebView) {
        let window = backgroundWindow ?? NSWindow(
            contentRect: NSRect(origin: .zero, size: initialViewSize),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.tabbingMode = .disallowed
        window.hasShadow = false
        webView.frame = NSRect(origin: .zero, size: initialViewSize)
        window.contentView = webView
        // Never ordered on screen; it only keeps WebKit drawing.
        backgroundWindow = window
    }

    private static func viewportRect(_ webView: WKWebView) -> CGRect {
        CGRect(x: webView.bounds.minX, y: webView.bounds.minY,
               width: max(0, webView.bounds.width), height: max(0, webView.bounds.height))
    }

    private enum CaptureError: LocalizedError {
        case unavailable
        var errorDescription: String? { "The shared tab's page is not available yet." }
    }
}
