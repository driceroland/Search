import XCTest
@testable import Search

/// Send links to a space (SpaceRoutes.swift): what a rule's site is, which
/// rule an address meets, and that nothing is sent while it is off, with
/// spaces off, or to a space that has gone.
@MainActor
final class SpaceRoutesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let work = Space(id: UUID(), name: "Work", colour: 0)
    private let home = Space(id: UUID(), name: "Home", colour: 0)
    private var spaces: [UUID: Space] { [work.id: work, home.id: home] }

    private func url(_ text: String) -> URL { URL(string: text)! }

    func testSitesAsTyped() {
        XCTAssertEqual(SpaceRoutes.site("notion.so"), "notion.so")
        XCTAssertEqual(SpaceRoutes.site("  https://www.Notion.so/page?x=1 "), "notion.so")
        XCTAssertEqual(SpaceRoutes.site("*.notion.so"), "notion.so")
        XCTAssertEqual(SpaceRoutes.site("Docs.Google.com."), "docs.google.com")
        XCTAssertEqual(SpaceRoutes.site("localhost:3000"), "localhost")
        XCTAssertEqual(SpaceRoutes.site("127.0.0.1"), "127.0.0.1")
        XCTAssertEqual(SpaceRoutes.site("www.com"), "www.com", "www. is only dropped before a domain")
        for nothing in ["", "   ", "notion", "a..b", "not a site", "https://"] {
            XCTAssertNil(SpaceRoutes.site(nothing), nothing)
        }
    }

    func testSiteOfAnAddressIsWebOnly() {
        XCTAssertEqual(SpaceRoutes.site(of: url("https://www.figma.com/file/1")), "figma.com")
        XCTAssertNil(SpaceRoutes.site(of: url("mailto:me@figma.com")))
        XCTAssertNil(SpaceRoutes.site(of: url("file:///tmp/a.html")))
        XCTAssertNil(SpaceRoutes.site(of: url("search://settings")))
    }

    func testSubdomainsMatchAndTheMostSpecificWins() {
        let routes = [SpaceRoute(site: "google.com", space: home.id), SpaceRoute(site: "docs.google.com", space: work.id)]
        XCTAssertEqual(SpaceRoutes.match(url("https://google.com/"), in: routes)?.space, home.id)
        XCTAssertEqual(SpaceRoutes.match(url("https://mail.google.com/x"), in: routes)?.space, home.id)
        XCTAssertEqual(SpaceRoutes.match(url("https://docs.google.com/d/1"), in: routes)?.space, work.id)
        XCTAssertEqual(SpaceRoutes.match(url("http://a.docs.google.com:8080/"), in: routes)?.space, work.id)
        XCTAssertEqual(SpaceRoutes.match(url("https://www.google.com/"), in: routes)?.space, home.id)
        XCTAssertNil(SpaceRoutes.match(url("https://notgoogle.com/"), in: routes), "a suffix is not a subdomain")
        XCTAssertNil(SpaceRoutes.match(url("https://google.com.evil.example/"), in: routes))
        XCTAssertNil(SpaceRoutes.match(url("ftp://google.com/"), in: routes))
    }

    func testLocalHostsMatchExactly() {
        let routes = [SpaceRoute(site: "localhost", space: work.id), SpaceRoute(site: "127.0.0.1", space: home.id)]
        XCTAssertEqual(SpaceRoutes.match(url("http://localhost:5173/"), in: routes)?.space, work.id)
        XCTAssertEqual(SpaceRoutes.match(url("http://127.0.0.1:8000/"), in: routes)?.space, home.id)
        XCTAssertNil(SpaceRoutes.match(url("http://[::1]:8000/"), in: routes))
    }

    private let teams = "https://statics.teams.cdn.office.net/evergreen-assets/safelinks/1/atp-safelinks.html"

    func testSafeLinksMatchTheSiteTheyWrap() {
        let routes = [SpaceRoute(site: "teams.microsoft.com", space: work.id), SpaceRoute(site: "figma.com", space: home.id)]
        func space(_ text: String) -> UUID? { SpaceRoutes.match(url(text), in: routes)?.space }
        XCTAssertEqual(space(teams + "?url=https%3A%2F%2Fteams.microsoft.com%2Fl%2Fmeetup&locale=en"), work.id)
        XCTAssertEqual(space("https://safelinks.protection.outlook.com/?url=https%3A%2F%2Fwww.figma.com%2Ffile"), home.id)
        XCTAssertEqual(space("https://nam02.safelinks.protection.outlook.com/?url=https%3A%2F%2Ffigma.com%2F&data=05%7C02"),
                       home.id, "Outlook's wrapper has a host for each region")
        XCTAssertEqual(space(teams + "?url=https%3A%2F%2Ffigma.com%2Ff%3Fa%3D1%26b%3Dx%252Fy"), home.id,
                       "the wrapped link keeps a query of its own")
    }

    func testOnlySafeLinksAreUnwrapped() {
        let routes = [SpaceRoute(site: "figma.com", space: work.id)]
        let query = "?url=https%3A%2F%2Ffigma.com%2F"
        for other in ["https://safelinks.protection.outlook.com.evil.example/", "https://notsafelinks.protection.outlook.com/",
                      "https://statics.teams.cdn.office.net/other.html", "https://example.com/"] {
            XCTAssertNil(SpaceRoutes.match(url(other + query), in: routes), other)
        }
        for broken in ["", "?url=", "?data=1", "?url=mailto%3Ame%40figma.com", "?url=figma.com",
                       // Two ways to read them: no rule is picked by either.
                       "?url=https%3A%2F%2Ffigma.com%2F&url=https%3A%2F%2Fevil.example%2F",
                       "?url=https%3A%2F%2Ffigma.com%2F&URL=https%3A%2F%2Fevil.example%2F",
                       "?url=https%3A%2F%2Fevil.example%5C%40figma.com%2F", "?url=https%3A%2F%2Fme%40figma.com%2F"] {
            XCTAssertNil(SpaceRoutes.match(url("https://safelinks.protection.outlook.com/" + broken), in: routes), broken)
        }
    }

    /// Hosts written to be read as another site by one reader and not another,
    /// and a Safe Link in a Safe Link: none is taken for the rule's site.
    func testADisguisedSiteInASafeLinkPicksNoRule() {
        let routes = [SpaceRoute(site: "figma.com", space: work.id)]
        for inner in ["https%3A%2F%2Fevil.example%252F.figma.com%2F", "https%3A%2F%2Fevil.example%255C.figma.com%2F",
                      "https%3A%2F%2Fevil.example%2523.figma.com%2F", "https%3A%2F%2Fevil.example%2F%40figma.com",
                      "https%3A%2F%2Fevil.example%23%40figma.com%2F", "https%3A%2F%2Fevil.example%3F.figma.com%2F",
                      "https%3A%2F%2Ffigma.com%40evil.example%2F", "https%3A%2F%2Ffigma.com.evil.example%2F",
                      "https%3A%2F%2Ffigma.com%252eevil.example%2F", "javascript%3A%2F%2Ffigma.com%2F", "file%3A%2F%2Ffigma.com%2F",
                      "https%3A%2F%2Ffigma.com%2F&%75rl=https%3A%2F%2Fevil.example%2F",
                      "https%3A%2F%2Fnam02.safelinks.protection.outlook.com%2F%3Furl%3Dhttps%253A%252F%252Ffigma.com%252F"] {
            XCTAssertNil(SpaceRoutes.match(url("https://safelinks.protection.outlook.com/?url=" + inner), in: routes), inner)
        }
        XCTAssertNil(SpaceRoutes.match(url("https://safelinks.protection.outlook.com/#?url=https%3A%2F%2Ffigma.com%2F"), in: routes))
    }

    func testARuleForTheWrapperStillWorksAfterTheWrappedSites() {
        let link = url(teams + "?url=https%3A%2F%2Fteams.microsoft.com%2F")
        let wrapper = SpaceRoute(site: "statics.teams.cdn.office.net", space: home.id)
        XCTAssertEqual(SpaceRoutes.match(link, in: [wrapper])?.space, home.id)
        XCTAssertEqual(SpaceRoutes.match(link, in: [wrapper, SpaceRoute(site: "microsoft.com", space: work.id)])?.space, work.id,
                       "the wrapped site's rule wins, though the wrapper's is longer")
    }

    func testASafeLinkNoRuleNamesGoesWithEverythingElse() {
        let link = url("https://safelinks.protection.outlook.com/?url=https%3A%2F%2Fexample.com%2F")
        let routes = [SpaceRoute(site: "figma.com", space: work.id)]
        XCTAssertEqual(SpaceRoutes.space(forOutside: link, routes: routes, other: home.id, on: true, spaces: spaces), home)
        XCTAssertNil(SpaceRoutes.space(forOutside: link, routes: routes, other: nil, on: true, spaces: spaces))
    }

    func testOffSpacesOffAndGoneSpacesSendNothing() {
        let routes = [SpaceRoute(site: "figma.com", space: work.id), SpaceRoute(site: "gone.example", space: UUID())]
        let link = url("https://www.figma.com/file/1")
        XCTAssertEqual(SpaceRoutes.space(for: link, routes: routes, on: true, spaces: spaces), work)
        XCTAssertNil(SpaceRoutes.space(for: link, routes: routes, on: false, spaces: spaces))
        XCTAssertNil(SpaceRoutes.space(for: url("https://gone.example/"), routes: routes, on: true, spaces: spaces),
                     "a rule whose space has gone is passed over")
        XCTAssertNil(SpaceRoutes.space(for: url("https://other.example/"), routes: routes, on: true, spaces: spaces))
    }

    func testEverythingElseFromOtherAppsGoesToTheChosenSpace() {
        let routes = [SpaceRoute(site: "figma.com", space: work.id)]
        func outside(_ text: String, other: UUID?, on: Bool = true) -> Space? {
            SpaceRoutes.space(forOutside: url(text), routes: routes, other: other, on: on, spaces: spaces)
        }
        XCTAssertEqual(outside("https://figma.com/file/1", other: home.id), work, "a rule still wins")
        XCTAssertEqual(outside("https://example.com/", other: home.id), home)
        XCTAssertNil(outside("https://example.com/", other: nil), "none chosen: the current space, as before")
        XCTAssertNil(outside("https://example.com/", other: home.id, on: false))
        XCTAssertNil(outside("https://example.com/", other: UUID()), "a space that has gone is passed over")
        XCTAssertNil(outside("mailto:me@example.com", other: home.id), "web links only")
        XCTAssertNil(SpaceRoutes.space(for: url("https://example.com/"), routes: routes, on: true, spaces: spaces),
                     "a page's new-tab links with no rule stay in its space")
    }

    func testKeptAsPlainSettings() {
        let route = SpaceRoute(site: "figma.com", space: work.id)
        XCTAssertEqual(SpaceRoute(plist: route.plist), route)
        XCTAssertNil(SpaceRoute(plist: ["site": "figma.com"]))
        XCTAssertNil(SpaceRoute(plist: ["site": "not a site", "space": work.id.uuidString]))
        XCTAssertNil(SpaceRoute(plist: "figma.com"))
    }

    func testOffByDefaultFindableAndKeptBetweenRuns() {
        let keys = [SpaceRoutes.key, SpaceRoutes.rulesKey, SpaceRoutes.otherKey, SpaceRoutes.bookmarksKey]
        let saved = keys.map { ($0, Store.settings.object(forKey: $0)) }
        defer { for (key, value) in saved { Store.settings.set(value, forKey: key) } }
        keys.forEach(Store.settings.removeObject(forKey:))
        let prefs = Preferences()
        XCTAssertFalse(prefs.sendsLinksToSpaces)
        XCTAssertFalse(prefs.sendsBookmarksToSpaces)
        prefs.sendsBookmarksToSpaces = true
        XCTAssertTrue(Preferences().sendsBookmarksToSpaces)
        XCTAssertTrue(prefs.spaceRoutes.isEmpty)
        prefs.spaceRoutes = [SpaceRoute(site: "figma.com", space: work.id)]
        XCTAssertEqual(Preferences().spaceRoutes, prefs.spaceRoutes)
        XCTAssertNil(prefs.spaceForOtherLinks)
        prefs.spaceForOtherLinks = home.id
        XCTAssertEqual(Preferences().spaceForOtherLinks, home.id)
        for words in ["send links", "air traffic control", "open in space", "routing", "default space", "everything else"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "spaces.links" }, words)
        }
        XCTAssertEqual(SettingsIndex.item("spaces.links")?.page, .spaces)
        XCTAssertEqual(SettingsIndex.item("spaces.links")?.parent, "spaces")
        // A line under the switch it needs (#2938).
        XCTAssertEqual(SettingsIndex.item("spaces.links.bookmarks")?.within, "spaces.links")
        XCTAssertTrue(SettingsIndex.find("bookmarks open in space").contains { $0.id == "spaces.links.bookmarks" })
    }
}
