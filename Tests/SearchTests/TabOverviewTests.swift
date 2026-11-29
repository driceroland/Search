import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class TabOverviewTests: XCTestCase {
    private var browser: Browser!
    private var window: NSWindow?
    private var activationPolicy: NSApplication.ActivationPolicy!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        ShortcutStore.shared.resetAll()
        browser = Browser(record: WindowRecord())
        browser.closeAll()
    }

    override func tearDown() {
        ShortcutStore.shared.resetAll()
        ContentView.forget(browser)
        window?.contentView = nil
        window?.close()
        window = nil
        browser.closeAll()
        browser = nil
        NSApp.setActivationPolicy(activationPolicy)
    }

    func testCommandRegisteredAndDefaultShortcutIsShiftCommandBackslash() {
        let command = Command.named("tabs.overview")
        XCTAssertNotNil(command)
        XCTAssertEqual(command?.title, "Tab Overview")
        XCTAssertEqual(command?.section, .tabs)
        XCTAssertEqual(ShortcutStore.shared.key(for: "tabs.overview"), KeyCombo("\\", shift: true))
        XCTAssertEqual(ShortcutStore.shared.display("tabs.overview"), "⇧⌘\\")
    }

    func testResponsiveGridLayoutAdaptsToWidthAndTabCount() {
        let narrow = TabOverviewOverlay.gridLayout(for: 8, availableWidth: 300)
        XCTAssertEqual(narrow.columns, 1)
        XCTAssertGreaterThanOrEqual(narrow.cardWidth, 150)

        let medium = TabOverviewOverlay.gridLayout(for: 8, availableWidth: 700)
        XCTAssertEqual(medium.columns, 3)

        let wide = TabOverviewOverlay.gridLayout(for: 12, availableWidth: 1200)
        XCTAssertEqual(wide.columns, 5)
        XCTAssertLessThanOrEqual(wide.cardWidth, 280)

        let fewTabs = TabOverviewOverlay.gridLayout(for: 2, availableWidth: 1200)
        XCTAssertEqual(fewTabs.columns, 2)
    }

    func testOpenAndDismissNeverWakesSleepingTabs() {
        let active = Search.Tab(configuration: Web.configuration())
        active.show(InternalPage(.settings))
        let sleeping = Search.Tab(configuration: Web.configuration())
        sleeping.restore(url: URL(string: "https://example.com/sleeping")!, title: "Sleeping")
        browser.prepare(active)
        browser.prepare(sleeping)
        browser.insert(active, at: 0)
        browser.insert(sleeping, at: 1)
        browser.select(active)

        browser.openTabOverview()
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(browser.tabOverviewSelectedID, active.id)
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)

        browser.moveTabOverviewSelection(.right)
        XCTAssertEqual(browser.tabOverviewSelectedID, sleeping.id)
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)

        browser.closeTabOverview()
        XCTAssertFalse(browser.tabOverview)
        XCTAssertNil(browser.tabOverviewSelectedID)
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)
        XCTAssertEqual(browser.activeID, active.id)
    }

    func testCloseFromOverviewKeepsOverviewOpenAndNeverWakesSleepingTabs() {
        let first = Search.Tab(configuration: Web.configuration())
        first.show(InternalPage(.settings))
        let second = Search.Tab(configuration: Web.configuration())
        second.restore(url: URL(string: "https://example.com/two")!, title: "Two")
        let third = Search.Tab(configuration: Web.configuration())
        third.restore(url: URL(string: "https://example.com/three")!, title: "Three")

        browser.prepare(first)
        browser.prepare(second)
        browser.prepare(third)
        browser.insert(first, at: 0)
        browser.insert(second, at: 1)
        browser.insert(third, at: 2)
        browser.select(first)

        browser.openTabOverview()
        XCTAssertEqual(browser.tabs.count, 3)

        // Closing a background sleeping tab keeps overview open and leaves active/other sleeping tabs untouched.
        browser.closeFromTabOverview(second)
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(browser.tabs.count, 2)
        XCTAssertFalse(browser.tabs.contains { $0.id == second.id })
        XCTAssertTrue(third.asleep)
        XCTAssertNil(third.built)
        XCTAssertEqual(browser.activeID, first.id)

        // Closing the active tab when only sleeping tabs remain does not wake them while overview is open.
        browser.closeFromTabOverview(first)
        XCTAssertTrue(browser.tabOverview)
        XCTAssertFalse(browser.tabs.contains { $0.id == first.id })
        XCTAssertTrue(third.asleep)
        XCTAssertNil(third.built)

        // Dismissing keeps the sleeping tab asleep.
        browser.closeTabOverview()
        XCTAssertTrue(third.asleep)
        XCTAssertNil(third.built)
    }

    func testPickingCardSelectsTabAndDismissesOverview() {
        let first = Search.Tab(configuration: Web.configuration())
        first.show(InternalPage(.settings))
        let second = Search.Tab(configuration: Web.configuration())
        second.show(InternalPage(.history))
        browser.prepare(first)
        browser.prepare(second)
        browser.insert(first, at: 0)
        browser.insert(second, at: 1)
        browser.select(first)

        browser.openTabOverview()
        browser.pickFromTabOverview(second)
        XCTAssertFalse(browser.tabOverview)
        XCTAssertEqual(browser.activeID, second.id)
    }

    func testSelectingTabFromBarOrSidebarWhileOverviewOpenTargetsSelectedTab() async throws {
        let first = Search.Tab(configuration: Web.configuration())
        first.show(InternalPage(.settings))
        let second = Search.Tab(configuration: Web.configuration())
        second.show(InternalPage(.history))
        let third = Search.Tab(configuration: Web.configuration())
        third.show(InternalPage(.bookmarks))
        browser.prepare(first)
        browser.prepare(second)
        browser.prepare(third)
        browser.insert(first, at: 0)
        browser.insert(second, at: 1)
        browser.insert(third, at: 2)
        browser.select(first)

        // Selecting a visible tab via browser.select(_:) (top tab bar / sidebar) zooms into that clicked tab, never the previous active tab.
        browser.openTabOverview()
        try await Task.sleep(for: .milliseconds(370))
        XCTAssertTrue(browser.tabOverview)
        browser.overviewMotion.hoveredTabID = third.id

        browser.select(second)
        XCTAssertFalse(browser.tabOverview)
        XCTAssertEqual(browser.activeID, second.id)
        XCTAssertEqual(browser.overviewMotion.anchorTabID, second.id)
        XCTAssertEqual(browser.overviewMotion.closingSnapshot?.anchorID, second.id)
        XCTAssertNil(browser.overviewMotion.hoveredTabID)

        try await Task.sleep(for: .milliseconds(370))
        XCTAssertEqual(browser.overviewProgress, 0.0, accuracy: 0.001)
        XCTAssertNil(browser.overviewMotion.anchorTabID)
        XCTAssertNil(browser.overviewMotion.closingSnapshot)

        // Selecting a tab not visible in the current filtered grid dismisses immediately without zooming into the wrong tab.
        browser.openTabOverview()
        try await Task.sleep(for: .milliseconds(370))
        browser.setTabOverviewQuery("Settings")
        XCTAssertFalse(browser.filteredOverviewTabs.contains(where: { $0.id == third.id }))

        browser.select(third)
        XCTAssertFalse(browser.tabOverview)
        XCTAssertEqual(browser.activeID, third.id)
        XCTAssertEqual(browser.overviewProgress, 0.0, accuracy: 0.001)
        XCTAssertNil(browser.overviewMotion.anchorTabID)
        XCTAssertNil(browser.overviewMotion.closingSnapshot)
    }

    func testNewTabFromOverviewOpensNewTabAndDismissesOverviewWithoutWakingSleepingTabs() {
        let first = Search.Tab(configuration: Web.configuration())
        first.show(InternalPage(.settings))
        let sleeping = Search.Tab(configuration: Web.configuration())
        sleeping.restore(url: URL(string: "https://example.com/sleeping-new-tab")!, title: "Sleeping")
        browser.prepare(first)
        browser.prepare(sleeping)
        browser.insert(first, at: 0)
        browser.insert(sleeping, at: 1)
        browser.select(first)

        browser.openTabOverview()
        XCTAssertTrue(browser.tabOverview)

        browser.newTabFromOverview()
        XCTAssertFalse(browser.tabOverview)
        XCTAssertEqual(browser.tabs.count, 3)
        XCTAssertTrue(browser.active?.isBlank == true)
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)
    }

    func testKeyboardToggleNavigateConfirmAndEscape() async throws {
        let first = Search.Tab(configuration: Web.configuration())
        first.show(InternalPage(.settings))
        let second = Search.Tab(configuration: Web.configuration())
        second.restore(url: URL(string: "https://example.com/second")!, title: "Second")
        let third = Search.Tab(configuration: Web.configuration())
        third.show(InternalPage(.bookmarks))

        browser.prepare(first)
        browser.prepare(second)
        browser.prepare(third)
        browser.insert(first, at: 0)
        browser.insert(second, at: 1)
        browser.insert(third, at: 2)
        browser.select(first)

        let hostWindow = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 700),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        hostWindow.contentView = NSHostingView(rootView: ContentView(browser: browser))
        hostWindow.orderBack(nil)
        self.window = hostWindow

        var hook: ((NSEvent) -> NSEvent?)?
        for _ in 0..<50 {
            hook = ContentView.keyHooks[ObjectIdentifier(browser)]
            if hook != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let take = try XCTUnwrap(hook)

        // ⇧⌘\ opens Tab Overview.
        let toggleOn = try keyEvent(characters: "|", unshifted: "\\", keyCode: 42, modifiers: [.command, .shift], in: hostWindow)
        XCTAssertNil(take(toggleOn))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(browser.tabOverviewSelectedID, first.id)

        // Arrow right moves selection onto sleeping tab without waking it; Esc dismisses without waking it.
        let right = try keyEvent(characters: "", unshifted: "", keyCode: 124, modifiers: [], in: hostWindow)
        XCTAssertNil(take(right))
        XCTAssertEqual(browser.tabOverviewSelectedID, second.id)
        XCTAssertTrue(second.asleep)

        let escape = try keyEvent(characters: "\u{1B}", unshifted: "\u{1B}", keyCode: 53, modifiers: [], in: hostWindow)
        XCTAssertNil(take(escape))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertTrue(second.asleep)
        XCTAssertNil(second.built)

        // ⇧⌘\ again opens, navigate right twice to third tab, Enter selects it and closes overview.
        XCTAssertNil(take(toggleOn))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertNil(take(right))
        XCTAssertNil(take(right))
        XCTAssertEqual(browser.tabOverviewSelectedID, third.id)

        let enter = try keyEvent(characters: "\r", unshifted: "\r", keyCode: 36, modifiers: [], in: hostWindow)
        XCTAssertNil(take(enter))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertEqual(browser.activeID, third.id)
    }

    func testOverlayRendersAcrossHorizontalVerticalAndFoldedLayouts() {
        let tab = Search.Tab(configuration: Web.configuration())
        tab.restore(url: URL(string: "https://example.com")!, title: "Example")
        browser.prepare(tab)
        browser.insert(tab, at: 0)
        browser.openTabOverview()

        let states: [(sidebar: Bool, folded: Bool)] = [(false, false), (true, false), (true, true)]
        for state in states {
            browser.prefs.sidebar = state.sidebar
            browser.folded = state.folded
            let host = NSHostingView(rootView: TabOverviewOverlay(browser: browser).frame(width: 960, height: 640))
            host.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(host.fittingSize.width, 0)
        }
        browser.closeTabOverview()
        XCTAssertTrue(tab.asleep)
        XCTAssertNil(tab.built)
    }

    func testPinchInOpensAndPinchOutDismissesWithoutWakingSleepingTabs() async throws {
        let active = Search.Tab(configuration: Web.configuration())
        active.show(InternalPage(.settings))
        let sleeping = Search.Tab(configuration: Web.configuration())
        sleeping.restore(url: URL(string: "https://example.com/sleeping-pinch")!, title: "Sleeping")
        browser.prepare(active)
        browser.prepare(sleeping)
        browser.insert(active, at: 0)
        browser.insert(sleeping, at: 1)
        browser.select(active)

        var now: TimeInterval = 100
        // Starting closed (startedOpen == false) tracks overviewProgress live and never consumes events.
        XCTAssertFalse(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.08, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewProgress, 0.25, accuracy: 0.001)
        XCTAssertFalse(browser.tabOverview)

        // Crossing threshold updates live progress while keeping tabOverview == false until .ended dispatches asynchronously.
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.16, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewProgress, 0.75, accuracy: 0.001)
        XCTAssertFalse(browser.tabOverview, "Overlay must remain non-hit-testing and closed until .ended reaches WKWebView")
        XCTAssertFalse(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.tabOverview, "open commit should run asynchronously after .ended finishes")

        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(browser.tabOverview)

        // Cooldown prevents immediate bounce right after opening; startedOpen == true consumes the gesture.
        now += 0.1
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.32, pageZoomed: false, now: now))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))

        // After cooldown, pinching outward while open (startedOpen == true) drives progress live and dismisses on .ended when <= 0.65.
        now += OverviewPinchState.cooldown + 0.05
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.08, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewProgress, 0.75, accuracy: 0.001)
        XCTAssertTrue(browser.tabOverview)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.16, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewProgress, 0.25, accuracy: 0.001)
        XCTAssertTrue(browser.tabOverview)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)
        XCTAssertEqual(browser.activeID, active.id)
    }

    func testPinchReleaseThresholdsAndInwardPinchIgnoredWhenOpen() async throws {
        let tab = Search.Tab(configuration: Web.configuration())
        tab.show(InternalPage(.settings))
        browser.prepare(tab)
        browser.insert(tab, at: 0)
        browser.select(tab)

        var now: TimeInterval = 150
        // Partial pinch-in < 0.35 settles back to 0.0 on .ended without opening.
        XCTAssertFalse(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.08, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewProgress, 0.25, accuracy: 0.001)
        XCTAssertFalse(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        try await Task.sleep(for: .milliseconds(370))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertEqual(browser.overviewProgress, 0.0, accuracy: 0.001)
        XCTAssertFalse(browser.overviewMotion.isInteracting)
        XCTAssertNil(browser.overviewMotion.anchorTabID)

        // While open, inward pinches (accumulated <= 0) are completely ignored.
        now += 1.0
        browser.openTabOverview()
        try await Task.sleep(for: .milliseconds(370))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(browser.overviewProgress, 1.0, accuracy: 0.001)
        XCTAssertNil(browser.overviewMotion.anchorTabID)

        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.overviewMotion.isInteracting)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: -0.20, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewProgress, 1.0, accuracy: 0.001)
        XCTAssertFalse(browser.overviewMotion.isInteracting)
        XCTAssertNil(browser.overviewMotion.anchorTabID)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.tabOverview)

        // Small outward pinch (> 0.65 remaining) settles back to 1.0 and stays open.
        now += 1.0
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.08, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewProgress, 0.75, accuracy: 0.001)
        XCTAssertTrue(browser.overviewMotion.isInteracting)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.tabOverview)
        try await Task.sleep(for: .milliseconds(370))
        XCTAssertEqual(browser.overviewProgress, 1.0, accuracy: 0.001)
        XCTAssertFalse(browser.overviewMotion.isInteracting)
        XCTAssertNil(browser.overviewMotion.anchorTabID)
    }

    func testPinchOutWhileHoveringOtherTabActivatesHoveredTab() async throws {
        let first = Search.Tab(configuration: Web.configuration())
        first.show(InternalPage(.settings))
        let second = Search.Tab(configuration: Web.configuration())
        second.show(InternalPage(.history))
        let third = Search.Tab(configuration: Web.configuration())
        third.restore(url: URL(string: "https://example.com/sleeping-hover")!, title: "Sleeping")
        browser.prepare(first)
        browser.prepare(second)
        browser.prepare(third)
        browser.insert(first, at: 0)
        browser.insert(second, at: 1)
        browser.insert(third, at: 2)
        browser.select(first)

        browser.openTabOverview()
        try await Task.sleep(for: .milliseconds(370))
        XCTAssertTrue(browser.tabOverview)

        // Cancelled pinch-out while hovering a sleeping tab zooms toward it without waking or switching to it.
        var now: TimeInterval = 420
        browser.overviewMotion.hoveredTabID = third.id
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.08, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewMotion.anchorTabID, third.id)
        XCTAssertEqual(browser.activeID, first.id)
        XCTAssertTrue(third.asleep)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(browser.activeID, first.id)
        XCTAssertTrue(third.asleep)
        XCTAssertNil(third.built)
        try await Task.sleep(for: .milliseconds(370))

        // Committed pinch-out while hovering `second` activates `second`.
        now += 1.0
        browser.overviewMotion.hoveredTabID = second.id
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.16, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewMotion.anchorTabID, second.id)
        XCTAssertEqual(browser.activeID, first.id)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertEqual(browser.activeID, second.id)
        XCTAssertNil(browser.overviewMotion.hoveredTabID)

        // Immediate dismiss pinch-out (<= 0.02) while hovering `first` activates `first`.
        try await Task.sleep(for: .milliseconds(370))
        now += 1.0
        browser.openTabOverview()
        try await Task.sleep(for: .milliseconds(370))
        browser.overviewMotion.hoveredTabID = first.id
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.32, pageZoomed: false, now: now))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertEqual(browser.activeID, first.id)
        XCTAssertNil(browser.overviewMotion.hoveredTabID)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
    }

    func testTargetCardRectMathIsDeterministicAndFinite() {
        let stage = CGSize(width: 1000, height: 700)
        let first = TabOverviewOverlay.targetCardRect(for: 0, total: 6, in: stage)
        let second = TabOverviewOverlay.targetCardRect(for: 1, total: 6, in: stage)
        XCTAssertGreaterThan(first.width, 149)
        XCTAssertGreaterThan(first.height, 90)
        XCTAssertGreaterThan(second.minX, first.maxX)
        XCTAssertEqual(first.minY, second.minY, accuracy: 0.001)

        // Degenerate/non-finite sizes never produce NaN, Inf, or non-positive dimensions.
        for bad in [CGSize.zero, CGSize(width: -10, height: CGFloat.nan), CGSize(width: CGFloat.infinity, height: 500)] {
            let rect = TabOverviewOverlay.targetCardRect(for: -3, total: 0, in: bad)
            XCTAssertTrue(rect.origin.x.isFinite && rect.origin.y.isFinite)
            XCTAssertTrue(rect.width.isFinite && rect.height.isFinite)
            XCTAssertGreaterThan(rect.width, 0)
            XCTAssertGreaterThan(rect.height, 0)
        }

        // Matching exact stage aspect ratio ensures 1:1 edge-to-edge card scaling.
        let tallStage = CGSize(width: 900, height: 810)
        let exactRect = TabOverviewOverlay.targetCardRect(for: 0, total: 4, in: tallStage, aspectRatio: tallStage.height / tallStage.width)
        XCTAssertEqual(exactRect.height / exactRect.width, tallStage.height / tallStage.width, accuracy: 0.001)
    }

    func testHapticLatchFiresOncePerThresholdCrossingAndResetsOnReversal() async throws {
        let tab = Search.Tab(configuration: Web.configuration())
        tab.show(InternalPage(.settings))
        browser.prepare(tab)
        browser.insert(tab, at: 0)
        browser.select(tab)

        var now: TimeInterval = 250
        XCTAssertEqual(browser.overviewPinch.hapticFireCount, 0)
        XCTAssertFalse(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        // Cross 0.35 -> fires once; continuing past -> no double fire.
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.12, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewPinch.hapticFireCount, 1)
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.06, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewPinch.hapticFireCount, 1)
        // Reverse back below 0.35 then cross again -> re-arms and fires once more.
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: 0.10, pageZoomed: false, now: now))
        XCTAssertLessThan(browser.overviewProgress, 0.35)
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.10, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewPinch.hapticFireCount, 2)
        XCTAssertFalse(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewPinch.hapticFireCount, 2, "Commit on .ended must not double-fire haptic")

        try await Task.sleep(for: .milliseconds(370))
        now += 1.0
        let baseline = browser.overviewPinch.hapticFireCount
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.12, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewPinch.hapticFireCount, baseline + 1)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.20, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewPinch.hapticFireCount, baseline + 1)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewPinch.hapticFireCount, baseline + 1)
    }

    func testPartialPinchReversalAndCancelledNeverHangIntermediateProgress() async throws {
        let tab = Search.Tab(configuration: Web.configuration())
        tab.show(InternalPage(.settings))
        browser.prepare(tab)
        browser.insert(tab, at: 0)
        browser.select(tab)

        var now: TimeInterval = 300
        // Partial pinch-in reversing past 0 and cancelling never leaves progress stuck.
        XCTAssertFalse(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.08, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewProgress, 0.25, accuracy: 0.001)
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: 0.10, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .cancelled, by: 0, pageZoomed: false, now: now))
        try await Task.sleep(for: .milliseconds(370))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertEqual(browser.overviewProgress, 0.0, accuracy: 0.001)
        XCTAssertFalse(browser.overviewMotion.isInteracting)
        XCTAssertNil(browser.overviewMotion.anchorTabID)

        // Outward pinch while open reversing back past 0 settles cleanly to 1.0.
        now += 1.0
        browser.openTabOverview()
        try await Task.sleep(for: .milliseconds(370))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.10, pageZoomed: false, now: now))
        XCTAssertTrue(browser.overviewMotion.isInteracting)
        XCTAssertLessThan(browser.overviewProgress, 1.0)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: -0.12, pageZoomed: false, now: now))
        XCTAssertFalse(browser.overviewMotion.isInteracting)
        XCTAssertEqual(browser.overviewProgress, 1.0, accuracy: 0.001)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        try await Task.sleep(for: .milliseconds(370))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(browser.overviewProgress, 1.0, accuracy: 0.001)
        XCTAssertNil(browser.overviewMotion.anchorTabID)
    }

    func testPinchYieldsWhenPageIsZoomedInOrPinchingOutToZoom() {
        let tab = Search.Tab(configuration: Web.configuration())
        tab.show(InternalPage(.settings))
        browser.prepare(tab)
        browser.insert(tab, at: 0)
        browser.select(tab)

        var now: TimeInterval = 200
        // Page zoomed in (> 1.0): pinch inward passes through to WKWebView even if zoom hits 1.0 mid-gesture.
        XCTAssertFalse(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: true, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.25, pageZoomed: false, now: now))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertFalse(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))

        // Pinching outward from default zoom (1.0) yields to WKWebView zoom-in.
        now += 1.0
        XCTAssertFalse(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: 0.05, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.25, pageZoomed: false, now: now))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertFalse(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
    }

    func testContentViewMagnifyHookRespectsPageZoomAndTogglesOverview() async throws {
        let tab = Search.Tab(configuration: Web.configuration())
        let web = tab.web
        browser.prepare(tab)
        browser.insert(tab, at: 0)
        browser.select(tab)

        let url = URL(string: "https://example.com/zoom-test")!
        tab.setAddressOptimistically(url)
        web.loadHTMLString("<title>Zoom</title><body>Zoomable</body>", baseURL: url)
        let deadline = Date().addingTimeInterval(5)
        while web.isLoading && Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        let hostWindow = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 900, height: 600),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        hostWindow.contentView = NSHostingView(rootView: ContentView(browser: browser))
        hostWindow.orderBack(nil)
        self.window = hostWindow

        var magnifyHook: ((NSEvent.Phase, CGFloat, NSPoint) -> Bool)?
        for _ in 0..<50 {
            magnifyHook = ContentView.magnifyHooks[ObjectIdentifier(browser)]
            if magnifyHook != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let handle = try XCTUnwrap(magnifyHook)
        let center = NSPoint(x: hostWindow.frame.width / 2, y: hostWindow.frame.height / 2)

        // Zoomed in page (magnification > 1.0) lets pinch pass through.
        web.magnification = 1.5
        XCTAssertFalse(handle(.began, 0, center))
        XCTAssertFalse(handle(.changed, -0.25, center))
        XCTAssertFalse(handle(.ended, 0, center))
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertFalse(browser.tabOverview)

        // At default zoom (1.0), pinching inward passes through cleanly and opens Tab Overview asynchronously on .ended.
        web.magnification = 1.0
        XCTAssertFalse(handle(.began, 0, center))
        XCTAssertFalse(handle(.changed, -0.25, center))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertFalse(handle(.ended, 0, center))
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(web.magnification, 1.0, accuracy: 0.0001)
    }

    func testStrictPerGestureOwnershipAndMomentumWithoutMutatingWebView() async throws {
        let tab = Search.Tab(configuration: Web.configuration())
        let web = tab.web
        tab.setAddressOptimistically(URL(string: "https://example.com/per-gesture")!)
        let sleeping = Search.Tab(configuration: Web.configuration())
        sleeping.restore(url: URL(string: "https://example.com/sleeping-zoom")!, title: "Sleeping")
        browser.prepare(tab)
        browser.prepare(sleeping)
        browser.insert(tab, at: 0)
        browser.insert(sleeping, at: 1)
        browser.select(tab)

        var now: TimeInterval = 500
        web.magnification = 1.0

        // Cancelled inward pinch never opens Tab Overview.
        XCTAssertFalse(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.25, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .cancelled, by: 0, pageZoomed: false, now: now))
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertFalse(browser.tabOverview)

        // Gesture starting closed (startedOpen == false): always returns false across every phase and momentum, opening after .ended.
        now += 1.0
        XCTAssertFalse(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.05, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .stationary, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.15, pageZoomed: false, now: now))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertFalse(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertFalse(browser.handleOverviewMomentum(phase: .began))
        XCTAssertFalse(browser.handleOverviewMomentum(phase: .ended))
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertTrue(web.allowsMagnification)
        XCTAssertEqual(web.magnification, 1.0, accuracy: 0.0001)

        // Gesture starting open (startedOpen == true): always returns true across all phases and trailing momentum,
        // and immediately dismisses at <= 0.02 while continuing to consume remaining events.
        now += OverviewPinchState.cooldown + 0.05
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .stationary, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.32, pageZoomed: false, now: now))
        XCTAssertEqual(browser.overviewProgress, 0.0, accuracy: 0.001)
        XCTAssertFalse(browser.tabOverview)
        XCTAssertFalse(browser.overviewMotion.isInteracting)
        XCTAssertNil(browser.overviewMotion.anchorTabID)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now))
        XCTAssertTrue(browser.handleOverviewMomentum(phase: .began))
        XCTAssertTrue(browser.handleOverviewMomentum(phase: .changed))
        XCTAssertTrue(browser.handleOverviewMomentum(phase: .ended))
        XCTAssertFalse(browser.handleOverviewMomentum(phase: .changed))

        // Immediate bounce gesture starting closed within cooldown does not re-open overview and still returns false.
        XCTAssertFalse(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: false, now: now + 0.05))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .changed, by: -0.25, pageZoomed: false, now: now + 0.05))
        XCTAssertFalse(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: false, now: now + 0.05))
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertTrue(sleeping.asleep)
        XCTAssertNil(sleeping.built)
    }

    func testExplicitUserZoomIsPreservedWhenOverviewOpensAndDismisses() {
        let tab = Search.Tab(configuration: Web.configuration())
        let web = tab.web
        tab.setAddressOptimistically(URL(string: "https://example.com/user-zoom")!)
        browser.prepare(tab)
        browser.insert(tab, at: 0)
        browser.select(tab)

        web.magnification = 1.6
        browser.openTabOverview()
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(web.magnification, 1.6, accuracy: 0.0001)

        let now: TimeInterval = 700
        XCTAssertTrue(browser.handleOverviewPinch(phase: .began, by: 0, pageZoomed: true, now: now))
        XCTAssertTrue(browser.handleOverviewPinch(phase: .changed, by: 0.32, pageZoomed: true, now: now))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertTrue(browser.handleOverviewPinch(phase: .ended, by: 0, pageZoomed: true, now: now))
        XCTAssertEqual(web.magnification, 1.6, accuracy: 0.0001)
    }

    func testTypeToFilterEditsQueryAndFirstEscapeClearsFilterBeforeDismissing() async throws {
        let first = Search.Tab(configuration: Web.configuration())
        first.show(InternalPage(.settings))
        let second = Search.Tab(configuration: Web.configuration())
        second.restore(url: URL(string: "https://github.com/apple/swift")!, title: "Swift Repo")
        let third = Search.Tab(configuration: Web.configuration())
        third.restore(url: URL(string: "https://developer.apple.com/documentation")!, title: "Apple Docs")

        browser.prepare(first)
        browser.prepare(second)
        browser.prepare(third)
        browser.insert(first, at: 0)
        browser.insert(second, at: 1)
        browser.insert(third, at: 2)
        browser.select(first)

        let hostWindow = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 1000, height: 700),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        hostWindow.contentView = NSHostingView(rootView: ContentView(browser: browser))
        hostWindow.orderBack(nil)
        self.window = hostWindow

        var hook: ((NSEvent) -> NSEvent?)?
        for _ in 0..<50 {
            hook = ContentView.keyHooks[ObjectIdentifier(browser)]
            if hook != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let take = try XCTUnwrap(hook)

        let toggle = try keyEvent(characters: "|", unshifted: "\\", keyCode: 42, modifiers: [.command, .shift], in: hostWindow)
        XCTAssertNil(take(toggle))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(browser.filteredOverviewTabs.count, 3)

        // Type "git" -> filters by URL to github.com/apple/swift without waking sleeping tabs.
        XCTAssertNil(take(try keyEvent(characters: "g", unshifted: "g", keyCode: 5, modifiers: [], in: hostWindow)))
        XCTAssertNil(take(try keyEvent(characters: "i", unshifted: "i", keyCode: 34, modifiers: [], in: hostWindow)))
        XCTAssertNil(take(try keyEvent(characters: "t", unshifted: "t", keyCode: 17, modifiers: [], in: hostWindow)))
        XCTAssertEqual(browser.tabOverviewQuery, "git")
        XCTAssertEqual(browser.filteredOverviewTabs.map(\.id), [second.id])
        XCTAssertEqual(browser.tabOverviewSelectedID, second.id)
        XCTAssertTrue(second.asleep)

        // Backspace edits the query.
        XCTAssertNil(take(try keyEvent(characters: "\u{7F}", unshifted: "\u{7F}", keyCode: 51, modifiers: [], in: hostWindow)))
        XCTAssertEqual(browser.tabOverviewQuery, "gi")

        // ⌘-modified keys are not typed into the filter.
        _ = take(try keyEvent(characters: "a", unshifted: "a", keyCode: 0, modifiers: [.command], in: hostWindow))
        XCTAssertEqual(browser.tabOverviewQuery, "gi")

        // First Esc clears the filter while keeping Tab Overview open.
        let escape = try keyEvent(characters: "\u{1B}", unshifted: "\u{1B}", keyCode: 53, modifiers: [], in: hostWindow)
        XCTAssertNil(take(escape))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(browser.tabOverviewQuery, "")
        XCTAssertEqual(browser.filteredOverviewTabs.count, 3)
        XCTAssertTrue(second.asleep)

        // Filter by title "Docs" and press Enter -> selects third tab and closes overview.
        XCTAssertNil(take(try keyEvent(characters: "D", unshifted: "d", keyCode: 2, modifiers: [.shift], in: hostWindow)))
        XCTAssertNil(take(try keyEvent(characters: "o", unshifted: "o", keyCode: 31, modifiers: [], in: hostWindow)))
        XCTAssertNil(take(try keyEvent(characters: "c", unshifted: "c", keyCode: 8, modifiers: [], in: hostWindow)))
        XCTAssertNil(take(try keyEvent(characters: "s", unshifted: "s", keyCode: 1, modifiers: [], in: hostWindow)))
        XCTAssertEqual(browser.filteredOverviewTabs.map(\.id), [third.id])

        // Re-test second Esc dismissal when filter is cleared.
        XCTAssertNil(take(escape))
        XCTAssertTrue(browser.tabOverview)
        XCTAssertEqual(browser.tabOverviewQuery, "")
        XCTAssertNil(take(escape))
        XCTAssertFalse(browser.tabOverview)
        XCTAssertTrue(second.asleep)
        XCTAssertTrue(third.asleep)
        XCTAssertEqual(browser.activeID, first.id)
    }

    private func keyEvent(
        characters: String,
        unshifted: String,
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        in window: NSWindow
    ) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: unshifted,
            isARepeat: false,
            keyCode: keyCode
        ))
    }
}
