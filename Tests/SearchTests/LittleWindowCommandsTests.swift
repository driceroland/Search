import AppKit
import Carbon
import XCTest
@testable import Search

/// A small window's page commands are its page's (#2548). Left to the menus,
/// they acted on the browser window's tab behind it: ⇧⌘W closed that window
/// with all its tabs, ⌘P printed its page, ⇧⌘V loaded the clipboard there.
@MainActor
final class LittleWindowCommandsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func little(over browser: Browser, at address: String) throws -> (LittleWindow, Tab) {
        let tab = Tab()
        tab.restore(url: URL(string: address)!, title: "Aside")
        LittleWindow.show(tab, for: browser, front: false)
        return (try XCTUnwrap(LittleWindow.holding(tab.id)), tab)
    }

    private func press(
        _ chars: String,
        _ code: UInt16,
        _ flags: NSEvent.ModifierFlags,
        in little: LittleWindow
    ) -> Bool {
        let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: little.windowNumber,
            context: nil,
            characters: chars,
            charactersIgnoringModifiers: chars,
            isARepeat: false,
            keyCode: Self.keyCode(typing: chars, or: code)
        )!
        return little.take(event)
    }

    /// The key that types `letter` in the layout in use, as shortcuts read
    /// it: on an AZERTY Mac code 13 is z and 46 is a comma, not w and m.
    private static func keyCode(typing letter: String, or qwerty: UInt16) -> UInt16 {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let layout = KeyLayout.Layout(source) else {
            return qwerty
        }
        return (0..<128).map(UInt16.init).first { layout.type($0, modifiers: 0) == letter.lowercased() } ?? qwerty
    }

    func testEachPageCommandHasAKeyTheSmallWindowTakes() throws {
        for id in LittleWindow.pageCommands {
            XCTAssertTrue(Command.all.contains { $0.id == id }, "\(id) is a command Settings › Shortcuts knows")
        }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let (little, _) = try little(over: browser, at: "https://example.com/aside")
        defer { little.close() }
        // Not ⇧⌘W: it closes the window (see below). ⌘P is said, on a test run.
        let pressed: [(String, UInt16, NSEvent.ModifierFlags, String)] = [
            ("p", 35, [.command], "⌘P"),
            ("f", 3, [.command], "⌘F"),
            ("d", 2, [.command], "⌘D"),
            ("p", 35, [.command, .shift], "⇧⌘P"),
            ("m", 46, [.command, .shift], "⇧⌘M"),
        ]
        for (chars, code, flags, name) in pressed {
            XCTAssertTrue(press(chars, code, flags, in: little), "\(name) is the small window's, never the menus'")
        }
    }

    func testOpenInAnotherSpaceShortcutUsesTheChevronsMenu() throws {
        let saved = Spaces.read()
        let wasOn = Shared.prefs.usesSpaces
        defer {
            Spaces.write(saved)
            Shared.prefs.usesSpaces = wasOn
        }
        Spaces.write(saved + [Space(id: UUID(), name: "Work", colour: 0)])
        Shared.prefs.usesSpaces = true
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let (little, tab) = try little(over: browser, at: "https://example.com/aside")
        defer { little.close() }

        XCTAssertTrue(press("O", 31, [.command, .shift], in: little))
        XCTAssertTrue(little.spaces.open)
        XCTAssertTrue(press("\u{f701}", 125, [], in: little))
        XCTAssertNotNil(little.spaces.marked)
        XCTAssertTrue(press("O", 31, [.command, .shift], in: little))
        XCTAssertFalse(little.spaces.open)
        XCTAssertNil(little.spaces.marked)
        XCTAssertTrue(LittleWindow.holding(tab.id) === little)

        XCTAssertTrue(press("O", 31, [.command, .shift], in: little))
        XCTAssertTrue(press("\u{1b}", 53, [], in: little))
        XCTAssertFalse(little.spaces.open)
        XCTAssertTrue(LittleWindow.holding(tab.id) === little)

        Shared.prefs.usesSpaces = false
        XCTAssertFalse(press("O", 31, [.command, .shift], in: little))
        XCTAssertFalse(little.spaces.open)

        Shared.prefs.usesSpaces = true
        let keys = ShortcutStore.shared
        keys.assign(KeyCombo("o", shift: true), to: "file.newTab")
        defer { keys.reset("file.newTab") }
        XCTAssertFalse(press("O", 31, [.command, .shift], in: little))
        XCTAssertFalse(little.spaces.open)
    }

    func testCloseWindowClosesTheSmallWindowNotTheBrowsers() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.tabs.first?.restore(url: URL(string: "https://example.com/behind")!, title: "Behind")
        let before = browser.tabs.map(\.id)
        let (little, tab) = try little(over: browser, at: "https://example.com/aside")

        XCTAssertTrue(press("w", 13, [.command, .shift], in: little))

        XCTAssertNil(LittleWindow.holding(tab.id), "⇧⌘W closes the small window")
        XCTAssertEqual(browser.tabs.map(\.id), before, "and leaves the browser window's tabs be")
    }

    func testPrintIsTheSmallWindowsPage() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let (little, tab) = try little(over: browser, at: "https://example.com/printed")
        defer { little.close() }

        little.run("file.print")

        XCTAssertEqual(LittleWindow.printed, tab.id)
    }

    func testAddThisPageKeepsTheSmallWindowsPageWithoutACard() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let address = URL(string: "https://example.com/kept-from-a-small-window")!
        let (little, tab) = try little(over: browser, at: address.absoluteString)
        defer {
            little.close()
            if let mark = browser.bookmarks.bookmark(for: address) {
                browser.bookmarks.remove(mark.id)
            }
        }

        XCTAssertEqual(browser.bookmarkWithoutCard(tab), "Bookmarked")
        XCTAssertNotNil(browser.bookmarks.bookmark(for: address))
        XCTAssertEqual(browser.bookmarkWithoutCard(tab), "Already a bookmark")
        XCTAssertNil(browser.bookmarkCard, "no card opens in the browser window behind")
    }
}
