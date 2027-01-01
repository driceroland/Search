import AppKit
import CryptoKit
import XCTest
@testable import Search

@MainActor
final class FaviconMemoryTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testClearingHistoryReleasesItsCachedImagesButNotAnOpenTabs() async throws {
        _ = NSApplication.shared
        let icons = Favicons()
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        await icons.adopt(png, for: "favicon-memory.example")
        let cache = try XCTUnwrap(Mirror(reflecting: icons).children.first { $0.label == "memory" }?.value as? NSCache<NSString, NSImage>)
        cache.removeAllObjects()
        let tab = Tab(bench: true)
        tab.icon = try XCTUnwrap(icons.cached("favicon-memory.example"))
        let ident = SHA256.hash(data: Data("adopted:favicon-memory.example".utf8))
            .prefix(16).map { String(format: "%02x", $0) }.joined()
        func cachedImage() -> NSImage? {
            let cache = Mirror(reflecting: icons).children.first { $0.label == "memory" }?.value
            if let cache = cache as? [String: NSImage] { return cache[ident] }
            return (cache as? NSCache<NSString, NSImage>)?.object(forKey: ident as NSString)
        }
        XCTAssertNotNil(cachedImage())
        icons.forgetAll()
        XCTAssertNotNil(tab.icon, "an open tab keeps its own icon")
        XCTAssertNil(cachedImage(), "clearing history must empty the decoded image cache")
    }

    func testClearingHistoryKeepsTheIconsOpenTabsWear() async throws {
        _ = NSApplication.shared
        let icons = Favicons()
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        await icons.adopt(png, for: "kept-open.example")
        await icons.adopt(png, for: "gone-closed.example")
        icons.forgetAll(keeping: [try XCTUnwrap(URL(string: "https://kept-open.example/inbox"))])
        XCTAssertNotNil(icons.cached(for: URL(string: "https://kept-open.example/inbox")), "an open tab's icon stays")
        XCTAssertNil(icons.cached("gone-closed.example"), "a site no tab is on loses its icon")
        // As the next launch finds them on disk, quit at once after it: the
        // files are gone before forgetAll returns.
        let folder = Store.folder.appendingPathComponent("icons", isDirectory: true)
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        let kept = SHA256.hash(data: Data("adopted:kept-open.example".utf8))
            .prefix(16).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(names, ["pages.json", kept + ".png"])
        let index = try String(contentsOf: folder.appendingPathComponent("pages.json"), encoding: .utf8)
        XCTAssertFalse(index.contains("gone-closed"))
        let next = Favicons()
        XCTAssertNotNil(next.cached(for: URL(string: "https://kept-open.example/inbox")))
        XCTAssertNil(next.cached("gone-closed.example"))
    }

    /// What Clear History takes for open: never a private tab's page, nor
    /// one closed a moment before, which the session file still names.
    func testOpenPagesLeaveOutPrivateAndJustClosedTabs() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        defer {
            browser.showRow([Search.Tab()], active: nil)
            browser.leaveFiles()
            browser.closeAll()
            browser.record.rows = [:]
        }
        browser.takeFiles()
        func tab(_ host: String, shy: Bool = false) -> Search.Tab {
            let tab = Search.Tab(shy: shy)
            tab.restore(url: URL(string: "https://\(host).example/page")!, title: host)
            return tab
        }
        let open = tab("still-open"), closed = tab("just-closed"), secret = tab("private-tab", shy: true)
        browser.showRow([open, closed, secret], active: open.id)
        browser.writeSession(now: true)
        browser.showRow([open, secret], active: open.id)
        XCTAssertTrue(Session.read(space: browser.spaceID).tabs.contains { $0.url.contains("just-closed") }, "the file is behind")
        let hosts = Set(Favicons.open.compactMap { $0.host() })
        XCTAssertTrue(hosts.contains("still-open.example"))
        XCTAssertFalse(hosts.contains("just-closed.example"))
        XCTAssertFalse(hosts.contains("private-tab.example"))
    }

    /// The same icon index has a private tab's site from ordinary browsing
    /// before: only a private tab is on it, so it goes.
    func testASiteOpenOnlyPrivatelyLosesItsIcon() async throws {
        _ = NSApplication.shared
        let icons = Favicons()
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let browser = Browser(record: WindowRecord(), privateWindow: true)
        Browsers.register(browser)
        defer { browser.closeAll() }
        let secret = Search.Tab(shy: true)
        secret.restore(url: URL(string: "https://only-private.example/page")!, title: "")
        browser.showRow([secret], active: secret.id)
        await icons.adopt(png, for: "only-private.example")
        icons.forgetAll()
        XCTAssertNil(icons.cached("only-private.example"))
    }

    func testLargeAnswersAreStoppedWithAndWithoutALength() async throws {
        let large = String(repeating: "x", count: 10_000_000)
        let server = try LocalPageServer([
            "/known": .init(type: "image/png", body: large, slowly: true),
            "/unknown": .init(type: "image/png", body: large, withoutLength: true, slowly: true),
            "/small": .init(type: "image/png", body: String(repeating: "x", count: 100)),
        ])
        defer { server.stop() }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (small, _) = try await Favicons.readIcon(server.url("/small"), session: session)
        XCTAssertEqual(small.count, 100)
        let inline = try XCTUnwrap(URL(string: "data:image/png;base64," + Data(repeating: 42, count: 100).base64EncodedString()))
        let (inlineData, _) = try await Favicons.readIcon(inline, session: session)
        XCTAssertEqual(inlineData, Data(repeating: 42, count: 100))
        let (known, _) = try await Favicons.readIcon(server.url("/known"), session: session)
        XCTAssertTrue(known.isEmpty)
        let (unknown, _) = try await Favicons.readIcon(server.url("/unknown"), session: session)
        XCTAssertTrue(unknown.isEmpty)
        try await Task.sleep(for: .milliseconds(200))
        print("Icon bytes sent: known \(server.bytesSent("/known")), unknown \(server.bytesSent("/unknown"))")
        XCTAssertLessThan(server.bytesSent("/known"), 500_000)
        XCTAssertGreaterThanOrEqual(server.bytesSent("/unknown"), 2_000_000)
        XCTAssertLessThan(server.bytesSent("/unknown"), 4_000_000)
    }

    func testPrivateIconsStayPrivateAndCanBeRedrawnAfterEviction() async throws {
        _ = NSApplication.shared
        let icons = Favicons()
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 16,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let icon = try XCTUnwrap(URL(string: "data:image/png;base64," + png.base64EncodedString()))
        let site = "\(UUID().uuidString.lowercased()).example"
        let page = try XCTUnwrap(URL(string: "https://\(site)/private"))
        await icons.download([icon], site: site, page: "/private", dark: Favicons.dark, shy: true)
        XCTAssertNil(icons.cached(for: page))
        let cache = try XCTUnwrap(Mirror(reflecting: icons).children.first { $0.label == "memory" }?.value as? NSCache<NSString, NSImage>)
        XCTAssertEqual(cache.totalCostLimit, 16 * 1024 * 1024)
        cache.removeAllObjects()
        XCTAssertNotNil(icons.cached(for: page, shy: true))
        icons.forgetShy()
        XCTAssertNil(icons.cached(for: page, shy: true))
    }
}
