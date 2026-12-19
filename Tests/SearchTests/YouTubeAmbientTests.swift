import JavaScriptCore
import XCTest
@testable import Search

@MainActor
final class YouTubeAmbientTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    // MARK: f7

    func testCopiesWatchOffAndKeepsOtherPreferencesInOrder() {
        XCTAssertEqual(
            YouTubeAmbient.withShortsChoice("tz=UTC&f6=400&f7=140&f4=8&f5=10"),
            "tz=UTC&f6=400&f7=10140&f4=8&f5=10"
        )
        XCTAssertEqual(YouTubeAmbient.withShortsChoice("f7=8140"), "f7=10140")
    }

    func testCopiesWatchOn() {
        XCTAssertEqual(YouTubeAmbient.withShortsChoice("f7=150"), "f7=18150")
    }

    func testKeepsAnExistingShortsChoice() {
        for flags in ["10140", "18140", "10150"] {
            XCTAssertNil(YouTubeAmbient.withShortsChoice("f7=\(flags)"), flags)
        }
    }

    func testRequiresAnExplicitWatchChoice() {
        for pref in ["f7=100", "f7=110", "tz=UTC&f6=400", "f7=140junk", "f7=+140", "f7=", ""] {
            XCTAssertNil(YouTubeAmbient.withShortsChoice(pref), pref)
        }
    }

    // MARK: The stored cookie

    private func cookie(
        _ value: String,
        domain: String = ".youtube.com",
        expires: Date = Date(timeIntervalSinceNow: 400 * 86400)
    ) -> HTTPCookie {
        HTTPCookie(properties: [
            .name: "PREF",
            .value: value,
            .domain: domain,
            .path: "/",
            .expires: expires,
            .secure: "TRUE",
            .sameSitePolicy: HTTPCookieStringPolicy.sameSiteLax.rawValue,
        ])!
    }

    func testChangesOnlyF7AndKeepsTheCookiesAttributes() throws {
        let expires = Date(timeIntervalSinceNow: 400 * 86400)
        let updated = try XCTUnwrap(YouTubeAmbient.update(
            [cookie("tz=UTC&f7=140&f5=10", expires: expires)],
            host: "www.youtube.com"
        ))
        XCTAssertEqual(updated.name, "PREF")
        XCTAssertEqual(updated.value, "tz=UTC&f7=10140&f5=10")
        XCTAssertEqual(updated.domain, ".youtube.com")
        XCTAssertEqual(updated.path, "/")
        XCTAssertTrue(updated.isSecure)
        XCTAssertEqual(updated.sameSitePolicy, .sameSiteLax)
        XCTAssertEqual(
            try XCTUnwrap(updated.expiresDate).timeIntervalSince1970,
            expires.timeIntervalSince1970,
            accuracy: 1
        )
    }

    func testPicksTheDomainCookieOverAHostOnlyOne() throws {
        let hostOnly = cookie("f7=150", domain: "www.youtube.com")
        let domain = cookie("f7=140")
        for cookies in [[hostOnly, domain], [domain, hostOnly]] {
            let updated = try XCTUnwrap(YouTubeAmbient.update(cookies, host: "www.youtube.com"))
            XCTAssertEqual(updated.domain, ".youtube.com")
            XCTAssertEqual(updated.value, "f7=10140")
        }
    }

    func testOnlyAPrefThePageSees() {
        XCTAssertNil(YouTubeAmbient.update([cookie("f7=140", domain: ".example.com")], host: "www.youtube.com"))
        XCTAssertNil(YouTubeAmbient.update([cookie("f7=140", domain: "m.youtube.com")], host: "www.youtube.com"))
        XCTAssertNil(YouTubeAmbient.update([cookie("f7=10140")], host: "www.youtube.com"))
        XCTAssertEqual(
            YouTubeAmbient.update([cookie("f7=140", domain: "fixture.test")], host: "fixture.test")?.value,
            "f7=10140"
        )
    }

    // MARK: The page script

    private func run(cookie: String, host: String = "www.youtube.com") -> JSContext {
        let context = JSContext()!
        context.exceptionHandler = { _, error in XCTFail("JS: \(error?.toString() ?? "?")") }
        context.setObject(cookie, forKeyedSubscript: "cookie" as NSString)
        context.setObject(host, forKeyedSubscript: "host" as NSString)
        context.evaluateScript("""
        var location = { hostname: host };
        var posts = [], listeners = {};
        var window = { webkit: { messageHandlers: { \(YouTubeAmbient.name): { postMessage(value) { posts.push(value); } } } } };
        var document = {
          get cookie() { return cookie; },
          set cookie(value) { throw new Error('the page script must not write cookies'); },
          addEventListener(type, handler) { listeners[type] = handler; }
        };
        """)
        context.evaluateScript(YouTubeAmbient.script)
        return context
    }

    private func posts(_ context: JSContext) -> [[String]] {
        context.evaluateScript("posts").toArray().compactMap { $0 as? [String] }
    }

    func testPostsEveryPrefThePageSees() {
        XCTAssertEqual(posts(run(cookie: "other=1; PREF=f7=150; another=2; PREF=f7=140")), [["f7=150", "f7=140"]])
        XCTAssertEqual(posts(run(cookie: "OTHER_PREF=f7=140")), [])
    }

    func testIgnoresOtherHosts() {
        for host in ["example.com", "accounts.youtube.com", "youtube-nocookie.com", "www.youtube-nocookie.com"] {
            let context = run(cookie: "PREF=f7=140", host: host)
            XCTAssertEqual(posts(context), [], host)
            XCTAssertFalse(context.evaluateScript("'yt-navigate-start' in listeners").toBool(), host)
        }
    }

    func testStandInHostPosts() {
        let settings = Store.settings
        let key = "test.youtubeHosts"
        let previous = settings.object(forKey: key)
        settings.set(["fixture.test"], forKey: key)
        defer { settings.set(previous, forKey: key) }

        XCTAssertEqual(posts(run(cookie: "PREF=f7=140", host: "fixture.test")), [["f7=140"]])
    }

    func testNavigationReadsTheLatestCookie() {
        let context = run(cookie: "")
        context.evaluateScript("cookie = 'PREF=f7=140'; listeners['yt-navigate-start']();")
        XCTAssertEqual(posts(context), [["f7=140"]])
    }
}
