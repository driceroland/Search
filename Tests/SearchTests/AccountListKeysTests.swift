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
        XCTAssertEqual(list.rows.othersFrom, 2, "the rest of the site's under a line")
    }

    func testOfferedPasskeysLeadAndReplaceOnlyTheirOwnPasswords() {
        var list = list(on: UUID())
        let ann = Passkeys.Offered(id: Data([1]), name: "ann", provider: "Test")
        let cat = Passkeys.Offered(id: Data([2]), name: "cat", provider: "Test")
        let dan = AppleLogin(user: "dan", sites: [list.host])
        let other = AppleLogin(user: "ann", sites: ["admin.example.com"])
        list.appleHost = list.host
        list.appleOpen = true
        list.passkeys = [cat, ann]
        // Apple Passwords can answer after the list has appeared.
        XCTAssertEqual(list.choices, [.passkey(cat), .passkey(ann), .login(list.logins[1]), .openApp])
        XCTAssertEqual(list.rows.othersFrom, 2)
        let apple = AppleLogin(user: "cat", sites: [list.host])
        list.apple = [apple, dan, other]
        XCTAssertEqual(list.choices, [.passkey(cat), .passkey(ann), .apple(dan),
                                      .login(list.logins[1]), .apple(other), .openApp])
        XCTAssertEqual(list.rows.othersFrom, 3)
        list.passkeys = []
        XCTAssertEqual(list.choices, [.login(list.logins[0]), .apple(apple), .apple(dan),
                                      .login(list.logins[1]), .apple(other), .openApp])
    }

    func testAPasskeyArrivingUnderTheHighlightNeverChangesWhatReturnPicks() throws {
        let browser = browser()
        defer { browser.closeAll() }
        let tab = UUID()
        browser.activeID = tab
        browser.testSuggest(list(on: tab))
        XCTAssertTrue(browser.moveChoice(by: 1))
        var up = try XCTUnwrap(browser.suggesting)
        up.passkeys = [Passkeys.Offered(id: Data([1]), name: "ann", provider: nil)]
        browser.testSuggest(up)
        XCTAssertNil(browser.suggesting?.lit, "the selected password is no longer a row")
        XCTAssertFalse(browser.takeLitChoice())
        XCTAssertTrue(browser.moveChoice(by: 1))
        XCTAssertTrue(browser.moveChoice(by: 1))
        XCTAssertEqual(browser.suggesting?.choices[1], .login(up.logins[1]))
        XCTAssertEqual(browser.suggesting?.lit, 1)
    }

    func testPasskeyLabelsNeverHideAnUnrelatedPassword() {
        let host = "example.com"
        let prefix = String(repeating: "x", count: 200)
        let logins = ["Passkey", "", prefix, "Ann"].map { Kept(host: host, user: $0) }
        let keys = ["", prefix + "y", "ann"].enumerated().map {
            Passkeys.Offered(id: Data([UInt8($0.offset)]), name: $0.element, provider: nil)
        }
        let list = Browser.Suggesting(tab: UUID(), spot: .zero, logins: logins,
                                      passkeys: keys, host: host, clear: false)
        XCTAssertEqual(keys.map(\.label), ["Passkey", prefix, "ann"])
        XCTAssertEqual(list.choices, keys.map(Browser.Suggesting.Choice.passkey) + logins.map(Browser.Suggesting.Choice.login))
        XCTAssertNil(list.rows.othersFrom)
    }

    /// Paired, "Open Passwords App" comes after every account and code,
    /// as in Apple's extension.
    func testOpenPasswordsAppAtTheFoot() {
        var list = list(on: UUID())
        list.apple = [AppleLogin(user: "cat", sites: ["example.com"])]
        list.appleHost = "mail.example.com"
        list.appleOpen = true
        XCTAssertEqual(list.choices.last, .openApp)
        XCTAssertEqual(list.choices.count, 4)
        var alone = Browser.Suggesting(tab: UUID(), spot: .zero, logins: [], host: "auth.example.com", clear: false,
                                       appleHost: "auth.example.com", appleOpen: true)
        alone.shown = Date().addingTimeInterval(-1)
        XCTAssertEqual(alone.choices, [.openApp], "a site with nothing kept still gets the row")
    }

    /// Return on it, or a click: the list goes and the helper is asked to
    /// bring up the app on the page's host.
    func testReturnOnOpenPasswordsApp() {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.applePasswordsOffer = ApplePasswordsOffer(store: store)
        let link = OpenRecorder()
        browser.applePasswords = ApplePasswords(makeLink: { link })
        let tab = UUID()
        browser.activeID = tab
        var up = Browser.Suggesting(tab: tab, spot: CGRect(x: 40, y: 120, width: 280, height: 30), logins: [],
                                    host: "auth.example.com", clear: false, appleHost: "auth.example.com", appleOpen: true)
        up.shown = Date()
        browser.testSuggest(up)
        XCTAssertTrue(browser.moveChoice(by: 1))
        XCTAssertTrue(browser.takeLitChoice())
        XCTAssertNil(browser.suggesting)
        XCTAssertTrue(link.opened.isEmpty, "not paired: Search brings the app up itself, not in a test run")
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

    // What is typed in the name box narrows the rows, Search's own accounts
    // and Apple Passwords' alike: it used to be ignored, so every account
    // stayed under the box however much was typed.

    func testTypingNarrowsTheRows() {
        var list = list(on: UUID(), offer: true)
        list.apple = [AppleLogin(user: "Cat@example.com", sites: ["mail.example.com"]),
                      AppleLogin(user: "dan", sites: ["example.com"])]
        list.appleHost = "mail.example.com"
        XCTAssertEqual(list.choices.count, 5, "nothing typed: every account")
        list.typed = "b"
        XCTAssertEqual(list.choices, [.login(Kept(host: "example.com", user: "bob")), .offer])
        list.typed = "cat@"
        XCTAssertEqual(list.choices, [.apple(AppleLogin(user: "Cat@example.com", sites: ["mail.example.com"])), .offer],
                       "whatever the case")
        list.typed = "at"
        XCTAssertEqual(list.choices, [.apple(AppleLogin(user: "Cat@example.com", sites: ["mail.example.com"])), .offer],
                       "anywhere in the name")
        list.typed = "  "
        XCTAssertEqual(list.choices.count, 5, "spaces alone narrow nothing")
    }

    func testAccentsAndCaseAreIgnored() {
        typealias S = Browser.Suggesting
        XCTAssertTrue(S.narrows("Émile", to: "em"))
        XCTAssertTrue(S.narrows("emile", to: "ÉM"))
        XCTAssertFalse(S.narrows("bob", to: "bobby"))
        XCTAssertTrue(S.narrows("", to: ""))
        XCTAssertFalse(S.narrows("", to: "a"), "a row without a name goes once something is typed")
    }

    func testANameIsFoundByAnyPartOfIt() {
        typealias S = Browser.Suggesting
        let user = "sam.admin@northwind.example"
        for typed in ["sam", "admin", "north", "NORTH", "wind", "@north", ".admin", user] {
            XCTAssertTrue(S.narrows(user, to: typed), typed)
        }
        for typed in ["norte", "admin.north", "sam@"] {
            XCTAssertFalse(S.narrows(user, to: typed), typed)
        }
        XCTAssertTrue(S.narrows("rené@école.example", to: "eco"), "accents aside further in too")
        XCTAssertTrue(S.leads(user, with: "SAM"))
        XCTAssertFalse(S.leads(user, with: "admin"))
        XCTAssertTrue(S.leads(user, with: ""), "nothing typed: every name, so the order stays")
    }

    func testNamesThatStartWithItComeFirst() {
        let ownAdmin = Kept(host: "mail.example.com", user: "sam.admin@northwind.example")
        let ownNorth = Kept(host: "mail.example.com", user: "north@example.org")
        let siteWind = Kept(host: "example.com", user: "kim@northwind.example")
        let siteNorth = Kept(host: "example.com", user: "northern@example.org")
        let appleNorth = AppleLogin(user: "Nora.north@example.org", sites: ["mail.example.com"])
        let appleLead = AppleLogin(user: "Northy", sites: ["mail.example.com"])
        var list = Browser.Suggesting(
            tab: UUID(), spot: CGRect(x: 40, y: 120, width: 280, height: 30),
            logins: [ownAdmin, ownNorth, siteWind, siteNorth], host: "mail.example.com", clear: false)
        list.apple = [appleNorth, appleLead]
        list.appleHost = "mail.example.com"
        XCTAssertEqual(list.choices, [.login(ownAdmin), .login(ownNorth), .apple(appleNorth), .apple(appleLead),
                                      .login(siteWind), .login(siteNorth)], "nothing typed: the order as it was")
        list.typed = "north"
        XCTAssertEqual(list.choices, [.login(ownNorth), .apple(appleLead), .login(ownAdmin), .apple(appleNorth),
                                      .login(siteNorth), .login(siteWind)],
                       "the start first, this host's own still above the rest of the site's")
        XCTAssertEqual(list.rows.othersFrom, 4)
    }

    func testNoRowLeftHidesTheListUntilALetterGoes() {
        let browser = browser()
        defer { browser.closeAll() }
        let tab = UUID()
        browser.activeID = tab
        var up = list(on: tab)
        up.typed = "zed"
        browser.testSuggest(up)
        XCTAssertNotNil(browser.suggesting, "kept, so a letter taken away brings it back")
        XCTAssertNil(browser.suggestionShown, "but not drawn")
        XCTAssertFalse(browser.moveChoice(by: 1), "↓ is the page's with nothing drawn")
        up.typed = ""
        browser.testSuggest(up)
        XCTAssertNotNil(browser.suggestionShown)
    }

    func testTheLightStaysOnItsRowAsTheListNarrows() {
        let browser = browser()
        defer { browser.closeAll() }
        let tab = UUID()
        browser.activeID = tab
        browser.testSuggest(list(on: tab))
        _ = browser.moveChoice(by: 1)
        _ = browser.moveChoice(by: 1)
        XCTAssertEqual(browser.suggesting?.lit, 1, "bob")
        var narrowed = try! XCTUnwrap(browser.suggesting)
        narrowed.typed = "bo"
        browser.testSuggest(narrowed)
        XCTAssertEqual(browser.suggesting?.lit, 0, "still bob, now the first row")
        var gone = try! XCTUnwrap(browser.suggesting)
        gone.typed = "a"
        browser.testSuggest(gone)
        XCTAssertNil(browser.suggesting?.lit, "the lit row narrowed away: nothing lit, Return is the page's")
    }
}

/// Hears what is sent and answers nothing: enough to see "Open Passwords
/// App" go, or not.
private final class OpenRecorder: AppleLink {
    var onMessage: (([String: Any]) -> Void)?
    var onEnd: (() -> Void)?
    private(set) var opened: [[String: Any]] = []
    func start() throws {}
    func send(_ message: [String: Any]) throws {
        if message["cmd"] as? Int == AppleCommand.openApp.rawValue { opened.append(message) }
    }
    func stop() {}
}
