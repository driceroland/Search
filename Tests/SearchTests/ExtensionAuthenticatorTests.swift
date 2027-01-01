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
        for rp in ["127.0.0.1", "127.1", "0x7f.1", "1.2.3.4.5", "example.1", "example.0x1", "Example.com", "[::1]", "example.com/site", "example.com:8443", "user@example.com", "https://example.com",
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

    func testOnePerSiteAndUser() {
        func made(_ id: UInt8, _ rp: String, _ user: UInt8) -> ExtensionAuthenticator.Credential {
            ExtensionAuthenticator.Credential(id: Data([id]), rp: rp, user: Data([user]), key: Data([id]))
        }
        let list = [made(1, "example.com", 1), made(2, "example.com", 2), made(3, "example.org", 1)]
        XCTAssertEqual(ExtensionAuthenticator.adding(made(4, "example.com", 1), to: list).map(\.id), [Data([2]), Data([3]), Data([4])])
        XCTAssertEqual(ExtensionAuthenticator.adding(made(4, "example.com", 3), to: list).count, 4)
    }

    /// A no holds until the extension is used again.
    func testANoHoldsUntilUsedAgain() {
        let now = Date()
        func stands(_ used: TimeInterval?, _ refused: TimeInterval?) -> Bool {
            ExtensionAuthenticator.stands(used.map { now - $0 }, since: refused.map { now - $0 }, now: now)
        }
        XCTAssertTrue(stands(1, nil))
        XCTAssertFalse(stands(nil, nil), "never used")
        XCTAssertFalse(stands(5, nil), "too long ago")
        XCTAssertFalse(stands(2, 1), "refused since")
        XCTAssertTrue(stands(1, 2), "used again since")
    }

    /// The Mac's question, after "Search is trying to".
    func testTheWords() {
        XCTAssertEqual(ExtensionAuthenticator.words(name: "NordPass", for: nil), "let “NordPass” know it’s you")
        XCTAssertEqual(ExtensionAuthenticator.words(name: "NordPass", for: "example.com"), "let “NordPass” know it’s you on example.com")
        XCTAssertEqual(ExtensionAuthenticator.words(name: "Mac”\u{202E} \"unlock«\u{200F}\u{2066}\n it’s", for: nil), "let “Mac unlock it’s” know it’s you")
        XCTAssertEqual(ExtensionAuthenticator.words(name: "\u{200E}“”", for: nil), "let an extension know it’s you")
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
