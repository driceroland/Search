import AppKit
import Foundation
import LocalAuthentication
import WebKit
import XCTest
@testable import Search

/// Saved cards and addresses (#2013, idea 487): the number's checks, where a
/// card may be offered, Touch ID's minute, the test run's shelf, and the
/// form script's card boxes. Made-up test numbers only (the card networks'
/// published test numbers), no keychain, no window, no network.
@MainActor
final class SavedCardsTests: XCTestCase {
    private var holding: [NSObject] = []

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        Ask.testing = nil
        CardProof.forget()
    }

    override func tearDown() async throws {
        holding = []
        Ask.testing = nil
        CardProof.forget()
        try await super.tearDown()
    }

    // MARK: - the number

    func testLuhnAndBrands() {
        let known: [(String, CardBrand)] = [
            ("4242424242424242", .visa), ("4000056655665556", .visa), ("5555555555554444", .mastercard),
            ("2223003122003222", .mastercard), ("378282246310005", .amex), ("6011111111111117", .discover),
            ("3566002020360505", .jcb), ("30569309025904", .diners), ("6200000000000005", .unionpay),
        ]
        for (number, brand) in known {
            XCTAssertTrue(CardNumber.luhn(number), number)
            XCTAssertEqual(CardNumber.brand(number), brand, number)
            XCTAssertTrue(CardNumber.valid(number), number)
        }
        XCTAssertFalse(CardNumber.luhn("4242424242424241"), "one digit off")
        XCTAssertFalse(CardNumber.valid("37828224631000"), "an Amex number one digit short")
        XCTAssertFalse(CardNumber.luhn("0000"), "too short")
        XCTAssertFalse(CardNumber.luhn("42424242424242424242"), "too long")
    }

    func testCleaningWhatWasTyped() {
        XCTAssertEqual(CardNumber.clean("4242 4242 4242 4242"), "4242424242424242")
        XCTAssertEqual(CardNumber.clean("4242-4242-4242-4242"), "4242424242424242")
        XCTAssertNil(CardNumber.clean("4242 4242 4242 424a"), "a letter is no card")
        XCTAssertNil(CardNumber.clean("4242"), "too few digits")
        XCTAssertNil(CardNumber.clean(""))
        XCTAssertEqual(CardNumber.masked("4242"), "•••• 4242")
    }

    func testExpiryAsWritten() {
        let august29 = CardExpiry(month: 8, year: 2029)
        for text in ["08/29", "8/2029", "08 / 29", "0829", "082029", "2029-08", "8/29"] {
            XCTAssertEqual(CardExpiry.parse(text), august29, text)
        }
        XCTAssertNil(CardExpiry.parse("13/29"), "no thirteenth month")
        XCTAssertNil(CardExpiry.parse("08/2"))
        XCTAssertNil(CardExpiry.parse("soon"))
        XCTAssertEqual(august29?.short, "08/29")
        let june2026 = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 6, day: 30))!
        XCTAssertFalse(CardExpiry(month: 6, year: 2026)!.expired(at: june2026), "good through its month's last day")
        XCTAssertTrue(CardExpiry(month: 5, year: 2026)!.expired(at: june2026))
    }

    /// The number never prints, and a fill hands over only the kinds asked
    /// for, never a security code.
    func testASecretPrintsAsNothingAndGivesOnlyWhatIsAsked() {
        let secret = CardSecret(number: "4242424242424242", holder: "Ada King Lovelace", expiry: CardExpiry(month: 8, year: 2029)!)
        XCTAssertFalse("\(secret)".contains("4242"))
        XCTAssertFalse(String(reflecting: secret).contains("4242"))
        XCTAssertEqual(secret.fields(for: ["cc-number"]), ["cc-number": "4242424242424242"])
        XCTAssertEqual(secret.fields(for: ["cc-exp"]), ["cc-exp-month": "08", "cc-exp-year": "2029"])
        let all = secret.fields(for: ["cc-number", "cc-name", "cc-given-name", "cc-family-name", "cc-exp", "cc-csc"])
        XCTAssertEqual(all["cc-given-name"], "Ada King")
        XCTAssertEqual(all["cc-family-name"], "Lovelace")
        XCTAssertNil(all["cc-csc"], "never a security code")
    }

    // MARK: - the test run's shelf

    func testTheShelfHandsASecretOnlyWithAProvenContext() {
        let shelf = MemoryShelf()
        let secret = CardSecret(number: "5555555555554444", holder: "A", expiry: CardExpiry(month: 1, year: 2030)!)
        XCTAssertNil(try? shelf.keep(CardSecret(number: "5555555555554440", holder: "", expiry: secret.expiry), nickname: "", replacing: nil),
                     "a number failing Luhn isn't kept")
        let card = try? XCTUnwrap(try? shelf.keep(secret, nickname: "Work", replacing: nil))
        XCTAssertEqual(card?.title, "Mastercard •••• 4444")
        XCTAssertEqual(card?.detail, "Work · Expires 01/30")
        XCTAssertNil(shelf.secret(of: card?.id ?? "", context: nil), "no context, no number")
        XCTAssertEqual(shelf.secret(of: card?.id ?? "", context: LAContext()), secret)
        // Edited: kept under a new id, the old one gone.
        let edited = try? shelf.keep(CardSecret(number: secret.number, holder: "B", expiry: secret.expiry), nickname: "", replacing: card?.id)
        XCTAssertEqual(shelf.cards().map(\.id), [edited?.id].compactMap { $0 })
        XCTAssertTrue(shelf.remove(card: edited?.id ?? ""))
        XCTAssertTrue(shelf.cards().isEmpty)
    }

    // MARK: - the keychain's shelf, over a stand-in for the keychain

    /// A keychain in memory, answering as told: never the real one.
    private final class FakeKeychain {
        var items: [[String: Any]] = []
        var addAnswers = errSecSuccess, listAnswers = errSecSuccess
        var loses = false, garbles = false
        var listings: [[String: Any]] = []

        var calls: KeychainCalls {
            KeychainCalls(add: { [self] item in
                guard addAnswers == errSecSuccess else { return addAnswers }
                var item = item as! [String: Any]
                if garbles { item[kSecAttrGeneric as String] = Data("?".utf8) }
                if !loses { items.append(item) }
                return errSecSuccess
            }, copy: { [self] query, out in
                let query = query as! [String: Any]
                listings.append(query)
                let found = items.filter { matches($0, query) }
                guard listAnswers == errSecSuccess else { return listAnswers }
                guard !found.isEmpty else { return errSecItemNotFound }
                if query[kSecReturnAttributes as String] as? Bool == true {
                    out.pointee = found.map { $0.filter { $0.key != kSecValueData as String } } as CFArray
                } else {
                    let data = found.compactMap { $0[kSecValueData as String] as? Data }
                    out.pointee = query[kSecMatchLimit as String] as! CFString == kSecMatchLimitOne ? data[0] as CFData : data as CFArray
                }
                return errSecSuccess
            }, update: { [self] query, _ in
                items.contains { matches($0, query as! [String: Any]) } ? errSecSuccess : errSecItemNotFound
            }, delete: { [self] query in
                let before = items.count
                items.removeAll { matches($0, query as! [String: Any]) }
                return items.count < before ? errSecSuccess : errSecItemNotFound
            })
        }

        private func matches(_ item: [String: Any], _ query: [String: Any]) -> Bool {
            [kSecAttrService, kSecAttrAccount].allSatisfy { key in
                guard let asked = query[key as String] as? String else { return true }
                return item[key as String] as? String == asked
            }
        }
    }

    private let made = CardSecret(number: "5555555555554444", holder: "A", expiry: CardExpiry(month: 1, year: 2030)!)

    func testACardKeptIsListedAndOnlyBehindTheOwnerCheck() throws {
        let keychain = FakeKeychain(), shelf = KeychainShelf(keychain: keychain.calls)
        let card = try shelf.keep(made, nickname: "Work", replacing: nil)
        XCTAssertEqual(shelf.cards(), [card])
        XCTAssertNotNil(keychain.items[0][kSecAttrAccessControl as String])
        XCTAssertEqual(keychain.items[0][kSecAttrSynchronizable as String] as? Bool, false)
        // Read back without its number, and without a question to anyone.
        let back = try XCTUnwrap(keychain.listings.first)
        XCTAssertNil(back[kSecReturnData as String])
        XCTAssertEqual((back[kSecUseAuthenticationContext as String] as? LAContext)?.interactionNotAllowed, true)
        let edited = try shelf.keep(made, nickname: "Home", replacing: card.id)
        XCTAssertEqual(shelf.cards(), [edited])
    }

    /// Nothing fails in silence (#2948): each way a card isn't kept is an
    /// error with its words and the keychain's own number.
    func testEveryRefusalIsSaid() {
        func trouble(_ change: (FakeKeychain) -> Void) -> (CardTrouble?, FakeKeychain) {
            let keychain = FakeKeychain()
            change(keychain)
            do {
                try KeychainShelf(keychain: keychain.calls).keep(made, nickname: "", replacing: nil)
                return (nil, keychain)
            } catch { return (error as? CardTrouble, keychain) }
        }
        for status in [errSecMissingEntitlement, errSecInteractionNotAllowed, errSecAuthFailed, errSecNotAvailable, errSecParam] {
            let (why, _) = trouble { $0.addAnswers = status }
            XCTAssertEqual(why, .keychain(status))
            XCTAssertTrue(why?.words.contains("\(status)") == true, why?.words ?? "")
            XCTAssertFalse(why?.words.contains("4444") == true)
        }
        // Taken, but the keychain can't be read just then: the card stays,
        // and nobody is told that nothing was saved.
        let (unread, left) = trouble { $0.listAnswers = errSecInteractionNotAllowed }
        XCTAssertEqual(unread, .unread(errSecInteractionNotAllowed))
        XCTAssertFalse(unread?.words.contains("Nothing was saved") == true)
        XCTAssertEqual(left.items.count, 1)
        left.listAnswers = errSecSuccess
        XCTAssertEqual(KeychainShelf(keychain: left.calls).cards().map(\.last4), ["4444"])
        // Taken, and read, but not there as a card: taken out again, so no
        // number stays behind with nothing to show for it.
        let (unlisted, none) = trouble { $0.garbles = true }
        XCTAssertEqual(unlisted, .unlisted(errSecSuccess))
        XCTAssertTrue(none.items.isEmpty)
        XCTAssertEqual(trouble { $0.loses = true }.0, .unlisted(errSecItemNotFound))

        let refusing = FakeKeychain()
        refusing.addAnswers = errSecMissingEntitlement
        XCTAssertThrowsError(try KeychainShelf(keychain: refusing.calls).keep(SavedAddress(city: "Paris")))
        XCTAssertThrowsError(try KeychainShelf(keychain: refusing.calls).keep(SavedAddress()))
        let bad = CardSecret(number: "5555555555554440", holder: "", expiry: made.expiry)
        XCTAssertThrowsError(try KeychainShelf(keychain: FakeKeychain().calls).keep(bad, nickname: "", replacing: nil)) {
            XCTAssertEqual($0 as? CardTrouble, .notValid)
        }
    }

    /// An edit the keychain refuses leaves the card that was there.
    func testARefusedEditKeepsTheOldCard() throws {
        let keychain = FakeKeychain(), shelf = KeychainShelf(keychain: keychain.calls)
        let card = try shelf.keep(made, nickname: "", replacing: nil)
        keychain.addAnswers = errSecAuthFailed
        XCTAssertThrowsError(try shelf.keep(made, nickname: "New", replacing: card.id))
        XCTAssertEqual(shelf.cards(), [card])
        // Nor does one that can't be read back just then.
        keychain.addAnswers = errSecSuccess
        keychain.listAnswers = errSecInteractionNotAllowed
        XCTAssertThrowsError(try shelf.keep(made, nickname: "New", replacing: card.id))
        keychain.listAnswers = errSecSuccess
        XCTAssertTrue(shelf.cards().contains(card))
    }

    func testNumbersAndExpiriesAsTyped() {
        XCTAssertEqual(CardNumber.clean("5555\u{a0}5555\u{202f}5555 4444"), "5555555555554444")
        XCTAssertNil(CardNumber.clean("5555 5555\n5555 4444"))
        XCTAssertNil(CardNumber.clean("5555.5555.5555.4444"))
        let newYear = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12))!
        XCTAssertEqual(CardExpiry.parse("01/27"), CardExpiry(month: 1, year: 2027))
        XCTAssertFalse(CardExpiry.parse("01/27")!.expired(at: newYear))
        XCTAssertTrue(CardExpiry.parse("12/26")!.expired(at: newYear))
        XCTAssertEqual(CardExpiry.parse("1/31"), CardExpiry(month: 1, year: 2031))
    }

    func testSavedAddressesMakeRowsLikeTheContactsCard() {
        let place = SavedAddress(name: "Ada Lovelace", street: "12 St James's Square\nFlat 3", city: "London",
                                 postalCode: "SW1Y 4JH", country: "GB", email: "ada@example.test")
        XCTAssertEqual(place.fields["address-line1"], "12 St James's Square")
        XCTAssertEqual(place.fields["address-line2"], "Flat 3")
        XCTAssertEqual(place.fields["given-name"], "Ada")
        XCTAssertFalse(place.fields["country-name"]?.isEmpty ?? true)
        let rows = SavedAddress.offers([place], for: "postal-code")
        XCTAssertEqual(rows.first?.title, "SW1Y 4JH")
        XCTAssertTrue(rows.first?.id.hasPrefix("saved-") == true)
        XCTAssertTrue(SavedAddress.offers([place], for: "tel").isEmpty, "no phone, no row under a phone box")
        XCTAssertTrue(SavedAddress().isEmpty)
    }

    // MARK: - where a card may go

    private func offers(_ page: String, privateTab: Bool = false, agent: Bool = false, frame: String? = nil,
                        extra: Set<String> = []) -> Bool {
        let gate = frame.flatMap(URL.init(string:)).map {
            CardGate.Frame(scheme: $0.scheme ?? "", host: $0.host() ?? "", port: $0.port ?? 0)
        }
        return CardGate.offers(page: URL(string: page), privateTab: privateTab, agent: agent, frame: gate, extra: extra,
                               site: { Vault.registrable($0) })
    }

    func testWhereCardsAreOffered() {
        XCTAssertTrue(offers("https://shop.example.com/checkout"))
        XCTAssertFalse(offers("https://shop.example.com/checkout", privateTab: true), "never in a private tab")
        XCTAssertFalse(offers("https://shop.example.com/checkout", agent: true), "never in an agent's tab")
        XCTAssertFalse(offers("http://shop.example.com/checkout"), "never over plain http")
        XCTAssertTrue(offers("http://127.0.0.1:8840/checkout"), "a test run's loopback shop")
        XCTAssertFalse(CardGate.secure(scheme: "http", host: "127.0.0.1", testing: false), "never in a release")
        XCTAssertFalse(CardGate.secure(scheme: "http", host: "shop.localhost", testing: false))
        XCTAssertTrue(CardGate.secure(scheme: "https", host: "shop.example.com", testing: false))
        XCTAssertTrue(offers("http://shop.localhost:8840/"))
        XCTAssertFalse(offers("file:///Users/me/checkout.html"))
        XCTAssertFalse(offers("webkit-extension://abc/popup.html"))
    }

    func testWhichFramesMayTakeACard() {
        let shop = "https://shop.example.com/checkout"
        XCTAssertTrue(offers(shop, frame: "https://shop.example.com/pay"), "the page's own origin")
        XCTAssertTrue(offers(shop, frame: "https://pay.example.com/"), "a frame of the same site")
        XCTAssertTrue(offers(shop, frame: "https://js.stripe.com/v3/elements-inner-card.html"), "Stripe's frame")
        XCTAssertTrue(offers(shop, frame: "https://assets.braintreegateway.com/web/hosted-fields"), "Braintree's")
        XCTAssertFalse(offers(shop, frame: "https://ads.example.net/"), "any other site's frame: never")
        XCTAssertFalse(offers(shop, frame: "https://js.stripe.com.evil.test/"), "a look-alike host")
        XCTAssertFalse(offers(shop, frame: "https://notstripe.com/"), "a look-alike name")
        XCTAssertTrue(offers(shop, frame: "https://checkoutshopper-live.adyen.com/checkoutshopper/securedfields/"), "Adyen's")
        XCTAssertTrue(offers(shop, frame: "https://checkoutshopper-live-us.adyen.com/"), "Adyen's regional host")
        for host in ["https://paypal.com/", "https://checkout.com/", "https://chargebee.com/", "https://recurly.com/",
                     "https://braintreegateway.com/", "https://evil.adyen.com/", "https://checkoutshopper-live.adyen.com.evil.test/",
                     "https://stripe.com/", "https://www.paypal.com.evil.test/"] {
            XCTAssertFalse(offers(shop, frame: host), "not a payment frame's own host: \(host)")
        }
        XCTAssertFalse(offers(shop, frame: "http://js.stripe.com/"), "a plain http frame in an https page")
        XCTAssertFalse(offers(shop, privateTab: true, frame: "https://js.stripe.com/"), "a private tab's frame neither")
        XCTAssertFalse(offers("http://127.0.0.1:8840/", frame: "http://localhost:8841/"), "another loopback origin isn't a payment service")
        XCTAssertTrue(offers("http://127.0.0.1:8840/", frame: "http://localhost:8841/", extra: ["http://localhost:8841"]),
                      "unless a test run names it one")
    }

    // MARK: - Touch ID's minute

    func testEveryFillAsksAndAYesHoldsAMinuteForItsSite() {
        var got: LAContext?
        CardProof.ask("example.com", reason: "test") { got = $0 }
        XCTAssertNil(got, "a test run with no answer set is a no")
        Ask.testing = false
        CardProof.ask("example.com", reason: "test") { got = $0 }
        XCTAssertNil(got, "a cancel fills nothing")
        Ask.testing = true
        CardProof.ask("example.com", reason: "test") { got = $0 }
        XCTAssertNotNil(got)
        Ask.testing = false
        var again: LAContext?
        CardProof.ask("example.com", reason: "test") { again = $0 }
        XCTAssertTrue(again === got, "the minute holds for the same site")
        var other: LAContext?
        CardProof.ask("example.org", reason: "test") { other = $0 }
        XCTAssertNil(other, "another site is asked again")
        CardProof.age(61)
        var late: LAContext?
        CardProof.ask("example.com", reason: "test") { late = $0 }
        XCTAssertNil(late, "past the minute: asked again")
    }

    // MARK: - the page's card boxes

    private static let checkout = """
    <form id="pay">
      <input id="number" autocomplete="cc-number" inputmode="numeric">
      <input id="exp" autocomplete="cc-exp" placeholder="MM / YY" maxlength="7">
      <input id="csc" autocomplete="cc-csc">
      <input id="holder" autocomplete="cc-name">
      <input id="trap" autocomplete="cc-number" style="opacity:0">
      <button>Pay</button>
    </form>
    <form id="ship">
      <input id="street" autocomplete="shipping address-line1">
    </form>
    """

    func testBoxesThePageMarksAreOfferedCards() async throws {
        let web = try await page(Self.checkout)
        for (id, kind) in [("number", "cc-number"), ("exp", "cc-exp"), ("holder", "cc-name")] {
            let got = try await call(web, "return window.__officeForms.cardVerdict(document.getElementById('\(id)'));") as? String
            XCTAssertEqual(got, kind, "#\(id)")
        }
        let csc = try await call(web, "return window.__officeForms.cardVerdict(document.getElementById('csc'));")
        XCTAssertNil(csc, "nothing hangs from the security code's box")
        let trap = try await call(web, "return window.__officeForms.cardVerdict(document.getElementById('trap'));")
        XCTAssertNil(trap, "a box you can't see is never offered")
        let street = try await call(web, "return window.__officeForms.cardVerdict(document.getElementById('street'));")
        XCTAssertNil(street)
    }

    func testOffWithTheSwitchOff() async throws {
        let web = try await page(Self.checkout, cards: false)
        let got = try await call(web, "return window.__officeForms.cardVerdict(document.getElementById('number'));")
        XCTAssertNil(got, "off: no card box is looked at")
        let api = try await call(web, "return !!window.__searchCards;") as? Bool
        XCTAssertEqual(api, false)
    }

    func testAFillGoesOnlyWhereItWasAskedAndNeverTheCode() async throws {
        let web = try await page(Self.checkout)
        let box = try await call(web, "document.getElementById('number').focus(); return window.__searchCards.idOf(document.activeElement);") as? Int
        let kinds = try await call(web, "return window.__searchCards.kinds(\(box ?? 0));") as? [String]
        XCTAssertEqual(Set(kinds ?? []), ["cc-number", "cc-exp", "cc-name"], "the code's kind is never asked for")
        let wrong = try await call(web, "return window.__searchCards.fill({'cc-number': '4242424242424242'}, \((box ?? 0) + 99), null);") as? Int
        XCTAssertEqual(wrong, -1, "a pick for another box fills nothing")
        let secret = CardSecret(number: "4242424242424242", holder: "Ada Lovelace", expiry: CardExpiry(month: 8, year: 2029)!)
        let values = secret.fields(for: Set(kinds ?? []))
        let filled = try await call(web, "return window.__searchCards.fill(\(Self.json(values)), \(box ?? 0), null);") as? Int
        XCTAssertEqual(filled, 3)
        let got = try await call(web, """
        var out = {};
        ['number', 'exp', 'csc', 'holder', 'trap', 'street'].forEach(function (id) { out[id] = document.getElementById(id).value; });
        out.focused = document.activeElement.id;
        out.secret = ['number', 'exp', 'holder'].every(function (id) { return globalThis.__searchSecrets.has(document.getElementById(id)); });
        return out;
        """) as? [String: Any]
        XCTAssertEqual(got?["number"] as? String, "4242424242424242")
        XCTAssertEqual(got?["exp"] as? String, "08 / 29", "written as the box asks")
        XCTAssertEqual(got?["holder"] as? String, "Ada Lovelace")
        XCTAssertEqual(got?["csc"] as? String, "", "the security code is never filled")
        XCTAssertEqual(got?["focused"] as? String, "csc", "the caret waits in the code's box")
        XCTAssertEqual(got?["trap"] as? String, "", "a hidden box gets nothing")
        XCTAssertEqual(got?["street"] as? String, "", "another form gets nothing")
        XCTAssertEqual(got?["secret"] as? Bool, true, "what was filled is kept from an agent's reads")
    }

    /// No autocomplete: the labels say it, a month and a year in lists.
    func testAFormReadByItsLabelsWithLists() async throws {
        let web = try await page("""
        <form>
          <label for="n">Card number</label><input id="n" name="cardnum">
          <label for="m">Expiry month</label><select id="m"><option value="">MM</option><option value="7">07</option><option value="8">08</option></select>
          <label for="y">Expiry year</label><select id="y"><option value="">YYYY</option><option value="2028">2028</option><option value="2029">2029</option></select>
          <label for="c">CVV</label><input id="c" name="cvv">
          <label for="g">Gift card number</label><input id="g" name="giftcard">
        </form>
        """)
        let n = try await call(web, "return window.__officeForms.cardVerdict(document.getElementById('n'));") as? String
        XCTAssertEqual(n, "cc-number")
        let gift = try await call(web, "return window.__officeForms.cardVerdict(document.getElementById('g'));")
        XCTAssertNil(gift, "a gift card's box isn't a payment card's")
        _ = try await call(web, "document.getElementById('n').focus(); return true;")
        let filled = try await call(web, "return window.__searchCards.fill({'cc-number': '4242424242424242', 'cc-exp-month': '08', 'cc-exp-year': '2029'}, null, null);") as? Int
        XCTAssertEqual(filled, 3)
        let got = try await call(web, "return [document.getElementById('m').value, document.getElementById('y').value, document.getElementById('c').value];") as? [String]
        XCTAssertEqual(got, ["8", "2029", ""])
    }

    /// A box that asks for MMYY, and a year in two digits.
    func testExpiryShapes() async throws {
        let web = try await page("""
        <form>
          <input id="n" autocomplete="cc-number">
          <input id="e" autocomplete="cc-exp" maxlength="4">
          <input id="y" autocomplete="cc-exp-year" maxlength="2">
        </form>
        """)
        _ = try await call(web, "document.getElementById('n').focus(); return true;")
        _ = try await call(web, "return window.__searchCards.fill({'cc-number': '4242424242424242', 'cc-exp-month': '08', 'cc-exp-year': '2029'}, null, null);")
        let got = try await call(web, "return [document.getElementById('e').value, document.getElementById('y').value];") as? [String]
        XCTAssertEqual(got, ["0829", "29"])
    }

    /// What is offered a place in the keychain: a typed number passing
    /// Luhn, never one the page wrote itself.
    func testOnlyATypedRealNumberIsFound() async throws {
        let web = try await page(Self.checkout)
        _ = try await call(web, "document.getElementById('number').value = '4242424242424242'; return true;", inPage: true)
        let untyped = try await call(web, "return window.__searchCards.found();")
        XCTAssertNil(untyped, "the page's own writing isn't a card you typed")
        _ = try await call(web, """
        var b = document.getElementById('number'); b.value = '4242 4242 4242 4242'; b.dispatchEvent(new Event('input', {bubbles: true}));
        document.getElementById('exp').value = '08 / 29';
        return true;
        """, inPage: true)
        let planted = try await call(web, "return window.__searchCards.found();")
        XCTAssertNil(planted, "a made-up input event isn't you typing: only trusted input counts (keys typed: saved_cards.py)")
    }

    /// The payment frame's script stands down in the page and in frames of
    /// the page's own origin (the form script has those).
    func testTheFrameScriptStandsDownInThePage() async throws {
        let web = try await page(Self.checkout, frameScript: true)
        let api = try await call(web, "return window.__searchCards === window.__searchCards && !!window.__officeForms.cardVerdict(document.getElementById('number'));") as? Bool
        XCTAssertEqual(api, true, "the form script's, not the frame's")
    }

    // MARK: - helpers

    private static func json(_ object: [String: String]) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: object)) ?? Data(), as: UTF8.self)
    }

    private func page(_ body: String, cards: Bool = true, frameScript: Bool = false) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let quiet = Quiet()
        configuration.userContentController.add(quiet, contentWorld: Web.world, name: FormRelay.name)
        configuration.userContentController.add(quiet, contentWorld: Web.world, name: CardRelay.name)
        if cards {
            configuration.userContentController.addUserScript(
                WKUserScript(source: CardRelay.cardsOn, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Web.world))
        }
        configuration.userContentController.addUserScript(
            WKUserScript(source: FormRelay.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Web.world))
        if frameScript {
            configuration.userContentController.addUserScript(
                WKUserScript(source: CardRelay.frameScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: Web.world))
        }
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 900), configuration: configuration)
        let loaded = Loaded()
        holding += [loaded, quiet, web]
        web.navigationDelegate = loaded
        web.loadHTMLString("<!doctype html><meta charset=utf-8><body>\(body)</body>", baseURL: URL(string: "https://shop.example.test/checkout"))
        try await loaded.wait()
        return web
    }

    private func call(_ web: WKWebView, _ body: String, inPage: Bool = false) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            web.callAsyncJavaScript(body, arguments: [:], in: nil, in: inPage ? .page : Web.world) { (result: Result<Any, Error>) in
                continuation.resume(with: result.map { $0 is NSNull ? nil : $0 })
            }
        }
    }

    private final class Quiet: NSObject, WKScriptMessageHandler {
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {}
    }

    private final class Loaded: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Void, Error>?
        private var done = false

        func wait() async throws {
            if done { return }
            try await withCheckedThrowingContinuation { self.continuation = $0 }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            done = true
            continuation?.resume()
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            done = true
            continuation?.resume(throwing: error)
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            done = true
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}
