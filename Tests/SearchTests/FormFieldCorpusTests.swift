import AppKit
import Foundation
import SwiftUI
import WebKit
import XCTest
@testable import Search

/// Which boxes saved accounts are offered in (#631), on real-world forms kept
/// in Tests/FieldFixtures: Forms.script's judge, run in Search's own world as
/// a tab runs it, on each fixture at the address it was taken from. No
/// keychain, no window.
@MainActor
final class FormFieldCorpusTests: XCTestCase {
    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("FieldFixtures")

    private struct Fixture {
        let file: String
        let url: URL
        let expect: String
        let name: Bool?
        /// Offered verification codes: false unless its first line says so.
        let code: Bool
        let html: String
    }

    private var holding: [NSObject] = []
    /// What the page last loaded has told the browser.
    private var listening: Quiet?

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        holding = []
        try await super.tearDown()
    }

    func testEveryFixtureIsOfferedWhatItShouldBe() async throws {
        let all = try Self.corpus()
        XCTAssertGreaterThanOrEqual(all.count, 13, "the corpus is there")
        for fixture in all {
            let answer = try await judge(fixture)
            let verdict = answer?["verdict"] as? [String: Any]
            XCTAssertEqual(answer?["code"] as? Bool, fixture.code, "\(fixture.file): offered codes?")
            let focus = listening?.heard.last { $0["kind"] as? String == "focus" }
            XCTAssertEqual(focus?["codeFieldID"] is String, fixture.code, "\(fixture.file): Messages picker eligible?")
            let got = verdict == nil ? "none" : (verdict?["wide"] as? Bool == true ? "wide" : "exact")
            XCTAssertEqual(got, fixture.expect, "\(fixture.file): offered \(got), expected \(fixture.expect)")
            if let name = fixture.name, verdict != nil {
                XCTAssertEqual(verdict?["name"] as? Bool, name, "\(fixture.file): a pick puts in the name alone?")
            }
        }
    }

    func testTheCorpusCoversCodeBoxesAndWhatOnlyLooksLikeThem() throws {
        let all = try Self.corpus()
        let files = Set(all.map(\.file))
        for needed in ["code-keycloak", "code-github", "code-google", "code-microsoft", "code-aws", "code-cells",
                       "code-french", "code-plain-signin", "notcode-promo", "notcode-postal", "notcode-recovery",
                       "notcode-card", "notcode-dial", "notcode-product", "notcode-footprint", "notcode-passkey-row",
                       // Idea 1346: a Catalan SSO's code box, other languages, a bare box after a password.
                       "code-catalan-sso", "code-catalan-caption", "code-spanish", "code-german", "code-italian",
                       "code-portuguese", "code-dutch", "code-bare-numeric-sso", "notcode-catalan-postal",
                       "notcode-gutschein", "notcode-spanish-promo", "notcode-bare-numeric",
                       // adAS SSO's own #input2factor box, its caption a long sentence.
                       "code-adas-2factor",
                       // A page that sets a second factor up: its settings aren't code boxes.
                       "notcode-totp-setup"] {
            XCTAssertTrue(files.contains(needed), "\(needed).html is in the corpus")
        }
        for fixture in all where fixture.file.hasPrefix("code-") { XCTAssertTrue(fixture.code, fixture.file) }
        for fixture in all where fixture.file.hasPrefix("notcode-") { XCTAssertFalse(fixture.code, fixture.file) }
    }

    /// What the browser hears with the caret in a box: the box, and that it
    /// takes a code, whose list then hangs from it.
    func testTheCaretInACodeBoxSaysSo() async throws {
        func said(_ file: String) async throws -> [String: Any]? {
            let web = try await load(file)
            _ = try await call(web, """
            document.querySelector('[data-probe]').focus();
            document.dispatchEvent(new Event('focusin'));
            return true;
            """)
            _ = try await call(web, "return true;")
            return listening?.heard.last { $0["kind"] as? String == "focus" }
        }
        let code = try await said("code-keycloak")
        XCTAssertEqual(code?["code"] as? Bool, true)
        XCTAssertEqual(code?["passwords"] as? Bool, false, "no account goes in it")
        XCTAssertNotNil(code?["rect"] as? [String: Any])
        XCTAssertEqual(code?["wide"] as? Bool, true, "\"One-time code\" on an SSO's page: the site's other hosts' codes too")
        let sure = try await said("code-github")
        XCTAssertEqual(sure?["code"] as? Bool, true)
        XCTAssertEqual(sure?["wide"] as? Bool, true, "it says so: the site's other hosts' codes too")
        let row = try await said("code-cells")
        XCTAssertEqual(row?["code"] as? Bool, true)
        XCTAssertEqual(row?["wide"] as? Bool, false, "a row of boxes is a guess too")
        let signIn = try await said("urssaf-login")
        XCTAssertEqual(signIn?["code"] as? Bool, false)
        XCTAssertEqual(signIn?["passwords"] as? Bool, true)
        // Idea 1346: recognised from its Catalan label on an SSO's page: the
        // site's other hosts' codes too (adas.udg.edu's box, udg.edu's code).
        let catalan = try await said("code-catalan-sso")
        XCTAssertEqual(catalan?["code"] as? Bool, true)
        XCTAssertEqual(catalan?["wide"] as? Bool, true, "its words, on a sign-in's page")
        let bare = try await said("code-bare-numeric-sso")
        XCTAssertEqual(bare?["code"] as? Bool, true)
        XCTAssertEqual(bare?["wide"] as? Bool, false, "a bare box stays a guess")
        // adAS SSO's box says it is a second factor's by its own id, on a
        // page whose address and "Acceptar" don't look like a sign-in's.
        let adas = try await said("code-adas-2factor")
        XCTAssertEqual(adas?["code"] as? Bool, true)
        XCTAssertEqual(adas?["wide"] as? Bool, true, "a second factor's box: codes kept above this host too")
        let french = try await said("code-french")
        XCTAssertEqual(french?["wide"] as? Bool, false, "words on a page that isn't a sign-in's: a guess")
        let promo = try await said("notcode-promo")
        XCTAssertEqual(promo?["code"] as? Bool, false)
        XCTAssertTrue(promo?["rect"] is NSNull, "nothing hangs from it")
        // A box marked for passkeys stays theirs: its list hangs from it.
        let passkey = try await said("notcode-passkey-row")
        XCTAssertEqual(passkey?["code"] as? Bool, false)
        XCTAssertEqual(passkey?["passwords"] as? Bool, false)
        XCTAssertNotNil(passkey?["rect"] as? [String: Any])
    }

    /// A page that sets a second factor up or changes it: its secret, the
    /// device's name, the method, the number texts go to and a token's label
    /// take no code, the box for the code it shows still does.
    func testASecondFactorsSettingsTakeNoCode() async throws {
        let web = try await load("notcode-totp-setup")
        let answer = try await call(web, """
        var out = {};
        ['secret', 'seckey', 'dev', 'sms', 'method-other', 'label', 'confirm'].forEach(function (id) {
          out[id] = window.__officeForms.coded(document.getElementById(id));
        });
        return out;
        """) as? [String: Any]
        for id in ["secret", "seckey", "dev", "sms", "method-other", "label"] {
            XCTAssertEqual(answer?[id] as? Bool, false, "\(id) takes no code")
        }
        XCTAssertEqual(answer?["confirm"] as? Bool, true, "the code the app shows still goes in")
    }

    /// A code goes in as a keystroke would put it: through the field's own
    /// setter, with the events a framework listens for.
    func testACodeGoesIntoItsBox() async throws {
        let web = try await load("code-github")
        let answer = try await call(web, """
        var el = document.querySelector('[data-probe]'), heard = 0;
        el.addEventListener('input', function () { heard++; });
        el.focus();
        var done = window.__officeForms.code('135790');
        return { done: done, value: el.value, heard: heard };
        """) as? [String: Any]
        XCTAssertEqual(answer?["done"] as? Bool, true)
        XCTAssertEqual(answer?["value"] as? String, "135790")
        XCTAssertEqual(answer?["heard"] as? Int, 1)
    }

    func testACodeGoesDigitByDigitAcrossARowOfBoxes() async throws {
        let web = try await load("code-cells")
        let answer = try await call(web, """
        var el = document.querySelector('[data-probe]');
        el.focus();
        var done = window.__officeForms.code('135790');
        var boxes = Array.prototype.map.call(document.querySelectorAll('input[maxlength="1"]'), function (b) { return b.value; });
        return { done: done, boxes: boxes.join('') };
        """) as? [String: Any]
        XCTAssertEqual(answer?["done"] as? Bool, true)
        XCTAssertEqual(answer?["boxes"] as? String, "135790")

        let wrong = try await call(web, """
        document.querySelectorAll('input[maxlength="1"]').forEach(function (b) { b.value = ''; });
        document.querySelector('[data-probe]').focus();
        var done = window.__officeForms.code('12345678');
        return { done: done, first: document.querySelector('[data-probe]').value };
        """) as? [String: Any]
        XCTAssertEqual(wrong?["done"] as? Bool, false, "a code that doesn't fit the row goes nowhere")
        XCTAssertEqual(wrong?["first"] as? String, "")
    }

    func testACodeGoesNowhereButABoxForOne() async throws {
        let web = try await load("notcode-promo")
        let answer = try await call(web, """
        var el = document.querySelector('[data-probe]');
        el.focus();
        var done = window.__officeForms.code('135790');
        return { done: done, value: el.value };
        """) as? [String: Any]
        XCTAssertEqual(answer?["done"] as? Bool, false)
        XCTAssertEqual(answer?["value"] as? String, "")
    }

    func testMessageCodeIsBoundToTheBoxThatOpenedThePicker() async throws {
        let web = try await load("code-github")
        _ = try await call(web, """
        document.querySelector('[data-probe]').focus();
        document.dispatchEvent(new Event('focusin'));
        return true;
        """)
        let field = try XCTUnwrap(listening?.heard.last { $0["kind"] as? String == "focus" }?["codeFieldID"] as? String)
        _ = try XCTUnwrap(UUID(uuidString: field))
        let filled = try await call(web, "return window.__officeForms.code('135790', '\(field)');")
        XCTAssertEqual(filled as? Bool, true)
        let stale = try await call(web, """
        const original = document.querySelector('[data-probe]');
        const replacement = original.cloneNode();
        replacement.value = '';
        original.replaceWith(replacement);
        replacement.focus();
        document.dispatchEvent(new Event('focusin'));
        return window.__officeForms.code('246810', '\(field)') || replacement.value !== '';
        """)
        XCTAssertEqual(stale as? Bool, false)
    }

    func testMessageCodeFieldMatrix() async throws {
        let web = try await load("code-github")
        let fixture = try String(contentsOf: Self.fixtures.appendingPathComponent("message-code-cases.js"), encoding: .utf8)
        let names = try await call(web, fixture + "\nreturn messageCodeCases.names;") as? [String]
        for name in try XCTUnwrap(names) {
            _ = try await call(web, "messageCodeCases.prepare('\(name)'); return true;")
            let field = try XCTUnwrap(listening?.heard.last { $0["kind"] as? String == "focus" }?["codeFieldID"] as? String, name)
            _ = try XCTUnwrap(UUID(uuidString: field))
            let passed = try await call(web, "return messageCodeCases.check('\(name)', '\(field)');")
            XCTAssertEqual(passed as? Bool, true, name)
        }
    }

    func testConfirmedSheetReturnsToTheOriginalWebKitField() async throws {
        let page = URL(string: "https://example.com/verify")!
        let fixture = Fixture(file: "sms-confirmation", url: page, expect: "none", name: nil, code: true, html: """
            <!doctype html><meta charset="utf-8"><title>Verify your sign-in</title>
            <style>
            body { margin: 22px 24px; font: 15px -apple-system, sans-serif; color: #202124 }
            small { color: #555; } h1 { font-size: 24px; margin: 6px 0 10px }
            label, input { display: block } label { font-weight: 600; margin-top: 18px }
            input { width: 250px; font: 20px ui-monospace, monospace; padding: 6px; margin: 5px 0 12px }
            button { font: inherit; padding: 4px 12px }
            </style>
            <small>example.com</small><h1>Verify your sign-in</h1>
            <form><label for="otp">Text message code</label>
            <input id="otp" autocomplete="one-time-code" inputmode="numeric" maxlength="6" data-probe>
            <button>Verify</button></form>
            """)
        let web = try await load(fixture)
        web.frame.size = CGSize(width: 420, height: 350)
        let window = NSWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = web
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        window.makeFirstResponder(web)
        _ = try await call(web, "document.querySelector('[data-probe]').focus(); return true;")
        let field = try XCTUnwrap(listening?.heard.last { $0["kind"] as? String == "focus" }?["codeFieldID"] as? String)
        _ = try XCTUnwrap(UUID(uuidString: field))
        let folder = ProcessInfo.processInfo.environment["SEARCH_ACCOUNT_SHOTS"].map { URL(fileURLWithPath: $0) }
        if let folder {
            let rect = try XCTUnwrap(listening?.heard.last { $0["codeFieldID"] as? String == field }?["rect"] as? [String: Double])
            let spot = CGRect(x: try XCTUnwrap(rect["x"]), y: try XCTUnwrap(rect["y"]),
                              width: try XCTUnwrap(rect["w"]), height: try XCTUnwrap(rect["h"]))
            try await captureCodeForm(web, in: folder, field: field, spot: spot)
        }
        let prompt = MessageCodePrompt(origin: try XCTUnwrap(Tab.origin(of: page)))
        let closed = expectation(description: "Sheet completion")
        var confirmed: String?
        prompt.present(in: window, stillCurrent: { true }, closed: { closed.fulfill() }, deliver: { confirmed = $0 })
        XCTAssertTrue(window.attachedSheet === prompt.alert.window)
        XCTAssertTrue(prompt.alert.window.makeFirstResponder(prompt.input))
        prompt.input.stringValue = "001234"
        prompt.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        let before = try await call(web, "return document.querySelector('[data-probe]').value;") as? String
        XCTAssertEqual(before, "")
        XCTAssertTrue(prompt.alert.buttons[0].isEnabled)
        if let folder {
            let content = try XCTUnwrap(prompt.alert.window.contentView)
            content.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: folder.appendingPathComponent("message-code-confirm.png"))
        }
        prompt.alert.buttons[0].performClick(nil)
        await fulfillment(of: [closed], timeout: 4)
        XCTAssertEqual(confirmed, "001234")
        let value = try XCTUnwrap(confirmed)
        let filled = try await call(web, """
            if (!window.__officeForms.code(code, fieldID)) return null;
            return document.querySelector('[data-probe]').value;
            """, arguments: ["code": value, "fieldID": field])
        XCTAssertEqual(filled as? String, confirmed)
        if let folder { try await captureCodeForm(web, in: folder) }
    }

    /// WebKit supplies the page pixels; use the production row, anchored to the
    /// DOM rect reported by the form relay. No delivered-code suggestion is simulated.
    private func captureCodeForm(_ web: WKWebView, in folder: URL, field: String? = nil, spot: CGRect = .zero) async throws {
        TestWorld.enter()
        let image = try await web.takeSnapshot(configuration: nil)
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let popover = Browser.Suggesting(tab: UUID(), spot: spot, logins: [], host: "example.com",
                                        clear: false, messageCodeField: field)
        let view = ZStack(alignment: .topLeading) {
            Image(nsImage: image).resizable()
            if field != nil { FromTopLeft(content: AccountList(browser: browser, asked: popover)) }
        }.frame(width: web.bounds.width, height: web.bounds.height)
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .aqua)
        host.frame = web.bounds
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: folder.appendingPathComponent(field == nil ? "message-code-filled.png" : "message-code-choice.png"))
    }

    func testTabChecksTheFullAddressAtMessageCodeDelivery() async throws {
        TestWorld.enter()
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        browser.newTab()
        let tab = try XCTUnwrap(browser.tabs.last)
        let page = URL(string: "https://example.test/verify")!
        tab.web.frame = CGRect(x: 0, y: 0, width: 600, height: 400)
        tab.web.loadHTMLString("<input autocomplete='one-time-code'>", baseURL: page)
        for _ in 0..<500 {
            if (try? await call(tab.web, "return !!window.__officeForms && !!document.querySelector('input');")) as? Bool == true { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        _ = try await call(tab.web, "document.querySelector('input').focus(); return true;")
        let field = try XCTUnwrap(tab.codeFieldID)
        func pick(on url: URL) async -> Bool {
            await withCheckedContinuation { completion in
                tab.fillCode("001234", onlyOn: url, fieldID: field) { completion.resume(returning: $0) }
            }
        }
        _ = try await call(tab.web, "history.replaceState(null, '', '?new'); return true;")
        let stale = await pick(on: page)
        XCTAssertFalse(stale)
        let untouched = try await call(tab.web, "return document.activeElement.value;")
        XCTAssertEqual(untouched as? String, "")
        let current = await pick(on: URL(string: "https://example.test/verify?new")!)
        XCTAssertTrue(current)
        let filled = try await call(tab.web, "return document.activeElement.value;")
        XCTAssertEqual(filled as? String, "001234")
    }

    /// The fixtures the brief names are all there, so the corpus can't
    /// quietly shrink.
    func testTheCorpusCoversTheNamedSites() throws {
        let files = Set(try Self.corpus().map(\.file))
        for needed in ["gcloud-new-project", "github-new-repo", "notion-page-title", "slack-message",
                       "gmail-compose-to", "amazon-search", "urssaf-login", "google-identifier",
                       "impots-identifier", "norma-password-only", "okta-username", "newsletter-signup",
                       "checkout-email"] {
            XCTAssertTrue(files.contains(needed), "\(needed).html is in the corpus")
        }
    }

    /// The scope: a real sign-in box gets the site's accounts, its other
    /// hosts' too; a box that only might be one, this host's alone. Gmail's
    /// account, kept for accounts.google.com, never reaches a box on
    /// console.cloud.google.com that isn't clearly a sign-in's.
    func testOnlyARealSignInReachesTheSitesOtherHosts() {
        let console = "console.cloud.google.com"
        XCTAssertTrue(Vault.belongs("accounts.google.com", to: console, wide: true))
        XCTAssertFalse(Vault.belongs("accounts.google.com", to: console, wide: false))
        XCTAssertTrue(Vault.belongs(console, to: console, wide: false))
        XCTAssertFalse(Vault.belongs("google.co.uk", to: console, wide: true), "another site is never offered")
        XCTAssertTrue(ApplePasswords.belongs(["https://accounts.google.com"], to: console, wide: true))
        XCTAssertFalse(ApplePasswords.belongs(["https://accounts.google.com"], to: console, wide: false))
        XCTAssertTrue(ApplePasswords.belongs(["https://www.console.cloud.google.com/"], to: console, wide: false))
    }

    // MARK: -

    private static func corpus() throws -> [Fixture] {
        let names = try FileManager.default.contentsOfDirectory(atPath: fixtures.path)
            .filter { $0.hasSuffix(".html") }.sorted()
        return try names.map { name in
            let html = try String(contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8)
            let head = html.prefix(while: { $0 != "\n" })
            func field(_ key: String) -> String? {
                guard let range = head.range(of: key + ": ") else { return nil }
                return head[range.upperBound...].split(separator: " ").first.map(String.init)
            }
            guard let address = field("url"), let url = URL(string: address), let expect = field("expect") else {
                throw NSError(domain: "fixture", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name): no url/expect line"])
            }
            return Fixture(file: String(name.dropLast(5)), url: url, expect: expect,
                           name: field("name").map { $0 == "true" }, code: field("code") == "true", html: html)
        }
    }

    private func load(_ file: String) async throws -> WKWebView {
        let fixture = try XCTUnwrap(try Self.corpus().first { $0.file == file })
        return try await load(fixture)
    }

    private func load(_ fixture: Fixture) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let quiet = Quiet()
        listening = quiet
        configuration.userContentController.add(quiet, contentWorld: Web.world, name: FormRelay.name)
        configuration.userContentController.addUserScript(
            WKUserScript(source: FormRelay.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Web.world))
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 900), configuration: configuration)
        let loaded = Loaded()
        holding += [loaded, quiet, web]
        web.navigationDelegate = loaded
        // Nothing leaves the Mac: the fixture's address is only its base, and
        // every load but the fixture itself is refused.
        web.loadHTMLString(fixture.html, baseURL: fixture.url)
        try await loaded.wait()
        return web
    }

    private func judge(_ fixture: Fixture) async throws -> [String: Any]? {
        let web = try await load(fixture)
        let answer = try await call(web, """
        var el = document.querySelector('[data-probe]');
        if (!el) return 'missing';
        try { el.focus(); } catch (e) {}
        document.dispatchEvent(new Event('focusin'));
        if (!window.__officeForms) return 'no script';
        return { verdict: window.__officeForms.verdict(el), code: window.__officeForms.coded(el) };
        """)
        if let text = answer as? String { XCTFail("\(fixture.file): \(text)") }
        return answer as? [String: Any]
    }

    private func call(_ web: WKWebView, _ body: String, arguments: [String: Any] = [:]) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            web.callAsyncJavaScript(body, arguments: arguments, in: nil, in: Web.world) { (result: Result<Any, Error>) in
                continuation.resume(with: result.map { $0 is NSNull ? nil : $0 })
            }
        }
    }

    private final class Quiet: NSObject, WKScriptMessageHandler {
        private(set) var heard: [[String: Any]] = []

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: Any] { heard.append(body) }
        }
    }

    private final class Loaded: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Void, Error>?
        private var done = false

        func wait() async throws {
            if done { return }
            try await withCheckedThrowingContinuation { self.continuation = $0 }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.request.url?.scheme == "about" || !done ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            done = true
            continuation?.resume()
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            done = true
            continuation?.resume(throwing: error)
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            done = true
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}
