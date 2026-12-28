import AppKit
import JavaScriptCore
import Network
import WebKit
import XCTest
@testable import Search

/// Extension clipboard fallback for framed/visible extension pages such as
/// Vimium's HUD frame (#2311). Never touches the Mac's general pasteboard.
@available(macOS 15.4, *)
@MainActor
final class ExtensionClipboardTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func page(inContent: Bool = false, prelude: String = "") throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript(#"""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis;
        top = \#(inContent ? "globalThis" : "{}");
        if (\#(inContent ? "true" : "false")) {
          location = { protocol: "https:", origin: "https://example.com", href: "https://example.com/" };
        }
        globalThis.nativeCalls = [];
        globalThis.nativeReply = { value: "from-mac-clipboard" };
        globalThis.webkitWriteBehavior = "notAllowed";
        globalThis.webkitReadBehavior = "notAllowed";
        globalThis.webkitWritten = [];
        globalThis.tokenVerifiedInCall = [];
        function makeErr(name, msg) { const e = new Error(msg); e.name = name; return e; }
        globalThis.navigator = {
          userAgent: "Mozilla/5.0 Chrome/130.0.0.0 Safari/537.36",
          clipboard: {
            writeText(text) {
              if (webkitWriteBehavior === "ok") { webkitWritten.push(text); return Promise.resolve(); }
              if (webkitWriteBehavior === "type") return Promise.reject(makeErr("TypeError", "bad"));
              return Promise.reject(makeErr("NotAllowedError", "No gesture"));
            },
            write(items) {
              if (webkitWriteBehavior === "ok") { webkitWritten.push("items:" + items.length); return Promise.resolve(); }
              return Promise.reject(makeErr("NotAllowedError", "No gesture"));
            },
            readText() {
              if (webkitReadBehavior === "ok") return Promise.resolve("from-webkit");
              if (webkitReadBehavior === "type") return Promise.reject(makeErr("TypeError", "bad"));
              return Promise.reject(makeErr("NotAllowedError", "No gesture"));
            },
          },
        };
        chrome.runtime.getManifest = () => ({ background: { service_worker: "worker.js" }, permissions: [] });
        chrome.runtime.sendNativeMessage = (app, message) => {
          nativeCalls.push(message);
          const token = message.args[message.args.length - 1];
          const verifier = globalThis[Symbol.for("search.ext.clipboardToken")];
          if (typeof verifier === "function") {
            const first = verifier(token);
            const second = verifier(token);
            tokenVerifiedInCall.push({ first, second });
          }
          return Promise.resolve(nativeReply);
        };
        """#)
        if !prelude.isEmpty { js.evaluateScript(prelude) }
        let full = ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0")
        let script = inContent ? ExtensionShims.contentShim(full) : full
        js.evaluateScript(script)
        XCTAssertNil(js.exception?.toString())
        return js
    }

    private func settle(_ js: JSContext, _ expression: String) -> String? {
        js.evaluateScript(#"""
        globalThis.out = undefined;
        (\#(expression)).then(
          (v) => { out = "ok:" + JSON.stringify(v); },
          (e) => { out = "err:" + (e && e.name || "") + ":" + (e && e.message || e); }
        );
        """#)
        for _ in 0..<80 { js.evaluateScript("void 0") }
        XCTAssertNil(js.exception?.toString())
        return js.evaluateScript("out")?.toString()
    }

    func testWriteTextFallsBackWithSingleUseTokenOnlyWhenWebKitDenies() throws {
        let js = try page()
        // When WebKit allows it directly, Search's native handler isn't called.
        js.evaluateScript("webkitWriteBehavior = 'ok';")
        XCTAssertEqual(settle(js, "navigator.clipboard.writeText('https://example.com')"), "ok:undefined")
        XCTAssertEqual(js.evaluateScript("webkitWritten[0]")?.toString(), "https://example.com")
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 0)

        // When WebKit refuses with NotAllowedError (hidden/framed page), fall back with a single-use token.
        js.evaluateScript("webkitWriteBehavior = 'notAllowed'; nativeReply = { value: null };")
        XCTAssertEqual(settle(js, "navigator.clipboard.writeText('https://example.com/yy')"), "ok:undefined")
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 1)
        XCTAssertEqual(js.evaluateScript("nativeCalls[0].api")?.toString(), "clipboard.writeText")
        XCTAssertEqual(js.evaluateScript("nativeCalls[0].args[0]")?.toString(), "https://example.com/yy")
        XCTAssertTrue(js.evaluateScript("typeof nativeCalls[0].args[1] === 'string' && nativeCalls[0].args[1].length > 0")?.toBool() ?? false)
        XCTAssertTrue(js.evaluateScript("tokenVerifiedInCall[0].first")?.toBool() ?? false)
        XCTAssertFalse(js.evaluateScript("tokenVerifiedInCall[0].second")?.toBool() ?? true)

        // Non-permission errors stay untouched.
        js.evaluateScript("webkitWriteBehavior = 'type';")
        XCTAssertTrue(try XCTUnwrap(settle(js, "navigator.clipboard.writeText('x')")).hasPrefix("err:TypeError:"))
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 1)

        // Native refusal rejects as NotAllowedError.
        js.evaluateScript("webkitWriteBehavior = 'notAllowed'; nativeReply = { error: 'Denied' };")
        XCTAssertEqual(settle(js, "navigator.clipboard.writeText('x')"), "err:NotAllowedError:Denied")
    }

    func testWritePlainTextItemFallsBackAndSkipsNonPlainItems() throws {
        let js = try page()
        js.evaluateScript("webkitWriteBehavior = 'notAllowed'; nativeReply = { value: null };")
        let plain = "[{ types: ['text/plain'], getType: () => Promise.resolve({ text: () => Promise.resolve('copied') }) }]"
        XCTAssertEqual(settle(js, "navigator.clipboard.write(\(plain))"), "ok:undefined")
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 1)
        XCTAssertEqual(js.evaluateScript("nativeCalls[0].args[0]")?.toString(), "copied")
        XCTAssertTrue(js.evaluateScript("tokenVerifiedInCall[0].first")?.toBool() ?? false)

        let image = "[{ types: ['image/png'], getType: () => Promise.resolve({}) }]"
        XCTAssertTrue(try XCTUnwrap(settle(js, "navigator.clipboard.write(\(image))")).hasPrefix("err:NotAllowedError:"))
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 1)
    }

    func testReadTextFallsBackWithSingleUseTokenWhenWebKitDenies() throws {
        let js = try page()
        js.evaluateScript("webkitReadBehavior = 'notAllowed'; nativeReply = { value: 'https://example.org' };")
        XCTAssertEqual(settle(js, "navigator.clipboard.readText()"), #"ok:"https://example.org""#)
        XCTAssertEqual(js.evaluateScript("nativeCalls[0].api")?.toString(), "clipboard.readText")
        XCTAssertTrue(js.evaluateScript("typeof nativeCalls[0].args[0] === 'string' && nativeCalls[0].args[0].length > 0")?.toBool() ?? false)
        XCTAssertTrue(js.evaluateScript("tokenVerifiedInCall[0].first")?.toBool() ?? false)

        js.evaluateScript("nativeReply = { error: 'Refused' };")
        XCTAssertEqual(settle(js, "navigator.clipboard.readText()"), "err:NotAllowedError:Refused")
    }

    /// A page with a DOM just big enough for execCommand("copy"): WebKit's
    /// answer is `webkitCopies`, a copy listener can be added, and a
    /// selected textarea can be the active element.
    private func copyPage(clipboardWrite: Bool, inContent: Bool = false) throws -> JSContext {
        try page(inContent: inContent, prelude: #"""
        chrome.runtime.getManifest = () => ({ background: { service_worker: "worker.js" },
          permissions: \#(clipboardWrite ? #"["clipboardWrite", "offscreen"]"# : #"["offscreen"]"#) });
        globalThis.webkitCopies = false;
        globalThis.addEventListener ||= () => {}; globalThis.removeEventListener ||= () => {};
        globalThis.execCalls = [];
        class DataTransfer {
          constructor() { this.store = {}; this.items = new DataTransferItemList(this); }
          // WebKit cleans text/html up on the way in.
          setData(type, value) { this.store[type] = type === "text/html" ? "cleaned" : String(value); }
          getData(type) { return this.store[type] ?? ""; }
          clearData(type) { if (type === undefined) this.store = {}; else delete this.store[type]; }
        }
        class DataTransferItemList {
          constructor(data) { this.data = data; }
          add(value, type) { if (typeof value === "string") this.data.store[type] = value; }
          get 0() { return { kind: "string", type: Object.keys(this.data.store)[0] }; }
          remove(at) { delete this.data.store[this[at].type]; }
          clear() { this.data.store = {}; }
        }
        class ClipboardEvent {
          constructor(type, init) { this.type = type; this.clipboardData = init.clipboardData; this.defaultPrevented = false; }
          preventDefault() { this.defaultPrevented = true; }
        }
        class Document {
          constructor() { this.listeners = []; this.activeElement = null; this.body = this; this.selection = ""; }
          addEventListener(type, f) { if (type === "copy") this.listeners.push(f); }
          dispatchEvent(event) { for (const f of this.listeners) f(event); return !event.defaultPrevented; }
          getSelection() { const text = this.selection; return { toString: () => text }; }
          execCommand(command) { execCalls.push(command); if (webkitCopies && globalThis.onWebKitCopy) onWebKitCopy(); return webkitCopies; }
        }
        Object.assign(globalThis, { DataTransfer, DataTransferItemList, ClipboardEvent, Document });
        globalThis.document = new Document();
        """#)
    }

    func testOffscreenExecCommandCopyFallsBackForClipboardWrite() throws {
        let js = try copyPage(clipboardWrite: true)
        js.evaluateScript("nativeReply = { value: null };")
        // As Paper Snapshot's offscreen document: a selected textarea.
        js.evaluateScript(#"document.activeElement = { value: "<paper snapshot>", selectionStart: 0, selectionEnd: 16 };"#)
        XCTAssertEqual(js.evaluateScript("document.execCommand('copy')")?.toBool(), true)
        for _ in 0..<20 { js.evaluateScript("void 0") }
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 1)
        XCTAssertEqual(js.evaluateScript("nativeCalls[0].api")?.toString(), "clipboard.writeText")
        XCTAssertEqual(js.evaluateScript("nativeCalls[0].args[0]")?.toString(), "<paper snapshot>")

        // A copy listener's text/plain wins over the selection.
        js.evaluateScript(#"""
        document.activeElement = null;
        document.selection = "selected words";
        document.addEventListener("copy", (e) => { e.clipboardData.setData("text/plain", "from listener"); e.preventDefault(); });
        """#)
        XCTAssertEqual(js.evaluateScript("document.execCommand('copy')")?.toBool(), true)
        for _ in 0..<20 { js.evaluateScript("void 0") }
        XCTAssertEqual(js.evaluateScript("nativeCalls[1].args[0]")?.toString(), "from listener")
    }

    /// Paper Snapshot's offscreen.js puts text/html alone, its own elements
    /// and all: it was dropped, and execCommand answered false.
    func testExecCommandCopyCarriesTheListenersHTMLAsWritten() throws {
        let js = try copyPage(clipboardWrite: true)
        js.evaluateScript("nativeReply = { value: null }; globalThis.markup = `<x-paper-html data-v=\"1\"><p style='color:red'>é</p><!-- kept --></x-paper-html>`; globalThis.puts = () => {};")
        js.evaluateScript(#"document.addEventListener("copy", (e) => { puts(e.clipboardData); e.preventDefault(); });"#)
        let copy = { (puts: String) -> Bool in
            js.evaluateScript("puts = (data) => { \(puts) };")
            let said = js.evaluateScript("document.execCommand('copy')")?.toBool() == true
            for _ in 0..<20 { js.evaluateScript("void 0") }
            return said
        }
        let last = { js.evaluateScript("(({ api, args }) => JSON.stringify([api, ...args.slice(0, -1)]))(nativeCalls[nativeCalls.length - 1])")?.toString() }
        XCTAssertTrue(copy("data.setData('text/html', markup)"))
        XCTAssertEqual(last(), js.evaluateScript("JSON.stringify(['clipboard.writeHTML', '', markup])")?.toString())
        XCTAssertEqual(js.evaluateScript("nativeCalls[0].args.length")?.toInt32(), 3, "The token goes last")
        XCTAssertTrue(copy("data.setData('text/html', markup); data.setData('text/plain', 'words')"))
        XCTAssertEqual(last(), js.evaluateScript("JSON.stringify(['clipboard.writeHTML', 'words', markup])")?.toString())
        XCTAssertTrue(copy("data.setData('Text/HTML', markup); data.clearData('text/html'); data.setData('text', 'words')"))
        XCTAssertEqual(last(), #"["clipboard.writeText","words"]"#)
        XCTAssertFalse(copy("data.setData('text/html', markup); data.clearData()"), "Nothing left to copy")
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 3)
        XCTAssertNil(js.exception?.toString())
    }

    /// Where WebKit does copy, it cleans the listener's HTML: what the
    /// extension wrote goes over it, and nothing else is touched.
    func testHTMLWebKitCopiedIsWrittenAgainAsWritten() throws {
        let js = try copyPage(clipboardWrite: true)
        js.evaluateScript(#"""
        nativeReply = { value: null }; webkitCopies = true;
        const seers = new Set();
        globalThis.addEventListener = (type, f) => { if (type === "copy") seers.add(f); };
        globalThis.removeEventListener = (type, f) => { seers.delete(f); };
        globalThis.puts = () => {}; globalThis.prevents = true;
        document.addEventListener("copy", (e) => { puts(e.clipboardData); if (prevents) e.preventDefault(); });
        """#)
        // WebKit's own dispatch, from inside its execCommand.
        js.evaluateScript(#"""
        globalThis.onWebKitCopy = () => {
          const event = new ClipboardEvent("copy", { clipboardData: new DataTransfer() });
          seers.forEach((f) => f(event)); document.dispatchEvent(event);
        };
        """#)
        let copy = { (puts: String) -> Int32 in
            js.evaluateScript("nativeCalls.length = 0; puts = (data) => { \(puts) };")
            XCTAssertEqual(js.evaluateScript("document.execCommand('copy')")?.toBool(), true)
            for _ in 0..<20 { js.evaluateScript("void 0") }
            return js.evaluateScript("nativeCalls.length")?.toInt32() ?? -1
        }
        XCTAssertEqual(copy("data.setData('text/html', '<x-paper-html><!-- kept --></x-paper-html>'); data.setData('text/plain', 'words')"), 1)
        XCTAssertEqual(js.evaluateScript("JSON.stringify([nativeCalls[0].api, ...nativeCalls[0].args.slice(0, -1)])")?.toString(),
                       #"["clipboard.writeHTML","words","<x-paper-html><!-- kept --></x-paper-html>"]"#)
        XCTAssertEqual(copy("data.setData('text/plain', 'words')"), 0, "Text WebKit copied is right already")
        XCTAssertEqual(copy("data.setData('text/html', '<b>x</b>'); data.setData('web/custom', '1')"), 0, "Another type would be lost")
        XCTAssertEqual(copy("data.setData('text/html', '<b>x</b>'); data.items.add('1', 'web/custom')"), 0, "Nor one put in through items")
        XCTAssertEqual(copy("data.setData('text/html', '<b>x</b>'); data.items.add({})"), 0, "Nor a file")
        XCTAssertEqual(copy("data.items.add('<x-paper-html></x-paper-html>', 'text/html')"), 1)
        XCTAssertEqual(js.evaluateScript("nativeCalls[0].args[1]")?.toString(), "<x-paper-html></x-paper-html>")
        for out in ["remove(0)", "clear()"] {
            XCTAssertEqual(copy("data.setData('text/html', '<b>x</b>'); data.items.\(out); data.setData('text/plain', 'words')"), 0, "HTML taken out again isn't written")
        }
        js.evaluateScript("prevents = false;")
        XCTAssertEqual(copy("data.setData('text/html', '<b>x</b>')"), 0, "Not prevented: WebKit copied the selection instead")
        XCTAssertEqual(js.evaluateScript("seers.size")?.toInt32(), 0)
        XCTAssertNil(js.exception?.toString())
    }

    func testExecCommandCopyOfHTMLNeedsClipboardWriteToo() throws {
        for js in [try copyPage(clipboardWrite: false), try copyPage(clipboardWrite: true, inContent: true)] {
            js.evaluateScript(#"document.addEventListener("copy", (e) => { e.clipboardData.setData("text/html", "<b>x</b>"); e.preventDefault(); });"#)
            XCTAssertEqual(js.evaluateScript("document.execCommand('copy')")?.toBool(), false)
            for _ in 0..<20 { js.evaluateScript("void 0") }
            XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 0)
        }
    }

    func testHTMLIsWrittenAsHTMLUnderTheTextsOwnGate() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("before", forType: .string)
        let owner = Extensions.shared
        let id = "test-html-\(UUID().uuidString)"
        let html = "<x-paper-html data-v=\"1\"><p>é</p><!-- kept --></x-paper-html>"
        let saved = (owner.pageTouched, owner.pageTouchedView)
        owner.pageTouched = nil
        owner.pageTouchedView = nil
        defer {
            (owner.pageTouched, owner.pageTouchedView) = saved
            ExtensionShims.forgetClipboard(id, in: owner)
        }
        // No permission, no gesture: refused, and the clipboard left alone.
        do {
            try await ExtensionShims.writeClipboard("", html: html, id: id, token: "t", hasWritePermission: false,
                                                    activeShy: false, owner: owner, to: board) { _, _, _ in true }
            XCTFail("HTML must pass the same gate as text")
        } catch {}
        XCTAssertEqual(board.string(forType: .string), "before")
        XCTAssertNil(board.string(forType: .html))

        try await ExtensionShims.writeClipboard("", html: html, id: id, token: "", hasWritePermission: true,
                                                activeShy: false, owner: owner, to: board) { _, _, _ in false }
        XCTAssertEqual(board.string(forType: .html), "<meta charset='utf-8'>" + html)
        XCTAssertNil(board.string(forType: .string), "HTML alone: no empty text beside it")

        try await ExtensionShims.writeClipboard("words", html: html, id: id, token: "", hasWritePermission: true,
                                                activeShy: true, owner: owner, to: board) { _, _, _ in false }
        XCTAssertEqual(board.string(forType: .html), "<meta charset='utf-8'>" + html)
        XCTAssertEqual(board.string(forType: .string), "words")
        XCTAssertNotNil(board.data(forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType")), "A private page's copy stays marked")

        try await ExtensionShims.writeClipboard("plain", id: id, token: "", hasWritePermission: true,
                                                activeShy: false, owner: owner, to: board) { _, _, _ in false }
        XCTAssertNil(board.string(forType: .html), "Nothing of the copy before is left")
    }

    func testExecCommandLeftAloneWhenWebKitCopiesOrNothingToCopy() throws {
        let js = try copyPage(clipboardWrite: true)
        js.evaluateScript("webkitCopies = true;")
        XCTAssertEqual(js.evaluateScript("document.execCommand('copy')")?.toBool(), true)
        js.evaluateScript("webkitCopies = false;")
        // Nothing selected and no listener: WebKit's false stands.
        XCTAssertEqual(js.evaluateScript("document.execCommand('copy')")?.toBool(), false)
        // Other commands are WebKit's alone.
        js.evaluateScript("document.selection = 'chosen';")
        XCTAssertEqual(js.evaluateScript("document.execCommand('bold')")?.toBool(), false)
        for _ in 0..<20 { js.evaluateScript("void 0") }
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 0)
    }

    func testExecCommandCopyNotBridgedWithoutClipboardWriteOrInContentScripts() throws {
        for js in [try copyPage(clipboardWrite: false), try copyPage(clipboardWrite: true, inContent: true)] {
            js.evaluateScript("document.selection = 'page text';")
            XCTAssertEqual(js.evaluateScript("document.execCommand('copy')")?.toBool(), false)
            for _ in 0..<20 { js.evaluateScript("void 0") }
            XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 0)
        }
    }

    func testCopyListenerThatCopiesAgainDoesNotLoop() throws {
        let js = try copyPage(clipboardWrite: true)
        js.evaluateScript("nativeReply = { value: null };")
        js.evaluateScript(#"""
        document.addEventListener("copy", (e) => { document.execCommand("copy"); e.clipboardData.setData("text/plain", "once"); e.preventDefault(); });
        """#)
        XCTAssertEqual(js.evaluateScript("document.execCommand('copy')")?.toBool(), true)
        for _ in 0..<20 { js.evaluateScript("void 0") }
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 1)
        XCTAssertEqual(js.evaluateScript("execCalls.length")?.toInt32(), 2)
    }

    func testContentScriptsDoNotPatchNavigatorClipboard() throws {
        let js = try page(inContent: true)
        js.evaluateScript("webkitWriteBehavior = 'notAllowed';")
        XCTAssertTrue(try XCTUnwrap(settle(js, "navigator.clipboard.writeText('x')")).hasPrefix("err:NotAllowedError:"))
        XCTAssertEqual(js.evaluateScript("nativeCalls.length")?.toInt32(), 0)
    }

    func testHiddenPagesCannotUsePageTouchedAndGestureIsConsumedOnce() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("user-copied-with-cmd-c", forType: .string)

        let owner = Extensions.shared
        let id = "test-vimium-write-\(UUID().uuidString)"
        let tabA = WKWebView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let tabB = WKWebView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let savedTouch = owner.pageTouched
        let savedView = owner.pageTouchedView
        defer {
            owner.pageTouched = savedTouch
            owner.pageTouchedView = savedView
            ExtensionShims.forgetClipboard(id, in: owner)
        }

        // User just pressed ⌘C in tabA.
        owner.pageTouched = Date()
        owner.pageTouchedView = tabA

        // 1. Background page or offscreen document (token not present in tabA's frames): refused,
        //    and clipboard stays untouched.
        do {
            try await ExtensionShims.writeClipboard(
                "hijacked", id: id, token: "bg-token", hasWritePermission: false,
                activeShy: false, owner: owner, to: board
            ) { web, token, embeddedOnly in
                XCTAssertTrue(web === tabA)
                XCTAssertTrue(embeddedOnly)
                return token == "hud-in-tabA"
            }
            XCTFail("Background/offscreen page must not use pageTouched")
        } catch {}
        XCTAssertEqual(board.string(forType: .string), "user-copied-with-cmd-c")
        XCTAssertNotNil(owner.pageTouched, "Refused background call must not consume tabA's gesture")

        // 2. Extension frame in a different tab (tabB): refused because pageTouchedView is tabA.
        owner.pageTouchedView = tabB
        do {
            try await ExtensionShims.writeClipboard(
                "wrong-tab", id: id, token: "hud-in-tabA", hasWritePermission: false,
                activeShy: false, owner: owner, to: board
            ) { web, _, _ in web === tabA }
            XCTFail("Frame in another tab must not use tabB's gesture")
        } catch {}
        XCTAssertEqual(board.string(forType: .string), "user-copied-with-cmd-c")

        // 3. Extension's own frame inside the touched tab (tabA): succeeds and consumes gesture.
        owner.pageTouched = Date()
        owner.pageTouchedView = tabA
        try await ExtensionShims.writeClipboard(
            "https://example.com/yy", id: id, token: "hud-in-tabA", hasWritePermission: false,
            activeShy: false, owner: owner, to: board
        ) { web, token, embeddedOnly in
            web === tabA && token == "hud-in-tabA" && embeddedOnly
        }
        XCTAssertEqual(board.string(forType: .string), "https://example.com/yy")
        XCTAssertNil(owner.pageTouched, "Gesture must be consumed once spent")
        XCTAssertNil(owner.pageTouchedView)

        // 4. A second write immediately after without a new real key/click is refused.
        do {
            try await ExtensionShims.writeClipboard(
                "second-write", id: id, token: "hud-in-tabA-2", hasWritePermission: false,
                activeShy: false, owner: owner, to: board
            ) { _, _, _ in true }
            XCTFail("Spent gesture must not authorize a second write")
        } catch {}
        XCTAssertEqual(board.string(forType: .string), "https://example.com/yy")

        // 5. With clipboardWrite permission: allowed even without a gesture (e.g. offscreen document).
        try await ExtensionShims.writeClipboard(
            "https://permitted.example", id: id, token: "", hasWritePermission: true,
            activeShy: false, owner: owner, to: board
        ) { _, _, _ in false }
        XCTAssertEqual(board.string(forType: .string), "https://permitted.example")

        // 6. Private-tab write marks pasteboard entry transient.
        try await ExtensionShims.writeClipboard(
            "https://private.example", id: id, token: "", hasWritePermission: true,
            activeShy: true, owner: owner, to: board
        ) { _, _, _ in false }
        XCTAssertNotNil(board.data(forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType")))
    }

    func testReadConsumesGestureAndPreExistingClipboardReadStillAsksOnce() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("https://pasted.example", forType: .string)

        let owner = Extensions.shared
        let id = "test-vimium-read-\(UUID().uuidString)"
        let tabA = WKWebView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        let savedTouch = owner.pageTouched
        let savedView = owner.pageTouchedView
        defer {
            owner.pageTouched = savedTouch
            owner.pageTouchedView = savedView
            ExtensionShims.forgetClipboard(id, in: owner)
        }

        // Pre-existing extension installed BEFORE Search warned about clipboardRead:
        // item.permissions lacks "search:clipboardRead", so hasApprovedClipboardRead is false.
        var installed = [Installed(
            id: id, name: "OldExt", version: "1.0", enabled: true, fromStore: true,
            permissions: ["tabs"]
        )]
        XCTAssertFalse(ExtensionShims.hasApprovedClipboardRead(id, installed: installed, defaults: owner.defaults))
        XCTAssertEqual(
            Extensions.unasked(["tabs", "search:clipboardRead"], had: ["tabs"]),
            ["tabs"],
            "Pre-existing clipboardRead must not appear as an update escalation"
        )

        // Hidden page (token not in tabA's frame): refused without prompting.
        owner.pageTouched = Date()
        owner.pageTouchedView = tabA
        var prompts = 0
        do {
            _ = try await ExtensionShims.readClipboard(
                id: id, token: "offscreen-token",
                hasApprovedRead: ExtensionShims.hasApprovedClipboardRead(id, installed: installed, defaults: owner.defaults),
                owner: owner, from: board,
                claimInWeb: { _, token, _ in token == "hud-token" }
            ) { prompts += 1; return true }
            XCTFail("Hidden page must not read clipboard using pageTouched")
        } catch {}
        XCTAssertEqual(prompts, 0)

        // Framed page inside tabA: consumes gesture and asks once; denial is remembered for this run.
        do {
            _ = try await ExtensionShims.readClipboard(
                id: id, token: "hud-token",
                hasApprovedRead: ExtensionShims.hasApprovedClipboardRead(id, installed: installed, defaults: owner.defaults),
                owner: owner, from: board,
                claimInWeb: { web, token, embeddedOnly in web === tabA && token == "hud-token" && embeddedOnly }
            ) { prompts += 1; return false }
            XCTFail("Expected refusal when user denies")
        } catch {}
        XCTAssertEqual(prompts, 1)
        XCTAssertNil(owner.pageTouched, "Gesture must be consumed even when user denies")

        // Reset refusal, grant once on a fresh gesture: succeeds and consumes gesture.
        ExtensionShims.forgetClipboard(id, in: owner)
        prompts = 0
        owner.pageTouched = Date()
        owner.pageTouchedView = tabA
        let first = try await ExtensionShims.readClipboard(
            id: id, token: "hud-token-1",
            hasApprovedRead: ExtensionShims.hasApprovedClipboardRead(id, installed: installed, defaults: owner.defaults),
            owner: owner, from: board,
            claimInWeb: { web, token, embeddedOnly in web === tabA && token == "hud-token-1" && embeddedOnly }
        ) { prompts += 1; return true }
        XCTAssertEqual(first, "https://pasted.example")
        XCTAssertEqual(prompts, 1)
        XCTAssertNil(owner.pageTouched, "One keypress must not allow repeated reads")

        // Immediate second read with no new keypress must fail even after one-time consent.
        do {
            _ = try await ExtensionShims.readClipboard(
                id: id, token: "hud-token-2",
                hasApprovedRead: ExtensionShims.hasApprovedClipboardRead(id, installed: installed, defaults: owner.defaults),
                owner: owner, from: board,
                claimInWeb: { _, _, _ in true }
            ) { prompts += 1; return true }
            XCTFail("Second read without a fresh gesture must be refused")
        } catch {}

        // Fresh keypress succeeds without prompting again.
        owner.pageTouched = Date()
        owner.pageTouchedView = tabA
        let second = try await ExtensionShims.readClipboard(
            id: id, token: "hud-token-3",
            hasApprovedRead: ExtensionShims.hasApprovedClipboardRead(id, installed: installed, defaults: owner.defaults),
            owner: owner, from: board,
            claimInWeb: { web, token, embeddedOnly in web === tabA && token == "hud-token-3" && embeddedOnly }
        ) { prompts += 1; return false }
        XCTAssertEqual(second, "https://pasted.example")
        XCTAssertEqual(prompts, 1)

        // Newly installed extension that approved "search:clipboardRead" at install time:
        // reads directly without prompting.
        installed[0].permissions.append("search:clipboardRead")
        XCTAssertTrue(ExtensionShims.hasApprovedClipboardRead(id, installed: installed, defaults: owner.defaults))
        let approved = try await ExtensionShims.readClipboard(
            id: id, token: "",
            hasApprovedRead: ExtensionShims.hasApprovedClipboardRead(id, installed: installed, defaults: owner.defaults),
            owner: owner, from: board,
            claimInWeb: { _, _, _ in false }
        ) { prompts += 1; return false }
        XCTAssertEqual(approved, "https://pasted.example")
        XCTAssertEqual(prompts, 1)
    }

    func testChildFramesInspectsRealWebKitIframeTree() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let queue = DispatchQueue(label: "test-clip-frames")
        let port: UInt16 = await withCheckedContinuation { cont in
            var resumed = false
            listener.stateUpdateHandler = { state in
                if case .ready = state, !resumed, let p = listener.port?.rawValue {
                    resumed = true
                    cont.resume(returning: p)
                }
            }
            listener.newConnectionHandler = { conn in
                conn.start(queue: queue)
                conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                    let req = String(data: data ?? Data(), encoding: .utf8) ?? ""
                    let path = req.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                    let body = path == "/host"
                        ? "<!doctype html><iframe src='http://localhost:\(listener.port!.rawValue)/child'></iframe>"
                        : "<!doctype html><script>const s=new Set(['tok-1']);Object.defineProperty(globalThis,Symbol.for('search.ext.clipboardToken'),{value:(t)=>s.delete(t)});</script>"
                    let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                    conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
                }
            }
            listener.start(queue: queue)
        }
        defer { listener.cancel() }

        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        wv.load(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/host")!))
        var frames: [WKFrameInfo] = []
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(50))
            frames = await ExtensionShims.childFrames(of: wv, matchingExtension: nil)
            if !frames.isEmpty { break }
        }
        XCTAssertEqual(frames.count, 1)
        // Extension-only filter rejects ordinary http child frames.
        let extFrames = await ExtensionShims.childFrames(of: wv, matchingExtension: "localhost")
        XCTAssertTrue(extFrames.isEmpty)
    }
}
