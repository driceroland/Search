import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A plain new tab's address field (New tab in a floating field off) keeps
/// keyboard focus when a departing page or SwiftUI host view tries to take
/// first responder unasked, while yielding to explicit clicks, Tab, Find, or
/// another text field (#1841).
@MainActor
final class NewTabFieldFocusTests: XCTestCase {
    private var browsers: [Browser] = []
    private var activationPolicy: NSApplication.ActivationPolicy?
    private var restorePrefs: (() -> Void)?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for browser in browsers {
            browser.window = nil
            browser.closeAll()
            Session.write(now: true, space: browser.spaceID, Session.Shape(tabs: [], active: -1))
        }
        restorePrefs?()
        if let activationPolicy { NSApp.setActivationPolicy(activationPolicy) }
        browsers.removeAll()
        try await super.tearDown()
    }

    func testPlainNewTabFieldReclaimsKeysFromUnaskedNonTextResponder() async throws {
        let browser = makePlainNewTabBrowser()
        XCTAssertFalse(browser.editing, "plain new tab does not set browser.editing")
        XCTAssertTrue(browser.fieldShowing, "plain new tab shows the address field")

        let (window, field, otherView) = try await hostField(for: browser)
        defer { window.close() }

        // Focus field and type some characters with caret at index 3.
        window.makeFirstResponder(field)
        guard let editor = field.currentEditor() as? NSTextView else {
            return XCTFail("expected active field editor")
        }
        editor.string = "sea"
        editor.selectedRange = NSRange(location: 3, length: 0)

        // Simulate macOS 27 SwiftUI view teardown moving first responder
        // unasked to a non-text container NSView (not window itself).
        XCTAssertTrue(window.makeFirstResponder(otherView))
        XCTAssertTrue(window.firstResponder === otherView)

        try await Task.sleep(for: .milliseconds(50))

        XCTAssertNotNil(field.currentEditor(), "plain new tab field must reclaim focus from unasked non-text responder")
        XCTAssertEqual((field.currentEditor() as? NSTextView)?.selectedRange(), NSRange(location: 3, length: 0))
    }

    func testPlainNewTabFieldYieldsToAnotherTextField() async throws {
        let browser = makePlainNewTabBrowser()
        let (window, field, _) = try await hostField(for: browser)
        defer { window.close() }

        let otherText = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        window.contentView?.addSubview(otherText)

        window.makeFirstResponder(field)
        XCTAssertNotNil(field.currentEditor())

        // Focusing another text field (e.g. Find bar or tab rename) must stick.
        XCTAssertTrue(window.makeFirstResponder(otherText))
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertNotNil(otherText.currentEditor(), "other text field must keep focus")
        XCTAssertNil(field.currentEditor())
    }

    func testPlainNewTabFieldYieldsWhenHandedOffToHomeTiles() async throws {
        let browser = makePlainNewTabBrowser()
        let (window, field, otherView) = try await hostField(for: browser)
        defer { window.close() }

        window.makeFirstResponder(field)
        XCTAssertNotNil(field.currentEditor())

        field.handedOff = true
        XCTAssertTrue(window.makeFirstResponder(otherView))
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertTrue(window.firstResponder === otherView, "explicit handoff (Tab to Home tiles) must keep focus")
        XCTAssertNil(field.currentEditor())
    }

    func testPageViewRefusesUnclickedFocusStealOnPlainNewTab() async throws {
        let browser = makePlainNewTabBrowser()
        let (window, field, _) = try await hostField(for: browser)
        defer { window.close() }

        window.makeFirstResponder(field)
        if let editor = field.currentEditor() as? NSTextView {
            editor.string = "git"
            editor.selectedRange = NSRange(location: 3, length: 0)
        }

        // Attach the previous web tab's PageView in the same window and ask it
        // to become first responder without a mouse click.
        let page = browser.tabs[0].web
        page.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        window.contentView?.addSubview(page)

        // End editing to simulate AppKit stripping firstResponder before
        // calling PageView.becomeFirstResponder().
        window.makeFirstResponder(nil)
        XCTAssertFalse(page.becomeFirstResponder(), "unclicked PageView must not steal keys from a plain new tab field")

        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNotNil(field.currentEditor(), "plain new tab field must get keys back via keepsKeys")
    }

    /// CursorGroundView resets the cursor to the arrow on cursorUpdate and
    /// registers a tracking area without intercepting clicks (#2039).
    func testCursorGroundResetsIBeamToArrowAndPassesHitsThrough() throws {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)

        let window = NSWindow(
            contentRect: NSRect(x: -30_000, y: -30_000, width: 800, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let ground = CursorGroundView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView?.addSubview(ground)
        ground.updateTrackingAreas()

        XCTAssertNil(ground.hitTest(NSPoint(x: 100, y: 100)), "CursorGroundView must let clicks pass through")
        XCTAssertTrue(ground.trackingAreas.contains { $0.options.contains(.cursorUpdate) },
                      "CursorGroundView must install a cursorUpdate tracking area")

        NSCursor.iBeam.set()
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved,
            location: NSPoint(x: 100, y: 100),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 0,
            pressure: 0
        ))
        ground.cursorUpdate(with: event)
        XCTAssertEqual(NSCursor.current, NSCursor.arrow, "leaving the address field onto CursorGround must restore the arrow cursor")
    }

    func testNewTabAddressFieldRestoresArrowOnExit() async throws {
        let browser = makePlainNewTabBrowser()
        let (window, field, _) = try await hostField(for: browser)
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        let host = try XCTUnwrap(content.subviews.first)
        window.setContentSize(NSSize(width: 640, height: 360))
        host.setFrameOrigin(NSPoint(x: 150, y: 110))
        host.layoutSubtreeIfNeeded()
        window.makeFirstResponder(field)
        XCTAssertNotNil(field.currentEditor())
        field.updateTrackingAreas()
        XCTAssertTrue(field.trackingAreas.contains { $0.owner === field && $0.options.contains(.mouseEnteredAndExited) },
                      "AppKit must notify the field when the pointer leaves its bounds")

        let rect = field.convert(field.bounds, to: nil)
        let outside = [
            NSPoint(x: rect.minX - 1, y: rect.midY),
            NSPoint(x: rect.maxX + 1, y: rect.midY),
            NSPoint(x: rect.midX, y: rect.minY - 1),
            NSPoint(x: rect.midX, y: rect.maxY + 1),
        ]
        for point in outside {
            XCTAssertTrue(content.bounds.contains(content.convert(point, from: nil)))
            let exited = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseExited, location: point,
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, trackingNumber: 0, userData: nil))
            NSCursor.iBeam.set()
            field.mouseExited(with: exited)
            XCTAssertEqual(NSCursor.current, .arrow, "leaving the field at \(point) should restore the arrow")
        }
    }

    /// ⌘T from a page with The field in the middle of the window on: the
    /// window's field is made, then the field of the pane just left, which
    /// never reaches a window. The window's field stays the one on show and
    /// takes the keys (#2150, #2149).
    func testFieldOfPageJustLeftDoesNotTakeOverFromNewTabsField() async throws {
        let browser = makePlainNewTabBrowser()
        let left = browser.tabs[0].id
        XCTAssertNotEqual(left, browser.activeID, "the page left is not the tab in front")
        let (window, field, otherView) = try await hostField(for: browser)
        defer { window.close() }
        XCTAssertTrue(field.wanted?() == true)

        // The pane of the page just left, made after the window's field and
        // gone before it has a window.
        let pane = NSHostingView(rootView: AddressField(browser: browser, tab: left, size: 14).frame(width: 300, height: 32))
        pane.frame = NSRect(x: 0, y: 0, width: 320, height: 80)
        pane.layoutSubtreeIfNeeded()
        let stale = try XCTUnwrap(findField(in: pane), "expected the left page's AddressField.Field")
        XCTAssertFalse(stale.wanted?() == true, "a field over a page no longer in front never wants the keys")
        XCTAssertTrue(field.wanted?() == true, "the new tab's field stays the one on show")

        // Away and asked for again, as ⌘T's request reaches it.
        XCTAssertTrue(window.makeFirstResponder(otherView))
        browser.giveFieldTheKeys()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertNotNil(field.currentEditor(), "the new tab's field takes the keys")
        withExtendedLifetime(pane) {}
    }

    func testSwipingPastNewTabFromNewSpaceLeavesNoFieldFocused() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            let home = browser.spaceID
            stroke(-160)
            try await until { browser.activeID == blank.id && fieldHasTheKeys(window) }
            try await openNewSpace(browser, in: window)
            stroke(160)
            stroke(160)
            let content = try XCTUnwrap(window.contentView)
            try await until { browser.spaceID == home && findField(in: content) == nil }
            XCTAssertFalse(fieldHasTheKeys(window))
        }
    }

    func testSwipingBackFromNewSpaceRestoresNewTabFocus() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            let home = browser.spaceID

            for reduced in [false, true] {
                Motion.testReduceMotion = reduced
                for centred in [false, true] {
                    browser.prefs.fieldOnWindow = centred
                    stroke(-160)
                    try await until { browser.activeID == blank.id && fieldHasTheKeys(window) && SwipeGlide.idle }

                    // Seeing the edge of the card must not take the keys.
                    stroke(-30)
                    try await until { SwipeGlide.idle }
                    XCTAssertFalse(browser.makingSpace)
                    XCTAssertTrue(fieldHasTheKeys(window))

                    try await openNewSpace(browser, in: window)
                    stroke(160)
                    try await until { !browser.makingSpace && fieldHasTheKeys(window) && SwipeGlide.idle }
                    XCTAssertEqual(browser.activeID, blank.id)
                    try typeFirstKey(in: window, browser: browser)
                    browser.switchSpace(to: home)
                    let content = try XCTUnwrap(window.contentView)
                    try await until { findField(in: content) == nil }
                }
            }
        }
    }

    func testStageOnlyFadesNewTabForAnimatedSpaceSwitches() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            let web = try XCTUnwrap(browser.active)
            let stage = try XCTUnwrap(PaneStage.stages.object(forKey: window))
            stage.show([web], split: nil, focused: web.id)
            stage.show(now: blank)
            // Core Animation always stores a CATransition under kCATransition.
            XCTAssertNil(stage.layer?.animation(forKey: kCATransition))
            for tab in [blank, web] {
                stage.show(now: tab, fading: true)
                let fade = try XCTUnwrap(stage.layer?.animation(forKey: kCATransition) as? CATransition)
                XCTAssertEqual(fade.type, .fade)
                XCTAssertEqual(fade.duration, 0.15)
                stage.layer?.removeAnimation(forKey: kCATransition)
            }
            Motion.testReduceMotion = true
            stage.show(now: blank, fading: true)
            XCTAssertNil(stage.layer?.animation(forKey: kCATransition))
            Motion.testReduceMotion = false
            Motion.instant = true
            stage.show(now: web, fading: true)
            XCTAssertNil(stage.layer?.animation(forKey: kCATransition))
        }
    }

    func testReversingThePreviewRestoresTheAddressBeingEdited() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            browser.prefs.addressLine = true
            browser.prefs.fieldOnWindow = true
            let content = try XCTUnwrap(window.contentView)
            let home = browser.spaceID
            for inline in [false, true] {
                browser.edit(inAddressLine: inline, floating: !inline)
                try await until { fieldHasTheKeys(window) }
                try typeFirstKey(in: window, browser: browser)
                try await checkFieldReversal(browser, in: window, to: blank)
                XCTAssertEqual(browser.editingInline, inline)

                stroke(-160)
                try await until { browser.activeID == blank.id && fieldHasTheKeys(window) }
                XCTAssertFalse(browser.editingInline)
                try typeFirstKey(in: window, browser: browser)
                browser.switchSpace(to: home)
                try await until { findField(in: content) == nil }
            }
        }
    }

    func testFloatingAddressFollowsWebPagesWithTheAddressLineOff() async throws {
        try await withBlankInLastSpace { browser, window, tab in
            browser.prefs.addressLine = false
            let content = try XCTUnwrap(window.contentView)
            tab.setAddressOptimistically(URL(string: "https://example.org")!)
            tab.failure = "Offline"

            for centred in [false, true] {
                browser.prefs.fieldOnWindow = centred
                browser.edit(floating: true)
                try await until { fieldHasTheKeys(window) }
                try typeFirstKey(in: window, browser: browser)
                try await checkFieldReversal(browser, in: window, to: tab)
                browser.dismiss()
                try await until { findField(in: content) == nil }
            }
        }
    }

    func testNewTabDoesNotInheritTheSwitcherOrFloatingField() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            let home = browser.spaceID
            browser.prefs.floatingNewTab = true
            for mode in [Browser.FieldMode.switcher, .newTab] {
                if mode == .switcher { browser.summon() } else { browser.launch() }
                XCTAssertEqual(browser.fieldMode, mode)
                stroke(-160)
                try await until { browser.activeID == blank.id && fieldHasTheKeys(window) }
                XCTAssertEqual(browser.fieldMode, .blank)
                try typeFirstKey(in: window, browser: browser)
                browser.switchSpace(to: home)
            }
        }
    }

    func testNewTabDraftFadesOutAndReturnsOnReversal() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            let content = try XCTUnwrap(window.contentView)
            let other = browser.spaces[1].id
            browser.newTab()
            try await until { fieldHasTheKeys(window) }
            try typeFirstKey(in: window, browser: browser)

            for (centred, reflow) in [(false, false), (false, true), (true, true), (true, false)] {
                browser.prefs.liveReflow = reflow
                browser.prefs.fieldOnWindow = centred
                content.layoutSubtreeIfNeeded()
                try await checkFieldReversal(browser, in: window, to: blank)
            }

            // Stop at halfway so only the fade can give the new field the keys.
            stroke(-160)
            SwipeGlide.pause()
            browser.showAhead(other)
            try await until { browser.activeID == blank.id && fieldHasTheKeys(window) }
            XCTAssertEqual((window.firstResponder as? NSTextView)?.string, "")
            try typeFirstKey(in: window, browser: browser)
        }
    }

    func testSwipingOnToAnotherBlankTakesTheKeysWhenTheRowsStop() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            let last = Space(id: UUID(), name: "Three", colour: 3)
            browser.spaces.append(last)
            let next = Tab()
            browser.parked[last.id] = Parked(tabs: [next], active: next.id)

            stroke(-160)
            SwipeGlide.pause()
            browser.showAhead(browser.spaces[1].id)
            XCTAssertTrue(browser.pageAhead === blank)
            stroke(-160)
            SwipeGlide.stop()
            XCTAssertEqual(browser.activeID, next.id)
            try await until { fieldHasTheKeys(window) }
            try typeFirstKey(in: window, browser: browser)
        }
    }

    func testCancellingAStrokeAfterTheBlankFadeRestoresFocusWhenTheRowsStop() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            stroke(-160)
            let swipe = SpaceSwipe.shared
            swipe.began()
            swipe.moved(along: -15)
            XCTAssertTrue(swipe.fingersHold(browser))
            browser.showAhead(browser.spaces[1].id)
            try await until { browser.blankFade == nil }
            XCTAssertTrue(browser.pageAhead === blank)
            XCTAssertNotEqual(browser.activeID, blank.id)
            swipe.ended(cancelled: true)
            SwipeGlide.stop()
            XCTAssertEqual(browser.activeID, blank.id)
            try await until { fieldHasTheKeys(window) }
            try typeFirstKey(in: window, browser: browser)
        }
    }

    func testCancellingAStrokeDuringAReversalRestoresTheOriginalField() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            let home = browser.spaceID
            let other = browser.spaces[1].id
            browser.edit(floating: true)
            try await until { fieldHasTheKeys(window) }
            try typeFirstKey(in: window, browser: browser)
            browser.goToSpace(other)
            SwipeGlide.pause()
            browser.showAhead(other)
            XCTAssertTrue(browser.pageAhead === blank)
            browser.goToSpace(home)
            // Take the rows before the return glide reaches halfway.
            let swipe = SpaceSwipe.shared
            swipe.began()
            swipe.moved(along: 15)
            XCTAssertTrue(swipe.fingersHold(browser))
            swipe.ended(cancelled: true)
            SwipeGlide.stop()
            XCTAssertNil(browser.pageAhead)
            XCTAssertNil(browser.spaceHeading)
            XCTAssertEqual(browser.spaceID, home)
            try await until { fieldHasTheKeys(window) }
            XCTAssertEqual((window.firstResponder as? NSTextView)?.string, "q")
        }
    }

    func testBackToBackShortcutsKeepTheLastPreviewInTheTopBar() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            browser.prefs.sidebar = false
            let home = browser.spaceID
            let other = browser.spaces[1].id
            let original = try XCTUnwrap(browser.active)
            browser.spaces[0] = Space(id: home, name: "One", colour: 1)
            browser.goToSpace(other)
            XCTAssertTrue(browser.pageAhead === blank)
            XCTAssertEqual(browser.washColour, 2)
            browser.goToSpace(home)
            XCTAssertEqual(browser.spaceComing, home)
            XCTAssertEqual(browser.spaceHeading, home)
            XCTAssertEqual(browser.washColour, 1)
            XCTAssertTrue(AddressLine(browser: browser).displayedTab === original)
            SwipeGlide.stop()
            XCTAssertEqual(browser.spaceID, home)
            XCTAssertNil(browser.spaceHeading)
            XCTAssertEqual(browser.washColour, 1)
            XCTAssertNil(browser.pageAhead)
            XCTAssertFalse(browser.fieldShowing)
        }
    }

    func testNewTabTakesFirstKeyAsSpaceFadeEnds() async throws {
        try await withBlankInLastSpace { browser, window, blank in
            let home = browser.spaceID
            let content = try XCTUnwrap(window.contentView)
            let other = browser.spaces[1].id
            let web = try XCTUnwrap(browser.active)
            // Reverse the preview before SwiftUI can finish the fade.
            browser.spaceComing = other
            browser.showAhead(other)
            XCTAssertTrue(browser.pageAhead === blank)
            browser.spaceComing = nil
            browser.showAhead(home)
            content.layoutSubtreeIfNeeded()
            XCTAssertNil(browser.pageAhead)
            XCTAssertEqual(browser.activeID, web.id)
            XCTAssertNil(findField(in: content))

            for (centred, reflow) in [(false, false), (false, true), (true, true), (true, false)] {
                browser.prefs.liveReflow = reflow
                browser.prefs.fieldOnWindow = centred
                for gesture in [false, true] {
                    try await until { findField(in: content) == nil }
                    if gesture { stroke(-160) } else { browser.goToSpace(other) }
                    // Drive the halfway callback without scheduling the column's
                    // delayed landing. Only the fade can then activate New Tab.
                    XCTAssertEqual(browser.spaceComing, other)
                    SwipeGlide.pause()
                    browser.spaceSwipe = -CGFloat(browser.comingSlot) * SpaceSwipe.page(browser)
                    browser.showAhead(other)
                    XCTAssertTrue(browser.pageAhead === blank)
                    XCTAssertEqual(browser.spaceID, home)
                    content.layoutSubtreeIfNeeded()
                    XCTAssertNil(findField(in: content))
                    try await until { browser.activeID == blank.id && fieldHasTheKeys(window) }
                    try typeFirstKey(in: window, browser: browser)
                    browser.switchSpace(to: home)
                }
            }
        }
    }

    func testBlankTabFocusAcrossNewTabAndTabSwitches() async throws {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)

        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        Browsers.register(browser)
        browsers.append(browser)

        let prefs = browser.prefs
        let saved = (prefs.floatingNewTab, prefs.splitView, prefs.fieldOnWindow, prefs.newTabEveryTime, prefs.addressLine)
        restorePrefs = {
            (prefs.floatingNewTab, prefs.splitView, prefs.fieldOnWindow, prefs.newTabEveryTime, prefs.addressLine) = saved
        }

        prefs.splitView = true
        prefs.fieldOnWindow = false
        prefs.newTabEveryTime = true
        prefs.addressLine = false

        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: ContentView(browser: browser))
        content.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        content.autoresizingMask = [.width, .height]
        let otherControl = FocusableView(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        container.addSubview(otherControl)
        container.addSubview(content)
        window.contentView = container
        window.orderFrontRegardless()
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
        }

        func assertFieldFocused(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(fieldHasTheKeys(window),
                          "\(label): expected address field focus, got \(String(describing: window.firstResponder))",
                          file: file, line: line)
        }

        // Start with a web tab loaded.
        let webTab = try XCTUnwrap(browser.active)
        webTab.go(to: URL(string: "about:blank")!)
        webTab.web.showFirstFrame()
        try await Task.sleep(for: .milliseconds(250))

        for splitView in [true, false] {
            for fieldOnWindow in [false, true] {
                prefs.splitView = splitView
                prefs.fieldOnWindow = fieldOnWindow
                prefs.addressLine = false
                let tag = "split=\(splitView) window=\(fieldOnWindow)"

                // 1. Floating New Tab OFF: newTab() from web tab must focus address field.
                browser.select(webTab)
                try await Task.sleep(for: .milliseconds(200))
                prefs.floatingNewTab = false
                let blank1 = browser.newTab()
                try await Task.sleep(for: .milliseconds(300))
                assertFieldFocused("[\(tag)] newTab (floatingNewTab=false)")

                // 2. Switch from web tab while floating field (⌘T) is open directly to existing blank tab.
                prefs.floatingNewTab = true
                browser.select(webTab)
                try await Task.sleep(for: .milliseconds(200))
                browser.launch()
                try await Task.sleep(for: .milliseconds(250))
                XCTAssertTrue(browser.launching && browser.fieldShowing)
                // Hand focus off to another control before selecting the blank tab,
                // as clicking a tab row or invoking a menu/shortcut can leave the
                // previous field unfocused while fieldShowing remains true -> true.
                for current in findFields(in: content) { current.handedOff = true }
                window.makeFirstResponder(otherControl)
                browser.select(blank1)
                try await Task.sleep(for: .milliseconds(300))
                assertFieldFocused("[\(tag)] select existing blank while fieldShowing stayed true")

                // 3. Switch from unfocused blank tab (focus handed off to another view) to another blank tab.
                prefs.floatingNewTab = false
                let blank2 = browser.newTab()
                try await Task.sleep(for: .milliseconds(300))
                for current in findFields(in: content) { current.handedOff = true }
                window.makeFirstResponder(otherControl)
                try await Task.sleep(for: .milliseconds(50))
                XCTAssertTrue(window.firstResponder === otherControl)
                browser.select(blank1)
                try await Task.sleep(for: .milliseconds(300))
                assertFieldFocused("[\(tag)] select blank1 from unfocused blank2")

                // 4. Dismiss inline address-bar editing back to a blank tab's own field.
                prefs.addressLine = true
                browser.edit(inAddressLine: true)
                try await Task.sleep(for: .milliseconds(250))
                for current in findFields(in: content) { current.handedOff = true }
                window.makeFirstResponder(otherControl)
                browser.dismiss()
                try await Task.sleep(for: .milliseconds(300))
                assertFieldFocused("[\(tag)] dismiss inline address edit back to blank tab")
                prefs.addressLine = false

                // Clean up created blank tabs before next combo.
                browser.close(blank2)
                browser.close(blank1)
            }
        }
    }

    // MARK: - Helpers

    private func makePlainNewTabBrowser() -> Browser {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let prev = prefs.floatingNewTab
        restorePrefs = { prefs.floatingNewTab = prev }
        prefs.floatingNewTab = false
        let browser = Browser(record: WindowRecord())
        Browsers.register(browser)
        browsers.append(browser)
        browser.tabs[0].restore(url: URL(string: "https://example.com")!, title: "Example")
        browser.newTab()
        return browser
    }

    private func withBlankInLastSpace(_ check: (Browser, NSWindow, Search.Tab) async throws -> Void) async throws {
        let browser = makePlainNewTabBrowser()
        browser.welcoming = false
        browser.newsShowing = false
        let prefs = browser.prefs
        let saved = (prefs.usesSpaces, prefs.sidebar, prefs.splitView, prefs.fieldOnWindow, prefs.wrapSpaces, prefs.addressLine)
        let reflow = prefs.liveReflow
        let motion = (Motion.instant, Motion.testReduceMotion, SpaceSwipe.glidesHidden)
        let spaces = browser.spaces
        let other = UUID()
        defer {
            prefs.liveReflow = reflow
            (Motion.instant, Motion.testReduceMotion, SpaceSwipe.glidesHidden) = motion
            (prefs.usesSpaces, prefs.sidebar, prefs.splitView, prefs.fieldOnWindow, prefs.wrapSpaces, prefs.addressLine) = saved
            browser.spaces = spaces
        }
        (prefs.usesSpaces, prefs.sidebar, prefs.splitView, prefs.fieldOnWindow, prefs.wrapSpaces) = (true, true, true, false, false)
        (Motion.instant, Motion.testReduceMotion, SpaceSwipe.glidesHidden) = (false, false, true)
        browser.spaces = [browser.space, Space(id: other, name: "Two", colour: 2)]
        let web = try XCTUnwrap(browser.active)
        web.go(to: URL(string: "about:blank")!)
        try await until { !web.web.isLoading && web.web.url?.absoluteString == "about:blank" }
        web.web.showFirstFrame()
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1100, height: 760),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: ContentView(browser: browser))
        window.contentView = content
        browser.window = window
        window.orderFrontRegardless()
        defer {
            ContentView.forget(browser)
            window.contentView = nil
            window.close()
        }
        SpaceSwipe.shared.start(for: browser)
        let blank = Tab()
        browser.parked[other] = Parked(tabs: [blank], active: blank.id)
        content.layoutSubtreeIfNeeded()
        try await check(browser, window, blank)
    }

    private func checkFieldReversal(_ browser: Browser, in window: NSWindow, to tab: Search.Tab,
                                    file: StaticString = #filePath, line: UInt = #line) async throws {
        let content = try XCTUnwrap(window.contentView)
        let start = browser.aheadDrawn.value
        browser.showAhead(browser.spaces[1].id)
        XCTAssertTrue(browser.pageAhead === tab, file: file, line: line)
        XCTAssertEqual(browser.aheadDrawn.value, start + 1, file: file, line: line)
        try await until({ findField(in: content) == nil }, file: file, line: line)
        XCTAssertEqual(browser.typed, "q", file: file, line: line)
        browser.showAhead(browser.spaceID)
        XCTAssertEqual(browser.aheadDrawn.value, start + 2, file: file, line: line)
        try await until({ fieldHasTheKeys(window) }, file: file, line: line)
        XCTAssertEqual((window.firstResponder as? NSTextView)?.string, "q", file: file, line: line)
    }

    private func until(_ ready: () -> Bool,
                       file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = CACurrentMediaTime() + 5
        while !ready(), CACurrentMediaTime() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(ready(), file: file, line: line)
    }

    private func fieldHasTheKeys(_ window: NSWindow) -> Bool {
        (window.firstResponder as? NSTextView)?.delegate is AddressField.Field
    }

    private func typeFirstKey(in window: NSWindow, browser: Browser) throws {
        // Sending a key can itself land a space. Verify focus first.
        XCTAssertTrue(fieldHasTheKeys(window))
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "q",
            charactersIgnoringModifiers: "q", isARepeat: false, keyCode: 12))
        window.sendEvent(key)
        XCTAssertEqual(browser.typed, "q")
    }

    private func openNewSpace(_ browser: Browser, in window: NSWindow) async throws {
        stroke(-160)
        try await until { browser.makingSpace && window.firstResponder is NSTextView && !fieldHasTheKeys(window) }
    }

    private func stroke(_ distance: CGFloat) {
        let swipe = SpaceSwipe.shared
        // Each test stroke is deliberate, outside the previous stroke’s
        // interval for ignoring the hand coming back.
        swipe.began(at: .distantFuture)
        swipe.moved(along: distance)
        swipe.ended()
    }

    private func hostField(for browser: Browser) async throws -> (NSWindow, AddressField.Field, NSView) {
        let host = NSHostingView(rootView: AddressField(browser: browser, tab: browser.activeID, size: 14).frame(width: 300, height: 32))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 80)

        let focusable = FocusableView(frame: NSRect(x: 0, y: 40, width: 100, height: 30))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 80))
        container.addSubview(host)
        container.addSubview(focusable)

        let window = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 320, height: 80),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = container
        browser.window = window
        host.layoutSubtreeIfNeeded()
        // Let AddressField's initial async focus request finish before tests move focus.
        try await Task.sleep(for: .milliseconds(40))

        let field = try XCTUnwrap(findField(in: host), "expected AddressField.Field")
        return (window, field, focusable)
    }

    private func findField(in view: NSView) -> AddressField.Field? {
        findFields(in: view).first
    }

    private func findFields(in view: NSView) -> [AddressField.Field] {
        var found: [AddressField.Field] = []
        if let f = view as? AddressField.Field { found.append(f) }
        for sub in view.subviews {
            found.append(contentsOf: findFields(in: sub))
        }
        return found
    }
}

private final class FocusableView: NSView {
    override var acceptsFirstResponder: Bool { true }
}
