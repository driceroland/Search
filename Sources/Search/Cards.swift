import AppKit
import Foundation
@preconcurrency import LocalAuthentication
import OSLog
import Security
import WebKit

// Saved payment cards and postal addresses, filled into a checkout's boxes
// (#2013, idea 487). Off unless turned on: Settings › Passwords › Fill in
// your contact details › Cards and addresses saved in Search.
//
// What is kept, and where: the card's number, the name on it and its expiry,
// in the keychain of this Mac alone (the data-protection keychain, "when
// unlocked, this device only", never synchronised), behind the Mac's own
// owner check (user presence). The security code on the back (CVC, CVV) is
// never kept, never read from a page and never filled: the caret goes to its
// box after a fill, for you to type. A list of cards shows only the brand,
// the last four digits and the expiry, read without the secret.
//
// What a page gets, and when: nothing until you pick a card under a card
// box. Then the Mac asks for Touch ID or its password (a yes holds a minute,
// for that site alone, and ends when the Mac sleeps or locks), the keychain
// hands the card over, and only the details the box's form has boxes for go
// to the very frame that asked, still on the origin it asked from: the page
// itself, a frame of the same site, or a known payment service's frame
// (Stripe, Braintree, Adyen…) the caret was in. Never in a private tab, a
// tab a coding agent drives, a page sent over plain http (a test run's
// loopback pages aside, never in a release), and never by an agent, AppleScript or an
// extension: the only way in is Browser.choose(_: SavedCard), a click or a
// Return on the list, half a second after it came up.
//
// Saving: after a form with a card number that passes the Luhn check goes
// out, a question at the foot of the window offers to keep it: Save, Not
// now, Never here. Never silently, never from a private tab.

// MARK: - a card number

enum CardBrand: String, Codable, CaseIterable, Sendable {
    case visa, mastercard, amex, discover, diners, jcb, unionpay, maestro, other

    var name: String {
        switch self {
        case .visa: "Visa"
        case .mastercard: "Mastercard"
        case .amex: "American Express"
        case .discover: "Discover"
        case .diners: "Diners Club"
        case .jcb: "JCB"
        case .unionpay: "UnionPay"
        case .maestro: "Maestro"
        case .other: "Card"
        }
    }

    /// The lengths a number of this brand comes in.
    var lengths: Set<Int> {
        switch self {
        case .visa: [13, 16, 19]
        case .mastercard: [16]
        case .amex: [15]
        case .discover, .jcb, .unionpay: Set(16...19)
        case .diners: Set(14...19)
        case .maestro, .other: Set(12...19)
        }
    }
}

enum CardNumber {
    /// The digits of what was typed, spaces and dashes taken out; nil for
    /// anything else in it, or too few or too many digits for a card.
    static func clean(_ text: String) -> String? {
        let allowed = Set("0123456789 -")
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        // A number pasted from a statement or a web page can have its groups
        // apart by a no-break or a thin space.
        let plain = trimmed.map { $0.isWhitespace && !$0.isNewline ? " " : $0 }
        guard plain.allSatisfy(allowed.contains) else { return nil }
        let digits = String(plain.filter { $0 != " " && $0 != "-" })
        return (12...19).contains(digits.count) ? digits : nil
    }

    /// The Luhn check every card number carries in its last digit.
    static func luhn(_ digits: String) -> Bool {
        guard (12...19).contains(digits.count) else { return false }
        var sum = 0
        for (at, character) in digits.reversed().enumerated() {
            guard let digit = character.wholeNumberValue, character.isASCII else { return false }
            let doubled = at % 2 == 1 ? digit * 2 : digit
            sum += doubled > 9 ? doubled - 9 : doubled
        }
        return sum % 10 == 0
    }

    /// The brand, from the number's first digits (its IIN range).
    static func brand(_ digits: String) -> CardBrand {
        func lead(_ count: Int) -> Int? { digits.count >= count ? Int(digits.prefix(count)) : nil }
        if digits.hasPrefix("4") { return .visa }
        if let two = lead(2), two == 34 || two == 37 { return .amex }
        if let four = lead(4), (2221...2720).contains(four) { return .mastercard }
        if let two = lead(2), (51...55).contains(two) { return .mastercard }
        if digits.hasPrefix("6011") || digits.hasPrefix("65") { return .discover }
        if let three = lead(3), (644...649).contains(three) { return .discover }
        if let four = lead(4), (3528...3589).contains(four) { return .jcb }
        if let three = lead(3), (300...305).contains(three) || three == 309 { return .diners }
        if let two = lead(2), two == 36 || two == 38 || two == 39 { return .diners }
        if digits.hasPrefix("62") { return .unionpay }
        if let two = lead(2), [50, 56, 57, 58, 63, 67].contains(two) { return .maestro }
        return .other
    }

    /// A number worth keeping: its digits pass the Luhn check, at a length
    /// its brand comes in.
    static func valid(_ digits: String) -> Bool {
        luhn(digits) && brand(digits).lengths.contains(digits.count)
    }

    static func masked(_ last4: String) -> String { "•••• " + last4 }
}

/// When a card runs out: a month and a four-digit year.
struct CardExpiry: Equatable, Hashable, Codable, Sendable {
    let month: Int
    let year: Int

    init?(month: Int, year: Int) {
        let full = year < 100 ? 2000 + year : year
        guard (1...12).contains(month), (2000...2099).contains(full) else { return nil }
        self.month = month
        self.year = full
    }

    /// "08/29", "8/2029", "08 / 29", "0829", "082029", "2029-08".
    static func parse(_ text: String) -> CardExpiry? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(whereSeparator: { !$0.isNumber }).map(String.init)
        if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]) {
            // A year first only when written so: four digits, then a month.
            if parts[0].count == 4 { return CardExpiry(month: b, year: a) }
            guard parts[1].count == 2 || parts[1].count == 4 else { return nil }
            return CardExpiry(month: a, year: b)
        }
        guard parts.count == 1, let only = parts.first else { return nil }
        switch only.count {
        case 3: return CardExpiry(month: Int(only.prefix(1)) ?? 0, year: Int(only.suffix(2)) ?? 0)
        case 4: return CardExpiry(month: Int(only.prefix(2)) ?? 0, year: Int(only.suffix(2)) ?? 0)
        case 6: return CardExpiry(month: Int(only.prefix(2)) ?? 0, year: Int(only.suffix(4)) ?? 0)
        default: return nil
        }
    }

    var monthText: String { month < 10 ? "0\(month)" : "\(month)" }
    var yearText: String { "\(year)" }
    /// "08/29".
    var short: String { monthText + "/" + String(yearText.suffix(2)) }

    /// Past its month's last day.
    func expired(at now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> Bool {
        let today = calendar.dateComponents([.year, .month], from: now)
        guard let y = today.year, let m = today.month else { return false }
        return year < y || (year == y && month < m)
    }
}

/// A card as a list shows it: no number, no name, nothing secret.
struct SavedCard: Identifiable, Equatable, Hashable, Codable, Sendable {
    let id: String
    var brand: CardBrand
    var last4: String
    var expiry: CardExpiry
    /// A name of your own for it ("Work card"), or empty.
    var nickname: String = ""

    /// "Visa •••• 1234".
    var title: String { brand.name + " " + CardNumber.masked(last4) }
    /// "Expires 08/29", or what you called it.
    var detail: String {
        let when = expiry.expired() ? "Expired \(expiry.short)" : "Expires \(expiry.short)"
        return nickname.isEmpty ? when : nickname + " · " + when
    }
}

/// A card with its number: read from the keychain for one fill or one edit,
/// and let go of right after. Never written to a log, a setting or a file:
/// it prints as nothing.
struct CardSecret: Equatable, Codable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    var number: String
    var holder: String
    var expiry: CardExpiry

    var description: String { "CardSecret(redacted)" }
    var debugDescription: String { description }

    var brand: CardBrand { CardNumber.brand(number) }
    var last4: String { String(number.suffix(4)) }

    /// The details a form's boxes take, by autocomplete kind, for the kinds
    /// it actually has boxes for (`kinds`, from the page). The security code
    /// is never among them.
    func fields(for kinds: Set<String>) -> [String: String] {
        let names = holder.split(separator: " ").map(String.init)
        var out: [String: String] = [:]
        if kinds.contains("cc-number") { out["cc-number"] = number }
        if kinds.contains("cc-name") { out["cc-name"] = holder }
        if kinds.contains("cc-given-name") { out["cc-given-name"] = names.count > 1 ? names.dropLast().joined(separator: " ") : holder }
        if kinds.contains("cc-family-name"), names.count > 1 { out["cc-family-name"] = names.last }
        if !kinds.isDisjoint(with: ["cc-exp", "cc-exp-month", "cc-exp-year"]) {
            out["cc-exp-month"] = expiry.monthText
            out["cc-exp-year"] = expiry.yearText
        }
        return out.filter { !$0.value.isEmpty }
    }
}

/// One of your addresses kept in Search, beside your card in Contacts.
struct SavedAddress: Identifiable, Equatable, Hashable, Codable, Sendable {
    var id: String = UUID().uuidString
    var name = ""
    var organization = ""
    /// Lines of the street, one per line.
    var street = ""
    var city = ""
    var region = ""
    var postalCode = ""
    /// Its ISO code, "FR", or empty.
    var country = ""
    var countryName = ""
    var email = ""
    var phone = ""

    var isEmpty: Bool {
        [name, organization, street, city, region, postalCode, country, countryName, email, phone]
            .allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Everything for a form, by kind as autocomplete names it.
    var fields: [String: String] {
        let lines = street.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let names = name.split(separator: " ").map(String.init)
        let out: [String: String] = [
            "name": name, "given-name": names.count > 1 ? names.dropLast().joined(separator: " ") : name,
            "family-name": names.count > 1 ? names.last ?? "" : "", "organization": organization,
            "email": email, "tel": phone,
            "tel-national": phone.replacingOccurrences(of: #"^\s*\+\d{1,3}[\s.\-]+"#, with: "", options: .regularExpression),
            "street-address": lines.joined(separator: "\n"), "address-line1": lines.first ?? "",
            "address-line2": lines.dropFirst().joined(separator: ", "),
            "address-level2": city, "address-level1": region, "postal-code": postalCode,
            "country": country.uppercased(), "country-name": countryName.isEmpty ? Self.countryName(country) : countryName,
        ]
        return out.filter { !$0.value.isEmpty }
    }

    var oneLine: String {
        [street.components(separatedBy: .newlines).first ?? "", city]
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func countryName(_ code: String) -> String {
        code.isEmpty ? "" : Locale.current.localizedString(forRegionCode: code.uppercased()) ?? ""
    }

    /// The rows under a box of `kind`, one per address with something for
    /// it, as your card in Contacts makes them (MeCard.offers).
    static func offers(_ all: [SavedAddress], for kind: String) -> [MeCard.Offer] {
        all.compactMap { address in
            let fields = address.fields
            let shown = kind == "country" ? fields["country-name"] : kind == "street-address"
                ? fields["street-address"]?.replacingOccurrences(of: "\n", with: ", ") : fields[kind]
            guard let title = shown, !title.isEmpty else { return nil }
            let rest = [address.name, address.oneLine].filter { !$0.isEmpty && $0 != title }
            return MeCard.Offer(id: "saved-" + address.id, title: title,
                                detail: (rest + ["Saved in Search"]).joined(separator: " · "), fields: fields)
        }
        .prefix(4).map { $0 }
    }
}

// MARK: - where they are kept

/// Why a card or an address wasn't kept, to be said to the person, and to
/// the log with the keychain's own number. Never anything of the card's.
enum CardTrouble: Error, Equatable {
    /// Not a number, or an address with nothing in it.
    case notValid
    /// What the keychain answered.
    case keychain(OSStatus)
    /// Taken by the keychain, but not in the list read right after, and
    /// taken out again.
    case unlisted(OSStatus)
    /// Taken by the keychain, which couldn't be read right after. The card
    /// is left there: the keychain said yes, and may only be locked.
    case unread(OSStatus)

    static let log = Logger(subsystem: "com.officecommun.search", category: "Cards")

    var words: String {
        switch self {
        case .notValid: return "That card number doesn't look right. Check its digits."
        case .keychain(let status): return "Your Mac's keychain refused it: \(Self.meaning(status)). Nothing was saved."
        case .unlisted(let status):
            return "Your Mac's keychain took it but doesn't give it back (error \(status)). Nothing was saved."
        case .unread(let status):
            return "Your Mac's keychain took it, but can't be read right now (error \(status)). Look for it in Settings › Passwords before adding it again."
        }
    }

    private static func meaning(_ status: OSStatus) -> String {
        let said = (SecCopyErrorMessageString(status, nil) as String?)?.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) ?? ""
        return said.isEmpty ? "error \(status)" : "\(said) (error \(status))"
    }
}

/// The keychain's three calls a card needs, so the tests can answer as a
/// keychain that refuses would, without one.
struct KeychainCalls {
    var add: (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) }
    var copy: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>) -> OSStatus = { SecItemCopyMatching($0, $1) }
    var update: (CFDictionary, CFDictionary) -> OSStatus = { SecItemUpdate($0, $1) }
    var delete: (CFDictionary) -> OSStatus = { SecItemDelete($0) }
}

/// Where cards and addresses are kept: the keychain, or a test run's memory.
protocol CardShelf: AnyObject {
    /// Every card, without a secret: no question, no Touch ID.
    func cards() -> [SavedCard]
    /// One card's secret. The keychain asks for the Mac's owner unless
    /// `context` was just proven (CardProof).
    func secret(of id: String, context: LAContext?) -> CardSecret?
    /// Keeps a card, as new or in place of `id`, or says why not (CardTrouble).
    @discardableResult func keep(_ secret: CardSecret, nickname: String, replacing id: String?) throws -> SavedCard
    @discardableResult func remove(card id: String) -> Bool

    func addresses() -> [SavedAddress]
    func keep(_ address: SavedAddress) throws
    @discardableResult func remove(address id: String) -> Bool
}

/// A test run's, and the unit tests': gone when the run ends, and never the
/// real keychain.
final class MemoryShelf: CardShelf {
    private var kept: [(card: SavedCard, secret: CardSecret)] = []
    private var places: [SavedAddress] = []
    /// How many secrets were handed over, for the tests.
    private(set) var reads = 0

    func cards() -> [SavedCard] { kept.map(\.card) }

    func secret(of id: String, context: LAContext?) -> CardSecret? {
        guard context != nil, let found = kept.first(where: { $0.card.id == id }) else { return nil }
        reads += 1
        return found.secret
    }

    func keep(_ secret: CardSecret, nickname: String, replacing id: String?) throws -> SavedCard {
        guard CardNumber.valid(secret.number) else { throw CardTrouble.notValid }
        // A new id each time, as the keychain's (KeychainShelf.keep).
        let card = SavedCard(id: UUID().uuidString, brand: secret.brand, last4: secret.last4, expiry: secret.expiry,
                             nickname: nickname)
        kept.removeAll { $0.card.id == id }
        kept.append((card, secret))
        return card
    }

    func remove(card id: String) -> Bool {
        let before = kept.count
        kept.removeAll { $0.card.id == id }
        return kept.count < before
    }

    func addresses() -> [SavedAddress] { places }

    func keep(_ address: SavedAddress) throws {
        guard !address.isEmpty else { throw CardTrouble.notValid }
        if let at = places.firstIndex(where: { $0.id == address.id }) { places[at] = address } else { places.append(address) }
    }

    func remove(address id: String) -> Bool {
        let before = places.count
        places.removeAll { $0.id == id }
        return places.count < before
    }
}

/// The data-protection keychain, as AgentTrust and the proxy password keep
/// theirs: Search's own access group, "when unlocked, this device only",
/// never synchronised. A card's item also wants the Mac's owner (user
/// presence) before it gives its data, so nothing in Search reads a number
/// without Touch ID or the Mac's password, even by mistake.
final class KeychainShelf: CardShelf {
    private let cardService = "com.officecommun.search.cards"
    private let addressService = "com.officecommun.search.addresses"
    private let keychain: KeychainCalls

    init(keychain: KeychainCalls = KeychainCalls()) { self.keychain = keychain }

    /// A copy built without Search's profile has no access group, and
    /// nowhere to keep a card.
    static var usable: Bool { KeychainVault.group != nil }

    private func base(_ service: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: false,
        ]
        if let group = KeychainVault.group { query[kSecAttrAccessGroup as String] = group }
        return query
    }

    /// A context that never puts a question up: listing reads attributes
    /// only, and must never ask.
    private func silent() -> LAContext {
        let context = LAContext()
        context.interactionNotAllowed = true
        return context
    }

    func cards() -> [SavedCard] {
        let (cards, status) = listed()
        if status != errSecSuccess, status != errSecItemNotFound {
            CardTrouble.log.error("The cards kept couldn't be listed: \(status, privacy: .public)")
        }
        return cards
    }

    private func listed() -> ([SavedCard], OSStatus) {
        var query = base(cardService)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecUseAuthenticationContext as String] = silent()
        var out: CFTypeRef?
        let status = keychain.copy(query as CFDictionary, &out)
        guard status == errSecSuccess else { return ([], status) }
        let rows = out as? [[String: Any]] ?? []
        return (rows.compactMap { row in
            guard let data = row[kSecAttrGeneric as String] as? Data else { return nil }
            return try? JSONDecoder().decode(SavedCard.self, from: data)
        }
        .sorted { $0.title < $1.title }, status)
    }

    func secret(of id: String, context: LAContext?) -> CardSecret? {
        var query = base(cardService)
        query[kSecAttrAccount as String] = id
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        if let context { query[kSecUseAuthenticationContext as String] = context }
        var out: CFTypeRef?
        let status = keychain.copy(query as CFDictionary, &out)
        guard status == errSecSuccess, let data = out as? Data else {
            CardTrouble.log.error("A card kept couldn't be read: \(status, privacy: .public)")
            return nil
        }
        return try? JSONDecoder().decode(CardSecret.self, from: data)
    }

    func keep(_ secret: CardSecret, nickname: String, replacing id: String?) throws -> SavedCard {
        guard CardNumber.valid(secret.number), let data = try? JSONEncoder().encode(secret) else { throw CardTrouble.notValid }
        let card = SavedCard(id: UUID().uuidString, brand: secret.brand, last4: secret.last4, expiry: secret.expiry,
                             nickname: nickname)
        guard let summary = try? JSONEncoder().encode(card) else { throw CardTrouble.notValid }
        var item = base(cardService)
        item[kSecAttrAccount as String] = card.id
        item[kSecAttrLabel as String] = Store.world.map { "Search card (\($0))" } ?? "Search card"
        item[kSecAttrGeneric as String] = summary
        item[kSecValueData as String] = data
        // Only ever behind the Mac's owner check, "when unlocked, this
        // device only": no access control, no card. A Mac with no password
        // can't hold such an item, and is told to set one (CardKeeper).
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, nil)
        else { throw refused(errSecParam) }
        item[kSecAttrAccessControl as String] = access
        let status = keychain.add(item as CFDictionary)
        guard status == errSecSuccess else { throw refused(status) }
        // Read back as the list reads it: a card the list can't show would
        // look as if nothing had been saved, with its number kept all the
        // same (#2948). It is taken out again, and said. Not when it is the
        // reading that failed: the card is there, and an edited one's old
        // copy stays too.
        let (now, listing) = listed()
        guard listing == errSecSuccess || listing == errSecItemNotFound else {
            CardTrouble.log.error("A card was added but the list couldn't be read: \(listing, privacy: .public)")
            throw CardTrouble.unread(listing)
        }
        guard now.contains(where: { $0.id == card.id }) else {
            CardTrouble.log.error("A card was added but isn't in the list: \(listing, privacy: .public), \(now.count, privacy: .public) listed")
            var mine = base(cardService)
            mine[kSecAttrAccount as String] = card.id
            let gone = keychain.delete(mine as CFDictionary)
            guard gone == errSecSuccess || gone == errSecItemNotFound else { throw CardTrouble.unread(gone) }
            throw CardTrouble.unlisted(listing)
        }
        // Kept under a new id, then the old one taken away: a refusal
        // leaves the card that was there.
        if let id { _ = remove(card: id) }
        return card
    }

    private func refused(_ status: OSStatus) -> CardTrouble {
        CardTrouble.log.error("The keychain refused an item: \(status, privacy: .public)")
        return .keychain(status)
    }

    func remove(card id: String) -> Bool {
        var query = base(cardService)
        query[kSecAttrAccount as String] = id
        return keychain.delete(query as CFDictionary) == errSecSuccess
    }

    func addresses() -> [SavedAddress] {
        var query = base(addressService)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: CFTypeRef?
        let status = keychain.copy(query as CFDictionary, &out)
        guard status == errSecSuccess else {
            if status != errSecItemNotFound { CardTrouble.log.error("The addresses kept couldn't be listed: \(status, privacy: .public)") }
            return []
        }
        let rows = (out as? [Data]) ?? (out as? Data).map { [$0] } ?? []
        return rows.compactMap { try? JSONDecoder().decode(SavedAddress.self, from: $0) }.sorted { $0.oneLine < $1.oneLine }
    }

    func keep(_ address: SavedAddress) throws {
        guard !address.isEmpty, let data = try? JSONEncoder().encode(address) else { throw CardTrouble.notValid }
        var query = base(addressService)
        query[kSecAttrAccount as String] = address.id
        let status = keychain.update(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw refused(status) }
        query[kSecValueData as String] = data
        query[kSecAttrLabel as String] = Store.world.map { "Search address (\($0))" } ?? "Search address"
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let added = keychain.add(query as CFDictionary)
        guard added == errSecSuccess else { throw refused(added) }
    }

    func remove(address id: String) -> Bool {
        var query = base(addressService)
        query[kSecAttrAccount as String] = id
        return keychain.delete(query as CFDictionary) == errSecSuccess
    }
}

@MainActor
enum CardKeeper {
    /// A test run keeps its cards in memory: never the real keychain.
    static var shelf: CardShelf = Store.testing ? MemoryShelf() : KeychainShelf()
    /// Whether this copy can keep cards at all.
    static var usable: Bool { Store.testing || KeychainShelf.usable }

    // Sites that asked not to be asked to save a card.
    private static let neverKey = "cards.never"
    static var never: Set<String> {
        get { Set(Store.settings.stringArray(forKey: neverKey) ?? []) }
        set { Store.settings.set(Array(newValue).sorted(), forKey: neverKey) }
    }
    static func isNever(_ host: String) -> Bool { never.contains(Vault.registrable(host)) }

    /// Whether this Mac has a password (or Touch ID) to ask for. Without
    /// one, no card can be kept behind it, and none is: saving says to set
    /// one. A test run counts as having one.
    static var macHasPassword: Bool {
        if Store.testing { return true }
        var trouble: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &trouble)
    }
    static let needsPassword = "Set a password for your Mac to save cards"

    /// Why keeping something failed, as said to the person.
    static func words(for error: Error) -> String {
        macHasPassword ? (error as? CardTrouble)?.words ?? "Your Mac's keychain refused it. Nothing was saved." : needsPassword
    }

    /// A card already kept: the same brand, last four digits and expiry.
    static func known(_ secret: CardSecret) -> Bool {
        shelf.cards().contains { $0.brand == secret.brand && $0.last4 == secret.last4 && $0.expiry == secret.expiry }
    }
}

// MARK: - where a card may go

/// Where cards are offered and filled: pure, for the tests.
enum CardGate {
    /// The hosts payment services serve their card frames from, inside a
    /// shop's page: exact hosts, "*." for any subdomain of one, and "*"
    /// inside a label for a part of it (Adyen's regional hosts). Never a
    /// whole domain that also serves pages of anyone's: a frame of any other
    /// host is never offered a card, whatever its boxes say.
    static let paymentSites: [String] = [
        "js.stripe.com",                        // Stripe Elements
        "*.braintreegateway.com",               // Braintree hosted fields
        "checkoutshopper-*.adyen.com",          // Adyen Web components
        "js.checkout.com",                      // Checkout.com Frames
        "www.paypal.com", "www.sandbox.paypal.com", // PayPal card fields
        "web.squarecdn.com", "sandbox.web.squarecdn.com", // Square Web Payments
        "js.mollie.com",                        // Mollie Components
        "api.recurly.com",                      // Recurly hosted fields
        "checkout.pci.shopifyinc.com",          // Shopify checkout's card frame
        "core.spreedly.com",                    // Spreedly iFrame
    ]

    /// A test run's extra payment origins (bench `cards`), to stand a local
    /// server in for Stripe. Empty, and never read, outside a test run.
    @MainActor static var testPaymentOrigins: Set<String> = []

    static func loopback(_ host: String?) -> Bool {
        guard let host = host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")) else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".localhost")
    }

    /// Over https. A test run (the hidden probe, the unit tests) also takes
    /// a loopback address over plain http; a release never does.
    static func secure(scheme: String?, host: String?, testing: Bool = Store.testing) -> Bool {
        let scheme = scheme?.lowercased()
        return scheme == "https" || (testing && scheme == "http" && loopback(host))
    }

    static func payment(_ host: String) -> Bool {
        let host = host.lowercased()
        return paymentSites.contains { site in
            if site.hasPrefix("*.") {
                let rest = String(site.dropFirst(2))
                return host.hasSuffix("." + rest) && host.count > rest.count + 1
            }
            if site.contains("*") {
                let pattern = "^" + site.split(separator: "*", omittingEmptySubsequences: false)
                    .map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "[a-z0-9-]+") + "$"
                return host.range(of: pattern, options: .regularExpression) != nil
            }
            return host == site
        }
    }

    /// "https://js.stripe.com", the port only when it isn't the scheme's own.
    static func origin(scheme: String, host: String, port: Int) -> String {
        let scheme = scheme.lowercased()
        let usual = port == 0 || (scheme == "https" && port == 443) || (scheme == "http" && port == 80)
        let bracketed = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return "\(scheme)://\(bracketed.lowercased())" + (usual ? "" : ":\(port)")
    }

    struct Frame: Equatable {
        var scheme: String
        var host: String
        var port: Int
        var origin: String { CardGate.origin(scheme: scheme, host: host, port: port) }
    }

    /// Whether a box on `page` (in `frame`, nil for the page itself or a
    /// frame of its own origin) may be offered saved cards.
    /// `site`: the registrable domain behind a host.
    static func offers(page: URL?, privateTab: Bool, agent: Bool, frame: Frame?, extra: Set<String> = [],
                       site: (String) -> String) -> Bool {
        guard !privateTab, !agent, let page, let pageHost = page.host()?.lowercased(), !pageHost.isEmpty,
              secure(scheme: page.scheme, host: pageHost)
        else { return false }
        guard let frame else { return true }
        guard secure(scheme: frame.scheme, host: frame.host), !frame.host.isEmpty else { return false }
        // A frame over plain http in an https page: never.
        if page.scheme?.lowercased() == "https", frame.scheme.lowercased() != "https" { return false }
        if FormRelay.sameOrigin(scheme: frame.scheme, host: frame.host, port: frame.port, as: page) { return true }
        if frame.scheme.lowercased() == page.scheme?.lowercased(), site(frame.host.lowercased()) == site(pageHost) { return true }
        return payment(frame.host) || extra.contains(frame.origin)
    }
}

// MARK: - Touch ID before a card

/// The Mac's owner before a card's number is read: Touch ID, the watch, or
/// the Mac's password. Always asked, no switch: a yes holds `grace` for that
/// site (its registrable domain) and ends early when the screens sleep or
/// lock or the session switches away. Settings' own key ("settings") is a
/// site of its own.
@MainActor
enum CardProof {
    static let grace: TimeInterval = 60
    private static var proven: [String: (context: LAContext, at: Date)] = [:]
    private(set) static var asking = false
    /// How many times it asked, for a test run's bench `cards`.
    private(set) static var asked = 0
    private static var watching = false

    static func fresh(_ site: String, at now: Date = Date()) -> LAContext? {
        guard let held = proven[site] else { return nil }
        let age = now.timeIntervalSince(held.at)
        guard age >= 0, age < grace else {
            held.context.invalidate()
            proven[site] = nil
            return nil
        }
        return held.context
    }

    /// `done(context)` once proven, for the keychain to read with; nil for a
    /// cancel, a failure or a question already up.
    static func ask(_ site: String, reason: String, _ done: @escaping (LAContext?) -> Void) {
        if let context = fresh(site) { done(context); return }
        guard !asking else { done(nil); return }
        watch()
        asking = true
        if Store.testing { asked += 1 }
        let answered: (LAContext?) -> Void = { context in
            asking = false
            if let context { proven[site] = (context, Date()) }
            done(context)
        }
        // A test run never puts the Mac's question up: it answers as
        // `ui confirm` says, and no with nothing set.
        if Store.testing {
            answered(Ask.testing == true ? LAContext() : nil)
            return
        }
        // A fresh question every time the minute is up: no reuse of a
        // recent unlock of the Mac. A Mac with nothing to ask with is a no
        // (it holds no card either: KeychainShelf.keep).
        let context = LAContext()
        var trouble: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &trouble) else {
            answered(nil)
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { answered(ok ? context : nil) }
        }
    }

    static func forget() {
        proven.values.forEach { $0.context.invalidate() }
        proven = [:]
    }

    /// A test run's, to look past the grace without waiting for it.
    static func age(_ seconds: TimeInterval) {
        guard Store.testing else { return }
        for site in proven.keys { proven[site]?.at = Date().addingTimeInterval(-seconds) }
    }

    private static func watch() {
        guard !watching else { return }
        watching = true
        let spend: @Sendable (Notification) -> Void = { _ in MainActor.assumeIsolated { forget() } }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main, using: spend)
        }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: spend)
    }
}

// MARK: - the page's side

/// A payment frame of another origin than the page's (Stripe's, inside a
/// shop): the form script doesn't run there (Forms.swift), so this small one
/// does, only while cards are on, and only says where a card box is and
/// takes a fill. What it says is listened to only from a frame CardGate
/// allows.
final class CardRelay: NSObject, WKScriptMessageHandler {
    static let name = "officeCards"
    weak var tab: Tab?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], body["kind"] as? String == "focus" else { return }
        let frame = message.frameInfo
        MainActor.assumeIsolated {
            guard let tab, !frame.isMainFrame else { return }
            tab.cardFrameFocus(frame, body: body)
        }
    }

    /// Said to every frame, before its own scripts, with cards on.
    static let cardsOn = "window.__officeCards = true;"
    static func cards(_ on: Bool) -> String { "window.__officeCards = \(on);" }

    /// What finds a card's boxes, fills them and reads one typed in: the
    /// same in the form script (the page and its own frames) and in a
    /// payment frame's. `keepSecret` marks a box an agent's read may never
    /// see the value of (PageHands).
    static let core = #"""
    function searchCardsCore(keepSecret) {
      var sure = /^(cc-number|cc-exp|cc-exp-month|cc-exp-year|cc-name|cc-given-name|cc-family-name|cc-csc)$/;
      var elsewhere = /^(name|given-name|additional-name|family-name|nickname|organization|email|username|current-password|new-password|one-time-code|street-address|postal-code|country|country-name|bday.*|tel.*|address-.*|transaction-.*|webauthn)$/;
      // In order: a card's "verification code" is its CVC, not its number.
      var guesses = [
        ['cc-csc', /cvc|cvv|cvn|(^|[^a-z])csc|(^|[^a-z])cid([^a-z]|$)|security.?code|card.?verif|verification.?(code|number|value)|code.?de.?s[eé]curit|cryptogram|pr[uü]f(nummer|ziffer)|c[oó]digo.?de.?seguridad|codice.?di.?sicurezza/],
        ['cc-number', /card.?num|card.?no([^a-z]|$)|cc.?num|credit.?card|debit.?card|num[eé]ro.?de.?(la.?)?carte|kartennummer|n[uú]mero.?de.?(la.?)?tarjeta|numero.?(della.?)?carta|^\s*pan\s*$/],
        ['cc-exp-month', /(exp|expir|valid|ablauf|venc|scad).*(month|mois|monat|mes|mese)|(month|mois|monat|mes|mese).*(exp|expir|valid|ablauf|venc|scad)|cc.?month|card.?month/],
        ['cc-exp-year', /(exp|expir|valid|ablauf|venc|scad).*(year|ann[eé]e|jahr|a[nñ]o|anno)|(year|ann[eé]e|jahr|a[nñ]o|anno).*(exp|expir|valid|ablauf|venc|scad)|cc.?year|card.?year/],
        ['cc-exp', /expir|exp.?date|^\s*exp\s*$|valid.?(thru|through|until|till)|mm\s*\/\s*(yy|aa|jj)|date.?d.?exp|ablaufdatum|g[uü]ltig.?bis|vencimiento|caducidad|scadenza/],
        ['cc-name', /(card|cc).?holder|name.?on.?(the.?)?card|card.?name|cc.?name|nom.?(du.?|sur.?la.?)(titulaire|carte)|titulaire|karteninhaber|titular|intestatario/]
      ];
      // A gift card's or a loyalty card's number is no payment card's.
      var not = /gift|coupon|promo|voucher|loyalty|member|reward|fid[eé]lit|cadeau|geschenk|regalo/;
      function tokensOf(el) { return (el.getAttribute('autocomplete') || '').toLowerCase().split(/\s+/).filter(Boolean); }
      function labelsOf(el) {
        var out = [];
        try { (el.labels || []).forEach(function (l) { out.push(l.textContent || ''); }); } catch (e) {}
        var by = el.getAttribute('aria-labelledby');
        if (by) by.split(/\s+/).forEach(function (id) { var l = document.getElementById(id); if (l) out.push(l.textContent || ''); });
        return out.join(' ').slice(0, 200);
      }
      function wordsOf(el) {
        return [el.name, el.id, el.getAttribute('aria-label'), el.getAttribute('placeholder'), labelsOf(el)].join(' ').toLowerCase();
      }
      // A box a card's detail can go in: never a password box.
      function box(el) {
        if (!el || el.disabled || el.readOnly) return false;
        var tag = (el.tagName || '').toLowerCase();
        if (tag === 'select') return true;
        if (tag !== 'input') return false;
        return ['text', 'tel', 'number', ''].indexOf((el.getAttribute('type') || '').toLowerCase()) >= 0;
      }
      // Seen, not tucked away to catch what a fill puts in it.
      function visible(el) {
        var r = el.getBoundingClientRect();
        if (!(r.width > 1 && r.height > 1)) return false;
        if (el.tabIndex < 0 || (el.closest && el.closest('[inert], [aria-hidden="true"]'))) return false;
        try { return !el.checkVisibility || el.checkVisibility({ opacityProperty: true, visibilityProperty: true }); } catch (e) { return false; }
      }
      // What a box takes of a card: { kind, sure }, or null.
      function kindOf(el) {
        if (!box(el)) return null;
        var t = tokensOf(el).filter(function (x) { return !/^(section-.*|shipping|billing)$/.test(x); });
        var last = t[t.length - 1];
        if (last && sure.test(last)) return { kind: last, sure: true };
        if (last && elsewhere.test(last)) return null;
        var w = wordsOf(el);
        if (not.test(w)) return null;
        for (var i = 0; i < guesses.length; i++) if (guesses[i][1].test(w)) return { kind: guesses[i][0], sure: false };
        return null;
      }
      function scopeOf(el) {
        var form = el.form || (el.closest && el.closest('form'));
        if (form) return form;
        var best = el.parentElement, up = el.parentElement;
        for (var level = 0; up && level < 8; level++, up = up.parentElement) {
          if (up.querySelectorAll('input, select, textarea').length > 24) break;
          best = up;
        }
        return best || document;
      }
      function boxesIn(scope) {
        var all = scope.querySelectorAll('input, select'), out = [];
        for (var i = 0; i < all.length && out.length < 24; i++) {
          var k = kindOf(all[i]);
          if (k) out.push({ box: all[i], kind: k.kind, sure: k.sure });
        }
        return out;
      }
      // Whether cards hang from a box, and as what: the page says it is a
      // card's, or the boxes around it make a card form (a number box and
      // an expiry or a security code). Never under the security code's box.
      function verdict(el) {
        var k = kindOf(el);
        if (!k || k.kind === 'cc-csc' || !visible(el)) return null;
        if (k.sure) return k.kind;
        var all = boxesIn(scopeOf(el));
        var number = all.some(function (b) { return b.kind === 'cc-number'; });
        var more = all.some(function (b) { return b.kind !== 'cc-number' && b.kind !== 'cc-name'; });
        return number && more ? k.kind : null;
      }
      var ids = new WeakMap(), lastId = 0;
      function idOf(el) { if (!ids.has(el)) ids.set(el, ++lastId); return ids.get(el); }
      function active() {
        var a = document.activeElement;
        for (var i = 0; a && a.shadowRoot && a.shadowRoot.activeElement && i < 32; i++) a = a.shadowRoot.activeElement;
        return a;
      }
      function put(el, value) {
        var proto = (el.tagName || '').toLowerCase() === 'select' ? window.HTMLSelectElement.prototype : window.HTMLInputElement.prototype;
        var setter = Object.getOwnPropertyDescriptor(proto, 'value');
        if (setter && setter.set) setter.set.call(el, value); else el.value = value;
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
      }
      // The option of a list whose value or words are one of `numbers`.
      function pickNumber(select, numbers) {
        for (var i = 0; i < select.options.length; i++) {
          var o = select.options[i];
          var v = (o.value || '').trim(), t = (o.text || '').trim();
          var n = /^\d+$/.test(v) ? +v : /^\d+/.test(t) ? parseInt(t, 10) : NaN;
          if (numbers.indexOf(n) >= 0) { put(select, o.value); return true; }
        }
        return false;
      }
      // An expiry in one box, written the way the box asks: MM/YY, MM / YY,
      // MM/YYYY, MMYY.
      function expiryFor(el, month, year) {
        var hint = (el.getAttribute('placeholder') || '') + ' ' + wordsOf(el);
        var max = el.maxLength > 0 ? el.maxLength : 0;
        var four = /yyyy|aaaa|jjjj/i.test(hint);
        var y = four ? year : year.slice(2);
        if (max === 4) return month + year.slice(2);
        if (max === 6 && four) return month + year;
        var v = month + (/\s\/\s/.test(el.getAttribute('placeholder') || '') ? ' / ' : '/') + y;
        if (max > 0 && v.length > max) v = month + '/' + year.slice(2);
        if (max > 0 && v.length > max) v = month + year.slice(2);
        return v;
      }
      function flash(el, tint, delay) {
        try { el.animate([{ backgroundColor: tint }, { backgroundColor: tint, offset: 0.08 }], { duration: 950, delay: delay, easing: 'ease-out' }); } catch (e) {}
      }
      // The kinds of box the form of the box with the caret has: only those
      // details are handed over.
      function kinds(boxId) {
        var el = active();
        if (boxId != null && (!el || idOf(el) !== boxId)) return [];
        if (!verdict(el)) return [];
        var seen = {};
        boxesIn(scopeOf(el)).forEach(function (b) { if (b.kind !== 'cc-csc') seen[b.kind] = true; });
        return Object.keys(seen);
      }
      // A card into the form of the box with the caret (the one the list
      // hung from, `boxId`): that box always, the others only if empty and
      // seen. Never the security code: the caret goes to its box instead.
      function fill(values, boxId, tint) {
        var el = active();
        if (boxId != null && (!el || idOf(el) !== boxId)) return -1;
        if (!verdict(el)) return -1;
        var took = [], code = null, month = values['cc-exp-month'], year = values['cc-exp-year'];
        boxesIn(scopeOf(el)).forEach(function (b) {
          var x = b.box, kind = b.kind, tag = (x.tagName || '').toLowerCase();
          if (kind === 'cc-csc') { if (!code && visible(x) && !x.value) code = x; return; }
          if (x !== el && (!visible(x) || (tag !== 'select' && (x.value || '').trim()))) return;
          var v = null;
          if (kind === 'cc-exp-month' && month) {
            if (tag === 'select') { if (pickNumber(x, [+month])) took.push(x); return; }
            v = month;
          } else if (kind === 'cc-exp-year' && year) {
            if (tag === 'select') { if (pickNumber(x, [+year, +year.slice(2)])) took.push(x); return; }
            v = x.maxLength === 2 || /^\s*(yy|aa|jj)\s*$/i.test(x.getAttribute('placeholder') || '') ? year.slice(2) : year;
          } else if (kind === 'cc-exp' && month && year) {
            if (tag === 'select') return;
            v = expiryFor(x, month, year);
          } else if (tag !== 'select') {
            v = values[kind];
          }
          if (!v || (x.maxLength > 0 && v.length > x.maxLength)) return;
          keepSecret(x);
          put(x, v);
          took.push(x);
        });
        took.forEach(keepSecret);
        try { (code || el).focus(); } catch (e) {}
        if (tint) took.forEach(function (x, i) { flash(x, tint, i * 30); });
        return took.length;
      }
      function luhn(d) {
        var sum = 0;
        for (var i = 0; i < d.length; i++) {
          var n = +d.charAt(d.length - 1 - i);
          if (i % 2 === 1) { n *= 2; if (n > 9) n -= 9; }
          sum += n;
        }
        return sum % 10 === 0;
      }
      // Boxes you typed or pasted into (trusted input only): only a card you
      // typed is offered a place in the keychain, never one a page wrote or
      // planted with a made-up input event.
      var typed = new WeakSet();
      document.addEventListener('input', function (e) { if (!e.isTrusted) return; try { var t = e.composedPath ? e.composedPath()[0] : e.target; if (t && (t.tagName === 'INPUT' || t.tagName === 'SELECT')) typed.add(t); } catch (err) {} }, true);
      // The card typed into this document: its number (passing Luhn), and
      // whatever of the expiry and the name is beside it. Never the code.
      function found() {
        var all = document.querySelectorAll('input'), number = null, out = {};
        for (var i = 0; i < all.length; i++) {
          var k = kindOf(all[i]);
          if (!k || k.kind !== 'cc-number' || !typed.has(all[i])) continue;
          var d = (all[i].value || '').replace(/[\s-]/g, '');
          if (/^\d{12,19}$/.test(d) && luhn(d)) { number = all[i]; out.number = d; break; }
        }
        var scope = number ? scopeOf(number) : document;
        boxesIn(scope).forEach(function (b) {
          var v = (b.box.value || '').trim();
          if (!v || b.kind === 'cc-csc' || b.kind === 'cc-number' || !typed.has(b.box)) return;
          if (b.box.tagName === 'SELECT') { var o = b.box.options[b.box.selectedIndex]; v = o ? (/^\d+$/.test(o.value) ? o.value : o.text) : ''; }
          out[b.kind] = v;
        });
        return out.number || out['cc-exp'] || out['cc-exp-month'] ? out : null;
      }
      return { verdict: verdict, kinds: kinds, fill: fill, found: found, idOf: idOf, active: active, kindOf: kindOf };
    }
    """#

    /// The frame script: a payment frame of another origin than the page's
    /// only (the form script has the page and its own frames), over https;
    /// a test run's loopback frames too, never a release's.
    static let frameScript = """
    (function () {
      if (window === window.top) return;
      var mark = Symbol.for('search.cards');
      try { if (window.__searchCards && window.__searchCards[mark] === true) return; } catch (e) {}
      var own = true;
      try {
        var above = location.ancestorOrigins;
        if (!above) own = false;
        else for (var i = 0; i < above.length; i++) if (above[i] !== location.origin) own = false;
      } catch (e) { own = false; }
      if (own) return;
      if (location.protocol !== 'https:' && !(\(Store.testing) && /^(localhost|127\\.0\\.0\\.1|\\[::1\\])$|\\.localhost$/.test(location.hostname))) return;
      \(core)
      var secrets = globalThis.__searchSecrets || (globalThis.__searchSecrets = new WeakSet());
      var cards = searchCardsCore(function (el) { try { if (el) secrets.add(el); } catch (e) {} });
      try { Object.defineProperty(cards, mark, { value: true }); } catch (e) {}
      window.__searchCards = cards;
      var said = '';
      function post(m) { try { window.webkit.messageHandlers.officeCards.postMessage(m); } catch (e) {} }
      function caret() {
        var el = cards.active(), kind = window.__officeCards === true ? cards.verdict(el) : null, rect = null;
        if (kind) { var r = el.getBoundingClientRect(); rect = { x: r.left, y: r.top, w: r.width, h: r.height }; }
        if (!rect) {
          if (said) { said = ''; post({ kind: 'focus', rect: null }); }
          return;
        }
        var now = kind + ' ' + rect.x + ' ' + rect.y + ' ' + rect.w + ' ' + rect.h;
        if (now === said) return;
        said = now;
        post({ kind: 'focus', rect: rect, card: kind, box: cards.idOf(el) });
      }
      var moving = false;
      function moved() { if (moving) return; moving = true; requestAnimationFrame(function () { moving = false; caret(); }); }
      document.addEventListener('focusin', caret, true);
      document.addEventListener('focusout', function () { setTimeout(caret, 0); }, true);
      window.addEventListener('scroll', moved, true);
      window.addEventListener('resize', moved);
    })();
    """
}
