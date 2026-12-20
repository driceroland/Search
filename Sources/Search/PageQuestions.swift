import SwiftUI

/// The same site permission question in a browser or a small popup window.
struct CaptureQuestion: View {
    @ObservedObject var browser: Browser
    let ask: Browser.CaptureAsk

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                question
                actions
            }.fixedSize()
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
        .padding(.trailing, 10)
        .padding(.vertical, 9)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 6)
    }

    private var question: some View {
        HStack(spacing: 12) {
            Image(
                systemName: ask.wants == "location" ? "location" : ask.wants == "microphone" ? "mic" : ask
                    .wants == "notifications" ? "bell"
                    : ask.wants == "cookies" ? "person.crop.circle" : "video"
            )
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Palette.muted)
            Text(
                ask.wants == "location" ? "\(ask.host) wants to know your location"
                    : ask.wants == "notifications" ? "\(ask.host) wants to send you notifications"
                    // Safari's question, in fewer words: a yes lets the framed
                    // site know you were on this one.
                    : ask.wants == "cookies" ? "\(ask.host) wants to use its cookies and website data on \(ask.under), which also lets it see you were there"
                    : "\(ask.host) wants to use your \(ask.wants)"
            )
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        HStack(spacing: 12) { buttons }
    }

    @ViewBuilder
    private var buttons: some View {
        Button { ask.once ? browser.allowCaptureOnce() : browser.allowCapture() } label: {
            Text(ask.once ? "Allow once" : "Allow")
                .foregroundStyle(Palette.ground)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Palette.ink, in: Capsule())
        }
        if ask.once, ask.keeps {
            Button("Always allow") { browser.allowCapture() }
                .foregroundStyle(Palette.ink)
        }
        Button("Don't allow") { browser.denyCapture() }
            .foregroundStyle(Palette.muted)
    }
}

/// A page asking to share the screen (Browser.askedToShareScreen): nothing
/// is shared until a screen or a window is picked in macOS's own picker,
/// which only these two answers open.
struct ScreenQuestion: View {
    @ObservedObject var browser: Browser
    let ask: Browser.CaptureAsk

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "macwindow.on.rectangle")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .padding(.top, 2)
                Text(
                    ask.sound ? "\(ask.host) wants to share your screen and your Mac's sound"
                        : "\(ask.host) wants to share your screen"
                )
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                Button { browser.denyShare() } label: {
                    Text("Don't allow")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                }
                Spacer(minLength: 8)
                // A window gives away less than a whole screen: it is the
                // one drawn as the answer.
                Button { browser.shareScreen() } label: {
                    Text("Share a Screen")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                }
                Button { browser.shareWindow() } label: {
                    Text("Share a Window")
                        .foregroundStyle(Palette.ground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Palette.ink, in: Capsule())
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.ink)
            .buttonStyle(.plain)
        }
        .frame(maxWidth: 400, alignment: .leading)
        .padding(18)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 6)
        .padding(.horizontal, 16)
    }
}

/// A password offer remains readable in the popup that submitted the form.
struct PasswordOffer: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var apple: ApplePasswords
    let offer: Browser.Offer
    @State private var username = ""

    init(browser: Browser, offer: Browser.Offer) {
        self.browser = browser
        self.apple = browser.applePasswords
        self.offer = offer
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                question
                actions
            }.fixedSize()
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
        let login = offer.login
        let place: String
        if case let .apple(origin, _) = offer.destination {
            if offer.needsUsername {
                place = "Enter the username for \(origin)"
            } else if !offer.accounts.isEmpty {
                place = "Which account changed its password on \(origin)?"
            } else if offer.changed {
                place = "Update the password for \(login.user) on \(origin) in Apple Passwords?"
            } else {
                place = apple.state == .paired
                    ? "Save the password for \(login.user) on \(origin) to Apple Passwords?"
                    : "Connect Apple Passwords to save for \(origin)."
            }
        } else {
            place = offer.changed
                ? "Update the password for \(login.user) on \(login.host)?"
                : (login.user.isEmpty
                    ? "Save this password for \(login.host)?"
                    : "Save the password for \(login.user) on \(login.host)?")
        }
        return Text(place)
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var missingUsername: Bool {
        offer.needsUsername && username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var actions: some View {
        HStack(spacing: 12) { buttons }
    }

    @ViewBuilder
    private var saveButton: some View {
        if case .apple = offer.destination {
            if offer.needsUsername {
                Button("Continue") { browser.identifyAppleAccount(username, for: offer) }
                    .disabled(missingUsername)
            } else if apple.state == .paired {
                Button(offer.changed ? "Update in Apple Passwords" : "Save to Apple Passwords") {
                    browser.keepOffer(offer)
                }
            } else {
                Button("Open Passwords Settings…") {
                    browser.show(InternalPage(.settings, SettingsPanel.Page.passwords.rawValue))
                }
            }
        } else {
            Button(offer.changed ? "Update" : "Save") { browser.keepOffer(offer) }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if offer.needsUsername {
            TextField("Username or email", text: $username)
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)
                .onSubmit { browser.identifyAppleAccount(username, for: offer) }
                .onChange(of: offer) { _, _ in username = "" }
        }
        if apple.state == .paired && !offer.accounts.isEmpty {
            Menu("Choose account") {
                ForEach(offer.accounts, id: \.self) { user in
                    Button(user) { browser.selectAppleAccount(user, for: offer) }
                }
            }
            .fixedSize()
        } else {
            saveButton
                .foregroundStyle(Palette.ground)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Palette.ink, in: Capsule())
                .opacity(missingUsername ? 0.5 : 1)
        }
        Button("Not now") { browser.dropOffer() }
            .foregroundStyle(Palette.muted)
        if !offer.changed {
            Button("Never here") { browser.neverOffer() }
                .foregroundStyle(Palette.muted)
        }
    }
}
