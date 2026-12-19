import Foundation
import XCTest
@testable import Search

/// #2618: a site typed with no scheme went to https:// and, where it had no
/// working HTTPS, stopped at "The connection isn't secure." with no way on.
final class HTTPSGuessTests: XCTestCase {
    private let guess = URL(string: "https://httpforever.com/a?b=1")!

    func testABrokenHandshakeOrARefusalFallsBackToHTTP() {
        for code in [NSURLErrorSecureConnectionFailed, NSURLErrorCannotConnectToHost] {
            XCTAssertEqual(
                HTTPSGuess.fallback(failing: guess, guess: guess, domain: NSURLErrorDomain, code: code)?.absoluteString,
                "http://httpforever.com/a?b=1"
            )
        }
    }

    func testEverythingElseKeepsItsOwnPage() {
        // A certificate that can't be trusted has its own warning and Continue Anyway.
        XCTAssertNil(HTTPSGuess.fallback(
            failing: guess,
            guess: guess,
            domain: NSURLErrorDomain,
            code: NSURLErrorServerCertificateUntrusted
        ))
        XCTAssertNil(HTTPSGuess.fallback(
            failing: guess,
            guess: guess,
            domain: NSURLErrorDomain,
            code: NSURLErrorTimedOut
        ))
        XCTAssertNil(HTTPSGuess.fallback(
            failing: guess,
            guess: guess,
            domain: "WebKitErrorDomain",
            code: NSURLErrorSecureConnectionFailed
        ))
        // Only the site the field guessed, not one it was sent on to.
        XCTAssertNil(HTTPSGuess.fallback(
            failing: URL(string: "https://other.example/")!,
            guess: guess,
            domain: NSURLErrorDomain,
            code: NSURLErrorSecureConnectionFailed
        ))
        XCTAssertNil(HTTPSGuess.fallback(
            failing: URL(string: "https://httpforever.com:8443/")!,
            guess: guess,
            domain: NSURLErrorDomain,
            code: NSURLErrorSecureConnectionFailed
        ))
        XCTAssertNil(HTTPSGuess.fallback(
            failing: nil,
            guess: guess,
            domain: NSURLErrorDomain,
            code: NSURLErrorSecureConnectionFailed
        ))
        // Already http: nothing to fall back to.
        let plain = URL(string: "http://httpforever.com/")!
        XCTAssertNil(HTTPSGuess.fallback(
            failing: plain,
            guess: plain,
            domain: NSURLErrorDomain,
            code: NSURLErrorCannotConnectToHost
        ))
    }
}
