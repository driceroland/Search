import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The column narrowed by its edge, from its usual width to the least, with
/// a button per space and the fold door on and off (idea 1010): its rows
/// keep their insets on both sides, the foot stays inside it, and the
/// first door of the lights' row stays clear of the zoom button. Drawn in
/// a borderless window far off every screen, never activated; what is
/// measured is the picture itself.
@MainActor
final class NarrowColumnTests: XCTestCase {
    private var browsers: [Browser] = []
    private var windows: [NSWindow] = []
    private var restorePreferences: (() -> Void)?
    private var activationPolicy: NSApplication.ActivationPolicy?

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func tearDown() async throws {
        for window in windows {
            window.contentView = nil
            window.close()
        }
        for browser in browsers {
            browser.closeAll()
        }
        restorePreferences?()
        if let activationPolicy {
            NSApp.setActivationPolicy(activationPolicy)
        }
        windows.removeAll()
        browsers.removeAll()
        try await Task.sleep(for: .milliseconds(250))
        try await super.tearDown()
    }

    /// The column's width while its edge is held, as the window has it.
    private final class Held: ObservableObject {
        @Published var width: CGFloat?
    }

    private struct Column: View {
        let browser: Browser
        @ObservedObject var prefs: Preferences
        @ObservedObject var held: Held
        var body: some View {
            SideBar(browser: browser, prefs: prefs, onDrag: { held.width = $0 })
                .frame(width: held.width ?? prefs.columnWidth, height: NarrowColumnTests.height)
        }
    }

    static let height: CGFloat = 400

    func testInsetsAndLightsAtEveryWidth() async throws {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (
            prefs.sidebar,
            prefs.usesSpaces,
            prefs.spaceButtons,
            prefs.foldButton,
            prefs.sideWidth,
            prefs.sideHides,
            prefs.sidePosition,
            prefs.narrowsToIcons
        )
        restorePreferences = {
            (
                prefs.sidebar,
                prefs.usesSpaces,
                prefs.spaceButtons,
                prefs.foldButton,
                prefs.sideWidth,
                prefs.sideHides,
                prefs.sidePosition,
                prefs.narrowsToIcons
            ) = previous
        }
        // Titles all the way down to the least width, as before narrowing
        // to icons was built in (27 Nov 2026): the insets there still count
        // for a column held under the line while the edge is dragged.
        prefs.narrowsToIcons = false
        prefs.sidebar = true
        // On the left, where the lights are: a test before this one may have
        // left the column on the right, and its edge's line then drawn at x 0.
        prefs.sidePosition = .left
        prefs.sideHides = false
        prefs.usesSpaces = true
        prefs.sideWidth = Metrics.side
        let zoom = zoomEnd()

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        browser.tabs.last?.restore(
            url: URL(string: "about:blank#one")!,
            title: "A rather long title for a row of the column"
        )
        for name in ["Work", "Home", "Read", "Code"] {
            browser.addSpace(named: name)
        }
        browser.switchSpace(index: 0)

        let held = Held()
        let host = NSHostingView(rootView: Column(browser: browser, prefs: prefs, held: held))
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: Metrics.side, height: Self.height),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        windows.append(window)

        for (buttons, fold) in [(false, false), (true, false), (false, true), (true, true)] {
            prefs.spaceButtons = buttons
            prefs.foldButton = fold
            var usual: (lead: CGFloat, trail: CGFloat)?
            prefs.sideWidth = Metrics.side
            // The edge held and pulled in, a step at a time, then let go at
            // the least width, as a hand does it (Bench "edgetime").
            let steps = Array(stride(from: Metrics.side, through: Metrics.sideMin, by: -8))
            for (step, width) in (steps + [Metrics.sideMin]).enumerated() {
                let letGo = step == steps.count
                if letGo {
                    prefs.sideWidth = width
                    NotificationCenter.default.post(name: Bench.edgeHeld, object: nil)
                } else {
                    NotificationCenter.default.post(name: Bench.edgeHeld, object: width)
                }
                window.setFrame(NSRect(x: -20_000, y: -20_000, width: width, height: Self.height), display: false)
                try await Task.sleep(for: .milliseconds(500))
                let shot = try picture(host, width: width)
                let label = "space buttons \(buttons), fold door \(fold), width \(Int(width))\(letGo ? " let go" : "")"
                // Under about 176, back, forward and reload go down to a row
                // of their own under the lights, and the rows with them.
                let below = SideBar.helmBelow(width, lightsAway: false, prefs: prefs)
                if let folder = ProcessInfo.processInfo.environment["NARROW_SHOTS"] {
                    let name = "\(folder)/b\(buttons ? 1 : 0)f\(fold ? 1 : 0)-\(Int(width))\(letGo ? "-letgo" : "").png"
                    try shot.rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: name))
                }
                let row = try XCTUnwrap(
                    shot.span(56 + (below ? SideBar.helmRow : 0)),
                    "\(label): the tab's row is drawn"
                )
                let lead = row.lowerBound, trail = width - row.upperBound
                print(String(
                    format: "%@: row lead %.1f trail %.1f, first door %.1f (zoom ends %.1f), foot %.1f–%.1f",
                    label,
                    lead,
                    trail,
                    shot.span(26)?.lowerBound ?? -1,
                    zoom,
                    shot.span(Self.height - 23)?.lowerBound ?? -1,
                    shot.span(Self.height - 23)?.upperBound ?? -1
                ))
                if let usual {
                    XCTAssertEqual(lead, usual.lead, accuracy: 1, "\(label): the row keeps its left inset")
                    XCTAssertEqual(trail, usual.trail, accuracy: 1, "\(label): and its right one")
                } else {
                    usual = (lead, trail)
                    XCTAssertEqual(lead, trail, accuracy: 1, "\(label): at the usual width the insets match")
                }
                // The first door's glyph, at least 4 in from its box: the box
                // clear of the zoom button. Gone down, back, forward and
                // reload start at the rows' own inset, inside the column, and
                // the lights' row keeps only the fold door, where it fits.
                if below {
                    let helm = try XCTUnwrap(
                        shot.span(Metrics.strip + 13),
                        "\(label): back, forward and reload have their row"
                    )
                    XCTAssertGreaterThanOrEqual(helm.lowerBound, 10, "\(label): back starts at the rows' inset")
                    XCTAssertLessThanOrEqual(helm.upperBound, width - 6, "\(label): reload ends inside the column")
                    if let door = shot.span(26) {
                        XCTAssertTrue(fold, "\(label): only the fold door stays beside the lights")
                        XCTAssertGreaterThanOrEqual(
                            door.lowerBound,
                            zoom + 4,
                            "\(label): the fold door is clear of the zoom button"
                        )
                        XCTAssertLessThanOrEqual(door.upperBound, width - 6, "\(label): and inside the column")
                    }
                } else {
                    let door = try XCTUnwrap(shot.span(26), "\(label): the lights' row has its doors")
                    XCTAssertGreaterThanOrEqual(
                        door.lowerBound,
                        zoom + 4,
                        "\(label): the first door is clear of the zoom button"
                    )
                    XCTAssertLessThanOrEqual(door.upperBound, width - 6, "\(label): and the last inside the column")
                }
                if let foot = shot.span(Self.height - 23) {
                    XCTAssertGreaterThanOrEqual(foot.lowerBound, 8, "\(label): the foot starts inside the column")
                    XCTAssertLessThanOrEqual(foot.upperBound, width - 8, "\(label): and ends inside it")
                }
            }
        }
    }

    /// The fold door gives way where the row has no room for it: in full
    /// screen, with no lights, the three doors alone fill the least width,
    /// and before the column could go under 176 that never came up. With
    /// the address above the page the three doors aren't in the column's
    /// row at all, and the fold door has it to itself; back, forward and
    /// reload never go down under the lights there either, where they are
    /// already above the page (Toolbar).
    func testTheFoldDoorGivesWayWhenTheDoorsFillTheRow() {
        let prefs = Shared.prefs
        let saved = (
            prefs.foldButton,
            prefs.hidesBack,
            prefs.hidesForward,
            prefs.hidesReload,
            prefs.sidebar,
            prefs.addressLine,
            prefs.addressPlace
        )
        defer {
            (
                prefs.foldButton,
                prefs.hidesBack,
                prefs.hidesForward,
                prefs.hidesReload,
                prefs.sidebar,
                prefs.addressLine,
                prefs.addressPlace
            ) = saved
        }
        prefs.foldButton = true
        prefs.hidesBack = false
        prefs.hidesForward = false
        prefs.hidesReload = false
        prefs.sidebar = true
        prefs.addressLine = true
        prefs.addressPlace = .side

        // Beside the lights the fold door goes once the lights would have
        // less than their least (72, at 208 with the three doors' 86); with
        // no lights the three doors fill the row alone at the least width
        // (136: the column's padding, the doors and the fold door).
        XCTAssertFalse(SideBar.folds(prefs, width: Metrics.sideMin, lightsAway: false))
        XCTAssertFalse(SideBar.folds(prefs, width: 207, lightsAway: false))
        XCTAssertTrue(SideBar.folds(prefs, width: 208, lightsAway: false))
        XCTAssertFalse(SideBar.folds(prefs, width: Metrics.sideMin, lightsAway: true))
        XCTAssertFalse(SideBar.folds(prefs, width: Metrics.sideMin + 15, lightsAway: true))
        XCTAssertTrue(SideBar.folds(prefs, width: Metrics.sideMin + 16, lightsAway: true))

        // Back, forward and reload go down under the lights only in the
        // column: the least width has no room for them beside the lights.
        XCTAssertTrue(SideBar.helmBelow(Metrics.sideMin, lightsAway: false, prefs: prefs))
        XCTAssertFalse(SideBar.helmBelow(176, lightsAway: false, prefs: prefs))
        XCTAssertFalse(SideBar.helmBelow(Metrics.sideMin, lightsAway: true, prefs: prefs))

        // The address above the page: no doors in the column's row.
        prefs.addressPlace = .page
        XCTAssertFalse(SideBar.helmBelow(Metrics.sideMin, lightsAway: false, prefs: prefs))
        XCTAssertTrue(SideBar.folds(prefs, width: Metrics.sideMin, lightsAway: true))
    }

    /// A long title runs as near the row's right end as the icon sits from
    /// its left, ellipsis and all (idea 1032): the row's spacing before a
    /// Spacer kept it 8 points further in, and its ellipsis further still.
    func testLongTitleEndsAsNearTheRightAsTheIconStartsOnTheLeft() async throws {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = Shared.prefs
        let previous = (
            prefs.sidebar,
            prefs.usesSpaces,
            prefs.sideWidth,
            prefs.sideHides,
            prefs.sidePosition,
            prefs.narrowsToIcons
        )
        restorePreferences = {
            (
                prefs.sidebar,
                prefs.usesSpaces,
                prefs.sideWidth,
                prefs.sideHides,
                prefs.sidePosition,
                prefs.narrowsToIcons
            ) = previous
        }
        // Titles under the line too, as before narrowing to icons was built in.
        prefs.narrowsToIcons = false
        prefs.sidebar = true
        prefs.sidePosition = .left
        prefs.sideHides = false
        prefs.usesSpaces = false
        prefs.sideWidth = Metrics.side

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.folded = false
        browser.tabs.last?.restore(
            url: URL(string: "about:blank#one")!,
            title: "A rather long title for a row of the column"
        )
        let held = Held()
        let host = NSHostingView(rootView: Column(browser: browser, prefs: prefs, held: held))
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: Metrics.side, height: Self.height),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        windows.append(window)

        for width in stride(from: Metrics.side, through: Metrics.sideMin, by: -12) {
            prefs.sideWidth = width
            window.setFrame(NSRect(x: -20_000, y: -20_000, width: width, height: Self.height), display: false)
            try await Task.sleep(for: .milliseconds(400))
            let shot = try picture(host, width: width)
            // Back, forward and reload gone down under the lights, the row
            // with them.
            let down = SideBar.helmBelow(width, lightsAway: false, prefs: prefs) ? SideBar.helmRow : 0
            let pill = try XCTUnwrap(shot.span(56 + down), "width \(Int(width)): the tab's row is drawn")
            // The title's ink: what is far darker than the row's grey.
            let ground = shot.colour(Int((pill.lowerBound + 3) * shot.scale), 66 + down)
            var last = -1
            for y in stride(from: 58.0 + down, through: 74.0 + down, by: 0.5) {
                for x in Int((pill.lowerBound + 30) * shot.scale)..<Int((pill.upperBound - 1) * shot.scale) {
                    let c = shot.colour(x, CGFloat(y))
                    if abs(c.redComponent - ground.redComponent) + abs(c.greenComponent - ground.greenComponent)
                        + abs(c.blueComponent - ground.blueComponent) > 0.9 {
                        last = max(last, x)
                    }
                }
            }
            XCTAssertGreaterThan(last, 0, "width \(Int(width)): the title is drawn")
            let trail = pill.upperBound - CGFloat(last + 1) / shot.scale
            print(String(format: "width %.0f: title ends %.1f from the row's end", width, trail))
            // The icon sits 10 in; the ellipsis ends within part of a letter of
            // that (19.5 to 25 before, as the Spacer's spacing held it off).
            // Down to Metrics.sideMin the next letter that didn't fit is now
            // and then a wide one: 16.5 at 148, while 176 and up keep the 15
            // they ended within on main.
            let bound: CGFloat = width >= 176 ? 15 : 17
            XCTAssertLessThanOrEqual(
                trail,
                bound,
                "width \(Int(width)): the title runs as near the right as the icon the left"
            )
        }
    }

    /// Settings › Space out back, forward and reload (#2335): gone down to
    /// their own row under the lights, the three doors each take an equal
    /// share of it, 4 points apart as the pinned squares are. Measured on
    /// the glyphs' ink, which sits up to a point off its door's middle.
    func testSpacedOutBackForwardAndReloadEachTakeAThirdOfTheirRow() async throws {
        let (prefs, host, window) = try narrowColumn()
        prefs.evenHelm = true
        for width: CGFloat in [120, 136, 152, 168, 175] {
            XCTAssertTrue(
                SideBar.helmBelow(width, lightsAway: false, prefs: prefs),
                "width \(Int(width)): the doors are down under the lights"
            )
            let middles = try await helmInk(host, window, prefs, width: width)
            print("spaced out, width \(Int(width)): doors' ink at \(middles.map { String(format: "%.1f", $0) })")
            XCTAssertEqual(
                middles.count,
                3,
                "width \(Int(width)): back, forward and reload in the row under the lights"
            )
            for (door, middle) in zip(0..., middles) {
                XCTAssertEqual(
                    middle,
                    spreadMiddle(door, width: width),
                    accuracy: 1.5,
                    "width \(Int(width)): door \(door + 1) in the middle of its third of the row"
                )
            }
        }
    }

    /// Off, as it is unless turned on: the three doors stay together from
    /// the row's first edge, 4 points apart, where they were before the
    /// switch came (their ink at 22.2, 53.8 and 83.0 at every width).
    func testBackForwardAndReloadStayAtTheRowsStartUnlessSpacedOut() async throws {
        let (prefs, host, window) = try narrowColumn()
        XCTAssertFalse(prefs.evenHelm, "not spaced out")
        for width: CGFloat in [120, 136, 152, 168, 175] {
            let middles = try await helmInk(host, window, prefs, width: width)
            XCTAssertEqual(
                middles.count,
                3,
                "width \(Int(width)): back, forward and reload in the row under the lights"
            )
            for (door, middle) in zip(0..., middles) {
                XCTAssertEqual(
                    middle,
                    startMiddle(door),
                    accuracy: 1.5,
                    "width \(Int(width)): door \(door + 1) where it was, from the row's first edge"
                )
            }
        }
    }

    /// With one of them hidden in Settings (idea 815), the two left go down
    /// under 146 and, spaced out, split the row in halves.
    func testTwoDoorsSpacedOutSplitTheirRowInHalves() async throws {
        let (prefs, host, window) = try narrowColumn()
        prefs.evenHelm = true
        prefs.hidesForward = true
        for width: CGFloat in [120, 132, 145] {
            XCTAssertTrue(
                SideBar.helmBelow(width, lightsAway: false, prefs: prefs),
                "width \(Int(width)): the two doors are down under the lights"
            )
            let middles = try await helmInk(host, window, prefs, width: width)
            XCTAssertEqual(middles.count, 2, "width \(Int(width)): back and reload in the row under the lights")
            for (door, middle) in zip(0..., middles) {
                XCTAssertEqual(
                    middle,
                    spreadMiddle(door, width: width, doors: 2),
                    accuracy: 1.5,
                    "width \(Int(width)): door \(door + 1) in the middle of its half of the row"
                )
            }
        }
    }

    /// Beside the lights, from 176 up, the switch changes nothing: it is
    /// only for the row of their own the doors go down to.
    func testBesideTheLightsTheDoorsStayPutSpacedOutOrNot() async throws {
        let (prefs, host, window) = try narrowColumn()
        for width: CGFloat in [176, Metrics.side] {
            XCTAssertFalse(
                SideBar.helmBelow(width, lightsAway: false, prefs: prefs),
                "width \(Int(width)): the doors are beside the lights"
            )
            prefs.evenHelm = false
            let off = try await helmInk(host, window, prefs, width: width, band: 18...34)
            prefs.evenHelm = true
            let on = try await helmInk(host, window, prefs, width: width, band: 18...34)
            XCTAssertEqual(off.count, 3, "width \(Int(width)): back, forward and reload beside the lights")
            XCTAssertEqual(on.count, off.count, "width \(Int(width)): spaced out, the same doors")
            for (door, (was, now)) in zip(0..., zip(off, on)) {
                XCTAssertEqual(now, was, accuracy: 0.5, "width \(Int(width)): door \(door + 1) where it was")
            }
        }
    }

    /// Turned on in Settings with the column in sight, as it is usually set
    /// (the address in it under the doors, narrowing to icons left on, dark,
    /// about 165 wide), the doors move from the row's start to their thirds
    /// (#2335). Drawn first with the switch off, then flipped as the
    /// Settings switch does, so a live flip is what is checked.
    func testTurnedOnWhileInSightTheDoorsMoveToTheirThirds() async throws {
        let (prefs, host, window) = try narrowColumn()
        prefs.narrowsToIcons = true
        prefs.addressLine = true
        window.appearance = NSAppearance(named: .darkAqua)
        for width: CGFloat in [165, 160, 120] {
            prefs.evenHelm = false
            let off = try await helmInk(host, window, prefs, width: width)
            XCTAssertEqual(off.count, 3, "width \(Int(width)): back, forward and reload in the row under the lights")
            for (door, middle) in zip(0..., off) {
                XCTAssertEqual(
                    middle,
                    startMiddle(door),
                    accuracy: 1.5,
                    "width \(Int(width)), off: door \(door + 1) from the row's first edge"
                )
            }
            withAnimation(Motion.glide) { prefs.evenHelm = true }
            let on = try await helmInk(host, window, prefs, width: width)
            print("turned on in sight, width \(Int(width)): doors' ink at \(on.map { String(format: "%.1f", $0) })")
            XCTAssertEqual(on.count, 3, "width \(Int(width)): spaced out, the same three doors")
            for (door, middle) in zip(0..., on) {
                XCTAssertEqual(
                    middle,
                    spreadMiddle(door, width: width),
                    accuracy: 1.5,
                    "width \(Int(width)), turned on: door \(door + 1) in the middle of its third of the row"
                )
            }
        }
    }

    /// In full screen macOS takes the lights away, and the doors keep the
    /// lights' row rather than going down. As narrow as the column is where
    /// they'd go down, with nothing else in that row, they space out across
    /// it as they do across their own row under the lights (#2335). Drawn
    /// with the address in the column and dark, the switch flipped as
    /// Settings does; from 176 up they stay at the row's start.
    func testInFullScreenTheDoorsSpaceOutAcrossTheTopRow() async throws {
        let (prefs, host, window) = try narrowColumn()
        let browser = try XCTUnwrap(browsers.last)
        prefs.narrowsToIcons = true
        prefs.addressLine = true
        window.appearance = NSAppearance(named: .darkAqua)
        browser.fullScreen = true
        XCTAssertTrue(browser.lightsAway, "the lights gone, as macOS takes them in full screen")
        for width: CGFloat in [165, 160, 120] {
            XCTAssertFalse(
                SideBar.helmBelow(width, lightsAway: true, prefs: prefs),
                "width \(Int(width)): the doors keep the top row"
            )
            prefs.evenHelm = false
            let off = try await helmInk(host, window, prefs, width: width, band: 18...34)
            XCTAssertEqual(off.count, 3, "width \(Int(width)): back, forward and reload in the top row")
            for (door, middle) in zip(0..., off) {
                XCTAssertEqual(
                    middle,
                    startMiddle(door),
                    accuracy: 1.5,
                    "width \(Int(width)), off: door \(door + 1) from the row's first edge"
                )
            }
            withAnimation(Motion.glide) { prefs.evenHelm = true }
            let on = try await helmInk(host, window, prefs, width: width, band: 18...34)
            print("full screen, turned on, width \(Int(width)): doors' ink at \(on.map { String(format: "%.1f", $0) })")
            XCTAssertEqual(on.count, 3, "width \(Int(width)): spaced out, the same three doors")
            for (door, middle) in zip(0..., on) {
                XCTAssertEqual(
                    middle,
                    spreadMiddle(door, width: width),
                    accuracy: 1.5,
                    "width \(Int(width)), full screen, turned on: door \(door + 1) in the middle of its third of the row"
                )
            }
        }
        for width: CGFloat in [176, Metrics.side] {
            prefs.evenHelm = true
            let on = try await helmInk(host, window, prefs, width: width, band: 18...34)
            XCTAssertEqual(on.count, 3, "width \(Int(width)): back, forward and reload in the top row")
            for (door, middle) in zip(0..., on) {
                XCTAssertEqual(
                    middle,
                    startMiddle(door),
                    accuracy: 1.5,
                    "width \(Int(width)), full screen: door \(door + 1) still from the row's first edge"
                )
            }
        }
    }

    /// In full screen the doors share the top row out only when it holds
    /// them alone (SideBar.spreadsUp): not with the sidebar button at its
    /// start, which fits from 136 up with three doors, nor with Buttons at
    /// the top at its end, nor with the doors up above the page with the
    /// address. Narrower than the sidebar button fits, it gives way and
    /// they spread, as they do anywhere under 176 otherwise.
    func testInFullScreenTheDoorsSpreadOnlyWhenTheRowIsTheirs() throws {
        let prefs = columnPrefs()
        prefs.evenHelm = true
        func spreads(_ width: CGFloat, lightsAway: Bool = true, doorsTop: Bool = false) -> Bool {
            SideBar.spreadsUp(
                width,
                lightsAway: lightsAway,
                fold: SideBar.folds(prefs, width: width, lightsAway: lightsAway),
                doorsTop: doorsTop,
                prefs: prefs
            )
        }
        for width: CGFloat in [120, 135, 136, 150, 165, 175] {
            XCTAssertTrue(spreads(width), "full screen, width \(Int(width)): spread across the top row")
            XCTAssertFalse(
                spreads(width, lightsAway: false),
                "width \(Int(width)), with the lights: they go down instead"
            )
            XCTAssertFalse(
                spreads(width, doorsTop: true),
                "width \(Int(width)): not with Buttons at the top in the row"
            )
        }
        for width: CGFloat in [176, Metrics.side] {
            XCTAssertFalse(
                spreads(width),
                "full screen, width \(Int(width)): where they'd stay beside the lights, at the row's start"
            )
        }
        prefs.foldButton = true
        for width: CGFloat in [136, 150, 165, 175] {
            XCTAssertTrue(
                SideBar.folds(prefs, width: width, lightsAway: true),
                "width \(Int(width)): the sidebar button fits"
            )
            XCTAssertFalse(spreads(width), "width \(Int(width)): not with the sidebar button in the row")
        }
        for width: CGFloat in [120, 135] {
            XCTAssertFalse(
                SideBar.folds(prefs, width: width, lightsAway: true),
                "width \(Int(width)): the sidebar button gives way"
            )
            XCTAssertTrue(spreads(width), "width \(Int(width)): with it gone, spread")
        }
        prefs.foldButton = false
        prefs.addressLine = true
        prefs.addressPlace = .page
        XCTAssertTrue(prefs.toolbar, "the address above the page")
        XCTAssertFalse(spreads(150), "the doors up there with it, not in the column")
        prefs.addressPlace = .side
        prefs.evenHelm = false
        XCTAssertFalse(spreads(150), "off unless turned on")
    }

    /// The views that catch the right-clicks stay in place while the
    /// doors spread out, keeping a hover or an open menu alive.
    func testTurningOnEvenSpacingKeepsTheSameDoors() async throws {
        let (prefs, host, window) = try narrowColumn()
        _ = try await helmInk(host, window, prefs, width: 165)
        let off = doorCatchers(host)
        XCTAssertGreaterThanOrEqual(off.count, 2, "back and forward each catch their right-click")
        withAnimation(Motion.glide) { prefs.evenHelm = true }
        _ = try await helmInk(host, window, prefs, width: 165)
        XCTAssertTrue(same(off, doorCatchers(host)), "turned on in Settings: the same doors")
    }

    /// Start in full screen. Entering it can briefly leave the old row
    /// under the lights alongside the new one. Only changes of width
    /// across 176 are meant to keep the very same views.
    func testSpreadingOutKeepsTheSameDoors() async throws {
        let (prefs, host, window) = try narrowColumn(fullScreen: true)
        prefs.evenHelm = true
        let wide = try await helmInk(host, window, prefs, width: 180, band: 18...34)
        XCTAssertEqual(wide.count, 3, "full screen, 180: the three doors in the top row")
        let atStart = doorCatchers(host)
        XCTAssertGreaterThanOrEqual(atStart.count, 2, "back and forward each catch their right-click")
        _ = try await helmInk(host, window, prefs, width: 165, band: 18...34)
        XCTAssertTrue(same(atStart, doorCatchers(host)), "full screen, pulled under 176: spread, the same doors")
        _ = try await helmInk(host, window, prefs, width: 180, band: 18...34)
        XCTAssertTrue(same(atStart, doorCatchers(host)), "and back past 176: the same doors")
    }

    /// The doors glide to their places, on the column's own glide, rather
    /// than jump or fade out and in again: turned on in Settings, and in
    /// full screen as the edge is pulled across 176 and back. Pictures taken
    /// as they go find reload on its way, between where it was and where it
    /// goes, and it gets there.
    func testSpreadingOutTheDoorsGlide() async throws {
        let reduced = Motion.testReduceMotion
        Motion.testReduceMotion = false
        defer { Motion.testReduceMotion = reduced }
        let (prefs, host, window) = try narrowColumn()
        let browser = try XCTUnwrap(browsers.last)
        // Reload's middle in every picture for most of a second after `change`.
        func reloads(width: CGFloat, band: ClosedRange<CGFloat>, _ change: () -> Void) async throws -> [CGFloat] {
            change()
            var seen: [CGFloat] = []
            let start = Date()
            while Date().timeIntervalSince(start) < 0.6 {
                try await Task.sleep(for: .milliseconds(16))
                let middles = try picture(host, width: width).middles(band)
                if middles.count == 3, let reload = middles.last {
                    seen.append(reload)
                }
            }
            return seen
        }
        func between(_ seen: [CGFloat], _ from: CGFloat, _ to: CGFloat) -> Bool {
            seen.contains { $0 > min(from, to) + 4 && $0 < max(from, to) - 4 }
        }
        _ = try await helmInk(host, window, prefs, width: 165)
        let turnedOn = try await reloads(width: 165, band: Metrics.strip + 4...Metrics.strip + 22) {
            withAnimation(Motion.glide) { prefs.evenHelm = true }
        }
        XCTAssertTrue(
            between(turnedOn, startMiddle(2), spreadMiddle(2, width: 165)),
            "turned on in Settings: reload on its way, \(turnedOn)"
        )
        XCTAssertEqual(turnedOn.last ?? 0, spreadMiddle(2, width: 165), accuracy: 1.5, "and there")
        browser.fullScreen = true
        for (from, to) in [(180, 165), (165, 180)] as [(CGFloat, CGFloat)] {
            _ = try await helmInk(host, window, prefs, width: from, band: 18...34)
            let pulled = try await reloads(width: to, band: 18...34) {
                prefs.sideWidth = to
                window.setFrame(NSRect(x: -20_000, y: -20_000, width: to, height: Self.height), display: false)
            }
            let goes = to < 176 ? spreadMiddle(2, width: to) : startMiddle(2)
            let was = from < 176 ? spreadMiddle(2, width: from) : startMiddle(2)
            XCTAssertTrue(
                between(pulled, was, goes),
                "full screen, \(Int(from)) to \(Int(to)): reload on its way, \(pulled)"
            )
            XCTAssertEqual(pulled.last ?? 0, goes, accuracy: 1.5, "full screen, \(Int(to)): and there")
        }
    }

    /// Off unless turned on, with nothing written for it, and kept once on.
    func testSpacingOutIsOffUnlessTurnedOn() {
        let saved = Store.settings.object(forKey: "sidebar.evenHelm")
        defer { Store.settings.set(saved, forKey: "sidebar.evenHelm") }
        Store.settings.removeObject(forKey: "sidebar.evenHelm")
        let prefs = Preferences()
        XCTAssertFalse(prefs.evenHelm, "the doors keep to the row's start unless asked")
        XCTAssertNil(Store.settings.object(forKey: "sidebar.evenHelm"), "nothing written for the default")
        prefs.evenHelm = true
        XCTAssertTrue(Preferences().evenHelm, "kept across launches")
    }

    /// A line of The column under Appearance › Advanced, beside Buttons at
    /// the top, found by the words someone would type for it.
    func testSpacingOutIsFindable() throws {
        let line = try XCTUnwrap(SettingsIndex.item("sidebar.evenHelm"))
        XCTAssertTrue(line.advanced, "under Advanced")
        XCTAssertEqual(line.page, .appearance, "on the Appearance page")
        // No row of its own (SettingsIndexTests.testHalfAsLong).
        XCTAssertEqual(line.within, "window.column", "in The column, beside Buttons at the top")
        XCTAssertFalse(SettingsIndex.drawn.contains { $0.id == line.id }, "a line, not a row")
        for words in ["back forward reload", "space out", "evenly", "narrow navigation buttons"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == line.id }, words)
        }
    }

    /// Dimmed, and saying why, wherever the switch would do nothing: icons
    /// only, the address above the page (back, forward and reload go up
    /// there with it), or one door or none shown (one alone would only go
    /// down under 116, and the column stops at 120).
    func testSpacingOutIsDimmedWhereItDoesNothing() throws {
        let line = try XCTUnwrap(SettingsIndex.item("sidebar.evenHelm"))
        let prefs = columnPrefs()
        XCTAssertTrue(SettingsIndex.applies(line, prefs), "titles in the column, the address in it, the three doors")
        prefs.hidesForward = true
        XCTAssertTrue(SettingsIndex.applies(line, prefs), "two doors still go down, and split the row")
        prefs.hidesBack = true
        XCTAssertFalse(SettingsIndex.applies(line, prefs), "not with one door")
        prefs.hidesReload = true
        XCTAssertFalse(SettingsIndex.applies(line, prefs), "not with none")
        (prefs.hidesBack, prefs.hidesForward, prefs.hidesReload) = (false, false, false)
        prefs.addressLine = true
        prefs.addressPlace = .page
        XCTAssertTrue(prefs.toolbar, "the address above the page")
        XCTAssertFalse(SettingsIndex.applies(line, prefs), "not with the doors above the page")
        prefs.addressPlace = .side
        prefs.sideIcons = true
        XCTAssertFalse(SettingsIndex.applies(line, prefs), "not with icons only")
        XCTAssertEqual(
            SettingsIndex.needs(line, prefs),
            "Only with titles in the column and two or more of back, forward and reload in it",
            "dimmed, it says why"
        )
    }

    /// Settings as the column tests draw it, put back after: titles down to
    /// the least width, back, forward and reload all shown and nothing else
    /// in the lights' row, the address (when shown) in the column.
    private func columnPrefs() -> Preferences {
        let prefs = Shared.prefs
        let previous = (
            prefs.sidebar,
            prefs.usesSpaces,
            prefs.foldButton,
            prefs.doorsUp,
            prefs.sideWidth,
            prefs.sideHides,
            prefs.sidePosition,
            prefs.narrowsToIcons,
            prefs.addressPlace,
            prefs.addressLine,
            prefs.hidesBack,
            prefs.hidesForward,
            prefs.hidesReload,
            prefs.evenHelm,
            prefs.lightsInFullScreen,
            prefs.sideIcons
        )
        restorePreferences = {
            (
                prefs.sidebar,
                prefs.usesSpaces,
                prefs.foldButton,
                prefs.doorsUp,
                prefs.sideWidth,
                prefs.sideHides,
                prefs.sidePosition,
                prefs.narrowsToIcons,
                prefs.addressPlace,
                prefs.addressLine,
                prefs.hidesBack,
                prefs.hidesForward,
                prefs.hidesReload,
                prefs.evenHelm,
                prefs.lightsInFullScreen,
                prefs.sideIcons
            ) = previous
        }
        prefs.narrowsToIcons = false
        prefs.sidebar = true
        prefs.sideIcons = false
        prefs.sidePosition = .left
        prefs.sideHides = false
        prefs.usesSpaces = false
        prefs.foldButton = false
        prefs.doorsUp = false
        // In the column, not above the page, where the doors aren't in it.
        prefs.addressPlace = .side
        (prefs.hidesBack, prefs.hidesForward, prefs.hidesReload) = (false, false, false)
        prefs.evenHelm = false
        // In full screen, the lights macOS's, gone with it.
        prefs.lightsInFullScreen = false
        prefs.sideWidth = Metrics.side
        return prefs
    }

    /// The column alone, as columnPrefs sets it, in a borderless window far
    /// off every screen, as the tests above draw it.
    private func narrowColumn(fullScreen: Bool = false) throws -> (Preferences, NSView, NSWindow) {
        _ = NSApplication.shared
        activationPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.prohibited)
        let prefs = columnPrefs()

        let browser = Browser(record: WindowRecord())
        browsers.append(browser)
        browser.welcoming = false
        browser.fullScreen = fullScreen
        browser.folded = false
        browser.tabs.last?.restore(
            url: URL(string: "about:blank#one")!,
            title: "A rather long title for a row of the column"
        )
        let host = NSHostingView(rootView: Column(browser: browser, prefs: prefs, held: Held()))
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: Metrics.side, height: Self.height),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        windows.append(window)
        return (prefs, host, window)
    }

    /// The middles of back, forward and reload's glyphs, the column let go
    /// at `width`: the ink across `band`, by default the band the glyphs
    /// take in their row under the lights, once it stands still.
    private func helmInk(
        _ host: NSView,
        _ window: NSWindow,
        _ prefs: Preferences,
        width: CGFloat,
        band: ClosedRange<CGFloat>? = nil
    ) async throws -> [CGFloat] {
        prefs.sideWidth = width
        window.setFrame(NSRect(x: -20_000, y: -20_000, width: width, height: Self.height), display: false)
        let band = band ?? Metrics.strip + 4...Metrics.strip + 22
        // Pictures 40 ms apart until three agree: whatever glide the change
        // set off has ended. A fixed half second per width made these
        // tests the slowest here, and still guessed.
        var last: [CGFloat] = []
        var still = 0
        for _ in 0..<75 {
            try await Task.sleep(for: .milliseconds(40))
            let now = try picture(host, width: width).middles(band)
            still = now == last ? still + 1 : 0
            last = now
            if still == 2 {
                return now
            }
        }
        XCTFail("width \(Int(width)): the doors never stood still")
        return last
    }

    /// Where door `door` (from 0) of `doors` sits spread across the row the
    /// column `width` wide gives it: the middle of its equal share, the
    /// shares 4 points apart.
    private func spreadMiddle(_ door: Int, width: CGFloat, doors: Int = 3) -> CGFloat {
        let share = (width - 20 - CGFloat(doors - 1) * 4) / CGFloat(doors)
        return 10 + share / 2 + CGFloat(door) * (share + 4)
    }

    /// Where door `door` (from 0) sits together with the others from the
    /// row's first edge: 26 points each, 4 apart.
    private func startMiddle(_ door: Int) -> CGFloat {
        10 + 13 + CGFloat(door) * 30
    }

    /// The views catching right-clicks on the doors in the column's top two
    /// rows (the lights' row and the row under it), held so none can go and
    /// another take its place unseen.
    private func doorCatchers(_ host: NSView) -> [NSView] {
        func all(_ view: NSView) -> [NSView] {
            (view is RightClick.Catcher ? [view] : []) + view.subviews.flatMap(all)
        }
        return all(host).filter { view in
            let frame = host.convert(view.bounds, from: view)
            let top = host.isFlipped ? frame.minY : host.bounds.height - frame.maxY
            return top < Metrics.strip + SideBar.helmRow
        }
    }

    /// The same views, in whatever order the tree has them now.
    private func same(_ a: [NSView], _ b: [NSView]) -> Bool {
        a.count == b.count && Set(a.map(ObjectIdentifier.init)) == Set(b.map(ObjectIdentifier.init))
    }

    /// Where the zoom button ends, from the column's left edge: the close
    /// button's centre as Lights puts it, and AppKit's own sizes and spacing.
    private func zoomEnd() -> CGFloat {
        let titled = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 400, height: 300),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        titled.isReleasedWhenClosed = false
        defer { titled.close() }
        guard let close = titled.standardWindowButton(.closeButton)?.frame,
              let zoom = titled.standardWindowButton(.zoomButton)?.frame else {
            return 79
        }
        return Lights.centre.x - close.width / 2 + (zoom.minX - close.minX) + zoom.width
    }

    struct Shot {
        let rep: NSBitmapImageRep
        let scale: CGFloat
        let ground: NSColor

        func colour(_ x: Int, _ y: CGFloat) -> NSColor {
            rep.colorAt(x: x, y: Int(y * scale))?.usingColorSpace(.deviceRGB) ?? ground
        }
        /// Where anything but the column's ground is drawn along a line,
        /// short of the edge's own line at the far end.
        func span(_ y: CGFloat) -> ClosedRange<CGFloat>? {
            let xs = (0..<(rep.pixelsWide - Int(3 * scale))).filter { x in
                let c = colour(x, y)
                return abs(c.redComponent - ground.redComponent) + abs(c.greenComponent - ground.greenComponent)
                    + abs(c.blueComponent - ground.blueComponent) > 0.02
            }
            guard let first = xs.first, let last = xs.last else {
                return nil
            }
            return CGFloat(first) / scale...CGFloat(last + 1) / scale
        }
        /// The middle of each run of ink across a band of lines, short of
        /// the edge's own line: runs at least 3 points apart, as a door's
        /// glyph is from the next one's.
        func middles(_ band: ClosedRange<CGFloat>) -> [CGFloat] {
            let lines = Array(stride(from: band.lowerBound, through: band.upperBound, by: 1 / scale))
            let xs = (0..<(rep.pixelsWide - Int(3 * scale))).filter { x in
                lines.contains { y in
                    let c = colour(x, y)
                    return abs(c.redComponent - ground.redComponent) + abs(c.greenComponent - ground.greenComponent)
                        + abs(c.blueComponent - ground.blueComponent) > 0.02
                }
            }
            var runs: [ClosedRange<Int>] = []
            for x in xs {
                if let run = runs.last, CGFloat(x - run.upperBound) / scale < 3 {
                    runs[runs.count - 1] = run.lowerBound...x
                } else {
                    runs.append(x...x)
                }
            }
            return runs.map { CGFloat($0.lowerBound + $0.upperBound + 1) / 2 / scale }
        }
    }

    private func picture(_ host: NSView, width: CGFloat) throws -> Shot {
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / width
        let ground = rep.colorAt(x: rep.pixelsWide / 2, y: Int(300 * scale))?.usingColorSpace(.deviceRGB) ?? .white
        return Shot(rep: rep, scale: scale, ground: ground)
    }
}
