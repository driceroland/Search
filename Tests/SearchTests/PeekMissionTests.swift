import AppKit
import SwiftUI
import WebKit
import XCTest
@testable import Search

/// The Mission Control over the peeks: every peek in the window laid out as
/// pictures, grouped under the tab it was opened from, the stack in front
/// and the ones waiting on their tabs (PeekMission.swift, Peek.swift).
@MainActor
final class PeekMissionTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheMissionLaysOutEveryStackWithTheFrontOneFirst() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let stays = browser.prefs.peekStays
        browser.prefs.peekStays = true
        defer {
            browser.closeAllPeeks()
            browser.closeAll()
            browser.prefs.peekStays = stays
        }
        let one = browser.benchOpen(URL(string: "about:blank")!)
        let two = browser.benchOpen(URL(string: "about:blank")!)
        browser.activeID = one.id
        browser.peek(URL(string: "https://example.com/first")!, from: one)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/second")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)

        browser.activeID = two.id
        browser.peek(URL(string: "https://example.com/third")!, from: two)
        let third = try XCTUnwrap(browser.peekTab)

        browser.openPeekMission()
        XCTAssertTrue(browser.peekMission)
        var stacks = browser.peekStacks
        XCTAssertEqual(stacks.count, 2)
        XCTAssertEqual(stacks[0].owner.id, two.id)
        XCTAssertEqual(stacks[0].pages.map(ObjectIdentifier.init), [third].map(ObjectIdentifier.init))
        XCTAssertEqual(stacks[1].owner.id, one.id)
        XCTAssertEqual(stacks[1].pages.map(ObjectIdentifier.init), [first, second].map(ObjectIdentifier.init),
                       "the waiting stack keeps its order, bottom first")

        // Back on the first tab, its stack is the one in front, and the
        // waiting one is listed after it.
        browser.select(one)
        stacks = browser.peekStacks
        XCTAssertEqual(stacks.map(\.owner.id), [one.id, two.id])
        XCTAssertEqual(stacks[0].pages.map(ObjectIdentifier.init), [first, second].map(ObjectIdentifier.init))
        XCTAssertEqual(stacks[1].pages.map(ObjectIdentifier.init), [third].map(ObjectIdentifier.init))

        browser.closePeekMission()
        XCTAssertFalse(browser.peekMission)
    }

    func testRestoredNestedPeeksAreInTheWindow() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let stays = browser.prefs.peekStays
        browser.prefs.peekStays = true
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 700),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer {
            window.close(); browser.closeAllPeeks(); browser.closeAll(); browser.prefs.peekStays = stays
        }
        window.contentView = NSHostingView(rootView: PeekLayer(browser: browser).frame(width: 1000, height: 700))
        browser.window = window
        browser.welcoming = false
        browser.newsShowing = false
        let server = try LocalPageServer([
            "/one": .init(type: "text/html", body: "<!doctype html><title>one</title><p>one"),
            "/two": .init(type: "text/html", body: "<!doctype html><title>two</title><p>two"),
            "/three": .init(type: "text/html", body: "<!doctype html><title>three</title><p>three"),
        ])
        defer { server.stop() }
        let one = browser.benchOpen(server.url("/one"))
        let two = browser.benchOpen(server.url("/two"))
        browser.activeID = one.id
        browser.peek(server.url("/one"), from: one)
        let first = try XCTUnwrap(browser.peekTab)
        try await settle(first, at: "/one")
        browser.peek(server.url("/two"), from: first)
        let second = try XCTUnwrap(browser.peekTab)
        try await settle(second, at: "/two")

        browser.activeID = two.id
        browser.peek(server.url("/three"), from: two)
        let third = try XCTUnwrap(browser.peekTab)
        try await settle(third, at: "/three")
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(50)) }

        browser.select(one)
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(browser.peekTab === second)
        XCTAssertNotNil(first.built?.window, "the nested page under the top is back in the window")
        XCTAssertNotNil(second.built?.window, "the top nested page is back in the window")
        XCTAssertTrue(first.painted)
        XCTAssertTrue(second.painted)
    }

    func testNestedPeekLoadsInContentView() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 700),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
            browser.closeAllPeeks()
            browser.closeAll()
        }
        browser.window = window
        window.contentView = NSHostingView(rootView: ContentView(browser: browser))
        let server = try LocalPageServer([
            "/one": .init(type: "text/html", body: """
                <!doctype html><title>one</title>
                <a id="out" href="/two" target="_blank"
                   style="display:block;margin:200px 0 0;width:200px;height:60px">open</a>
                """),
            "/two": .init(type: "text/html", body: "<!doctype html><title>two</title><p>two"),
        ])
        defer { server.stop() }
        let tab = browser.benchOpen(server.url("/one"))
        browser.activeID = tab.id
        try await Task.sleep(for: .milliseconds(400))
        browser.select(tab)
        browser.peek(server.url("/one"), from: tab)
        let first = try XCTUnwrap(browser.peekTab)
        try await settle(first, at: "/one")
        let located = try await first.web.evaluateJavaScript("""
            (() => { const r = document.getElementById('out').getBoundingClientRect();
                     return [r.x + r.width / 2, r.y + r.height / 2] })()
            """) as? [Double]
        let point = try XCTUnwrap(located)
        XCTAssertTrue(PageHands.click(first.web, at: point))
        for _ in 0..<200 where browser.peekTab === first {
            try await Task.sleep(for: .milliseconds(25))
        }
        let second = try XCTUnwrap(browser.peekTab)
        try await settle(second, at: "/two")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNotNil(second.built?.window, "the nested peek is in the window")
        XCTAssertTrue(second.painted, "the nested peek painted")
        XCTAssertTrue(first.painted)
        XCTAssertNotNil(first.built?.window)
    }

    /// #2798: after Close All Peeks, the next peek opened came up with its
    /// buttons and no page: the layer still held it as one being closed.
    func testAPeekOpenedAfterCloseAllPeeksIsSeen() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 700),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let reduced = Motion.testReduceMotion
        Motion.testReduceMotion = false
        defer {
            Motion.testReduceMotion = reduced
            window.close(); browser.closeAllPeeks(); browser.closeAll()
        }
        let host = NSHostingView(rootView: PeekLayer(browser: browser).frame(width: 1000, height: 700))
        window.contentView = host
        window.orderFrontRegardless()
        browser.window = window
        browser.welcoming = false
        browser.newsShowing = false
        let server = try LocalPageServer(["/one": .init(type: "text/html", body: "<!doctype html><title>one</title><p>one")])
        defer { server.stop() }
        let tab = browser.benchOpen(server.url("/one"))
        browser.activeID = tab.id
        browser.peek(server.url("/one"), from: tab)
        try await settle(try XCTUnwrap(browser.peekTab), at: "/one")
        browser.openPeekMission()
        try await Task.sleep(for: .milliseconds(600))
        // Close All Peeks, beside Back to peek along the top.
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 570, y: 700 - 30), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)))
            try await Task.sleep(for: .milliseconds(20))
        }
        for _ in 0..<100 where browser.peekTab != nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(browser.peekTab, "the button was pressed (still laid out: \(browser.peekMission))")
        try await Task.sleep(for: .milliseconds(400))

        browser.peek(server.url("/one"), from: tab)
        let next = try XCTUnwrap(browser.peekTab)
        try await settle(next, at: "/one")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(try seen(XCTUnwrap(next.built)), 1, accuracy: 0.01, "the page is drawn, not only its buttons")
    }

    /// How much of `view` shows through everything holding it.
    private func seen(_ view: NSView) -> CGFloat {
        var alpha: CGFloat = 1
        var layer = view.layer
        while let one = layer { alpha *= CGFloat(one.opacity); layer = one.superlayer }
        return alpha
    }

    func testABlankWindowOpensNoMission() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAllPeeks(); browser.closeAll() }
        browser.openPeekMission()
        XCTAssertFalse(browser.peekMission)
        XCTAssertTrue(browser.peekStacks.isEmpty)
    }

    func testPickingAPageUnderTheTopBringsItForwardAndKeepsTheRest() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAllPeeks(); browser.closeAll() }
        let tab = browser.benchOpen(URL(string: "about:blank")!)
        browser.peek(URL(string: "https://example.com/first")!, from: tab)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/second")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/third")!, from: second)
        let third = try XCTUnwrap(browser.peekTab)

        browser.openPeekMission()
        XCTAssertTrue(browser.peekMission)
        browser.bringPeekToFront(second)

        XCTAssertFalse(browser.peekMission)
        XCTAssertTrue(browser.peekTab === second)
        XCTAssertEqual(browser.peekBelow.map(ObjectIdentifier.init), [first, third].map(ObjectIdentifier.init),
                       "the pages that were over it go under it, their order kept")
        XCTAssertEqual(browser.peekFrom, tab.id)
        XCTAssertTrue(browser.allPeekPages.contains { $0 === first })
        XCTAssertTrue(browser.allPeekPages.contains { $0 === third })
    }

    func testPickingAWaitingPeekSwitchesToItsTabAndBringsItForward() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let stays = browser.prefs.peekStays
        browser.prefs.peekStays = true
        defer {
            browser.closeAllPeeks()
            browser.closeAll()
            browser.prefs.peekStays = stays
        }
        let one = browser.benchOpen(URL(string: "about:blank")!)
        let two = browser.benchOpen(URL(string: "about:blank")!)
        browser.activeID = one.id
        browser.peek(URL(string: "https://example.com/first")!, from: one)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/second")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)

        browser.activeID = two.id
        browser.peek(URL(string: "https://example.com/third")!, from: two)
        let third = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/fourth")!, from: third)
        let fourth = try XCTUnwrap(browser.peekTab)

        browser.openPeekMission()
        browser.bringPeekToFront(first)

        XCTAssertFalse(browser.peekMission)
        XCTAssertEqual(browser.activeID, one.id, "the tab the peek waited on comes forward")
        XCTAssertEqual(browser.peekFrom, one.id)
        XCTAssertTrue(browser.peekTab === first)
        XCTAssertEqual(browser.peekBelow.map(ObjectIdentifier.init), [second].map(ObjectIdentifier.init))
        let waiting = try XCTUnwrap(browser.parkedPeeks[two.id])
        XCTAssertEqual(waiting.map(ObjectIdentifier.init), [third, fourth].map(ObjectIdentifier.init),
                       "the other tab's stack waits intact")
    }

    func testClosingAPeekInTheMissionKeepsTheRestOfItsStack() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAllPeeks(); browser.closeAll() }
        let tab = browser.benchOpen(URL(string: "about:blank")!)
        browser.peek(URL(string: "https://example.com/first")!, from: tab)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/second")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/third")!, from: second)
        let third = try XCTUnwrap(browser.peekTab)

        browser.openPeekMission()
        browser.removePeekPage(second)
        XCTAssertTrue(browser.peekMission, "two peeks are still there")
        XCTAssertTrue(browser.peekTab === third)
        XCTAssertEqual(browser.peekBelow.map(ObjectIdentifier.init), [first].map(ObjectIdentifier.init))
        XCTAssertFalse(browser.allPeekPages.contains { $0 === second })

        browser.removePeekPage(third)
        XCTAssertTrue(browser.peekMission, "one peek is still there")
        XCTAssertTrue(browser.peekTab === first)
        XCTAssertTrue(browser.peekBelow.isEmpty)

        browser.removePeekPage(first)
        XCTAssertFalse(browser.peekMission, "nothing left to lay out")
        XCTAssertNil(browser.peekTab)
        XCTAssertNil(browser.peekFrom)
        XCTAssertTrue(browser.allPeekPages.isEmpty)
    }

    func testClosingAWaitingPeekKeepsTheRestOfItsStack() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let stays = browser.prefs.peekStays
        browser.prefs.peekStays = true
        defer {
            browser.closeAllPeeks()
            browser.closeAll()
            browser.prefs.peekStays = stays
        }
        let one = browser.benchOpen(URL(string: "about:blank")!)
        let two = browser.benchOpen(URL(string: "about:blank")!)
        browser.activeID = one.id
        browser.peek(URL(string: "https://example.com/first")!, from: one)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/second")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)

        browser.activeID = two.id
        browser.peek(URL(string: "https://example.com/third")!, from: two)
        let third = try XCTUnwrap(browser.peekTab)
        browser.openPeekMission()

        browser.removePeekPage(second)
        XCTAssertTrue(browser.peekMission)
        XCTAssertEqual(browser.parkedPeeks[one.id]?.map(ObjectIdentifier.init), [ObjectIdentifier(first)])
        XCTAssertFalse(browser.allPeekPages.contains { $0 === second })

        browser.removePeekPage(first)
        XCTAssertTrue(browser.peekMission, "the peek in front is still there")
        XCTAssertNil(browser.parkedPeeks[one.id])
        XCTAssertTrue(browser.peekTab === third)

        browser.removePeekPage(third)
        XCTAssertFalse(browser.peekMission)
    }

    func testTheMissionPutsAwayWithoutClosingThePeek() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAllPeeks(); browser.closeAll() }
        let tab = browser.benchOpen(URL(string: "about:blank")!)
        browser.peek(URL(string: "https://example.com/first")!, from: tab)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/second")!, from: first)
        let second = try XCTUnwrap(browser.peekTab)

        browser.openPeekMission()
        browser.closeFront()
        XCTAssertFalse(browser.peekMission, "⌘W puts the Mission Control away first")
        XCTAssertTrue(browser.peekTab === second)
        XCTAssertEqual(browser.peekBelow.map(ObjectIdentifier.init), [first].map(ObjectIdentifier.init))
        XCTAssertEqual(browser.peekFrom, tab.id)
    }

    func testTheGridLaysStacksOutAcrossTheWindow() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let stays = browser.prefs.peekStays
        browser.prefs.peekStays = true
        defer {
            browser.closeAllPeeks()
            browser.closeAll()
            browser.prefs.peekStays = stays
        }
        let owners = (0..<3).map { _ in browser.benchOpen(URL(string: "about:blank")!) }
        for (index, owner) in owners.enumerated() {
            browser.activeID = owner.id
            browser.peek(URL(string: "https://example.com/\(index)")!, from: owner)
        }

        let layout = PeekMissionLayout(stacks: browser.peekStacks,
                                       size: CGSize(width: 1280, height: 800), pageRatio: 0.66)
        XCTAssertEqual(layout.stacks.count, 3)
        let cards = layout.stacks.compactMap { $0.cards.first }
        XCTAssertEqual(cards.count, 3)
        for card in cards {
            XCTAssertGreaterThanOrEqual(card.minX, 0)
            XCTAssertLessThanOrEqual(card.maxX, 1280)
            XCTAssertGreaterThanOrEqual(card.minY, 0)
            XCTAssertLessThanOrEqual(card.maxY, 800)
            XCTAssertGreaterThan(card.width, 200, "one-peek stacks sit side by side rather than in one column")
        }
        XCTAssertEqual(cards[0].midY, cards[1].midY, accuracy: 0.5, "the stacks share a row")
        XCTAssertEqual(cards[1].midY, cards[2].midY, accuracy: 0.5)
        XCTAssertLessThan(cards[0].maxX, cards[1].minX)
        XCTAssertLessThan(cards[1].maxX, cards[2].minX)
        for stack in layout.stacks {
            let card = try XCTUnwrap(stack.cards.first)
            XCTAssertEqual(stack.headerWidth, card.width, accuracy: 0.5)
            XCTAssertLessThanOrEqual(stack.header.y + PeekMissionLayout.headerHeight, card.minY)
            XCTAssertGreaterThanOrEqual(stack.header.y, 0)
            XCTAssertLessThanOrEqual(stack.header.y + PeekMissionLayout.headerHeight, 800)
        }
    }

    func testTheGridWrapsStacksAndKeepsEveryCardInsideTheWindow() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let stays = browser.prefs.peekStays
        browser.prefs.peekStays = true
        defer {
            browser.closeAllPeeks()
            browser.closeAll()
            browser.prefs.peekStays = stays
        }
        let one = browser.benchOpen(URL(string: "about:blank")!)
        browser.activeID = one.id
        var top = one
        for index in 0..<4 {
            browser.peek(URL(string: "https://example.com/one-\(index)")!, from: top)
            top = try XCTUnwrap(browser.peekTab)
        }
        let oneTop = top
        let two = browser.benchOpen(URL(string: "about:blank")!)
        browser.activeID = two.id
        top = two
        for index in 0..<2 {
            browser.peek(URL(string: "https://example.com/two-\(index)")!, from: top)
            top = try XCTUnwrap(browser.peekTab)
        }
        let twoTop = top

        let size = CGSize(width: 1180, height: 760)
        let layout = PeekMissionLayout(stacks: browser.peekStacks, size: size, pageRatio: 0.66)
        XCTAssertEqual(layout.stacks.count, 2)
        XCTAssertEqual(layout.slots.count, 6)
        XCTAssertTrue(layout.stacks.first { $0.owner === two }?.pages.first === twoTop,
                      "each stack reads top of the peek first")
        XCTAssertTrue(layout.stacks.first { $0.owner === one }?.pages.first === oneTop)
        var placed: [CGRect] = []
        for stack in layout.stacks {
            XCTAssertEqual(stack.pages.count, stack.cards.count)
            for (page, card) in zip(stack.pages, stack.cards) {
                XCTAssertGreaterThanOrEqual(card.minX, 0)
                XCTAssertLessThanOrEqual(card.maxX, size.width)
                XCTAssertGreaterThanOrEqual(card.minY, 0)
                XCTAssertLessThanOrEqual(card.maxY, size.height)
                let slot = try XCTUnwrap(layout.slots[page.id])
                XCTAssertEqual(slot.preview.minX, card.minX + PeekMissionLayout.cardPad, accuracy: 0.01)
                XCTAssertEqual(slot.preview.minY, card.minY + PeekMissionLayout.cardPad, accuracy: 0.01)
                XCTAssertEqual(slot.preview.width, layout.previewSize.width, accuracy: 0.01)
                XCTAssertEqual(slot.preview.height, layout.previewSize.height, accuracy: 0.01)
                placed.append(card)
            }
        }
        for i in placed.indices {
            for j in placed.indices where j > i {
                XCTAssertFalse(placed[i].insetBy(dx: 0.5, dy: 0.5).intersects(placed[j].insetBy(dx: 0.5, dy: 0.5)),
                               "cards do not overlap: \(placed[i]) and \(placed[j])")
            }
        }
        let rowTops = Set(placed.map { ($0.minY * 2).rounded() })
        XCTAssertGreaterThan(rowTops.count, 1, "the two stacks need more than one row at this size")
        let oneRow = try XCTUnwrap(layout.stacks.first { $0.owner === one }?.cards.map(\.minY))
        XCTAssertEqual(Set(oneRow.map { ($0 * 2).rounded() }).count, 1, "one stack's cards share rows")
    }

    func testTheGridKeepsReadableCardsAndScrollsWhenTooManyPeeks() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAllPeeks(); browser.closeAll() }
        let owner = browser.benchOpen(URL(string: "about:blank")!)
        browser.activeID = owner.id
        var top = owner
        for index in 0..<18 {
            browser.peek(URL(string: "https://example.com/\(index)")!, from: top)
            top = try XCTUnwrap(browser.peekTab)
        }
        let size = CGSize(width: 1280, height: 800)
        let fitting = PeekMissionLayout(stacks: browser.peekStacks, size: size, pageRatio: 0.66)
        XCTAssertEqual(fitting.stacks.first?.cards.count, 18)
        XCTAssertEqual(fitting.maxScroll, 0, "eighteen peeks fit a 1280×800 window")
        XCTAssertGreaterThanOrEqual(fitting.previewSize.width, 176 - PeekMissionLayout.cardPad * 2)
        let fittingHeaderY = try XCTUnwrap(fitting.stacks.first?.header.y)
        XCTAssertGreaterThan(fittingHeaderY, PeekMissionLayout.topSpace, "a fitting grid is centred in the window")

        for index in 18..<36 {
            browser.peek(URL(string: "https://example.com/\(index)")!, from: top)
            top = try XCTUnwrap(browser.peekTab)
        }
        let overflowing = PeekMissionLayout(stacks: browser.peekStacks, size: size, pageRatio: 0.66)
        let cards = try XCTUnwrap(overflowing.stacks.first?.cards)
        XCTAssertEqual(cards.count, 36)
        XCTAssertGreaterThan(overflowing.maxScroll, 0, "the grid scrolls instead of running off the bottom")
        XCTAssertEqual(overflowing.stacks.first?.header.y, PeekMissionLayout.topSpace,
                       "an overflowing grid starts at the top for scrolling")
        XCTAssertGreaterThan(cards.map(\.maxY).max() ?? 0, size.height,
                             "the lower rows extend past the visible window, to be scrolled to")
        for card in cards {
            XCTAssertGreaterThanOrEqual(card.width, 176 - 0.01, "cards stop shrinking at a readable width")
            XCTAssertGreaterThanOrEqual(card.minX, 0)
            XCTAssertLessThanOrEqual(card.maxX, size.width)
        }
    }

    func testClosingAllPeeksFromTheMissionLeavesTheTabs() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        let stays = browser.prefs.peekStays
        browser.prefs.peekStays = true
        defer {
            browser.closeAllPeeks()
            browser.closeAll()
            browser.prefs.peekStays = stays
        }
        let one = browser.benchOpen(URL(string: "about:blank")!)
        let two = browser.benchOpen(URL(string: "about:blank")!)
        browser.activeID = one.id
        browser.peek(URL(string: "https://example.com/first")!, from: one)
        let first = try XCTUnwrap(browser.peekTab)
        browser.peek(URL(string: "https://example.com/second")!, from: first)
        browser.activeID = two.id
        browser.peek(URL(string: "https://example.com/third")!, from: two)
        browser.openPeekMission()
        XCTAssertTrue(browser.peekMission)
        XCTAssertEqual(browser.allPeekPages.count, 3)
        let openTabs = browser.tabs.map(\.id)

        browser.closeAllPeeks()
        XCTAssertFalse(browser.peekMission, "nothing is left to lay out")
        XCTAssertTrue(browser.allPeekPages.isEmpty)
        XCTAssertNil(browser.peekTab)
        XCTAssertNil(browser.peekFrom)
        XCTAssertTrue(browser.parkedPeeks.isEmpty)
        XCTAssertEqual(browser.tabs.map(\.id), openTabs, "the tabs the peeks came from stay open")
    }

    private func settle(_ tab: Search.Tab, at path: String) async throws {
        for _ in 0..<600 {
            if tab.painted, !tab.loading, !tab.web.isLoading,
               let done = try? await tab.web.evaluateJavaScript("location.pathname === '\(path)' && document.readyState === 'complete'"),
               done as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTFail("the page at \(path) did not finish loading")
        throw NSError(domain: "PeekMissionTests", code: 1)
    }
}
