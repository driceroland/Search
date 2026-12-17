import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class PrivateVeilTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    func testPicksEndWithTheirDocument() {
        _ = NSApplication.shared
        let tab = Tab(shy: true)
        defer { tab.close() }
        let card = Veil(selector: "#card", label: "Card", date: Date())
        tab.passingVeils.append(card)
        XCTAssertTrue(tab.passingCSS.contains("#card"))
        tab.didCommit()
        XCTAssertTrue(tab.passingCSS.isEmpty)
        tab.passingVeils.append(Veil(selector: "#info", label: "Info", date: Date()))
        XCTAssertFalse(tab.passingCSS.contains("#card"))
        XCTAssertTrue(tab.passingCSS.contains("#info"))
    }
}
