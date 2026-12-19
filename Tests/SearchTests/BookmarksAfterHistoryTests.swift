import XCTest
@testable import Search

/// Settings › The ⌘T field › Bookmarks after places you've been: the address
/// field's list leads with bookmarks, as it always has, unless asked to put
/// History first.
@MainActor
final class BookmarksAfterHistoryTests: XCTestCase {
    private func browserWithOneOfEach() -> Browser {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        browser.history.record(URL(string: "https://mail.example.com/inbox")!, title: "Inbox - Mail")
        _ = browser.bookmarks.add(
            URL(string: "https://mailing-list.example.org/archive")!,
            title: "Mailing list archive"
        )
        return browser
    }

    func testIsOffByDefaultAndFindable() {
        let saved = Store.settings.object(forKey: "field.bookmarksAfter")
        defer { Store.settings.set(saved, forKey: "field.bookmarksAfter") }
        Store.settings.removeObject(forKey: "field.bookmarksAfter")
        let prefs = Preferences()
        XCTAssertFalse(prefs.bookmarksAfterHistory)
        XCTAssertTrue(SettingsIndex.find("bookmarks after").contains { $0.id == "field.bookmarksAfter" })
        XCTAssertTrue(SettingsIndex.apply("field.bookmarksAfter", true, to: prefs))
        XCTAssertTrue(prefs.bookmarksAfterHistory)
        XCTAssertTrue(Preferences().bookmarksAfterHistory)
    }

    func testBookmarksLeadUnlessAskedOtherwise() {
        let browser = browserWithOneOfEach()
        let saved = browser.prefs.bookmarksAfterHistory
        defer { browser.prefs.bookmarksAfterHistory = saved }
        browser.prefs.bookmarksAfterHistory = false
        let offers = browser.placeOffers(for: "mail").offers
        XCTAssertEqual(offers.first?.kind, .bookmark, "as it has always been")
    }

    func testHistoryLeadsWhenAskedAndTheBookmarkFollows() {
        let browser = browserWithOneOfEach()
        let saved = browser.prefs.bookmarksAfterHistory
        defer { browser.prefs.bookmarksAfterHistory = saved }
        browser.prefs.bookmarksAfterHistory = true
        let offers = browser.placeOffers(for: "mail").offers
        XCTAssertEqual(offers.first?.url.host, "mail.example.com", "the place you have been comes first")
        XCTAssertTrue(offers.contains { $0.kind == .bookmark }, "and the bookmark is still offered, after it")
    }
}
