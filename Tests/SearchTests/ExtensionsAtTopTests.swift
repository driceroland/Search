import AppKit
import SwiftUI
import XCTest
@testable import Search

/// "Extensions button at the top" (`extensionsAtTop`): off unless turned on;
/// with the address bar in the column it takes the puzzle from the foot up to
/// the lights' row, beside back, forward and reload, leaving the foot to the
/// spaces. The row makes room for it, and Settings offers it only where it
/// applies.
@MainActor
final class ExtensionsAtTopTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let keys = ["extensions.atTop", "sidebar", "sidebar.icons", "sidebar.narrowIcons", "sidebar.narrowed",
                        "address.shown", "address.place", "sidebar.doorsUp", "foot.extensions.hidden",
                        "helm.back.hidden", "helm.forward.hidden", "helm.reload.hidden", "sidebar.foldButton"]
    private var saved: [(String, Any?)] = []

    override func setUp() async throws {
        saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
    }

    override func tearDown() async throws {
        for (key, value) in saved { Store.settings.set(value, forKey: key) }
    }

    /// A column with titles and the address in it, the puzzle and all three
    /// helm doors shown, the option on.
    private func laidOut(on: Bool = true) -> Preferences {
        let prefs = Preferences()
        prefs.sidebar = true
        prefs.sideIcons = false
        prefs.narrowsToIcons = false
        prefs.narrowed = false
        prefs.addressLine = true
        prefs.addressPlace = .side
        prefs.doorsUp = false
        prefs.hidesExtensionsDoor = false
        prefs.hidesBack = false
        prefs.hidesForward = false
        prefs.hidesReload = false
        prefs.foldButton = false
        prefs.extensionsAtTop = on
        return prefs
    }

    func testOffByDefault() {
        Store.settings.removeObject(forKey: "extensions.atTop")
        let fresh = Preferences()
        XCTAssertFalse(fresh.extensionsAtTop, "a fresh key reads false")
        XCTAssertFalse(fresh.extensionsAtTopShown)
        let prefs = laidOut(on: false)
        XCTAssertFalse(prefs.extensionsAtTopShown)
        XCTAssertTrue(prefs.footPuzzle, "the foot keeps its puzzle, as before")
        XCTAssertEqual(SideBar.topPuzzle(prefs), 0)
    }

    func testChoiceIsKeptUnderItsKey() {
        let prefs = laidOut()
        XCTAssertEqual(Store.settings.object(forKey: "extensions.atTop") as? Bool, true)
        prefs.extensionsAtTop = false
        XCTAssertEqual(Store.settings.object(forKey: "extensions.atTop") as? Bool, false)
    }

    /// Each way the option cannot apply, with a name for the failure message.
    private var blockers: [(String, (Preferences) -> Void)] {
        [
            ("address above the page", { $0.addressPlace = .page }),
            ("no address", { $0.addressLine = false }),
            ("tabs across the top", { $0.sidebar = false }),
            ("icons only", { $0.sideIcons = true }),
            ("icons only, opened", { $0.sideIcons = true; $0.iconsOpened = true }),
            ("narrowed to icons", { $0.narrowsToIcons = true; $0.narrowed = true }),
            ("Buttons at the top", { $0.doorsUp = true }),
            ("puzzle hidden", { $0.hidesExtensionsDoor = true }),
        ]
    }

    func testOfferedOnlyWithSidebarAddress() throws {
        guard #available(macOS 15.4, *) else { throw XCTSkip("extensions need macOS 15.4") }
        XCTAssertTrue(laidOut().extensionsAtTopOffered)
        XCTAssertTrue(laidOut().extensionsAtTopShown)
        for (name, change) in blockers {
            let prefs = laidOut()
            change(prefs)
            XCTAssertFalse(prefs.extensionsAtTopOffered, name)
            XCTAssertFalse(prefs.extensionsAtTopShown, name)
        }
        let off = laidOut(on: false)
        XCTAssertTrue(off.extensionsAtTopOffered, "offered, though not chosen")
        XCTAssertFalse(off.extensionsAtTopShown)
    }

    func testFootGivesUpPuzzle() throws {
        guard #available(macOS 15.4, *) else { throw XCTSkip("extensions need macOS 15.4") }
        let on = laidOut()
        XCTAssertTrue(on.extensionsAtTopShown)
        XCTAssertFalse(on.footPuzzle)
        let off = laidOut(on: false)
        XCTAssertTrue(off.footPuzzle)
        // Chosen but not applying: the foot keeps it.
        let blocked = laidOut()
        blocked.addressPlace = .page
        XCTAssertFalse(blocked.footPuzzle, "above the page the row takes it, as it always did")
        let blockedByIcons = laidOut()
        blockedByIcons.sideIcons = true
        XCTAssertTrue(blockedByIcons.footPuzzle, "the option does not apply, so the foot keeps the puzzle")
    }

    func testTopRowRoom() throws {
        guard #available(macOS 15.4, *) else { throw XCTSkip("extensions need macOS 15.4") }
        let on = laidOut()
        XCTAssertEqual(SideBar.topPuzzle(on), 26)
        let off = laidOut(on: false)
        for lightsAway in [false, true] {
            for width in stride(from: Metrics.sideMin, through: Metrics.sideMax, by: 2) {
                let below = SideBar.helmBelow(width, lightsAway: lightsAway, prefs: on)
                let lights = SideBar.lights(width, lightsAway: lightsAway, fold: false, prefs: on)
                let used = lights + (below ? 0 : Metrics.helmDoors(on)) + SideBar.topPuzzle(on)
                XCTAssertLessThanOrEqual(used, width - 20, "width \(width), lightsAway \(lightsAway), helm below \(below)")
                // Option off: nothing changes. In full screen the doors keep their row.
                if lightsAway {
                    XCTAssertFalse(SideBar.helmBelow(width, lightsAway: true, prefs: off), "width \(width)")
                }
            }
        }
        XCTAssertTrue(SideBar.helmBelow(176, lightsAway: false, prefs: on), "the puzzle pushes the helm down sooner")
        XCTAssertFalse(SideBar.helmBelow(176, lightsAway: false, prefs: off))
        XCTAssertGreaterThanOrEqual(SideBar.lights(Metrics.sideMin, lightsAway: false, fold: false, prefs: on), Metrics.sideLightsLeast,
                                    "at the narrowest, the lights keep what the zoom button needs")
    }

    func testSettings() throws {
        guard #available(macOS 15.4, *) else { throw XCTSkip("extensions need macOS 15.4") }
        let item = try XCTUnwrap(SettingsIndex.item("extensions.atTop"))
        XCTAssertEqual(item.title, "Extensions button at the top")
        XCTAssertTrue(SettingsIndex.applies(item, laidOut()))
        XCTAssertTrue(SettingsIndex.applies(item, laidOut(on: false)), "there to turn on")
        for (name, change) in blockers {
            let prefs = laidOut()
            change(prefs)
            XCTAssertEqual(SettingsIndex.applies(item, prefs), prefs.extensionsAtTopOffered, name)
            XCTAssertFalse(SettingsIndex.applies(item, prefs), name)
        }
        XCTAssertTrue(SettingsIndex.staysDimmed.contains(item.id), "kept in sight, dimmed, while it can't apply")
        let above = laidOut()
        above.addressPlace = .page
        XCTAssertEqual(SettingsIndex.needs(item, above),
                       "Only with Always show the address bar on and Address bar position set to Sidebar")
        let hidden = laidOut()
        hidden.addressLine = false
        XCTAssertEqual(SettingsIndex.needs(item, hidden),
                       "Only with Always show the address bar on and Address bar position set to Sidebar")
        let up = laidOut()
        up.doorsUp = true
        XCTAssertEqual(SettingsIndex.needs(item, up),
                       "Only with titles in the column, Buttons at the top off and the extensions button shown")
        XCTAssertTrue(SettingsIndex.find("puzzle").contains { $0.id == "extensions.atTop" })
        XCTAssertTrue(SettingsIndex.find("extensions top").contains { $0.id == "extensions.atTop" })
    }

    // MARK: One menu anchor

    private var window: NSWindow?
    private var browser: Browser?

    /// With the option on, popups hang from the top copy's puzzle only; off,
    /// from the foot's. Needs an installed extension, as the puzzle draws
    /// nothing without one.
    @available(macOS 15.4, *)
    func testOneMenuAnchor() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let extensions = Extensions.shared
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("at-top-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        try Data(#"{"manifest_version": 3, "name": "At top", "version": "1.0"}"#.utf8)
            .write(to: source.appendingPathComponent("manifest.json"))
        let id = Crx.unpackedID(for: URL(fileURLWithPath: Crx.realPath(of: source), isDirectory: true))
        defer { extensions.remove(id) }
        extensions.installFolder(at: source, confirm: false)
        let end = Date().addingTimeInterval(10)
        while !extensions.installed.contains(where: { $0.id == id }), Date() < end { try await Task.sleep(for: .milliseconds(50)) }
        guard extensions.installed.contains(where: { $0.id == id }) else { throw XCTSkip("the extension did not install in the test bench") }

        let browser = Browser(record: WindowRecord())
        self.browser = browser
        let prefs = browser.prefs
        let before = (prefs.sidebar, prefs.addressLine, prefs.addressPlace, prefs.doorsUp, prefs.hidesExtensionsDoor,
                      prefs.extensionsAtTop, prefs.sideIcons, prefs.sideWidth)
        defer {
            (prefs.sidebar, prefs.addressLine, prefs.addressPlace, prefs.doorsUp, prefs.hidesExtensionsDoor,
             prefs.extensionsAtTop, prefs.sideIcons, prefs.sideWidth) = before
            window?.close()
            browser.closeAll()
        }
        prefs.sidebar = true
        prefs.sideIcons = false
        prefs.addressLine = true
        prefs.addressPlace = .side
        prefs.doorsUp = false
        prefs.hidesExtensionsDoor = false
        prefs.sideWidth = 260
        prefs.extensionsAtTop = true

        let height: CGFloat = 500
        let host = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 260, height: height),
                            styleMask: .borderless, backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.contentView = NSHostingView(rootView: SideBar(browser: browser, prefs: prefs))
        host.orderFrontRegardless()
        window = host

        func anchorY() throws -> CGFloat {
            let view = try XCTUnwrap(extensions.anchors[ObjectIdentifier(browser)]?[Extensions.menuAnchor]?.view, "no menu anchor registered")
            XCTAssertTrue(view.window === host, "the anchor is in the hosted column")
            host.contentView?.layoutSubtreeIfNeeded()
            return view.convert(view.bounds, to: nil).midY
        }
        try await Task.sleep(for: .milliseconds(500))
        let top = try anchorY()
        XCTAssertGreaterThan(top, height - Metrics.strip, "on: the anchor is the top copy's, in the lights' row (y \(top))")

        prefs.extensionsAtTop = false
        try await Task.sleep(for: .milliseconds(500))
        let foot = try anchorY()
        XCTAssertLessThan(foot, Metrics.strip, "off: the anchor is the foot copy's (y \(foot))")
    }
}
