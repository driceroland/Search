import AppKit
import SwiftUI
import XCTest
@testable import Search

/// Holding the spaces' key shows their numbers on the space buttons (idea
/// 1451), as holding ⌘ shows the tabs': the same switch, Show tab numbers,
/// with spaces on. ⌃ by default, ⌘ with ⌘1–⌘9 on the spaces.
@MainActor
final class SpaceShortcutHintTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheKeyThatHoldsThem() {
        let saved = (
            Store.settings.object(forKey: "spaces"),
            Store.settings.object(forKey: Preferences.spacesOnCommandKey)
        )
        defer {
            Store.settings.set(saved.0, forKey: "spaces")
            Store.settings.set(saved.1, forKey: Preferences.spacesOnCommandKey)
        }
        Store.settings.set(true, forKey: "spaces")
        Store.settings.set(false, forKey: Preferences.spacesOnCommandKey)
        XCTAssertTrue(KeyCombo.holdsSpaceNumbers(.control))
        XCTAssertFalse(KeyCombo.holdsSpaceNumbers(.command))
        XCTAssertTrue(KeyCombo.holdsTabNumbers(.command))
        let clipboardScreenshot: NSEvent.ModifierFlags = [.command, .shift, .control]
        XCTAssertFalse(KeyCombo.holdsSpaceNumbers(clipboardScreenshot))
        XCTAssertFalse(KeyCombo.holdsTabNumbers(clipboardScreenshot))
        Store.settings.set(true, forKey: Preferences.spacesOnCommandKey)
        XCTAssertTrue(KeyCombo.holdsSpaceNumbers(.command), "⌘1–⌘9 on the spaces: ⌘ numbers them")
        XCTAssertFalse(KeyCombo.holdsSpaceNumbers(.control))
        XCTAssertTrue(KeyCombo.holdsTabNumbers(.control))
        XCTAssertFalse(KeyCombo.holdsSpaceNumbers([.command, .shift]))
        XCTAssertFalse(KeyCombo.holdsTabNumbers(clipboardScreenshot))
    }

    func testNumbersFollowTheSpacesOrder() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.showsTabShortcuts, prefs.usesSpaces, prefs.spaceButtons)
        defer {
            browser.closeAll()
            prefs.showsTabShortcuts = saved.0
            prefs.usesSpaces = saved.1
            prefs.spaceButtons = saved.2
        }
        prefs.usesSpaces = true
        prefs.spaceButtons = true
        prefs.showsTabShortcuts = true
        let before = Set(browser.everySpace.map(\.id))
        while browser.everySpace.count < 3 {
            browser.addSpace(named: "Probe \(browser.everySpace.count)")
        }
        defer {
            for space in browser.everySpace where !before.contains(space.id) {
                browser.deleteSpace(space.id)
            }
        }
        XCTAssertTrue(browser.spaceShortcutNumbers.isEmpty, "Nothing until the key is held")
        browser.spaceKeysHeld = true
        for (index, space) in browser.everySpace.prefix(9).enumerated() {
            XCTAssertEqual(browser.spaceShortcutNumbers[space.id], index + 1)
        }
        prefs.showsTabShortcuts = false
        XCTAssertTrue(browser.spaceShortcutNumbers.isEmpty, "The tab numbers' switch numbers the spaces too")
        prefs.showsTabShortcuts = true
        prefs.usesSpaces = false
        XCTAssertTrue(browser.spaceShortcutNumbers.isEmpty, "No spaces, no numbers")
    }

    /// A space button wears its number in place of its icon: offscreen,
    /// the picture changes while the key is held, and comes back after.
    func testTheButtonShowsItsNumber() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.showsTabShortcuts, prefs.usesSpaces, prefs.spaceButtons)
        defer {
            browser.closeAll()
            prefs.showsTabShortcuts = saved.0
            prefs.usesSpaces = saved.1
            prefs.spaceButtons = saved.2
        }
        prefs.usesSpaces = true
        prefs.spaceButtons = true
        prefs.showsTabShortcuts = true
        let resting = try picture(browser)
        browser.spaceKeysHeld = true
        let held = try picture(browser)
        browser.spaceKeysHeld = false
        let again = try picture(browser)
        XCTAssertNotEqual(resting, held, "The number in place of the icon")
        XCTAssertEqual(resting, again)
    }

    func testCarriedNameClearsTheIconStripOnEitherSide() throws {
        for right in [false, true] {
            let strip = Color.clear.frame(width: 52, height: 80)
                .anchorPreference(key: CarriedSpace.self, value: .center) {
                    CarriedSpace(name: "Reading", centre: $0)
                }
                .clipped()
                .spaceDragNames(onRight: right)
                .frame(width: 280, alignment: right ? .trailing : .leading)
            let host = NSHostingView(rootView: strip)
            host.frame = NSRect(x: 0, y: 0, width: 280, height: 80)
            host.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let scale = rep.pixelsWide / 280
            let x = (right ? 200 : 80) * scale
            XCTAssertGreaterThan(rep.colorAt(x: x, y: rep.pixelsHigh / 2)?.alphaComponent ?? 0, 0.9)
        }
    }

    private func picture(_ browser: Browser) throws -> Data {
        let host = NSHostingView(rootView: SpaceButtons(browser: browser).frame(width: 120, height: 30))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = NSRect(x: 0, y: 0, width: 120, height: 30)
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return try XCTUnwrap(rep.tiffRepresentation)
    }
}
