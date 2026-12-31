import AppKit
import CryptoKit
import os
import UniformTypeIdentifiers
import WebKit

// The questions a page is allowed to ask, and the answers it gets.
//
// WebKit does nothing with alert(), confirm(), prompt(), a file input or a
// password-protected site unless somebody answers for them — and "nothing"
// means confirm() is always false, so "leave without saving?" leaves, and a
// file picker that never opens. Each one here is the system's own sheet on the
// window the page is in, which is what every other browser on this Mac shows.

/// A question held for a tab in the background. WebKit wants every one of
/// them answered; one let go without being shown answers as dismissed.
@MainActor
/// A page's file chooser, answered exactly once. WebKit raises, ending
/// Search, when the reply it hands over is let go without being called, and
/// AppKit can let go of a sheet's completion without calling it: a crash
/// report (1.0.29, macOS 27.4) showed Search quitting on a file chooser in
/// that very way. Let go unanswered, it answers as cancelled; a second
/// answer is ignored.
final class FileChoice {
    private var reply: (([URL]?) -> Void)?

    init(_ reply: @escaping ([URL]?) -> Void) { self.reply = reply }

    func answer(_ urls: [URL]?) {
        let reply = reply
        self.reply = nil
        reply?(urls)
    }

    deinit { reply?(nil) }

    /// The types a file field takes (its accept), for the panel to grey out
    /// the rest, as in Safari. Empty shows every file: a field that names
    /// none, or names one this Mac doesn't know, where a file the page takes
    /// must never be the one that can't be picked.
    static func types(for parameters: WKOpenPanelParameters) -> [UTType] {
        func list(_ key: String) -> [String]? {
            guard parameters.responds(to: NSSelectorFromString(key)) else { return nil }
            return parameters.value(forKey: key) as? [String]
        }
        // WebKit's own, not public: MIME types as written, and the file
        // extensions they and the listed ones come to.
        guard let mimes = list("_acceptedMIMETypes"),
              let extensions = list("_allowedFileExtensions") else { return [] }
        return types(mimes: mimes, extensions: extensions)
    }

    /// The panel offers those types, with a box to tick that shows every
    /// file: a page's list can be wrong or short, and what it takes is for
    /// the page to say, never a dead end here.
    static func offer(_ types: [UTType], in panel: NSOpenPanel) {
        guard !types.isEmpty else { return }
        panel.allowedContentTypes = types
        let box = NSButton(checkboxWithTitle: "Show all files", target: nil, action: nil)
        let every = EveryFile(types: types, panel: panel)
        box.target = every
        box.action = #selector(EveryFile.switched(_:))
        // A button doesn't keep its target; the panel keeps the box.
        objc_setAssociatedObject(box, &EveryFile.key, every, .OBJC_ASSOCIATION_RETAIN)
        let row = NSStackView(views: [box])
        row.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        panel.accessoryView = row
        panel.isAccessoryViewDisclosed = true
    }

    @MainActor
    private final class EveryFile: NSObject {
        nonisolated(unsafe) static var key = 0
        let types: [UTType]
        weak var panel: NSOpenPanel?

        init(types: [UTType], panel: NSOpenPanel) {
            self.types = types
            self.panel = panel
        }

        @objc func switched(_ box: NSButton) { panel?.allowedContentTypes = box.state == .on ? [] : types }
    }

    static func types(mimes: [String], extensions: [String]) -> [UTType] {
        // WebKit leaves a MIME type it can't place out of the extensions.
        let known = mimes.allSatisfy { mime in
            if mime.hasSuffix("/*") { return ["image/*", "video/*", "audio/*"].contains(mime) }
            return UTType(mimeType: mime).map { !$0.isDynamic } ?? false
        }
        guard known, !mimes.contains("application/octet-stream") else { return [] }
        // A file's type goes by its last extension: .tar.gz is a .gz.
        let types = extensions.map { UTType(filenameExtension: ($0 as NSString).pathExtension.isEmpty
            ? $0 : ($0 as NSString).pathExtension) }
        return types.contains(nil) ? [] : types.compactMap { $0 }
    }
}

final class HeldQuestion {
    private let show: () -> Void
    private var drop: (() -> Void)?
    /// Asked over its page, whichever window that is in now: an alert,
    /// confirm, prompt or file chooser. Any other is a card of the window
    /// that held it (see handOverQuestions).
    let travels: Bool

    init(show: @escaping () -> Void, drop: @escaping () -> Void, travels: Bool = false) {
        self.show = show
        self.drop = drop
        self.travels = travels
    }

    func present() {
        // A dismissed or already presented question must not be shown again.
        guard drop != nil else { return }
        drop = nil
        show()
    }

    func dismiss() {
        let drop = drop
        self.drop = nil
        drop?()
    }

    deinit { drop?() }
}

/// A question from a page of the pair on screen, drawn over that page alone
/// (see PaneQuestionCard), so the other page goes on working. Answered
/// exactly once, whatever happens to it: WebKit wants every one answered,
/// and answering twice would crash the page. Let go unanswered — the page
/// closed, gone elsewhere, Split View turned off — it answers as dismissed.
@MainActor
final class PaneQuestion: Identifiable {
    enum Kind: Equatable { case alert, confirm, prompt(String) }

    let id = UUID()
    let tab: Tab.ID
    /// The site asking: the frame's own origin, never the page's address,
    /// so a frame from another site is named as itself.
    let host: String
    let message: String
    let kind: Kind
    /// When it came on screen: one that waited behind another counts from
    /// then, or the click that answered the first would answer it too.
    var asked = Date()
    /// More than this is no question, and laying out millions of letters
    /// stopped the whole app: the rest is cut.
    static let longest = 10_000
    private var reply: ((Bool, String?) -> Void)?

    init(tab: Tab.ID, host: String, message: String, kind: Kind, reply: @escaping (Bool, String?) -> Void) {
        self.tab = tab
        self.host = host
        self.message = message.utf8.count > Self.longest ? String(message.unicodeScalars.prefix(Self.longest)) + "…" : message
        self.kind = kind
        self.reply = reply
    }

    func answer(ok: Bool, text: String? = nil) {
        let reply = reply
        self.reply = nil
        reply?(ok, text)
    }

    deinit { reply?(false, nil) }
}

extension Browser {
    // MARK: - asked over one page of a pair

    /// The tab asking, when it is a page of the pair on screen: its question
    /// goes over it, not over the window.
    private func paneAsking(_ webView: WKWebView) -> Tab? {
        guard let pair = activeSplit,
              let tab = tabs.first(where: { $0.built === webView }), pair.contains(tab.id) else { return nil }
        return tab
    }

    /// A small window's page asks over itself (LittleAsks), never in a sheet:
    /// a sheet takes the window's close button away and ⌘W with it, so a page
    /// that kept asking could not be closed, only answered (by email, 29 Dec).
    private func askInLittle(_ webView: WKWebView, frame: WKFrameInfo, message: String, kind: PaneQuestion.Kind,
                             reply: @escaping (Bool, String?) -> Void) -> Bool {
        guard let tab = littleTab(for: webView), let little = LittleWindow.holding(tab.id) else { return false }
        little.asks.ask(PaneQuestion(tab: tab.id, host: frame.securityOrigin.host, message: message, kind: kind, reply: reply))
        return true
    }

    private func askInPane(_ tab: Tab, frame: WKFrameInfo, message: String, kind: PaneQuestion.Kind,
                           reply: @escaping (Bool, String?) -> Void) {
        let host = frame.securityOrigin.host
        paneQuestions.append(PaneQuestion(tab: tab.id, host: host, message: message, kind: kind, reply: reply))
    }

    /// The card's buttons, and the bench.
    func answer(_ question: PaneQuestion, ok: Bool, text: String? = nil) {
        question.answer(ok: ok, text: text)
        paneQuestions.removeAll { $0.id == question.id }
    }

    /// A page closed, gone to another address, or out of Split View: what it
    /// asked is answered as dismissed.
    func dropQuestions(for tab: Tab.ID? = nil) {
        if let tab { LittleWindow.holding(tab)?.asks.drop() }
        // Its question up over the window, too: closed with ⌘W, the tab went
        // and its alert stayed, a page that was no longer there asking.
        if let tab, let alert = askedOver.removeValue(forKey: tab), let window = alert.window.sheetParent {
            window.endSheet(alert.window, returnCode: .cancel)
        }
        let dropping = paneQuestions.filter { tab == nil || $0.tab == tab }
        guard !dropping.isEmpty else { return }
        paneQuestions.removeAll { question in dropping.contains { $0.id == question.id } }
        for question in dropping { question.answer(ok: false) }
    }

    // MARK: - alert, confirm, prompt

    /// A page's question goes over its own page only. One from a tab in the
    /// background — or in another space — waits until you go to that tab, as
    /// in Safari and Chrome: over the tab in front, a prompt() asking for a
    /// password would pass for that page's. A tab closed first gets the
    /// answer a dismissed dialog gives. A peek hidden behind another tab
    /// (see peekInFront), or waiting on a tab that isn't in front, waits the
    /// same way, until it is in front again.
    @discardableResult
    func ask(from webView: WKWebView, travels: Bool = false, show: @escaping () -> Void, drop: @escaping () -> Void) -> HeldQuestion? {
        let known = tabs + parkedTabs + allPeekPages
        // Questions from tabs that have gone some other way than close(_:).
        for id in heldDialogs.keys where !known.contains(where: { $0.id == id }) {
            heldDialogs.removeValue(forKey: id)?.forEach { $0.dismiss() }
        }
        guard let tab = known.first(where: { $0.built === webView }), tab.id != activeID,
              tab.id != peekTab?.id || !peekInFront else {
            show()
            return nil
        }
        let question = HeldQuestion(show: show, drop: drop, travels: travels)
        heldDialogs[tab.id, default: []].append(question)
        return question
    }

    /// A page going to another window with its tab, Move the page to the
    /// window you're using on (Twins.takeLivePage, handOffLivePages): what
    /// it asked here, still waiting. An alert, confirm, prompt or file
    /// chooser goes with it, to be asked over the page there when its tab
    /// is in front (takeQuestions). Any other, a card of this window's, is
    /// answered no, as when a page goes out of a pair, and the page may ask
    /// again where it is.
    func handOverQuestions(for id: Tab.ID) -> [HeldQuestion] {
        let held = heldDialogs.removeValue(forKey: id) ?? []
        for question in held where !question.travels { question.dismiss() }
        return held.filter(\.travels)
    }

    /// Questions handed over with a page come to (handOverQuestions), held
    /// here until its tab is in front, or asked at once if it is.
    func takeQuestions(_ held: [HeldQuestion], for id: Tab.ID) {
        guard !held.isEmpty else { return }
        if activeID == id { return held.forEach { $0.present() } }
        heldDialogs[id, default: []] += held
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        // WebKit runs a page and the pages it opened in one process, and an
        // alert waiting for its answer stops every page in it: Google Meet,
        // joined from Calendar's Join button, froze, picture and sound, at
        // Calendar's reminder, held until you went to Calendar's tab. An
        // alert has no answer to give, so with a call in its process the
        // page goes on at once; its message is still shown as before.
        let answered = Dialogs.stopsCall(process: WebProcess.id(of: webView), calls: Self.callProcesses)
        if answered { completionHandler() }
        let done: () -> Void = answered ? {} : completionHandler
        if let tab = paneAsking(webView) {
            return askInPane(tab, frame: frame, message: message, kind: .alert) { _, _ in done() }
        }
        if askInLittle(webView, frame: frame, message: message, kind: .alert, reply: { _, _ in done() }) { return }
        ask(from: webView, travels: true, show: { [weak self] in
            guard let self else { return done() }
            let alert = Dialogs.alert(from: frame, saying: message)
            alert.addButton(withTitle: "OK")
            self.showAsked(alert, over: webView) { _ in done() }
        }, drop: done)
    }

    /// The WebKit processes of the pages on a call (Tab.onCall), in every
    /// window: a page opened from another window's tab can share its process.
    static var callProcesses: [pid_t] {
        Browsers.all.flatMap { $0.tabs + $0.parkedTabs + [$0.peekTab].compactMap { $0 } }
            .filter(\.onCall).compactMap { $0.built.flatMap(WebProcess.id) }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        if let tab = paneAsking(webView) {
            return askInPane(tab, frame: frame, message: message, kind: .confirm) { ok, _ in completionHandler(ok) }
        }
        if askInLittle(webView, frame: frame, message: message, kind: .confirm, reply: { ok, _ in completionHandler(ok) }) { return }
        ask(from: webView, travels: true, show: { [weak self] in
            guard let self else { return completionHandler(false) }
            let alert = Dialogs.alert(from: frame, saying: message)
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            self.showAsked(alert, over: webView) { answer in
                completionHandler(answer == .alertFirstButtonReturn)
            }
        }, drop: { completionHandler(false) })
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        if let tab = paneAsking(webView) {
            return askInPane(tab, frame: frame, message: prompt, kind: .prompt(defaultText ?? "")) { ok, text in
                completionHandler(ok ? (text ?? "") : nil)
            }
        }
        if askInLittle(webView, frame: frame, message: prompt, kind: .prompt(defaultText ?? ""),
                       reply: { ok, text in completionHandler(ok ? (text ?? "") : nil) }) { return }
        ask(from: webView, travels: true, show: { [weak self] in
            guard let self else { return completionHandler(nil) }
            let alert = Dialogs.alert(from: frame, saying: prompt)
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Cancel")
            let field = NSTextField(string: defaultText ?? "")
            field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            self.showAsked(alert, over: webView) { answer in
                completionHandler(answer == .alertFirstButtonReturn ? field.stringValue : nil)
            }
        }, drop: { completionHandler(nil) })
    }

    /// Shown over the window, and kept by the tab asking, so that it goes
    /// with the tab (dropQuestions): ended, it answers as dismissed.
    ///
    /// `while (true) alert()` kept the window under its sheet, OK after OK,
    /// only closing the tab getting you out. A page past its third question
    /// in a row, each asked the moment the last was answered, gets a box to
    /// tick that stops it, as in Chrome: from then on it is answered as
    /// dismissed until it has let a second go by. Never without the tick: a
    /// guessing game or a form made of prompts asks just as fast.
    private func showAsked(
        _ alert: NSAlert, over webView: WKWebView, then finish: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        let page = ObjectIdentifier(webView)
        var inARow = 1
        if let last = askedLast, last.page == page, Date().timeIntervalSince(last.at) < 1 {
            guard !last.stopped else {
                askedLast?.at = Date()
                return finish(.cancel)
            }
            inARow = last.inARow + 1
        }
        if inARow > 3 {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Stop this page from asking"
        }
        let tab = (tabs + parkedTabs).first { $0.built === webView }?.id
        if let tab { askedOver[tab] = alert }
        Dialogs.show(alert, over: webView) { [weak self] answer in
            let stopped = alert.showsSuppressionButton && alert.suppressionButton?.state == .on
            self?.askedLast = (page, Date(), inARow, stopped)
            if let tab, self?.askedOver[tab] === alert { self?.askedOver[tab] = nil }
            finish(answer)
        }
    }

    // MARK: - choosing a file

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        // Answered exactly once whatever becomes of the panel (see
        // FileChoice): a reply let go unanswered ends Search.
        let completionHandler = FileChoice(completionHandler).answer
        // A coding agent's page never has a file chosen for it: that is
        // yours to do, in a tab of yours.
        if tab(for: webView)?.agent == true {
            AgentControl.log.notice("a file chooser in an agent's tab was refused")
            return completionHandler(nil)
        }
        // Over its own page only, as its other questions are (see ask): a
        // page behind, or the other page of a pair, choosing a file would
        // have it chosen under the page you are looking at. A test run never
        // shows one — it would be a window on the screen of whoever is
        // working beside it — and is answered as cancelled.
        if Store.testing {
            Dialogs.askedInTest.append("Choose a file (\(frame.securityOrigin.host))")
            return completionHandler(nil)
        }
        ask(from: webView, travels: true, show: {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = parameters.allowsDirectories
            panel.allowsMultipleSelection = parameters.allowsMultipleSelection
            panel.resolvesAliases = true
            // A folder is taken whole, whatever is in it.
            if !parameters.allowsDirectories {
                FileChoice.offer(FileChoice.types(for: parameters), in: panel)
            }
            // The site the file goes to, named.
            let host = frame.securityOrigin.host
            panel.message = host.isEmpty ? "Choose a file for this page" : "Choose a file for \(host)"
            let finish: (NSApplication.ModalResponse) -> Void = { answer in
                completionHandler(answer == .OK ? panel.urls : nil)
            }
            if let window = Dialogs.window(for: webView) {
                panel.beginSheetModal(for: window, completionHandler: finish)
            } else {
                finish(panel.runModal())
            }
        }, drop: { completionHandler(nil) })
    }

    // MARK: - a site that asks who you are, or can't prove who it is

    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        switch space.authenticationMethod {
        case NSURLAuthenticationMethodServerTrust:
            trust(webView, challenge, completionHandler)
        case NSURLAuthenticationMethodHTTPBasic,
             NSURLAuthenticationMethodHTTPDigest,
             NSURLAuthenticationMethodNTLM:
            signIn(webView, challenge, completionHandler)
        case NSURLAuthenticationMethodClientCertificate:
            // Page loads and what they pull in alike (ClientCertificates.swift).
            clientCertificate(webView, challenge, completionHandler)
        default:
            completionHandler(.performDefaultHandling, nil)
        }
    }

    /// Every https connection comes through here, not only the broken ones,
    /// so the certificate is checked first and the system is left to it when
    /// it holds up. When it doesn't: this Mac itself — localhost and its
    /// loopback addresses, which nothing on the network can stand in for —
    /// is taken on trust; anything else, a .local name or a private address
    /// on the same Wi-Fi included, is asked about, once per site per launch,
    /// and only for the page itself, never for something a page pulled in.
    private func trust(
        _ webView: WKWebView,
        _ challenge: URLAuthenticationChallenge,
        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        // Checked away from the main thread: the check may go to the network
        // (a missing intermediate, revocation) and wait on trustd, and a page
        // like Gmail or YouTube opens dozens of connections as it loads, each
        // one asking. On the main thread every wait was the window's.
        Dialogs.evaluate(trust) { [weak self] trusted in
            if trusted { return completionHandler(.performDefaultHandling, nil) }
            guard let self else { return completionHandler(.cancelAuthenticationChallenge, nil) }
            self.untrusted(webView, challenge, trust, completionHandler)
        }
    }

    /// A certificate the system doesn't hold up (see `trust`).
    private func untrusted(
        _ webView: WKWebView,
        _ challenge: URLAuthenticationChallenge,
        _ trust: SecTrust,
        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let host = challenge.protectionSpace.host.lowercased()
        // The exact certificate that was shown, not the site: another bad one
        // on the same name asks again.
        let excuse = Dialogs.excuse(host, trust)
        if Dialogs.isLoopback(host) || Dialogs.excused.contains(excuse) {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        // A picture, a script, a font from a site with a bad certificate is
        // simply not loaded. Only the page you asked for is worth a question.
        guard let tab = tab(for: webView),
              (tab.address?.host() ?? tab.pending?.host())?.lowercased() == host
        else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        // One question for all the page's connections meeting this
        // certificate at once (TrustAnswers, #2054): this one waits on it if
        // it is up already, or takes the answer given a moment ago.
        let asker = tab.id
        let asks = TrustAnswers.shared.join(excuse, tab: asker) { ok in
            if ok {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }
        guard asks else { return }
        // Over its own tab only, as a page's own questions are (see ask).
        // Always the same question, whatever the network: a name it could
        // be told to soften the wording for is a name a network in the
        // middle chooses, so none is (#1990).
        func question() {
            ask(from: webView, show: {
                let alert = NSAlert()
                alert.messageText = "\(host) can't prove who it is"
                alert.informativeText = "Its certificate isn't trusted by this Mac. Someone could be reading what you send. Continue only if you know why it looks like this."
                alert.alertStyle = .warning
                alert.addButton(withTitle: "Go Back")
                alert.addButton(withTitle: "Continue Anyway")
                Dialogs.show(alert, over: webView) { answer in
                    guard answer == .alertSecondButtonReturn else {
                        TrustAnswers.shared.answer(excuse, tab: asker, ok: false)
                        return
                    }
                    Dialogs.excused.insert(excuse)
                    TrustAnswers.shared.answer(excuse, tab: asker, ok: true)
                }
            }, drop: { TrustAnswers.shared.answer(excuse, tab: asker, ok: false) })
        }
        // Wi-Fi that wants a sign-in answers every https name with a
        // certificate of its own, and "can't prove who it is" over google.com
        // is the wrong thing to say about that. Asked first (and only with
        // Wi-Fi sign-in on): if a sign-in network is what this is, the page is
        // let go and the bar at the foot of the window says what to do. The
        // sign-in's own name, and local and private ones, still get the question.
        guard CaptivePortal.shared.isOn, CaptivePortal.shared.mayBeIntercepted(host) else {
            question()
            return
        }
        Task { @MainActor in
            if await CaptivePortal.shared.confirm() {
                tab.failure = "This Wi-Fi needs you to sign in first."
                TrustAnswers.shared.answer(excuse, tab: asker, ok: false)
            } else {
                question()
            }
        }
    }

    /// A site behind a name and a password — a staging server, a router. One
    /// wrong answer gets another go; the second is taken as "not for me".
    private func signIn(
        _ webView: WKWebView,
        _ challenge: URLAuthenticationChallenge,
        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.previousFailureCount < 2 else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        // A tab behind yours asking for a name and a password would put the
        // question over the page you are looking at, where it would pass for
        // that page's. It waits for its own tab, as a page's questions do.
        ask(from: webView, show: { [weak self] in
            guard let self else { return completionHandler(.cancelAuthenticationChallenge, nil) }
            let key = self.httpAuthSpace(for: webView, challenge: challenge)
            let kept = key.flatMap { Vault.kept(forHTTP: $0).first }
            let fill: (Bool) -> Void = { [weak self] allowed in
                guard let self, self.httpAuthSpace(for: webView, challenge: challenge) == key else {
                    return completionHandler(.cancelAuthenticationChallenge, nil)
                }
                let saved = allowed ? key.flatMap { Vault.httpCredential(for: $0) } : nil
                self.askSignIn(webView, challenge, saved: saved, rememberedUser: kept?.user, completionHandler)
            }
            if kept != nil, self.prefs.asksBeforeFilling {
                Vault.FillProof.ask(challenge.protectionSpace.host, shy: false, fill)
            } else {
                fill(true)
            }
        }, drop: { completionHandler(.cancelAuthenticationChallenge, nil) })
    }

    private func httpAuthSpace(for webView: WKWebView, challenge: URLAuthenticationChallenge) -> HTTPAuthSpace? {
        // Filled and remembered only for the page you asked for, as trust()
        // judges it: a picture or a frame from another server asking gets
        // the plain prompt, with Remember off.
        guard webView.configuration.websiteDataStore.isPersistent,
              let tab = popupTab(for: webView), !tab.shy, !tab.agent,
              HTTPAuthentication.forPage(tab.address?.host() ?? tab.pending?.host(), asking: challenge.protectionSpace.host)
        else { return nil }
        return HTTPAuthSpace(challenge.protectionSpace)
    }

    private func askSignIn(
        _ webView: WKWebView,
        _ challenge: URLAuthenticationChallenge,
        saved: HTTPAuthCredential?,
        rememberedUser: String?,
        _ completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let key = httpAuthSpace(for: webView, challenge: challenge)
        let prompt = HTTPAuthPrompt(space: challenge.protectionSpace, failures: challenge.previousFailureCount, canRemember: key != nil)
        prompt.name.stringValue = challenge.proposedCredential?.user ?? ""
        if let rememberedUser {
            prompt.remember.state = .on
            if prompt.name.stringValue.isEmpty { prompt.name.stringValue = rememberedUser }
        }
        if let saved {
            prompt.name.stringValue = saved.user
            prompt.password.stringValue = saved.password
        }
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] answer in
            guard answer == .alertFirstButtonReturn else {
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
            let credential = prompt.credential
            if let key, self?.httpAuthSpace(for: webView, challenge: challenge) == key {
                if HTTPAuthentication.submit(credential, for: key, remember: prompt.remember.state == .on,
                                             remembered: rememberedUser) {
                    self?.relist()
                } else {
                    self?.announce("The keychain couldn't update this sign-in. It will be used for this session.")
                }
            }
            completionHandler(.useCredential, credential.credential)
        }
        if Store.testing, let answer = HTTPAuthPrompt.answerInTest {
            answer(prompt, finish)
        } else {
            Dialogs.show(prompt.alert, over: webView, then: finish)
        }
    }

    // MARK: - a page whose process went away

    /// WebKit runs each page in a process of its own, and the system kills
    /// those under memory pressure — background tabs first. Left alone, the
    /// tab shows white until somebody thinks to reload. Saying so, with the
    /// one thing worth offering, is what the failure view is for.
    ///
    /// WebKit's private form of the callback, which says why the process
    /// went (see PageEnd). Answered, WebKit calls it in place of the public
    /// one below, which stays for a WebKit that doesn't know this one.
    @objc(_webView:webContentProcessDidTerminateWithReason:)
    func webView(_ webView: WKWebView, webContentProcessDidTerminateWithReason reason: Int) {
        pageProcessEnded(webView, PageEnd(webKit: reason))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageProcessEnded(webView, .unknown)
    }

    /// Said in the system log, so a page that kept reloading or went white
    /// can be traced afterwards to why: the reason, and what was done about
    /// it. The site stays private there; the reason doesn't.
    private static let pageLog = Logger(subsystem: "com.officecommun.search", category: "Pages")

    private func pageProcessEnded(_ webView: WKWebView, _ end: PageEnd) {
        (webView as? PageView)?.pendingBack = nil
        WebMIDI.reset(webView)
        cancelDisplay(for: webView)
        if let asking = certificateTab(for: webView) { dropCertificateAsks(for: asking.id) }
        if let any = anyTab(for: webView) { clearPictureInPicture(for: any) }
        // A peek's, a small window's and another space's page too
        // (popupTab), not only this space's row, or those stayed white.
        guard let tab = popupTab(for: webView) else { return }
        dropQuestions(for: tab.id)
        // Questions held for when it's shown went with the page; shown later,
        // a dead page's confirm() would come up over the reloaded one.
        heldDialogs.removeValue(forKey: tab.id)?.forEach { $0.dismiss() }
        let host = tab.address?.host() ?? ""
        // An extension's page shares its process with the extension's
        // worker: its ports to apps on the Mac went with it.
        if #available(macOS 15.4, *), tab.address?.scheme == "chrome-extension", !host.isEmpty {
            ExtensionNative.processEnded(of: host, end.name)
        }
        // On screen, either half of a pair: straight back, a reload beats a
        // white page with a button on it — unless it keeps dying (see
        // recoverFromCrash). Behind another tab: the moment you come back to it.
        // A small window is on screen whenever it's open, and only the top of
        // a peek stack in front is; the pages under it and the stacks waiting
        // on their tabs wait too (followPeek brings one back when it's shown).
        let onScreen = visibleTabIDs.contains(tab.id)
            || (anyTab(for: webView) == nil && (tab === peekTab ? peekInFront
                                                : !allPeekPages.contains { $0 === tab }))
        let outcome: String
        if onScreen, !tab.isBlank {
            outcome = tab.recoverFromCrash(end) ? "loaded again" : "kept dying, left for Try again"
        } else {
            tab.stale = true
            outcome = "loaded again when shown"
        }
        Self.pageLog.error("A page's process ended (\(end.name, privacy: .public)) on \(host, privacy: .private): \(outcome, privacy: .public)")
    }
}

enum Dialogs {
    /// Whether a page waiting on an alert would stop a call: one of the
    /// pages on a call runs in its WebKit process. A page with no process to
    /// name stops nothing that can be told.
    static func stopsCall(process: pid_t?, calls: [pid_t]) -> Bool {
        guard let process else { return false }
        return calls.contains(process)
    }

    /// Bad certificates that were accepted, each with its site, for this
    /// launch only. See `excuse`.
    static var excused = Set<String>()

    /// Where a site's certificate is checked: never the main thread, which
    /// Apple's own documentation warns against, since the check can wait on
    /// the network.
    private static let trustQueue = DispatchQueue(label: "Search.trust", qos: .userInitiated, attributes: .concurrent)

    /// For tests: whether the last check ran on the main thread.
    nonisolated(unsafe) static var lastCheckOnMain: Bool?

    /// Whether the system trusts `trust`, checked on `trustQueue`, answered
    /// on the main thread.
    static func evaluate(_ trust: SecTrust, then answer: @escaping @MainActor (Bool) -> Void) {
        nonisolated(unsafe) let trust = trust
        nonisolated(unsafe) let answer = answer
        trustQueue.async {
            lastCheckOnMain = Thread.isMainThread
            let trusted = SecTrustEvaluateWithError(trust, nil)
            DispatchQueue.main.async { MainActor.assumeIsolated { answer(trusted) } }
        }
    }

    /// A site and the SHA-256 of the leaf certificate it showed.
    static func excuse(_ host: String, _ trust: SecTrust) -> String {
        let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
        let der = leaf.map { SecCertificateCopyData($0) as Data } ?? Data()
        return host + "|" + SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
    }

    static func alert(from frame: WKFrameInfo, saying message: String) -> NSAlert {
        let alert = NSAlert()
        // The site's name as the title, so a page can't dress its message up
        // as one from the system or from the browser.
        let host = frame.securityOrigin.host
        alert.messageText = host.isEmpty ? "This page says" : host
        alert.informativeText = message
        alert.alertStyle = .informational
        return alert
    }

    /// The window the page is in, or the browser's window for a tab that
    /// isn't on stage right now.
    static func window(for webView: WKWebView) -> NSWindow? {
        webView.window ?? NSApp.mainWindow ?? NSApp.windows.first { $0.contentView != nil && $0.isVisible }
    }

    /// A test run's questions, in the order they would have been shown.
    static var askedInTest: [String] = []

    /// For tests: "Stop this page from asking" ticked wherever it is offered.
    static var stopsInTest = false

    static func show(
        _ alert: NSAlert,
        over webView: WKWebView,
        then finish: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        // A test run never shows one — a sheet, or a window of its own for a
        // page without one, would be on the screen of whoever is working
        // beside it. What it would have asked is written down (bench probe),
        // and it is answered as if cancelled.
        if Store.testing {
            askedInTest.append(alert.messageText)
            if stopsInTest, alert.showsSuppressionButton { alert.suppressionButton?.state = .on }
            finish(.cancel)
            return
        }
        if let window = window(for: webView) {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(alert.runModal())
        }
    }

    /// This Mac itself: a certificate here can only have been made here.
    /// Only the names that can't mean anything else: localhost, and the
    /// loopback addresses written as addresses — four numbers and nothing
    /// more, so 127.0.0.1.example.com is a website like any other.
    static func isLoopback(_ host: String) -> Bool {
        if host == "localhost" || host == "::1" || host == "[::1]" { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else { return false }
        return parts[0] == "127"
    }
}
