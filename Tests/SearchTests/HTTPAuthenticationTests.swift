import AppKit
import Security
import WebKit
import XCTest
@testable import Search

@MainActor
final class HTTPAuthenticationTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func protection(
        _ host: String = "auth.example",
        port: Int = 443,
        scheme: String = "https",
        realm: String? = "Members",
        method: String = NSURLAuthenticationMethodHTTPBasic
    ) -> URLProtectionSpace {
        URLProtectionSpace(host: host, port: port, protocol: scheme, realm: realm, authenticationMethod: method)
    }

    private func space(_ protection: URLProtectionSpace? = nil) throws -> HTTPAuthSpace {
        try XCTUnwrap(HTTPAuthSpace(protection ?? self.protection()))
    }

    func testExactProtectionSpaceMatching() throws {
        let original = try space()
        XCTAssertEqual(original, try space(protection("AUTH.EXAMPLE")))
        XCTAssertEqual(original, try space(protection(port: 0)))
        for other in [
            protection("sub.auth.example"),
            protection(port: 8443),
            protection(scheme: "http"),
            protection(realm: "Other"),
            protection(realm: nil),
            protection(method: NSURLAuthenticationMethodHTTPDigest),
            protection(method: NSURLAuthenticationMethodNTLM),
        ] {
            XCTAssertNotEqual(original.id, try space(other).id)
        }
        XCTAssertNotEqual(try space(protection(realm: "a:b")), try space(protection(realm: "a\nb")))
        XCTAssertEqual(try space(protection("::1", port: 8080, scheme: "http")).origin, "http://[::1]:8080")
        XCTAssertNil(HTTPAuthSpace(protection(method: NSURLAuthenticationMethodServerTrust)))
        XCTAssertNil(HTTPAuthSpace(protection(scheme: "ftp")))
        let proxy = URLProtectionSpace(
            proxyHost: "proxy.example",
            port: 8080,
            type: NSURLProtectionSpaceHTTPProxy,
            realm: "Members",
            authenticationMethod: NSURLAuthenticationMethodHTTPBasic
        )
        XCTAssertNil(HTTPAuthSpace(proxy))
        XCTAssertEqual(try space(protection(realm: nil)), try space(protection(realm: "")))
    }

    private func page(
        in browser: Browser,
        store: WKWebsiteDataStore = WKWebsiteDataStore(forIdentifier: UUID())
    ) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        let tab = Tab(configuration: config)
        browser.insert(tab, at: browser.tabs.count)
        browser.activeID = tab.id
        let web = tab.web
        web.navigationDelegate = browser
        return web
    }

    private func saveHTTP(_ credential: HTTPAuthCredential, for key: HTTPAuthSpace) -> Bool {
        Vault.save(host: key.host, user: credential.user, password: credential.password, used: Date(), http: key)
    }

    func testRememberPersistsAndFillsWithFormSavingDisabled() throws {
        let key = try space()
        let credential = HTTPAuthCredential(user: "ada", password: String(repeating: "long-password-", count: 320))
        let prefs = Shared.prefs
        let was = prefs.savesPasswords
        defer {
            prefs.savesPasswords = was
            Vault.forgetHTTP(key)
        }
        prefs.savesPasswords = false
        XCTAssertTrue(HTTPAuthentication.submit(credential, for: key, remember: true))
        XCTAssertEqual(Vault.httpCredential(for: key), credential)
        XCTAssertEqual(Vault.all().first(where: { $0.http == key })?.user, "ada")
        XCTAssertFalse(Vault.kept(for: key.host).contains { $0.user == credential.user })
    }

    func testHTTPAndFormPasswordsShareTheNormalVaultWithoutColliding() throws {
        let key = try space()
        defer {
            Vault.forgetHTTP(key)
            Vault.forget(host: key.host, user: "same-account")
        }
        XCTAssertTrue(Vault.save(host: key.host, user: "same-account", password: "form-fixture"))
        XCTAssertTrue(HTTPAuthentication.submit(
            HTTPAuthCredential(user: "same-account", password: "http-fixture"),
            for: key,
            remember: true
        ))
        let entries = Vault.all().filter { $0.host == key.host && $0.user == "same-account" }
        XCTAssertEqual(entries.count, 2, "Both passwords must appear in the normal vault")
        XCTAssertEqual(Vault.kept(for: key.host).count, 1, "HTTP credentials must not be offered in HTML forms")
        var legacyRows: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching([
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrLabel as String: Store.world.map { "Search (\($0))" } ?? "Search",
            kSecAttrServer as String: key.host,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ] as CFDictionary, &legacyRows), errSecSuccess)
        XCTAssertEqual(
            (legacyRows as? [[String: Any]])?.count,
            1,
            "Older Search builds must not offer HTTP passwords as form passwords"
        )
        let form = try XCTUnwrap(entries.first { $0.http == nil })
        let http = try XCTUnwrap(entries.first { $0.http == key })
        XCTAssertEqual(Vault.secret(of: form), "form-fixture")
        XCTAssertEqual(Vault.secret(of: http), "http-fixture")
        XCTAssertEqual(Vault.login(http)?.http, key)
        XCTAssertTrue(Vault.save(host: key.host, user: "same-account", password: "updated-form"))
        XCTAssertEqual(Vault.secret(of: http), "http-fixture")
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.relist()
        XCTAssertEqual(browser.saved.filter { $0.host == key.host }.count, 2)
        browser.forget(http)
        XCTAssertEqual(browser.saved.filter { $0.host == key.host }.count, 1)
        XCTAssertEqual(Vault.secret(of: try XCTUnwrap(Vault.kept(for: key.host).first)), "updated-form")
    }

    func testVaultHTTPEntriesKeepProtectionSpacesSeparate() throws {
        let spaces = try [
            protection(),
            protection(port: 8443),
            protection(port: 80, scheme: "http"),
            protection(realm: "Other"),
            protection(method: NSURLAuthenticationMethodHTTPDigest),
            protection(method: NSURLAuthenticationMethodNTLM),
        ].map { try space($0) }
        defer { spaces.forEach { Vault.forgetHTTP($0) } }
        for (index, key) in spaces.enumerated() {
            XCTAssertTrue(saveHTTP(HTTPAuthCredential(user: "ada", password: "fixture-\(index)"), for: key))
        }
        for (index, key) in spaces.enumerated() {
            XCTAssertEqual(Vault.httpCredential(for: key)?.password, "fixture-\(index)")
        }
        XCTAssertTrue(Vault.kept(for: "auth.example").isEmpty)
    }

    func testLegacyFormItemsStayReadableAndSeparateFromHTTP() throws {
        let key = try space(protection("legacy-auth.example"))
        let identity: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: key.host,
            kSecAttrAccount as String: "legacy",
            kSecAttrLabel as String: Store.world.map { "Search (\($0))" } ?? "Search",
        ]
        defer {
            SecItemDelete(identity as CFDictionary)
            Vault.forgetHTTP(key)
        }
        var fresh = identity
        fresh[kSecValueData as String] = Data("legacy-fixture".utf8)
        XCTAssertEqual(SecItemAdd(fresh as CFDictionary, nil), errSecSuccess)
        XCTAssertTrue(saveHTTP(HTTPAuthCredential(user: "legacy", password: "http-fixture"), for: key))
        let legacy = try XCTUnwrap(Vault.kept(for: key.host).first)
        XCTAssertEqual(Vault.secret(of: legacy), "legacy-fixture")
        XCTAssertTrue(Vault.save(host: key.host, user: "legacy", password: "updated-legacy"))
        XCTAssertEqual(Vault.secret(of: try XCTUnwrap(Vault.kept(for: key.host).first)), "updated-legacy")
        XCTAssertEqual(Vault.httpCredential(for: key)?.password, "http-fixture")
        XCTAssertTrue(Vault.forget(host: key.host, user: "legacy"))
        XCTAssertEqual(Vault.httpCredential(for: key)?.password, "http-fixture")
    }

    func testHTTPPrefillUsesVaultProtectionWithFormFillingDisabled() async throws {
        let credential = HTTPAuthCredential(user: "ada", password: "fixture-password")
        let authorization = "Basic " + Data("\(credential.user):\(credential.password)".utf8).base64EncodedString()
        let server = try LocalPageServer(["/": .init(
            type: "text/html",
            body: "<title>Authenticated</title>",
            authorization: authorization
        )])
        defer { server.stop() }
        let key = try space(protection("127.0.0.1", port: Int(server.port), scheme: "http", realm: "Test sign-in"))
        defer { Vault.forgetHTTP(key) }
        XCTAssertTrue(saveHTTP(credential, for: key))
        let prefs = Shared.prefs
        let fills = prefs.fillsPasswords, proves = prefs.asksBeforeFilling, answer = Ask.testing
        defer {
            prefs.fillsPasswords = fills
            prefs.asksBeforeFilling = proves
            Ask.testing = answer
            Vault.FillProof.forget()
            HTTPAuthPrompt.answerInTest = nil
        }
        prefs.fillsPasswords = false
        prefs.asksBeforeFilling = true
        Ask.testing = false
        Vault.FillProof.forget()
        let asked = Vault.FillProof.asked
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        var prompts = 0
        var expectFilled = false
        var signIn = false
        HTTPAuthPrompt.answerInTest = { prompt, finish in
            prompts += 1
            if expectFilled {
                XCTAssertTrue(
                    prompt.credential == credential,
                    "HTTP Remember must fill both inputs even with form filling off"
                )
            } else {
                XCTAssertTrue(prompt.password.stringValue.isEmpty, "Filling must wait for vault approval")
            }
            XCTAssertEqual(prompt.remember.state, .on)
            finish(signIn ? .alertFirstButtonReturn : .cancel)
        }
        let denied = page(in: browser, store: .default())
        denied.load(URLRequest(url: server.url("/")))
        try await wait { prompts == 1 }
        XCTAssertEqual(Vault.FillProof.asked, asked + 1)
        Ask.testing = true
        expectFilled = true
        signIn = true
        let allowed = page(in: browser)
        allowed.load(URLRequest(url: server.url("/")))
        try await wait { allowed.title == "Authenticated" && !allowed.isLoading }
        XCTAssertEqual(prompts, 2)
        XCTAssertEqual(Vault.FillProof.asked, asked + 2)
        signIn = false
        let grace = page(in: browser)
        grace.load(URLRequest(url: server.url("/")))
        try await wait { prompts == 3 }
        XCTAssertEqual(Vault.FillProof.asked, asked + 2)
    }

    func testRememberedHTTPPasswordCanBeUpdated() throws {
        let key = try space()
        let credential = HTTPAuthCredential(user: "ada", password: "old")
        defer { Vault.forgetHTTP(key) }
        XCTAssertTrue(saveHTTP(credential, for: key))
        XCTAssertEqual(Vault.httpCredential(for: key), credential)
        let replacement = HTTPAuthCredential(user: "ada", password: "new")
        XCTAssertTrue(HTTPAuthentication.submit(replacement, for: key, remember: true))
        XCTAssertEqual(Vault.httpCredential(for: key), replacement)
    }

    func testMostRecentlyRememberedHTTPAccountIsSelected() throws {
        let key = try space()
        defer { Vault.forgetHTTP(key) }
        XCTAssertTrue(Vault.save(
            host: key.host,
            user: "ada",
            password: "first-fixture",
            used: Date(timeIntervalSince1970: 100),
            http: key
        ))
        XCTAssertTrue(Vault.save(
            host: key.host,
            user: "grace",
            password: "latest-fixture",
            used: Date(timeIntervalSince1970: 200),
            http: key
        ))
        XCTAssertEqual(Vault.httpCredential(for: key)?.user, "grace")
        XCTAssertTrue(Vault.forget(try XCTUnwrap(Vault.kept(forHTTP: key).first)))
        XCTAssertEqual(Vault.httpCredential(for: key)?.user, "ada")
    }

    func testUncheckingRememberForgetsAndOnlyUsesTheSession() throws {
        let key = try space()
        let credential = HTTPAuthCredential(user: "", password: "token")
        defer { Vault.forgetHTTP(key) }
        XCTAssertTrue(HTTPAuthentication.submit(HTTPAuthCredential(user: "", password: ""), for: key, remember: true))
        XCTAssertNil(Vault.httpCredential(for: key), "An empty password is never kept, as for web forms")
        XCTAssertTrue(HTTPAuthentication.submit(credential, for: key, remember: true))
        XCTAssertEqual(Vault.httpCredential(for: key), credential)
        XCTAssertTrue(HTTPAuthentication.submit(credential, for: key, remember: false))
        XCTAssertNil(Vault.httpCredential(for: key))
        XCTAssertEqual(credential.credential.persistence, .forSession)
    }

    func testUncheckingRememberAfterChangingTheNameForgetsTheRememberedSignIn() throws {
        let key = try space()
        defer { Vault.forgetHTTP(key) }
        XCTAssertTrue(HTTPAuthentication.submit(
            HTTPAuthCredential(user: "ada", password: "fixture-password"),
            for: key,
            remember: true
        ))
        let typed = HTTPAuthCredential(user: "grace", password: "other-fixture")
        XCTAssertTrue(HTTPAuthentication.submit(typed, for: key, remember: false, remembered: "ada"))
        XCTAssertTrue(Vault.kept(forHTTP: key).isEmpty)
    }

    func testPromptHasExplicitRememberAndSingleLineFields() throws {
        let prompt = HTTPAuthPrompt(space: protection(port: 8443), failures: 1, canRemember: true)
        XCTAssertTrue(prompt.remember.isEnabled)
        XCTAssertEqual(prompt.remember.state, .off)
        XCTAssertTrue(prompt.alert.messageText.contains(":8443"))
        XCTAssertTrue(prompt.alert.informativeText.contains("wasn't accepted"))
        XCTAssertFalse(HTTPAuthPrompt(space: protection(), failures: 0, canRemember: false).remember.isEnabled)
        prompt.alert.layout()
        let window = prompt.alert.window
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let pasted = String(repeating: "long-password-", count: 320)
        board.setString(pasted, forType: .string)
        for field in [prompt.name, prompt.password] {
            window.makeFirstResponder(field)
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            XCTAssertTrue(editor.readSelection(from: board))
            let layout = try XCTUnwrap(editor.layoutManager)
            layout.ensureLayout(for: try XCTUnwrap(editor.textContainer))
            var lines = 0
            layout.enumerateLineFragments(forGlyphRange: NSRange(
                location: 0,
                length: layout.numberOfGlyphs
            )) { _, _, _, _, _ in lines += 1 }
            XCTAssertEqual(lines, 1)
            editor.moveToBeginningOfDocument(nil)
            editor.moveDown(nil)
            XCTAssertEqual(editor.selectedRange().location, pasted.utf16.count)
            editor.moveUp(nil)
            XCTAssertEqual(editor.selectedRange().location, 0)
            window.makeFirstResponder(nil)
            XCTAssertEqual(field.stringValue, pasted)
        }
        XCTAssertEqual(prompt.credential.password, pasted)
    }

    func testWebKitUsesPrefilledCredentialsOnlyAfterSignIn() async throws {
        let prefs = Shared.prefs
        let saves = prefs.savesPasswords, fills = prefs.fillsPasswords
        prefs.savesPasswords = false
        prefs.fillsPasswords = false
        defer {
            prefs.savesPasswords = saves
            prefs.fillsPasswords = fills
            HTTPAuthPrompt.answerInTest = nil
        }
        let credential = HTTPAuthCredential(user: "ada", password: "fixture-password")
        let wrongCredential = HTTPAuthCredential(user: "ada", password: "wrong")
        let authorization = "Basic " + Data("\(credential.user):\(credential.password)".utf8).base64EncodedString()
        let server = try LocalPageServer([
            "/": .init(type: "text/html", body: "<title>Authenticated</title>", authorization: authorization),
            "/wrong": .init(
                type: "text/html",
                body: "<title>Authenticated</title>",
                authorization: authorization,
                realm: "Rejected sign-in"
            ),
        ])
        defer { server.stop() }
        let key = try space(protection("127.0.0.1", port: Int(server.port), scheme: "http", realm: "Test sign-in"))
        defer { Vault.forgetHTTP(key) }
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let web = page(in: browser)
        var prompts = 0
        HTTPAuthPrompt.answerInTest = { prompt, finish in
            prompts += 1
            XCTAssertTrue(prompt.credential == credential)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                XCTAssertNotEqual(web.title, "Authenticated", "A challenge must wait for Sign In")
                finish(.alertFirstButtonReturn)
            }
        }
        XCTAssertTrue(saveHTTP(credential, for: key))
        web.load(URLRequest(url: server.url("/")))
        try await wait { web.title == "Authenticated" && !web.isLoading }
        XCTAssertEqual(prompts, 1)
        XCTAssertEqual(Vault.httpCredential(for: key), credential)

        let wrongKey = try space(protection(
            "127.0.0.1",
            port: Int(server.port),
            scheme: "http",
            realm: "Rejected sign-in"
        ))
        defer { Vault.forgetHTTP(wrongKey) }
        XCTAssertTrue(saveHTTP(wrongCredential, for: wrongKey))
        let wrong = page(in: browser)
        var rejectedPrompts = 0
        HTTPAuthPrompt.answerInTest = { prompt, finish in
            rejectedPrompts += 1
            XCTAssertTrue(prompt.credential == wrongCredential)
            finish(rejectedPrompts == 1 ? .alertFirstButtonReturn : .cancel)
        }
        wrong.load(URLRequest(url: server.url("/wrong")))
        try await wait { rejectedPrompts == 2 && !wrong.isLoading }
        XCTAssertEqual(Vault.httpCredential(for: wrongKey), wrongCredential)
        XCTAssertEqual(Vault.httpCredential(for: key), credential)
        XCTAssertNotEqual(wrong.title, "Authenticated")
    }

    func testPrivateAndAgentTabsDoNotFillSavedCredentials() async throws {
        let credential = HTTPAuthCredential(user: "ada", password: "fixture-password")
        let authorization = "Basic " + Data("\(credential.user):\(credential.password)".utf8).base64EncodedString()
        let server = try LocalPageServer(["/": .init(
            type: "text/html",
            body: "<title>Authenticated</title>",
            authorization: authorization
        )])
        defer { server.stop() }
        let protection = protection("127.0.0.1", port: Int(server.port), scheme: "http", realm: "Test sign-in")
        let privateKey = try space(protection)
        defer { Vault.forgetHTTP(privateKey) }
        XCTAssertTrue(saveHTTP(credential, for: privateKey))
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = browser
        var before = Dialogs.askedInTest.count
        web.load(URLRequest(url: server.url("/")))
        try await wait { Dialogs.askedInTest.count > before }
        XCTAssertNotEqual(web.title, "Authenticated")
        XCTAssertEqual(Vault.httpCredential(for: privateKey), credential)

        let tab = browser.open(URL(string: "about:blank")!, foreground: true)
        tab.agent = true
        tab.web.stopLoading()
        XCTAssertTrue(browser.anyTab(for: tab.web)?.agent == true)
        let agentKey = try space(protection)
        defer { Vault.forgetHTTP(agentKey) }
        XCTAssertTrue(saveHTTP(credential, for: agentKey))
        before = Dialogs.askedInTest.count
        tab.web.load(URLRequest(url: server.url("/")))
        try await wait { Dialogs.askedInTest.count > before }
        XCTAssertNotEqual(tab.web.title, "Authenticated")
        XCTAssertEqual(Vault.httpCredential(for: agentKey), credential)
    }

    func testPageInNoTabNeitherSavesNorFills() async throws {
        let credential = HTTPAuthCredential(user: "ada", password: "fixture-password")
        let authorization = "Basic " + Data("\(credential.user):\(credential.password)".utf8).base64EncodedString()
        let server = try LocalPageServer(["/": .init(
            type: "text/html",
            body: "<title>Authenticated</title>",
            authorization: authorization
        )])
        defer { server.stop() }
        let key = try space(protection("127.0.0.1", port: Int(server.port), scheme: "http", realm: "Test sign-in"))
        defer { Vault.forgetHTTP(key) }
        XCTAssertTrue(saveHTTP(credential, for: key))
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: UUID())
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = browser
        XCTAssertNil(browser.popupTab(for: web))
        var prompts = 0
        HTTPAuthPrompt.answerInTest = { prompt, finish in
            prompts += 1
            XCTAssertFalse(prompt.remember.isEnabled)
            XCTAssertEqual(prompt.remember.state, .off)
            XCTAssertTrue(prompt.password.stringValue.isEmpty)
            finish(.cancel)
        }
        defer { HTTPAuthPrompt.answerInTest = nil }
        web.load(URLRequest(url: server.url("/")))
        try await wait { prompts == 1 && !web.isLoading }
        XCTAssertNotEqual(web.title, "Authenticated")
        XCTAssertEqual(Vault.httpCredential(for: key), credential)
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(15)
        while !condition(), Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(condition(), "WebKit did not reach the expected authentication state")
    }

    func testRememberedHTTPPromptAfterLogoutWithFormPasswordsOff() async throws {
        let credential = HTTPAuthCredential(user: "ada", password: "fixture-password")
        let authorization = "Basic " + Data("\(credential.user):\(credential.password)".utf8).base64EncodedString()
        let server = try LocalPageServer([
            "/protected": .init(
                status: "302 Found",
                type: "text/html",
                body: "",
                authorization: authorization,
                headers: ["Location": "/correct"]
            ),
            "/correct": .init(type: "text/html", body: "<title>Authenticated</title>"),
            "/reset": .init(
                status: "401 Unauthorized",
                type: "text/html",
                body: "Reset requested",
                headers: ["WWW-Authenticate": "Basic realm=\"Test sign-in\""]
            ),
        ])
        defer { server.stop() }
        let url = server.url("/protected")
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let web = page(in: browser)
        var rememberedSpace: HTTPAuthSpace?
        var prompts = 0
        var stage = "first"
        var resetFilled = false
        var signedInWithoutTyping = false
        HTTPAuthPrompt.answerInTest = { prompt, finish in
            prompts += 1
            if stage == "first" {
                prompt.name.stringValue = credential.user
                prompt.password.stringValue = credential.password
                prompt.remember.state = .on
                finish(.alertFirstButtonReturn)
            } else {
                XCTAssertEqual(prompt.remember.state, .on)
                XCTAssertTrue(
                    prompt.credential == credential,
                    "The prompt must contain both saved fields with form saving and filling off"
                )
                if stage == "reset" {
                    resetFilled = prompt.credential == credential
                    finish(.cancel)
                } else {
                    signedInWithoutTyping = prompt.credential == credential
                    finish(.alertFirstButtonReturn)
                }
            }
        }
        defer {
            HTTPAuthPrompt.answerInTest = nil
            if let rememberedSpace {
                Vault.forgetHTTP(rememberedSpace)
            }
        }
        let savesPasswords = Shared.prefs.savesPasswords
        let fillsPasswords = Shared.prefs.fillsPasswords
        Shared.prefs.savesPasswords = false
        Shared.prefs.fillsPasswords = false
        defer {
            Shared.prefs.savesPasswords = savesPasswords
            Shared.prefs.fillsPasswords = fillsPasswords
        }
        web.load(URLRequest(url: url))
        try await wait { web.url?.path == "/correct" && !web.isLoading }
        let key = try space(protection(url.host()!, port: url.port ?? 80, scheme: url.scheme!, realm: "Test sign-in"))
        rememberedSpace = key
        XCTAssertEqual(prompts, 1)
        XCTAssertTrue(
            Vault.httpCredential(for: key) == credential,
            "The Remember checkbox did not persist the first sign-in"
        )
        XCTAssertTrue(Vault.httpCredential(for: key) == credential, "A fresh session could not fill the saved password")
        let reset = server.url("/reset")
        stage = "reset"
        web.load(URLRequest(url: reset))
        try await wait { prompts > 1 && !web.isLoading }
        XCTAssertTrue(resetFilled, "The Reset prompt did not fill the saved username and password")
        XCTAssertTrue(
            Vault.httpCredential(for: key) == credential,
            "Resetting the HTTP session deleted the remembered password"
        )
        let promptsAfterReset = prompts
        stage = "again"
        web.load(URLRequest(url: url))
        try await Task.sleep(nanoseconds: 20_000_000)
        try await wait { web.url?.path == "/correct" && !web.isLoading }
        XCTAssertEqual(prompts, promptsAfterReset + 1, "The next challenge must show a prefilled Sign In prompt")
        XCTAssertTrue(signedInWithoutTyping, "Sign In must work using the filled values without retyping")
    }
}
