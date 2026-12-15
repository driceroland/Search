import AppKit
import XCTest
@testable import Search

/// A menu opened from the folded column — a tab's right-click menu, the
/// column's own — opens beside the column, and going to it leaves the
/// column. The pointer leaving used to fold the column away while the menu
/// was still open, and a Site Information… card was left hanging from a
/// column that had gone (see Fold.holding).
@MainActor
final class OpenMenusTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testMenusOpenAndCloseInTurn() {
        _ = NSApplication.shared
        OpenMenus.watch()
        XCTAssertFalse(OpenMenus.isOpen)
        let menu = NSMenu()
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        XCTAssertTrue(OpenMenus.isOpen)
        NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: menu)
        XCTAssertFalse(OpenMenus.isOpen)
    }

    /// A submenu is a menu of its own: the column stays out while it is up,
    /// and still after it ends, while its menu is.
    func testASubmenuHoldsTheColumnUntilItAndItsMenuAreDone() {
        _ = NSApplication.shared
        OpenMenus.watch()
        let menu = NSMenu()
        let submenu = NSMenu()
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: menu)
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: submenu)
        NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: submenu)
        XCTAssertTrue(OpenMenus.isOpen, "its menu is still open")
        NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: menu)
        XCTAssertFalse(OpenMenus.isOpen, "nothing is open: the pointer decides again")
    }
}
