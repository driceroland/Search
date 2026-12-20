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
        try await page(
            web,
            "typeInto('user', 'ana@example.com'); typeInto('pass', 'hunter22'); document.getElementById('go').click();"
        )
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
        try await page(
            web,
            "typeInto('user', 'ana@example.com'); typeInto('pass', 'hunter22'); document.getElementById('go').click();"
        )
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
        try await page(
            web,
            "typeInto('user', 'ana@example.com'); typeInto('pass', 'hunter22'); document.getElementById('go').click();"
        )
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
        XCTAssertFalse(
            listening?.heard.contains { $0["kind"] as? String == "name" } ?? true,
            "\(listening?.heard ?? [])"
        )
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
        try await page(
            web,
            "typeInto('user', 'ana@example.com'); typeInto('pass', 'Neu-Pässwört1'); typeInto('again', 'Neu-Pässwört1'); document.getElementById('go').click();"
        )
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
        XCTAssertFalse(
            listening?.heard.contains { $0["kind"] as? String == "submit" } ?? true,
            "\(listening?.heard ?? [])"
        )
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
        XCTAssertFalse(
            listening?.heard.contains { $0["kind"] as? String == "submit" } ?? true,
            "\(listening?.heard ?? [])"
        )
    }

    // MARK: - accents, exactly as typed

    /// Precomposed as a keyboard types them (ü from ⌥u u or the ¨ dead key
    /// on AZERTY), and decomposed as some apps paste them: each comes back
    /// from the page exactly, never normalized one way or the other.
    func testAPasswordWithAccentsIsOfferedExactlyAsTyped() async throws {
        for password in Self.accented {
            let web = try await load(Self.signIn)
            try await page(
                web,
                "typeInto('user', 'zoë@example.com'); typeInto('pass', \(Self.js(password))); document.getElementById('go').click();"
            )
            let sent = try await submitted()
            let got = try XCTUnwrap(sent?["password"] as? String)
            XCTAssertEqual(
                Array(got.unicodeScalars),
                Array(password.unicodeScalars),
                "\(Array(password.unicodeScalars))"
            )
            XCTAssertEqual(Array(got.utf8), Array(password.utf8))
            XCTAssertEqual(
                Array((sent?["user"] as? String ?? "").unicodeScalars),
                Array("zoë@example.com".unicodeScalars)
            )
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
            let filled = try await search(
                web,
                "return window.__officeForms.fill(user, password);",
                ["user": "zoë@example.com", "password": password]
            ) as? Bool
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
        "Mötörhëäd-ïüé-2024", // NFC, as typed
        "Mo\u{308}to\u{308}rhe\u{308}a\u{308}d-i\u{308}u\u{308}e\u{301}", // NFD, as pasted from some apps
        "naïve çà ñ ß œ Ł ø €",
    ]

    // MARK: - what is typed in a name box, never a password

    /// What the page says of the box the caret is in, after a moment for its
    /// messages to arrive.
    private func focuses() async throws -> [[String: Any]] {
        try await Task.sleep(nanoseconds: 150_000_000)
        return listening?.heard.filter { $0["kind"] as? String == "focus" } ?? []
    }

    private func said(_ focuses: [[String: Any]]) -> [String] {
        focuses.compactMap { $0["typed"] as? String }.filter { !$0.isEmpty }
    }

    /// The name box says what is in it as the caret comes, so the accounts
    /// under it narrow to it.
    func testANameBoxSaysWhatIsInIt() async throws {
        let web = try await load(Self.signIn)
        try await page(web, "var u = document.getElementById('user'); u.value = 'ana@example.com'; u.focus();")
        let heard = try await focuses()
        XCTAssertEqual(heard.last { $0["rect"] is [String: Any] }?["typed"] as? String, "ana@example.com", "\(heard)")
    }

    /// The page's own input events change nothing: only a real keystroke
    /// does, and a test can't make one.
    func testAPagesOwnInputEventIsNotHeard() async throws {
        let web = try await load(Self.signIn)
        try await page(web, "typeInto('user', 'ana@example.com');")
        let heard = try await focuses()
        XCTAssertTrue(heard.contains { $0["rect"] is [String: Any] }, "the box was judged a sign-in's: \(heard)")
        XCTAssertEqual(said(heard), [], "\(heard)")
    }

    /// A one-box password step with its eye turned on: type="text", no
    /// current-password. The box was a password's when the caret first came,
    /// so it is never read as a name box, however it looks now.
    func testAShownPasswordTypedIntoIsNeverSaid() async throws {
        let web = try await load("""
        <!doctype html><meta charset=utf-8><title>sign in</title>
        <form><input id=pw type=password name=login_password placeholder="Password">
        <button type=button>Sign in</button></form>
        """)
        try await page(web, """
        var pw = document.getElementById('pw');
        pw.focus();
        pw.type = 'text';
        pw.value = 'hunter22';
        pw.dispatchEvent(new InputEvent('input', { bubbles: true, data: 'hunter22', inputType: 'insertText' }));
        pw.blur();
        pw.focus();
        """)
        let heard = try await focuses()
        XCTAssertEqual(said(heard), [], "\(heard)")
        XCTAssertEqual(heard.last?["typed"] as? String, "")
    }

    /// One box for the name step, then the password step, without the caret
    /// leaving it: what goes in once it is a password box is never said,
    /// as the caret moves or anything is typed.
    func testABoxSwitchedToAPasswordAfterFocusIsNeverSaid() async throws {
        let web = try await load("""
        <!doctype html><meta charset=utf-8><title>sign in</title>
        <form><input id=box type=text autocomplete=username placeholder="Email">
        <button type=button>Next</button></form>
        <script>
          function typeInto(id, text) {
            var el = document.getElementById(id);
            el.value = text;
            el.dispatchEvent(new InputEvent('input', { bubbles: true, data: text, inputType: 'insertText' }));
          }
        </script>
        """)
        try await page(web, "var b = document.getElementById('box'); b.value = 'ana'; b.focus();")
        let before = try await focuses()
        XCTAssertTrue(said(before).contains("ana"), "the name step's name: \(before)")
        try await page(web, """
        document.getElementById('box').type = 'password';
        typeInto('box', 'hunter22');
        window.dispatchEvent(new Event('scroll'));
        document.dispatchEvent(new MouseEvent('mouseup', { bubbles: true }));
        """)
        let heard = try await focuses()
        XCTAssertFalse(said(heard).contains { $0.contains("hunter") }, "\(heard)")
        XCTAssertEqual(heard.last?["typed"] as? String, "")
    }

    /// A text box that draws dots over what is typed, its type and
    /// autocomplete saying nothing of a password.
    func testADottedBoxIsNeverSaid() async throws {
        let web = try await load("""
        <!doctype html><meta charset=utf-8><title>sign in</title>
        <form><input id=d type=text name=login placeholder="Login" style="-webkit-text-security: disc">
        <button type=button>Sign in</button></form>
        """)
        try await page(web, "var d = document.getElementById('d'); d.value = 'hunter22'; d.focus();")
        let heard = try await focuses()
        XCTAssertEqual(said(heard), [], "\(heard)")
    }

    /// A password step that shows the password from the start: a text box,
    /// never a password one, never dotted, its name a login's. What it says
    /// of itself (Password) keeps it back.
    func testAPasswordBoxShownFromTheStartIsNeverSaid() async throws {
        let web = try await load("""
        <!doctype html><meta charset=utf-8><title>sign in</title>
        <form><input id=pw type=text name=login_password placeholder="Password">
        <button type=button>Sign in</button></form>
        """)
        try await page(web, "var pw = document.getElementById('pw'); pw.value = 'hunter22'; pw.focus();")
        let heard = try await focuses()
        XCTAssertEqual(said(heard), [], "\(heard)")
    }

    /// The same, in the other languages a password box calls itself: never
    /// said. And the same box asking for a name instead still says it, so
    /// the page is taken for a sign-in and the words are what keep it back.
    func testAPasswordBoxShownFromTheStartIsNeverSaidInAnyLanguage() async throws {
        for label in [
            "Kullanıcı adı",
            "Şifre",
            "Mật khẩu",
            "كلمة المرور",
            "Passord",
            "Kennwort",
            "Parola",
            "Kata sandi",
        ] {
            let web = try await load("""
            <!doctype html><meta charset=utf-8><title>sign in</title>
            <form><input id=pw type=text name=login_2 placeholder="\(label)">
            <button type=button>Sign in</button></form>
            """)
            try await page(web, "var pw = document.getElementById('pw'); pw.value = 'ana'; pw.focus();")
            let heard = try await focuses()
            if label == "Kullanıcı adı" {
                XCTAssertEqual(
                    heard.last { $0["rect"] is [String: Any] }?["typed"] as? String,
                    "ana",
                    "\(label): \(heard)"
                )
            } else {
                XCTAssertEqual(said(heard), [], "\(label): \(heard)")
            }
        }
    }

    /// A site that marks every box new-password to keep password managers
    /// away (blanket, Tests/FieldFixtures/blanket-new-password-name.html):
    /// its name box still says its name.
    func testANameBoxABlanketMarksNewPasswordStillSaysItsName() async throws {
        let web = try await load("""
        <!doctype html><meta charset=utf-8><title>sign in</title>
        <form><input id=crew type=text placeholder="Crew ID" autocomplete=new-password>
        <input id=pw type=password placeholder="Password" autocomplete=new-password>
        <button type=button>Log in</button></form>
        """)
        try await page(web, "var c = document.getElementById('crew'); c.value = 'ana'; c.focus();")
        let heard = try await focuses()
        XCTAssertEqual(heard.last { $0["rect"] is [String: Any] }?["typed"] as? String, "ana", "\(heard)")
    }

    // MARK: - the page

    private static func js(_ text: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [text])
        return String(String(data: data, encoding: .utf8)!.dropFirst().dropLast())
    }

    private func submitted() async throws -> [String: Any]? {
        for _ in 0..<40 {
            if let sent = listening?.heard.first(where: { $0["kind"] as? String == "submit" }) {
                return sent
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTFail("no sign-in offered: \(listening?.heard ?? [])")
        return nil
    }

    func testGenerationDeclinesAmbiguousOrIncompatibleForms() async throws {
        let web = try await load("<!doctype html><form><input autocomplete=username></form>")
        let result = try await search(web, """
        const form = document.querySelector('form');
        const first = '<input type=password autocomplete=new-password>';
        const confirm = '<input type=password autocomplete=new-password>';
        for (const html of [
          '<input type=password autocomplete=current-password>',
          '<input type=password autocomplete=new-password maxlength=12>',
          '<input type=password autocomplete=new-password minlength=32>',
          '<input type=password autocomplete=new-password value=mine>',
          first + '<input type=password autocomplete=current-password>',
          first + '<input type=password autocomplete=new-password hidden>',
          first + '<input type=password value=mine>',
          first + confirm + confirm
        ]) {
          form.innerHTML = '<input autocomplete=username>' + html;
          form.elements[1].focus();
        }
        return true;
        """)
        XCTAssertEqual(result as? Bool, true)
        try await Task.sleep(for: .milliseconds(50))
        let messages = try XCTUnwrap(listening?.heard.filter { $0["kind"] as? String == "focus" })
        XCTAssertFalse(messages.isEmpty)
        XCTAssertTrue(messages.allSatisfy { $0["generate"] as? String == nil })
    }

    func testGenerationKeepsTheNewPasswordWhenTheCurrentOneIsCorrectedLast() async throws {
        let web = try await load("""
        <form onsubmit="event.preventDefault()">
          <input type=hidden autocomplete=username value="ada@example.test">
          <input id=old type=password autocomplete=current-password>
          <input id=fresh type=password autocomplete=new-password>
        </form>
        """)
        try await page(web, "document.getElementById('fresh').focus()")
        try await Task.sleep(for: .milliseconds(50))
        let token = try XCTUnwrap(listening?.heard.compactMap { $0["generate"] as? String }.last)
        let filled = try await search(
            web,
            "return window.__officeForms.generate(token, 'synthetic-new')",
            ["token": token]
        )
        XCTAssertEqual(filled as? Bool, true)
        try await page(web, """
        const old = document.getElementById('old');
        old.value = 'corrected-old';
        old.dispatchEvent(new Event('input', { bubbles: true }));
        old.form.requestSubmit();
        """)
        try await Task.sleep(for: .milliseconds(50))
        let offer = try XCTUnwrap(listening?.heard.last { $0["kind"] as? String == "submit" })
        XCTAssertEqual(offer["user"] as? String, "ada@example.test")
        XCTAssertEqual(offer["password"] as? String, "synthetic-new")
    }

    func testNamelessGenerationRequiresAnAccountAndSkipsMismatchedValues() async throws {
        let web = try await load("""
        <form onsubmit="event.preventDefault()">
          <input type=password autocomplete=current-password>
          <input id=fresh type=password autocomplete=new-password>
          <input id=again type=password autocomplete=new-password>
        </form>
        """)
        try await page(web, """
        const fresh = document.getElementById('fresh');
        fresh.focus();
        fresh.value = 'first';
        fresh.dispatchEvent(new Event('input', { bubbles: true }));
        const again = document.getElementById('again');
        again.value = 'different';
        again.dispatchEvent(new Event('input', { bubbles: true }));
        again.form.requestSubmit();
        """)
        try await Task.sleep(for: .milliseconds(50))
        let messages = try XCTUnwrap(listening?.heard)
        XCTAssertTrue(messages.contains { $0["kind"] as? String == "focus" })
        XCTAssertTrue(messages.contains { $0["needsAccount"] as? Bool == true })
        XCTAssertFalse(messages.contains { $0["kind"] as? String == "submit" })
    }

    func testChangeDoesNotOfferAHiddenNewPasswordOverTheVisibleCurrentOne() async throws {
        let web = try await load("""
        <form onsubmit="event.preventDefault()">
          <input autocomplete=username value="ada@example.test">
          <input id=old type=password autocomplete=current-password>
          <input id=fresh type=password autocomplete=new-password hidden>
        </form>
        """)
        try await page(web, """
        for (const id of ['old', 'fresh']) {
          const field = document.getElementById(id);
          field.value = id;
          field.dispatchEvent(new Event('input', { bubbles: true }));
        }
        document.querySelector('form').requestSubmit();
        """)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(try XCTUnwrap(listening).heard.contains { $0["kind"] as? String == "submit" })
    }

    func testNamelessChangeForgetsThePickAfterAnEditResetOrFieldReplacement() async throws {
        for change in [
            "old.dispatchEvent(new Event('input', { bubbles: true }))",
            "old.form.reset()",
            "old.replaceWith(old.cloneNode())",
            "fresh.replaceWith(fresh.cloneNode())",
        ] {
            let web = try await load("""
            <form onsubmit="event.preventDefault()">
              <input id=old type=password autocomplete=current-password>
              <input id=fresh type=password autocomplete=new-password>
            </form>
            """)
            try await page(web, "document.getElementById('old').focus()")
            let filled = try await search(web, "return window.__officeForms.fill('ada', 'previous', true)")
            XCTAssertEqual(filled as? Bool, true)
            try await page(web, """
            const old = document.getElementById('old'), fresh = document.getElementById('fresh');
            \(change);
            const current = document.getElementById('fresh');
            current.value = 'replacement';
            current.dispatchEvent(new Event('input', { bubbles: true }));
            current.form.requestSubmit();
            """)
            let sent = try await submitted()
            XCTAssertEqual(sent?["user"] as? String, "")
            XCTAssertEqual(sent?["updateOnly"] as? Bool, true)
        }
    }

    func testGenerationRechecksTheOriginalControlsAndSitePattern() async throws {
        for change in [
            "p.replaceWith(p.cloneNode())",
            "c.value = 'mine'",
            "p.pattern = '[0-9]+'",
            "p.addEventListener('input', () => c.type = 'text')",
        ] {
            let web = try await load("""
            <form><input autocomplete=username>
            <input id=p autocomplete=new-password type=password>
            <input id=c autocomplete=new-password type=password></form>
            """)
            try await page(web, "document.getElementById('p').focus()")
            try await Task.sleep(for: .milliseconds(50))
            let token = try XCTUnwrap(listening?.heard.compactMap { $0["generate"] as? String }.last)
            try await page(web, "let p = document.getElementById('p'), c = document.getElementById('c'); " + change)
            let filled = try await search(
                web,
                "return window.__officeForms.generate(token, 'synthetic-value')",
                ["token": token]
            )
            XCTAssertEqual(filled as? Bool, false)
            let exposed = try await page(web, "return document.getElementById('c').value === 'synthetic-value'")
            XCTAssertEqual(exposed as? Bool, false)
        }
    }

    private func load(_ html: String) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let heard = Heard()
        listening = heard
        configuration.userContentController.add(heard, contentWorld: Web.world, name: FormRelay.name)
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: FormRelay.script,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true,
                in: Web.world
            )
        )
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

    private func run(
        _ web: WKWebView,
        _ body: String,
        _ arguments: [String: Any],
        _ world: WKContentWorld
    ) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            web.callAsyncJavaScript(body, arguments: arguments, in: nil, in: world) { (result: Result<Any, Error>) in
                continuation.resume(with: result.map { $0 is NSNull ? nil : $0 })
            }
        }
    }

    private final class Heard: NSObject, WKScriptMessageHandler {
        private(set) var heard: [[String: Any]] = []

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? [String: Any] {
                heard.append(body)
            }
        }
    }

    private final class Loaded: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Void, Error>?
        private var done = false

        func wait() async throws {
            if done {
                return
            }
            try await withCheckedThrowingContinuation { self.continuation = $0 }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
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

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            done = true
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}
