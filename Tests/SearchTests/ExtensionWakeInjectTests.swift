import JavaScriptCore
import XCTest
@testable import Search

/// A worker WebKit put to sleep and started again runs its start-up code
/// again. Bitwarden's injects its 1.8 MB autofill script into every frame of
/// every tab each time, and every copy stayed in the page, counted against
/// Search: 7.6 GB in a tab left open for a day (#2066). For its first half
/// minute, a worker started again skips a frame whose document already ran
/// the same files from this load of the extension. A click, another document,
/// another load or a later call still runs them.
@available(macOS 15.4, *)
final class ExtensionWakeInjectTests: XCTestCase {
    private let machine = JSVirtualMachine()!
    private var pages: JSContext!

    override func setUp() {
        super.setUp()
        // The open pages, which outlive every worker: a frame each, its
        // document, and the extension's own world in that document.
        pages = JSContext(virtualMachine: machine)
        pages.evaluateScript(#"""
        var frames = { 0: { doc: 1, world: {} }, 7: { doc: 1, world: {} } };
        var sent = [];
        var state = { load: "load-1" };
        var callIn = (world, source, args) => new Function("globalThis", "return (" + source + ")")(world).apply(null, args);
        var navigate = (id) => { frames[id].doc++; frames[id].world = {}; };
        """#)
    }

    /// A worker as WebKit starts it, the whole shim in front of it.
    private func worker() throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext(virtualMachine: machine))
        for name in ["frames", "sent", "callIn", "state"] {
            js.setObject(
                pages.objectForKeyedSubscript(name),
                forKeyedSubscript: name as NSString
            )
        }
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript(#"""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        const clicks = new Set();
        chrome.extension = { getBackgroundPage: () => globalThis };
        chrome.tabs = {};
        chrome.action = { onClicked: { addListener: (f) => clicks.add(f), removeListener: (f) => clicks.delete(f), hasListener: (f) => clicks.has(f) } };
        globalThis.click = () => [...clicks].forEach((f) => f({ id: 1 }));
        globalThis.used = false;
        chrome.runtime.sendNativeMessage = (app, message) => {
          if (message.api === "scripting.repeat") return Promise.resolve({ value: used ? null : state.load });
          return Promise.resolve({ value: false });
        };
        // WebKit's: a function runs in each frame's own world and answers;
        // files are sent, an answer for each file in each frame.
        chrome.scripting = {
          executeScript(details) {
            const ids = details.target.frameIds || (details.target.allFrames ? Object.keys(frames).map(Number) : [0]);
            if (details.func) return Promise.resolve(ids.map((id) => ({ frameId: id, documentId: "doc" + frames[id].doc,
              result: callIn(frames[id].world, details.func.toString(), details.args || []) })));
            sent.push({ frames: ids, files: details.files.join(",") });
            return Promise.resolve(ids.flatMap((id) => details.files.map((f) => ({ frameId: id,
              result: f === "search-guard.js" ? "__search-guard__" : "ran " + f }))));
          }
        };
        globalThis.answer = null;
        globalThis.inject = (target) => chrome.scripting.executeScript({ target, files: ["content/bootstrap-autofill-overlay.js"] })
          .then((r) => { answer = JSON.stringify(r); }, (e) => { answer = "error " + e.message; });
        """#)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        return js
    }

    private func drain(_ js: JSContext) {
        for _ in 0..<40 {
            js.evaluateScript("void 0")
        }
        XCTAssertNil(js.exception?.toString())
    }

    private func sent() -> String {
        pages.evaluateScript("JSON.stringify(sent)")?.toString() ?? ""
    }
    private func clearSent() {
        pages.evaluateScript("sent.length = 0")
    }

    func testAWorkerStartedAgainDoesNotSendAFrameFilesItsDocumentRan() throws {
        let first = try worker()
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] }); inject({ tabId: 1, frameIds: [7] });")
        drain(first)
        XCTAssertEqual(
            sent(),
            #"[{"frames":[0],"files":"search-guard.js,content/bootstrap-autofill-overlay.js"},{"frames":[7],"files":"search-guard.js,content/bootstrap-autofill-overlay.js"}]"#,
            "the first start sends them to every frame"
        )
        XCTAssertEqual(
            first.evaluateScript("answer")?.toString(),
            #"[{"frameId":7,"result":"ran content/bootstrap-autofill-overlay.js"}]"#,
            "the guard's own answers are taken out, as before"
        )
        clearSent()

        // WebKit puts the worker to sleep and starts it again.
        let again = try worker()
        again.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(again)
        XCTAssertEqual(sent(), "[]", "nothing sent again to a document that ran it")
        XCTAssertEqual(
            again.evaluateScript("answer")?.toString(),
            #"[{"frameId":0,"documentId":"doc1"}]"#,
            "still an answer for the frame"
        )

        // Every frame at once: only the one whose document is new gets them.
        pages.evaluateScript("navigate(7)")
        again.evaluateScript("inject({ tabId: 1, allFrames: true });")
        drain(again)
        XCTAssertEqual(sent(), #"[{"frames":[7],"files":"search-guard.js,content/bootstrap-autofill-overlay.js"}]"#)
        XCTAssertEqual(
            again.evaluateScript("answer")?.toString(),
            #"[{"frameId":7,"result":"ran content/bootstrap-autofill-overlay.js"},{"frameId":0,"documentId":"doc1"}]"#
        )
    }

    func testAnotherLoadAClickOrLaterStillSendsThem() throws {
        let first = try worker()
        first.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(first)
        clearSent()

        // The extension loaded again (an update): its pages get the files anew.
        pages.evaluateScript("state.load = 'load-2'")
        let updated = try worker()
        updated.evaluateScript("inject({ tabId: 1, frameIds: [0] });")
        drain(updated)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"search-guard.js,content/bootstrap-autofill-overlay.js"}]"#)
        clearSent()

        // Its button pressed: a click may mean to run a file once more.
        let clicked = try worker()
        clicked
            .evaluateScript("chrome.action.onClicked.addListener(() => inject({ tabId: 1, frameIds: [0] })); click();")
        drain(clicked)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"search-guard.js,content/bootstrap-autofill-overlay.js"}]"#)
        clearSent()

        // You just used it, as Search says (its popup, its page).
        let used = try worker()
        used.evaluateScript("used = true; inject({ tabId: 1, frameIds: [0] });")
        drain(used)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"search-guard.js,content/bootstrap-autofill-overlay.js"}]"#)
        clearSent()

        // Past the worker's first half minute, every call runs as asked.
        let late = try worker()
        late.evaluateScript("fixture.now += 31000; inject({ tabId: 1, frameIds: [0] });")
        drain(late)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"search-guard.js,content/bootstrap-autofill-overlay.js"}]"#)
        clearSent()

        // A document asked for by id is WebKit's to judge.
        let byDocument = try worker()
        byDocument.evaluateScript("inject({ tabId: 1, documentIds: ['doc1'] });")
        drain(byDocument)
        XCTAssertEqual(sent(), #"[{"frames":[0],"files":"search-guard.js,content/bootstrap-autofill-overlay.js"}]"#)
    }
}
