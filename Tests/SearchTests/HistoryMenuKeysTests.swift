import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import Search

/// Show Back History and Show Forward History (#2369): no key until one is
/// given, the list a held Back or Forward shows, under that button when it
/// is on screen and from the page when it isn't, and offered in the address
/// field only when there is somewhere to go.
@MainActor
final class HistoryMenuKeysTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheCommandsHaveNoKeyUntilOneIsGiven() throws {
        let store = ShortcutStore.shared
        store.resetAll()
        defer { store.resetAll() }
        for (id, title) in [("tabs.backHistory", "Show Back History"), (
            "tabs.forwardHistory",
            "Show Forward History"
        )] {
            let command = try XCTUnwrap(Command.named(id))
            XCTAssertEqual(command.title, title)
            XCTAssertEqual(command.section, .tabs)
            XCTAssertNil(command.defaultKey)
            XCTAssertNil(store.key(for: id))
        }
        let combo = KeyCombo("[", option: true, control: true)
        store.assign(combo, to: "tabs.backHistory")
        XCTAssertEqual(store.customCommand(on: combo)?.id, "tabs.backHistory")
    }

    func testTheListOpensUnderTheButtonOrFromThePage() async throws {
        _ = NSApplication.shared
        let server = try LocalPageServer([
            "/a": .init(type: "text/html", body: "<!doctype html><title>A</title>First"),
            "/b": .init(type: "text/html", body: "<!doctype html><title>B</title>Middle"),
            "/c": .init(type: "text/html", body: "<!doctype html><title>C</title>Last"),
        ])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let a = server.url("/a"), b = server.url("/b"), c = server.url("/c")
        let tab = browser.open(a, foreground: true)
        let content = NSView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = content
        tab.web.frame = content.bounds
        content.addSubview(tab.web)
        try await waitFor(a, in: tab)
        tab.go(to: b)
        try await waitFor(b, in: tab)
        tab.go(to: c)
        try await waitFor(c, in: tab)
        tab.back()
        try await waitFor(b, in: tab)

        // Nothing drawn for the buttons: from the page's top corner.
        var shown: (titles: [String], view: NSView, point: NSPoint)?
        func show(back: Bool) async throws {
            shown = nil
            Rewind.show(tab, back: back, in: window) { menu, view, point in
                shown = (menu.items.map(\.title), view, point)
            }
            for _ in 0..<40 where shown == nil {
                try await Task.sleep(for: .milliseconds(25))
            }
        }
        func spot() -> NSPoint? {
            shown.map { $0.view.convert($0.point, to: nil) }
        }
        try await show(back: true)
        XCTAssertEqual(shown?.titles, ["A"])
        XCTAssertTrue(shown?.view === content)
        XCTAssertEqual(spot(), NSPoint(x: 8, y: content.bounds.maxY - 8))
        try await show(back: false)
        XCTAssertEqual(shown?.titles, ["C"])
        XCTAssertTrue(shown?.view === content)

        // A Back button drawn in the window: under it. Forward still has none.
        let button = NSHostingView(
            rootView: Color.clear.frame(width: 26, height: 26)
                .background(Rewind.Spot(tab: tab, back: true))
        )
        button.frame = NSRect(x: 20, y: 540, width: 26, height: 26)
        content.addSubview(button)
        button.layoutSubtreeIfNeeded()
        try await show(back: true)
        XCTAssertTrue(shown?.view is Rewind.SpotView)
        XCTAssertTrue(shown?.view.isDescendant(of: button) ?? false)
        XCTAssertEqual(spot(), NSPoint(x: 20, y: 536))
        try await show(back: false)
        XCTAssertTrue(shown?.view === content)

        // Moved out of the window, as the folded column is: the page again.
        button.frame.origin.x = -200
        try await show(back: true)
        XCTAssertTrue(shown?.view === content)

        // At the last page there is nothing ahead: no list.
        tab.forward()
        try await waitFor(c, in: tab)
        XCTAssertNil(Rewind.menu(tab, back: false, in: browser))
    }

    func testTheAddressFieldOffersThemOnlyWithSomewhereToGo() async throws {
        _ = NSApplication.shared
        let server = try LocalPageServer([
            "/a": .init(type: "text/html", body: "<!doctype html><title>A</title>First"),
            "/b": .init(type: "text/html", body: "<!doctype html><title>B</title>Second"),
        ])
        defer { server.stop() }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let saved = browser.prefs.commandBar
        browser.prefs.commandBar = true
        defer { browser.prefs.commandBar = saved }
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 800, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let a = server.url("/a"), b = server.url("/b")
        let tab = browser.open(a, foreground: true)
        window.contentView = tab.web
        try await waitFor(a, in: tab)
        XCTAssertFalse(AddressCommand.listed("back history", in: browser).contains(.menu("tabs.backHistory")))

        tab.go(to: b)
        try await waitFor(b, in: tab)
        XCTAssertTrue(AddressCommand.listed("back history", in: browser).contains(.menu("tabs.backHistory")))
        XCTAssertFalse(AddressCommand.listed("forward history", in: browser).contains(.menu("tabs.forwardHistory")))

        tab.back()
        try await waitFor(a, in: tab)
        XCTAssertTrue(AddressCommand.listed("forward history", in: browser).contains(.menu("tabs.forwardHistory")))
    }

    private func waitFor(
        _ url: URL,
        in tab: Search.Tab,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        for _ in 0..<200 {
            if tab.committed == url, !tab.web.isLoading {
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(tab.committed, url, file: file, line: line)
        XCTAssertFalse(tab.web.isLoading, file: file, line: line)
    }
}
