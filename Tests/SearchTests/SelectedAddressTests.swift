import AppKit
import WebKit
import XCTest
@testable import Search

/// Go to a selected address (GoToSelection.swift): which selections are a
/// place to go, and what the item says.
final class SelectedAddressTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    @MainActor
    func testSelectedAddressInALinkMenu() throws {
        _ = NSApplication.shared
        let before = Shared.prefs.goToSelection
        defer { Shared.prefs.goToSelection = before }
        Shared.prefs.goToSelection = true
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let page = PageView(frame: .zero, configuration: config)
        var opened: URL?
        page.onGoTo = { opened = $0 }
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                     windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        func menu(_ names: [String]) -> NSMenu {
            let menu = NSMenu()
            for name in names {
                let item = menu.addItem(withTitle: name, action: nil, keyEquivalent: "")
                item.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifier" + name)
            }
            page.willOpenMenu(menu, with: event)
            return menu
        }

        page.keepSelection("example.com")
        let link = menu(["CopyLink", "ShareMenu"])
        XCTAssertEqual(link.items.map(\.title), ["CopyLink", "Copy Clean Link", "Go to example.com", "ShareMenu"])
        let index = try XCTUnwrap(link.items.firstIndex { $0.title == "Go to example.com" })
        link.performActionForItem(at: index)
        XCTAssertEqual(opened?.absoluteString, "https://example.com")
        XCTAssertNil(menu(["CopyLink"]).item(withTitle: "Go to example.com"))

        page.keepSelection("example.com")
        let both = menu(["CopyLink", "ShareMenu", "SearchWeb"])
        XCTAssertEqual(both.items.map(\.title), ["CopyLink", "Copy Clean Link", "ShareMenu", "Go to example.com", "SearchWeb"])
        page.keepSelection("example.com")
        XCTAssertNil(menu(["Reload"]).item(withTitle: "Go to example.com"))
        Shared.prefs.goToSelection = false
        page.keepSelection("example.com")
        XCTAssertNil(menu(["CopyLink"]).item(withTitle: "Go to example.com"))
    }

    private func go(_ text: String) -> String? { SelectedAddress.url(in: text)?.absoluteString }

    func testAnAddressSelectedWhole() {
        XCTAssertEqual(go("example.com"), "https://example.com")
        XCTAssertEqual(go("  www.example.com/docs?x=1 \n"), "https://www.example.com/docs?x=1")
        XCTAssertEqual(go("http://example.com/a"), "http://example.com/a")
        XCTAssertEqual(go("localhost:3000/x"), "http://localhost:3000/x")
        XCTAssertEqual(go("printer.local"), "http://printer.local")
    }

    func testWhatProsePutsAroundIt() {
        XCTAssertEqual(go("example.com."), "https://example.com")
        XCTAssertEqual(go("(example.com)"), "https://example.com")
        XCTAssertEqual(go("\u{201C}example.com/docs\u{201D},"), "https://example.com/docs")
        XCTAssertEqual(go("<https://example.com/a>"), "https://example.com/a")
        XCTAssertEqual(go("en.wikipedia.org/wiki/Swift_(language)"), "https://en.wikipedia.org/wiki/Swift_(language)")
    }

    func testAnAddressBrokenOverTwoLines() {
        XCTAssertEqual(go("example.com/a-very-\nlong-path"), "https://example.com/a-very-long-path")
    }

    func testOneAddressAmongWords() {
        XCTAssertEqual(go("See example.com/docs for more."), "https://example.com/docs")
        XCTAssertEqual(go("Read https://example.com/a and then https://example.com/a again"), "https://example.com/a")
        XCTAssertEqual(go("It runs at localhost:3000/x now"), "http://localhost:3000/x")
        XCTAssertEqual(go("The router is 192.168.1.1/admin."), "http://192.168.1.1/admin")
        XCTAssertNil(go("I wrote it in Node.js today"))
    }

    func testNothingToGoTo() {
        XCTAssertNil(go(""))
        XCTAssertNil(go("hello world"))
        XCTAssertNil(go("version 1.2.3"))
        XCTAssertNil(go("todo"))
        XCTAssertNil(go("someone@example.com"))
        XCTAssertNil(go("mailto:someone@example.com"))
        XCTAssertNil(go("javascript:alert(1)"))
        XCTAssertNil(go("file:///etc/passwd"))
        // Two places: no telling which was meant.
        XCTAssertNil(go("example.com or example.org"))
    }

    func testTheItemsName() {
        XCTAssertEqual(SelectedAddress.title(for: URL(string: "https://example.com/")!), "Go to example.com")
        XCTAssertEqual(SelectedAddress.title(for: URL(string: "https://example.com/docs")!), "Go to example.com/docs")
        let long = SelectedAddress.title(for: URL(string: "https://example.com/" + String(repeating: "a", count: 80))!)
        XCTAssertTrue(long.contains("\u{2026}"))
        XCTAssertLessThanOrEqual(long.count, "Go to ".count + 40)
    }
}
