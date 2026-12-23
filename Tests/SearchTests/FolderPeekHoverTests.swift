import AppKit
import XCTest
@testable import Search

/// The pointer going from one folded folder's heading to the next
/// (FolderPeek.hover): each heading's list comes, whatever becomes of the
/// one before it.
@MainActor
final class FolderPeekHoverTests: XCTestCase {
    private var browser: Browser!
    private var window: NSWindow!
    private var restorePreferences: (() -> Void)?
    /// Two folded groups, and the views behind their headings.
    private var groups: [UUID] = []
    private var headings: [NSView] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let previous = (prefs.sidebar, prefs.usesTabGroups, prefs.pinFolderPeek)
        restorePreferences = { (prefs.sidebar, prefs.usesTabGroups, prefs.pinFolderPeek) = previous }
        browser = Browser(record: WindowRecord())
        prefs.sidebar = true
        prefs.usesTabGroups = true
        prefs.pinFolderPeek = true
        for word in ["one", "two", "three"] {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://\(word).example/")!, title: word)
        }

        // Off every screen, as the tests' windows are.
        window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 400, height: 300),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        browser.window = window
        for (row, tab) in browser.tabs.suffix(2).enumerated() {
            let group = browser.addTabGroup(containing: tab)
            browser.editingGroupID = nil
            browser.toggleTabGroup(group)
            groups.append(group)
            let heading = NSView(frame: CGRect(x: 0, y: 200 - 30 * row, width: 200, height: 24))
            window.contentView?.addSubview(heading)
            headings.append(heading)
        }
        FolderPeek.testInFront = true
        rest(on: 0)
    }

    override func tearDown() async throws {
        FolderPeek.hide()
        FolderPeek.testInFront = false
        FolderPeek.testPointer = nil
        browser.closeAll()
        Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: 0))
        window.close()
        (browser, window) = (nil, nil)
        groups.removeAll()
        headings.removeAll()
        restorePreferences?()
        try await super.tearDown()
    }

    /// The pointer over a heading, as the open list's own look at it reads it.
    private func rest(on row: Int) {
        let rect = window.convertToScreen(headings[row].frame)
        FolderPeek.testPointer = NSPoint(x: rect.midX, y: rect.midY)
    }

    private func hover(_ on: Bool, _ row: Int) {
        FolderPeek.hover(on, folder: groups[row], view: headings[row], in: browser)
    }

    /// Until `folder`'s list is the one up, or two seconds have gone.
    private func shows(_ folder: UUID) async -> Bool {
        for _ in 0..<100 {
            if FolderPeek.shown == folder { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// With the first folder's list up, the pointer goes to the second and
    /// rests there. The first list goes before the second's delay is over,
    /// and took the second's with it.
    func testFromAnOpenListToTheNextFolder() async {
        hover(true, 0)
        let first = await shows(groups[0])
        XCTAssertTrue(first)

        hover(false, 0)
        rest(on: 1)
        hover(true, 1)
        let second = await shows(groups[1])
        XCTAssertTrue(second, "the second folder's list never came")
    }

    /// SwiftUI may tell the heading come to before the one left.
    func testTheHeadingLeftToldLast() async {
        rest(on: 1)
        hover(true, 1)
        hover(false, 0)
        let shown = await shows(groups[1])
        XCTAssertTrue(shown, "the first heading's leaving called off the second's list")
    }

    /// Another heading scrolled or folded out of the column.
    func testAnotherHeadingGone() async {
        rest(on: 1)
        hover(true, 1)
        FolderPeek.gone(groups[0], from: browser)
        let shown = await shows(groups[1])
        XCTAssertTrue(shown)
    }

    /// Off a heading before its list came: none comes.
    func testLeftBeforeTheDelayNothingComes() async {
        hover(true, 0)
        hover(false, 0)
        try? await Task.sleep(for: .seconds(FolderPeek.delay + 0.2))
        XCTAssertFalse(FolderPeek.isShown)
    }

    /// Put away by a click, a key or Search going to the back: a list still
    /// waiting goes with it.
    func testHideCallsOffAListWaiting() async {
        hover(true, 0)
        FolderPeek.hide()
        try? await Task.sleep(for: .seconds(FolderPeek.delay + 0.2))
        XCTAssertFalse(FolderPeek.isShown)
    }
}
