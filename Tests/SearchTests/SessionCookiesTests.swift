import Foundation
import WebKit
import XCTest
@testable import Search

/// A sign-in kept as a session cookie comes back with the tabs after a
/// relaunch (SessionCookies.swift): which cookies are kept, what the file
/// holds, what is brought back and when it is too old.
final class SessionCookiesTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func cookie(
        _ name: String,
        expires: Date? = nil,
        secure: Bool = false,
        httpOnly: Bool = false,
        domain: String = "example.com",
        path: String = "/",
        sameSite: String? = nil
    ) -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: "v-\(name)", .domain: domain, .path: path]
        if let expires {
            properties[.expires] = expires
        }
        if secure {
            properties[.secure] = "TRUE"
        }
        if httpOnly {
            properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE"
        }
        if let sameSite {
            properties[.sameSitePolicy] = sameSite
        }
        return HTTPCookie(properties: properties)!
    }

    func testOnlySessionCookiesAreKept() {
        let all = [cookie("session"), cookie("week", expires: Date().addingTimeInterval(7 * 86400))]
        let kept = SavedCookies.keeping(all)
        XCTAssertEqual(kept.cookies.map(\.name), ["session"], "a cookie with an expiry is the store's own to keep")
    }

    /// A partitioned cookie (a site framed in another) can't be set back
    /// with its partition: it isn't kept, or it would follow the frame to
    /// every site after a relaunch.
    func testAPartitionedCookieIsNotKept() {
        var properties: [HTTPCookiePropertyKey: Any] = [.name: "p", .value: "v", .domain: "tracker.example", .path: "/"]
        properties[HTTPCookiePropertyKey("StoragePartition")] = "site.example"
        let partitioned = HTTPCookie(properties: properties)!
        XCTAssertNotNil(
            partitioned.properties?[HTTPCookiePropertyKey("StoragePartition")],
            "HTTPCookie keeps the partition"
        )
        XCTAssertNil(SavedCookie(partitioned))
        XCTAssertNotNil(SavedCookie(cookie("first")))
    }

    func testACookieComesBackAsItWas() throws {
        let original = cookie(
            "sid",
            secure: true,
            httpOnly: true,
            domain: ".example.com",
            path: "/app",
            sameSite: "strict"
        )
        let saved = try XCTUnwrap(SavedCookie(original))
        let data = try JSONEncoder().encode(SavedCookies(saved: Date(), cookies: [saved]))
        let back = try XCTUnwrap(JSONDecoder().decode(SavedCookies.self, from: data).fresh().first)
        XCTAssertEqual(back.name, "sid")
        XCTAssertEqual(back.value, "v-sid")
        XCTAssertEqual(back.domain, ".example.com")
        XCTAssertEqual(back.path, "/app")
        XCTAssertTrue(back.isSecure)
        XCTAssertTrue(back.isHTTPOnly)
        XCTAssertTrue(back.isSessionOnly, "brought back as a session cookie, not made to last")
        XCTAssertNil(back.expiresDate)
        XCTAssertEqual(back.sameSitePolicy?.rawValue.lowercased(), "strict")
    }

    func testAnUnchangedJarIsAnUnchangedFile() {
        let one = SavedCookies.keeping([cookie("b"), cookie("a")], at: Date(timeIntervalSince1970: 100))
        let two = SavedCookies.keeping([cookie("a"), cookie("b")], at: Date(timeIntervalSince1970: 900))
        XCTAssertTrue(one.same(as: two), "the order the store lists them in is not a change")
        XCTAssertEqual(one.cookies.map(\.name), ["a", "b"])
    }

    func testNothingOlderThanTwoWeeksComesBack() {
        let now = Date()
        let saved = SavedCookie(cookie("sid"))!
        XCTAssertEqual(
            SavedCookies(saved: now.addingTimeInterval(-13 * 86400), cookies: [saved]).fresh(at: now).count,
            1
        )
        XCTAssertTrue(SavedCookies(saved: now.addingTimeInterval(-15 * 86400), cookies: [saved]).fresh(at: now).isEmpty)
        XCTAssertTrue(
            SavedCookies(saved: now.addingTimeInterval(3600), cookies: [saved]).fresh(at: now).isEmpty,
            "a file dated ahead of now is not trusted"
        )
    }

    func testOnlyCookiesTheStoreLacksAreSetBack() {
        let back = [cookie("sid"), cookie("theme"), cookie("sid", path: "/app"), cookie("sid", domain: "other.com")]
        // Set this run already, or kept by WebKit with an expiry: newer than the file.
        let present = [cookie("sid", expires: Date().addingTimeInterval(86400)), cookie("theme", domain: "EXAMPLE.com")]
        let restored = SavedCookies.missing(back, from: present)
        // sid on /app would go out beside the jar's sid on / (#1953).
        XCTAssertEqual(restored.map { "\($0.name)@\($0.domain)\($0.path)" }, ["sid@other.com/"])
        XCTAssertEqual(SavedCookies.missing(back, from: []).count, back.count, "an empty jar takes everything back")
    }

    /// #1953: a sign-in the site rotates lives in the jar with an expiry;
    /// a session copy of the same name from the file, on the same site in
    /// another spelling, isn't set back beside it, where its older value
    /// would go out too. Synthetic names and values only.
    func testAStaleCopyNeverGoesOutBesideTheJarsOwn() {
        let later = Date().addingTimeInterval(400 * 86400)
        let present = [
            cookie("ROT", expires: later, secure: true, domain: ".video.test"),
            cookie("ROTCC", expires: later, domain: ".accounts.test"),
            cookie("pref", expires: later, domain: "shop.test", path: "/"),
        ]
        let back = [
            cookie("ROT", secure: true, domain: "video.test"), // host-only spelling of the same site
            cookie("ROT", secure: true, domain: "www.video.test"), // a host under the jar's domain
            cookie("ROTCC", domain: ".accounts.test", path: "/signin"), // a path under the jar's
            cookie("ROTCC", domain: ".ACCOUNTS.test"), // case
            cookie("pref", domain: "shop.test", path: "/cart"), // under / on the same host
            cookie("ROT", domain: "othervideo.test"), // not under video.test: another site
            cookie("pref", domain: "shop.test.example"), // not under shop.test
            cookie("visit", domain: ".video.test"), // a name the jar hasn't
        ]
        let restored = SavedCookies.missing(back, from: present).map { "\($0.name)@\($0.domain)\($0.path)" }
        XCTAssertEqual(restored, ["ROT@othervideo.test/", "pref@shop.test.example/", "visit@.video.test/"])
    }

    /// Separating a shared site: its session cookies leave this store's
    /// file, and every other site's stay.
    @MainActor
    func testForgettingOneSiteLeavesTheRestOfTheSavedSessionCookies() async throws {
        let id = UUID()
        let store = WKWebsiteDataStore(forIdentifier: id)
        SessionCookies.keep(store)
        let file = Store.file("session-cookies-\(id.uuidString.lowercased()).json")
        defer { SessionCookies.forget(identifier: id) }
        let site = cookie("sid")
        let other = cookie("other", domain: "other.com")
        XCTAssertTrue(SessionCookies.write(.keeping([site, other]), to: file))
        await store.httpCookieStore.setCookie(site)
        await store.httpCookieStore.setCookie(other)
        await SessionCookies.forget(site: "example.com", in: store)
        let saved = try JSONDecoder().decode(SavedCookies.self, from: Data(contentsOf: file))
        XCTAssertEqual(saved.cookies.map(\.domain), ["other.com"])
        try? await WKWebsiteDataStore.remove(forIdentifier: id)
    }

    /// Paths side by side are two cookies; one under the other is one.
    func testCookiesGoOutTogetherOnlyWhereTheyOverlap() {
        XCTAssertFalse(SavedCookies.sentTogether(cookie("a", path: "/one"), cookie("a", path: "/two")))
        XCTAssertFalse(
            SavedCookies.sentTogether(cookie("a", path: "/app"), cookie("a", path: "/application")),
            "/application isn't under /app"
        )
        XCTAssertTrue(SavedCookies.sentTogether(cookie("a", path: "/app"), cookie("a", path: "/app/inbox")))
        XCTAssertTrue(SavedCookies.sentTogether(cookie("a", path: ""), cookie("a", path: "/x")), "no path is /")
        XCTAssertTrue(SavedCookies.sentTogether(cookie("a", domain: "a.b.test"), cookie("a", domain: ".test")))
        XCTAssertFalse(SavedCookies.sentTogether(cookie("a", domain: "b.test"), cookie("a", domain: "ab.test")))
    }

    /// A page waits for the cookies of the last run a moment, never long
    /// (#1953).
    func testAPageWaitsForTheRestoreASecondAtMost() {
        XCTAssertGreaterThan(SessionCookies.restoreWait, 0)
        XCTAssertLessThanOrEqual(SessionCookies.restoreWait, 1)
    }

    /// A page arriving while a restore is under way waits only what is
    /// left of the second since the restore began, not a second of its own:
    /// a stalled restore holds every page up a second in all, no more.
    func testPagesWaitOnlyWhatIsLeftOfTheRestoresSecond() {
        let since = Date(timeIntervalSince1970: 1_000)
        let w = SessionCookies.restoreWait
        XCTAssertEqual(CookieRestores.wait(since: since, now: since), w, accuracy: 0.001)
        XCTAssertEqual(
            CookieRestores.wait(since: since, now: since.addingTimeInterval(w * 0.75)),
            w * 0.25,
            accuracy: 0.001
        )
        XCTAssertEqual(CookieRestores.wait(since: since, now: since.addingTimeInterval(w)), 0)
        XCTAssertEqual(CookieRestores.wait(since: since, now: since.addingTimeInterval(60)), 0, "long past: at once")
        XCTAssertEqual(
            CookieRestores.wait(since: since, now: since.addingTimeInterval(-30)),
            w,
            "a clock set back: a second at most"
        )
    }

    func testAStoreIsReadForAMinuteAfterActivity() {
        let start = Date(timeIntervalSince1970: 1_000)
        var polls = CookiePolls()
        XCTAssertTrue(polls.idle, "nothing read until something happens")
        polls.arm("a", at: start)
        XCTAssertEqual(polls.due(at: start.addingTimeInterval(CookiePolls.every)), ["a"])
        XCTAssertEqual(polls.due(at: start.addingTimeInterval(59)), ["a"])
        XCTAssertEqual(polls.due(at: start.addingTimeInterval(61)), [], "a minute after the last activity, it stops")
        XCTAssertTrue(polls.idle, "and the loop with it")
    }

    func testActivityKeepsAStoreArmed() {
        let start = Date(timeIntervalSince1970: 1_000)
        var polls = CookiePolls()
        polls.arm("a", at: start)
        polls.arm("b", at: start)
        polls.arm("a", at: start.addingTimeInterval(50))
        // An earlier date never shortens what a later one asked for.
        polls.arm("a", at: start.addingTimeInterval(10))
        XCTAssertEqual(polls.due(at: start.addingTimeInterval(70)), ["a"])
        polls.disarm("a")
        XCTAssertEqual(polls.due(at: start.addingTimeInterval(70)), [], "a forgotten store isn't read again")
    }

    func testPollingIsLowFrequency() {
        XCTAssertGreaterThanOrEqual(CookiePolls.every, 5, "a store is read no more than every five seconds")
        XCTAssertLessThanOrEqual(CookiePolls.window, 60)
    }

    /// Two restores of one store at once (a slept tab woken while a poll
    /// noticed the new network process): saving stays off until both are
    /// over, and another store is never held up (idea 1518).
    func testARestoreHoldsSavesForItsStoreUntilItEnds() {
        var restores = CookieRestores()
        XCTAssertFalse(restores.busy("a"))
        restores.begin("a")
        restores.begin("a")
        XCTAssertTrue(restores.busy("a"))
        XCTAssertFalse(restores.busy("b"), "only the store being filled again")
        restores.end("a")
        XCTAssertTrue(restores.busy("a"), "the other restore is still setting cookies")
        restores.end("a")
        XCTAssertFalse(restores.busy("a"))
        restores.end("a")
        XCTAssertEqual(restores, CookieRestores(), "an extra end leaves nothing behind")
    }

    /// A scroll arms the stores once a second at most, however many events
    /// it sends; a clock set back doesn't stop it (idea 1518).
    func testAScrollArmsOnceASecond() {
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(CookiePolls.scrollArms(last: nil, now: start))
        XCTAssertFalse(CookiePolls.scrollArms(last: start, now: start.addingTimeInterval(0.01)))
        XCTAssertFalse(CookiePolls.scrollArms(last: start, now: start.addingTimeInterval(0.99)))
        XCTAssertTrue(CookiePolls.scrollArms(last: start, now: start.addingTimeInterval(CookiePolls.scrollEvery)))
        XCTAssertTrue(CookiePolls.scrollArms(last: start, now: start.addingTimeInterval(-5)))
    }

    /// The read at quit has longer than a second on a slow Mac, and still
    /// can't keep Search open for long (idea 1518).
    func testTheQuitReadWaitsAFewSecondsAtMost() {
        XCTAssertGreaterThanOrEqual(SessionCookies.quitLimit, 2)
        XCTAssertLessThanOrEqual(SessionCookies.quitLimit, 5)
    }

    /// A write that can't be made says so, leaves the file as it was and
    /// nothing half-written beside it; one that can puts the file in place
    /// for this user alone (idea 1518).
    func testAFailedWriteIsReportedAndLeavesNothing() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("session-cookies-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        let target = folder.appendingPathComponent("session-cookies-test.json")
        let one = SavedCookies.keeping([cookie("sid")], at: Date(timeIntervalSince1970: 100))
        XCTAssertTrue(SessionCookies.write(one, to: target))
        let mode = try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        XCTAssertEqual(try JSONDecoder().decode(SavedCookies.self, from: Data(contentsOf: target)), one)

        // The folder can't be written to, as a full disk can't.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        let two = SavedCookies.keeping([cookie("sid"), cookie("other")], at: Date(timeIntervalSince1970: 200))
        XCTAssertFalse(SessionCookies.write(two, to: target), "a failed write is not taken as written")
        XCTAssertEqual(
            try JSONDecoder().decode(SavedCookies.self, from: Data(contentsOf: target)),
            one,
            "the file is as it was"
        )
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(names, ["session-cookies-test.json"], "nothing half-written beside it")
    }

    /// A write that keeps failing is tried later and later, five minutes
    /// apart at most, not every 5 s for as long as Search runs; one that
    /// works starts over, for that store alone (idea 1518).
    func testFailedWritesBackOff() {
        var retries = CookieWriteRetries()
        let delays = (0..<10).map { _ in retries.failed("a") }
        XCTAssertEqual(Array(delays.prefix(4)), [5, 10, 20, 40])
        XCTAssertEqual(delays.last, CookieWriteRetries.most)
        XCTAssertEqual(delays, delays.sorted(), "never sooner than the try before")
        XCTAssertLessThanOrEqual(delays.max() ?? 0, 300)
        XCTAssertEqual(
            CookieWriteRetries.delay(after: 10_000),
            CookieWriteRetries.most,
            "no overflow however long the disk stays full"
        )

        XCTAssertEqual(retries.failed("b"), 5, "another store starts at the first delay")
        retries.succeeded("a")
        XCTAssertEqual(retries.failed("a"), 5, "a write that worked starts over")
        retries.succeeded("a")
        retries.succeeded("b")
        XCTAssertEqual(retries, CookieWriteRetries(), "nothing left behind")
    }
}
