import SwiftUI

enum TabLetter: String, CaseIterable, Identifiable {
    case subdomain, domain, title

    var id: String { rawValue }

    var title: String {
        switch self {
        case .subdomain: return "Subdomain first character"
        case .domain: return "Main domain first character"
        case .title: return "Title first character"
        }
    }

    @MainActor func mark(address: URL?, title: String) -> String {
        if self == .title, let first = Self.titleStart(title) {
            return Self.capital(first)
        }
        // A file on this Mac has no host: its name's first letter.
        if let address, address.isFileURL {
            let name = address.lastPathComponent.trimmingCharacters(in: CharacterSet(charactersIn: "/."))
            return name.first.map(Self.capital) ?? "\u{2022}"
        }
        var host = address?.host() ?? ""
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        if self == .domain { host = Vault.registrable(host) }
        return host.first.map(Self.capital) ?? "\u{2022}"
    }

    /// Past an unread count like "(3) " and leading punctuation, which say
    /// nothing about the page.
    private static func titleStart(_ title: String) -> Character? {
        var rest = Substring(title)
        if let count = rest.firstMatch(of: #/^\s*[(\[]\d+[)\]]/#) { rest = rest[count.range.upperBound...] }
        return rest.first { $0.isLetter || $0.isNumber || $0.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0 == "\u{FE0F}" } }
    }

    /// "ß" capitalises to two letters; a mark is one.
    private static func capital(_ character: Character) -> String {
        let upper = String(character).uppercased()
        return upper.count == 1 ? upper : String(character)
    }
}

struct TabLetterPicker: View {
    @Binding var selection: TabLetter

    var body: some View {
        Picker("Tab letters", selection: $selection) {
            ForEach(TabLetter.allCases) { choice in
                Text(choice.title).tag(choice)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}
