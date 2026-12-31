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

    private func press(_ chars: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags, in little: LittleWindow) -> Bool {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: little.windowNumber,
            context: nil, characters: chars, charactersIgnoringModifiers: chars,
            isARepeat: false, keyCode: Self.keyCode(typing: chars, or: code))!
        return little.take(event)
    }

    /// The key that types `letter` in the layout in use, as shortcuts read
    /// it: on an AZERTY Mac code 13 is z and 46 is a comma, not w and m.
    private static func keyCode(typing letter: String, or qwerty: UInt16) -> UInt16 {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let layout = KeyLayout.Layout(source) else { return qwerty }
        return (0..<128).map(UInt16.init).first { layout.type($0, modifiers: 0) == letter.lowercased() } ?? qwerty
    }

    /// A scam page asks again and again (by email, 29 Dec): the questions are
    /// over the page, never a sheet, which greyed the close button and took
    /// ⌘W; and the window goes at the first ask, its page answered no.
    func testAPageThatKeepsAskingCannotHoldItsWindow() async throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        for way in ["w", "escape", "button"] {
            let tab = Tab()
            browser.prepare(tab)
            tab.restore(url: URL(string: "about:blank")!, title: "Scam")
            LittleWindow.show(tab, for: browser, front: false)
            let little = try XCTUnwrap(LittleWindow.holding(tab.id))
            let window = try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber))
            tab.web.evaluateJavaScript("setTimeout(() => { for (;;) if (confirm('Call this number')) document.title = 'yes'; }, 0); 0", completionHandler: nil)
            for _ in 0..<200 where little.asks.first == nil { try await Task.sleep(for: .milliseconds(20)) }
            let first = try XCTUnwrap(little.asks.first, "\(way): asked over the page")
            XCTAssertEqual(first.kind, .confirm)
            XCTAssertNil(window.attachedSheet, "\(way): no sheet")
            // Answered, it asks again; the window stays as easy to close.
            little.asks.answer(first, ok: false)
            for _ in 0..<200 where little.asks.first == nil { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertNotNil(little.asks.first, "\(way): it asks again")
            XCTAssertEqual(window.standardWindowButton(.closeButton)?.isEnabled, true, way)
            switch way {
            case "w": XCTAssertTrue(press("w", 13, [.command], in: little))
            case "escape": XCTAssertTrue(press("\u{1b}", 53, [], in: little))
            default: little.close()
            }
            XCTAssertNil(LittleWindow.holding(tab.id), "\(way): the window is gone")
            XCTAssertTrue(little.asks.questions.isEmpty, "\(way): and its question with it")
            // A last question on its way as the window went.
            var late: Bool?
            little.asks.ask(PaneQuestion(tab: tab.id, host: "", message: "", kind: .confirm) { ok, _ in late = ok })
            XCTAssertEqual(late, false, way)
        }
    }

    /// Return answers, half a second on, and Escape leaves a tab of yours.
    func testReturnAndEscapeAnswerWhatItsPageAsks() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let (little, tab) = try little(over: browser, at: "https://example.com/aside")
        defer { little.close() }
        var said: [String] = []
        func ask(_ kind: PaneQuestion.Kind) {
            little.asks.ask(PaneQuestion(tab: tab.id, host: "example.com", message: "?", kind: kind) { ok, text in
                said.append("\(ok) \(text ?? "-")")
            })
        }
        ask(.confirm)
        XCTAssertTrue(press("\r", 36, [], in: little))
        XCTAssertEqual(said, [], "a Return already on its way answers nothing")
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        XCTAssertTrue(press("\r", 36, [], in: little))
        XCTAssertEqual(said, ["true -"])
        ask(.prompt("a"))
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        XCTAssertFalse(press("\r", 36, [], in: little), "a prompt's field sends itself")
        browser.dropQuestions(for: tab.id)
        XCTAssertEqual(said, ["true -", "false -"], "its page gone, answered as dismissed")
    }

    /// A question that waited behind another isn't answered by the press that
    /// answered the first, and one from the page before goes as the next comes.
    func testAWaitingQuestionTakesNoPressMeantForTheFirst() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let tab = Tab()
        browser.prepare(tab)
        tab.restore(url: URL(string: "about:blank")!, title: "Aside")
        LittleWindow.show(tab, for: browser, front: false)
        let little = try XCTUnwrap(LittleWindow.holding(tab.id))
        defer { little.close() }
        var said: [String] = []
        for name in ["first", "second"] {
            little.asks.ask(PaneQuestion(tab: tab.id, host: name, message: "?", kind: .confirm) { ok, _ in said.append("\(name) \(ok)") })
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        XCTAssertTrue(press("\r", 36, [], in: little))
        XCTAssertTrue(press("\r", 36, [], in: little))
        XCTAssertEqual(said, ["first true"])
        browser.webView(tab.web, didCommit: nil)
        XCTAssertEqual(said, ["first true", "second false"], "another page now: answered as dismissed, once")
        XCTAssertNil(little.asks.first)
    }

    /// ⌘W with a sheet over the window, a sign-in or a file chooser: the
    /// sheet is answered as cancelled, once, and the window goes.
    func testCommandWClosesTheWindowUnderItsSheet() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let (little, tab) = try little(over: browser, at: "https://example.com/aside")
        let window = try XCTUnwrap(NSApp.window(withWindowNumber: little.windowNumber))
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        // Nothing of it to see on the screen of whoever is working here.
        window.alphaValue = 0
        sheet.alphaValue = 0
        var answers: [NSApplication.ModalResponse] = []
        window.beginSheet(sheet) { answers.append($0) }
        try XCTSkipIf(sheet.sheetParent == nil, "no sheet without a screen")
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: sheet.windowNumber, context: nil, characters: "w", charactersIgnoringModifiers: "w",
            isARepeat: false, keyCode: Self.keyCode(typing: "w", or: 13)))
        XCTAssertNil(LittleWindow.handle(event), "taken, not left to the browser's window behind")
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(answers, [.cancel])
        XCTAssertNil(LittleWindow.holding(tab.id), "the window is gone")
    }

    /// A page can hand over millions of letters: cut, not laid out.
    func testAnEndlessMessageIsCut() {
        let question = PaneQuestion(tab: UUID(), host: "", message: "a" + String(repeating: "\u{301}", count: 1_000_000), kind: .alert) { _, _ in }
        XCTAssertEqual(question.message.unicodeScalars.count, PaneQuestion.longest + 1)
        XCTAssertEqual(PaneQuestion(tab: UUID(), host: "", message: "Leave?", kind: .confirm) { _, _ in }.message, "Leave?")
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
            if let mark = browser.bookmarks.bookmark(for: address) { browser.bookmarks.remove(mark.id) }
        }

        XCTAssertEqual(browser.bookmarkWithoutCard(tab), "Bookmarked")
        XCTAssertNotNil(browser.bookmarks.bookmark(for: address))
        XCTAssertEqual(browser.bookmarkWithoutCard(tab), "Already a bookmark")
        XCTAssertNil(browser.bookmarkCard, "no card opens in the browser window behind")
    }
}
