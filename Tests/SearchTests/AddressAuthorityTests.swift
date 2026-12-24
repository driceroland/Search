import AppKit
import SwiftUI
import XCTest
@testable import Search

@MainActor
final class AddressAuthorityTests: XCTestCase {
    func testAddressPartsKeepTheSchemeAndAuthoritySeparateFromLongPaths() throws {
        for (address, scheme, authority, rest) in [
            ("https://example.com/a/long/path?q=foo#bar", "https://", "example.com", "/a/long/path?q=foo#bar"),
            ("http://localhost:3000/?test=1", "http://", "localhost:3000", "/?test=1"),
            ("https://sub.example.com#top", "https://", "sub.example.com", "#top"),
            ("https://[::1]:5173/", "https://", "[::1]:5173", "/"),
            ("https://пример.рф/a", "https://", "пример.рф", "/a"),
            ("https://example.com", "https://", "example.com", ""),
            ("http://subdomain.long.example.com/path", "http://", "subdomain.long.example.com", "/path"),
            ("https://example.com?q=x", "https://", "example.com", "?q=x")
        ] {
            let parts = try XCTUnwrap(AddressLine.addressParts(address))
            XCTAssertEqual(parts.scheme, scheme)
            XCTAssertEqual(parts.authority, authority)
            XCTAssertEqual(parts.rest, rest)
            XCTAssertEqual(parts.scheme + parts.authority + parts.rest, address)
        }
        XCTAssertNil(AddressLine.addressParts("search://settings"))
        XCTAssertNil(AddressLine.addressParts("about:blank"))
    }

    func testThePortStaysAfterAHostWrittenRightToLeft() {
        let mark = "\u{200E}"
        XCTAssertEqual(AddressLine.portAfterHost("https://مثال.إختبار:8443/a:1"), "https://مثال.إختبار\(mark):8443/a:1")
        XCTAssertEqual(AddressLine.portAfterHost("مثال.إختبار:8443"), "مثال.إختبار\(mark):8443")
        for same in ["https://مثال.إختبار/a:80", "مثال.إختبار", "https://a:1@مثال.إختبار/"] {
            XCTAssertEqual(AddressLine.portAfterHost(same), same)
        }
    }

    func testCompactSiteKeepsNonstandardPorts() throws {
        for (address, expected) in [
            ("http://localhost:3000/path", "localhost:3000"),
            ("http://localhost:5173/", "localhost:5173"),
            ("https://example.com:8443/path", "example.com:8443"),
            ("https://xn--80ak6aa92e.com:8443/path", "xn--80ak6aa92e.com:8443"),
            ("http://example.com:80/path", "example.com"),
            ("https://www.example.com:443/path", "example.com"),
            ("https://example.com/path?query=1#fragment", "example.com"),
            ("http://[::1]:5173/path", "[::1]:5173")
        ] {
            let page = try XCTUnwrap(URL(string: address))
            XCTAssertEqual(Address.displayed(page, siteOnly: true), expected)
            XCTAssertEqual(Address.displayed(page), page.absoluteString)
        }
    }

    /// Whatever stands before or after the site, the site ends where the
    /// web says it does.
    func testTheSiteEndsWhereTheWebSaysItDoes() throws {
        for (address, authority, rest) in [
            ("https://paypal.com@evil.example/a", "paypal.com@evil.example", "/a"),
            ("https://paypal.com:443@evil.example:8443?a@b", "paypal.com:443@evil.example:8443", "?a@b"),
            ("https://evil.example/https://paypal.com", "evil.example", "/https://paypal.com"),
            ("https://evil.example?https://paypal.com/", "evil.example", "?https://paypal.com/"),
            ("https://evil.example#@paypal.com", "evil.example", "#@paypal.com"),
            ("https://evil.example\\@paypal.com/", "evil.example", "\\@paypal.com/"),
            ("HTTPS://evil.example/", "evil.example", "/"),
            ("http://[2001:db8::1]:8080/x", "[2001:db8::1]:8080", "/x")
        ] {
            let parts = try XCTUnwrap(AddressLine.addressParts(address), address)
            XCTAssertEqual(parts.authority, authority)
            XCTAssertEqual(parts.rest, rest)
        }
        // No site of their own to keep in sight: drawn as one, as before.
        for other in ["data:text/html,https://paypal.com/", "blob:https://paypal.com/1234",
                      "file:///https://paypal.com/", "about:blank#https://paypal.com", "https:///paypal.com", "https://"] {
            XCTAssertNil(AddressLine.addressParts(other), other)
        }
    }

    func testTheSiteAloneNeverTakesInAUserName() throws {
        for (address, site) in [("https://paypal.com@evil.example/a", "evil.example"),
                                ("https://paypal.com:443@evil.example:8443/", "evil.example:8443"),
                                ("https://www.paypal.com.evil.example/", "paypal.com.evil.example")] {
            XCTAssertEqual(Address.displayed(try XCTUnwrap(URL(string: address)), siteOnly: true), site)
        }
    }

    /// The marks are for drawing: none in the address edited or read aloud.
    func testTheDirectionMarksAreOnlyDrawn() throws {
        let page = try XCTUnwrap(URL(string: "https://xn--4dbrk0ce.xn--4dbrk0ce:8443/a"))
        let shown = Address.displayed(page)
        XCTAssertFalse(shown.contains("\u{200E}"))
        XCTAssertFalse(Address.editable(page).contains("\u{200E}"))
        XCTAssertEqual(AddressLine.unmarked("\u{200E}" + AddressLine.portAfterHost(shown)), shown)
    }

    /// Drawn too narrow for its site, an address looks the same whatever its
    /// path says, and another site doesn't look the same.
    func testAPathTakesNoRoomFromASiteTooLong() throws {
        _ = NSApplication.shared
        func drawn(_ address: String) throws -> Data {
            let view = NSHostingView(rootView: AddressLine.Whole(shown: address)
                .font(.system(size: 12)).lineLimit(1).frame(width: 170, height: 20, alignment: .leading))
            view.appearance = NSAppearance(named: .aqua)
            view.frame = CGRect(x: 0, y: 0, width: 170, height: 20)
            view.layoutSubtreeIfNeeded()
            let picture = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: picture)
            return try XCTUnwrap(picture.representation(using: .png, properties: [:]))
        }
        let host = "https://paypal.com.secure-account-login."
        XCTAssertEqual(try drawn(host + "evil.example/paypal.com/signin"), try drawn(host + "evil.example/"))
        XCTAssertNotEqual(try drawn(host + "evil.example/"), try drawn(host + "other.example/"))
    }
}
