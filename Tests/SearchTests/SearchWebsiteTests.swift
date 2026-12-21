import XCTest
@testable import Search

/// Help › Search Website and the link in the About window open Search's own
/// site, over https, and nowhere else.
final class SearchWebsiteTests: XCTestCase {
    func testWebsiteIsSearchsOwnSiteOverHTTPS() {
        XCTAssertEqual(Links.website.scheme, "https")
        XCTAssertEqual(Links.website.host(), "searchbrowser.app")
        XCTAssertTrue(Links.website.path.isEmpty || Links.website.path == "/")
    }

    func testHelpMenuOffersTheWebsite() throws {
        let here = URL(fileURLWithPath: #filePath)
        let app = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Search/App.swift")
        let source = try String(contentsOf: app, encoding: .utf8)
        XCTAssertTrue(source.contains("Button(\"Search Website\") { Links.openWebsite() }"))
    }
}
