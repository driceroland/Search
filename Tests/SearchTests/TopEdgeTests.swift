import AppKit
import WebKit
import XCTest
@testable import Search

/// The top of the window: what the menu bar's reveal in full screen pushes
/// the bars down by (idea 926), and the band along the top of a page leaving
/// what the page has to press there to the page (idea 928).
@MainActor
final class TopEdgeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    // MARK: FullScreenReveal.inset

    func testNothingOutsideFullScreen() {
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: false,
                    shown: true,
                    inContent: false,
                    revealAmount: 1,
                    contentTop: 1000,
                    barBottom: 937
                ),
            0
        )
    }

    func testNothingWhileTheTitleBarIsAway() {
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: false,
                    inContent: false,
                    revealAmount: 1,
                    contentTop: 1000,
                    barBottom: 937
                ),
            0
        )
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: true,
                    inContent: false,
                    revealAmount: 0,
                    contentTop: 1000,
                    barBottom: 937
                ),
            0
        )
        // Parked above the screen's top, out of sight.
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: true,
                    inContent: false,
                    revealAmount: nil,
                    contentTop: 1000,
                    barBottom: 1000
                ),
            0
        )
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: true,
                    inContent: false,
                    revealAmount: nil,
                    contentTop: 1000,
                    barBottom: 1060
                ),
            0
        )
    }

    /// The menu bar and the buttons' bar together, 37 and 26 points: the
    /// bars move down by all of it, not by the title bar's part alone.
    func testExactlyWhatCameDown() {
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: true,
                    inContent: false,
                    revealAmount: 1,
                    contentTop: 1000,
                    barBottom: 937
                ),
            63
        )
    }

    /// Half way through the slide, half way down.
    func testFollowsTheSlide() {
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: true,
                    inContent: false,
                    revealAmount: 0.5,
                    contentTop: 1000,
                    barBottom: 968.4
                ),
            32
        )
    }

    /// Room macOS already left at the top (the content moved down with the
    /// reveal) is not counted again: the gap the 1.0.17 strip showed.
    func testNeverTwice() {
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: true,
                    inContent: false,
                    revealAmount: 1,
                    contentTop: 937,
                    barBottom: 937
                ),
            0
        )
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: true,
                    inContent: false,
                    revealAmount: 1,
                    contentTop: 950,
                    barBottom: 937
                ),
            13
        )
    }

    /// A bar in the content moves down with its own push, so it gives none.
    /// Measured, it gave a slot more at each pass: 208 points after four (#2135).
    func testNothingFromABarInTheContent() {
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: true,
                    inContent: true,
                    revealAmount: 1,
                    contentTop: 1000,
                    barBottom: 896
                ),
            0,
            "a bar the push moves is never measured"
        )
        XCTAssertEqual(
            FullScreenReveal
                .inset(
                    fullScreen: true,
                    shown: true,
                    inContent: false,
                    revealAmount: 1,
                    contentTop: 1000,
                    barBottom: 968
                ),
            32,
            "the title bar out of the content still is"
        )
    }

    // MARK: The title bar in full screen (idea 934)

    /// AppKit's own number for the most the full-screen title bar shows,
    /// where it answers: the height of what comes down with the menu bar.
    private func fullScreenMost(_ window: NSWindow) -> CGFloat? {
        guard let frame = window.contentView?.superview else {
            return nil
        }
        let sel = NSSelectorFromString("fullScreenTitlebarMaxHeight")
        guard frame.responds(to: sel) else {
            return nil
        }
        typealias Get = @convention(c) (AnyObject, Selector) -> CGFloat
        return unsafeBitCast(frame.method(for: sel), to: Get.self)(frame, sel)
    }

    private final class SearchWindow: NSWindow {
        // AppKit forbids setting the bit without a native Space transition.
        var simulatedFullScreen = false

        override var styleMask: StyleMask {
            get { simulatedFullScreen ? super.styleMask.union(.fullScreen) : super.styleMask }
            set { super.styleMask = newValue }
        }
    }

    /// A window dressed as Search's (Windows.swift, ContentView.dress), with
    /// the title bar's container grown to the strip as Lights does. Never
    /// ordered in.
    private func searchWindow() -> SearchWindow {
        _ = NSApplication.shared
        let window = SearchWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        if let container = window.standardWindowButton(.closeButton)?.superview?.superview {
            var frame = container.frame
            frame.size.height = 52
            frame.origin.y = window.frame.height - 52
            container.frame = frame
        }
        return window
    }

    /// Going full screen adds nothing to the title bar: no toolbar, the
    /// same style, and the one accessory, the reveal's, takes no height,
    /// so what comes down is the menu bar and macOS's own title bar, as in
    /// Safari. A bottom accessory, as in 1.0.18, took 36 points more.
    func testFullScreenAddsNoHeightToTheTitleBar() {
        let window = searchWindow()
        let room = window.frame.height - window.contentLayoutRect.height
        let most = fullScreenMost(window)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let reveal = FullScreenReveal(window: window, browser: browser)
        reveal.entering()
        window.contentView?.superview?.layoutSubtreeIfNeeded()

        XCTAssertNil(window.toolbar, "no toolbar, not even an empty one")
        XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
        XCTAssertTrue(window.titlebarAppearsTransparent)
        XCTAssertEqual(window.titleVisibility, .hidden)
        XCTAssertEqual(window.titlebarAccessoryViewControllers.count, 1)
        let bar = window.titlebarAccessoryViewControllers.first
        XCTAssertEqual(bar?.layoutAttribute, .trailing, "beside the buttons, not a row of its own under them")
        XCTAssertEqual(bar?.fullScreenMinHeight, 0, "away with the menu bar")
        XCTAssertEqual(window.frame.height - window.contentLayoutRect.height, room, "the title bar no taller")
        if let most {
            XCTAssertEqual(fullScreenMost(window), most, "what comes down in full screen no taller")
        }

        reveal.leaving()
        XCTAssertTrue(window.titlebarAccessoryViewControllers.isEmpty)
        XCTAssertEqual(window.frame.height - window.contentLayoutRect.height, room)
        window.close()
    }

    /// What 1.0.18 did, kept as the measure of the fix: a bottom accessory,
    /// however small its view, made the title bar taller.
    func testABottomAccessoryWouldAddARow() {
        let window = searchWindow()
        let room = window.frame.height - window.contentLayoutRect.height
        let bar = NSTitlebarAccessoryViewController()
        bar.view = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 1))
        bar.layoutAttribute = .bottom
        bar.fullScreenMinHeight = 0
        window.addTitlebarAccessoryViewController(bar)
        XCTAssertGreaterThan(window.frame.height - window.contentLayoutRect.height, room)
        window.close()
    }

    // MARK: Search's own buttons in full screen (#2135)

    func testNativeTitleBarIsHiddenOnlyWhileUsingOwnButtonsInFullScreen() throws {
        let browser = Browser(record: WindowRecord())
        let saved = browser.prefs.lightsInFullScreen
        defer {
            browser.prefs.lightsInFullScreen = saved
            browser.closeAll()
        }
        let parts = try XCTUnwrap(inFullScreen(browser, own: true, restored: false, wrapped: false))
        defer {
            parts.reveal.leaving()
            parts.window.close()
            parts.bar.close()
        }

        browser.prefs.lightsInFullScreen = true
        let titleBar = try XCTUnwrap(parts.reveal.container)
        parts.reveal.measure()
        XCTAssertFalse(titleBar.isHidden)
        XCTAssertFalse(parts.bar.ignoresMouseEvents)

        parts.window.simulatedFullScreen = true
        browser.fullScreen = true
        parts.reveal.measure()
        XCTAssertTrue(titleBar.isHidden)
        XCTAssertTrue(parts.bar.ignoresMouseEvents)
        XCTAssertFalse(parts.window.ignoresMouseEvents)
        XCTAssertFalse(parts.row.isHiddenOrHasHiddenAncestor)
        XCTAssertEqual(browser.revealPush, 0)

        browser.prefs.lightsInFullScreen = false
        parts.reveal.measure()
        XCTAssertFalse(titleBar.isHidden)
        XCTAssertFalse(parts.bar.ignoresMouseEvents)

        browser.prefs.lightsInFullScreen = true
        parts.reveal.measure()
        XCTAssertTrue(titleBar.isHidden)

        // willExit arrives before AppKit removes the full-screen style.
        parts.reveal.leaving()
        XCTAssertFalse(titleBar.isHidden)
        XCTAssertFalse(parts.bar.ignoresMouseEvents)
        parts.reveal.measure()
        XCTAssertFalse(titleBar.isHidden)
    }

    /// A window as full screen leaves it: the title bar's container out in a
    /// window of its own. `own`: Settings › Window buttons beside the tabs in
    /// full screen on, so our three sit in a slot of the content, as SwiftUI
    /// hosts them (FullScreenLights). The window then answers with ours for
    /// its close button (macOS 27.2.1). `restored`: the title bar is out
    /// before setup, as for a window put back in full screen at launch.
    /// `wrapped`: one more view around the container in its window. The
    /// reveal and Lights go in as ContentView.dress does. AppKit's close
    /// button and spacing are taken first, while the window still gives them.
    private func inFullScreen(_ browser: Browser, own: Bool, restored: Bool, wrapped: Bool)
        -> (
            window: SearchWindow,
            bar: NSWindow,
            reveal: FullScreenReveal,
            row: FullScreenLights.Row,
            close: NSButton,
            spacing: CGFloat
        )? {
        let window = searchWindow()
        guard let close = window.standardWindowButton(.closeButton),
              let mini = window.standardWindowButton(.miniaturizeButton),
              let container = close.superview?.superview,
              let content = window.contentView else {
            return nil
        }
        let spacing = mini.frame.minX - close.frame.minX
        let bar = NSWindow(
            contentRect: NSRect(x: -20000, y: -20000, width: 900, height: Metrics.strip),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        bar.isReleasedWhenClosed = false
        guard let top = bar.contentView else {
            return nil
        }
        let host = wrapped ? NSView(frame: top.bounds) : top
        if wrapped {
            top.addSubview(host)
        }
        func out() {
            container.removeFromSuperview()
            host.addSubview(container)
        }

        if restored {
            out()
        }
        let reveal = FullScreenReveal.of(window, browser: browser)
        reveal.entering()
        Lights.keep(window, centreX: { _ in Lights.centre.x }) {}
        if !restored {
            out()
        }

        let row = FullScreenLights.Row(vertical: false)
        if own {
            let slot = NSView(frame: NSRect(
                x: 0,
                y: content.bounds.height - Metrics.strip,
                width: 90,
                height: Metrics.strip
            ))
            row.frame = slot.bounds
            slot.addSubview(row)
            content.addSubview(slot)
            row.layout()
        }
        return (window, bar, reveal, row, close, spacing)
    }

    /// The reveal measures macOS's title bar, wherever full screen puts it.
    /// Never our own buttons' slot in the content: the push moves that slot,
    /// so the bars went down a slot more at each pass (#2135). Entering, put
    /// back in full screen, after the profiles trade windows (#2005), and
    /// with the setting then turned off.
    func testOwnButtonsInTheContentAreNeverTakenForTheTitleBar() throws {
        for restored in [false, true] {
            let browser = Browser(record: WindowRecord()), other = Browser(record: WindowRecord())
            defer {
                browser.closeAll()
                other.closeAll()
            }
            let parts = try XCTUnwrap(inFullScreen(browser, own: true, restored: restored, wrapped: false))
            defer {
                parts.reveal.leaving()
                parts.window.close()
                parts.bar.close()
            }
            let content = try XCTUnwrap(parts.window.contentView)

            let found = try XCTUnwrap(parts.reveal.container, "a title bar found (restored: \(restored))")
            XCTAssertFalse(
                found.isDescendant(of: content),
                "never a view in the content the push moves (restored: \(restored))"
            )
            XCTAssertTrue(
                parts.close.isDescendant(of: found),
                "AppKit's title bar, with its own close button (restored: \(restored))"
            )
            XCTAssertTrue(found.window === parts.bar, "in the window full screen gives it (restored: \(restored))")
            XCTAssertTrue(
                FullScreenReveal.of(parts.window, browser: other).container === found,
                "the same title bar once another browser has the window (restored: \(restored))"
            )

            parts.row.superview?.removeFromSuperview()
            XCTAssertTrue(
                parts.reveal.container === found,
                "the setting turned off: the same title bar, now the window's answer (restored: \(restored))"
            )
        }
    }

    /// Setting off: no Row. The reveal takes the window's answer, as 1.0.26
    /// did, on any macOS. One more view around the container in its window
    /// changes nothing. The walk alone stopped at that view (#2135).
    func testWithoutOwnButtonsTheTitleBarIsTheWindowsAnswer() throws {
        for restored in [false, true] {
            for wrapped in [false, true] {
                let browser = Browser(record: WindowRecord())
                defer { browser.closeAll() }
                let parts = try XCTUnwrap(inFullScreen(browser, own: false, restored: restored, wrapped: wrapped))
                defer {
                    parts.reveal.leaving()
                    parts.window.close()
                    parts.bar.close()
                }
                let asked = try XCTUnwrap(parts.window.standardWindowButton(.closeButton)?.superview?.superview)
                XCTAssertTrue(
                    parts.close.isDescendant(of: asked),
                    "the window answers with AppKit's own (restored: \(restored), wrapped: \(wrapped))"
                )
                XCTAssertTrue(
                    parts.reveal.container === asked,
                    "the window's answer, as 1.0.26 took it (restored: \(restored), wrapped: \(wrapped))"
                )
            }
        }
    }

    /// Our three stand as far apart as AppKit's, measured here. Asking the
    /// window in full screen gives their own 20, 3 closer than macOS's on
    /// macOS 27.2.1 (#2135). Entering, and put back in full screen.
    func testOwnButtonsAreAsFarApartAsAppKits() throws {
        for restored in [false, true] {
            let browser = Browser(record: WindowRecord())
            defer { browser.closeAll() }
            let parts = try XCTUnwrap(inFullScreen(browser, own: true, restored: restored, wrapped: false))
            defer {
                parts.reveal.leaving()
                parts.window.close()
                parts.bar.close()
            }
            XCTAssertTrue(
                (16...32).contains(parts.spacing),
                "AppKit's spacing read off its own buttons: \(parts.spacing)"
            )

            let buttons = parts.row.buttons
            XCTAssertEqual(buttons.count, 3, "close, minimize and zoom")
            guard buttons.count == 3 else {
                continue
            }
            XCTAssertEqual(
                buttons[1].frame.midX - buttons[0].frame.midX,
                parts.spacing,
                accuracy: 1,
                "close to minimize as AppKit's (restored: \(restored))"
            )
            XCTAssertEqual(
                buttons[2].frame.midX - buttons[1].frame.midX,
                parts.spacing,
                accuracy: 1,
                "minimize to zoom as AppKit's (restored: \(restored))"
            )
        }
    }

    // MARK: DragStrip over a page

    private func band() -> (NSView, DragStrip.Strip) {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let strip = DragStrip.Strip(frame: NSRect(x: 0, y: 588, width: 800, height: 12))
        strip.overPage = true
        root.addSubview(strip)
        return (root, strip)
    }

    func testTheBandIsTheWindowsOverEmptyPage() {
        let (root, strip) = band()
        XCTAssertTrue(root.hitTest(NSPoint(x: 600, y: 594)) === strip)
    }

    /// Where the page said it has a field, the press goes to the page.
    func testTheBandLeavesTheFieldToThePage() {
        let (root, strip) = band()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 592))
        root.addSubview(web, positioned: .below, relativeTo: strip)
        strip.passing = [NSRect(x: 0, y: 560, width: 360, height: 40)]
        XCTAssertTrue(
            root.hitTest(NSPoint(x: 120, y: 594)) === strip,
            "without the page's answer kept, still the window's"
        )
        strip.page = web
        let over = root.hitTest(NSPoint(x: 120, y: 590))
        XCTAssertTrue(
            over.map { $0 === web || $0.isDescendant(of: web) } ?? false,
            "over the field the press is the page's"
        )
        XCTAssertTrue(root.hitTest(NSPoint(x: 600, y: 594)) === strip, "beside it, still the window's")
        web.isHidden = true
        XCTAssertTrue(root.hitTest(NSPoint(x: 120, y: 590)) === strip, "a page no longer shown takes nothing")
    }

    /// A band that isn't over a page (the column's, the strip's) never
    /// keeps a page's answer.
    func testOnlyOverAPage() {
        let (_, strip) = band()
        strip.passing = [NSRect(x: 0, y: 560, width: 360, height: 40)]
        strip.overPage = false
        XCTAssertTrue(strip.passing.isEmpty)
    }

    func testThePagesScriptParses() throws {
        let script = PageUnder.script(x: 10, y: 5)
        XCTAssertTrue(script.contains("elementFromPoint(x, y)"))
        XCTAssertTrue(script.contains("/\\S/.test"), "the text test's pattern reaches the page unescaped")
        XCTAssertTrue(script.hasSuffix("})(10.0, 5.0)"))
    }
}
