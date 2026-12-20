import XCTest
@testable import Search

/// A pin's glance (PinPreview.swift): the unread count a mailbox's title
/// says, the card refused where it has no business, and on by default.
@MainActor
final class PinPreviewTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testUnreadFromTitles() {
        XCTAssertEqual(Glance.unread(title: "Inbox (3) - someone@example.com - Gmail", host: "mail.google.com"), "3")
        XCTAssertEqual(
            Glance.unread(title: "Boîte de réception (1 204) - someone@example.com - Gmail", host: "mail.google.com"),
            "99+"
        )
        XCTAssertEqual(
            Glance.unread(title: "Inbox (1,204) - someone@example.com - Gmail", host: "mail.google.com"),
            "99+"
        )
        XCTAssertNil(Glance.unread(title: "Inbox - someone@example.com - Gmail", host: "mail.google.com"))
        // The front count, anywhere: WhatsApp, Outlook.
        XCTAssertEqual(Glance.unread(title: "(12) WhatsApp", host: "web.whatsapp.com"), "12")
        XCTAssertEqual(Glance.unread(title: "(2) Mail - Someone - Outlook", host: "outlook.office.com"), "2")
        // Not a mailbox: a number in brackets is as likely a year.
        XCTAssertNil(Glance.unread(title: "Dune (2021) - IMDb", host: "www.imdb.com"))
        XCTAssertNil(Glance.unread(title: "Notes (3) - Docs", host: "docs.google.com"))
        // A mailbox's own subject line further along isn't its count.
        XCTAssertNil(Glance.unread(title: "Inbox - Meeting (2) - Gmail", host: "mail.google.com"))
    }

    func testOnByDefault() {
        let store = Store.settings
        let saved = store.object(forKey: "pins.preview")
        defer {
            if let saved {
                store.set(saved, forKey: "pins.preview")
            } else {
                store.removeObject(forKey: "pins.preview")
            }
        }
        store.removeObject(forKey: "pins.preview")
        XCTAssertTrue(Preferences().pinPreviews)
        store.set(false, forKey: "pins.preview")
        XCTAssertFalse(Preferences().pinPreviews)
        XCTAssertNotNil(SettingsIndex.items.first { $0.id == "pins.preview" })
        // Every tab's card is a switch of its own under the peek's row, off
        // unless turned on (#2057).
        let saved2 = store.object(forKey: "tabs.preview")
        defer {
            if let saved2 {
                store.set(saved2, forKey: "tabs.preview")
            } else {
                store.removeObject(forKey: "tabs.preview")
            }
        }
        store.removeObject(forKey: "tabs.preview")
        XCTAssertFalse(Preferences().tabPreviews)
        let item = SettingsIndex.items.first { $0.id == "tabs.preview" }
        XCTAssertEqual(item?.within, "pins.folderPeek")
        XCTAssertEqual(item?.findOnly, false)
        // Screenshots in Downloads stays off.
        XCTAssertFalse(Preferences().screenshotsInDownloads)
    }

    func testAPlainTabIsPreviewedToo() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        let tab = Tab()
        let prefs = browser.prefs
        let was = (prefs.pinPreviews, prefs.tabPreviews)
        defer { (prefs.pinPreviews, prefs.tabPreviews) = was }
        prefs.pinPreviews = true
        prefs.tabPreviews = false
        XCTAssertEqual(PinPreview.refusal(tab, in: browser), "not a pin", "a plain tab only with every tab on")
        prefs.tabPreviews = true
        XCTAssertEqual(PinPreview.refusal(tab, in: browser), "window not in front")
        XCTAssertEqual(PinPreview.refusal(tab, in: browser, anchor: NSView()), "window not in front")
        prefs.pinPreviews = false
        XCTAssertEqual(PinPreview.refusal(tab, in: browser), "off")
    }

    func testACardGoesWithItsOwnWindowOnly() {
        let peek = NSWindow(), other = NSWindow()
        XCTAssertTrue(PinPreview.hangs(from: peek, in: peek))
        XCTAssertFalse(PinPreview.hangs(from: other, in: peek))
        XCTAssertFalse(PinPreview.hangs(from: nil, in: peek))
    }

    /// A press on a corner speaker mutes the tab, and the glance the pointer
    /// is still resting on stays up: the press isn't a dismissal of it.
    func testAPressOnASpeakerLeavesTheGlanceUp() throws {
        let was = CornerSpeaker.hovered
        defer { CornerSpeaker.hovered = was }
        let press = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))
        CornerSpeaker.hovered = []
        XCTAssertTrue(PinPreview.dismisses(press), "any other press puts the card away")
        CornerSpeaker.hovered.insert(UUID())
        XCTAssertFalse(PinPreview.dismisses(press), "the pointer is on the speaker, and still on its tab")
        let key = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "a",
            charactersIgnoringModifiers: "a",
            isARepeat: false,
            keyCode: 0
        ))
        XCTAssertTrue(PinPreview.dismisses(key), "a key still puts the card away")
    }
}
