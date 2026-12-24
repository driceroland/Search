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
}
