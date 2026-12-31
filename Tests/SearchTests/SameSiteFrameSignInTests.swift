import JavaScriptCore
import XCTest
@testable import Search

/// Same-site cross-origin sign-in frames (such as idmsa.apple.com inside
/// appstoreconnect.apple.com or account.apple.com, #2320): strict HTTPS and
/// ancestor validation, no cross-origin DOM access, and isolated fill.
@MainActor
final class SameSiteFrameSignInTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private let suffix: (String) -> Bool = { s in
        ["com", "co.uk", "org", "github.io"].contains(s)
    }

    /// A same-site sign-in frame is offered by its own host, so a box there
    /// that only might be a sign-in never gets the page's own accounts; a
    /// payment frame's host, or none, leaves the page's.
    func testAccountsAreLookedUpByTheSignInFramesOwnHost() {
        XCTAssertEqual(FormRelay.accountsHost(page: "appstoreconnect.apple.com", frame: "idmsa.apple.com", signInFrame: true),
                       "idmsa.apple.com")
        XCTAssertEqual(FormRelay.accountsHost(page: "appstoreconnect.apple.com", frame: "IDMSA.apple.com", signInFrame: true),
                       "idmsa.apple.com")
        XCTAssertEqual(FormRelay.accountsHost(page: "shop.example.com", frame: "js.stripe.com", signInFrame: false),
                       "shop.example.com")
        XCTAssertEqual(FormRelay.accountsHost(page: "example.com", frame: nil, signInFrame: true), "example.com")
        XCTAssertEqual(FormRelay.accountsHost(page: "example.com", frame: "", signInFrame: true), "example.com")
    }

    /// After a pick, the list comes back for one move only: from the name to
    /// the password box after it, in the same page or frame.
    func testAPickedNameBringsTheListBackForItsPasswordBoxAlone() {
        let frame = "https://idmsa.apple.com"
        func back(_ from: (Bool, String), _ passwords: Bool, _ name: Bool, _ code: Bool, _ to: String) -> Bool {
            Browser.passwordAfterName(from: (from.0, from.1), to: (passwords, name, code, to))
        }
        XCTAssertTrue(back((true, frame), true, false, false, frame))
        XCTAssertTrue(back((true, "page"), true, false, false, "page"))
        XCTAssertFalse(back((true, "page"), true, false, false, frame), "a frame's box isn't the page's next step")
        XCTAssertFalse(back((true, frame), true, false, false, "page"))
        XCTAssertFalse(back((false, frame), true, false, false, frame), "a password just filled")
        XCTAssertFalse(back((true, frame), true, true, false, frame), "still the name")
        XCTAssertFalse(back((true, frame), false, false, true, frame), "a code's box")
    }

    func testSameSiteFrameAllowsAppleSignInIframesAndBlocksAttacks() {
        let asc = URL(string: "https://appstoreconnect.apple.com/apps")!
        let account = URL(string: "https://account.apple.com/")!

        XCTAssertTrue(FormRelay.sameSiteFrame(
            scheme: "https", host: "idmsa.apple.com", as: asc,
            ancestors: ["https://appstoreconnect.apple.com"], isSuffix: suffix
        ))
        XCTAssertTrue(FormRelay.sameSiteFrame(
            scheme: "https", host: "idmsa.apple.com", as: account,
            ancestors: ["https://account.apple.com"], isSuffix: suffix
        ))
        // Multi-level same-site nesting is allowed when every ancestor is same-site HTTPS.
        XCTAssertTrue(FormRelay.sameSiteFrame(
            scheme: "https", host: "idmsa.apple.com", as: asc,
            ancestors: ["https://auth.apple.com", "https://appstoreconnect.apple.com"], isSuffix: suffix
        ))

        // Sandwich attack: A -> evil.com -> A must be rejected.
        XCTAssertFalse(FormRelay.sameSiteFrame(
            scheme: "https", host: "idmsa.apple.com", as: asc,
            ancestors: ["https://evil.com", "https://appstoreconnect.apple.com"], isSuffix: suffix
        ))

        // Cross-site and lookalike hosts must be rejected.
        XCTAssertFalse(FormRelay.sameSiteFrame(
            scheme: "https", host: "evil-apple.com", as: asc,
            ancestors: ["https://appstoreconnect.apple.com"], isSuffix: suffix
        ))
        XCTAssertFalse(FormRelay.sameSiteFrame(
            scheme: "https", host: "apple.com.evil.com", as: asc,
            ancestors: ["https://appstoreconnect.apple.com"], isSuffix: suffix
        ))

        // Public-suffix siblings must never match.
        let ukA = URL(string: "https://a.co.uk/login")!
        XCTAssertFalse(FormRelay.sameSiteFrame(
            scheme: "https", host: "b.co.uk", as: ukA,
            ancestors: ["https://a.co.uk"], isSuffix: suffix
        ))
        let ghA = URL(string: "https://alice.github.io/")!
        XCTAssertFalse(FormRelay.sameSiteFrame(
            scheme: "https", host: "bob.github.io", as: ghA,
            ancestors: ["https://alice.github.io"], isSuffix: suffix
        ))

        // HTTP page, HTTP frame, or HTTP ancestor must be rejected.
        let httpAsc = URL(string: "http://appstoreconnect.apple.com/apps")!
        XCTAssertFalse(FormRelay.sameSiteFrame(
            scheme: "https", host: "idmsa.apple.com", as: httpAsc,
            ancestors: ["http://appstoreconnect.apple.com"], isSuffix: suffix
        ))
        XCTAssertFalse(FormRelay.sameSiteFrame(
            scheme: "http", host: "idmsa.apple.com", as: asc,
            ancestors: ["https://appstoreconnect.apple.com"], isSuffix: suffix
        ))
        XCTAssertFalse(FormRelay.sameSiteFrame(
            scheme: "https", host: "idmsa.apple.com", as: asc,
            ancestors: ["http://auth.apple.com", "https://appstoreconnect.apple.com"], isSuffix: suffix
        ))

        // Empty ancestors list must be rejected on initial focus messages.
        XCTAssertFalse(FormRelay.sameSiteFrame(
            scheme: "https", host: "idmsa.apple.com", as: asc,
            ancestors: [], isSuffix: suffix
        ))
    }

    private func runFormsInIframe(origin: String, ancestors: [String]) throws -> JSContext {
        let js = try XCTUnwrap(JSContext())
        js.exceptionHandler = { _, error in XCTFail("JS error: \(error?.toString() ?? "?")") }
        let url = try XCTUnwrap(URL(string: origin))
        let proto = (url.scheme ?? "https") + ":"
        let host = url.host ?? ""
        let ancestorJSON = String(data: try JSONSerialization.data(withJSONObject: ancestors), encoding: .utf8)!
        js.evaluateScript(#"""
        var window = this;
        var globalThis = this;
        var top = {};
        var parent = top;
        var frameElementAccesses = 0;
        Object.defineProperty(window, 'frameElement', {
          get() { frameElementAccesses++; throw new Error('Blocked a frame'); }
        });
        var location = {
          protocol: '\#(proto)',
          hostname: '\#(host)',
          origin: '\#(origin)',
          href: '\#(origin)/signin',
          ancestorOrigins: \#(ancestorJSON)
        };
        function URL(s) {
          var m = /^([a-z]+:)\/\/([^\/:]+)/i.exec(s);
          if (!m) throw new TypeError('bad url');
          this.protocol = m[1].toLowerCase();
          this.hostname = m[2].toLowerCase();
        }
        var posted = [];
        window.webkit = { messageHandlers: { officeForms: { postMessage(m) { posted.push(m); } } } };
        var isSecureContext = true;
        var crypto = { randomUUID: () => 'uuid-1' };
        function setTimeout() { return 0; }
        function clearTimeout() {}
        function requestAnimationFrame() { return 0; }
        function MutationObserver() { this.observe = function () {}; this.disconnect = function () {}; }
        var Node = { DOCUMENT_POSITION_FOLLOWING: 4, DOCUMENT_POSITION_PRECEDING: 2 };
        function getComputedStyle() {
          return { opacity: '1', visibility: 'visible', overflowX: 'visible', overflowY: 'visible',
                   webkitTextSecurity: 'none', getPropertyValue() { return 'none'; },
                   paddingLeft: '0', paddingTop: '0' };
        }
        var scrollX = 0, scrollY = 0;
        function makeInput(type, name, autocomplete) {
          var el = {
            tagName: 'INPUT', nodeType: 1, type: type, name: name, id: name, value: '',
            isConnected: true, readOnly: false, disabled: false, maxLength: -1,
            attrs: { type: type, name: name, autocomplete: autocomplete || '' },
            getAttribute(k) { return this.attrs[k] || null; },
            hasAttribute(k) { return !!this.attrs[k]; },
            getBoundingClientRect() { return { left: 12, top: 24, right: 212, bottom: 56, width: 200, height: 32 }; },
            closest(sel) { return sel === 'form' ? form : null; },
            compareDocumentPosition(other) { return this === userBox && other === passBox ? 4 : 2; },
            dispatchEvent() {},
            focus() {},
            parentElement: null,
            getRootNode() { return document; },
            labels: []
          };
          return el;
        }
        var userBox = makeInput('email', 'account_name_text_field', 'username');
        var passBox = makeInput('password', 'password_text_field', 'current-password');
        var form = { querySelectorAll() { return [userBox, passBox]; } };
        userBox.form = form;
        passBox.form = form;
        var HTMLInputElement = { prototype: Object.defineProperty({}, 'value', {
          get() { return this._v || ''; },
          set(v) { this._v = v; }
        }) };
        function Event(t) { this.type = t; }
        var document = {
          readyState: 'complete',
          activeElement: userBox,
          documentElement: { scrollWidth: 800, clientWidth: 800, scrollHeight: 600, clientHeight: 600 },
          hasFocus() { return true; },
          querySelectorAll(sel) {
            if (sel.indexOf('password') >= 0) return [passBox];
            return [userBox, passBox];
          },
          addEventListener() {},
        };
        window.addEventListener = function () {};
        """#)
        js.evaluateScript(FormRelay.script)
        return js
    }

    func testFormsScriptRunsInSameSiteHttpsIframeWithoutTouchingFrameElement() throws {
        let js = try runFormsInIframe(
            origin: "https://idmsa.apple.com",
            ancestors: ["https://appstoreconnect.apple.com"]
        )
        XCTAssertEqual(js.evaluateScript("frameElementAccesses")?.toInt32(), 0,
                       "Cross-origin same-site frame must never touch frameElement")
        XCTAssertEqual(js.evaluateScript("typeof window.__officeForms")?.toString(), "object")
        XCTAssertEqual(js.evaluateScript("posted.length")?.toInt32(), 1)
        XCTAssertEqual(js.evaluateScript("posted[0].kind")?.toString(), "focus")
        XCTAssertEqual(js.evaluateScript("posted[0].ancestors[0]")?.toString(), "https://appstoreconnect.apple.com")
        XCTAssertEqual(js.evaluateScript("posted[0].rect.x")?.toDouble(), 12)
        XCTAssertEqual(js.evaluateScript("posted[0].rect.y")?.toDouble(), 24)
        XCTAssertTrue(js.evaluateScript("posted[0].passwords")?.toBool() ?? false)
        XCTAssertTrue(js.evaluateScript("posted[0].codeFieldID === null")?.toBool() ?? false)

        // As the relay gets it: the card and contact keys are there, null, and
        // aren't taken for a card's or a contact's box (#2920).
        let body = try XCTUnwrap(js.evaluateScript("posted[0]")?.toDictionary() as? [String: Any])
        XCTAssertTrue(body["card"] is NSNull)
        XCTAssertTrue(body["contact"] is NSNull)
        XCTAssertFalse(FormRelay.asksForMore(body))
        for key in ["card", "contact"] {
            XCTAssertTrue(FormRelay.asksForMore(body.merging([key: "number"]) { $1 }), "a frame can't ask for a \(key)")
        }
        XCTAssertFalse(FormRelay.asksForMore([:]))

        // Filling inside the iframe writes directly to its inputs.
        XCTAssertTrue(js.evaluateScript("window.__officeForms.fill('user@apple.com', 's3cret')")?.toBool() ?? false)
        XCTAssertEqual(js.evaluateScript("userBox._v")?.toString(), "user@apple.com")
        XCTAssertEqual(js.evaluateScript("passBox._v")?.toString(), "s3cret")
    }

    func testFormsScriptSkipsCrossSiteSandwichedAndHttpIframes() throws {
        for (origin, ancestors) in [
            ("https://evil.com", ["https://appstoreconnect.apple.com"]),
            ("https://idmsa.apple.com", ["https://evil.com", "https://appstoreconnect.apple.com"]),
            ("http://idmsa.apple.com", ["https://appstoreconnect.apple.com"]),
            ("https://idmsa.apple.com", ["http://appstoreconnect.apple.com"]),
        ] {
            let js = try runFormsInIframe(origin: origin, ancestors: ancestors)
            XCTAssertEqual(js.evaluateScript("frameElementAccesses")?.toInt32(), 0, origin)
            XCTAssertEqual(js.evaluateScript("typeof window.__officeForms")?.toString(), "undefined", origin)
            XCTAssertEqual(js.evaluateScript("posted.length")?.toInt32(), 0, origin)
        }
    }
}
