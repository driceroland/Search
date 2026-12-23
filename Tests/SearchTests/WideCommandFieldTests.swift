import XCTest
@testable import Search

@MainActor
final class WideCommandFieldTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testWideFieldIsOffUnlessChosenAndTravelsInSettingsFileOnly() throws {
        let saved = Store.settings.object(forKey: "field.wide")
        defer { Store.settings.set(saved, forKey: "field.wide") }
        Store.settings.removeObject(forKey: "field.wide")
        let prefs = Preferences()
        XCTAssertFalse(prefs.wideCommandField)
        prefs.wideCommandField = true
        XCTAssertTrue(Preferences().wideCommandField)
        let layout = SettingsTransfer.Layout.capture(prefs)
        XCTAssertEqual(layout.switches?["wideCommandField"], true)
        let decoded = try JSONDecoder().decode(SettingsTransfer.Layout.self, from: JSONEncoder().encode(layout))
        prefs.wideCommandField = false
        decoded.apply(to: prefs)
        XCTAssertTrue(prefs.wideCommandField)
        let old = try JSONDecoder().decode(SettingsTransfer.Layout.self, from: Data("{ }".utf8))
        old.apply(to: prefs)
        XCTAssertTrue(prefs.wideCommandField, "Missing key in an old export does not reset a choice")
        XCTAssertFalse(SyncSettings.known.contains("field.wide"))
        XCTAssertNil(SyncSettings.items(prefs)["set:field.wide"])
        SyncSettings.apply(["set:field.wide": "false"], to: prefs)
        XCTAssertTrue(prefs.wideCommandField)
    }

    func testLayoutFitsAndKeepsTheFieldStillWhenOffersChange() {
        for size in [CGSize(width: 1200, height: 900), CGSize(width: 420, height: 280)] {
            let first = Omnibox.wideLayout(in: size, initialHeight: 239, resultsHeight: 188)
            let later = Omnibox.wideLayout(in: size, initialHeight: 239, resultsHeight: 800)
            XCTAssertEqual(first.width, min(760, size.width - 28))
            XCTAssertEqual(first.top, later.top)
            XCTAssertLessThanOrEqual(later.top + 51 + later.results, size.height - 14)
        }
    }

    func testShortcutCentresAndOnlyFloatingClickAnchors() throws {
        let browser = Browser(record: WindowRecord())
        let prefs = browser.prefs
        let saved = (prefs.wideCommandField, prefs.sidebar, prefs.sidePosition, prefs.sideIcons,
                     prefs.addressLine, prefs.addressPlace, prefs.floatingAddressOnCommand, prefs.floatingAddressOnClick)
        defer {
            browser.closeAll()
            (prefs.wideCommandField, prefs.sidebar, prefs.sidePosition, prefs.sideIcons,
             prefs.addressLine, prefs.addressPlace, prefs.floatingAddressOnCommand, prefs.floatingAddressOnClick) = saved
        }
        browser.welcoming = false
        browser.folded = false
        prefs.wideCommandField = true
        prefs.sidebar = true
        prefs.sidePosition = .left
        prefs.sideIcons = false
        prefs.addressLine = true
        prefs.addressPlace = .side
        prefs.floatingAddressOnCommand = false
        let url = try XCTUnwrap(URL(string: "https://example.com/address?q=search"))
        try XCTUnwrap(browser.active).restore(url: url, title: "Example")
        browser.edit()
        XCTAssertTrue(browser.fieldOnWindow)
        XCTAssertFalse(browser.wideFieldUsesAddressAnchor)
        XCTAssertEqual(browser.typed, url.absoluteString)
        browser.dismiss()
        prefs.floatingAddressOnClick = true
        browser.editAddressLine()
        XCTAssertTrue(browser.fieldOnWindow)
        XCTAssertTrue(browser.wideFieldUsesAddressAnchor)
        XCTAssertEqual(browser.typed, url.absoluteString)
        browser.dismiss()
        browser.edit()
        XCTAssertFalse(browser.wideFieldUsesAddressAnchor, "A click must not make the next shortcut anchored")
        browser.dismiss()
        prefs.floatingAddressOnClick = false
        browser.editAddressLine()
        XCTAssertTrue(browser.editingInline)
        XCTAssertFalse(browser.wideFieldUsesAddressAnchor)
        browser.dismiss()
        prefs.sidebar = false
        browser.edit()
        XCTAssertTrue(browser.fieldOnWindow)
        XCTAssertFalse(browser.wideFieldUsesAddressAnchor)
        browser.dismiss()
        prefs.floatingAddressOnClick = true
        browser.editAddressLine()
        XCTAssertFalse(browser.wideFieldUsesAddressAnchor, "Top address fallback")
        browser.dismiss()
        prefs.wideCommandField = false
        browser.edit()
        XCTAssertTrue(browser.editingInline, "The original layout stays unchanged")
    }

    func testWideScrollTargetsUseSuggestionIDsAndDisambiguateRepeatedOnes() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/"))
        let row = Suggestion(key: "example", title: "", url: url, kind: .known)
        let other = Suggestion(key: "other", title: "", url: url, kind: .known)
        let wide = Omnibox.wideOffers([row, row, other])
        XCTAssertEqual(Set(wide.map(\.id)).count, 3)
        XCTAssertEqual(wide[0].id.suggestion, row.id)
        XCTAssertNil(wide[0].id.repeatedAt)
        XCTAssertEqual(wide[1].id.repeatedAt, 1)
        XCTAssertNil(wide[2].id.repeatedAt)
    }

    func testCentredCardAndAddressAnchor() {
        let size = CGSize(width: 1200, height: 900)
        let centre = Omnibox.wideLayout(in: size, initialHeight: 239, resultsHeight: 188)
        XCTAssertEqual(centre.x + centre.width / 2, size.width / 2)
        XCTAssertEqual(centre.top + 239.0 / 2, size.height / 2)
        let address = CGRect(x: 10, y: 58, width: 220, height: 28)
        let anchored = Omnibox.wideLayout(in: size, initialHeight: 239, resultsHeight: 188, anchor: address)
        XCTAssertEqual(anchored.x, address.minX)
        XCTAssertEqual(anchored.top, address.minY)
        let fallback = Omnibox.wideLayout(in: size, initialHeight: 239, resultsHeight: 188,
                                          anchor: CGRect(x: 1000, y: 58, width: 180, height: 28))
        XCTAssertEqual(fallback.x, centre.x)
        XCTAssertEqual(fallback.top, centre.top)
    }
}
