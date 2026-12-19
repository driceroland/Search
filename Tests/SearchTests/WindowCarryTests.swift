import AppKit
import XCTest
@testable import Search

/// windows.json while the app is still launching: the windows open written,
/// then last time's not yet brought back, each window once (see
/// Browsers.carried).
@MainActor
final class WindowCarryTests: XCTestCase {
    private func window(_ frame: String) -> WindowRecord {
        var record = WindowRecord()
        record.frame = frame
        return record
    }

    func testSavingDuringLaunchWritesEachWindowOnce() {
        // Last time: the first window, then three others not yet restored.
        let last = [window("old first"), window("a"), window("b"), window("c")]
        var file = last
        // Open before they come back: the first window, a new one, and one
        // of last time's, as they are now.
        var first = window("first 0")
        var opened = window("new 0")
        var a = last[1]
        a.frame = "a now 0"
        for save in 1...6 {
            first.frame = "first \(save)"
            opened.frame = "new \(save)"
            a.frame = "a now \(save)"
            file = Browsers.carried([first, opened, a], over: file)
            let ids = file.map(\.id)
            XCTAssertEqual(ids.count, Set(ids).count, "save \(save) wrote a window twice")
            XCTAssertEqual(
                ids,
                [first.id, opened.id, a.id, last[2].id, last[3].id],
                "save \(save): the open windows, then the ones not yet back, none lost"
            )
            XCTAssertEqual(file[1].frame, "new \(save)")
            XCTAssertEqual(file[2].frame, "a now \(save)", "the open window's state wins over the stored one")
        }
    }

    func testFileAlreadyDoubledUpIsWrittenOnce() {
        let b = window("b"), c = window("c")
        let doubled = [window("old first"), b, c, b, c, b, c]
        let first = window("first")
        XCTAssertEqual(Browsers.carried([first], over: doubled).map(\.id), [first.id, b.id, c.id])
    }

    func testNothingStoredWritesTheOpenWindows() {
        let first = window("first"), other = window("other")
        XCTAssertEqual(Browsers.carried([first, other], over: []).map(\.id), [first.id, other.id])
    }

    /// Non-browser AppKit windows (such as macOS 26/27's internal
    /// `_NSGlassEffectWindow`) do not count as browser windows at launch (#2003).
    func testIsBrowserWindowIgnoresSystemWindows() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)

        let glass = NSWindow(
            contentRect: NSRect(x: -30_000, y: -30_000, width: 200, height: 40),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        glass.isReleasedWhenClosed = false
        defer { glass.close() }
        XCTAssertFalse(Browsers.isBrowserWindow(glass))
        XCTAssertTrue(Browsers.browserWindows(in: [glass]).isEmpty)

        let scene = NSWindow(
            contentRect: NSRect(x: -30_000, y: -30_000, width: 800, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        scene.isReleasedWhenClosed = false
        scene.setFrameAutosaveName(Browsers.sceneID)
        defer { scene.close() }
        XCTAssertTrue(Browsers.isBrowserWindow(scene))
        XCTAssertEqual(Browsers.browserWindows(in: [glass, scene]).count, 1)
        XCTAssertFalse(Browsers.hasShownBrowserWindow(in: [glass, scene]))
    }

    /// Cold launch recovery summons a missing browser window or fronts an
    /// unshown one after full-screen restoration, without interfering with
    /// normal visible launches, hidden launches, or small-window launches (#2003).
    func testLaunchRecoveryDecisions() {
        // Plain cold launch with no browser window at all -> summon.
        XCTAssertEqual(
            Browsers.launchRecovery(
                plain: true,
                keptAway: false,
                hidden: false,
                testing: false,
                hasLittle: false,
                hasBrowserWindow: false,
                hasShownBrowserWindow: false,
                everShown: false
            ),
            .summon
        )
        // Plain cold launch with an invisible/occluded restored window -> front.
        XCTAssertEqual(
            Browsers.launchRecovery(
                plain: true,
                keptAway: false,
                hidden: false,
                testing: false,
                hasLittle: false,
                hasBrowserWindow: true,
                hasShownBrowserWindow: false,
                everShown: false
            ),
            .front
        )
        // Normal visible launch -> no recovery needed.
        XCTAssertEqual(
            Browsers.launchRecovery(
                plain: true,
                keptAway: false,
                hidden: false,
                testing: false,
                hasLittle: false,
                hasBrowserWindow: true,
                hasShownBrowserWindow: true,
                everShown: false
            ),
            .none
        )
        // Already shown once (e.g. user moved away or hid it) -> never yank back.
        XCTAssertEqual(
            Browsers.launchRecovery(
                plain: true,
                keptAway: false,
                hidden: false,
                testing: false,
                hasLittle: false,
                hasBrowserWindow: true,
                hasShownBrowserWindow: false,
                everShown: true
            ),
            .none
        )
        // Hidden non-default launch (open -j / hidden probe) with no window -> summon quietly.
        XCTAssertEqual(
            Browsers.launchRecovery(
                plain: false,
                keptAway: false,
                hidden: true,
                testing: true,
                hasLittle: false,
                hasBrowserWindow: false,
                hasShownBrowserWindow: false,
                everShown: false
            ),
            .summon
        )
        // Hidden launch once the window exists -> stay hidden.
        XCTAssertEqual(
            Browsers.launchRecovery(
                plain: false,
                keptAway: false,
                hidden: true,
                testing: false,
                hasLittle: false,
                hasBrowserWindow: true,
                hasShownBrowserWindow: false,
                everShown: false
            ),
            .none
        )
        // Small-window or link-chooser launch keeps browser windows away.
        XCTAssertEqual(
            Browsers.launchRecovery(
                plain: true,
                keptAway: true,
                hidden: false,
                testing: false,
                hasLittle: false,
                hasBrowserWindow: false,
                hasShownBrowserWindow: false,
                everShown: false
            ),
            .none
        )
        XCTAssertEqual(
            Browsers.launchRecovery(
                plain: true,
                keptAway: false,
                hidden: false,
                testing: false,
                hasLittle: true,
                hasBrowserWindow: false,
                hasShownBrowserWindow: false,
                everShown: false
            ),
            .none
        )
    }
}
