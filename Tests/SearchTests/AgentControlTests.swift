import AppKit
import WebKit
import XCTest
@testable import Search

/// Coding agents (AgentControl): the question's rules, what may be read and
/// where an agent may go, what a page's secret fields give back, and the
/// socket's permissions. Pages are laid out in the bench's room, off every
/// screen; nothing is shown.
@MainActor
final class AgentControlTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    /// The room the pages were laid out in goes back off the window list:
    /// later tests count every window ordered in as one shown.
    override func tearDown() {
        PageRoom.shared.window?.orderOut(nil)
        super.tearDown()
    }

    // MARK: - consent

    func testNothingBeforeHelloAndNothingWhileAsking() {
        var consent = AgentConsent()
        XCTAssertEqual(consent.verdict(for: "hello"), .go)
        XCTAssertEqual(consent.verdict(for: "open"), .refuse("hello_first"))
        XCTAssertTrue(consent.hello())
        XCTAssertFalse(consent.hello(), "the question goes up once")
        XCTAssertEqual(consent.state, .asking)
        for verb in ["open", "tabs", "read", "click", "shot"] {
            XCTAssertEqual(consent.verdict(for: verb), .wait, verb)
        }
        XCTAssertFalse(consent.may(.read, own: true))
    }

    func testAllowedWithoutTabs() {
        var consent = AgentConsent()
        consent.hello()
        consent.answer(allow: true, seesTabs: false)
        XCTAssertEqual(consent.state, .allowed)
        XCTAssertEqual(consent.verdict(for: "open"), .go)
        XCTAssertEqual(consent.verdict(for: "hello"), .refuse("said_hello"))
        XCTAssertTrue(consent.may(.read, own: true))
        XCTAssertTrue(consent.may(.drive, own: true))
        XCTAssertFalse(consent.may(.read, own: false), "your tabs only if you said so")
        XCTAssertFalse(consent.may(.drive, own: false))
    }

    func testSeeingYourTabsIsNeverUsingThem() {
        var consent = AgentConsent()
        consent.hello()
        consent.answer(allow: true, seesTabs: true)
        XCTAssertTrue(consent.may(.read, own: false))
        XCTAssertFalse(consent.may(.drive, own: false))
    }

    func testRefusedAndEndedAreFinal() {
        var refused = AgentConsent()
        refused.hello()
        refused.answer(allow: false, seesTabs: true)
        XCTAssertEqual(refused.state, .refused)
        XCTAssertFalse(refused.seesTabs)
        XCTAssertEqual(refused.verdict(for: "open"), .refuse("not_allowed"))
        refused.answer(allow: true, seesTabs: true)
        XCTAssertEqual(refused.state, .refused, "no second answer")

        var ended = AgentConsent()
        ended.hello()
        ended.answer(allow: true, seesTabs: true)
        ended.end()
        XCTAssertEqual(ended.state, .ended)
        XCTAssertEqual(ended.verdict(for: "tabs"), .refuse("stopped"))
        XCTAssertFalse(ended.may(.read, own: true))
        ended.answer(allow: true, seesTabs: true)
        XCTAssertEqual(ended.state, .ended)

        var early = AgentConsent()
        early.answer(allow: true, seesTabs: false)
        XCTAssertEqual(early.state, .connected, "no answer to a question that isn't up")
    }

    // MARK: - addresses

    func testOnlyTheWeb() {
        XCTAssertEqual(AgentRules.address("https://example.com/a?b=1")?.absoluteString, "https://example.com/a?b=1")
        XCTAssertEqual(AgentRules.address("http://127.0.0.1:8080/")?.host, "127.0.0.1")
        XCTAssertEqual(AgentRules.address("example.com")?.absoluteString, "https://example.com")
        for refused in ["file:///etc/passwd", "search://settings", "search://passwords", "javascript:alert(1)",
                        "data:text/html,hi", "about:blank", "webkit-extension://abc/popup.html",
                        "chrome-extension://abc/x", "mailto:a@b.c", "tel:123", "ftp://example.com/",
                        "https://user:pass@example.com/", "https://", "", "two words", "FILE:///tmp"] {
            XCTAssertNil(AgentRules.address(refused), refused)
        }
        XCTAssertNil(AgentRules.address(InternalPage.scheme + "://settings"))
    }

    func testWhereItsPagesMayGoByThemselves() {
        for allowed in ["https://a.com", "http://a.com", "about:blank", "blob:https://a.com/x", "data:text/plain,x"] {
            XCTAssertTrue(AgentRules.mayLoad(URL(string: allowed)!), allowed)
        }
        for refused in ["file:///tmp/x", "search://settings", "mailto:a@b.c", "tel:1", "zoommtg://x", "x-apple.systempreferences:x"] {
            XCTAssertFalse(AgentRules.mayLoad(URL(string: refused)!), refused)
        }
    }

    // MARK: - tabs

    func testPrivateTabsAreNeverThere() {
        var consent = AgentConsent()
        consent.hello()
        consent.answer(allow: true, seesTabs: true)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let shy = Tab(shy: true, configuration: configuration)
        let yours = Tab(configuration: configuration)
        XCTAssertEqual(AgentRules.refusal(for: shy, own: false, consent: consent, use: .read), "stale_page")
        XCTAssertEqual(AgentRules.refusal(for: shy, own: true, consent: consent, use: .read), "stale_page")
        XCTAssertNil(AgentRules.refusal(for: yours, own: false, consent: consent, use: .read))
        XCTAssertEqual(AgentRules.refusal(for: yours, own: false, consent: consent, use: .drive), "not_yours")
    }

    // MARK: - keys, conditions, names, pace

    func testKeysNeverCommands() {
        XCTAssertEqual(AgentRules.key("Enter")?.code, 36)
        XCTAssertEqual(AgentRules.key("shift+Tab")?.flags.contains(.shift), true)
        XCTAssertEqual(AgentRules.key("a")?.characters, "a")
        XCTAssertEqual(AgentRules.key("shift++")?.characters, "+")
        XCTAssertEqual(AgentRules.key("ctrl+ArrowLeft")?.flags.contains(.control), true)
        // H2: Cocoa's Emacs keys cut and yank: ctrl and a character, never.
        for refused in ["cmd+v", "cmd+a", "command+w", "meta+c", "shift+cmd+n", "", "ab", "hyper+x",
                        "ctrl+k", "ctrl+y", "control+k", "ctrl+shift+y", "ctrl+a", "ctrl+t", "ctrl+1", "ctrl++"] {
            XCTAssertNil(AgentRules.key(refused), refused)
        }
    }

    // H1: no CSS of the agent's, escaped or not; on your tabs, only the
    // address and title, matched against the address with its secrets out.
    func testNoSelectorsAtAll() {
        for selector in ["input[value^='a']", #"[va\lue^="a"]"#, #"[v\61lue^="a"]"#, "input:placeholder-shown",
                         "input:invalid", "input:autofill", "#done"] {
            guard case .failure(let refusal) = AgentRules.condition(["selector": selector], own: true) else {
                return XCTFail("took \(selector)")
            }
            XCTAssertEqual(refusal.code, "bad_condition")
        }
        guard case .success(let own) = AgentRules.condition(["text": "Hello", "role": "button", "name": "Send"], own: true)
        else { return XCTFail("text, role and name, on its own tab") }
        XCTAssertEqual(own.page.count, 3)
        for key in ["text", "role", "name"] {
            guard case .failure = AgentRules.condition([key: "x"], own: false) else { return XCTFail("\(key) on your tab") }
        }
        guard case .success(let yours) = AgentRules.condition(["url": "/done", "title": "done"], own: false)
        else { return XCTFail("url and title on your tab") }
        XCTAssertTrue(yours.page.isEmpty)
        XCTAssertTrue(yours.met(page: true, url: "https://a.test/done?pw=hunter2", title: "done"))
        // The address's secret is never something to wait on.
        guard case .success(let probing) = AgentRules.condition(["url": "pw=h"], own: false) else { return XCTFail() }
        XCTAssertFalse(probing.met(page: true, url: "https://a.test/done?pw=hunter2", title: ""))
        guard case .success(let gone) = AgentRules.condition(["title": "Loading", "gone": true], own: false) else { return XCTFail() }
        XCTAssertTrue(gone.met(page: true, url: "", title: "Done"))
    }

    // L3
    func testSecretsTakenOutOfAddresses() {
        XCTAssertEqual(AgentRules.url("https://a.test/done?name=Ada&pw=hunter2"), "https://a.test/done?name=Ada&pw=redacted")
        XCTAssertEqual(AgentRules.url("https://a.test/?password=x&otp=123456&code=9&token=t&q=cats"),
                       "https://a.test/?password=redacted&otp=redacted&code=redacted&token=redacted&q=cats")
        XCTAssertEqual(AgentRules.url("https://a.test/cb#access_token=abc&state=1"), "https://a.test/cb#access_token=redacted&state=1")
        XCTAssertEqual(AgentRules.url("https://a.test/?q=pass"), "https://a.test/?q=pass", "a value is only hidden by its name")
        XCTAssertEqual(AgentRules.url("https://a.test/#top"), "https://a.test/#top")
        XCTAssertEqual(AgentRules.url(""), "")
        for name in ["mdp", "kennwort", "pw1", "pwd2", "contrasena", "senha", "haslo", "passwd"] {
            XCTAssertEqual(AgentRules.url("https://a.test/?\(name)=s3cret"), "https://a.test/?\(name)=redacted", name)
        }
        XCTAssertEqual(AgentRules.scrubbed("Couldn't open https://a.test/x?token=abc: refused. Also http://b.test/?q=1"),
                       "Couldn't open https://a.test/x?token=redacted: refused. Also http://b.test/?q=1")
    }

    // M4: a fresh mouse click, on the control pressed, in its window.
    func testOnlyAFreshClickOnTheControlAnswers() throws {
        _ = NSApplication.shared
        func window() -> NSWindow {
            NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 300, height: 200), styleMask: [.titled],
                     backing: .buffered, defer: false)
        }
        let here = window(), other = window()
        let button = NSView(frame: NSRect(x: 100, y: 50, width: 80, height: 30))
        here.contentView?.addSubview(button)
        let asked: TimeInterval = 1000
        func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow, at time: TimeInterval) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: time, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        let middle = button.convert(NSPoint(x: 40, y: 15), to: nil)
        func click(_ event: NSEvent?) -> Bool { AgentRules.isClick(event, on: button, in: here, after: asked + 0.5) }
        XCTAssertFalse(click(nil), "Accessibility's press has no event")
        XCTAssertTrue(click(mouse(.leftMouseUp, at: middle, in: here, at: asked + 1)))
        XCTAssertTrue(click(mouse(.leftMouseDown, at: middle, in: here, at: asked + 1)))
        XCTAssertFalse(click(mouse(.leftMouseUp, at: middle, in: here, at: asked - 3)), "an earlier click still current")
        XCTAssertFalse(click(mouse(.leftMouseUp, at: middle, in: here, at: asked + 0.3)), "in the question's first half second")
        XCTAssertFalse(click(mouse(.leftMouseUp, at: NSPoint(x: 10, y: 10), in: here, at: asked + 1)), "beside the button")
        XCTAssertFalse(click(mouse(.leftMouseUp, at: middle, in: other, at: asked + 1)), "in another window")
        XCTAssertFalse(click(mouse(.rightMouseUp, at: middle, in: here, at: asked + 1)))
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: asked + 1, windowNumber: here.windowNumber,
                                   context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)
        XCTAssertFalse(click(key), "Return never allows")
        XCTAssertFalse(AgentRules.isClick(mouse(.leftMouseUp, at: middle, in: here, at: asked + 1), on: nil, in: here, after: asked))
    }

    // Low 3: no control characters but tab and newline.
    func testNoControlCharacters() {
        XCTAssertTrue(AgentRules.typeable("Ada\tLovelace\nline two"))
        XCTAssertFalse(AgentRules.typeable("\u{0b}"))
        XCTAssertFalse(AgentRules.typeable("x\u{19}"))
        XCTAssertFalse(AgentRules.typeable("\u{1b}"))
        XCTAssertNil(AgentRules.key("\u{0b}"))
        XCTAssertNil(AgentRules.key("shift+\u{19}"))
    }

    func testClientNames() {
        XCTAssertEqual(AgentRules.clientName("Claude Code"), "Claude Code")
        XCTAssertEqual(AgentRules.clientName("“Search” wants\nto"), "Search wantsto")
        XCTAssertEqual(AgentRules.clientName(""), "A program")
        XCTAssertEqual(AgentRules.clientName(nil), "A program")
        XCTAssertEqual(AgentRules.clientName(String(repeating: "x", count: 200)).count, 40)
    }

    func testPace() {
        var pace = AgentPace()
        for n in 0..<8 { XCTAssertEqual(pace.delay(at: 100), 0, "burst \(n)") }
        XCTAssertEqual(pace.delay(at: 100), 0.2, accuracy: 0.001)
        // Run as told: a second later, five more are free.
        var later = AgentPace()
        for _ in 0..<9 { _ = later.delay(at: 0) }
        XCTAssertEqual(later.delay(at: 1.2), 0, accuracy: 0.001)
    }

    // MARK: - what a page gives back

    private func page(_ html: String) async throws -> WKWebView {
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: {
            let c = WKWebViewConfiguration()
            c.websiteDataStore = .nonPersistent()
            return c
        }())
        PageRoom.shared.made().contentView?.addSubview(web)
        web.loadHTMLString(html, baseURL: URL(string: "https://agent-test.invalid/"))
        for _ in 0..<100 where web.isLoading || web.url == nil {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        try await Task.sleep(nanoseconds: 200_000_000)
        return web
    }

    private func run(_ web: WKWebView, _ script: String) async throws -> [String: Any] {
        let value = try await web.evaluateJavaScript(script, contentWorld: Web.world)
        let text = try XCTUnwrap(value as? String)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    func testSecretValuesNeverLeaveThePage() async throws {
        let web = try await page("""
            <!doctype html><title>secrets</title>
            <label>Name <input id=name value="Ada"></label>
            <label>Password <input type=password id=pw value="hunter2"></label>
            <label>Card <input id=cc autocomplete="cc-number" value="4242424242424242"></label>
            <label>Security code <input id=cvc value="123"></label>
            <label>Code <input id=otp autocomplete="one-time-code" value="987654"></label>
            <label>Shown <input type=password id=shown value="opensesame"></label>
            <button id=show onclick="document.getElementById('shown').type='text'">Show</button>
            """)
        defer { web.removeFromSuperview() }
        let first = try await run(web, PageScripts.read(key: "__test", snap: 1, most: 50, longest: 5000, text: true))
        // The field shown as text after it was read as a password.
        _ = try await web.evaluateJavaScript("document.getElementById('shown').type = 'text'; true")
        let second = try await run(web, PageScripts.read(key: "__test", snap: 2, most: 50, longest: 5000, text: true))
        for out in [first, second] {
            let all = String(data: try JSONSerialization.data(withJSONObject: out), encoding: .utf8) ?? ""
            for secret in ["hunter2", "4242424242424242", "987654", "opensesame"] {
                XCTAssertFalse(all.contains(secret), "\(secret) left the page")
            }
            XCTAssertFalse(all.contains("\"value\":\"123\""), "the card's code left the page")
            XCTAssertTrue(all.contains("Ada"), "an ordinary field's value is read")
            let nodes = out["nodes"] as? [[String: Any]] ?? []
            XCTAssertEqual(nodes.filter { $0["redacted"] as? Bool == true }.count, 5)
        }
        // Typing into a secret field says whether it took, never what it held.
        let index = (second["nodes"] as? [[String: Any]] ?? []).firstIndex { $0["name"] as? String == "Password" } ?? -1
        let focused = try await run(web, PageScripts.touch(key: "__test", snap: 2, index: index, how: "focus", text: "x", replace: false))
        XCTAssertTrue(focused["want"] is NSNull || focused["want"] == nil, "what it held stays in the page")
        let wrong = try await run(web, PageScripts.touch(key: "__test", snap: 2, index: index, how: "verify", text: "guess", replace: true))
        XCTAssertEqual(wrong["verified"] as? Bool, false)
        XCTAssertNil(wrong["holds"])
        // And where a picture must be blacked out: the five fields.
        let boxes = try await run(web, PageScripts.secrets)
        XCTAssertEqual((boxes["boxes"] as? [[Double]])?.count, 5)
    }

    // The outline an agent reads (outline_page, actions that look): a link's
    // address written short keeps its secrets out as a full one does.
    func testOutlineLinksKeepSecretsOut() {
        XCTAssertEqual(AgentControl.scrubbedLinks("[p1.s1.e3] link \"Back\" → /done?name=Ada&pw=hunter2"),
                       "[p1.s1.e3] link \"Back\" → /done?name=Ada&pw=redacted")
        XCTAssertEqual(AgentControl.scrubbedLinks("link \"x\" → /cb#access_token=abc&state=1 ↓"),
                       "link \"x\" → /cb#access_token=redacted&state=1 ↓")
        // Cut short by the outline: still read, the ellipsis put back.
        XCTAssertEqual(AgentControl.scrubbedLinks("link \"y\" → /a?token=abcdef…"), "link \"y\" → /a?token=redacted…")
        XCTAssertEqual(AgentControl.scrubbedLinks("link \"z\" → /plain/path"), "link \"z\" → /plain/path")
        // A broken address, with a query: its secret never comes back.
        for odd in ["/a%zz?pw=s3cret", "/a?pw=s3cret[", "//?pw=s3cret"] {
            XCTAssertFalse(AgentControl.scrubbedLinks("link \"w\" → \(odd)").contains("s3cret"), odd)
        }
    }

    func testOutlineKeepsSecretValuesInThePage() async throws {
        let web = try await page("""
            <!doctype html><title>secrets</title><h1>Sign in</h1>
            <label>Name <input id=name value="Ada"></label>
            <label>Password <input type=password id=pw value="hunter2"></label>
            <label>Card <input id=cc autocomplete="cc-number" value="4242424242424242"></label>
            <button>Go</button>
            """)
        defer { web.removeFromSuperview() }
        for mode in ["see", "read", "seek"] {
            let out = try await run(web, PageScripts.outline(key: "__test", snap: 1, options: ["mode": mode, "want": "a", "mark": "m:"]))
            let text = out["text"] as? String ?? ""
            XCTAssertFalse(text.contains("hunter2"), "\(mode): the password left the page")
            XCTAssertFalse(text.contains("4242424242424242"), "\(mode): the card left the page")
        }
        let seen = try await run(web, PageScripts.outline(key: "__test", snap: 1, options: ["mode": "see", "mark": "m:"]))
        XCTAssertTrue((seen["text"] as? String ?? "").contains("(secret, filled)"), seen["text"] as? String ?? "")
    }

    // fill: a list's option chosen by its label, and a checkbox's state read
    // before it is clicked.
    func testChoosingAnOptionAndReadingAState() async throws {
        let web = try await page("""
            <!doctype html><title>choose</title>
            <label>Country <select id=c><option value=fr>France</option><option value=jp>Japan</option>
              <option disabled>Mars</option></select></label>
            <label><input type=checkbox id=t checked> Terms</label>
            <label><input type=checkbox id=n> News</label>
            <div role=switch aria-checked=true tabindex=0>Dark</div>
            <script>document.getElementById('c').onchange = function () { document.title = 'changed ' + this.value; };</script>
            """)
        defer { web.removeFromSuperview() }
        let read = try await run(web, PageScripts.read(key: "__test", snap: 1, most: 50, longest: 100, text: false))
        let nodes = read["nodes"] as? [[String: Any]] ?? []
        func at(_ name: String) -> Int { nodes.firstIndex { ($0["name"] as? String ?? "").hasPrefix(name) } ?? -1 }
        let chose = try await run(web, PageScripts.touch(key: "__test", snap: 1, index: at("Country"), how: "set", text: "japan", replace: true))
        XCTAssertEqual(chose["verified"] as? Bool, true)
        XCTAssertEqual(chose["chose"] as? String, "Japan")
        let title = try await web.evaluateJavaScript("document.title") as? String
        XCTAssertEqual(title, "changed jp", "the page hears the change")
        let byValue = try await run(web, PageScripts.touch(key: "__test", snap: 1, index: at("Country"), how: "set", text: "fr", replace: true))
        XCTAssertEqual(byValue["chose"] as? String, "France")
        let none = try await run(web, PageScripts.touch(key: "__test", snap: 1, index: at("Country"), how: "set", text: "Atlantis", replace: true))
        XCTAssertEqual(none["error"] as? String, "no_option")
        let off = try await run(web, PageScripts.touch(key: "__test", snap: 1, index: at("Country"), how: "set", text: "Mars", replace: true))
        XCTAssertEqual(off["error"] as? String, "not_editable")
        for (name, on) in [("Terms", true), ("News", false), ("Dark", true)] {
            let state = try await run(web, PageScripts.touch(key: "__test", snap: 1, index: at(name), how: "state", text: nil, replace: true))
            XCTAssertEqual(state["on"] as? Bool, on, name)
        }
    }

    func testFileFieldsAreLeftToYou() async throws {
        let web = try await page("<!doctype html><input type=file id=f><button>Go</button>")
        defer { web.removeFromSuperview() }
        let read = try await run(web, PageScripts.read(key: "__test", snap: 1, most: 50, longest: 100, text: false))
        let index = (read["nodes"] as? [[String: Any]] ?? []).firstIndex { $0["role"] as? String == "button" && $0["name"] as? String != "Go" } ?? 0
        let touched = try await run(web, PageScripts.touch(key: "__test", snap: 1, index: index, how: "click", text: nil, replace: true, strict: true))
        XCTAssertEqual(touched["error"] as? String, "file_input")
    }

    // MARK: - the socket

    func testSocketIsThisUsersOnly() throws {
        let control = AgentControl.shared
        let path = AgentControl.socket.path, dir = AgentControl.folder.path
        try FileManager.default.createDirectory(at: AgentControl.folder, withIntermediateDirectories: true)
        // A folder left open to everyone, and a file there before, are not kept as they were.
        chmod(dir, 0o777)
        FileManager.default.createFile(atPath: path, contents: Data(), attributes: [.posixPermissions: 0o666])
        let mask = umask(0o022)
        umask(mask)
        control.start()
        defer {
            control.stop()
            try? FileManager.default.removeItem(at: AgentControl.folder)
        }
        XCTAssertTrue(control.running)
        var info = stat()
        XCTAssertEqual(lstat(path, &info), 0)
        XCTAssertEqual(info.st_mode & S_IFMT, S_IFSOCK)
        XCTAssertEqual(info.st_mode & 0o777, 0o600)
        XCTAssertEqual(info.st_uid, getuid())
        XCTAssertEqual(lstat(dir, &info), 0)
        XCTAssertEqual(info.st_mode & S_IFMT, S_IFDIR)
        XCTAssertEqual(info.st_mode & 0o777, 0o700, "the folder only this user can open")
        XCTAssertTrue(path.hasPrefix(Store.folder.path), "in Search's own folder")
        let now = umask(0o022)
        umask(now)
        XCTAssertEqual(now, mask, "the process's umask is left alone")
        control.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: path), "gone when turned off")
    }

    // L4: a folder that is a link to somewhere else is not listened in.
    func testALinkedFolderIsRefused() throws {
        let elsewhere = FileManager.default.temporaryDirectory.appendingPathComponent("agent-elsewhere-\(getpid())")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: AgentControl.folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: AgentControl.folder)
        try FileManager.default.createSymbolicLink(at: AgentControl.folder, withDestinationURL: elsewhere)
        defer {
            AgentControl.shared.stop()
            try? FileManager.default.removeItem(at: AgentControl.folder)
            try? FileManager.default.removeItem(at: elsewhere)
        }
        XCTAssertNil(AgentControl.listen())
        AgentControl.shared.start()
        XCTAssertFalse(AgentControl.shared.running)
        XCTAssertFalse(FileManager.default.fileExists(atPath: elsewhere.appendingPathComponent("agent.sock").path))
    }

    // M3: what Search fills, and any box once a password, stay secret.
    func testWhatSearchFillsStaysSecret() async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(source: FormRelay.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Web.world))
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        PageRoom.shared.made().contentView?.addSubview(web)
        defer { web.removeFromSuperview() }
        web.loadHTMLString("""
            <!doctype html><title>fill</title>
            <form><label>Email <input id=user type=email></label>
            <label>Secret <input id=pass type=password></label></form>
            <div id=cells><input id=c0 maxlength=1 autocomplete=one-time-code inputmode=numeric><input id=c1 maxlength=1 inputmode=numeric>
            <input id=c2 maxlength=1 inputmode=numeric><input id=c3 maxlength=1 inputmode=numeric></div>
            <label>Later <input id=later type=password></label>
            """, baseURL: URL(string: "https://agent-fill.invalid/"))
        for _ in 0..<100 where web.isLoading || web.url == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        try await Task.sleep(nanoseconds: 300_000_000)
        let filled = try await web.evaluateJavaScript("""
            var ok = window.__officeForms.fill('ada@example.test', 'filled-pw-1');
            document.getElementById('c0').focus();
            var coded = window.__officeForms.code('4831');
            // A password box focused and typed in, never read before it is shown as text.
            var later = document.getElementById('later'); later.focus(); later.value = 'typed-pw-2';
            later.dispatchEvent(new Event('input', { bubbles: true }));
            // Every box shown as plain text, as "show password" would.
            ['pass', 'later'].forEach(function (id) { document.getElementById(id).type = 'text'; });
            ['c0', 'c1', 'c2', 'c3'].forEach(function (id) { document.getElementById(id).removeAttribute('autocomplete'); });
            JSON.stringify([ok, coded, document.getElementById('c1').value]);
            """, contentWorld: Web.world) as? String
        XCTAssertEqual(filled, #"[true,true,"8"]"#, "Search filled the password and the code")
        let read = try await run(web, PageScripts.read(key: "__test", snap: 1, most: 50, longest: 5000, text: true))
        let all = String(data: try JSONSerialization.data(withJSONObject: read), encoding: .utf8) ?? ""
        for secret in ["filled-pw-1", "typed-pw-2", "\"value\":\"4\"", "\"value\":\"8\"", "\"value\":\"3\"", "\"value\":\"1\""] {
            XCTAssertFalse(all.contains(secret), "\(secret) left the page")
        }
        XCTAssertTrue(all.contains("ada@example.test"), "the name Search filled is not a secret")
        let boxes = try await run(web, PageScripts.secrets)
        XCTAssertEqual((boxes["boxes"] as? [[Double]])?.count, 6, "the password, the four cells and the later one")
    }

    // A "show password" that swaps a box for a new one holding its value:
    // the new one stays secret, whether the first was typed in (the forms
    // script) or only seen as secret by an agent's read (PageHands). The
    // forms script watches for swaps only from the first secret on.
    func testSwappedBoxStaysSecret() async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(source: FormRelay.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Web.world))
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        PageRoom.shared.made().contentView?.addSubview(web)
        defer { web.removeFromSuperview() }
        web.loadHTMLString("""
            <!doctype html><title>swap</title>
            <p id=one><label>Code <input id=otp name=otp value="551177"></label></p>
            <div id=later></div>
            """, baseURL: URL(string: "https://agent-swap.invalid/"))
        for _ in 0..<100 where web.isLoading || web.url == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        try await Task.sleep(nanoseconds: 300_000_000)
        let watching = try await web.evaluateJavaScript("typeof globalThis.__searchWatchSwaps", contentWorld: Web.world) as? String
        XCTAssertEqual(watching, "function")
        // An agent's read sees the code box as secret before anything was typed.
        let first = try await run(web, PageScripts.read(key: "__swap", snap: 1, most: 50, longest: 5000, text: true))
        XCTAssertFalse(String(describing: first).contains("551177"))
        _ = try await web.evaluateJavaScript("""
            // The new box's own name says nothing secret.
            var n = 0;
            function swap(id, value) {
              var old = document.getElementById(id), box = document.createElement('input');
              box.id = 'shown' + (++n); box.value = value; old.replaceWith(box);
            }
            swap('otp', '551177');
            // A password box comes only now: the code's swap above was
            // watched because the agent's read found the code secret.
            document.getElementById('later').innerHTML = '<label>Secret <input id=pass type=password></label>';
            var pass = document.getElementById('pass'); pass.focus(); pass.value = 'typed-pw-9';
            pass.dispatchEvent(new Event('input', { bubbles: true }));
            swap('pass', 'typed-pw-9');
            true;
            """)
        try await Task.sleep(nanoseconds: 100_000_000)
        let read = try await run(web, PageScripts.read(key: "__swap", snap: 2, most: 50, longest: 5000, text: true))
        let all = String(data: try JSONSerialization.data(withJSONObject: read), encoding: .utf8) ?? ""
        for secret in ["551177", "typed-pw-9"] {
            XCTAssertFalse(all.contains(secret), "\(secret) left the page after its box was swapped")
        }
    }

    // M2: whatever can't be read is blacked out of a picture.
    func testPicturesBlackOutWhatCantBeRead() async throws {
        let web = try await page("""
            <!doctype html><title>frames</title>
            <iframe srcdoc="<p>same origin</p>" style="width:200px;height:100px"></iframe>
            <iframe src="https://elsewhere.invalid/" style="width:200px;height:100px"></iframe>
            <embed type="text/plain" style="width:100px;height:50px">
            <closed-thing style="display:block;width:120px;height:40px"></closed-thing>
            <script>customElements.define('closed-thing', class extends HTMLElement {
              constructor() { super(); this.attachShadow({ mode: 'closed' }).innerHTML = '<input value="4242">'; } });</script>
            <open-thing style="display:block;width:120px;height:40px"></open-thing>
            <script>customElements.define('open-thing', class extends HTMLElement {
              constructor() { super(); this.attachShadow({ mode: 'open' }).innerHTML = '<input type=password value="x">'; } });</script>
            <p>Plain <input value="shown"></p>
            """)
        defer { web.removeFromSuperview() }
        let boxes = try await run(web, PageScripts.secrets)
        // Two frames, the embed, the closed root's host, the open root's password.
        XCTAssertEqual((boxes["boxes"] as? [[Double]])?.count, 5, "\(boxes)")
    }

    // Low 9: a closed root on a standard element, up to a widget's size.
    func testClosedRootsOnStandardElements() async throws {
        let web = try await page("""
            <!doctype html><div id=small style="width:200px;height:40px"></div>
            <div id=wide style="width:1200px;height:600px"></div>
            <script>document.getElementById('small').attachShadow({ mode: 'closed' }).innerHTML = '<b>4242</b>';</script>
            """)
        defer { web.removeFromSuperview() }
        let boxes = try await run(web, PageScripts.secrets)
        XCTAssertEqual((boxes["boxes"] as? [[Double]])?.count, 1, "the small one, not a page-sized background")
    }

    // M2a: hidden in the page for the picture, then put back as it was.
    func testHiddenForThePictureAndPutBack() async throws {
        let web = try await page("""
            <!doctype html><input id=pw type=password value=x>
            <iframe id=f srcdoc="hi" style="opacity:0.5"></iframe><input id=plain value=y>
            """)
        defer { web.removeFromSuperview() }
        func opacity(_ id: String) async throws -> String {
            try await web.evaluateJavaScript("getComputedStyle(document.getElementById('\(id)')).opacity") as? String ?? ""
        }
        let hidden = try await run(web, PageScripts.hidden(key: "__testHidden"))
        XCTAssertEqual((hidden["boxes"] as? [[Double]])?.count, 2)
        let duringPw = try await opacity("pw"), duringFrame = try await opacity("f"), duringPlain = try await opacity("plain")
        XCTAssertEqual(duringPw, "0")
        XCTAssertEqual(duringFrame, "0")
        XCTAssertEqual(duringPlain, "1")
        let shown = try await run(web, PageScripts.shown(key: "__testHidden"))
        XCTAssertEqual(shown["shown"] as? Int, 2)
        let afterPw = try await opacity("pw"), afterFrame = try await opacity("f")
        XCTAssertEqual(afterPw, "1")
        XCTAssertEqual(afterFrame, "0.5", "its own opacity put back")
    }

    // Low 4: in a shadow root, swapped for a text box, or typed into a code row.
    func testSecretsSearchSeesOnItsOwn() async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(
            WKUserScript(source: FormRelay.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Web.world))
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        PageRoom.shared.made().contentView?.addSubview(web)
        defer { web.removeFromSuperview() }
        web.loadHTMLString("""
            <!doctype html><title>own</title>
            <login-box id=host></login-box>
            <script>document.getElementById('host').attachShadow({ mode: 'open' }).innerHTML =
              '<label>Key <input id=inner type=password></label>';</script>
            <span id=swap><input id=pw type=password></span>
            <div id=row><input maxlength=1><input maxlength=1><input maxlength=1><input maxlength=1></div>
            """, baseURL: URL(string: "https://agent-own.invalid/"))
        for _ in 0..<100 where web.isLoading || web.url == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        try await Task.sleep(nanoseconds: 300_000_000)
        _ = try await web.evaluateJavaScript("""
            var inner = document.getElementById('host').shadowRoot.getElementById('inner');
            inner.focus(); inner.value = 'shadow-pw-3'; inner.type = 'text';
            var pw = document.getElementById('pw'); pw.focus(); pw.value = 'swapped-pw-4';
            var shown = document.createElement('input'); shown.value = pw.value;
            pw.replaceWith(shown);
            document.querySelectorAll('#row input').forEach(function (b, i) {
              b.value = String(7 - i); b.dispatchEvent(new Event('input', { bubbles: true }));
            });
            true
            """)
        try await Task.sleep(nanoseconds: 200_000_000)
        let read = try await run(web, PageScripts.read(key: "__test", snap: 1, most: 50, longest: 5000, text: true))
        let all = String(data: try JSONSerialization.data(withJSONObject: read), encoding: .utf8) ?? ""
        for secret in ["shadow-pw-3", "swapped-pw-4", "\"value\":\"7\"", "\"value\":\"6\"", "\"value\":\"5\"", "\"value\":\"4\""] {
            XCTAssertFalse(all.contains(secret), "\(secret) left the page")
        }
    }

    // H2, tried for real: ctrl+k in a password box, ctrl+y in a text box.
    // Refused in `press` either way; this records what WebKit itself does.
    func testWhatEmacsKeysDoToAPassword() async throws {
        let web = try await page("<!doctype html><input id=pw type=password value=hunter2><input id=out>")
        defer { web.removeFromSuperview() }
        _ = try await web.evaluateJavaScript("var p = document.getElementById('pw'); p.focus(); p.setSelectionRange(0, 0); true")
        PageRoom.shared.made().makeFirstResponder(web)
        PageHands.key(web, code: 40, characters: "\u{0b}", flags: .control)
        try await Task.sleep(nanoseconds: 300_000_000)
        _ = try await web.evaluateJavaScript("document.getElementById('out').focus(); true")
        PageHands.key(web, code: 16, characters: "\u{19}", flags: .control)
        try await Task.sleep(nanoseconds: 300_000_000)
        let out = try await web.evaluateJavaScript("document.getElementById('out').value") as? String ?? ""
        let pw = try await web.evaluateJavaScript("document.getElementById('pw').value") as? String ?? ""
        print("AgentControlTests: ctrl+k in a password box left it \(pw.isEmpty ? "empty" : "as it was"); ctrl+y yanked “\(out.isEmpty ? "" : out == "hunter2" ? "the password" : "something else")”")
        XCTAssertNil(AgentRules.key("ctrl+k"))
        XCTAssertNil(AgentRules.key("ctrl+y"))
    }


    /// A selector can only say where something is: never a yes or no on what
    /// a field holds, where a link goes or what state something is in.
    func testSelectorsThatAnswerNothingSecret() {
        for good in ["#delivery strong", "#code", ".result > a", "form#checkout input[name=email]",
                     "ul li:nth-child(2n+1)", "li:first-child", "tr:nth-of-type(odd) td", "button:not(.ghost)",
                     "[data-testid=\"submit\"]", "input[type=password]", "[aria-label='Close' i]", "a ~ b, c + d, *"] {
            XCTAssertTrue(AgentRules.selector(good), good)
        }
        for bad in ["body:has(input[type=password][value^=\"hun\"])", "[id*=\"a\"]", "[name~=x]", "[aria-label*=x]", "html:has(input[name=csrf][value^=\"C\"])",
                    "input[value^=a]", "a[href*=\"token=abc\"]", "img[src*=x]", "form[action*=x]", "meta[content]",
                    "input:autofill", "input:placeholder-shown", "input:invalid", "input:checked", ":is(a)", ":where(a)",
                    "a:visited", "p::first-line", "li:nth-child(2 of .x)", "input[na\\6d e=pw]", "#a\\:b",
                    "input[type=text]:not(:placeholder-shown)", "a[href]", "x[name=\"a]\"]", "=a", "", "a\"b",
                    String(repeating: "a", count: 301), "li:nth-child", "a:not"] {
            XCTAssertFalse(AgentRules.selector(bad), bad)
        }
    }

    // MARK: - Stop, and what it does to a credential

    private func testBrowser() -> Browser {
        let browser = Browser(record: WindowRecord())
        browser.welcoming = false
        browser.folded = false
        return browser
    }

    /// Stop on a session let in by a credential revokes that connector's
    /// grant, so a correct-credential reconnect must be asked again.
    func testStopOnACredentialAdmittedSessionRevokesIt() throws {
        let trust = ConnectorTrust.shared
        let profile = UUID()
        let credential = try unwrapped(trust.enroll(name: "stop-revoke", profileID: profile))
        defer { _ = trust.forget("stop-revoke") }
        let browser = testBrowser()
        defer { browser.window?.close() }
        let control = AgentControl.shared
        control.showForTest("agent", in: browser, connector: "stop-revoke", admittedBy: "connector:stop-revoke")
        // The enrolled grant is there before the Stop.
        XCTAssertNotNil(trust.verify(name: "stop-revoke", credential: credential, profileID: profile))
        control.stopSession()
        // Revoked: the right credential no longer admits.
        XCTAssertNil(trust.verify(name: "stop-revoke", credential: credential, profileID: profile))
        XCTAssertTrue(control.sessions.isEmpty)
    }

    /// Stop on a session that presented a credential and was asked instead
    /// (a wrong or absent one, allowed for this session only) leaves the
    /// enrolled grant usable: the one-session Allow must not revoke it.
    func testStopOnAFallThroughSessionLeavesTheGrantUsable() throws {
        let trust = ConnectorTrust.shared
        let profile = UUID()
        let credential = try unwrapped(trust.enroll(name: "stop-fallthrough", profileID: profile))
        defer { _ = trust.forget("stop-fallthrough") }
        let browser = testBrowser()
        defer { browser.window?.close() }
        let control = AgentControl.shared
        // Tagged with the connector it presented, but admittedBy is nil: it
        // was never let in by the credential.
        control.showForTest("agent", in: browser, connector: "stop-fallthrough", admittedBy: nil)
        control.stopSession()
        // The enrolled grant stands, and a correct credential still admits.
        XCTAssertNotNil(trust.verify(name: "stop-fallthrough", credential: credential, profileID: profile))
    }

    /// Two sessions sharing one connector tag end together when one is
    /// stopped, and the sibling ending does not recurse without bound.
    func testStoppingOneOfTwoSiblingSessionsEndsBoth() throws {
        let trust = ConnectorTrust.shared
        let profile = UUID()
        let credential = try unwrapped(trust.enroll(name: "stop-siblings", profileID: profile))
        defer { _ = trust.forget("stop-siblings") }
        let browser = testBrowser()
        defer { browser.window?.close() }
        let control = AgentControl.shared
        control.showForTest("agent-one", in: browser, connector: "stop-siblings", admittedBy: "connector:stop-siblings")
        control.showSiblingForTest("agent-two", in: browser)
        XCTAssertEqual(control.sessions.count, 2)
        // Stop the first: both end, and the grant is revoked.
        control.stopSession(control.sessions.first)
        XCTAssertTrue(control.sessions.isEmpty, "both siblings end")
        XCTAssertNil(trust.verify(name: "stop-siblings", credential: credential, profileID: profile))
    }
}
