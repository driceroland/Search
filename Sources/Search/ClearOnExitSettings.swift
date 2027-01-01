import SwiftUI

/// Reusable accessible wrapper around Search's native `Switch` control,
/// scoped to Clear Browsing Data on Exit so unrelated Settings screens stay untouched.
struct ClearOnExitSwitch: View {
    let label: String
    let hint: String
    @Binding var on: Bool

    var body: some View {
        Switch(on: $on)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(on ? "On" : "Off")
            .accessibilityHint(hint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                withAnimation(Motion.settle) { on.toggle() }
            }
    }
}

/// Settings › Privacy › Clear Browsing Data on Exit.
///
/// Binds directly to the existing `Preferences` properties without
/// introducing a separate whitelist model or duplicating parsing logic.
struct ClearOnExitSettings: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Rule()
        Line("Cookies and sign-ins", "Signs you out of sites not listed in Sites to keep") {
            ClearOnExitSwitch(label: "Cookies and sign-ins",
                              hint: "Clears cookies and sign-ins for sites not listed in Sites to keep.",
                              on: $prefs.clearOnExitCookies)
        }
        Rule()
        Line("Site storage and cached files", "Clears caches for all sites; keeps local storage and IndexedDB for listed sites") {
            ClearOnExitSwitch(label: "Site storage and cached files",
                              hint: "Clears caches globally and removes site storage for sites not listed in Sites to keep.",
                              on: $prefs.clearOnExitStorageAndCache)
        }
        Rule()
        Line("Browsing history", "Always clears history for every site, including sites listed below") {
            ClearOnExitSwitch(label: "Browsing history",
                              hint: "Clears browsing history for every site, including sites listed in Sites to keep.",
                              on: $prefs.clearOnExitHistory)
        }
        Rule()
        Line("Site permissions", "Resets saved permissions for sites not listed in Sites to keep") {
            ClearOnExitSwitch(label: "Site permissions",
                              hint: "Resets saved permissions for sites not listed in Sites to keep.",
                              on: $prefs.clearOnExitPermissions)
        }
        Rule()
        VStack(alignment: .leading, spacing: 8) {
            Text("Sites to keep")
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
            TextEditor(text: $prefs.clearOnExitKeepSites)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 108)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.hairline))
                .accessibilityLabel("Sites to keep")
                .accessibilityHint("Enter one website or domain per line. Entered text is preserved as typed.")
            Text("One website or domain per line. Domain entries also match their subdomains. Matching sites retain their login-related cookies and storage. Browsing history and cached files are still cleared for listed sites when those categories are enabled. Bookmarks, downloads, and saved passwords are never cleared.")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
