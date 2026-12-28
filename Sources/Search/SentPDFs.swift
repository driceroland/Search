import SwiftUI
import WebKit

// A PDF a site sends as a file to save, viewed instead (Settings › General ›
// Downloads › PDFs sent as downloads, #672). It arrives as the download it
// is, so its site is asked once: a form's answer or a link that works one time
// would be gone the second time. On Save, the default, none of this is reached.

/// What to do with a PDF a site sends as a download.
enum PDFChoice: String, CaseIterable, Identifiable {
    case save, ask, tab

    var id: String { rawValue }

    var title: String {
        switch self {
        case .save: return "Save"
        case .ask: return "Ask each time"
        case .tab: return "Open in a tab"
        }
    }
}

/// Its menu in Settings.
struct SentPDFsMenu: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Picker("PDFs sent as downloads", selection: $prefs.sentPDFs) {
            ForEach(PDFChoice.allCases) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}

enum SentPDFs {
    /// Who sent for it: you, with a click, a key or an address; the page by
    /// itself; or a tab that was showing it, asking its site for it afresh
    /// (Reload From Origin, a relaunch, ⇧⌘T).
    enum By { case you, page, again }

    /// The largest one shown. WebKit holds a whole PDF in memory, some of it
    /// twice over; one past this is saved.
    nonisolated static let most: Int64 = 100 << 20

    /// What becomes of one. Saved as ever when it came to a frame (Gmail's
    /// download button loads its file into a hidden one), when nobody asked
    /// for it, and when it is huge. `bytes` is below zero when not given.
    nonisolated static func becomes(_ choice: PDFChoice, by: By, mainFrame: Bool, bytes: Int64) -> PDFChoice {
        guard choice != .save, mainFrame, bytes <= most else { return .save }
        switch by {
        case .you: return choice
        case .page: return .save
        case .again: return .tab
        }
    }

    /// Whether an answer calls itself a PDF: by its type, or by its name
    /// where the type says only that it is a file. Its bytes have the last
    /// word (see `bytes(of:)`).
    nonisolated static func named(type: String?, name: String?) -> Bool {
        switch type?.lowercased() {
        case "application/pdf", "text/pdf": return true
        case "application/octet-stream": return name?.lowercased().hasSuffix(".pdf") == true
        default: return false
        }
    }

    /// The PDF in a file; nil for anything else, whatever it was called: a
    /// sign-in page sent under a PDF's name is never drawn as one. Mapped
    /// rather than read, and still there once the file is removed.
    nonisolated static func bytes(of file: URL) -> Data? {
        guard let bytes = try? Data(contentsOf: file, options: .mappedIfSafe), bytes.count <= most,
              bytes.prefix(1024).range(of: Data("%PDF".utf8)) != nil else { return nil }
        return bytes
    }

    // MARK: - while it arrives

    /// One folder for the run, this user's alone. A crash that leaves
    /// something in it is cleared up after at the next launch, as an import's is.
    private static let folder = ImportFile.scratchFolder()

    /// A place for one on its way to a tab, under a name that says nothing.
    static func place() -> URL? {
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])) != nil else { return nil }
        return folder.appendingPathComponent(UUID().uuidString)
    }

    /// At quit: nothing half arrived is left.
    static func empty() { try? FileManager.default.removeItem(at: folder) }

    // MARK: - the question

    /// Asked over the page that sent for it. Return views it: that saves
    /// nothing, and the file is a press away in the tab. One already in
    /// Downloads is said to be (`kept`), so that no second question follows.
    @MainActor static func question(name: String, bytes: Int64, host: String, kept: Keep?) -> NSAlert {
        let alert = NSAlert()
        let size = bytes > 0 ? bytes.formatted(.byteCount(style: .file)) + " " : ""
        // One too long would push the buttons off the screen: cut in its middle.
        let line = name.split(whereSeparator: \.isNewline).joined(separator: " ")
        let short = line.count > 80 ? line.prefix(50) + "\u{2026}" + line.suffix(29) : line
        alert.messageText = "View or download \u{201C}\(short)\u{201D}?"
        alert.informativeText = "A \(size)PDF from \(host). " + (kept.map { Browser.alreadyHere($0) }
            ?? "If you view it, you can still download it from its tab.")
        alert.addButton(withTitle: "View")
        alert.addButton(withTitle: kept == nil ? "Download" : "Download Again")
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    /// Those up, each with the tab its PDF was sent to. Not a question of the
    /// page's (Browser.askedOver), which goes as the page does: a download goes
    /// on without its page, whose address even moves as a click's load becomes one.
    @MainActor private static var asked: [(alert: NSAlert, tab: Tab.ID?)] = []

    /// Over the window its page is in, or its browser's when the tab is
    /// behind: another may well be the one in front by now.
    @MainActor static func ask(_ alert: NSAlert, for webView: WKWebView, in browser: Browser,
                               then finish: @escaping (NSApplication.ModalResponse) -> Void) {
        asked.append((alert, browser.popupTab(for: webView)?.id))
        let done: (NSApplication.ModalResponse) -> Void = { answer in
            asked.removeAll { $0.alert === alert }
            finish(answer)
        }
        guard let window = webView.window ?? browser.window, !Store.testing || Dialogs.sheetsForTest else {
            return Dialogs.show(alert, over: webView, then: done)
        }
        alert.beginSheetModal(for: window, completionHandler: done)
    }

    /// Its tab closed or put away, wherever that was, or the window it is over
    /// closing: answered Cancel.
    @MainActor static func dropQuestions(of tab: Tab.ID? = nil, over window: NSWindow? = nil) {
        for (alert, asker) in asked {
            guard let parent = alert.window.sheetParent, parent === window || tab != nil && asker == tab else { continue }
            parent.endSheet(alert.window, returnCode: .cancel)
        }
    }
}

/// One a site has sent, from its answer until it is shown or saved.
@MainActor
final class SentPDF: NSObject {
    /// Still to be asked about, or on its way to a tab.
    var choice: PDFChoice
    let address: URL
    let name: String
    let bytes: Int64
    /// From a private tab: named nowhere, whatever becomes of it (see keep).
    var shy = false
    /// Its tab had nothing in it but this, or was showing it, and waits.
    let fills: Bool
    /// Where it is being written, on its way to a tab.
    var file: URL?
    private weak var sheet: NSSavePanel?

    init(_ choice: PDFChoice, address: URL, name: String, bytes: Int64, fills: Bool) {
        self.choice = choice
        self.address = address
        self.name = name
        self.bytes = bytes
        self.fills = fills
    }

    func removeFile() {
        file.map { try? FileManager.default.removeItem(at: $0) }
        file = nil
    }

    /// With Ask where to save on, its sheet is the question, and this is the
    /// other answer to it.
    func viewButton(in sheet: NSSavePanel) -> NSView {
        self.sheet = sheet
        let row = NSStackView(views: [NSButton(title: "View in a Tab", target: self, action: #selector(view))])
        row.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        return row
    }

    @objc private func view() {
        choice = .tab
        sheet?.cancel(nil)
    }
}

/// The PDF a tab holds: reload, Back and waking draw it again from here, and
/// its site isn't asked for what it may give only once.
struct HeldPDF {
    let address: URL
    let name: String
    let bytes: Data
    /// Reload From Origin: the site is to be asked after all.
    var stale = false
    /// Its own load is on its way, which WebKit asks about like any other.
    var drawing = false

    /// What WebKit is told it came with. Never the site's own headers, whose
    /// "attachment" would keep it from drawing.
    var answer: HTTPURLResponse? {
        let name = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "document.pdf"
        return HTTPURLResponse(url: address, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": "application/pdf",
            "Content-Length": "\(bytes.count)",
            "Content-Disposition": "inline; filename*=UTF-8''\(name)",
        ])
    }
}

extension Tab {
    /// Whether what its own frame is going to is the PDF it holds. A link to
    /// the same address, or a form sent there, asks the site.
    func holdsPDF(for action: WKNavigationAction) -> Bool {
        guard let held = pdf, !held.stale, action.targetFrame?.isMainFrame == true, action.request.url == held.address,
              [.other, .reload, .backForward].contains(action.navigationType),
              (action.request.httpMethod ?? "GET").uppercased() == "GET" else { return false }
        pdf?.drawing = false
        return !held.drawing
    }

    func drawPDF() {
        guard let held = pdf, let answer = held.answer else { return }
        pdf?.drawing = true
        web.loadSimulatedRequest(URLRequest(url: held.address), response: answer, responseData: held.bytes)
    }
}

extension Browser {
    /// Who a page's next load is for, told as it starts: the click that began
    /// it is forgotten a moment later (see decidePolicyFor). In doubt, the
    /// page, and what it sends is saved as ever.
    func sender(of action: WKNavigationAction, in page: PageView) -> SentPDFs.By {
        let given = page.given
        page.given = nil
        guard prefs.sentPDFs != .save, let tab = popupTab(for: page) else { return .page }
        let url = action.request.url
        if tab.wokenTo == url { return .again }
        if let held = tab.pdf, held.stale, held.address == url, tab.committed == url { return .again }
        // A redirect on the way is still what was asked for.
        if page.sentFor != .page, page.pendingPage != nil { return page.sentFor }
        if tab.popupGesture.recent() {
            tab.click = tab.popupGesture.click
            return .you
        }
        // An address Search was given, not one the page went to by itself.
        if let here = page.backForwardList.currentItem {
            tab.click = nil
            return given == url && here.url != url ? .you : .page
        }
        // A tab with nothing in it yet is yours, unless a page opened it by itself.
        return tab.opener == nil || tab.click?.recent == true ? .you : .page
    }

    /// A PDF this answer is, to be asked about or shown; nil for anything
    /// that is a download like any other.
    func sentPDF(_ sent: WKNavigationResponse, in webView: WKWebView) -> SentPDF? {
        guard prefs.sentPDFs != .save, let tab = popupTab(for: webView), let page = webView as? PageView else { return nil }
        tab.wokenTo = nil
        guard let answer = sent.response as? HTTPURLResponse, answer.statusCode == 200, let address = answer.url,
              ["http", "https"].contains(address.scheme?.lowercased() ?? ""),
              SentPDFs.named(type: answer.mimeType, name: answer.suggestedFilename) else { return nil }
        let empty = tab.committed == nil && webView.backForwardList.currentItem == nil
        // Given it to show and asking its site even so: saved, not gone round again.
        if empty, tab.pdf != nil { return nil }
        let fills = empty || page.sentFor == .again
        // One click, one: whatever else it brings is the page's own doing.
        let by = page.sentFor == .you && tab.click?.used == true ? .page : page.sentFor
        let choice = SentPDFs.becomes(prefs.sentPDFs, by: by, mainFrame: sent.isForMainFrame, bytes: answer.expectedContentLength)
        guard choice != .save else { return nil }
        tab.click?.used = true
        // The try that brought it was the last (DNSRetry): nothing failed.
        if tab.failure != nil { tab.failure = nil }
        let pdf = SentPDF(choice, address: address, name: answer.suggestedFilename ?? "document.pdf",
                          bytes: answer.expectedContentLength, fills: fills)
        if fills { tab.awaitedPDF = pdf }
        return pdf
    }

    /// Where it goes: to a tab, to Downloads as any other (`save`), or nowhere,
    /// asked first if that is the setting. One question, never two: "Download
    /// again?" is part of this one, and with Ask where to save on, that sheet is
    /// it. False for one still coming in from before, which Downloads shows.
    func placePDF(_ pdf: SentPDF, _ download: WKDownload, name: String, completionHandler: @escaping (URL?) -> Void,
                  save: @escaping () -> Void) -> Bool {
        guard let entry = fetches.entry(for: download) else { return false }
        let webView = entry.webView, asks = pdf.choice == .ask
        let go: (PDFChoice?) -> Void = { [weak self, weak webView] choice in
            guard let self else { return completionHandler(nil) }
            pdf.choice = choice ?? .save
            // A site may have hung up while this was thought about (#2767).
            entry.heldForAnswer = asks
            if choice == .tab, let file = SentPDFs.place() {
                unlisted.insert(ObjectIdentifier(download))
                fetches.unlist(entry)
                pdf.file = file
                entry.reached(file)
                return completionHandler(file)
            }
            entry.pdf = nil
            if choice == nil {
                dropBeforePlacing(download)
                completionHandler(nil)
            } else {
                save()
            }
            // On the next turn: a tab being closed ended this, and isn't done yet.
            DispatchQueue.main.async { webView.map(self.home(of: webView).dropEmpty) }
        }
        guard asks, let webView else { go(asks ? .save : .tab); return true }
        let twice = twice(download)
        if case .underWay = twice {
            entry.pdf = nil
            dropEmpty(webView)
            return false
        }
        if prefs.asksWhereToSave {
            let picked = whereToSave(name, listed: !pdf.shy, pdf: pdf)
            if pdf.choice == .ask, let picked {
                entry.reached(picked)
                entry.retryName = picked.lastPathComponent
            }
            go(pdf.choice == .tab ? .tab : picked == nil ? nil : .save)
            return true
        }
        var kept: Keep?
        if case let .kept(keep) = twice { kept = keep }
        let alert = SentPDFs.question(name: name, bytes: pdf.bytes, host: pdf.address.host() ?? "this site", kept: kept)
        if Store.testing, let answer = Browser.twiceAnswerForTest {
            Dialogs.askedInTest.append(alert.messageText)
            go(answer == "view" ? .tab : answer == "again" ? .save : nil)
            return true
        }
        SentPDFs.ask(alert, for: webView, in: home(of: webView)) { answer in
            go(answer == .alertFirstButtonReturn ? .tab : answer == .alertSecondButtonReturn ? .save : nil)
        }
        return true
    }

    /// The window a page is in by now: its tab can be moved to another while its
    /// PDF is asked about or on its way.
    func home(of webView: WKWebView?) -> Browser { webView?.navigationDelegate as? Browser ?? self }

    /// Arrived: shown where it was sent for if nothing else is there, and in a
    /// peek or a small window, whose links stay in it; otherwise in a tab beside
    /// the page, in front only if you are still there. False for what was no PDF
    /// after all, or whose window has closed: a download like any (`pdf.file`).
    func showPDF(_ pdf: SentPDF, _ download: WKDownload, from webView: WKWebView?) -> Bool {
        guard let file = pdf.file else { return false }
        let home = home(of: webView)
        guard !home.retired, !home.shut, let bytes = SentPDFs.bytes(of: file) else {
            var saved = whereToSave(pdf.name, listed: !pdf.shy)
            if let refused = saved, refuses(refused) { saved = askInstead(pdf.name, of: refused) }
            if let saved, (try? FileManager.default.moveItem(at: file, to: saved)) != nil {
                pdf.file = saved
                if !pdf.shy { unlisted.remove(ObjectIdentifier(download)) }
            } else {
                pdf.removeFile()
                if saved != nil { announce("Download failed") }
            }
            webView.map(home.dropEmpty)
            return pdf.file == nil
        }
        pdf.removeFile()
        let held = HeldPDF(address: pdf.address, name: pdf.name, bytes: bytes)
        if let webView, let tab = home.popupTab(for: webView) {
            if home.anyTab(for: webView) == nil || pdf.fills && (tab.committed == nil || tab.committed == held.address) {
                tab.pdf = held
                tab.go(to: held.address)
            } else {
                let beside = home.open(held.address, foreground: tab.id == home.activeID, from: tab, link: true)
                beside.pdf = held
                // You went to another space meanwhile: it is kept in the page's.
                if let space = home.parked.first(where: { $0.value.tabs.contains { $0 === tab } })?.key {
                    home.move(beside, toSpace: space, follow: false)
                }
            }
        } else if !pdf.shy, !pdf.fills {
            // Its page closed meanwhile. A private one, or a tab that held
            // nothing else, took it along.
            home.open(held.address, foreground: false).pdf = held
        }
        return true
    }
}
