import AppKit
import XCTest
@testable import Search

/// From macOS 27 AppKit hides menu items' images unless they ask to show.
/// The menus whose pictures tell the rows apart ask: the spaces in the
/// space menu, the icon picker, the back and forward lists' sites, and the
/// bookmark menus (BarFolderIconsTests) (idea 1644).
@MainActor
final class MenuImagesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheSpaceMenuShowsEachSpacesIcon() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let oldUsesSpaces = browser.prefs.usesSpaces
        let oldSpaces = browser.spaces
        defer {
            browser.closeAll()
            browser.prefs.usesSpaces = oldUsesSpaces
            browser.spaces = oldSpaces
        }
        browser.prefs.usesSpaces = true
        browser.spaces = [Space(id: browser.spaceID, name: "First", colour: 1), Space(id: UUID(), name: "Second", colour: 2)]

        let menu = SpaceMenu.menu(for: browser)
        for name in ["First", "Second"] {
            let entry = menu.items.first { $0.title == name }
            XCTAssertNotNil(entry, name)
            XCTAssertTrue(entry?.drawsImage ?? false, "\(name): its icon is drawn")
        }
        // Ordinary rows keep AppKit's choice.
        XCTAssertFalse(menu.items.first { $0.title == "New Space…" }?.drawsImage ?? true)

        let icons = SpaceMenu.icons(for: browser.spaces[0], in: browser)
        XCTAssertFalse(icons.items.isEmpty)
        XCTAssertTrue(icons.items.allSatisfy(\.drawsImage), "every icon to pick from is drawn")
    }

    /// The back and forward lists need a page's real history, which a unit
    /// test has none of: the source is read instead.
    func testTheBackAndForwardListsShowTheirSites() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Search/TabBar.swift"), encoding: .utf8)
        let rewind = try XCTUnwrap(source.range(of: "enum Rewind"))
        let body = source[rewind.lowerBound...].prefix(2000)
        XCTAssertTrue(body.contains("item.showImageAlways()"))
    }

    func testAnItemAsksForItsImage() {
        let item = NSMenuItem(title: "x", action: nil, keyEquivalent: "")
        XCTAssertFalse(item.drawsImage, "no image, nothing drawn")
        item.image = NSImage(size: NSSize(width: 16, height: 16))
        item.showImageAlways()
        XCTAssertTrue(item.drawsImage)
    }
}
