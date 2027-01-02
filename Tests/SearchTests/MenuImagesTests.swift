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

    /// Every icon a space can wear is a symbol this Mac draws, named, and
    /// the Icon menu shows each one's picture beside its name, the space's
    /// own ticked. Every place that picks a space's icon goes through this
    /// menu (the space menu's Icon, a panel's icon in the spread); the new
    /// space's sheet draws the same list as a grid of the symbols.
    func testEachIconChoiceIsADrawnSymbol() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        XCTAssertEqual(Spaces.icons.count, Spaces.iconNames.count, "a name for every icon")
        XCTAssertEqual(Set(Spaces.icons).count, Spaces.icons.count, "no icon twice")
        for symbol in Spaces.icons {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), "\(symbol) is a symbol")
        }

        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let space = Space(id: UUID(), name: "Picked", colour: 0, icon: "leaf")
        let menu = SpaceMenu.icons(for: space, in: browser)
        XCTAssertEqual(menu.items.map(\.title), Spaces.iconNames)
        for item in menu.items {
            XCTAssertNotNil(item.image, "\(item.title) has its picture")
            XCTAssertTrue(item.drawsImage, "\(item.title): its picture is drawn")
        }
        XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), ["Nature"], "the space's own icon ticked")
    }

    func testAnItemAsksForItsImage() {
        let item = NSMenuItem(title: "x", action: nil, keyEquivalent: "")
        XCTAssertFalse(item.drawsImage, "no image, nothing drawn")
        item.image = NSImage(size: NSSize(width: 16, height: 16))
        item.showImageAlways()
        XCTAssertTrue(item.drawsImage)
    }

    private func icon(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
    }

    func testGroupUsesTheSharedActionImageAndLeavesOtherMenusAlone() {
        let menu = NSMenu()
        let group = menu.addItem(withTitle: "Example", action: nil, keyEquivalent: "")
        group.target = group
        let submenu = NSMenu()
        group.submenu = submenu
        for title in ["First", "Second"] {
            let item = submenu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            item.target = item
            item.image = icon(.blue)
        }
        let unrelated = menu.addItem(withTitle: group.title, action: nil, keyEquivalent: "")
        unrelated.submenu = NSMenu()
        let original = submenu.items[0].image
        menu.showExtensionIcons()
        XCTAssertTrue(group.drawsImage)
        XCTAssertTrue(group.image === original)
        XCTAssertTrue(group.submenu === submenu)
        XCTAssertTrue(submenu.items.allSatisfy(\.drawsImage))
        XCTAssertNil(unrelated.image)
    }

    func testPastTheDeadlineAGroupGoesWithoutItsSharedIcon() {
        let menu = NSMenu()
        let group = menu.addItem(withTitle: "Example", action: nil, keyEquivalent: "")
        group.target = group
        let submenu = NSMenu()
        group.submenu = submenu
        for title in ["First", "Second"] {
            let item = submenu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            item.target = item
            item.image = icon(.blue)
        }
        menu.showExtensionIcons(until: .distantPast)
        XCTAssertNil(group.image)
        XCTAssertTrue(submenu.items.allSatisfy(\.drawsImage))
    }

    func testDifferentOrMissingIconsDoNotIdentifyTheGroup() {
        let menu = NSMenu()
        let group = menu.addItem(withTitle: "Example", action: nil, keyEquivalent: "")
        group.target = group
        let submenu = NSMenu()
        group.submenu = submenu
        let first = submenu.addItem(withTitle: "First", action: nil, keyEquivalent: "")
        first.target = first
        first.image = icon(.blue)
        let second = submenu.addItem(withTitle: "Second", action: nil, keyEquivalent: "")
        second.target = second
        menu.showExtensionIcons()
        XCTAssertNil(group.image)
        second.image = icon(.red)
        menu.showExtensionIcons()
        XCTAssertNil(group.image)
        let custom = icon(.green)
        group.image = custom
        second.image = first.image
        menu.showExtensionIcons()
        XCTAssertTrue(group.image === custom)
        XCTAssertTrue(group.drawsImage)
    }
}
