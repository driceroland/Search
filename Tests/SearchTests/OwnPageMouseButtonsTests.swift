import AppKit
import XCTest
@testable import Search

/// The mouse's back and forward buttons on Settings, History and Search's
/// other own pages step between them, as the arrows by reload do.
@MainActor
final class OwnPageMouseButtonsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testButtonsStepBetweenOwnPages() {
        let browser = make()
        defer { browser.closeAll() }
        let tab = browser.show(InternalPage(.settings))
        tab.show(InternalPage(.history))
        XCTAssertEqual(tab.page?.kind, .history)

        XCTAssertTrue(SpaceSwipe.ownPageStep(browser, back: true))
        XCTAssertEqual(tab.page?.kind, .settings)
        XCTAssertFalse(SpaceSwipe.ownPageStep(browser, back: true), "nothing further back")

        XCTAssertTrue(SpaceSwipe.ownPageStep(browser, back: false))
        XCTAssertEqual(tab.page?.kind, .history)
        XCTAssertFalse(SpaceSwipe.ownPageStep(browser, back: false), "nothing further forward")
    }

    func testWebPagesAreLeftToTheirOwnView() {
        let browser = make()
        defer { browser.closeAll() }
        browser.active?.restore(url: URL(string: "about:blank#1")!, title: "Tab 1")
        XCTAssertFalse(SpaceSwipe.ownPageStep(browser, back: true))
        XCTAssertFalse(SpaceSwipe.ownPageStep(nil, back: true))
    }

    private func make() -> Browser {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        return Browser(record: WindowRecord())
    }
}
