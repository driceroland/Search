import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The address above the page (Toolbar.swift): only with the address in
/// sight, put there, and the tabs down a side; while it is, the column
/// gives up back, forward, reload and the extensions, so each is drawn once.
@MainActor
final class ToolbarTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testOnlyAboveThePageWithTheTabsDownASide() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let prefs = browser.prefs
        let saved = (prefs.addressLine, prefs.sidebar, prefs.addressPlace, prefs.hidesExtensionsDoor)
        defer {
            prefs.addressLine = saved.0
            prefs.sidebar = saved.1
            prefs.addressPlace = saved.2
            prefs.hidesExtensionsDoor = saved.3
        }
        prefs.hidesExtensionsDoor = false
        prefs.addressLine = true
        prefs.sidebar = true
        prefs.addressPlace = .side
        XCTAssertFalse(prefs.toolbar, "In the column: no row above the page")
        XCTAssertEqual(prefs.rowHelmDoors, prefs.helmDoors, "the lights' row keeps its doors")
        XCTAssertTrue(prefs.footPuzzle, "and the foot its puzzle")

        prefs.addressPlace = .page
        XCTAssertTrue(prefs.toolbar, "Above the page with the tabs down a side")
        XCTAssertEqual(prefs.rowHelmDoors, 0, "back, forward and reload go up to the row")
        XCTAssertEqual(Metrics.helm(prefs), 0, "and the lights' row makes no room for them")
        XCTAssertFalse(prefs.footPuzzle, "the puzzle goes up to the row too")

        prefs.sidebar = false
        XCTAssertFalse(prefs.toolbar, "Tabs across the top: the strip has all of it")
        XCTAssertEqual(prefs.rowHelmDoors, prefs.helmDoors)

        prefs.sidebar = true
        prefs.addressLine = false
        XCTAssertFalse(prefs.toolbar, "The address not shown: no row for it")
    }

    /// On glass the row has no ground of its own, and its hairline was then
    /// all its background held: centred in the row, it crossed back,
    /// forward and reload halfway up. It belongs at the row's foot, as it
    /// is over a ground.
    func testHairlineAtTheFootOnGlass() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let prefs = browser.prefs
        let saved = prefs.glass
        defer { prefs.glass = saved }
        prefs.glass = true
        XCTAssertTrue(browser.glassy)

        let size = CGSize(width: 600, height: Toolbar.height)
        let row = Toolbar(browser: browser, prefs: prefs).frame(width: size.width, height: size.height)
        let host = NSHostingView(rootView: row)
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)

        // Down the row's air at its leading end, clear of every control:
        // only the hairline is drawn there.
        let scale = CGFloat(rep.pixelsHigh) / size.height
        let x = Int(4 * scale)
        let drawn = (0..<rep.pixelsHigh).filter { (rep.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.02 }
        XCTAssertFalse(drawn.isEmpty, "the hairline is drawn")
        let foot = rep.pixelsHigh - Int(ceil(scale))
        XCTAssertTrue(
            drawn.allSatisfy { $0 >= foot },
            "only at the row's foot, not across it: rows \(drawn) of \(rep.pixelsHigh)"
        )
    }

    func testSidebarByDefaultAndListed() {
        let store = UserDefaults(suiteName: "toolbar-\(UUID().uuidString)")!
        XCTAssertNil(store.string(forKey: "address.place").flatMap(AddressPlace.init))
        XCTAssertEqual(AddressPlace(rawValue: "page"), .page)
        XCTAssertNil(AddressPlace(rawValue: "nonsense"), "an unknown value falls back to the column")
        let item = SettingsIndex.items.first { $0.id == "address.place" }
        XCTAssertNotNil(item)
        XCTAssertEqual(item?.parent, "address.shown")
    }

    /// The Sidebar button stays at the row's start while the column is
    /// folded away, as Arc's does, so a click brings the column back.
    func testSidebarButtonStaysWhileFolded() {
        let prefs = Preferences()
        let saved = prefs.foldButton
        defer { prefs.foldButton = saved }
        prefs.foldButton = true
        XCTAssertTrue(Toolbar.keepsFoldDoor(prefs, folded: true))
        XCTAssertFalse(Toolbar.keepsFoldDoor(prefs, folded: false), "the column has its own")
        prefs.foldButton = false
        XCTAssertFalse(Toolbar.keepsFoldDoor(prefs, folded: true), "off unless the button is asked for")
    }
}
