import Foundation
import WebKit
import XCTest
@testable import Search

/// The jar-level part of SharedSignIns: which cookies belong to a shared
/// site, how two stores compare them, and what copying one site's jar does
/// to another store. The spaces and the UI are exercised by the browser's
/// own tests; these are the pieces that must not drift.
@MainActor
final class SharedSignInsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func cookie(
        _ name: String,
        value: String = "v",
        domain: String = "example.com",
        path: String = "/",
        expires: Date? = nil,
        secure: Bool = false,
        httpOnly: Bool = false,
        partition: String? = nil
    ) -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path,
        ]
        if let expires {
            properties[.expires] = expires
        }
        if secure {
            properties[.secure] = "TRUE"
        }
        if httpOnly {
            properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE"
        }
        if let partition {
            properties[HTTPCookiePropertyKey("StoragePartition")] = partition
        }
        return HTTPCookie(properties: properties)!
    }

    func testOnlyTheSitesOwnCookies() {
        let now = Date()
        let all = [
            cookie("sid", domain: ".accounts.example.com"),
            cookie("sibling", domain: "example.com.evil"),
            cookie("gone", domain: "example.com", expires: now.addingTimeInterval(-10)),
            cookie("framed", domain: "example.com", partition: "another.example"),
            cookie("secure", domain: ".example.com", secure: true, httpOnly: true),
        ]
        let found = SharedSignIns.cookies(all, in: "example.com", at: now)
        XCTAssertEqual(Set(found.map(\.id.name)), ["sid", "secure"])
    }

    func testACookieIsComparedByWhatASiteSees() {
        let one = cookie("sid", value: "same", secure: true, httpOnly: true)
        let same = cookie("sid", value: "same", secure: true, httpOnly: true)
        let changed = cookie("sid", value: "other", secure: true, httpOnly: true)
        XCTAssertEqual(SharedSignIns.Cookie(one), SharedSignIns.Cookie(same))
        XCTAssertNotEqual(SharedSignIns.Cookie(one), SharedSignIns.Cookie(changed))
        XCTAssertEqual(
            SharedSignIns.Cookie(cookie("sid", domain: ".example.com"))?.id.domain,
            ".example.com",
            "a domain cookie and a host-only one are two cookies, and stay so"
        )
    }

    func testCopySetsReplacesAndDeletesOnlyThatSitesCookies() async {
        let source = WKWebsiteDataStore.nonPersistent()
        let target = WKWebsiteDataStore.nonPersistent()
        let wanted = [
            cookie("sid", value: "new"),
            cookie("extra", value: "yes", domain: ".example.com"),
        ]
        let targetCookies = [
            cookie("sid", value: "old"),
            cookie("stale", value: "old"),
            cookie("other", value: "keep", domain: "other.com"),
        ]
        for cookie in wanted {
            await source.httpCookieStore.setCookie(cookie)
        }
        for cookie in targetCookies {
            await target.httpCookieStore.setCookie(cookie)
        }

        let all = await source.httpCookieStore.allCookies()
        await SharedSignIns.copy(SharedSignIns.cookies(all, in: "example.com"), of: "example.com", into: target)

        let after = await target.httpCookieStore.allCookies()
        let atSite = after.filter { $0.domain.contains("example.com") }
            .map { "\($0.name)=\($0.value)" }
            .sorted()
        XCTAssertEqual(atSite, ["extra=yes", "sid=new"])
        XCTAssertTrue(
            after.contains { $0.name == "other" && $0.value == "keep" },
            "a cookie of another site in the same store is not touched"
        )
    }

    func testTheListIsPerProfileAndNormalised() {
        let one = UUID()
        let two = UUID()
        let oneKey = "signins.sharedSites." + one.uuidString.lowercased()
        let twoKey = "signins.sharedSites." + two.uuidString.lowercased()
        let oldOne = Store.settings.object(forKey: oneKey)
        let oldTwo = Store.settings.object(forKey: twoKey)
        defer {
            if let oldOne {
                Store.settings.set(oldOne, forKey: oneKey)
            } else {
                Store.settings.removeObject(forKey: oneKey)
            }
            if let oldTwo {
                Store.settings.set(oldTwo, forKey: twoKey)
            } else {
                Store.settings.removeObject(forKey: twoKey)
            }
        }
        Store.settings.removeObject(forKey: oneKey)
        Store.settings.removeObject(forKey: twoKey)
        SharedSignIns.setShared(true, site: "GitHub.com", profile: one)
        SharedSignIns.setShared(true, site: "google.com", profile: one)
        XCTAssertEqual(SharedSignIns.sites(of: one), ["github.com", "google.com"])
        XCTAssertTrue(SharedSignIns.isShared("github.com", of: one))
        XCTAssertFalse(SharedSignIns.isShared("github.com", of: two), "a profile's list is its own")
        SharedSignIns.setShared(false, site: "github.com", profile: one)
        XCTAssertEqual(SharedSignIns.sites(of: one), ["google.com"])
    }

    func testTheSiteBehindAPage() {
        XCTAssertEqual(SharedSignIns.site(of: URL(string: "https://www.github.com/pedro")), "github.com")
        XCTAssertEqual(SharedSignIns.site(of: URL(string: "https://accounts.google.com/signin")), "google.com")
        XCTAssertEqual(SharedSignIns.site(of: URL(string: "https://shop.example.co.uk/cart")), "example.co.uk")
        XCTAssertNil(SharedSignIns.site(of: URL(string: "search://settings")))
        XCTAssertNil(SharedSignIns.site(of: URL(string: "file:///tmp/index.html")))
    }

    /// The page's list: shared sites first, each site once however many
    /// stores hold its cookies, its cookies counted once, and the places it
    /// was found in named.
    func testTheListingCountsOneSiteOnceAndNamesItsPlaces() {
        let shared = [
            cookie("sid", domain: ".github.com"),
            cookie("theme", domain: "github.com"),
            cookie("SID", domain: ".google.com"),
        ]
        let work = [
            cookie("sid", value: "same", domain: ".github.com"),
            cookie("tracker", domain: "github.com"),
        ]
        let rows = SharedSignInsListing.rows(
            stores: [("Signed-in spaces", shared), ("work", work)],
            shared: ["github.com", "gitlab.com"]
        )
        XCTAssertEqual(rows.map(\.name), ["github.com", "gitlab.com", "google.com"])
        XCTAssertEqual(rows.map(\.shared), [true, true, false])
        let github = rows[0]
        XCTAssertEqual(github.cookies, 3, "sid, theme and tracker, each once")
        XCTAssertEqual(github.places, ["Signed-in spaces", "work"])
        XCTAssertEqual(rows[1].cookies, 0, "a shared site with no cookies is still listed")
        XCTAssertEqual(rows[1].detail, "Shared · no cookies yet")
        XCTAssertEqual(rows[2].cookies, 1)
        XCTAssertEqual(rows[2].detail, "1 cookie · Signed-in spaces")
    }

    /// Personal's store in a probe run is asked for afresh each time, by
    /// identifier: the profile behind it has to be known from that, not from
    /// the object, or every shared site would miss the store it belongs to.
    func testAProfileStoreIsRecognisedByItsIdentifier() {
        XCTAssertEqual(Profiles.profile(of: Store.websites), Profile.personalID)
        XCTAssertEqual(
            Profiles.profile(of: Store.websites),
            Profile.personalID,
            "a fresh wrapper of the same probe store"
        )
        let profile = UUID()
        let made = Profiles.store(profile)
        XCTAssertEqual(Profiles.profile(of: made), profile)
    }

    /// Separation keeps the preferred space's cookies and signs out every
    /// other store, then stops sharing the site.
    func testSeparatingKeepsOneSpaceAndClearsTheRest() async throws {
        let profile = UUID()
        let first = Space(id: UUID(), name: "First", colour: 0, sharesSignIns: false, profile: profile)
        let second = Space(id: UUID(), name: "Second", colour: 0, sharesSignIns: false, profile: profile)
        Spaces.known[first.id] = first
        Spaces.known[second.id] = second
        defer {
            SharedSignIns.forget(profile: profile)
            Spaces.known[first.id] = nil
            Spaces.known[second.id] = nil
            Store.settings.removeObject(forKey: "signins.sharedSites." + profile.uuidString.lowercased())
        }
        let canonical = Profiles.store(profile)
        let one = Spaces.store(for: first.id)
        let two = Spaces.store(for: second.id)
        let site = "example.com"
        await canonical.httpCookieStore.setCookie(cookie("sid", value: "shared", domain: site))
        await one.httpCookieStore.setCookie(cookie("sid", value: "first", domain: site))
        await two.httpCookieStore.setCookie(cookie("sid", value: "second", domain: site))
        SharedSignIns.setShared(true, site: site, profile: profile)

        let keeper = await SharedSignIns.keeperName(for: site, of: profile, preferring: first.id)
        XCTAssertEqual(keeper, "First")
        await SharedSignIns.separate(site, of: profile, preferring: first.id)
        XCTAssertFalse(SharedSignIns.isShared(site, of: profile), "separating stops sharing")

        func live(_ store: WKWebsiteDataStore) async -> [String] {
            await store.httpCookieStore.allCookies()
                .filter { $0.domain.contains(site) }
                .map(\.value)
        }
        let kept = await live(one)
        let canonicalLeft = await live(canonical)
        let secondLeft = await live(two)
        XCTAssertEqual(kept, ["first"], "the preferred space keeps its sign-in")
        XCTAssertTrue(canonicalLeft.isEmpty, "the profile's store is signed out")
        XCTAssertTrue(secondLeft.isEmpty, "the other space is signed out")
    }

    /// Turning sharing on from the space in front must take that space's
    /// sign-in, not a stale signed-out copy in the profile's store. This is
    /// the case where the Settings page copied the stale one over the real
    /// session and signed the space out.
    func testSharingFromTheSpaceInFrontKeepsItsSignInWhenTheProfileStoreIsStale() async throws {
        let profile = UUID()
        let work = Space(id: UUID(), name: "Work", colour: 0, sharesSignIns: false, profile: profile)
        Spaces.known[work.id] = work
        defer {
            SharedSignIns.forget(profile: profile)
            Spaces.known[work.id] = nil
            Store.settings.removeObject(forKey: "signins.sharedSites." + profile.uuidString.lowercased())
        }
        let canonical = Profiles.store(profile)
        let own = Spaces.store(for: work.id)
        let site = "example.com"
        await canonical.httpCookieStore.setCookie(cookie("logged_in", value: "no", domain: site))
        await own.httpCookieStore.setCookie(cookie("user_session", value: "valid", domain: site))

        SharedSignIns.share(site, from: own, profile: profile)
        try await waitFor("the real sign-in reaches the profile's store") {
            await canonical.httpCookieStore.allCookies()
                .contains { $0.name == "user_session" && $0.value == "valid" }
        }
        let kept = await own.httpCookieStore.allCookies()
        XCTAssertTrue(
            kept.contains { $0.name == "user_session" && $0.value == "valid" },
            "the space it was shared from keeps its session"
        )
        let shared = await canonical.httpCookieStore.allCookies()
        XCTAssertFalse(
            shared.contains { $0.name == "logged_in" },
            "the stale signed-out cookie is gone"
        )
    }

    /// A profile and one space signed out of the others, with real stores:
    /// sharing takes the sign-in in front, a change in either store follows
    /// to the other, and signing out in the space clears the profile's too.
    func testASharedSignInFollowsBothWaysAndASignOut() async throws {
        let profile = UUID()
        let space = Space(id: UUID(), name: "Test", colour: 0, sharesSignIns: false, profile: profile)
        Spaces.known[space.id] = space
        defer {
            SharedSignIns.forget(profile: profile)
            Spaces.known[space.id] = nil
            Store.settings.removeObject(forKey: "signins.sharedSites." + profile.uuidString.lowercased())
        }
        let canonical = Profiles.store(profile)
        let own = Spaces.store(for: space.id)
        XCTAssertTrue(Spaces.ownsStore(space.id))

        await own.httpCookieStore.setCookie(cookie("sid", value: "one", domain: "example.com"))
        SharedSignIns.share("example.com", from: own, profile: profile)
        try await waitFor("the first sign-in reaches the profile's store") {
            await canonical.httpCookieStore.allCookies().contains { $0.name == "sid" && $0.value == "one" }
        }

        await canonical.httpCookieStore.setCookie(cookie("sid", value: "two", domain: "example.com"))
        SharedSignIns.read(await canonical.httpCookieStore.allCookies(), in: canonical)
        try await waitFor("a change in the profile's store reaches the space") {
            await own.httpCookieStore.allCookies().contains { $0.name == "sid" && $0.value == "two" }
        }

        let signedOut = await own.httpCookieStore.allCookies().first { $0.name == "sid" }
        await own.httpCookieStore.deleteCookie(try XCTUnwrap(signedOut))
        SharedSignIns.read(await own.httpCookieStore.allCookies(), in: own)
        try await waitFor("a sign-out in the space reaches the profile's store") {
            !(await canonical.httpCookieStore.allCookies().contains { $0.name == "sid" })
        }
    }

    /// A space opened after the site was shared has its sign-in before its
    /// first page asks for it, not after a reload.
    func testANewSpaceIsSeededBeforeItsFirstPage() async throws {
        let profile = UUID()
        let first = Space(id: UUID(), name: "First", colour: 0, sharesSignIns: false, profile: profile)
        let second = Space(id: UUID(), name: "Second", colour: 0, sharesSignIns: false, profile: profile)
        Spaces.known[first.id] = first
        Spaces.known[second.id] = second
        defer {
            SharedSignIns.forget(profile: profile)
            Spaces.known[first.id] = nil
            Spaces.known[second.id] = nil
            Store.settings.removeObject(forKey: "signins.sharedSites." + profile.uuidString.lowercased())
        }
        let canonical = Profiles.store(profile)
        let source = Spaces.store(for: first.id)
        await source.httpCookieStore.setCookie(cookie("sid", value: "one", domain: "example.com"))
        SharedSignIns.share("example.com", from: source, profile: profile)
        try await waitFor("the profile's store has the sign-in") {
            await canonical.httpCookieStore.allCookies().contains { $0.name == "sid" }
        }

        let opened = Spaces.store(for: second.id)
        let ready = expectation(description: "the new space's page may load")
        SharedSignIns.beforeLoad(in: opened) { ready.fulfill() }
        await fulfillment(of: [ready], timeout: 10)
        let all = await opened.httpCookieStore.allCookies()
        XCTAssertTrue(
            all.contains { $0.name == "sid" && $0.value == "one" },
            "seeded from the profile's store before the page"
        )
    }

    /// A space never opened this run still has its sign-in found when sharing
    /// starts: its store is made from the session-cookie file, and the restore
    /// is waited for before the source is chosen.
    func testSharingFindsTheSignInOfASpaceNotOpenedThisRun() async throws {
        let profile = UUID()
        let front = Space(id: UUID(), name: "Front", colour: 0, sharesSignIns: false, profile: profile)
        let closed = Space(id: UUID(), name: "Closed", colour: 0, sharesSignIns: false, profile: profile)
        Spaces.known[front.id] = front
        Spaces.known[closed.id] = closed
        let file = Store.file("session-cookies-\(closed.id.uuidString.lowercased()).json")
        defer {
            SessionCookies.forget(identifier: closed.id)
            SharedSignIns.forget(profile: profile)
            Spaces.known[front.id] = nil
            Spaces.known[closed.id] = nil
            Store.settings.removeObject(forKey: "signins.sharedSites." + profile.uuidString.lowercased())
        }
        let canonical = Profiles.store(profile)
        let site = "example.com"
        XCTAssertTrue(SessionCookies.write(
            SavedCookies.keeping([cookie("sid", value: "closed", domain: site)]),
            to: file
        ))
        let inFront = Spaces.store(for: front.id)
        XCTAssertFalse(
            Spaces.ownStores(of: profile).contains { $0.id == closed.id },
            "the closed space's store is not made yet"
        )

        SharedSignIns.share(site, from: inFront, profile: profile)
        try await waitFor("the closed space's session cookie reaches the profile's store") {
            await canonical.httpCookieStore.allCookies()
                .contains { $0.name == "sid" && $0.value == "closed" }
        }
        try await waitFor("the site is copied into the space sharing from") {
            await inFront.httpCookieStore.allCookies()
                .contains { $0.name == "sid" && $0.value == "closed" }
        }
    }

    /// A sign-out made while a space was closed stays a sign-out: the
    /// space's old cookies for the shared site are taken out when its first
    /// page loads, not kept to be published back to every space.
    func testASignOutWhileASpaceWasClosedStaysASignOut() async throws {
        let profile = UUID()
        let away = Space(id: UUID(), name: "Away", colour: 0, sharesSignIns: false, profile: profile)
        Spaces.known[away.id] = away
        defer {
            SharedSignIns.forget(profile: profile)
            Spaces.known[away.id] = nil
            Store.settings.removeObject(forKey: "signins.sharedSites." + profile.uuidString.lowercased())
        }
        let canonical = Profiles.store(profile)
        // Shared, then signed out in the profile's store while this space's
        // store still held the old cookie and had not been seeded this run.
        SharedSignIns.setShared(true, site: "example.com", profile: profile)
        let stale = Spaces.store(for: away.id)
        await stale.httpCookieStore.setCookie(cookie("sid", value: "old", domain: "example.com"))
        await stale.httpCookieStore.setCookie(cookie("keep", value: "x", domain: "other.com"))
        let before = await canonical.httpCookieStore.allCookies()
        XCTAssertFalse(before.contains { $0.name == "sid" })

        let ready = expectation(description: "the space's page may load")
        SharedSignIns.beforeLoad(in: stale) { ready.fulfill() }
        await fulfillment(of: [ready], timeout: 10)
        let all = await stale.httpCookieStore.allCookies()
        XCTAssertFalse(all.contains { $0.name == "sid" }, "the old sign-in doesn't come back")
        XCTAssertTrue(all.contains { $0.name == "keep" }, "another site's cookies are left alone")
    }

    private func waitFor(_ what: String, _ condition: @escaping () async -> Bool) async throws {
        for _ in 0..<100 {
            if await condition() {
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Timed out waiting for \(what)")
    }
}
