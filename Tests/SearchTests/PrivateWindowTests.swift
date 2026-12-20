import AppKit
import XCTest
@testable import Search

/// Settings › Tabs › Open private tabs in a separate window (#1861): what
/// a private window doesn't hold goes to a regular one, and a private
/// window is never the one picked to come to the front next. No window is
/// shown: the browsers here have none.
@MainActor
final class PrivateWindowTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testTheSettingIsOffByDefault() {
        Store.settings.removeObject(forKey: "tabs.privateWindow")
        XCTAssertFalse(Preferences().privateTabsInSeparateWindow)
    }

    func testAnExtensionsPageGoesToARegularWindowOnlyFromAPrivateOne() {
        XCTAssertTrue(Browser.extensionPageGoesToRegularWindow(privateWindow: true))
        XCTAssertFalse(Browser.extensionPageGoesToRegularWindow(privateWindow: false))
    }

    func testTheNextFrontWindowIsARegularOne() {
        _ = NSApplication.shared
        let first = Browser(record: WindowRecord())
        let second = Browser(record: WindowRecord())
        let secret = Browser(record: WindowRecord(), privateWindow: true)
        defer {
            for browser in [first, second, secret] {
                browser.closeAll()
            }
        }
        XCTAssertFalse(secret.regularWindow)
        XCTAssertTrue(second.regularWindow)
        XCTAssertTrue(
            Browsers.nextFront(in: [first, second, secret]) === second,
            "the last regular one, not the private one after it"
        )
        XCTAssertTrue(Browsers.nextFront(in: [secret, first]) === first)
        XCTAssertNil(Browsers.nextFront(in: [secret]), "a private window alone is never picked")
    }

    /// #1930: pins stayed out of a private window, but its home space's pin
    /// folders were drawn there, empty.
    func testAPrivateWindowShowsNoPinFolders() {
        _ = NSApplication.shared
        let regular = Browser(record: WindowRecord())
        let secret = Browser(record: WindowRecord(), privateWindow: true)
        let before = PinFolders.folders(regular.spaceID)
        defer {
            PinFolders.set(regular.spaceID, before, from: nil)
            for browser in [regular, secret] {
                browser.closeAll()
            }
        }
        PinFolders.set(regular.spaceID, [PinFolder(id: UUID(), name: "Work")], from: nil)
        XCTAssertEqual(secret.spaceID, regular.spaceID, "the private window sits in the same home space")
        XCTAssertEqual(regular.pinFolders.map(\.name), ["Work"])
        XCTAssertTrue(secret.pinFolders.isEmpty)
        XCTAssertFalse(secret.showsPinFolderRows)
        XCTAssertNil(secret.newPinFolder(rename: false), "no folder is made from a private window")
        XCTAssertEqual(
            PinFolders.folders(regular.spaceID).map(\.name),
            ["Work"],
            "nor are the home space's folders written over"
        )
    }

    /// #2533: the space's name over the rows stayed in the private window,
    /// naming its profile's home space, which it doesn't belong to.
    func testAPrivateWindowShowsNoSpaceName() {
        _ = NSApplication.shared
        let prefs = Shared.prefs
        let (spaces, heading) = (prefs.usesSpaces, prefs.spaceHeading)
        let regular = Browser(record: WindowRecord())
        let secret = Browser(record: WindowRecord(), privateWindow: true)
        defer {
            prefs.usesSpaces = spaces
            prefs.spaceHeading = heading
            for browser in [regular, secret] {
                browser.closeAll()
            }
        }
        prefs.usesSpaces = true
        prefs.spaceHeading = true
        XCTAssertTrue(regular.showsSpaceHeading)
        XCTAssertFalse(secret.showsSpaceHeading)
    }
}
