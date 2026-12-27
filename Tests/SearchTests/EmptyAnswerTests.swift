import XCTest
import WebKit
@testable import Search

/// An answer with nothing in it and no type is no file (#1387, #2874).
@MainActor
final class EmptyAnswerTests: XCTestCase {
    private func verdict(_ address: String? = "https://www.linkedin.com/dtag", mime: String? = "application/octet-stream",
                         status: Int? = 200, length: Int64 = 0, type: String? = nil, disposition: String? = nil,
                         main: Bool = false, showable: Bool = false) -> EmptyAnswer.Verdict {
        EmptyAnswer.verdict(url: address.flatMap(URL.init(string:)), mime: mime, status: status, length: length,
                            type: type, disposition: disposition, mainFrame: main, showable: showable)
    }

    func testNoContentIsNeverAFile() {
        // WebKit's guess for an untyped answer sent with nosniff.
        XCTAssertEqual(verdict(status: 204, length: -1), .ignore)
        XCTAssertEqual(verdict(status: 204, length: -1, main: true), .ignore)
        XCTAssertEqual(verdict(status: 205, length: 0, type: "application/octet-stream"), .ignore)
    }

    func testNothingWithNoTypeIsNoFile() {
        XCTAssertEqual(verdict(), .ignore)
        XCTAssertEqual(verdict(main: true), .askAgain)
        XCTAssertEqual(verdict(type: " ", main: true), .askAgain)
    }

    func testWebKitsOwnBlankAnswers() {
        // No address at all (#1387), then one with an address and no type.
        XCTAssertEqual(verdict(nil, mime: nil, status: nil, length: -1, main: true), .askAgain)
        XCTAssertEqual(verdict(nil, mime: nil, status: nil, length: -1), .ignore)
        XCTAssertEqual(verdict(mime: nil, status: nil, length: -1, main: true), .askAgain)
        XCTAssertEqual(verdict(mime: "", length: -1), .ignore)
    }

    func testRealFilesAreStillKept() {
        // An empty file the server names, marks or types is a file.
        XCTAssertEqual(verdict(disposition: "attachment"), .keep)
        XCTAssertEqual(verdict(disposition: "inline; filename=empty.bin", main: true), .keep)
        XCTAssertEqual(verdict(status: 204, disposition: "attachment; filename=a"), .keep)
        XCTAssertEqual(verdict(mime: "application/zip", type: "application/zip", main: true), .keep)
        XCTAssertEqual(verdict(type: "application/octet-stream"), .keep)
        // Something in it, or it can't be told.
        XCTAssertEqual(verdict(length: 12), .keep)
        XCTAssertEqual(verdict(length: -1, main: true), .keep)
        // What a page made itself has no type to say so.
        XCTAssertEqual(verdict("blob:https://example.com/1", mime: "", status: nil, length: 0, main: true), .keep)
        XCTAssertEqual(verdict("file:///tmp/hosts", mime: nil, status: nil, length: 0, main: true), .keep)
    }

    func testWhatCanBeShownIsShown() {
        XCTAssertEqual(verdict(mime: "text/html", type: "text/html", main: true, showable: true), .keep)
        XCTAssertEqual(verdict(mime: "text/plain", status: 204, length: -1, showable: true), .keep)
    }

    func testAFormsAnswerIsNotAskedForAgain() {
        TestWorld.enter()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let retry = Tab(shy: true, configuration: configuration).dnsRetry
        let url = URL(string: "https://example.com/send")!
        XCTAssertFalse(retry.askedByForm(url))
        retry.going(to: url, method: "GET", form: false)
        XCTAssertFalse(retry.askedByForm(url))
        retry.going(to: url, method: "POST", form: true)
        XCTAssertTrue(retry.askedByForm(url))
        XCTAssertFalse(retry.askedByForm(URL(string: "https://example.com/other")!))
    }
}
