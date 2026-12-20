import AppKit
import XCTest
@testable import Search

/// A folder of the bookmarks bar opens as a menu whose bookmarks wear the
/// icons the bar shows. From macOS 27 AppKit hides a menu item's image
/// unless the item asks for it, so the menu read as titles alone even for
/// visited sites (idea 1644).
@MainActor
final class BarFolderIconsTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        TestWorld.enter()
    }

    func testAFolderMenuShowsTheBarsIcons() {
        _ = NSApplication.shared
        let host = "bar-folder-1644.example"
        let done = expectation(description: "adopted")
        let data = icon()
        Task {
            await Favicons.shared.adopt(data, for: host)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)

        let visited = Bookmark(title: "Visited", url: "https://\(host)/", children: nil)
        let never = Bookmark(title: "Never", url: "https://never-1644.example/", children: nil)
        let inner = Bookmark.folder("Inner", [visited])
        let folder = Bookmark.folder("Work", [visited, never, inner])
        XCTAssertNotNil(Favicons.shared.cached(for: visited.address), "the bar's icon is kept")

        let walked = BookmarkMenu.shared.walk(folder)
        let items = walked.map(\.item)
        XCTAssertEqual(items.map(\.title), ["Visited", "Never", "Inner", "Visited"])
        for item in items {
            XCTAssertNotNil(item.image, item.title)
            XCTAssertTrue(item.drawsImage, "\(item.title): its image is drawn")
        }
        // The visited site's item wears its icon at menu size, not the letter.
        let first = items[0].image
        XCTAssertEqual(first?.size, NSSize(width: 16, height: 16))
        XCTAssertGreaterThan(first?.representations.first?.pixelsWide ?? 0, 16, "the site's icon, not the drawn letter")

        // The » builds its items the same way.
        let more = BookmarkMenu.shared.overflow([visited, never], title: "More Bookmarks")
        XCTAssertTrue(more.items.allSatisfy(\.drawsImage))
    }

    func testMacOS27ItemsAskForTheirImage() throws {
        #if compiler(>=6.4)
        guard #available(macOS 27, *) else {
            throw XCTSkip("macOS 27 and later only")
        }
        let item = NSMenuItem(title: "x", action: nil, keyEquivalent: "")
        item.image = NSImage(size: NSSize(width: 16, height: 16))
        XCTAssertFalse(item.drawsImage, "AppKit decides by default")
        item.showImageAlways()
        XCTAssertEqual(item.preferredImageVisibility, .visible)
        #else
        throw XCTSkip("needs the macOS 27 SDK")
        #endif
    }

    private func icon() -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 64,
            pixelsHigh: 64,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemOrange.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 64, height: 64)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }
}
