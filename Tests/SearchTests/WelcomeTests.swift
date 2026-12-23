import AppKit
import SwiftUI
import XCTest
@testable import Search

/// The welcome's finish (#2692): the same four pages and words, with a
/// stepper along the bottom, each kind brought over ticked with its count,
/// every tip kept with the rest folded, and slides that turn to fades with
/// Reduce Motion.
@MainActor
final class WelcomeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testStepsBehindAreDoneTheOneHereIsABarTheRestAhead() {
        XCTAssertEqual((0..<4).map { WelcomePanel.stop($0, at: 0) }, [.here, .ahead, .ahead, .ahead])
        XCTAssertEqual((0..<4).map { WelcomePanel.stop($0, at: 2) }, [.done, .done, .here, .ahead])
        XCTAssertEqual((0..<5).map { WelcomePanel.stop($0, at: 4) }, [.done, .done, .done, .done, .here])
        // A sign for every page, the email page's included.
        XCTAssertGreaterThanOrEqual(WelcomePanel.signs.count, 5)
        for sign in WelcomePanel.signs {
            XCTAssertNotNil(NSImage(systemSymbolName: sign, accessibilityDescription: nil), sign)
        }
    }

    func testEachKindShowsItsSwitchThenARingThenItsCount() {
        let row = WelcomePanel.row
        XCTAssertEqual(row(true, false, false, nil), .choosing)
        XCTAssertEqual(row(false, false, false, nil), .choosing)
        // Bringing: the wanted ones wait, the rest are left out.
        XCTAssertEqual(row(true, true, false, nil), .waiting)
        XCTAssertEqual(row(false, true, false, nil), .leftOut)
        // Each ticks as its own comes back, while the others still wait.
        XCTAssertEqual(row(true, true, false, .init(line: "86 bookmarks", ok: true)), .brought("86 bookmarks"))
        XCTAssertEqual(row(true, false, true, .init(line: "passwords: nothing readable", ok: false)),
                       .missed("passwords: nothing readable"))
        XCTAssertEqual(row(false, false, true, nil), .leftOut)
    }

    func testEveryTipIsKeptTheFirstFewInSight() {
        let tips = WelcomePanel.tips(translator: true, ai: true)
        XCTAssertEqual(tips.count, 16)
        XCTAssertEqual(WelcomePanel.tips(translator: false, ai: false).count, 14)
        XCTAssertEqual(WelcomePanel.tipsInSight, 6)
        XCTAssertEqual(tips.prefix(2).map(\.keys), ["⌘T", "⌘K"])
        XCTAssertEqual(tips.first?.what, "A new tab. Type a place, or words to search.")
        XCTAssertTrue(tips.contains { $0.what.hasPrefix("Translate a page") })
        XCTAssertTrue(tips.contains { $0.what.hasPrefix("AI summaries") })
    }

    func testPagesSlideTheWayYouGoAndFadeWithReduceMotion() {
        XCTAssertEqual(WelcomePanel.turn(forward: true, reduced: false), .slide(40))
        XCTAssertEqual(WelcomePanel.turn(forward: false, reduced: false), .slide(-40))
        XCTAssertEqual(WelcomePanel.turn(forward: true, reduced: true), .fade)
        XCTAssertEqual(WelcomePanel.turn(forward: false, reduced: true), .fade)
    }

    /// Every page draws, in light and dark (the probe draws each as a
    /// picture, at the smallest window too).
    func testEveryPageDraws() {
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        defer { browser.closeAll() }
        for page in 0..<4 {
            for dark in [false, true] {
                let host = NSHostingView(rootView: WelcomePanel(browser: browser, prefs: browser.prefs, startPage: page))
                host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                host.frame = NSRect(x: 0, y: 0, width: 900, height: 640)
                host.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(host.fittingSize.height, 0, "page \(page)")
            }
        }
    }
}
