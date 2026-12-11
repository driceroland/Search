import AppKit
import XCTest
@testable import Search

/// The accounts under a sign-in box from the keyboard: ↓ and ↑ light a row,
/// Return takes it as a click would. Until a row is lit, Return and ↑ stay the
/// page's.
@MainActor
final class AccountListKeysTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private var suite = ""
    private var store: UserDefaults!

    override func setUp() {
        _ = NSApplication.shared
        suite = "bld-account-keys-store-\(getpid())"
        store = UserDefaults(suiteName: suite)
    }

    override func tearDown() { store.removePersistentDomain(forName: suite) }

    private func browser() -> Browser {
        let browser = Browser(record: WindowRecord())
        browser.applePasswordsOffer = ApplePasswordsOffer(store: store)
        let link = StandInLink()
        browser.applePasswords = ApplePasswords(makeLink: { link })
        browser.applePasswords.standIn = link
        return browser
    }

    private func list(on tab: UUID, offer: Bool = false) -> Browser.Suggesting {
        var list = Browser.Suggesting(
            tab: tab, spot: CGRect(x: 40, y: 120, width: 280, height: 30),
            logins: [Kept(host: "mail.example.com", user: "ann"), Kept(host: "example.com", user: "bob")],
            host: "mail.example.com", clear: false, appleOffer: offer ? "example.com" : nil)
        list.shown = Date().addingTimeInterval(-1)
        return list
    }

    func testTheRowsInTheOrderTheyAreDrawn() {
        var list = list(on: UUID(), offer: true)
        list.apple = [AppleLogin(user: "cat", sites: ["mail.example.com"]), AppleLogin(user: "dan", sites: ["example.com"])]
        list.appleHost = "mail.example.com"
        XCTAssertEqual(list.choices, [
            .login(Kept(host: "mail.example.com", user: "ann")),
            .apple(AppleLogin(user: "cat", sites: ["mail.example.com"])),
            .login(Kept(host: "example.com", user: "bob")),
            .apple(AppleLogin(user: "dan", sites: ["example.com"])),
            .offer,
        ])
        XCTAssertEqual(list.othersFrom, 2, "the rest of the site's under a line")
    }

    func testTheRowsNarrowToWhatIsTyped() {
        // Google's sign-in with part of an address typed in its box: the list
        // went on offering every account kept for the site.
        var list = Browser.Suggesting(
            tab: UUID(), spot: CGRect(x: 40, y: 120, width: 280, height: 30),
            logins: [Kept(host: "accounts.google.com", user: "anamaria@example.com"),
                     Kept(host: "accounts.google.com", user: "Mariana.k@example.com")],
            passkeys: [Passkeys.Offered(id: Data([1]), name: "pixel.box@example.com", provider: "Apple Passwords"),
                       Passkeys.Offered(id: Data([2]), name: "venus.w@example.com", provider: "Apple Passwords")],
            host: "accounts.google.com", clear: false)
        list.apple = [AppleLogin(user: "dora.k@example.com", sites: ["accounts.google.com"])]
        list.appleHost = "accounts.google.com"
        let every = list.choices
        XCTAssertEqual(every.count, 5)

        list.typed = "dora"
        XCTAssertEqual(list.choices, [.apple(AppleLogin(user: "dora.k@example.com", sites: ["accounts.google.com"]))])
        list.typed = "MARI"
        XCTAssertEqual(list.choices, [.login(Kept(host: "accounts.google.com", user: "Mariana.k@example.com")),
                                      .login(Kept(host: "accounts.google.com", user: "anamaria@example.com"))],
                       "any case, anywhere in the name; those starting with it first")
        list.typed = "venus"
        XCTAssertEqual(list.choices, [.passkey(Passkeys.Offered(id: Data([2]), name: "venus.w@example.com",
                                                                provider: "Apple Passwords"))])
        list.typed = "nobody@"
        XCTAssertEqual(list.choices, [], "nothing like it: no rows")
        list.typed = ""
        XCTAssertEqual(list.choices, every, "the box emptied: every account again")
    }

    func testNothingLikeWhatIsTypedTakesTheListDown() throws {
        let browser = browser()
        defer { browser.closeAll() }
        let tab = UUID()
        browser.activeID = tab
        var up = list(on: tab)
        up.typed = "b"
        browser.testSuggest(up)
        XCTAssertTrue(browser.moveChoice(by: 1))
        XCTAssertEqual(browser.listUp?.choices, [.login(Kept(host: "example.com", user: "bob"))])
        var wider = try XCTUnwrap(browser.suggesting)
        wider.typed = ""
        browser.testSuggest(wider)
        XCTAssertEqual(browser.suggesting?.lit, 1, "the box emptied: the light stays on bob, now second")
        up.typed = "zed"
        browser.testSuggest(up)
        XCTAssertNil(browser.listUp, "nothing like it: no list drawn")
        XCTAssertFalse(browser.moveChoice(by: 1), "↓ is the page's again")
        XCTAssertFalse(browser.takeLitChoice(), "Return is the page's again")
    }

    func testArrowsMoveTheLight() {
        let browser = browser()
        defer { browser.closeAll() }
        let tab = UUID()
        browser.activeID = tab
        browser.testSuggest(list(on: tab, offer: true))
        XCTAssertFalse(browser.moveChoice(by: -1), "↑ with nothing lit is the page's")
        XCTAssertFalse(browser.takeLitChoice(), "Return with nothing lit is the page's")
        XCTAssertTrue(browser.moveChoice(by: 1))
        XCTAssertEqual(browser.suggesting?.lit, 0)
        XCTAssertTrue(browser.moveChoice(by: 1))
        XCTAssertTrue(browser.moveChoice(by: 1))
        XCTAssertTrue(browser.moveChoice(by: 1))
        XCTAssertEqual(browser.suggesting?.lit, 2, "↓ on the last stays there")
        XCTAssertTrue(browser.moveChoice(by: -1))
        XCTAssertTrue(browser.moveChoice(by: -1))
        XCTAssertEqual(browser.suggesting?.lit, 0)
        XCTAssertTrue(browser.moveChoice(by: -1), "↑ from the first is the list's: back to the box")
        XCTAssertNil(browser.suggesting?.lit)
    }

    func testOnlyTheTabInFront() {
        let browser = browser()
        defer { browser.closeAll() }
        browser.activeID = UUID()
        browser.testSuggest(list(on: UUID()))
        XCTAssertFalse(browser.moveChoice(by: 1))
        XCTAssertNil(browser.suggesting?.lit)
    }

    func testReturnTakesTheRowLit() async throws {
        let browser = browser()
        defer { browser.closeAll(); browser.prefs.applePasswords = false }
        browser.prefs.applePasswords = false
        let tab = UUID()
        browser.activeID = tab
        var up = list(on: tab, offer: true)
        // Just up: a click would be refused, a row come to with the arrows isn't.
        up.shown = Date()
        browser.testSuggest(up)
        for _ in 0..<3 { _ = browser.moveChoice(by: 1) }
        XCTAssertEqual(browser.suggesting?.choices[browser.suggesting?.lit ?? 0], .offer)
        XCTAssertTrue(browser.takeLitChoice())
        XCTAssertNil(browser.suggesting)
        XCTAssertTrue(browser.prefs.applePasswords, "as a click on the offer")
        XCTAssertEqual(browser.applePairing?.tab, tab)
        browser.endApplePairing(paired: false)
    }

    func testTheLightStaysOnItsRowAsRowsJoin() {
        let browser = browser()
        defer { browser.closeAll() }
        let tab = UUID()
        browser.activeID = tab
        browser.testSuggest(list(on: tab))
        _ = browser.moveChoice(by: 1)
        _ = browser.moveChoice(by: 1)
        XCTAssertEqual(browser.suggesting?.lit, 1)
        // Apple Passwords answers: one of this host's own, above bob's.
        var joined = try! XCTUnwrap(browser.suggesting)
        joined.apple = [AppleLogin(user: "cat", sites: ["mail.example.com"])]
        joined.appleHost = "mail.example.com"
        browser.testSuggest(joined)
        XCTAssertEqual(browser.suggesting?.lit, 2)
        XCTAssertEqual(browser.suggesting?.choices[2], .login(Kept(host: "example.com", user: "bob")))
    }
}
