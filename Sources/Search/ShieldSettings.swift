import SwiftUI

struct ShieldSettings: View {
    @ObservedObject private var shield = Shield.shared
    @ObservedObject private var custom = CustomFilters.shared
    @State private var site = ""
    @State private var listURL = ""
    @State private var draft = ""

    private var newSite: String? {
        Shield.normalizedHost(site).flatMap { shield.paused.contains($0) ? nil : $0 }
    }

    private var newList: URL? {
        CustomFilters.subscriptionURL(listURL).flatMap { custom.lists.contains($0.absoluteString) ? nil : $0 }
    }

    var body: some View {
        Rule()
        Line("Sites it's off for", "Includes subdomains. Open pages change when reloaded.") {
            HStack(spacing: 8) {
                TextField("Site", text: $site, prompt: Text(verbatim: "example.com"))
                    .frame(maxWidth: 145)
                    .onSubmit(addSite)
                Pill("Add", action: addSite)
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(newSite == nil)
            }
        }
        ForEach(shield.paused.sorted(), id: \.self) { host in
            Rule()
            Line(host) {
                Pill("Remove") { shield.pause(host, false) }
                    .accessibilityLabel("Remove \(host) from sites Shield is off for")
            }
        }
        Rule()
        Line("Use my own filters", "Add rules and filter lists in uBlock Origin or Adblock Plus syntax.") {
            Switch(on: Binding(get: { custom.enabled }, set: custom.setEnabled))
                .accessibilityLabel("Use my own filters")
        }
        if custom.enabled {
            customSettings
        }
    }

    private var customSettings: some View {
        Group {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("My filters").font(.system(size: 13)).foregroundStyle(Palette.ink)
                    Spacer()
                    Pill("Save") { custom.save(draft) }.disabled(draft == custom.myFilters)
                }
                TextEditor(text: $draft)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(height: 100)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.hairline))
                    .accessibilityLabel("My filters")
                Text("Enter one filter per line. Exceptions apply to custom filters only. Use Sites it's off for to turn off all Shield blocking for a site.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .onAppear { draft = custom.myFilters }
            .onChange(of: custom.myFilters) { old, new in
                if draft == old { draft = new }
            }
            Rule()
            Line("Filter subscriptions", "Add an HTTPS filter list URL.") {
                HStack(spacing: 8) {
                    TextField("Filter list URL", text: $listURL, prompt: Text(verbatim: "https://example.com/filters.txt"))
                        .frame(maxWidth: 160)
                        .onSubmit(addList)
                    Pill("Add", action: addList)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(newList == nil)
                    FilterListMenu(custom: custom)
                }
            }
            ForEach(custom.lists, id: \.self) { list in
                Rule()
                Line(list, listStatus(list)) {
                    Pill("Remove") { custom.remove(list) }
                        .accessibilityLabel("Remove subscription \(list)")
                }
            }
            Rule()
            Line("\(custom.ruleCount) rules, \(custom.skippedCount) skipped",
                 custom.trouble ?? (custom.refreshing ? "Updating subscriptions…"
                    : (custom.compiling ? "Preparing filters, this can take a few minutes…" : nil))) {
                Pill("Update now") { custom.updateNow() }
                    .disabled(custom.lists.isEmpty || custom.refreshing)
            }
        }
    }

    private func addSite() {
        guard let host = newSite else { return }
        shield.pause(host, true)
        site = ""
    }

    private func addList() {
        guard let url = newList else { return }
        custom.add(url)
        listURL = ""
    }

    private func listStatus(_ list: String) -> String? {
        let date = custom.lastUpdated[list]?.formatted(date: .abbreviated, time: .shortened)
        if let trouble = custom.listTrouble[list] {
            if let date { return "\(trouble). Last updated \(date)" }
            return trouble
        }
        return date.map { "Last updated \($0)" }
    }
}

struct FilterListMenu: View {
    @ObservedObject var custom: CustomFilters

    // The Mac's first preferred language picks at most one supplement.
    private static let choices = lists(for: Locale.preferredLanguages.first)

    static func lists(for language: String?) -> [(name: String, url: URL)] {
        var choices = [
            ("EasyList", "https://easylist.to/easylist/easylist.txt"),
            ("EasyPrivacy", "https://easylist.to/easylist/easyprivacy.txt"),
            ("EasyList Cookie", "https://secure.fanboy.co.nz/fanboy-cookiemonster.txt"),
            ("Fanboy's Annoyances", "https://secure.fanboy.co.nz/fanboy-annoyance.txt"),
        ]
        let code = language.flatMap { Locale(identifier: $0).language.languageCode?.identifier }
        let downloads = "https://easylist-downloads.adblockplus.org/"
        switch code {
        case "fr": choices.append(("Liste FR", "https://raw.githubusercontent.com/easylist/listefr/master/liste_fr.txt"))
        case "de": choices.append(("EasyList Germany", "https://easylist.to/easylistgermany/easylistgermany.txt"))
        case "es": choices.append(("EasyList Spanish", downloads + "easylistspanish.txt"))
        case "it": choices.append(("EasyList Italy", downloads + "easylistitaly.txt"))
        case "nl": choices.append(("EasyList Dutch", downloads + "easylistdutch.txt"))
        case "pl": choices.append(("EasyList Polish", downloads + "easylistpolish.txt"))
        case "pt": choices.append(("EasyList Portuguese", downloads + "easylistportuguese.txt"))
        case "zh": choices.append(("EasyList China", downloads + "easylistchina.txt"))
        case "cs", "sk":
            choices.append(("EasyList Czech and Slovak", "https://raw.githubusercontent.com/tomasko126/easylistczechandslovak/master/filters.txt"))
        case "lt":
            choices.append(("EasyList Lithuania", "https://raw.githubusercontent.com/EasyList-Lithuania/easylist_lithuania/master/easylistlithuania.txt"))
        case "he":
            choices.append(("EasyList Hebrew", "https://raw.githubusercontent.com/easylist/EasyListHebrew/master/EasyListHebrew.txt"))
        case "ko": choices.append(("KoreanList", downloads + "koreanlist.txt"))
        case "ar": choices.append(("Liste AR", downloads + "liste_ar.txt"))
        case "lv":
            choices.append(("Latvian List", "https://raw.githubusercontent.com/Latvian-List/adblock-latvian/master/lists/latvian-list.txt"))
        case "id":
            choices.append(("ABPindo", "https://raw.githubusercontent.com/heradhis/indonesianadblockrules/master/subscriptions/abpindo.txt"))
        case "vi": choices.append(("ABPVN List", "https://abpvn.com/filter/abpvn-IPl6HE.txt"))
        case "bg": choices.append(("Bulgarian list", "https://stanev.org/abp/adblock_bg.txt"))
        case "da", "no", "nb", "nn", "is", "fo", "kl", "fi":
            choices.append(("Nordic Filters", "https://raw.githubusercontent.com/DandelionSprout/adfilt/master/NorwegianExperimentalList%20alternate%20versions/NordicFiltersABP-Inclusion.txt"))
        case "bn", "gu", "hi", "pa", "as", "mr", "ml", "te", "kn", "or", "ne", "si":
            choices.append(("IndianList", downloads + "indianlist.txt"))
        case "ro": choices.append(("ROList", "https://www.zoso.ro/pages/rolist.txt"))
        case "ru", "uk": choices.append(("RU AdList", downloads + "ruadlist.txt"))
        default: break
        }
        return choices.compactMap { name, text in
            CustomFilters.subscriptionURL(text).map { (name, $0) }
        }
    }

    struct Item {
        let name: String
        let url: URL
        let disabled: Bool
        let action: () -> Void
    }

    var items: [Item] {
        Self.choices.map { list in
            Item(name: list.name, url: list.url, disabled: custom.lists.contains(list.url.absoluteString),
                 action: { custom.add(list.url) })
        }
    }

    var body: some View {
        Menu("Add a List") {
            ForEach(items, id: \.url) { item in
                Button(item.name, action: item.action)
                    .disabled(item.disabled)
            }
        }
        .fixedSize()
    }
}
