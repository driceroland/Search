import XCTest
@testable import Search

/// Darken pages that stay light leaves Google's editors (Docs, Sheets,
/// Slides, all on docs.google.com) as Google made them unless ⇧⌘D darkens
/// the site: darkened, Sheets refused to edit a cell (#2196). On the model
/// only: no page is loaded.
@MainActor
final class DuskGoogleEditorsTests: XCTestCase {
    override class func setUp() {
        setenv("SEARCH_PROBE", "dusk-google-\(getpid())", 1)
        super.setUp()
    }

    private var savedOn = false
    private var savedSites: Any?

    override func setUp() async throws {
        savedOn = Dusk.shared.on
        savedSites = Store.settings.object(forKey: "dusk.sites")
        _ = NSApplication.shared
        Dusk.shared.on = true
        Dusk.shared.pause(false)
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    override func tearDown() async throws {
        Dusk.shared.choose(false, for: "docs.google.com", native: nil)
        Dusk.shared.choose(true, for: "example.org", native: nil)
        Store.settings.set(savedSites, forKey: "dusk.sites")
        Dusk.shared.on = savedOn
        NSApp.appearance = nil
    }

    func testGoogleEditorsLeftAlone() throws {
        _ = NSApplication.shared
        try XCTSkipUnless(Dusk.frameIsDark, "needs a dark frame")
        XCTAssertTrue(Dusk.leftAlone("docs.google.com"))
        XCTAssertFalse(Dusk.leftAlone("example.org"))
        XCTAssertFalse(Dusk.leftAlone("google.com"))

        // Never measured, never darkened, not even as a private tab's page
        // seen light.
        XCTAssertFalse(Dusk.shared.unsure("docs.google.com"))
        XCTAssertFalse(Dusk.shared.wanted("docs.google.com"))
        XCTAssertNil(Dusk.shared.script(for: "docs.google.com"))
        XCTAssertNil(Dusk.shared.script(for: "docs.google.com", light: true))

        // Any other site is still looked at, and darkened once seen light.
        XCTAssertTrue(Dusk.shared.unsure("example.org"))
        XCTAssertNotNil(Dusk.shared.script(for: "example.org", light: true))
    }

    func testShiftCommandDStillDarkensThem() throws {
        _ = NSApplication.shared
        try XCTSkipUnless(Dusk.frameIsDark, "needs a dark frame")
        Dusk.shared.choose(true, for: "docs.google.com", native: nil)
        XCTAssertTrue(Dusk.shared.wanted("docs.google.com"), "⇧⌘D darkens the editors when asked")
        XCTAssertNotNil(Dusk.shared.script(for: "docs.google.com"))
        Dusk.shared.choose(false, for: "docs.google.com", native: nil)
        XCTAssertFalse(Dusk.shared.wanted("docs.google.com"), "and lets them go again")
        XCTAssertNil(Dusk.shared.sites["docs.google.com"], "back to what is built in, nothing kept")
    }
}
