import AuthenticationServices
import XCTest
@testable import Search

/// #1904: a site asking for attestation got no passkey window at all, since
/// macOS refuses attestation for a passkey from the Mac. Asked for none
/// there, as Safari does; a security key still gets what the site asked.
@MainActor
final class PasskeyAttestationTests: XCTestCase {
    func testTheMacsPasskeyIsNeverAskedForAttestation() {
        for asked: Any? in ["direct", "enterprise", "indirect", "none", nil, 7] {
            XCTAssertEqual(Passkeys.attestation(asked, platform: true), .none, "\(String(describing: asked))")
        }
    }

    func testASecurityKeyIsAskedWhatTheSiteAsked() {
        XCTAssertEqual(Passkeys.attestation("direct", platform: false), .direct)
        XCTAssertEqual(Passkeys.attestation("enterprise", platform: false), .enterprise)
        XCTAssertEqual(Passkeys.attestation("indirect", platform: false), .indirect)
        XCTAssertEqual(Passkeys.attestation("none", platform: false), .none)
        XCTAssertEqual(Passkeys.attestation(nil, platform: false), .none)
    }
}
