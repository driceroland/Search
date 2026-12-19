import AppKit
import SwiftUI
import XCTest
@testable import Search

/// ⌘L over a peek shows the peek's address (idea 691), and the field it
/// raises is drawn where the peek panel can't cover it: with Split View on
/// and the field not set to the middle of the window, the pane's field sat
/// under the peek, out of sight.
@MainActor
final class PeekAddressTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let under = URL(string: "https://under.example/reading")!
    private let peeked = URL(string: "https://peek.example/story")!

    /// A page in front and a peek over it, with the field as `splitView`,
    /// `fieldOnWindow`, `addressLine` and `peekStays` leave it.
    private func peeking(
        splitView: Bool = true,
        fieldOnWindow: Bool = false,
        addressLine: Bool = false,
        peekStays: Bool = false
    ) throws -> (Browser, Search.Tab, Search.Tab, () -> Void) {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let before = (prefs.splitView, prefs.fieldOnWindow, prefs.addressLine, prefs.peekStays)
        prefs.splitView = splitView
        prefs.fieldOnWindow = fieldOnWindow
        prefs.addressLine = addressLine
        prefs.peekStays = peekStays
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.go(to: under)
        browser.peek(peeked, from: tab)
        let peek = try XCTUnwrap(browser.peekTab)
        XCTAssertTrue(browser.peekInFront)
        return (browser, tab, peek, {
            browser.closeAll()
            (prefs.splitView, prefs.fieldOnWindow, prefs.addressLine, prefs.peekStays) = before
        })
    }

    func testCommandLShowsThePeeksAddress() throws {
        let (browser, _, _, done) = try peeking()
        defer { done() }
        browser.edit()
        XCTAssertEqual(browser.typed, peeked.absoluteString)
        XCTAssertTrue(browser.editingPeek)
        XCTAssertFalse(browser.editingInline)
        XCTAssertTrue(browser.fieldOverPeek, "the window draws the field, above the peek panel")
        XCTAssertFalse(browser.fieldOnWindow, "the setting itself is still off")
    }

    func testCommandLOverAPeekWithTheAddressLineTypesThere() throws {
        let (browser, _, _, done) = try peeking(addressLine: true)
        defer { done() }
        XCTAssertTrue(browser.addressLineInSight)
        browser.edit()
        XCTAssertEqual(browser.typed, peeked.absoluteString)
        XCTAssertTrue(browser.editingInline)
        XCTAssertFalse(browser.fieldOverPeek, "the line is outside the peek, and keeps the field")
    }

    func testCommandLOverAPeekWithTheAddressLineOutOfSight() throws {
        let (browser, _, _, done) = try peeking(addressLine: true)
        defer { done() }
        browser.folded = true
        XCTAssertFalse(browser.addressLineInSight)
        browser.edit()
        XCTAssertEqual(browser.typed, peeked.absoluteString)
        XCTAssertFalse(browser.editingInline)
        XCTAssertTrue(browser.fieldOverPeek)
    }

    func testCommandLOverAPeekWithSplitViewOff() throws {
        let (browser, _, _, done) = try peeking(splitView: false)
        defer { done() }
        browser.edit()
        XCTAssertEqual(browser.typed, peeked.absoluteString)
        XCTAssertTrue(browser.fieldOverPeek)
    }

    func testCommandLOverAPeekWithTheFieldOnTheWindow() throws {
        let (browser, _, _, done) = try peeking(fieldOnWindow: true)
        defer { done() }
        browser.edit()
        XCTAssertEqual(browser.typed, peeked.absoluteString)
        XCTAssertTrue(browser.fieldOnWindow)
        XCTAssertTrue(browser.fieldOverPeek)
    }

    func testCommandKOverAPeekAlsoComesAboveIt() throws {
        let (browser, _, _, done) = try peeking()
        defer { done() }
        browser.summon()
        XCTAssertTrue(browser.summoning)
        XCTAssertTrue(browser.fieldOverPeek)
        XCTAssertFalse(browser.editingPeek)
    }

    func testCommandLAgainPutsTheFieldAwayAndLeavesThePeek() throws {
        let (browser, _, _, done) = try peeking()
        defer { done() }
        browser.edit()
        browser.edit()
        XCTAssertFalse(browser.editing)
        XCTAssertFalse(browser.editingPeek)
        XCTAssertTrue(browser.peekInFront)
    }

    func testReturnTakesThePeekThereNotTheTabBehind() throws {
        let (browser, tab, peek, done) = try peeking()
        defer { done() }
        browser.edit()
        let next = URL(string: "https://peek.example/next")!
        browser.typed = next.absoluteString
        browser.submit()
        XCTAssertEqual(peek.address, next)
        XCTAssertEqual(tab.address, under, "the tab underneath stays where it was")
        XCTAssertFalse(browser.editingPeek)
        XCTAssertTrue(browser.peekInFront)
    }

    func testAHiddenPeekDoesNotTakeTheField() throws {
        let (browser, _, _, done) = try peeking(peekStays: true)
        defer { done() }
        browser.edit()
        XCTAssertTrue(browser.fieldOverPeek)
        browser.newTab()
        let other: Search.Tab = try XCTUnwrap(browser.active)
        other.go(to: URL(string: "https://other.example/second")!)
        XCTAssertFalse(browser.peekInFront)
        browser.edit()
        XCTAssertEqual(browser.typed, "https://other.example/second")
        XCTAssertFalse(browser.editingPeek)
        XCTAssertFalse(browser.fieldOverPeek)
    }

    func testTheFieldGoesWhenThePeekHides() throws {
        let (browser, _, _, done) = try peeking(peekStays: true)
        defer { done() }
        browser.edit()
        XCTAssertTrue(browser.fieldOverPeek)
        browser.newTab()
        XCTAssertFalse(browser.editing)
        XCTAssertFalse(browser.editingPeek)
    }

    func testEscapePutsTheFieldAwayBeforeThePeek() async throws {
        let (browser, _, _, done) = try peeking()
        defer { done() }
        browser.edit()
        XCTAssertTrue(browser.fieldOverPeek)
        XCTAssertNil(browser.picked)

        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        window.orderBack(nil)
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
        }
        let id = ObjectIdentifier(browser)
        for _ in 0..<50 where ContentView.keyHooks[id] == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        let take = try XCTUnwrap(ContentView.keyHooks[id])

        func escape() throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false,
                keyCode: 53
            ))
        }

        XCTAssertNil(take(try escape()), "Escape is taken by the field over the peek")
        XCTAssertFalse(browser.editing, "the field goes first")
        XCTAssertTrue(browser.peekInFront, "the peek stays")
        XCTAssertNil(take(try escape()))
        XCTAssertFalse(browser.peekInFront, "the next Escape puts the peek away")
    }

    func testTheFieldGoesWhenThePeekCloses() throws {
        let (browser, _, _, done) = try peeking()
        defer { done() }
        browser.edit()
        XCTAssertTrue(browser.fieldOverPeek)
        browser.closePeek()
        XCTAssertFalse(browser.editing)
        XCTAssertFalse(browser.editingPeek)
    }
}
