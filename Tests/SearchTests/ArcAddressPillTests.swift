import XCTest
@testable import Search

/// Show only the site as Arc's pill in the column, with the column's Arc
/// look on (#2578). Each switch alone keeps what it did: the Arc look
/// never turns Show only the site on, and the line above the page keeps
/// the centred site.
@MainActor
final class ArcAddressPillTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testThePillNeedsShowOnlyTheSiteTheArcLookAndTheColumn() {
        XCTAssertEqual(AddressLine.look(siteOnly: true, arc: true, inColumn: true), .pill)
        XCTAssertEqual(
            AddressLine.look(siteOnly: true, arc: true, inColumn: false),
            .centred,
            "above the page the site stays centred on the window"
        )
        XCTAssertEqual(AddressLine.look(siteOnly: true, arc: false, inColumn: true), .centred)
        XCTAssertEqual(
            AddressLine.look(siteOnly: false, arc: true, inColumn: true),
            .full,
            "the Arc look doesn't turn Show only the site on"
        )
        XCTAssertEqual(AddressLine.look(siteOnly: false, arc: false, inColumn: true), .full)
    }

    /// A long host in a narrow column keeps its end, the part that says
    /// whose site it is: never "paypal.com…" for paypal.com.evil.example.
    func testTheSiteAloneIsCutAtItsStart() {
        XCTAssertEqual(AddressLine.truncation(siteOnly: true), .head)
        XCTAssertEqual(AddressLine.truncation(siteOnly: false), .middle)
        let host = URL(string: "https://paypal.com.secure-account-login.evil.example/signin")!
        XCTAssertEqual(
            Address.displayed(host, siteOnly: true),
            "paypal.com.secure-account-login.evil.example",
            "the site alone is the host, whose end is the registrable domain"
        )
    }

    func testTheArcSwitchLeavesShowOnlyTheSiteAsItWas() {
        let prefs = Preferences()
        let saved = (prefs.arcSidebar, prefs.siteOnlyAddress)
        defer { (prefs.arcSidebar, prefs.siteOnlyAddress) = saved }
        prefs.siteOnlyAddress = false
        prefs.arcSidebar = true
        XCTAssertFalse(prefs.siteOnlyAddress)
        prefs.arcSidebar = false
        XCTAssertFalse(prefs.siteOnlyAddress)
    }
}
