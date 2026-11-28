import Foundation
import XCTest
@testable import Search

/// A sign-in kept as a session cookie comes back with the tabs after a
/// relaunch (SessionCookies.swift): which cookies are kept, what the file
/// holds, what is brought back and when it is too old.
final class SessionCookiesTests: XCTestCase {
    private func cookie(_ name: String, expires: Date? = nil, secure: Bool = false, httpOnly: Bool = false,
                        domain: String = "example.com", path: String = "/", sameSite: String? = nil) -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: "v-\(name)", .domain: domain, .path: path]
        if let expires { properties[.expires] = expires }
        if secure { properties[.secure] = "TRUE" }
        if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if let sameSite { properties[.sameSitePolicy] = sameSite }
        return HTTPCookie(properties: properties)!
    }

    func testOnlySessionCookiesAreKept() {
        let all = [cookie("session"), cookie("week", expires: Date().addingTimeInterval(7 * 86400))]
        let kept = SavedCookies.keeping(all)
        XCTAssertEqual(kept.cookies.map(\.name), ["session"], "a cookie with an expiry is the store's own to keep")
    }

    func testACookieComesBackAsItWas() throws {
        let original = cookie("sid", secure: true, httpOnly: true, domain: ".example.com", path: "/app", sameSite: "strict")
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
        XCTAssertEqual(SavedCookies(saved: now.addingTimeInterval(-13 * 86400), cookies: [saved]).fresh(at: now).count, 1)
        XCTAssertTrue(SavedCookies(saved: now.addingTimeInterval(-15 * 86400), cookies: [saved]).fresh(at: now).isEmpty)
        XCTAssertTrue(SavedCookies(saved: now.addingTimeInterval(3600), cookies: [saved]).fresh(at: now).isEmpty,
                      "a file dated ahead of now is not trusted")
    }
}
