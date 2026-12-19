import AppKit
import WebKit
import XCTest
@testable import Search

/// #2488: WebKit's PDF viewer fits the pages to the width the view has as
/// it first lays them out, and keeps that scale through every resize. A
/// tab's page used to be born at no size, so a PDF opened in a tab behind
/// fitted nothing and stayed a thin strip in the middle of the window. A
/// tab's page now starts at the size pages last had in a window.
@MainActor
final class PDFBehindFitTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func window(_ size: NSSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -6000, y: -6000, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }

    private func pdf() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-behind-\(UUID().uuidString).pdf")
        var box = CGRect(x: 0, y: 0, width: 720, height: 405)
        let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<3 {
            context.beginPDFPage(nil)
            context.setFillColor(NSColor.black.cgColor)
            context.fill(box)
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    /// The share of the view's width the pages' dark fill spans.
    private func span(_ web: WKWebView) async throws -> Double {
        let image = try await web.takeSnapshot(configuration: WKSnapshotConfiguration())
        let rep = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        var low = Int.max, high = -1
        for y in stride(from: 0, to: rep.pixelsHigh, by: 6) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 3) {
                if let colour = rep.colorAt(x: x, y: y), colour.brightnessComponent < 0.2 {
                    low = min(low, x)
                    high = max(high, x)
                }
            }
        }
        return high < low ? 0 : Double(high - low) / Double(rep.pixelsWide)
    }

    func testANewTabsPageStartsAtTheLastPageSize() throws {
        _ = NSApplication.shared
        let size = NSSize(width: 1000, height: 700)
        let shown = window(size)
        defer { shown.close() }
        let page = PageView(
            frame: NSRect(origin: .zero, size: NSSize(width: 10, height: 10)),
            configuration: WKWebViewConfiguration()
        )
        shown.contentView?.addSubview(page)
        page.frame = NSRect(origin: .zero, size: size)
        XCTAssertEqual(PageView.lastSize, size)
        page.removeFromSuperview()

        let tab = Tab()
        XCTAssertEqual(tab.web.frame.size, size, "a tab's page is born at the last page size, not at none")
    }

    func testAPDFLoadedBehindFitsTheWindowWhenShown() async throws {
        _ = NSApplication.shared
        let size = NSSize(width: 1000, height: 700)
        let shown = window(size)
        defer { shown.close() }
        let seed = PageView(frame: .zero, configuration: WKWebViewConfiguration())
        shown.contentView?.addSubview(seed)
        seed.frame = NSRect(origin: .zero, size: size)
        seed.removeFromSuperview()

        let url = try pdf()
        defer { try? FileManager.default.removeItem(at: url) }
        let tab = Tab()
        let web = tab.web
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        try await Task.sleep(nanoseconds: 2_500_000_000)
        shown.contentView?.addSubview(web)
        web.frame = NSRect(origin: .zero, size: size)
        defer { web.removeFromSuperview() }
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let share = try await span(web)
        XCTAssertGreaterThan(share, 0.8, "the pages fill the window's width, not a thin strip (\(share))")
    }
}
