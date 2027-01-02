import AppKit
import Foundation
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

    func testUsernameFocusScansForPasswordsOnce() async throws {
        let web = try await load("urssaf-login")
        let scans = try await call(web, """
            const user = document.querySelector('[data-probe]');
            user.value = 'sample';
            const query = Document.prototype.querySelectorAll;
            let count = 0;
            Document.prototype.querySelectorAll = function(selector) {
                if (selector.includes('input[type="password"]')) count++;
                return query.call(this, selector);
            };
            try { user.focus(); } finally { Document.prototype.querySelectorAll = query; }
            return count;
            """)
        XCTAssertEqual(scans as? Int, 1)
        let focus = listening?.heard.last { $0["kind"] as? String == "focus" }
        XCTAssertEqual(focus?["typed"] as? String, "sample")
    }

    func testEveryFixtureIsOfferedWhatItShouldBe() async throws {
        let all = try Self.corpus()
        XCTAssertGreaterThanOrEqual(all.count, 13, "the corpus is there")
        for fixture in all {
            let answer = try await judge(fixture)
            let verdict = answer?["verdict"] as? [String: Any]
            XCTAssertEqual(answer?["code"] as? Bool, fixture.code, "\(fixture.file): offered codes?")
            let focus = listening?.heard.last { $0["kind"] as? String == "focus" }
            XCTAssertEqual(focus?["codeFieldID"] is String, fixture.code, fixture.file)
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

    func testScrollingOnlyFollowsAFieldWhenThereIsOne() async throws {
        let web = try await load("urssaf-login-password")
        let calls = try await call(web, """
            const frame = window.requestAnimationFrame;
            let count = 0;
            window.requestAnimationFrame = function (callback) {
                count++;
                return frame.call(window, callback);
            };
            try {
                const box = document.querySelector('[data-probe]');
                box.blur();
                document.dispatchEvent(new Event('focusin'));
                window.dispatchEvent(new Event('scroll'));
                const plain = count;
                box.focus();
                window.dispatchEvent(new Event('scroll'));
                window.dispatchEvent(new Event('scroll'));
                return [plain, count];
            } finally { window.requestAnimationFrame = frame; }
            """)
        XCTAssertEqual(calls as? [Int], [0, 1])
    }

    func testRemovingAFocusedFormDismissesItsSuggestions() async throws {
        let web = try await load("urssaf-login-password")
        _ = try await call(web, "document.querySelector('[data-probe]').focus(); return true;")
        func offering() -> Bool? {
            listening?.heard.last { $0["kind"] as? String == "focus" }?["passwords"] as? Bool
        }
        XCTAssertEqual(offering(), true)
        _ = try await call(web, "document.querySelector('main').remove(); return true;")
        let deadline = Date().addingTimeInterval(2)
        while offering() == true && Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(offering(), false)
    }

    func testCodePickAfterBlurNeedsTheOriginalBoxOnThePage() async throws {
        let web = try await load("code-github")
        _ = try await call(web, """
            const box = document.querySelector('[data-probe]');
            box.focus();
            box.blur();
            return true;
            """)
        let filled = try await call(web, """
            const box = document.querySelector('[data-probe]');
            return window.__officeForms.code('135790') && box.value === '135790';
            """)
        XCTAssertEqual(filled as? Bool, true)
        let refused = try await call(web, """
            const box = document.querySelector('[data-probe]');
            box.replaceWith(box.cloneNode());
            return !window.__officeForms.code('246801') && box.value === '135790';
            """)
        XCTAssertEqual(refused as? Bool, true)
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

    /// A broker's "Client Code/ User Name" (#2831): a pick from the password
    /// box puts the name in too, the captcha after it stays empty, and the
    /// sign-in is saved with its name.
    func testAPickFillsANameBoxThatAlsoSaysCode() async throws {
        let web = try await load("signin-client-code-name")
        let answer = try await call(web, """
        const [name, password, captcha] = document.querySelectorAll('input');
        password.focus();
        const done = window.__officeForms.fill('tester', 'fixture-password');
        document.querySelector('form').dispatchEvent(new Event('submit'));
        return { done: done, name: name.value, password: password.value, captcha: captcha.value,
                 captchaOffered: !!window.__officeForms.verdict(captcha) };
        """) as? [String: Any]
        XCTAssertEqual(answer?["done"] as? Bool, true)
        XCTAssertEqual(answer?["name"] as? String, "tester")
        XCTAssertEqual(answer?["password"] as? String, "fixture-password")
        XCTAssertEqual(answer?["captcha"] as? String, "")
        XCTAssertEqual(answer?["captchaOffered"] as? Bool, false)
        let submitted = listening?.heard.last { $0["kind"] as? String == "submit" }
        XCTAssertEqual(submitted?["user"] as? String, "tester")
    }

    /// "Code" beside the words for a user name is a name box; a code that
    /// only mentions one still isn't.
    func testOnlyABoxThatNamesTheUserMaySayCode() async throws {
        let web = try await load("signin-client-code-name")
        func offered(_ placeholder: String) async throws -> Bool? {
            try await call(web, """
            const box = document.querySelector('[data-probe]');
            box.placeholder = \(String(reflecting: placeholder));
            return !!window.__officeForms.verdict(box);
            """) as? Bool
        }
        for name in ["Client Code/ User Name", "Username or employee code", "Dealer code / User ID", "Login ID (branch code first)",
                     "Kundencode / Benutzername", "Code client ou nom d'utilisateur", "Klantcode of gebruikersnaam"] {
            let got = try await offered(name)
            XCTAssertEqual(got, true, name)
        }
        for other in ["Verification code sent to your username", "Promo code for this username", "Username country code",
                      "Captcha code (not your username)", "One-time code for your user ID", "User code",
                      "Enter the code we sent to your user name", "Code for login ID", "Confirmation code for username",
                      "6-digit client code for your username", "Client code sent by SMS to your user name",
                      "Username: enter code", "Code pour le nom d'utilisateur", "Code f\u{fc}r Benutzername",
                      "Code voor gebruikersnaam", "Code enviado: nombre de usuario", "Gift code, username"] {
            let got = try await offered(other)
            XCTAssertEqual(got, false, other)
        }
    }

    /// A page that asks for a password alone, to open a company's vault: the
    /// accounts, wherever the box sits and however it says password. Since
    /// codes were offered in masked boxes (1.0.30), "Anmeldepasswort" and a
    /// box marked one-time-code to keep browsers out got nothing.
    func testAPasswordAskedForAloneIsOfferedItsAccounts() async throws {
        let plain = "document.body.innerHTML = '<form>' + label + box + '<button>OK</button></form>'; return root(document);"
        let shadow = "const host = document.createElement('div'); document.body.replaceChildren(host);"
            + " host.attachShadow({ mode: 'open' }).innerHTML = label + box; return root(host.shadowRoot);"
        let again = "document.body.innerHTML = label + box; root(document); document.body.innerHTML = label + box; return root(document);"
        let off = "autocomplete=\"one-time-code\""
        var wrong: [String] = []
        for (place, build) in [("page", plain), ("shadow", shadow), ("drawn again", again)] {
            for (said, attributes, code) in [
                ("Password", "", false), ("Passwort", "", false), ("Password", "autocomplete=\"off\"", false),
                ("Password", "autocomplete=\"current-password\"", false), ("", "name=\"password\"", false),
                ("Anmeldepasswort", "", false), ("Anmelde-Passwort", "autocomplete=\"current-password\"", false),
                ("Anmeldekennwort", "", false), ("Sicherheitspasswort", "", false),
                ("Password", off, false), ("Passwort", off, false), ("", "name=\"password\" " + off, false), ("Anmeldepasswort", off, false),
                // Codes in a masked box stay codes.
                ("Einmalpasswort", "", true), ("Einmalkennwort", off, true), ("Anmeldecode", "", true), ("Sicherheitscode", "", true),
                ("One-time password", "", true), ("One-time password", off, true), ("SMS code", off, true), ("", off, true),
                ("Password", off + " maxlength=\"6\"", true), ("Password", off + " inputmode=\"numeric\"", true),
                ("SMS password", off, true), ("Password", "autocomplete=\"current-password one-time-code\"", true),
                // A password for one use, or sent, in other languages.
                ("Einmaliges Passwort", off, true), ("Einmal-Anmeldepasswort", "", true), ("Eenmalig wachtwoord", off, true),
                ("Contraseña de un solo uso", off, true), ("Contraseña de un solo uso", "", true), ("Senha de uso único", off, true),
                ("Mot de passe à usage unique", off, true), ("Mot de passe temporaire", off, true), ("Password usa e getta", off, true),
                ("Engangsadgangskode", off, true), ("Engångslösenord", off, true), ("Hasło jednorazowe", off, true),
                ("Kertakäyttöinen salasana", off, true), ("Dynamic password", off, true), ("Password we sent to your phone", off, true),
                ("Password", off + " maxlength=\"1\"", true),
                ("Contraseña", off, false), ("Mot de passe", off, false), ("Wachtwoord", off, false), ("Hasło", off, false),
            ] {
                let web = try await load("norma-password-only")
                let got = try await call(web, """
                const label = '<label for="only">\(said)</label>', box = '<input type="password" id="only" \(attributes)>';
                const root = (r) => { const b = r.getElementById('only'); b.focus();
                  return { code: !!window.__officeForms.coded(b), password: !!window.__officeForms.verdict(b) }; };
                \(build)
                """) as? [String: Any]
                if got?["code"] as? Bool != code || got?["password"] as? Bool == code { wrong.append("\(place): \(said) \(attributes)") }
            }
        }
        XCTAssertEqual(wrong, [])
    }

    /// A real code's box that mentions a user name is still offered codes,
    /// never the name, alone in its form for digits as such a step is.
    func testACodeBoxThatMentionsTheUserNameStaysOne() async throws {
        let web = try await load("signin-client-code-name")
        for (said, attributes) in [("Enter the code we sent to your user name", "inputmode=\"numeric\""),
                                   ("Verification code for your username", ""), ("Client code / user name", "autocomplete=\"one-time-code\""),
                                   ("Code envoy\u{e9} au nom d'utilisateur", "maxlength=\"6\""), ("Best\u{e4}tigungscode f\u{fc}r Benutzername", "")] {
            let got = try await call(web, """
            document.body.innerHTML = '<form action="/login"><input type="text" id="only" \(attributes)><button>Sign in</button></form>';
            const box = document.getElementById('only');
            box.placeholder = \(String(reflecting: said));
            return { code: !!window.__officeForms.coded(box), name: !!window.__officeForms.verdict(box) };
            """) as? [String: Any]
            XCTAssertEqual(got?["code"] as? Bool, true, said)
            XCTAssertEqual(got?["name"] as? Bool, false, said)
        }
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

    func testMaskedCodeIsNeverFilledOrSavedAsAPassword() async throws {
        let web = try await load("code-masked-mixed")
        let result = try await call(web, """
            const [password, code] = document.querySelectorAll('input');
            password.focus();
            if (!window.__officeForms.fill('tester', 'fixture-password')) return false;
            code.focus();
            if (window.__officeForms.fill('tester', 'wrong-target')) return false;
            if (!window.__officeForms.code('001234')) return false;
            document.querySelector('form').dispatchEvent(new Event('submit'));
            return password.value === 'fixture-password' && code.value === '001234';
            """)
        XCTAssertEqual(result as? Bool, true)
        let submitted = listening?.heard.filter { $0["kind"] as? String == "submit" }
        XCTAssertEqual(submitted?.compactMap { $0["password"] as? String }, ["fixture-password"])
    }

    func testRevealingAPasswordKeepsOnlyItsSuggestionsUntilBlur() async throws {
        let web = try await load("notcode-numeric-password")
        _ = try await call(web, """
            const box = document.querySelector('[data-probe]');
            box.focus();
            box.value = '1234';
            box.type = 'text';
            return true;
            """)
        let refused = try await call(web, """
            const box = document.querySelector('[data-probe]');
            return !window.__officeForms.fill('tester', 'wrong-target') && box.value === '1234';
            """)
        XCTAssertEqual(refused as? Bool, true)
        let focus = listening?.heard.last { $0["kind"] as? String == "focus" }
        XCTAssertEqual(focus?["passwords"] as? Bool, true)
        XCTAssertEqual(focus?["typed"] as? String, "")
        XCTAssertEqual(focus?["code"] as? Bool, false)
        XCTAssertNil(focus?["codeFieldID"] as? String)

        _ = try await call(web, """
            const box = document.querySelector('[data-probe]');
            box.blur();
            box.focus();
            return true;
            """)
        _ = try await call(web, "return true")
        let refocused = listening?.heard.last { $0["kind"] as? String == "focus" }
        XCTAssertEqual(refocused?["passwords"] as? Bool, false)
    }

    func testReusedPasswordFieldChangesSuggestionsWithoutLosingFocus() async throws {
        let web = try await load("notcode-numeric-password")
        _ = try await call(web, """
            const box = document.querySelector('[data-probe]');
            box.focus();
            box.autocomplete = 'one-time-code';
            return true;
            """)
        _ = try await call(web, "return true")
        var focus = listening?.heard.last { $0["kind"] as? String == "focus" }
        XCTAssertEqual(focus?["passwords"] as? Bool, false)
        XCTAssertNotNil(focus?["codeFieldID"] as? String)
        let keptFocus = try await call(web, """
            const box = document.querySelector('[data-probe]');
            box.autocomplete = 'current-password';
            return document.activeElement === box;
            """)
        _ = try await call(web, "return true")
        focus = listening?.heard.last { $0["kind"] as? String == "focus" }
        XCTAssertEqual(keptFocus as? Bool, true)
        XCTAssertEqual(focus?["passwords"] as? Bool, true)
        XCTAssertNil(focus?["codeFieldID"] as? String)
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

    /// The macOS input client must be the site itself. Drive that client's
    /// public insertion method with synthetic text; no SMS or system menu is faked.
    func testInlineCodeUsesWebKitsTextInputClient() async throws {
        TestWorld.enter()
        for name in ["code-github", "code-cells", "code-masked-sms"] {
            let fixture = try XCTUnwrap(try Self.corpus().first { $0.file == name })
            let loaded = try await load(fixture, inline: true)
            let web = try XCTUnwrap(loaded as? PageView)
            if name == "code-github", ProcessInfo.processInfo.environment["SEARCH_ACCOUNT_SHOTS"] != nil {
                web.frame.size = CGSize(width: 560, height: 290)
                _ = try await call(web, """
                    document.body.innerHTML = `<main><h1>Verify your phone number</h1><p>Enter the 6-digit code we sent to your phone.</p>
                      <label>Verification code<input data-probe maxlength="6" autocomplete="one-time-code" inputmode="numeric"></label></main>`;
                    const style = document.createElement('style');
                    style.textContent = `*{box-sizing:border-box}body{margin:0;background:#191e21;color:#f0f3f5;font:16px -apple-system,sans-serif}
                      main{margin:32px}h1{font-size:28px;margin:0 0 10px}p{margin:0 0 28px;color:#c1c9cf}
                      label{display:block;border:2px solid #2685a8;background:#303a3e;padding:9px 16px;border-radius:12px;color:#b9c4c9;font-size:13px}
                      input{display:block;outline:0;border:0;background:transparent;color:white;width:100%;font:21px -apple-system,sans-serif}`;
                    document.head.appendChild(style); return true;
                    """)
            }
            let window = InlineTestWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = web
            window.makeKeyAndOrderFront(nil)
            defer { window.orderOut(nil) }
            window.makeFirstResponder(web)
            _ = try await call(web, "document.querySelector('[data-probe]').focus(); return true;")
            let field = try XCTUnwrap(listening?.heard.last { $0["kind"] as? String == "focus" }?["codeFieldID"] as? String)
            let frame = try XCTUnwrap(listening?.focusFrame)
            let tab = UUID()
            let target = try XCTUnwrap(MessageCodeTarget(tab: tab, active: tab, document: 1, committed: fixture.url,
                                                         field: field, enabled: true, privateTab: false, agent: false))
            XCTAssertNil(web.contentType)
            var eligible = true
            // The fixture has no network connection or TLS chain.
            web.updateMessageCodeHint(target, frame: frame, checkTrust: { _, _ in true }, current: { eligible })
            for _ in 0..<100 where web.contentType == nil || web.inputContext == nil {
                try await Task.sleep(for: .milliseconds(10))
            }
            let client = try XCTUnwrap(web.inputContext?.client)
            XCTAssertTrue(client as AnyObject === web)
            let text = try XCTUnwrap(client as? NSTextContent)
            XCTAssertEqual(text.contentType, .oneTimeCode)
            window.testKey = false
            XCTAssertNil(text.contentType)
            window.testKey = true
            eligible = false
            XCTAssertNil(text.contentType, "stale focus cannot advertise a code")
            eligible = true
            XCTAssertNil(window.attachedSheet)
            let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
            let shots = ProcessInfo.processInfo.environment["SEARCH_ACCOUNT_SHOTS"].map { URL(fileURLWithPath: $0) }
            if name == "code-github", let shots {
                try await snapshot(web, to: shots.appendingPathComponent("inline-empty.png"))
            }
            client.insertText("001234", replacementRange: NSRange(location: NSNotFound, length: 0))
            let result = try await call(web, "return Array.from(document.querySelectorAll('input:not([type=hidden])'), b => b.value).join('');")
            XCTAssertEqual(result as? String, "001234", name)
            if name == "code-github", let shots {
                try await snapshot(web, to: shots.appendingPathComponent("inline-filled.png"))
            }
            _ = try await call(web, """
                window.escapeCount = 0;
                document.addEventListener('keydown', e => {
                    if (e.key === 'Escape') { ++window.escapeCount; e.preventDefault(); }
                });
                return true;
                """)
            XCTAssertTrue(web.handleMessageCodeEscape(escape))
            XCTAssertNil(text.contentType)
            let afterEscape = try await call(web, """
                return { count: window.escapeCount, focused: document.activeElement.matches('[data-probe]'),
                    value: Array.from(document.querySelectorAll('input'), b => b.value).join('') };
                """) as? [String: Any]
            XCTAssertEqual(afterEscape?["count"] as? Int, 1)
            XCTAssertEqual(afterEscape?["focused"] as? Bool, true)
            XCTAssertEqual(afterEscape?["value"] as? String, "001234")
            web.updateMessageCodeHint(target, frame: frame, checkTrust: { _, _ in
                XCTFail("Moving the same field must not reopen a dismissed hint"); return false
            }, current: { true })
            XCTAssertFalse(web.handleMessageCodeEscape(escape))
            web.clearMessageCodeHint()
            _ = try await call(web, """
                const box = document.querySelector('[data-probe]');
                box.blur(); box.focus(); return true;
                """)
            let newField = try XCTUnwrap(listening?.heard.last { $0["kind"] as? String == "focus" }?["codeFieldID"] as? String)
            XCTAssertNotEqual(field, newField)
            let refocused = try XCTUnwrap(MessageCodeTarget(tab: tab, active: tab, document: 1, committed: fixture.url,
                                                             field: newField, enabled: true, privateTab: false, agent: false))
            let denied = expectation(description: "Trust was checked")
            web.updateMessageCodeHint(refocused, frame: frame, checkTrust: { _, _ in denied.fulfill(); return false }, current: { true })
            await fulfillment(of: [denied], timeout: 2)
            XCTAssertNil(text.contentType, "a denied connection must not annotate the input")
        }
    }

    private func snapshot(_ web: WKWebView, to file: URL) async throws {
        let image = try await web.takeSnapshot(configuration: nil)
        let bitmap = try XCTUnwrap(image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) })
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
    }

    // NoWindows prohibits app activation. Vary only key-window status; the
    // WKWebView, its first responder, input context and DOM events are real.
    private final class InlineTestWindow: NSWindow {
        var testKey = true
        override var isKeyWindow: Bool { testKey }
    }

    /// A vault asking for its password again, as a Material dialog does: one
    /// password box alone, no form, no user name, made after the page and
    /// focused while the dialog is still see-through. Whatever its hints say
    /// short of new-password, with the eye turned on and off, and again each
    /// time the dialog comes back (by email, 30 Dec).
    func testALonePasswordBoxInADialogThatFadesIn() async throws {
        func said() -> [String: Any]? { listening?.heard.last { $0["kind"] as? String == "focus" } }
        func open(_ attributes: String, upAfter wait: Int?, on web: WKWebView) async throws {
            _ = try await call(web, """
            document.querySelector('.dialog')?.remove();
            const dialog = document.createElement('div');
            dialog.className = 'dialog';
            dialog.setAttribute('role', 'dialog');
            dialog.style.cssText = 'position:fixed;left:200px;top:200px;width:430px;opacity:\(wait == 0 ? 1 : 0)';
            dialog.innerHTML = '<h2>Gesch\u{fc}tzte Daten \u{f6}ffnen</h2><div><label for=":r1:">Mein eigenes Safe-Passwort</label>'
              + '<div><input id=":r1:" type="password" \(attributes)><button type="button" aria-label="toggle password visibility">o</button></div></div>'
              + '<button type="button">Abbrechen</button><button type="button">Entsperren</button>';
            document.body.append(dialog);
            dialog.querySelector('input').focus();
            document.dispatchEvent(new Event('focusin'));
            \(wait.map { "setTimeout(() => { dialog.style.opacity = 1; }, \($0));" } ?? "")
            return true;
            """)
        }
        let page = Fixture(file: "vault", url: URL(string: "https://intranet.example.com/vault")!, expect: "wide", name: nil, code: false,
                           html: "<!doctype html><body><button>Safe</button><p>Vault</p></body>")
        for attributes in ["", "autocomplete=\"off\"", "autocomplete=\"current-password\"", "name=\"vaultPassword\""] {
            let web = try await load(page)
            for wait in [0, 225, 225] {
                try await open(attributes, upAfter: wait, on: web)
                try await Task.sleep(for: .milliseconds(1400))
                let what = "[\(attributes)] up after \(wait) ms"
                XCTAssertNotNil(said()?["rect"] as? [String: Any], "\(what): the box is said")
                XCTAssertEqual(said()?["passwords"] as? Bool, true, what)
                XCTAssertEqual(said()?["name"] as? Bool, false, what)
                XCTAssertEqual(said()?["wide"] as? Bool, true, what)
            }
        }
        // One that never comes up is never said, and isn't asked about for ever.
        let web = try await load(page)
        try await open("", upAfter: nil, on: web)
        try await Task.sleep(for: .milliseconds(2600))
        XCTAssertNil(said()?["rect"] as? [String: Any], "a see-through box gets nothing")

        // Nor one kept hidden another way, and a page that keeps saying the
        // caret came, or keeps changing the box, buys no more than five looks.
        for hiding in ["opacity:0", "visibility:hidden", "clip-path:inset(50%)", "width:0;overflow:hidden", "left:-9000px"] {
            let web = try await load(page)
            _ = try await call(web, """
            const later = window.setTimeout;
            window.looks = [];
            window.setTimeout = (f, ms) => later([80, 160, 300, 600, 1200].includes(ms) ? () => { window.looks.push(ms); f(); } : f, ms);
            const box = document.createElement('div');
            box.style.cssText = 'position:fixed;left:200px;top:200px;width:300px;opacity:0';
            box.innerHTML = '<input id="p" type="password">';
            document.body.append(box);
            document.getElementById('p').focus();
            box.style.cssText += ';opacity:1;\(hiding)';
            return true;
            """)
            // The page's own timers are slowed in a window nobody sees, so
            // the asking is done from here, for longer than the looks take.
            for turn in 0..<70 {
                _ = try await call(web, "document.dispatchEvent(new Event('focusin')); document.getElementById('p').name = 'n\(turn)'; return true;")
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertFalse(listening?.heard.contains { $0["rect"] is [String: Any] && $0["passwords"] as? Bool == true } ?? true, hiding)
            let looks = try await call(web, "return window.looks;") as? [Int]
            // WebKit takes the caret out of a box with visibility:hidden.
            XCTAssertEqual(looks, hiding == "visibility:hidden" ? [] : [80, 160, 300, 600, 1200], "\(hiding): five more looks, then never")
        }
    }

    /// A dialog's floating label that isn't tied to its box, and a name that
    /// says nothing: what is written around the box says password, or code.
    func testALabelNotTiedToABoxMarkedACodeStillCounts() async throws {
        let web = try await load("norma-password-only")
        for (title, label, code) in [("Open your protected data", "Your safe's password", false),
                                     ("Gesch\u{fc}tzte Daten \u{f6}ffnen", "Mein Safe-Passwort", false),
                                     ("We sent a code to your phone", "Password", true), ("Sign in", "One-time password", true),
                                     ("Anmelden", "Einmalpasswort", true), ("Open your protected data", "", true)] {
            for labelFirst in [true, false] {
                let got = try await call(web, """
                const title = \(String(reflecting: title)), said = \(String(reflecting: label)), first = \(labelFirst);
                const box = '<input type=password id="input-123" autocomplete="one-time-code">';
                const named = '<label>' + said + '</label>';
                document.body.innerHTML = '<p>page</p><input type=text><div role=dialog aria-modal=true><h2>' + title + '</h2><div>'
                  + (first ? named + box : box + named) + '<button>eye</button></div><button>Cancel</button><button>Open</button></div>';
                const b = document.getElementById('input-123');
                return { code: !!window.__officeForms.coded(b), password: !!window.__officeForms.verdict(b) };
                """) as? [String: Any]
                XCTAssertEqual(got?["code"] as? Bool, code, "\(title) / \(label)")
                XCTAssertEqual(got?["password"] as? Bool, !code, "\(title) / \(label)")
            }
        }
    }

    /// A real code's box in a dialog that also says password stays one,
    /// whatever lies between: a checkbox, a long text, a title about a reset.
    func testACodesDialogThatSaysPasswordStaysACodes() async throws {
        let web = try await load("norma-password-only")
        let long = String(repeating: "Keep this page open while you wait. ", count: 12)
        for (title, text, label, more) in [
            ("Reset your password", "Enter the numbers from your app.", "", ""),
            ("Reset your password", "Check your inbox.", "", "<input type=checkbox>"),
            ("Sign in", "We texted you. Never share your password.", "", ""),
            ("Sign in", "Open your authenticator app. " + long, "Password", "<input type=checkbox>"),
            ("Two-factor sign-in", long, "Password", "<input type=checkbox>"),
            ("Passwort zur\u{fc}cksetzen", "Siehe deine App.", "", ""),
            ("Contrase\u{f1}a", "Te hemos enviado un SMS. " + long, "Contrase\u{f1}a", ""),
        ] {
            let got = try await call(web, """
            document.body.innerHTML = '<div role=dialog><h2>' + \(String(reflecting: title)) + '</h2><p>' + \(String(reflecting: text)) + '</p><div><span>'
              + \(String(reflecting: label)) + '</span><input type=password id="input-123" autocomplete="one-time-code"></div>\(more)<button>OK</button></div>';
            const b = document.getElementById('input-123');
            return { code: !!window.__officeForms.coded(b), password: !!window.__officeForms.verdict(b) };
            """) as? [String: Any]
            XCTAssertEqual(got?["code"] as? Bool, true, "\(title) / \(text.prefix(40))")
            XCTAssertEqual(got?["password"] as? Bool, false, "\(title) / \(text.prefix(40))")
        }
    }

    private func load(_ file: String) async throws -> WKWebView {
        let fixture = try XCTUnwrap(try Self.corpus().first { $0.file == file })
        return try await load(fixture)
    }

    private func load(_ fixture: Fixture, inline: Bool = false) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let quiet = Quiet()
        listening = quiet
        configuration.userContentController.add(quiet, contentWorld: Web.world, name: FormRelay.name)
        configuration.userContentController.addUserScript(
            WKUserScript(source: FormRelay.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Web.world))
        let frame = NSRect(x: 0, y: 0, width: 1200, height: 900)
        let web = inline ? PageView(frame: frame, configuration: configuration) : WKWebView(frame: frame, configuration: configuration)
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

    private func call(_ web: WKWebView, _ body: String) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            web.callAsyncJavaScript(body, arguments: [:], in: nil, in: Web.world) { (result: Result<Any, Error>) in
                continuation.resume(with: result.map { $0 is NSNull ? nil : $0 })
            }
        }
    }

    private final class Quiet: NSObject, WKScriptMessageHandler {
        private(set) var heard: [[String: Any]] = []
        private(set) var focusFrame: WKFrameInfo?

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: Any] {
                heard.append(body)
                if body["kind"] as? String == "focus" { focusFrame = message.frameInfo }
            }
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
