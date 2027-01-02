import AppKit
import WebKit
import XCTest
@testable import Search

/// WebKit's own menu items, made through the shims, without a menu on screen:
/// an extension whose menus are made from a page in a folder of its own, and
/// one whose icon is far larger than a menu draws.
@available(macOS 15.4, *)
@MainActor
final class ExtensionMenuIconTests: XCTestCase {
    private final class TabStandIn: NSObject, WKWebExtensionTab {}

    private func menu(icon pixels: Int, actions: [String] = ["First", "Second"]) async throws -> NSMenu {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("menu-icons-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let pages = folder.appendingPathComponent("pages")
        try FileManager.default.createDirectory(at: pages, withIntermediateDirectories: true)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("icon.png"))
        let manifest: [String: Any] = [
            "manifest_version": 2, "name": "Menu icons", "version": "1", "description": "Menu icons",
            "permissions": ["contextMenus"], "icons": ["\(pixels)": "icon.png"],
            "background": ["page": "pages/background.html", "persistent": true],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        try Data("<script src='shims.js'></script><script src='background.js'></script>".utf8)
            .write(to: pages.appendingPathComponent("background.html"))
        try Data(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0").utf8)
            .write(to: pages.appendingPathComponent("shims.js"))
        let titles = String(decoding: try JSONSerialization.data(withJSONObject: actions), as: UTF8.self)
        try Data("for (const id of \(titles)) chrome.contextMenus.create({id, title: id, contexts: ['tab']});".utf8)
            .write(to: pages.appendingPathComponent("background.js"))

        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
        context.setPermissionStatus(.grantedExplicitly, for: .contextMenus)
        let controller = WKWebExtensionController(configuration: .nonPersistent())
        try controller.load(context)
        defer { try? controller.unload(context) }
        try await context.loadBackgroundContent()
        let tab = TabStandIn()
        var items: [NSMenuItem] = []
        for _ in 0..<100 {
            items = context.menuItems(for: tab)
            if items.first?.submenu?.items.count == actions.count { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let menu = NSMenu()
        items.forEach(menu.addItem)
        return menu
    }

    func testAPageInAFolderGetsTheManifestsIcon() async throws {
        let menu = try await menu(icon: 16)
        let group = try XCTUnwrap(menu.items.first)
        let actions = try XCTUnwrap(group.submenu?.items)
        XCTAssertEqual(actions.map(\.title), ["First", "Second"])
        XCTAssertTrue(actions.allSatisfy { $0.image != nil })
        XCTAssertNil(group.image)
        menu.showExtensionIcons()
        XCTAssertTrue(group.drawsImage)
        XCTAssertTrue(actions.allSatisfy(\.drawsImage))
    }

    func testAHugeIconDoesNotHoldUpTheMenu() async throws {
        let menu = try await menu(icon: 3000)
        let began = Date()
        menu.showExtensionIcons()
        print("huge icon: \(Date().timeIntervalSince(began)) s")
        XCTAssertLessThan(Date().timeIntervalSince(began), 1)
        XCTAssertEqual(menu.items.first?.drawsImage, true)
    }

    func testHundredsOfHugeIconsDoNotHoldUpTheMenu() async throws {
        let menu = try await menu(icon: 3000, actions: (0..<200).map { "Action \($0)" })
        let actions = try XCTUnwrap(menu.items.first?.submenu?.items)
        XCTAssertEqual(actions.count, 200)
        let began = Date()
        menu.showExtensionIcons()
        print("200 huge icons: \(Date().timeIntervalSince(began)) s")
        XCTAssertLessThan(Date().timeIntervalSince(began), 1)
        XCTAssertTrue(actions.allSatisfy(\.drawsImage))
    }
}
