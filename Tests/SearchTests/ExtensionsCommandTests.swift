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

        // With its key, as the events come (⌘E here): opened, held down too
        // long, pressed again, let go of.
        prefs.tabsLayout = .left
        prefs.hidesExtensionsDoor = false
        browser.folded = false
        try await Task.sleep(for: .milliseconds(500))
        func send(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags, repeats: Bool = false, code: UInt16 = 14) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: type == .keyDown ? "e" : "",
                charactersIgnoringModifiers: type == .keyDown ? "e" : "", isARepeat: repeats, keyCode: code))
            NSApp.postEvent(event, atStart: true)
            let queued = try XCTUnwrap(NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true))
            if type == .keyDown { command.run(browser) }
            NSApp.sendEvent(queued)
        }
        let pressed = { Extensions.pressed[extensions.scoped(id)] }
        try send(.keyDown, .command)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(extensions.menuOwner, key)
        try send(.keyDown, .command, repeats: true)
        XCTAssertNil(extensions.walk.on, "a repeat goes nowhere")
        XCTAssertEqual(extensions.menuOwner, key, "nor closes the list")
        let before = pressed()
        try send(.keyDown, .command)
        XCTAssertEqual(extensions.walk.on, id)
        XCTAssertEqual(pressed(), before, "nothing until ⌘ is let go")
        try send(.flagsChanged, [], code: 55)
        XCTAssertNil(extensions.menuOwner)
        XCTAssertFalse(extensions.walk.watching)
        try await Task.sleep(for: .milliseconds(500))
        let landed = pressed()
        XCTAssertNotEqual(landed, before, "the one it stopped on is pressed")
        // A single tap leaves the list up; the key then closes it.
        try send(.keyDown, .command)
        try send(.flagsChanged, [], code: 55)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(extensions.menuOwner, key)
        try send(.keyDown, .command)
        try send(.flagsChanged, [], code: 55)
        XCTAssertNil(extensions.menuOwner)
        // The list closed by a click outside or Escape with the walk under way.
        try await Task.sleep(for: .milliseconds(500))
        try send(.keyDown, .command)
        try send(.keyDown, .command)
        XCTAssertEqual(extensions.walk.on, id)
        extensions.menuOwner = nil
        XCTAssertFalse(extensions.walk.watching)
        try send(.flagsChanged, [], code: 55)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(pressed(), landed, "nothing more pressed")
    }

    /// As Arc's ⌘E: the key again and again with ⌘ held goes down the list,
    /// and letting go presses the one it stopped on.
    func testTheKeyAgainWithItsModifierHeldWalksTheList() {
        let walk = ExtensionWalk()
        var pressed: [String] = []
        // From the menu, no key held: no walk.
        walk.begin([], key: 14) { pressed.append($0) }
        XCTAssertFalse(walk.step(["a", "b"]))
        // Let go right after the first press: the list stays, nothing pressed.
        walk.begin(.command, key: 14) { pressed.append($0) }
        walk.changed([])
        XCTAssertFalse(walk.step(["a", "b"]))
        XCTAssertEqual(pressed, [])
        walk.begin([.command, .shift], key: 14) { pressed.append($0) }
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
        walk.begin(.command, key: 14) { pressed.append($0) }
        _ = walk.step(["a"])
        walk.end()
        walk.changed([])
        XCTAssertEqual(pressed, ["b"])
    }

    /// What ends a walk with nothing pressed: another key, a modifier added,
    /// the app left behind. And the events are watched only while it lasts.
    func testAWalkCutShortPressesNothing() {
        _ = NSApplication.shared
        let walk = ExtensionWalk()
        var pressed: [String] = []
        let cuts: [(String, () -> Void)] = [
            ("another key", { walk.pressed(13) }),
            ("a modifier added", { walk.changed([.command, .option]) }),
            ("the app left", { NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp) }),
            ("closed", { walk.end() }),
        ]
        for (name, cut) in cuts {
            walk.begin(.command, key: 14) { pressed.append($0) }
            XCTAssertTrue(walk.watching, name)
            XCTAssertTrue(walk.step(["a", "b"]))
            walk.pressed(14)
            XCTAssertEqual(walk.on, "a", "its own key goes on: \(name)")
            cut()
            XCTAssertNil(walk.on, name)
            XCTAssertFalse(walk.watching, name)
            walk.changed([])
            XCTAssertEqual(pressed, [], name)
        }
        // No modifier, or ⇧ alone: nothing to hold, nothing watched.
        for flags in [NSEvent.ModifierFlags.shift, .function, []] {
            walk.begin(flags, key: 96) { pressed.append($0) }
            XCTAssertFalse(walk.watching)
        }
        // Two modifiers: letting go of either lands, once.
        walk.begin([.command, .option], key: 14) { pressed.append($0) }
        _ = walk.step(["a"])
        walk.changed(.option)
        walk.changed([])
        XCTAssertEqual(pressed, ["a"])
        XCTAssertFalse(walk.watching)
    }

    /// Pinless windows with extensions at the address and the button hidden
    /// have no footer row, and Split View with per-pane toolbars replaces the
    /// shared toolbar; both must still keep a live anchor for View › Extensions.
    func testOpensWithHiddenButtonInPinlessAndPaneToolbarLayouts() async throws {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let saved = (prefs.sidebar, prefs.sidePosition, prefs.sideIcons, prefs.hidesExtensionsDoor,
                     prefs.addressLine, prefs.addressPlace, prefs.extensionsAtAddress,
                     prefs.paneToolbars, prefs.splitView)
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("ext-cmd-edge-\(UUID().uuidString)", isDirectory: true)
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
            (prefs.sidebar, prefs.sidePosition, prefs.sideIcons, prefs.hidesExtensionsDoor,
             prefs.addressLine, prefs.addressPlace, prefs.extensionsAtAddress,
             prefs.paneToolbars, prefs.splitView) = saved
        }
        let command = try XCTUnwrap(Command.named(Command.extensions))

        extensions.installFolder(at: source, confirm: false)
        for _ in 0..<500 where extensions.contexts[id] == nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(extensions.contexts[id])
        let first = try XCTUnwrap(browser.active)
        first.show(InternalPage(.history))
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        window.orderBack(nil)

        let key = Extensions.menuKey(browser)

        // Pinless window, extensions at the address, button hidden (bareFoot == false).
        prefs.tabsLayout = .left
        prefs.hidesExtensionsDoor = true
        prefs.addressLine = true
        prefs.addressPlace = .side
        prefs.extensionsAtAddress = true
        browser.pinless = true
        try await Task.sleep(for: .milliseconds(500))

        command.run(browser)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(extensions.menuOwner, key, "pinless with extensions at address and button hidden")
        XCTAssertEqual(window.childWindows?.count ?? 0, 1, "the list is up in pinless window")
        command.run(browser)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(extensions.menuOwner)

        // Split View with per-pane toolbars (toolbarShown == false while prefs.toolbar == true).
        browser.pinless = false
        prefs.addressPlace = .page
        prefs.paneToolbars = true
        prefs.splitView = true
        browser.newTab()
        let second = try XCTUnwrap(browser.tabs.last)
        second.show(InternalPage(.history))
        browser.pair(second, with: first, onLeft: false)
        browser.focusPane(first)
        XCTAssertTrue(browser.paneToolbarsShown)
        try await Task.sleep(for: .milliseconds(500))

        command.run(browser)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(extensions.menuOwner, key, "split view with per-pane toolbars and button hidden")
        XCTAssertEqual(window.childWindows?.count ?? 0, 1, "the list is up with per-pane toolbars")
        command.run(browser)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(extensions.menuOwner)
    }
}
