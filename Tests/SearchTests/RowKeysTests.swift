import AppKit
import XCTest
@testable import Search

/// Settings › The ⌘T field › Row numbers while ⌘ is held: ⌘ held alone over
/// Search Tabs or the new tab field numbers the rows after a moment, ⌘N takes row N, and a
/// chord puts the numbers away. No window is drawn.
@MainActor
final class RowKeysTests: XCTestCase {
    private var undo: [() -> Void] = []
    private var browser: Browser!
    private var home: Search.Tab!
    private var held: NSEvent.ModifierFlags = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        set(\.rowKeys, true)
        set(\.floatingNewTab, true)
        set(\.newTabsArePrivate, false)
        set(\.addressLine, false)
        let delay = Browser.rowNumbersDelay
        let heldNow = Browser.heldNow
        undo.append {
            Browser.rowNumbersDelay = delay
            Browser.heldNow = heldNow
        }
        Browser.rowNumbersDelay = 0.05
        Browser.heldNow = { [unowned self] in held }
        browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let pages = (1...3).map { tab(URL(string: "http://127.0.0.1:9/page\($0)")!) }
        home = pages[0]
        browser.showRow(pages, active: home.id)
    }

    override func tearDown() async throws {
        browser.hideRowNumbers()
        let empty = tab()
        browser.showRow([empty], active: empty.id)
        browser.closeAll()
        browser = nil
        home = nil
        undo.reversed().forEach { $0() }
        undo = []
    }

    private func set<Value>(_ path: ReferenceWritableKeyPath<Preferences, Value>, _ value: Value) {
        let was = Shared.prefs[keyPath: path]
        undo.append { Shared.prefs[keyPath: path] = was }
        Shared.prefs[keyPath: path] = value
    }

    private func tab(_ url: URL? = nil) -> Search.Tab {
        let tab = Search.Tab(configuration: Web.configuration(space: Spaces.current))
        if let url { tab.restore(url: url, title: "Page") }
        return tab
    }

    private func key(_ character: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = .command) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                         context: nil, characters: character, charactersIgnoringModifiers: character,
                         isARepeat: false, keyCode: code)!
    }

    private func wait(_ seconds: TimeInterval = 0.15) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func testIsOffByDefaultAndFindable() {
        let saved = Store.settings.object(forKey: "field.rowKeys")
        defer { Store.settings.set(saved, forKey: "field.rowKeys") }
        Store.settings.removeObject(forKey: "field.rowKeys")
        let prefs = Preferences()
        XCTAssertFalse(prefs.rowKeys)
        XCTAssertTrue(SettingsIndex.find("raycast").contains { $0.id == "field.rowKeys" })
        XCTAssertTrue(SettingsIndex.apply("field.rowKeys", true, to: prefs))
        XCTAssertTrue(Preferences().rowKeys)
    }

    func testTheDigitsAreTheRowsOnlyWhileTheListIsUp() {
        XCTAssertFalse(browser.rowKeysLive, "no field: ⌘1–⌘9 switch tabs")
        browser.summon()
        XCTAssertFalse(browser.offers.isEmpty)
        XCTAssertTrue(browser.rowKeysLive)
        Shared.prefs.rowKeys = false
        XCTAssertFalse(browser.rowKeysLive, "off: as before")
        Shared.prefs.rowKeys = true
        browser.dismiss()
        XCTAssertFalse(browser.rowKeysLive, "the field put away")
        browser.launch()
        XCTAssertTrue(browser.rowKeysLive, "⌘T's list")
    }

    func testCommandNTakesRowN() throws {
        browser.summon()
        let second = try XCTUnwrap(browser.offers.dropFirst().first?.tab)
        browser.takeRow(2)
        XCTAssertEqual(browser.activeID, second)
        XCTAssertFalse(browser.editing)
    }

    func testANumberPastTheRowsDoesNothing() {
        browser.summon()
        let count = browser.offers.count
        browser.takeRow(count + 1)
        XCTAssertEqual(browser.activeID, home.id)
        XCTAssertTrue(browser.editing)
    }

    func testCommandHeldAloneShowsTheNumbersAfterAMoment() {
        browser.summon()
        held = .command
        browser.rowKeysFlags(.command)
        XCTAssertNil(browser.rowNumber(0), "not at once")
        wait()
        XCTAssertEqual(browser.rowNumber(0), 1)
        XCTAssertEqual(browser.rowNumber(1), 2)
        XCTAssertNil(browser.rowNumber(9), "nine at most")
        browser.rowKeysFlags([])
        XCTAssertNil(browser.rowNumber(0), "⌘ let go of")
    }

    func testAQuickChordNeverFlashesThem() {
        browser.summon()
        held = .command
        browser.rowKeysFlags(.command)
        browser.rowKeysKeyDown(key("c", 8))
        wait()
        XCTAssertNil(browser.rowNumber(0), "⌘C")
        held = []
        browser.rowKeysFlags(.command)
        wait()
        XCTAssertNil(browser.rowNumber(0), "let go of before the wait was over")
        held = [.command, .shift]
        browser.rowKeysFlags([.command, .shift])
        wait()
        XCTAssertNil(browser.rowNumber(0), "⇧⌘")
    }

    func testTheyStayWhileCommandKWalks() {
        held = .command
        browser.rowKeysKeyDown(key("k", 40))
        browser.summon()
        wait()
        XCTAssertEqual(browser.rowNumber(0), 1, "⌘ still down after ⌘K")
        browser.rowKeysKeyDown(key("k", 40))
        browser.stepSummon()
        XCTAssertEqual(browser.rowNumber(0), 1, "⌘K again walks, the numbers stay")
        browser.rowKeysKeyDown(key("l", 37))
        XCTAssertNil(browser.rowNumber(0), "⌘L is a chord")
    }
}
