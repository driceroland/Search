import XCTest
@testable import Search

/// downloads.download({url, filename}): the name is kept under the address
/// the extension asked for, and a redirect answers from another.
@MainActor
final class ExtensionDownloadNameTests: XCTestCase {
    private let asked = URL(string: "https://example.com/export?id=3")!
    private let landed = URL(string: "https://cdn.example.net/blob/9f2c")!

    func testARedirectKeepsTheNameAskedFor() {
        var named = [asked: "Invoices/march.pdf"]
        XCTAssertEqual(Browser.takeName(&named, asked: asked, answered: landed), "Invoices/march.pdf")
        XCTAssertTrue(named.isEmpty)
    }

    func testWithoutARedirectTheAnswersAddressStillFindsIt() {
        var named = [landed: "report.pdf"]
        XCTAssertEqual(Browser.takeName(&named, asked: nil, answered: landed), "report.pdf")
        XCTAssertTrue(named.isEmpty)
    }

    func testADownloadNoExtensionNamedTakesNothing() {
        var named = [asked: "march.pdf"]
        XCTAssertNil(Browser.takeName(&named, asked: landed, answered: landed))
        XCTAssertEqual(named.count, 1)
    }
}
