import AppKit
import XCTest
@testable import Search

/// An icon a page changes after loading stays on its own tab: another tab
/// of the site, in another profile or the same window, doesn't put it on,
/// and doesn't take it off (#2211, #1533).
@MainActor
final class LiveIconTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func image(_ colour: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16))
        image.lockFocus()
        colour.setFill()
        NSRect(x: 0, y: 0, width: 16, height: 16).fill()
        image.unlockFocus()
        return image
    }

    private func tab(at address: String) -> Tab {
        _ = NSApplication.shared
        let tab = Tab()
        tab.restore(url: URL(string: address)!, title: "Inbox")
        return tab
    }

    func testATabKeepsTheIconItsOwnPageDrewWhenTheSiteChangesIcon() {
        let mine = tab(at: "https://mail.example/mail/u/0/#inbox")
        let count = image(.red)
        mine.liveIcon = ("mail.example", "/mail/u/0/", count)

        // Another tab's page, in another profile, drew another count: every
        // tab of the site is asked to put on the page's icon again.
        mine.adoptIcon()
        XCTAssertTrue(mine.icon === count, "the tab keeps the count its own page drew")
        XCTAssertNotNil(mine.liveIcon)
    }

    func testALiveIconGoesWithItsPage() {
        let mine = tab(at: "https://mail.example/mail/u/0/")
        mine.liveIcon = ("mail.example", "/mail/u/0/", image(.red))

        mine.restore(url: URL(string: "https://mail.example/settings/")!, title: "Settings")
        XCTAssertFalse(mine.keepsLiveIcon(), "another page of the site draws its own")
        XCTAssertNil(mine.liveIcon)

        let other = tab(at: "https://other.example/mail/u/0/")
        other.liveIcon = ("mail.example", "/mail/u/0/", image(.blue))
        XCTAssertFalse(other.keepsLiveIcon(), "the same path on another site is another page")
    }

    func testATabWithoutALiveIconTakesTheSitesAsBefore() {
        let plain = tab(at: "https://mail.example/mail/u/0/")
        XCTAssertNil(plain.liveIcon)
        XCTAssertFalse(plain.keepsLiveIcon())
        plain.adoptIcon()
        XCTAssertNil(plain.liveIcon)
    }
}
