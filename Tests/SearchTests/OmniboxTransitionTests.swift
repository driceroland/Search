import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class OmniboxTransitionTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testFloatingFieldReopensAndDismissesWithAndWithoutSplitView() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.floatingNewTab, prefs.splitView, prefs.sidebar)
        defer {
            browser.closeAll()
            prefs.floatingNewTab = saved.0
            prefs.splitView = saved.1
            prefs.sidebar = saved.2
        }
        prefs.floatingNewTab = true
        prefs.sidebar = false
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.go(to: URL(string: "about:blank")!)
        // The empty fixture has no non-empty WebKit frame to reveal it.
        tab.web.showFirstFrame()

        for splitView in [false, true] {
            prefs.splitView = splitView
            let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
                                  styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ContentView(browser: browser))
            window.orderFrontRegardless()
            defer {
                ContentView.forget(browser)
                window.contentView = nil
                window.close()
            }
            try await Task.sleep(for: .milliseconds(400))
            let count = browser.tabs.count
            for _ in 0..<2 {
                browser.launch()
                try await Task.sleep(for: .milliseconds(600))
                XCTAssertTrue(browser.launching)
                XCTAssertEqual(browser.tabs.count, count)
                XCTAssertEqual(browser.activeID, tab.id)
                let content = try XCTUnwrap(window.contentView)
                let field = try XCTUnwrap(addressField(in: content))
                let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
                XCTAssertTrue(window.firstResponder === editor)

                browser.dismiss()
                try await Task.sleep(for: .milliseconds(400))
                XCTAssertFalse(browser.launching)
                XCTAssertNil(addressField(in: content))
                XCTAssertTrue(window.firstResponder === tab.web)
                let point = tab.web.convert(NSPoint(x: tab.web.bounds.midX, y: tab.web.bounds.midY), to: content.superview)
                let hit = content.hitTest(point)
                XCTAssertTrue(hit === tab.web || hit?.isDescendant(of: tab.web) == true,
                              "The mounted, empty omnibox must not intercept page clicks (split: \(splitView))")
            }
        }
    }

    func testBlankFieldUsesTheWindowCenterWhenRequested() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.fieldOnWindow, prefs.splitView, prefs.sidebar, prefs.sidePosition, prefs.cards, prefs.sideWidth)
        defer {
            browser.closeAll()
            (prefs.fieldOnWindow, prefs.splitView, prefs.sidebar, prefs.sidePosition, prefs.cards, prefs.sideWidth) = saved
        }
        prefs.fieldOnWindow = false
        prefs.splitView = true
        prefs.sidebar = true
        prefs.cards = false
        prefs.sideWidth = 232
        browser.folded = false
        browser.newTab()

        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1200, height: 800),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: ContentView(browser: browser))
        window.contentView = content
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
        }

        func fieldFrame() throws -> CGRect {
            let field = try XCTUnwrap(addressField(in: content))
            return field.convert(field.bounds, to: content)
        }

        for side in [SidebarPosition.left, .right] {
            prefs.sidePosition = side
            prefs.fieldOnWindow = false
            try await Task.sleep(for: .milliseconds(450))
            let pageField = try fieldFrame()
            let offset = (side == .left ? prefs.columnWidth : -prefs.columnWidth) / 2
            XCTAssertEqual(pageField.midX, content.bounds.midX + offset, accuracy: 2)

            prefs.fieldOnWindow = true
            try await Task.sleep(for: .milliseconds(450))
            let windowField = try fieldFrame()
            XCTAssertEqual(windowField.midX, content.bounds.midX, accuracy: 2)
            XCTAssertEqual(windowField.midY, pageField.midY, accuracy: 2)

            // The starter page still follows #2815's continuous inset.
            // Unlike the field over a page, it must not sit over the sidebar.
            for width: CGFloat in [440, 310, 232] {
                prefs.sideWidth = width
                try await Task.sleep(for: .milliseconds(260))
                let inset = Omnibox.columnInset(window: content.bounds.width,
                                                column: prefs.laidColumnWidth)
                let expected = content.bounds.midX + (side == .left ? inset / 2 : -inset / 2)
                let frame = try fieldFrame()
                XCTAssertEqual(frame.midX, expected, accuracy: 2,
                               "Blank field retains the native continuous sidebar clearance")
                XCTAssertEqual(frame.midY, windowField.midY, accuracy: 2)
                if width == 440 { XCTAssertGreaterThan(abs(frame.midX - content.bounds.midX), 30) }
            }
        }

        browser.newTab()
        try await Task.sleep(for: .milliseconds(400))
        let field = try XCTUnwrap(addressField(in: content))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertTrue(window.firstResponder === editor)
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                characters: "q", charactersIgnoringModifiers: "q", isARepeat: false, keyCode: 12))
        editor.keyDown(with: key)
        XCTAssertEqual(browser.typed, "q")

        let page = try XCTUnwrap(browser.active)
        page.go(to: try XCTUnwrap(URL(string: "about:blank")))
        browser.startSplit()
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertTrue(browser.active?.isBlank == true && browser.activeSplit != nil)
        let left = page.web.convert(page.web.bounds, to: content)
        let right = try fieldFrame()
        XCTAssertGreaterThan(right.midX, content.bounds.midX + 30)
        XCTAssertEqual(right.midX, (left.maxX + content.bounds.maxX - prefs.columnWidth) / 2, accuracy: 8)
    }

    func testWindowCentredFloatingModesKeepTheirCaretWhenTheListChanges() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.floatingNewTab, prefs.floatingAddressOnCommand, prefs.fieldOnWindow,
                     prefs.homeTiles, prefs.splitView, prefs.sidebar, prefs.addressLine)
        defer {
            browser.closeAll()
            (prefs.floatingNewTab, prefs.floatingAddressOnCommand, prefs.fieldOnWindow,
             prefs.homeTiles, prefs.splitView, prefs.sidebar, prefs.addressLine) = saved
        }
        prefs.floatingNewTab = true
        prefs.floatingAddressOnCommand = true
        prefs.fieldOnWindow = true
        prefs.homeTiles = false
        prefs.sidebar = false
        prefs.addressLine = true
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.go(to: URL(string: "about:blank#field")!)
        tab.web.showFirstFrame()

        for splitView in [false, true] {
            prefs.splitView = splitView
            let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1200, height: 800),
                                  styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: ContentView(browser: browser))
            window.contentView = host
            window.orderFrontRegardless()
            defer {
                ContentView.forget(browser)
                window.contentView = nil
                window.close()
            }
            try await Task.sleep(for: .milliseconds(380))
            if splitView {
                browser.startSplit()
                let paired = try XCTUnwrap(browser.active)
                paired.go(to: URL(string: "about:blank#paired")!)
                paired.web.showFirstFrame()
                try await Task.sleep(for: .milliseconds(430))
                XCTAssertNotNil(browser.activeSplit)
                XCTAssertFalse(paired.isBlank)
            }
            for mode: Browser.FieldMode in [.newTab, .thisTab, .switcher] {
                switch mode {
                case .newTab: browser.launch()
                case .thisTab: browser.edit()
                case .switcher: browser.summon()
                case .blank: XCTFail("Only the floating modes belong here")
                }
                try await Task.sleep(for: .milliseconds(430))
                XCTAssertEqual(browser.fieldMode, mode)
                let field = try XCTUnwrap(addressField(in: host))
                let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
                let before = field.convert(field.bounds, to: host)
                XCTAssertEqual(before.midX, host.bounds.midX, accuracy: 2)
                XCTAssertTrue(window.firstResponder === editor)
                // A real key, and the same underlying field after its list
                // changes. The address itself still owns the keystrokes.
                editor.selectAll(nil)
                let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                        timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                        characters: "q", charactersIgnoringModifiers: "q",
                                                        isARepeat: false, keyCode: 12))
                editor.keyDown(with: key)
                try await Task.sleep(for: .milliseconds(430))
                XCTAssertEqual(browser.typed, "q")
                let after = try XCTUnwrap(addressField(in: host))
                XCTAssertTrue(after === field)
                XCTAssertEqual(after.convert(after.bounds, to: host).midY, before.midY, accuracy: 2,
                               "The field must not follow the growing list")
                XCTAssertTrue(window.firstResponder === editor)
                browser.dismiss()
                try await Task.sleep(for: .milliseconds(370))
                XCTAssertNil(addressField(in: host))
            }
            browser.edit(inAddressLine: true)
            try await Task.sleep(for: .milliseconds(420))
            XCTAssertTrue(browser.editingInline)
            XCTAssertFalse(browser.fieldOnWindow, "An address-line click stays inline")
            let inline = try XCTUnwrap(addressField(in: host))
            let editor = try XCTUnwrap(inline.currentEditor() as? NSTextView)
            XCTAssertTrue(window.firstResponder === editor)
            browser.dismiss()
            try await Task.sleep(for: .milliseconds(380))
        }
    }

    func testShortWindowScrollsTheSuggestionsRatherThanMovingTheField() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.floatingNewTab, prefs.fieldOnWindow, prefs.homeTiles, prefs.splitView, prefs.sidebar)
        defer {
            browser.closeAll()
            (prefs.floatingNewTab, prefs.fieldOnWindow, prefs.homeTiles, prefs.splitView, prefs.sidebar) = saved
        }
        prefs.floatingNewTab = true
        prefs.fieldOnWindow = true
        prefs.homeTiles = false
        prefs.splitView = false
        prefs.sidebar = false
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.go(to: URL(string: "about:blank#short")!)
        tab.web.showFirstFrame()
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 640, height: 420),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: ContentView(browser: browser))
        window.contentView = host
        window.orderFrontRegardless()
        defer { ContentView.forget(browser); window.contentView = nil; window.close() }

        try await Task.sleep(for: .milliseconds(380))
        browser.launch()
        try await Task.sleep(for: .milliseconds(430))
        let field = try XCTUnwrap(addressField(in: host))
        let before = field.convert(field.bounds, to: host)
        XCTAssertLessThanOrEqual(before.width, 560)
        let rows = (0..<18).map {
            Suggestion(key: "Page \($0)", title: "", url: URL(string: "about:blank#row-\($0)")!, kind: .known)
        }
        browser.typing.offers = rows
        browser.picked = 0
        try await Task.sleep(for: .milliseconds(430))
        func resultsScroll(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView,
               let document = scroll.documentView,
               document.bounds.height > scroll.contentSize.height + 100,
               scroll.bounds.width > 350, scroll.bounds.width <= 560 {
                return scroll
            }
            return view.subviews.lazy.compactMap(resultsScroll).first
        }
        let scroll = try XCTUnwrap(resultsScroll(in: host), "A long list has a visible scroll area in a short window")
        let top = scroll.documentVisibleRect.minY
        browser.picked = rows.count - 1
        try await Task.sleep(for: .milliseconds(430))
        XCTAssertGreaterThan(abs(scroll.documentVisibleRect.minY - top), 50, "The selected last row is scrolled into view")
        let after = try XCTUnwrap(addressField(in: host))
        XCTAssertTrue(after === field)
        XCTAssertEqual(after.convert(after.bounds, to: host).midY, before.midY, accuracy: 2)
        XCTAssertTrue(window.firstResponder === after.currentEditor())
    }

    /// A Stage Manager-sized window or a very wide sidebar used to push the
    /// field beside it and leave some/all of the column outside the cover.
    /// Measure the actual NSTextField and full-window cursor ground through
    /// live resizes, including when the sidebar is on the other side.
    func testWholeWindowFieldAndCoverStayCentredAcrossSidebarAndWindowResizes() async throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.floatingNewTab, prefs.fieldOnWindow, prefs.homeTiles, prefs.splitView,
                     prefs.sidebar, prefs.sideWidth, prefs.sidePosition, prefs.arcSidebar)
        defer {
            browser.closeAll()
            (prefs.floatingNewTab, prefs.fieldOnWindow, prefs.homeTiles, prefs.splitView,
             prefs.sidebar, prefs.sideWidth, prefs.sidePosition, prefs.arcSidebar) = saved
        }
        prefs.floatingNewTab = true
        prefs.fieldOnWindow = true
        prefs.homeTiles = false
        prefs.splitView = true
        prefs.sidebar = true
        prefs.arcSidebar = true
        prefs.sideWidth = 232
        browser.folded = false
        browser.newTab()
        let tab = try XCTUnwrap(browser.active)
        tab.go(to: URL(string: "about:blank#window-centre")!)
        tab.web.showFirstFrame()
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 1180, height: 650),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: ContentView(browser: browser))
        window.contentView = host
        window.orderFrontRegardless()
        defer { ContentView.forget(browser); window.contentView = nil; window.close() }
        try await Task.sleep(for: .milliseconds(430))
        browser.launch()
        try await Task.sleep(for: .milliseconds(430))

        func grounds(in view: NSView) -> [CursorGroundView] {
            (view as? CursorGroundView).map { [$0] } ?? view.subviews.flatMap(grounds)
        }
        func assertCentre(cover: Bool, label: String) throws {
            let field = try XCTUnwrap(addressField(in: host), label)
            let actual = field.convert(field.bounds, to: host)
            XCTAssertEqual(actual.midX, host.bounds.midX, accuracy: 2, label)
            XCTAssertGreaterThanOrEqual(actual.minX, 14, label)
            XCTAssertLessThanOrEqual(actual.maxX, host.bounds.maxX - 14, label)
            XCTAssertEqual(actual.width, min(Metrics.fieldWidth, host.bounds.width - 28) - 40,
                           accuracy: 4, "The editor keeps its regular horizontal inset: \(label)")
            if cover {
                let covers = grounds(in: host).map { $0.convert($0.bounds, to: host) }
                XCTAssertTrue(covers.contains { abs($0.minX - host.bounds.minX) <= 2 && abs($0.maxX - host.bounds.maxX) <= 2 },
                              "Cover spans the whole window, including the sidebar: \(label) \(covers)")
            }
        }
        for side in [SidebarPosition.left, .right] {
            prefs.sidePosition = side
            for width in [CGFloat(1180), 821, 656, 900] {
                window.setContentSize(NSSize(width: width, height: 650))
                for column in [CGFloat(232), 440, 280] {
                    prefs.sideWidth = column
                    try await Task.sleep(for: .milliseconds(430))
                    try assertCentre(cover: true, label: "\(side) window=\(width) sidebar=\(column)")
                }
            }
        }
        browser.dismiss()
        try await Task.sleep(for: .milliseconds(400))
        browser.newTab()
        try await Task.sleep(for: .milliseconds(430))
        XCTAssertTrue(browser.active?.isBlank == true)
        window.setContentSize(NSSize(width: 656, height: 650))
        prefs.sideWidth = 440
        try await Task.sleep(for: .milliseconds(430))
        // An empty tab is not a floating field. Keep #2815's sidebar
        // clearance even if its own editor must shrink in a narrow window.
        for side in [SidebarPosition.left, .right] {
            prefs.sidePosition = side
            try await Task.sleep(for: .milliseconds(430))
            let field = try XCTUnwrap(addressField(in: host))
            let actual = field.convert(field.bounds, to: host)
            let inset = Omnibox.columnInset(window: host.bounds.width, column: prefs.laidColumnWidth)
            let direction: CGFloat = side == .left ? 1 : -1
            XCTAssertEqual(actual.midX, host.bounds.midX + direction * inset / 2, accuracy: 2)
            XCTAssertEqual(actual.width, Omnibox.width(in: host.bounds.width - inset) - 40, accuracy: 4)
            XCTAssertTrue(window.firstResponder === field.currentEditor())
        }
    }

    private func addressField(in view: NSView) -> AddressField.Field? {
        if let field = view as? AddressField.Field { return field }
        return view.subviews.compactMap { addressField(in: $0) }.first
    }
}
