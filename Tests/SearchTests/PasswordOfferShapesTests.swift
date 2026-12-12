import AppKit
import Foundation
import WebKit
import XCTest
@testable import Search

/// When a sign-in that went out is offered a place in the keychain: Forms.script
/// run in Search's own world as a tab runs it, on small pages shaped like the
/// sign-ins that never offered — the form swapped for a spinner by the page's
/// own click, the password sent with its "show password" eye on — and with
/// accents, tréma and the rest in the password, which has to come back exactly
/// as it was typed, code unit for code unit. Typing is the page's own
/// `input` event, as a keystroke sends it. No keychain, no window, no network.
@MainActor
final class PasswordOfferShapesTests: XCTestCase {
    private var holding: [NSObject] = []
    private var listening: Heard?

    override func setUp() async throws {
        try await super.setUp()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    override func tearDown() async throws {
        holding = []
        try await super.tearDown()
    }

    private static let signIn = """
        <!doctype html><meta charset=utf-8><title>sign in</title>
        <div id=box>
          <input id=user type=email autocomplete=username placeholder="Email">
          <input id=pass type=password autocomplete=current-password placeholder="Password">
          <button id=go type=button>Se connecter</button>
        </div>
        <script>
          function typeInto(id, text) {
            var el = document.getElementById(id);
            el.focus();
            el.value = text;
            el.dispatchEvent(new InputEvent('input', { bubbles: true, data: text, inputType: 'insertText' }));
          }
        </script>
        """

    // MARK: - the sign-ins that never offered

    func testASignInStillOnThePageAsItsButtonIsPressedIsOffered() async throws {
        let web = try await load(Self.signIn)
        try await page(web, "typeInto('user', 'ana@example.com'); typeInto('pass', 'hunter22'); document.getElementById('go').click();")
        let sent = try await submitted()
        XCTAssertEqual(sent?["user"] as? String, "ana@example.com")
        XCTAssertEqual(sent?["password"] as? String, "hunter22")
    }

    /// The page's own click handler swaps the form for a spinner before the
    /// offer looks (a sign-in built in the page, no form, as React draws it).
    func testASignInTheButtonsOwnClickTakesAwayIsStillOffered() async throws {
        let web = try await load(Self.signIn + """
            <script>
              document.getElementById('go').addEventListener('click', function () {
                document.getElementById('box').innerHTML = '<p>Connexion…</p>';
              });
            </script>
            """)
        try await page(web, "typeInto('user', 'ana@example.com'); typeInto('pass', 'hunter22'); document.getElementById('go').click();")
        let sent = try await submitted()
        XCTAssertEqual(sent?["user"] as? String, "ana@example.com")
        XCTAssertEqual(sent?["password"] as? String, "hunter22")
    }

    /// The same, hidden rather than removed.
    func testASignInTheButtonsOwnClickHidesIsStillOffered() async throws {
        let web = try await load(Self.signIn + """
            <script>
              document.getElementById('go').addEventListener('click', function () {
                document.getElementById('box').style.display = 'none';
              });
            </script>
            """)
        try await page(web, "typeInto('user', 'ana@example.com'); typeInto('pass', 'hunter22'); document.getElementById('go').click();")
        let sent = try await submitted()
        XCTAssertEqual(sent?["password"] as? String, "hunter22")
    }

    /// The eye turned on: the same box, type="text", as it goes out.
    func testASignInSentWithItsPasswordShowingIsOffered() async throws {
        let web = try await load(Self.signIn)
        try await page(web, """
            typeInto('user', 'ana@example.com'); typeInto('pass', 'hunter22');
            document.getElementById('pass').type = 'text';
            document.getElementById('go').click();
            """)
        let sent = try await submitted()
        XCTAssertEqual(sent?["user"] as? String, "ana@example.com")
        XCTAssertEqual(sent?["password"] as? String, "hunter22")
        // …and never taken for a first step's name.
        XCTAssertFalse(listening?.heard.contains { $0["kind"] as? String == "name" } ?? true, "\(listening?.heard ?? [])")
    }

    /// The eye turned on by swapping in a new text box with the same value.
    func testASignInWhosePasswordBoxWasSwappedForATextBoxIsOffered() async throws {
        let web = try await load(Self.signIn)
        try await page(web, """
            typeInto('user', 'ana@example.com'); typeInto('pass', 'hunter22');
            var old = document.getElementById('pass'), shown = document.createElement('input');
            shown.type = 'text'; shown.value = old.value; shown.id = 'pass';
            old.replaceWith(shown);
            """)
        // The swap watch is a MutationObserver: its turn comes first.
        try await Task.sleep(nanoseconds: 50_000_000)
        try await page(web, "document.getElementById('go').click();")
        let sent = try await submitted()
        XCTAssertEqual(sent?["password"] as? String, "hunter22")
    }

    /// Refused in place with the password showing: the sign-in is still
    /// there, so nothing is offered once it settles.
    func testASignInStillShowingItsPasswordIsStillASignIn() async throws {
        let web = try await load(Self.signIn)
        try await page(web, "typeInto('pass', 'hunter22'); document.getElementById('pass').type = 'text';")
        let still = try await search(web, "return window.__officeForms.hasPassword();") as? Bool
        XCTAssertEqual(still, true)
        try await page(web, "document.getElementById('box').remove();")
        let gone = try await search(web, "return window.__officeForms.hasPassword();") as? Bool
        XCTAssertEqual(gone, false)
    }

    func testASignUpWithItsPasswordTwiceIsOfferedUnderItsEmail() async throws {
        let web = try await load("""
            <!doctype html><meta charset=utf-8>
            <form id=f onsubmit="return false">
              <input id=user type=email autocomplete=email>
              <input id=pass type=password autocomplete=new-password>
              <input id=again type=password autocomplete=new-password>
              <button id=go>Créer mon compte</button>
            </form>
            <script>
              function typeInto(id, text) {
                var el = document.getElementById(id); el.focus(); el.value = text;
                el.dispatchEvent(new InputEvent('input', { bubbles: true, data: text, inputType: 'insertText' }));
              }
            </script>
            """)
        try await page(web, "typeInto('user', 'ana@example.com'); typeInto('pass', 'Neu-Pässwört1'); typeInto('again', 'Neu-Pässwört1'); document.getElementById('go').click();")
        let sent = try await submitted()
        XCTAssertEqual(sent?["user"] as? String, "ana@example.com")
        XCTAssertEqual(sent?["password"] as? String, "Neu-Pässwört1")
    }

    // MARK: - what still never offers

    /// A password the page put there itself, never typed: no offer, whatever
    /// button is pressed near it, and nothing read early for it either.
    func testAPasswordThePageFilledByItselfIsNeverOffered() async throws {
        let web = try await load(Self.signIn + """
            <script>
              document.getElementById('pass').value = 'sk_live_dashboard';
              document.getElementById('go').addEventListener('click', function () {
                document.getElementById('box').innerHTML = '';
              });
            </script>
            """)
        try await page(web, "document.getElementById('go').click();")
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertFalse(listening?.heard.contains { $0["kind"] as? String == "submit" } ?? true, "\(listening?.heard ?? [])")
    }

    /// A hidden password box the page's script "types" into after you did
    /// never takes the place of the one you typed in, there to see.
    func testAHiddenBoxThePageTypedIntoLastIsNotOfferedOverTheOneShown() async throws {
        let web = try await load(Self.signIn + """
            <input id=trap type=password style="position:absolute;left:-9999px">
            """)
        try await page(web, """
            typeInto('user', 'ana@example.com'); typeInto('pass', 'hunter22');
            var trap = document.getElementById('trap');
            trap.value = 'planted';
            trap.dispatchEvent(new InputEvent('input', { bubbles: true }));
            document.getElementById('go').click();
            """)
        let sent = try await submitted()
        XCTAssertEqual(sent?["password"] as? String, "hunter22")
    }

    /// A click long after the sign-in went away offers nothing from it.
    func testAnOldReadingIsNotOfferedByALaterClick() async throws {
        let web = try await load(Self.signIn + """
            <button id=other type=button>Other</button>
            """)
        try await page(web, "typeInto('pass', 'hunter22'); document.getElementById('box').remove();")
        try await page(web, "document.getElementById('other').click();")
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertFalse(listening?.heard.contains { $0["kind"] as? String == "submit" } ?? true, "\(listening?.heard ?? [])")
    }

    // MARK: - what is typed, never a password's

    /// A first step's box the page takes the account's name in: one box and
    /// a button, its words given. What is typed there narrows the list.
    private static func step(_ box: String) -> String {
        """
        <!doctype html><meta charset=utf-8><title>sign in</title>
        <form onsubmit="return false">\(box)<button id=go>Continue</button></form>
        <script>
          function typeInto(id, text) {
            var el = document.getElementById(id); el.focus(); el.value = text;
            el.dispatchEvent(new InputEvent('input', { bubbles: true, data: text, inputType: 'insertText' }));
          }
        </script>
        """
    }

    /// Everything said of what is typed, empty ones left out.
    private var said: [String] {
        (listening?.heard ?? []).compactMap { $0["typed"] as? String }.filter { !$0.isEmpty }
    }

    /// The same page's box with plain words: what is typed is said, so the
    /// cases below are kept back by what they are, not by the page.
    func testANameBoxSaysWhatIsTyped() async throws {
        for box in ["<input id=b type=text name=login_name>",
                    "<label for=b>Kullanıcı adı</label><input id=b type=text name=login_key>",
                    "<label for=b>Tên đăng nhập</label><input id=b type=text name=login_key>",
                    "<label for=b>اسم المستخدم</label><input id=b type=text name=login_key>"] {
            let web = try await load(Self.step(box))
            try await page(web, "typeInto('b', 'ana');")
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertEqual(said.last, "ana", box)
        }
    }

    /// A PIN shown in clear: a sign-in's box, its words a PIN's.
    func testAPINBoxNeverSaysWhatIsTyped() async throws {
        for box in ["<input id=b type=text name=login_pin inputmode=numeric>",
                    "<input id=b type=text name=login aria-label=\"PIN\">",
                    "<input id=b type=text name=login placeholder=\"Passcode\">"] {
            let web = try await load(Self.step(box))
            try await page(web, "typeInto('b', '4821');")
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertEqual(said, [], box)
        }
    }

    /// Dots drawn over the box only once the caret is in it, or by the
    /// page's own listener on the first keystroke.
    func testABoxMaskedAfterTheCaretCameNeverSaysWhatIsTyped() async throws {
        let web = try await load(Self.step("<input id=b type=text name=login>"))
        try await page(web, "document.getElementById('b').focus();")
        try await Task.sleep(nanoseconds: 100_000_000)
        try await page(web, "document.getElementById('b').style.webkitTextSecurity = 'disc'; typeInto('b', 'qzjqzj');")
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(said, [], "\(listening?.heard ?? [])")

        let typing = try await load(Self.step("<input id=b type=text name=login>") + """
            <script>
              document.getElementById('b').addEventListener('input', function () { this.style.webkitTextSecurity = 'disc'; }, { once: true });
            </script>
            """)
        try await page(typing, "typeInto('b', 'q');")
        try await Task.sleep(nanoseconds: 300_000_000)
        // …and stays kept back once the dots go again ("show password").
        try await page(typing, "document.getElementById('b').style.webkitTextSecurity = 'none'; typeInto('b', 'qzj');")
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(said, [], "\(listening?.heard ?? [])")

        // The page's listener drawing them from a timer, as soon as a frame later.
        for later in ["setTimeout(mask, 0)", "setTimeout(mask, 16)"] {
            let web = try await load(Self.step("<input id=b type=text name=login>") + """
                <script>
                  function mask() { document.getElementById('b').style.webkitTextSecurity = 'disc'; }
                  document.getElementById('b').addEventListener('input', function () { \(later); }, { once: true });
                </script>
                """)
            try await page(web, "typeInto('b', 'q');")
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertEqual(said, [], later)
        }
    }

    /// A box shown in clear whose label says password in another language,
    /// in any case, with or without its marks.
    func testABoxLabelledPasswordInAnyLanguageNeverSaysWhatIsTyped() async throws {
        for label in ["Şifre", "ŞİFRE", "Sifre", "Mật khẩu", "Mat khau", "كلمة المرور", "كَلِمَة المُرُور", "كلمة مرور", "كلمه مرور", "كلمة السر", "رمز العبور",
                      "رمز عبور", "סיסמה", "Kata sandi", "Wachtwoord", "Lösenord", "Salasana", "Hasło", "Heslo",
                      "Jelszó", "Adgangskode", "密码", "密碼", "パスワード", "비밀번호", "Κωδικός", "รหัสผ่าน", "पासवर्ड"] {
            let web = try await load(Self.step("<label for=b>\(label)</label><input id=b type=text name=login_key>"))
            try await page(web, "typeInto('b', 'qzjqzj');")
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertEqual(said, [], label)
        }
    }

    // MARK: - accents, exactly as typed

    /// Precomposed as a keyboard types them (ü from ⌥u u or the ¨ dead key
    /// on AZERTY), and decomposed as some apps paste them: each comes back
    /// from the page exactly, never normalized one way or the other.
    func testAPasswordWithAccentsIsOfferedExactlyAsTyped() async throws {
        for password in Self.accented {
            let web = try await load(Self.signIn)
            try await page(web, "typeInto('user', 'zoë@example.com'); typeInto('pass', \(Self.js(password))); document.getElementById('go').click();")
            let sent = try await submitted()
            let got = try XCTUnwrap(sent?["password"] as? String)
            XCTAssertEqual(Array(got.unicodeScalars), Array(password.unicodeScalars), "\(Array(password.unicodeScalars))")
            XCTAssertEqual(Array(got.utf8), Array(password.utf8))
            XCTAssertEqual(Array((sent?["user"] as? String ?? "").unicodeScalars), Array("zoë@example.com".unicodeScalars))
        }
    }

    /// And filled back into a page exactly, code unit for code unit, with
    /// the input events a framework listens for.
    func testAPasswordWithAccentsIsFilledExactly() async throws {
        for password in Self.accented {
            let web = try await load(Self.signIn + """
                <script>
                  window.heardInput = 0;
                  document.getElementById('pass').addEventListener('input', function () { window.heardInput++; });
                </script>
                """)
            try await page(web, "document.getElementById('pass').focus();")
            let filled = try await search(web, "return window.__officeForms.fill(user, password);",
                                          ["user": "zoë@example.com", "password": password]) as? Bool
            XCTAssertEqual(filled, true)
            let units = try await page(web, """
                var v = document.getElementById('pass').value, out = [];
                for (var i = 0; i < v.length; i++) out.push(v.charCodeAt(i));
                return { units: out, heard: window.heardInput };
                """) as? [String: Any]
            let got = (units?["units"] as? [NSNumber])?.map { UInt16(truncating: $0) }
            XCTAssertEqual(got, Array(password.utf16), "\(Array(password.unicodeScalars))")
            XCTAssertEqual((units?["heard"] as? NSNumber)?.intValue, 1)
        }
    }

    static let accented = [
        "Mötörhëäd-ïüé-2024",                                  // NFC, as typed
        "Mo\u{308}to\u{308}rhe\u{308}a\u{308}d-i\u{308}u\u{308}e\u{301}", // NFD, as pasted from some apps
        "naïve çà ñ ß œ Ł ø €",
    ]

    // MARK: - the page

    private static func js(_ text: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [text])
        return String(String(data: data, encoding: .utf8)!.dropFirst().dropLast())
    }

    private func submitted() async throws -> [String: Any]? {
        for _ in 0..<40 {
            if let sent = listening?.heard.first(where: { $0["kind"] as? String == "submit" }) { return sent }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTFail("no sign-in offered: \(listening?.heard ?? [])")
        return nil
    }

    private func load(_ html: String) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let heard = Heard()
        listening = heard
        configuration.userContentController.add(heard, contentWorld: Web.world, name: FormRelay.name)
        configuration.userContentController.addUserScript(
            WKUserScript(source: FormRelay.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Web.world))
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700), configuration: configuration)
        let loaded = Loaded()
        holding += [loaded, heard, web]
        web.navigationDelegate = loaded
        web.loadHTMLString(html, baseURL: URL(string: "https://auth.example.com/login/"))
        try await loaded.wait()
        return web
    }

    /// In the page's own world, as its scripts and keystrokes are.
    @discardableResult
    private func page(_ web: WKWebView, _ body: String) async throws -> Any? {
        try await run(web, body, [:], .page)
    }

    /// In Search's world, as the tab calls the forms script.
    private func search(_ web: WKWebView, _ body: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await run(web, body, arguments, Web.world)
    }

    private func run(_ web: WKWebView, _ body: String, _ arguments: [String: Any], _ world: WKContentWorld) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            web.callAsyncJavaScript(body, arguments: arguments, in: nil, in: world) { (result: Result<Any, Error>) in
                continuation.resume(with: result.map { $0 is NSNull ? nil : $0 })
            }
        }
    }

    private final class Heard: NSObject, WKScriptMessageHandler {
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
