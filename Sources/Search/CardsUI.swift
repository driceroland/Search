import AppKit
import SwiftUI

// What you see of saved cards and addresses (Cards.swift): the question
// after a form with a card went out, and the list in Settings › Passwords,
// under Fill in your contact details, with Add, Edit and Remove. A number
// is never shown in the list, only its last four digits; Edit shows it
// once the Mac's owner has said yes.

/// "Save Visa •••• 1234 in Search?" at the foot of the window.
struct CardSaveOffer: View {
    @ObservedObject var browser: Browser
    let offer: Browser.CardOffer

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { question; actions }.fixedSize()
            VStack(alignment: .leading, spacing: 12) {
                question
                ViewThatFits(in: .horizontal) {
                    actions.fixedSize()
                    VStack(alignment: .leading, spacing: 10) { buttons }
                }
            }
        }
        .font(.system(size: 12))
        .buttonStyle(.plain)
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.vertical, 9)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 6)
    }

    private var question: some View {
        Text(CardKeeper.macHasPassword
             ? "Save \(offer.title) · \(offer.secret.expiry.short) in Search? The security code is never kept."
             : "\(CardKeeper.needsPassword), then Search can keep \(offer.title).")
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View { HStack(spacing: 12) { buttons } }

    @ViewBuilder
    private var buttons: some View {
        Button("Save") { browser.keepCardOffer() }
            .foregroundStyle(Palette.ground)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Palette.ink, in: Capsule())
        Button("Not now") { browser.dropCardOffer() }
            .foregroundStyle(Palette.muted)
        Button("Never here") { browser.neverCardOffer() }
            .foregroundStyle(Palette.muted)
    }
}

/// Settings › Passwords, under Fill in your contact details, while Cards and
/// addresses saved in Search is on.
struct SavedCardsSettings: View {
    @ObservedObject var browser: Browser
    @State private var cards: [SavedCard] = []
    @State private var places: [SavedAddress] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(cards) { card in
                Rule()
                SettingRow(icon: "creditcard", title: card.title, detail: card.detail) {
                    HStack(spacing: 8) {
                        Pill("Edit…") { edit(card) }
                        Pill("Remove") { remove(card) }
                    }
                }
            }
            ForEach(places) { place in
                Rule()
                SettingRow(icon: "house", title: place.name.isEmpty ? place.oneLine : place.name,
                           detail: place.name.isEmpty ? "Saved address" : place.oneLine) {
                    HStack(spacing: 8) {
                        Pill("Edit…") { edit(place) }
                        Pill("Remove") { remove(place) }
                    }
                }
            }
            Rule()
            SettingRow(icon: "plus.circle", title: "Add a card or an address",
                       detail: "Kept in this Mac's keychain only. A card's security code is never kept",
                       more: "A card's number, name and expiry stay in this Mac's keychain, never synced. Filling one asks for Touch ID or your Mac's password (a yes holds a minute for that site), and only the card's own boxes get it: the page, a frame of the same site, or a known payment service's frame such as Stripe's. Never in private tabs, never by an agent or a script. After a payment, Search offers to save the card you typed; it never saves one by itself.") {
                HStack(spacing: 8) {
                    Pill("Add Card…") { addCard() }
                    Pill("Add Address…") { addAddress() }
                }
            }
            if !CardKeeper.never.isEmpty {
                Rule()
                SettingRow(icon: "hand.raised.slash", title: "Sites never asked to save a card",
                           detail: "\(CardKeeper.never.count) sites") {
                    Pill("Forget") {
                        CardKeeper.never = []
                        reload()
                    }
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: browser.cardsChanged) { _, _ in reload() }
    }

    private func reload() {
        cards = CardKeeper.shelf.cards()
        places = CardKeeper.shelf.addresses()
    }

    private func addCard() {
        guard CardKeeper.macHasPassword else { browser.announce(CardKeeper.needsPassword); return }
        CardEditor.card(title: "Add a Card", confirm: "Add", initial: nil) { secret, nickname in
            kept { try CardKeeper.shelf.keep(secret, nickname: nickname, replacing: nil) }
        }
    }

    /// Keeps what a form was given, or says why not in that form, asked
    /// again with everything still typed: a line at the window's foot for a
    /// second or two was missed, and the card seemed to vanish (#2948).
    private func kept(_ keep: () throws -> Void) -> String? {
        do { try keep() } catch CardTrouble.unread(let status) {
            // Probably kept: asked again, it would be added twice.
            browser.announce(CardTrouble.unread(status).words, seconds: 10)
        } catch { return CardKeeper.words(for: error) }
        browser.cardsChanged &+= 1
        return nil
    }

    /// The number is shown only once the Mac's owner has said yes.
    private func edit(_ card: SavedCard) {
        CardProof.ask("settings", reason: "show your \(card.title)") { context in
            guard let context else {
                // A cancel is the person's own; nothing to ask with isn't.
                if !CardKeeper.macHasPassword { browser.announce(CardKeeper.needsPassword) }
                return
            }
            guard let secret = CardKeeper.shelf.secret(of: card.id, context: context) else {
                browser.announce("The keychain didn't hand the card over", seconds: 6)
                return
            }
            CardEditor.card(title: "Edit \(card.title)", confirm: "Save", initial: (secret, card.nickname)) { changed, nickname in
                kept { try CardKeeper.shelf.keep(changed, nickname: nickname, replacing: card.id) }
            }
        }
    }

    private func remove(_ card: SavedCard) {
        Ask.sure("Remove \(card.title)?", detail: "It's taken out of this Mac's keychain.", confirm: "Remove") {
            if !CardKeeper.shelf.remove(card: card.id) { browser.announce("The keychain didn't remove the card", seconds: 6) }
            browser.cardsChanged &+= 1
        }
    }

    private func addAddress() {
        CardEditor.address(title: "Add an Address", confirm: "Add", initial: SavedAddress()) { place in
            kept { try CardKeeper.shelf.keep(place) }
        }
    }

    private func edit(_ place: SavedAddress) {
        CardEditor.address(title: "Edit Address", confirm: "Save", initial: place) { changed in
            kept { try CardKeeper.shelf.keep(changed) }
        }
    }

    private func remove(_ place: SavedAddress) {
        Ask.sure("Remove this address?", detail: place.oneLine, confirm: "Remove") {
            if !CardKeeper.shelf.remove(address: place.id) { browser.announce("The keychain didn't remove the address", seconds: 6) }
            browser.cardsChanged &+= 1
        }
    }
}

/// The forms behind Add and Edit: an alert with a few boxes, asked again
/// with what was wrong until it is right or cancelled. `then` keeps it, and
/// answers why it couldn't, or nil. Never in a test run,
/// which has no screen to put it on (bench `cards` adds them there).
@MainActor
enum CardEditor {
    private static func box(_ placeholder: String, _ value: String, width: CGFloat = 300) -> NSTextField {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: width, height: 24))
        field.placeholderString = placeholder
        field.stringValue = value
        return field
    }

    private static func stack(_ rows: [(String, NSView)]) -> NSView {
        let grid = NSGridView(views: rows.map { label, view in
            let name = NSTextField(labelWithString: label)
            name.alignment = .right
            return [name, view]
        })
        grid.rowSpacing = 6
        grid.columnSpacing = 8
        grid.frame = NSRect(x: 0, y: 0, width: 420, height: CGFloat(rows.count) * 30)
        return grid
    }

    static func card(title: String, confirm: String, initial: (CardSecret, String)?, problem: String? = nil,
                     typed: [String]? = nil, then: @escaping (CardSecret, String) -> String?) {
        guard !Store.testing else { return }
        let number = box("1234 5678 9012 3456", typed?[0] ?? initial?.0.number ?? "")
        let expiry = box("MM/YY", typed?[1] ?? initial?.0.expiry.short ?? "", width: 90)
        let holder = box("As written on the card", typed?[2] ?? initial?.0.holder ?? "")
        let nickname = box("Optional, such as Work", typed?[3] ?? initial?.1 ?? "")
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = problem ?? "Kept in this Mac's keychain only. The security code on the back is never kept: you type it each time."
        alert.accessoryView = stack([("Card number", number), ("Expires", expiry), ("Name on card", holder), ("Nickname", nickname)])
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = number
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let values = [number.stringValue, expiry.stringValue, holder.stringValue, nickname.stringValue]
        func again(_ why: String) {
            card(title: title, confirm: confirm, initial: initial, problem: why, typed: values, then: then)
        }
        guard let digits = CardNumber.clean(values[0]), CardNumber.valid(digits) else {
            again("That card number doesn't look right. Check its digits.")
            return
        }
        guard let when = CardExpiry.parse(values[1]) else {
            again("Write the expiry as on the card, such as 08/29.")
            return
        }
        let name = values[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = CardSecret(number: digits, holder: String(name.prefix(80)), expiry: when)
        if let why = then(secret, String(values[3].trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))) { again(why) }
    }

    static func address(title: String, confirm: String, initial: SavedAddress, problem: String? = nil,
                        then: @escaping (SavedAddress) -> String?) {
        guard !Store.testing else { return }
        let lines = initial.street.components(separatedBy: .newlines)
        let name = box("Full name", initial.name)
        let company = box("Optional", initial.organization)
        let line1 = box("Street and number", lines.first ?? "")
        let line2 = box("Apartment, floor (optional)", lines.dropFirst().joined(separator: ", "))
        let city = box("City", initial.city)
        let region = box("State, region (optional)", initial.region)
        let zip = box("Postal code", initial.postalCode, width: 120)
        let country = box("FR, US, GB…", initial.country, width: 70)
        let email = box("Optional", initial.email)
        let phone = box("Optional", initial.phone)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = problem ?? "Kept in this Mac's keychain only, offered under address boxes beside your card in Contacts."
        alert.accessoryView = stack([("Name", name), ("Company", company), ("Address", line1), ("", line2), ("City", city),
                                     ("Region", region), ("Postal code", zip), ("Country", country), ("Email", email), ("Phone", phone)])
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = name
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        func clean(_ field: NSTextField) -> String { String(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)) }
        var place = initial
        place.name = clean(name)
        place.organization = clean(company)
        place.street = [clean(line1), clean(line2)].filter { !$0.isEmpty }.joined(separator: "\n")
        place.city = clean(city)
        place.region = clean(region)
        place.postalCode = clean(zip)
        place.country = String(clean(country).uppercased().prefix(2))
        place.countryName = SavedAddress.countryName(place.country)
        place.email = clean(email)
        place.phone = clean(phone)
        let why = place.isEmpty ? "Fill in at least one box." : then(place)
        if let why { address(title: title, confirm: confirm, initial: place, problem: why, then: then) }
    }
}
