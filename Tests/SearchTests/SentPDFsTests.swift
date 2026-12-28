import AppKit
import WebKit
import XCTest
@testable import Search

/// Settings › Downloads › PDFs sent as downloads (#672), on plain values:
/// what becomes of one, what counts as one, what the question says, and the
/// answer a tab is shown it with. The tab itself is SentPDFTabTests'.
@MainActor
final class SentPDFsTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let sizes: [Int64] = [-1, 0, 2_400_000, SentPDFs.most, SentPDFs.most + 1, .max]

    // MARK: - what becomes of one

    func testOnSaveNothingIsEverAskedOrShown() {
        for by in [SentPDFs.By.you, .page, .again] {
            for mainFrame in [true, false] {
                for bytes in sizes {
                    XCTAssertEqual(SentPDFs.becomes(.save, by: by, mainFrame: mainFrame, bytes: bytes), .save,
                                   "\(by), main frame \(mainFrame), \(bytes) bytes")
                }
            }
        }
    }

    func testOneYouAskedForFollowsTheSetting() {
        for choice in PDFChoice.allCases {
            for bytes in sizes where bytes <= SentPDFs.most {
                XCTAssertEqual(SentPDFs.becomes(choice, by: .you, mainFrame: true, bytes: bytes), choice, "\(bytes) bytes")
            }
        }
    }

    func testAFrameAPageByItselfAndAHugeOneAreSavedAsEver() {
        for choice in PDFChoice.allCases {
            for by in [SentPDFs.By.you, .page, .again] {
                XCTAssertEqual(SentPDFs.becomes(choice, by: by, mainFrame: false, bytes: 1000), .save,
                               "Gmail's download button loads its file into a hidden frame")
                XCTAssertEqual(SentPDFs.becomes(choice, by: by, mainFrame: true, bytes: SentPDFs.most + 1), .save, "over 100 MB")
            }
            XCTAssertEqual(SentPDFs.becomes(choice, by: .page, mainFrame: true, bytes: 1000), .save, "nobody clicked")
        }
    }

    func testATabAlreadyShowingItIsNeverAskedAgain() {
        XCTAssertEqual(SentPDFs.becomes(.ask, by: .again, mainFrame: true, bytes: 1000), .tab, "View was the answer already")
        XCTAssertEqual(SentPDFs.becomes(.tab, by: .again, mainFrame: true, bytes: 1000), .tab)
    }

    // MARK: - what counts as one

    func testAPDFByItsTypeOrByItsNameWhenTheTypeSaysNothing() {
        XCTAssertTrue(SentPDFs.named(type: "application/pdf", name: "get"))
        XCTAssertTrue(SentPDFs.named(type: "Application/PDF", name: nil))
        XCTAssertTrue(SentPDFs.named(type: "text/pdf", name: "a.pdf"))
        XCTAssertTrue(SentPDFs.named(type: "application/octet-stream", name: "Report.PDF"))
        XCTAssertFalse(SentPDFs.named(type: "application/octet-stream", name: "report.zip"))
        XCTAssertFalse(SentPDFs.named(type: "application/octet-stream", name: nil))
        XCTAssertFalse(SentPDFs.named(type: "text/html", name: "invoice.pdf"), "a page, whatever its name says")
        XCTAssertFalse(SentPDFs.named(type: nil, name: "invoice.pdf"))
    }

    func testOnlyAFileThatIsAPDFIsHeld() throws {
        let file = try XCTUnwrap(SentPDFs.place())
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertNil(SentPDFs.bytes(of: file), "no file")
        try Data("<!doctype html><title>Sign in</title>".utf8).write(to: file)
        XCTAssertNil(SentPDFs.bytes(of: file), "a sign-in page sent as application/pdf")
        try Data().write(to: file)
        XCTAssertNil(SentPDFs.bytes(of: file))
        try (Data(repeating: 32, count: 2000) + Data("%PDF-1.4".utf8)).write(to: file)
        XCTAssertNil(SentPDFs.bytes(of: file), "too far in to be one")
        let pdf = Data("\n\n%PDF-1.4 and the rest".utf8)
        try pdf.write(to: file)
        XCTAssertEqual(SentPDFs.bytes(of: file), pdf, "a line or two before it is let pass, as WebKit does")
        try Data(count: Int(SentPDFs.most) + 1).write(to: file)
        try FileHandle(forWritingTo: file).write(contentsOf: Data("%PDF-1.4".utf8))
        XCTAssertNil(SentPDFs.bytes(of: file), "over 100 MB, from a site that never said how much")
    }

    // MARK: - its place while it arrives

    func testItsPlaceIsNobodyElsesAndSaysNothing() throws {
        let one = try XCTUnwrap(SentPDFs.place()), other = try XCTUnwrap(SentPDFs.place())
        XCTAssertNotEqual(one, other)
        let folder = one.deletingLastPathComponent()
        XCTAssertTrue(folder.path.hasPrefix(FileManager.default.temporaryDirectory.path), folder.path)
        let mode = try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700, "only this user may look in")
        XCTAssertFalse(FileManager.default.fileExists(atPath: one.path), "WebKit refuses to write over a file")
        SentPDFs.empty()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertNotNil(SentPDFs.place(), "made again when next needed")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }

    // MARK: - the answer it is shown with

    func testItIsShownUnderItsOwnAddressAndNameNeverAsAnAttachment() throws {
        let address = try XCTUnwrap(URL(string: "https://example.com/get?id=7"))
        let held = HeldPDF(address: address, name: "Rechnung März \"a\".pdf", bytes: Data("%PDF-1.4".utf8))
        let answer = try XCTUnwrap(held.answer)
        XCTAssertEqual(answer.url, address)
        XCTAssertEqual(answer.statusCode, 200)
        XCTAssertEqual(answer.mimeType, "application/pdf")
        XCTAssertEqual(answer.expectedContentLength, 8)
        let said = try XCTUnwrap(answer.value(forHTTPHeaderField: "Content-Disposition"))
        XCTAssertTrue(said.hasPrefix("inline;"), said)
        XCTAssertTrue(said.contains("filename*=UTF-8''Rechnung%20M%C3%A4rz%20%22a%22%2Epdf"), said)
    }

    // MARK: - the question

    private func question(bytes: Int64 = 2_400_000, kept: Keep? = nil) -> NSAlert {
        SentPDFs.question(name: "invoice-7.pdf", bytes: bytes, host: "example.com", kept: kept)
    }

    func testTheQuestionNamesTheFileItsSizeAndItsSite() {
        let alert = question()
        XCTAssertEqual(alert.messageText, "View or download “invoice-7.pdf”?")
        XCTAssertEqual(alert.informativeText, "A 2.4 MB PDF from example.com. If you view it, you can still download it from its tab.")
        XCTAssertEqual(alert.buttons.map(\.title), ["View", "Download", "Cancel"])
        XCTAssertEqual(alert.buttons.map(\.keyEquivalent), ["\r", "", "\u{1b}"], "Return views, Escape cancels")
        XCTAssertTrue(question(bytes: -1).informativeText.hasPrefix("A PDF from example.com."), "a size nobody gave is left out")
    }

    func testOneAlreadyInDownloadsIsAskedAboutOnceNotTwice() {
        let kept = Keep(name: "invoice-7.pdf", from: "example.com", path: "/Users/me/Downloads/invoice-7.pdf",
                        date: Date(timeIntervalSinceNow: -7200))
        let alert = question(kept: kept)
        XCTAssertEqual(alert.informativeText, "A 2.4 MB PDF from example.com. It's already in Downloads, downloaded 2 hours ago.")
        XCTAssertEqual(alert.buttons.map(\.title), ["View", "Download Again", "Cancel"])
    }

    func testAVeryLongNameIsCutInItsMiddleAndItsEndingKept() {
        let short = question()
        short.layout()
        for name in [String(repeating: "a", count: 3000) + " final.pdf", String(repeating: "a\n", count: 60) + "final.pdf"] {
            let alert = SentPDFs.question(name: name, bytes: 1000, host: "example.com", kept: nil)
            alert.layout()
            XCTAssertTrue(alert.messageText.hasPrefix("View or download “aa") || alert.messageText.hasPrefix("View or download “a a"), alert.messageText)
            XCTAssertTrue(alert.messageText.hasSuffix("final.pdf”?"), "what it is can still be read")
            XCTAssertLessThan(alert.window.frame.height, short.window.frame.height + 100, "its buttons stay on the screen")
        }
        XCTAssertEqual(SentPDFs.question(name: String(repeating: "b", count: 60) + ".pdf", bytes: 1, host: "", kept: nil).messageText,
                       "View or download “\(String(repeating: "b", count: 60)).pdf”?", "an ordinary long one is left whole")
    }

    /// The sheet itself is up only in the app: no test runs a save panel.
    func testTheSaveSheetsButtonAnswersViewAndPutsTheSheetAway() throws {
        final class Sheet: NSSavePanel {
            var cancelled = 0
            override func cancel(_ sender: Any?) { cancelled += 1 }
        }
        let address = try XCTUnwrap(URL(string: "https://example.com/a.pdf"))
        let pdf = SentPDF(.ask, address: address, name: "a.pdf", bytes: 1, fills: false)
        let sheet = Sheet()
        let button = try XCTUnwrap(pdf.viewButton(in: sheet).subviews.compactMap { $0 as? NSButton }.first)
        XCTAssertEqual(button.title, "View in a Tab")
        button.performClick(nil)
        XCTAssertEqual(pdf.choice, .tab)
        XCTAssertEqual(sheet.cancelled, 1, "one answer, and the sheet is gone")
    }

    // MARK: - the setting

    func testSaveUnlessAskedAndNothingWrittenForReadingIt() {
        let saved = Store.settings.object(forKey: "downloads.pdfs")
        defer { Store.settings.set(saved, forKey: "downloads.pdfs") }
        Store.settings.removeObject(forKey: "downloads.pdfs")
        XCTAssertEqual(Preferences().sentPDFs, .save)
        XCTAssertNil(Store.settings.object(forKey: "downloads.pdfs"))
        for choice in PDFChoice.allCases {
            Preferences().sentPDFs = choice
            XCTAssertEqual(Preferences().sentPDFs, choice, "kept across launches")
        }
        Store.settings.set("somewhere", forKey: "downloads.pdfs")
        XCTAssertEqual(Preferences().sentPDFs, .save)
    }

    func testTheSettingIsFoundByWhatPeopleCallIt() {
        for words in ["pdf", "PDFs sent as downloads", "open pdf", "view pdf"] {
            XCTAssertTrue(SettingsIndex.find(words).contains { $0.id == "downloads.pdfs" }, words)
        }
        XCTAssertEqual(PDFChoice.allCases.map(\.title), ["Save", "Ask each time", "Open in a tab"])
    }
}

/// The same in a tab, as you meet it: a site of its own, a real window with all
/// its views (nobody sees it, see NoWindows), a press of the mouse on the page,
/// and the question as the sheet it is, answered with its own buttons. The app
/// probe, whose question is answered for, once missed that the sheet was taken
/// down by the very click it was about. What the PDF looks like, and every kind
/// of link, is Tests/pdf_sent_as_download.py's.
@MainActor
final class SentPDFTabTests: XCTestCase {
    private var browser: Browser!
    private var site: LocalDownloadServer!
    private var folder: URL!
    private var window: NSWindow!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        // Not with the tabs of the test before, one of them a PDF's.
        Disk.drain()
        try? FileManager.default.removeItem(at: Store.folder.appendingPathComponent("session.json"))
        site = try LocalDownloadServer(opening: "%PDF-1.4\n", name: "fixture.pdf")
        browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.newsShowing = false
        browser.loot.forgetAll()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("Search-sent-pdf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        browser.prefs.downloads = folder
        browser.prefs.sentPDFs = .tab
        Dialogs.sheetsForTest = true
        window = opens(browser)
    }

    override func tearDown() async throws {
        Dialogs.sheetsForTest = false
        Browser.picksForTest = nil
        Browser.checksFolderForTest = nil
        browser.prefs.popupSites = []
        browser.prefs.asksWhereToSave = false
        browser.prefs.sentPDFs = .save
        HTTPSFirst.on = false
        for entry in browser.fetches.entries { browser.cancelDownload(entry) }
        browser.loot.forgetAll()
        Browsers.discard(browser)
        site.stop()
        try? FileManager.default.removeItem(at: folder)
        SentPDFs.empty()
        try await super.tearDown()
    }

    // MARK: - the question, from the click to its answer

    /// The load a click starts moves the page's address, and moves it back as
    /// it turns out a download: that took the question down, as Cancel.
    func testAClickedLinkIsAskedAboutAndEachButtonDoesWhatItSays() async throws {
        browser.prefs.sentPDFs = .ask
        let page = try await opensAPage()
        for button in ["Cancel", "Download", "View"] {
            var went: [String?] = [], pagesOwn = false
            let watch = page.$committed.dropFirst().sink { [browser] url in
                went.append(url?.path)
                // One of the page's own goes as the window sees the address
                // move, which is how this knows that it has.
                guard went.count == 2 else { return }
                browser?.paneQuestions.append(PaneQuestion(tab: page.id, host: "", message: "", kind: .alert) { _, _ in pagesOwn = true })
            }
            try await click(page, "href='/quick.bin'")
            try await until("it is asked about") { self.asks(self.window) }
            try await until("the address is back, and the page's own question gone") { pagesOwn }
            watch.cancel()
            XCTAssertEqual(went, ["/quick.bin", "/page"])
            try press(button)
            XCTAssertNil(window.attachedSheet)
            switch button {
            case "View": try await until("the PDF is shown") { self.shown("/quick.bin") === self.browser.active }
            case "Download": try await until("it is saved") { self.browser.loot.kept.map(\.name) == ["fixture.pdf"] }
            default:
                try await until("the download is let go") { self.browser.fetches.activeCount == 0 }
                nothingKept()
            }
        }
        XCTAssertEqual([browser.tabs.count, site.count("/quick.bin"), browser.loot.kept.count], [3, 3, 1], "each did one thing")
        XCTAssertEqual(page.committed, site.url("/page"), "and the page is as it was")
    }

    func testThePagesOwnAlertGoesAsThePageDoesAndThePDFsQuestionStays() async throws {
        browser.prefs.sentPDFs = .ask
        let page = try await opensAPage()
        try await click(page, "onclick=\"location='/quick.bin';setTimeout(()=>alert('hello'),1500)\"")
        try await until("both are asked") { self.window.sheets.count == 2 }
        let next = try XCTUnwrap(URL(string: "/page?next", relativeTo: site.baseURL)).absoluteURL
        page.go(to: next)
        try await until("the page has gone on") { page.committed == next && !page.loading && self.window.sheets.count == 1 }
        try kill(page)
        try await until("its process is another") { page.loading }
        try await until("it is back") { !page.loading }
        XCTAssertNil(browser.askedOver[page.id])
        browser.open(site.url("/page"), foreground: true)
        browser.sleep(page, byHand: true) { XCTAssertEqual($0, "downloading", "it stays awake") }
        try press("View")
        try await until("the PDF is shown") { self.shown("/quick.bin") != nil }
        nothingKept()
    }

    /// In a peek, a small window, a split and a pin: over the window it is in,
    /// and gone with its page, closed or put away.
    func testInAPeekASmallWindowASplitAndAPinItGoesWithItsPage() async throws {
        browser.prefs.sentPDFs = .ask
        let page = try await opensAPage()
        browser.pair(browser.open(site.url("/page"), foreground: false), with: page, onLeft: false)
        let pin = browser.open(site.url("/page"), foreground: false)
        pin.pin = "P"
        // Pins are kept for every window, those of later tests too.
        addTeardownBlock { @MainActor [browser] in browser?.unpin(pin) }
        browser.peek(site.url("/page"), from: page)
        let peek = try XCTUnwrap(browser.peekTab)
        LittleWindow.show(site.url("/page"), for: browser, front: false)
        let small = try XCTUnwrap(LittleWindow.all.last?.tab)
        for (tab, leave) in [(small, { small.web.window?.close() }), (peek, { self.browser.closePeek() }),
                             (page, { self.browser.close(page) }),
                             (pin, { self.browser.putAway(pin) })] {
            if tab === pin { browser.select(pin) }
            try await until("its page is here") { tab.committed == self.site.url("/page") && !tab.loading && tab.web.window != nil }
            let over = try XCTUnwrap(tab.web.window)
            for button in ["Cancel", ""] {
                try await click(tab, "href='/quick.bin'")
                try await until("it is asked about") { self.asks(over) }
                try await turn()
                if button.isEmpty { leave() } else { try press(button, over: over) }
                XCTAssertNil(over.attachedSheet, "answered, or gone with its page")
                try await until("the download is let go") { self.browser.fetches.activeCount == 0 }
                nothingKept()
            }
        }
    }

    // MARK: - its tab somewhere else by the time it is here

    /// Into another window while it is asked about, or on its way: shown where
    /// the tab is now, and one not wanted leaves no empty tab there.
    func testATabMovedToAnotherWindowIsShownItThere() async throws {
        let other = Browser(record: WindowRecord())
        opens(other)
        addTeardownBlock { @MainActor in Browsers.discard(other) }
        let page = try await opensAPage()
        for button in ["", "View", "Cancel"] {
            browser.prefs.sentPDFs = button.isEmpty ? .tab : .ask
            let tab = try await opensATab("/range.bin", from: page)
            try await until("it is on its way, or asked about") { button.isEmpty ? self.arriving != nil : self.asks(self.window) }
            browser.moveToWindow(tab, other)
            XCTAssertTrue(other.tabs.contains { $0 === tab })
            if !button.isEmpty { try press(button) }
            if button == "Cancel" {
                try await until("the empty tab is gone") { !other.tabs.contains { $0 === tab } }
            } else {
                try await until("the PDF is shown there") { tab.showsPDF && tab.committed == self.site.url("/range.bin") }
            }
            browser.select(page)
        }
        nothingKept()
    }

    /// You went to another space: it is in the page's, beside nothing of yours.
    func testOneWhoseSpaceYouLeftIsInThatSpace() async throws {
        let spaces = browser.prefs.usesSpaces
        browser.prefs.usesSpaces = true
        defer { browser.prefs.usesSpaces = spaces }
        let page = try await opensAPage(), home = browser.spaceID
        try await click(page, "href='/range.bin'")
        try await until("it is on its way") { self.arriving != nil }
        browser.addSpace(named: "Elsewhere")
        let elsewhere = browser.spaceID
        guard elsewhere != home else { return XCTFail("no other space") }
        defer { browser.switchSpace(to: home); browser.deleteSpace(elsewhere) }
        try await until("it has come in") { self.browser.fetches.activeCount == 0 }
        XCTAssertTrue(browser.tabs.allSatisfy { $0.pdf == nil }, "not in the one you are in")
        browser.switchSpace(to: home)
        try await until("it is a tab there") { self.browser.tabs.contains { $0.pdf != nil } }
        browser.tabs.first { $0.pdf != nil }.map { browser.select($0) }
        try await until("the PDF is shown") { self.shown("/range.bin") != nil }
        nothingKept()
    }

    // MARK: - its page or window closed while the question is up

    /// ⌘W ended the question, whose answer closed the tab a second time.
    func testATabClosedWhileAskedGoesAloneWhateverIsBesideIt() async throws {
        browser.prefs.sentPDFs = .ask
        let page = try await opensAPage()
        for behind in [true, false] {
            // A tab after it, which went too; then none, which crashed.
            let tab = try await opensATab("/quick.bin", from: page)
            if behind { browser.open(site.url("/page"), foreground: false, atEnd: true) }
            try await until("it is asked about") { self.asks(self.window) }
            let others = browser.tabs.filter { $0 !== tab }.map(\.id)
            browser.close(tab)
            XCTAssertNil(window.attachedSheet, "its question goes with it")
            try await until("the download is let go") { self.browser.fetches.activeCount == 0 }
            try await turn()
            XCTAssertEqual(browser.tabs.map(\.id), others, "and no other tab (one after it: \(behind))")
            nothingKept()
        }
        // Two waiting their turn: the one behind goes first, and never comes up.
        browser.select(page)
        let two = [try await opensATab("/range.bin", from: page, held: .command), try await opensATab("/quick.bin", from: page, held: .command)]
        try await until("both are asked about") { self.window.sheets.count == 2 }
        for (left, tab) in two.reversed().enumerated() {
            browser.close(tab)
            try await until("its question goes") { self.window.sheets.count == 1 - left && self.browser.fetches.activeCount == 1 - left }
        }
        nothingKept()
    }

    func testAWindowClosedWhileAskedCountsAsCancel() async throws {
        for (secret, last) in [(false, false), (false, true), (true, false)] {
            let mine = Browser(record: WindowRecord(), privateWindow: secret)
            let window = opens(mine)
            // The last one open: this test's own, and any another test left, are not.
            let others = last ? Browsers.all.filter { $0 !== mine && $0.isOpen } : []
            others.forEach { $0.shut = true }
            defer { others.forEach { $0.shut = false } }
            addTeardownBlock { @MainActor in Browsers.discard(mine) }
            mine.prefs.sentPDFs = .ask
            let tab = try await opensAPage(in: mine)
            try await click(tab, "href='/range.bin'")
            try await until("it is asked about") { self.asks(window) }
            // ⌘W on a private window's only tab closes the window, and the app
            // hears of any window closing.
            if secret { mine.close(tab) } else { window.close() }
            Browsers.closing(window)
            try await until("the download is let go (private: \(secret), the last: \(last))") { mine.fetches.activeCount == 0 }
            XCTAssertNil(window.attachedSheet)
            XCTAssertEqual(mine.shut, last, "the last window is kept, any other isn't")
            nothingKept()
        }
    }

    func testThePagesOwnAlertDoesNotKeepThePDFsQuestionUp() async throws {
        browser.prefs.sentPDFs = .ask
        let page = try await opensAPage()
        try await click(page, "onclick=\"location='/quick.bin';setTimeout(()=>alert('hello'),1500)\"")
        try await until("both are asked") { self.window.sheets.count == 2 }
        browser.close(page)
        try await until("both are gone") { self.window.sheets.isEmpty && self.browser.fetches.activeCount == 0 }
        nothingKept()
    }

    // MARK: - one click, one PDF

    func testOneClickIsAskedAboutOnceAndTheRestIsSaved() async throws {
        browser.prefs.sentPDFs = .ask
        let page = try await opensAPage()
        // The window it opens is sent another, and its own page goes to a third.
        let tab = try await opensATab("/range.bin", from: page, then: "setTimeout(()=>window.open('/quick.bin','w'),600);setTimeout(()=>location='/third.bin',900)")
        try await until("the others are saved") { self.browser.loot.kept.count == 2 }
        XCTAssertEqual(window.sheets.count, 1, "one question")
        XCTAssertTrue(browser.tabs.contains { $0 === tab }, "the tab that waits for the first stays")
        try press("View")
        try await until("the first is shown") { self.shown("/range.bin") === tab }

        // Two clicks: two questions, one after the other.
        browser.select(page)
        _ = try await opensATab("/range.bin", from: page, held: .command)
        _ = try await opensATab("/quick.bin", from: page, held: .command)
        try await until("both are asked about") { self.window.sheets.count == 2 }
        try press("View")
        try await until("the other is up") { self.asks(self.window) }
        try press("View")
        try await until("both are shown") { self.shown("/quick.bin") != nil && self.browser.tabs.filter(\.showsPDF).count == 3 }
        XCTAssertEqual(browser.loot.kept.count, 2, "and nothing more saved")
    }

    func testOneInATabThePageOpenedByItselfIsSaved() async throws {
        let page = try await opensAPage()
        browser.allowPopups(from: page)
        _ = try? await page.web.evaluateJavaScript("window.open('/quick.bin');1")
        try await until("it is saved") { self.browser.loot.kept.count == 1 }
        XCTAssertNil(shown("/quick.bin"), "nobody clicked")
    }

    // MARK: - what the question says

    func testOneAlreadyInDownloadsIsAskedAboutOnceAndSaidToBeThere() async throws {
        browser.prefs.sentPDFs = .ask
        browser.prefs.warnsDownloadingTwice = true
        let page = try await opensAPage()
        for again in [false, true] {
            try await click(page, "href='/quick.bin'")
            try await until("it is asked about") { self.asks(self.window) }
            let sheet = try XCTUnwrap(window.attachedSheet?.contentView)
            XCTAssertEqual(views(in: sheet).contains { ($0 as? NSTextField)?.stringValue.contains("It's already in") == true }, again)
            try press(again ? "Download Again" : "Download")
            try await until("it is saved, with no second question") { self.browser.loot.kept.count == (again ? 2 : 1) }
            XCTAssertNil(window.attachedSheet)
        }
    }

    // MARK: - Ask where to save each file

    func testTheSaveSheetIsTheWholeQuestionAndCanBeAnsweredWithView() async throws {
        var asked = 0
        try await opensAPage(asking: { _ in
            asked += 1
            // What its View in a Tab button does.
            self.browser.fetches.entries.first?.pdf?.choice = .tab
            return nil
        })
        let page = try XCTUnwrap(browser.active)
        page.go(to: site.url("/quick.bin"))
        try await until("the PDF is shown") { self.shown("/quick.bin") != nil }
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(site.count("/quick.bin"), 1)
        XCTAssertEqual(page.address, site.url("/page"), "the page it was opened from is as it was")
        nothingKept()
    }

    func testTheSaveSheetAnsweredWithAPlaceSavesItThere() async throws {
        var asked = 0
        let picked = folder.appendingPathComponent("picked.pdf")
        try await opensAPage(asking: { _ in asked += 1; return picked })
        let tabs = browser.tabs.count
        browser.active?.go(to: site.url("/quick.bin"))
        try await until("it is saved") { self.browser.loot.kept.contains { $0.path == picked.path } }
        XCTAssertEqual(try Data(contentsOf: picked), site.expectedBytes())
        XCTAssertEqual([asked, site.count("/quick.bin"), browser.tabs.count], [1, 1, tabs])
    }

    func testTheSaveSheetCancelledLeavesNothing() async throws {
        var asked = 0
        try await opensAPage(asking: { _ in asked += 1; return nil })
        let tabs = browser.tabs.count
        browser.active?.go(to: site.url("/quick.bin"))
        try await until("it is asked about, and gone") { asked == 1 && self.browser.downloading.isEmpty && self.browser.fetches.entries.isEmpty }
        XCTAssertEqual(browser.tabs.count, tabs)
        nothingKept()
    }

    /// As a file is (#2767): asked for once more, and still shown.
    func testASiteThatHungUpDuringTheQuestionIsAskedOnceMore() async throws {
        var asked = 0
        try await opensAPage(asking: { _ in
            asked += 1
            Thread.sleep(forTimeInterval: 2.5)
            self.browser.fetches.entries.first?.pdf?.choice = .tab
            return nil
        })
        browser.active?.go(to: site.url("/impatient.bin"))
        try await until("the PDF is shown") { self.shown("/impatient.bin") != nil }
        XCTAssertEqual([asked, site.count("/impatient.bin")], [1, 2])
        nothingKept()
    }

    // MARK: - its page closed on the way

    func testOneWhosePageClosedOnTheWayOpensBehind() async throws {
        try await opensAPage()
        let page = try XCTUnwrap(browser.active)
        let other = browser.open(site.url("/page"), foreground: false)
        page.go(to: site.url("/range.bin"))
        try await until("it is on its way") { self.arriving != nil }
        browser.select(other)
        browser.close(page)
        try await until("the PDF is shown") { self.shown("/range.bin") != nil }
        XCTAssertEqual(browser.activeID, other.id, "you had moved on")
        nothingKept()
    }

    func testOneWhoseOwnTabClosedOnTheWayIsLetGo() async throws {
        for shy in [false, true] {
            try await opensAPage()
            let tab = browser.benchOpen(site.url("/range.bin"), shy: shy)
            try await until("it is on its way") { self.arriving != nil }
            browser.close(tab)
            try await until("it has come in") { self.browser.downloading.isEmpty && self.arriving == nil }
            XCTAssertNil(shown("/range.bin"), "closed is closed (private: \(shy))")
            nothingKept()
        }
    }

    /// Open in a tab, and no window left to open one in: saved, as it is on
    /// Save, and so from a private window named nowhere.
    func testOneWhoseWindowClosedOnTheWayIsSaved() async throws {
        for (secret, last) in [(false, false), (false, true), (true, false)] {
            let mine = Browser(record: WindowRecord(), privateWindow: secret)
            mine.prefs.sentPDFs = .tab
            mine.open(site.url("/range.bin"), foreground: true)
            try await until("it is on its way") { self.arriving != nil }
            // The last window is kept, its tabs asleep, for when it is opened again.
            if last { mine.shut = true } else { mine.closeAll() }
            try await until("it has come in") { mine.fetches.activeCount == 0 }
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            XCTAssertEqual(files.map(\.lastPathComponent), ["fixture.pdf"], "private: \(secret), the last: \(last)")
            XCTAssertEqual(try files.first.map { try Data(contentsOf: $0) }, site.expectedBytes())
            XCTAssertEqual(browser.loot.kept.map(\.name), secret ? [] : ["fixture.pdf"], "listed as any other is")
            XCTAssertNil(arriving)
            mine.closeAll()
            browser.loot.forgetAll()
            try files.forEach { try FileManager.default.removeItem(at: $0) }
        }
    }

    /// Its waiting tab was sent to a page meanwhile: that page stays.
    func testOneWhoseTabWentElsewhereOpensBesideIt() async throws {
        let page = try await opensAPage()
        let tab = try await opensATab("/range.bin", from: page)
        try await until("it is on its way") { self.arriving != nil }
        tab.go(to: site.url("/page"))
        try await until("the PDF is shown") { self.shown("/range.bin") != nil }
        XCTAssertEqual(tab.committed, site.url("/page"))
    }

    func testFromAPrivateTabItIsShownInAPrivateOne() async throws {
        let tab = browser.benchOpen(site.url("/page"), shy: true)
        try await until("the page is here") { tab.committed == self.site.url("/page") && !tab.loading }
        tab.go(to: site.url("/quick.bin"))
        try await until("the PDF is shown") { self.shown("/quick.bin") != nil }
        let shown = try XCTUnwrap(shown("/quick.bin"))
        XCTAssertFalse(shown === tab)
        XCTAssertTrue(shown.shy)
        XCTAssertTrue(shown.store === tab.store, "with the same sign-ins")
        nothingKept()
    }

    // MARK: - no PDF after all

    func testWhatIsNoPDFIsAskedAboutWhenDownloadsRefusesIt() async throws {
        site.stop()
        site = try LocalDownloadServer(size: 4096, opening: "<title>Sign in</title>", name: "fixture.pdf")
        let other = folder.appendingPathComponent("other", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try await opensAPage()
        var asked: [String] = []
        Browser.checksFolderForTest = { $0.lastPathComponent == "other" }
        Browser.picksForTest = { asked.append($0); return other.appendingPathComponent("mine.pdf") }
        browser.active?.go(to: site.url("/quick.bin"))
        try await until("it is saved") { self.browser.loot.kept.count == 1 }
        XCTAssertEqual(asked, ["fixture.pdf"], "asked where, once")
        XCTAssertEqual(try Data(contentsOf: other.appendingPathComponent("mine.pdf")), site.expectedBytes())
        XCTAssertEqual(browser.downloadsFolder.lastPathComponent, "other", "and the next go there, as any other's do")
        XCTAssertNil(arriving)
    }

    // MARK: - never asked for again

    /// At an address nothing answers, so that any request would fail.
    func testReloadBackAndWakingDrawItFromTheTab() async throws {
        HTTPSFirst.on = true
        let address = try XCTUnwrap(URL(string: "http://papers.example/once.pdf"))
        let tab = browser.open(address, foreground: true)
        tab.pdf = HeldPDF(address: address, name: "once.pdf", bytes: site.expectedBytes())
        try await until("it is drawn") { tab.showsPDF && tab.committed == address && !tab.loading }

        _ = try? await tab.web.evaluateJavaScript("window.mark = 1")
        tab.reload()
        try await until("it is drawn again") { await self.unmarked(tab) && tab.showsPDF }

        tab.go(to: site.url("/page"))
        try await until("the page after it is here") { tab.committed == self.site.url("/page") && !tab.loading }
        tab.back()
        try await until("Back draws it") { tab.committed == address && tab.showsPDF && !tab.loading }

        browser.select(browser.open(site.url("/page"), foreground: true))
        browser.sleep(tab, byHand: true) { _ in }
        try await until("it sleeps") { tab.asleep }
        browser.select(tab)
        try await until("waking draws it") { tab.committed == address && tab.showsPDF && !tab.loading }
        XCTAssertEqual(tab.web.backForwardList.backList.count, 0, "and it is in the tab's history once")
        XCTAssertNil(tab.failure)
    }

    func testReloadFromOriginAsksTheSiteAndShowsWhatItSends() async throws {
        try await opensAPage()
        let tab = browser.open(site.url("/quick.bin"), foreground: true)
        try await until("the PDF is shown") { tab.committed == self.site.url("/quick.bin") && tab.showsPDF && !tab.loading }
        let tabs = browser.tabs.count
        tab.reload(fromOrigin: true)
        try await until("the site is asked") { self.site.count("/quick.bin") == 2 }
        try await until("what it sent is shown") { tab.pdf?.stale == false && tab.showsPDF && !tab.loading }
        XCTAssertEqual(browser.tabs.count, tabs, "in the same tab")
        nothingKept()
    }

    func testReloadFromOriginOnAnotherPageLeavesThePDFHeld() async throws {
        try await opensAPage()
        let tab = browser.open(site.url("/quick.bin"), foreground: true)
        try await until("the PDF is shown") { tab.committed == self.site.url("/quick.bin") && tab.showsPDF && !tab.loading }
        tab.go(to: site.url("/page"))
        try await until("the page after it is here") { tab.committed == self.site.url("/page") && !tab.loading }
        tab.reload(fromOrigin: true)
        try await until("that page is asked for") { self.site.count("/page") == 3 && !tab.loading }
        tab.back()
        try await until("Back draws it") { tab.committed == self.site.url("/quick.bin") && tab.showsPDF && !tab.loading }
        XCTAssertEqual(site.count("/quick.bin"), 1, "its site isn't asked")
    }

    /// Only the tab's own frame going there plainly is drawn from the tab: a
    /// frame in a page, and something sent to that address, are the site's.
    func testAFrameAndAPostAtItsAddressAskTheSite() async throws {
        let tab = try await opensAPage()
        tab.pdf = HeldPDF(address: site.url("/quick.bin"), name: "a.pdf", bytes: site.expectedBytes())
        _ = try? await tab.web.evaluateJavaScript("const f=document.createElement('iframe');f.src='/quick.bin';document.body.append(f);1")
        try await until("the frame's is asked for") { self.site.count("/quick.bin") == 1 }
        var post = URLRequest(url: site.url("/quick.bin"))
        post.httpMethod = "POST"
        tab.web.load(post)
        // Its answer is one you asked for, in a tab beside the page.
        try await until("so is the other") { self.shown("/quick.bin") != nil }
        XCTAssertEqual(site.count("/quick.bin"), 2)
        XCTAssertEqual(tab.committed, site.url("/page"), "and the page stays")
    }

    /// A frame that starts to load just after an address is given puts WebKit
    /// back at the page on screen for a moment: still an address you gave.
    func testAnAddressGivenWhileThePageAddsFramesIsStillYours() async throws {
        let tab = try await opensAPage()
        _ = try? await tab.web.evaluateJavaScript("""
            setInterval(() => {
                const frame = document.createElement('iframe')
                frame.src = '/page'
                document.body.append(frame)
                if (document.querySelectorAll('iframe').length > 20) document.querySelector('iframe').remove()
            }, 2); 1
            """)
        try await until("its frames load") { (try? await tab.web.evaluateJavaScript("frames.length") as? Int) ?? 0 > 5 }
        tab.go(to: site.url("/quick.bin"))
        try await until("the PDF is shown") { self.shown("/quick.bin") != nil }
        nothingKept()
    }

    /// Given one to show, a tab asking a site even so never goes round again.
    func testATabGivenAPDFThatAsksEvenSoSavesIt() async throws {
        try await opensAPage()
        let tab = browser.open(site.url("/quick.bin"), foreground: false)
        tab.pdf = HeldPDF(address: site.url("/other.bin"), name: "a.pdf", bytes: site.expectedBytes())
        try await until("it is saved") { self.browser.loot.kept.count == 1 }
        XCTAssertEqual(site.count("/quick.bin"), 1)
    }

    /// What waking sent it to has answered: the next PDF from there is the
    /// page's own, not one the tab was showing.
    func testWakingIsOverOnceItsSiteHasAnswered() async throws {
        let other = try await opensAPage()
        for path in ["/page", "/quick.bin"] {
            site.stop()
            site = try LocalDownloadServer(size: 4096, name: "fixture.zip")
            let tab = browser.open(site.url("/page"), foreground: false)
            try await until("the page is here") { tab.committed == self.site.url("/page") && !tab.loading }
            browser.sleep(tab, byHand: true) { _ in }
            try await until("it sleeps") { tab.asleep }
            tab.restore(url: site.url(path), title: "")
            browser.select(tab)
            XCTAssertEqual(tab.wokenTo, site.url(path))
            try await until("its site has answered") { tab.wokenTo == nil }
            browser.select(other)
        }
    }

    /// A load cut off is tried again by itself (DNSRetry): the try that brings
    /// a PDF is no cut one, and its site is asked once.
    func testATryAgainThatBringsAPDFIsTheLast() async throws {
        defer {
            DNSRetry.testFailures = [:]
            DNSRetry.testCode = NSURLErrorCannotFindHost
        }
        DNSRetry.testCode = NSURLErrorNetworkConnectionLost
        let page = try await opensAPage()
        for (path, tab) in [("/quick.bin", browser.open(site.url("/page"), foreground: true)), ("/other.bin", page)] {
            tab.dnsRetry.sight = { _ in true }
            try await until("the page is here") { tab.committed == self.site.url("/page") && !tab.loading }
            DNSRetry.testFailures["127.0.0.1"] = 1
            browser.select(tab)
            tab.go(to: site.url(path))
            try await until("it is cut off, and to be tried again") { tab.failure != nil && tab.dnsRetry.pending }
            XCTAssertEqual(site.count(path), 0)
            try await until("the PDF is shown") { self.shown(path) != nil }
            XCTAssertNil(tab.failure, "the page is back, with no word of another try")
            XCTAssertFalse(tab.dnsRetry.pending)
            XCTAssertEqual(tab.address, site.url("/page"))
            // Longer than the wait before a second try.
            try await Task.sleep(nanoseconds: 3_500_000_000)
            XCTAssertEqual(site.count(path), 1, "its site is asked once")
        }
        nothingKept()
    }

    /// One the page made itself (blob:) no site sent: saved with a download
    /// link and drawn by WebKit without, whatever the menu says.
    func testAPDFThePageMadeItselfIsAsItWas() async throws {
        for choice in PDFChoice.allCases {
            browser.prefs.sentPDFs = choice
            let page = try await opensAPage()
            let made = try await page.web.evaluateJavaScript(
                "URL.createObjectURL(new Blob(['%PDF-1.4\\n'], { type: 'application/pdf' }))") as? String
            let blob = try XCTUnwrap(made), tabs = browser.tabs.count
            try await click(page, "download='made.pdf' href='\(blob)'")
            try await until("it is saved") { self.browser.loot.kept.map(\.name) == ["made.pdf"] }
            XCTAssertNil(window.attachedSheet, "not asked about")
            XCTAssertTrue(browser.stagedDownloads.isEmpty)
            browser.loot.forgetAll()
            try FileManager.default.removeItem(at: folder.appendingPathComponent("made.pdf"))
            try await click(page, "href='\(blob)'")
            try await until("it is drawn in place") { page.committed?.absoluteString == blob && page.showsPDF && !page.loading }
            XCTAssertNil(page.pdf, "by WebKit, from the page")
            XCTAssertEqual(browser.tabs.count, tabs)
            nothingKept()
        }
    }

    /// Longer than macOS takes, it is cut once, as any download's.
    func testALongNameIsCutWhereItIsWritten() async throws {
        let long = String(repeating: "L", count: 300) + ".pdf", cut = String(repeating: "L", count: 236) + ".pdf"
        for (choice, opening) in [(PDFChoice.ask, "%PDF-1.4\n"), (.tab, "<title>Sign in</title>")] {
            site.stop()
            site = try LocalDownloadServer(size: 4096, opening: opening, name: long)
            browser.prefs.sentPDFs = choice
            try await opensAPage().go(to: site.url("/quick.bin"))
            if choice == .ask {
                try await until("it is asked about") { self.asks(self.window) }
                try press("Download")
            }
            try await until("it is saved") { self.browser.loot.kept.map(\.name) == [cut] }
            browser.loot.forgetAll()
            try FileManager.default.removeItem(at: folder.appendingPathComponent(cut))
        }
        nothingKept()
    }

    func testOnSaveATabHoldsNothing() async throws {
        browser.prefs.sentPDFs = .save
        try await opensAPage()
        browser.active?.go(to: site.url("/quick.bin"))
        try await until("it is saved") { self.browser.loot.kept.count == 1 }
        XCTAssertNil(shown("/quick.bin"))
        XCTAssertTrue(browser.tabs.allSatisfy { $0.pdf == nil && $0.awaitedPDF == nil })
    }

    // MARK: - helpers

    @discardableResult
    private func opens(_ browser: Browser) -> NSWindow {
        Browsers.open(browser, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        return browser.window ?? NSWindow()
    }

    @discardableResult
    private func opensAPage(in browser: Browser? = nil, asking pick: ((String) -> URL?)? = nil) async throws -> Search.Tab {
        let browser = browser ?? self.browser!
        if let pick {
            browser.prefs.asksWhereToSave = true
            browser.prefs.sentPDFs = .ask
            Browser.picksForTest = pick
        }
        let tab = browser.open(site.url("/page"), foreground: true)
        try await until("the page is here") { tab.committed == self.site.url("/page") && !tab.loading && tab.web.window != nil }
        return tab
    }

    /// The mouse pressed on a link that fills the page, WebKit's own event,
    /// with what the link is to be.
    private func click(_ tab: Search.Tab, _ link: String, held: NSEvent.ModifierFlags = []) async throws {
        try await until("the page is on the stage") { tab.web.window != nil }
        _ = try await tab.web.callAsyncJavaScript("document.body.innerHTML = link", arguments: ["link": "<a \(link) style='position:fixed;inset:0'>link</a>"],
                                                  contentWorld: .page)
        XCTAssertTrue(PageHands.click(tab.web, at: [200, 200], held: held))
    }

    /// The tab a clicked link opens.
    private func opensATab(_ path: String, from page: Search.Tab, held: NSEvent.ModifierFlags = [], then script: String = "") async throws -> Search.Tab {
        let before = Set(browser.tabs.map(\.id))
        try await click(page, script.isEmpty ? "href='\(path)' target=_blank" : "onclick=\"window.open('\(path)','w');\(script)\"", held: held)
        try await until("a tab opens") { self.browser.tabs.contains { !before.contains($0.id) } }
        return try XCTUnwrap(browser.tabs.first { !before.contains($0.id) })
    }

    private func views(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }

    private func button(_ title: String, over window: NSWindow) -> NSButton? {
        window.attachedSheet?.contentView.map(views)?.lazy.compactMap { $0 as? NSButton }.first { $0.title == title }
    }

    /// Whether a PDF is being asked about, on the sheet up over a window.
    private func asks(_ window: NSWindow) -> Bool { button("View", over: window) != nil }

    private func press(_ title: String, over window: NSWindow? = nil) throws {
        try XCTUnwrap(button(title, over: window ?? self.window), title).performClick(nil)
    }

    /// Its process gone, as the system ends one.
    private func kill(_ tab: Search.Tab) throws {
        XCTAssertEqual(Darwin.kill(try XCTUnwrap(tab.web.value(forKey: "_webProcessIdentifier") as? Int32), SIGKILL), 0)
    }

    /// What was put off to the next turn of the main loop has been done.
    private func turn() async throws { try await Task.sleep(nanoseconds: 50_000_000) }

    private func shown(_ path: String) -> Search.Tab? {
        browser.tabs.first { $0.committed == site.url(path) && $0.showsPDF && !$0.loading }
    }

    /// The file one is coming into, on its way to a tab.
    private var arriving: URL? {
        guard let place = SentPDFs.place() else { return nil }
        let files = try? FileManager.default.contentsOfDirectory(at: place.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        return files?.first
    }

    private func nothingKept(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [], "nothing in Downloads", file: file, line: line)
        XCTAssertTrue(browser.loot.kept.isEmpty && browser.fetches.entries.isEmpty, "nothing listed", file: file, line: line)
        XCTAssertNil(arriving, "nothing left where it came in", file: file, line: line)
    }

    private func unmarked(_ tab: Search.Tab) async -> Bool {
        (try? await tab.web.evaluateJavaScript("window.mark ? 0 : 1") as? Int) == 1
    }

    private func until(_ what: String, file: StaticString = #filePath, line: UInt = #line,
                       _ condition: @MainActor () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("Waited for: \(what). Tabs: \(browser.tabs.map { $0.address?.absoluteString ?? "" }); "
                + "coming in: \(browser.fetches.entries.map { "\($0.name) \($0.state) \($0.request?.url?.absoluteString ?? "")" }); "
                + "saved: \(browser.loot.kept.map(\.name))", file: file, line: line)
        throw URLError(.timedOut)
    }
}
