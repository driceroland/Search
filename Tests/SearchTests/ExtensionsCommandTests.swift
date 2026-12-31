import AppKit
import SwiftUI
import XCTest
@testable import Search

/// View › Extensions: the puzzle button's list from the keyboard, with the
/// tabs down the side or across the top, the button hidden or not, and the
/// column folded away.
@available(macOS 15.4, *)
@MainActor
final class ExtensionsCommandTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOpensAndClosesTheListInEveryLayout() async throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let layout = (prefs.sidebar, prefs.sidePosition, prefs.sideIcons, prefs.hidesExtensionsDoor)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("ext-command-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data(#"{"manifest_version": 3, "name": "Listed", "version": "1.0", "action": {}}"#.utf8)
            .write(to: source.appendingPathComponent("manifest.json"))
        let id = Crx.unpackedID(for: URL(fileURLWithPath: Crx.realPath(of: source), isDirectory: true))

        let browser = Browser(record: WindowRecord())
        let extensions = Extensions.of(browser.profileID)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            extensions.menuOwner = nil
            extensions.remove(id)
            try? FileManager.default.removeItem(at: source)
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
            browser.closeAll()
            (prefs.sidebar, prefs.sidePosition, prefs.sideIcons, prefs.hidesExtensionsDoor) = layout
        }
        let command = try XCTUnwrap(Command.named(Command.extensions))
        XCTAssertNil(command.defaultKey)

        extensions.installFolder(at: source, confirm: false)
        for _ in 0..<500 where extensions.contexts[id] == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(extensions.contexts[id])
        try XCTUnwrap(browser.active).show(InternalPage(.history))
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        window.orderBack(nil)

        let key = Extensions.menuKey(browser)
        for tabs in [TabsLayout.left, .top] {
            for hidden in [false, true] {
                for folded in [false, true] {
                    let state = "\(tabs), button hidden \(hidden), folded \(folded)"
                    prefs.tabsLayout = tabs
                    prefs.hidesExtensionsDoor = hidden
                    browser.peeking = false
                    browser.folded = folded
                    try await Task.sleep(for: .milliseconds(500))

                    command.run(browser)
                    try await Task.sleep(for: .milliseconds(700))
                    XCTAssertEqual(extensions.menuOwner, key, state)
                    XCTAssertEqual(browser.peeking, folded, state)
                    XCTAssertFalse(browser.floatingSidebarHeld, state)
                    XCTAssertEqual(window.childWindows?.count ?? 0, 1, "the list is up: \(state)")

                    command.run(browser)
                    try await Task.sleep(for: .milliseconds(500))
                    XCTAssertNil(extensions.menuOwner, state)
                    XCTAssertFalse(browser.peeking, state)
                }
            }
        }
    }

    /// As Arc's ⌘E: the key again and again with ⌘ held goes down the list,
    /// and letting go presses the one it stopped on.
    func testTheKeyAgainWithItsModifierHeldWalksTheList() {
        let walk = ExtensionWalk()
        var pressed: [String] = []
        // From the menu, no key held: no walk.
        walk.begin([]) { pressed.append($0) }
        XCTAssertFalse(walk.step(["a", "b"]))
        // Let go right after the first press: the list stays, nothing pressed.
        walk.begin(.command) { pressed.append($0) }
        walk.changed([])
        XCTAssertFalse(walk.step(["a", "b"]))
        XCTAssertEqual(pressed, [])
        walk.begin([.command, .shift]) { pressed.append($0) }
        XCTAssertEqual(walk.held, .command, "⇧ let go alone ends nothing")
        for expected in ["a", "b", "a", "b"] {
            XCTAssertTrue(walk.step(["a", "b"]))
            XCTAssertEqual(walk.on, expected)
            walk.changed(.command)
        }
        walk.changed([])
        XCTAssertEqual(pressed, ["b"])
        XCTAssertNil(walk.on)
        walk.changed([])
        XCTAssertEqual(pressed, ["b"], "once")
        // The list closed meanwhile: nothing.
        walk.begin(.command) { pressed.append($0) }
        _ = walk.step(["a"])
        walk.end()
        walk.changed([])
        XCTAssertEqual(pressed, ["b"])
    }
}
