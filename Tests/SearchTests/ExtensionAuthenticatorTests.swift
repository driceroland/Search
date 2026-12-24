import CryptoKit
import XCTest
@testable import Search

/// Whose passkey an extension's own page may make or use, as Chrome decides it
/// (ExtensionCanAssertRpId in chrome_web_authentication_delegate.cc): its own
/// id, or a site it holds a grant for, never a name anyone can register under.
@available(macOS 15.4, *)
@MainActor
final class ExtensionAuthenticatorTests: XCTestCase {
    private let me = "eiaeiblijfjekdanodkjadfinkhbfgcd"

    private func may(_ rp: String, reaches: Bool = true) -> Bool {
        ExtensionAuthenticator.may(rp, host: me) { _ in reaches }
    }

    func testItsOwnIdAlways() {
        XCTAssertTrue(may(me, reaches: false))
        XCTAssertFalse(may("abcdefghijklmnopabcdefghijklmnop"), "another extension's")
        XCTAssertFalse(may("chrome-extension://" + me))
    }

    func testASiteOnlyWithAGrantForThatVeryHost() {
        XCTAssertTrue(may("keepersecurity.com"))
        XCTAssertFalse(may("keepersecurity.com", reaches: false))
        var asked: [String] = []
        _ = ExtensionAuthenticator.may("login.example.com", host: me) { asked.append($0.absoluteString); return false }
        XCTAssertEqual(asked, ["https://login.example.com/"], "over https, and that host itself")
    }

    func testNeverANameAnyoneRegistersUnder() {
        for rp in ["com", "co.uk", "github.io", "localhost", ""] { XCTAssertFalse(may(rp), rp) }
    }

    func testNeverAnAddressOrMoreThanAHost() {
        for rp in ["127.0.0.1", "127.1", "0x7f.1", "[::1]", "example.com/site", "example.com:8443", "user@example.com", "https://example.com",
                   "example.com\"", "example.com.", "com.", ".example.com", "exa mple.com", "bücher.example"] {
            XCTAssertFalse(may(rp), rp)
        }
    }

    /// Its own id is hashed as its whole origin, so it can never be taken for
    /// a site's name; a site's stays the site's.
    func testItsOwnIdStandsForItsOrigin() {
        let origin = "chrome-extension://" + me
        XCTAssertEqual(ExtensionAuthenticator.effective(me, host: me, origin: origin), origin)
        XCTAssertEqual(ExtensionAuthenticator.effective("example.com", host: me, origin: origin), "example.com")
    }

    func testKeptPerExtensionAndForgottenWithIt() throws {
        let name = "ExtensionAuthenticatorTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let one = ExtensionAuthenticator.Credential(id: Data([1]), rp: "example.com", user: Data([2]), key: Data([3]))
        ExtensionAuthenticator.keep([one], for: "a", in: defaults)
        XCTAssertEqual(ExtensionAuthenticator.credentials(of: "a", in: defaults), [one])
        XCTAssertEqual(ExtensionAuthenticator.credentials(of: "b", in: defaults), [])
        ExtensionAuthenticator.forget("a", in: defaults)
        XCTAssertEqual(ExtensionAuthenticator.credentials(of: "a", in: defaults), [])
    }
}
