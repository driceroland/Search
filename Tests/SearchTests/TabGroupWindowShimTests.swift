import JavaScriptCore
import XCTest
@testable import Search

/// chrome.tabGroups answers carry the group's window as WebKit numbers it,
/// read from a tab in the group, so tabs.create({ windowId }) from a group
/// finds its window. The browser's stand-in number gave Claude in Chrome
/// "Window not found" for every tab after the first (#2256).
@available(macOS 15.4, *)
final class TabGroupWindowShimTests: XCTestCase {
    private func page(permissions: [String] = ["tabs", "tabGroups"]) throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        let list = String(data: try JSONSerialization.data(withJSONObject: permissions), encoding: .utf8)!
        js.evaluateScript(#"""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        chrome.runtime.getManifest = () => ({ background: { service_worker: 'worker.js' }, permissions: \#(list) });
        // Two windows: the group's tab is in WebKit's window 42.
        chrome.windows = { getAll: () => Promise.resolve([
          { id: 7, left: 0, top: 0, width: 800, height: 600 },
          { id: 42, left: 100, top: 100, width: 900, height: 700 }]) };
        chrome.tabs = { query: () => Promise.resolve([
          { id: 1, index: 0, windowId: 7, url: "https://a.test/" },
          { id: 2, index: 0, windowId: 42, url: "https://b.test/" }]) };
        globalThis.group = { id: 555, title: "Claude", collapsed: false, color: "grey", windowId: 1, shared: false };
        chrome.runtime.sendNativeMessage = (app, message) => {
          fixture.calls.push(message.api);
          const copy = () => JSON.parse(JSON.stringify(group));
          if (message.api === "tabGroups.get" || message.api === "tabGroups.update") return Promise.resolve({ value: copy() });
          if (message.api === "tabGroups.query") return Promise.resolve({ value: [copy()] });
          // The tab at the second window's place is in the group.
          if (message.api === "tabs.groups") return Promise.resolve({ value: message.args[0].map((p) => p.w && p.w.left === 100 ? 555 : -1) });
          return Promise.resolve({ value: false });
        };
        """#)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        return js
    }

    private func settle(_ js: JSContext, _ expression: String) -> String? {
        js
            .evaluateScript(
                "globalThis.out = undefined; (\(expression)).then((v) => { out = JSON.stringify(v); }, (e) => { out = 'error:' + e; });"
            )
        for _ in 0..<60 {
            js.evaluateScript("void 0")
        }
        XCTAssertNil(js.exception?.toString())
        return js.evaluateScript("out")?.toString()
    }

    func testGetNamesTheGroupsOwnWindow() throws {
        let js = try page()
        let out = try XCTUnwrap(settle(js, "chrome.tabGroups.get(555)"))
        XCTAssertTrue(out.contains(#""windowId":42"#), out)
    }

    func testQueryAndUpdateNameItToo() throws {
        let js = try page()
        XCTAssertTrue(try XCTUnwrap(settle(js, "chrome.tabGroups.query({})")).contains(#""windowId":42"#))
        XCTAssertTrue(
            try XCTUnwrap(settle(js, #"chrome.tabGroups.update(555, { title: "Claude" })"#))
                .contains(#""windowId":42"#)
        )
    }

    func testCallbackFormGetsItAsWell() throws {
        let js = try page()
        js.evaluateScript("globalThis.cb = undefined; chrome.tabGroups.get(555, (g) => { cb = g.windowId; });")
        for _ in 0..<60 {
            js.evaluateScript("void 0")
        }
        XCTAssertEqual(js.evaluateScript("cb")?.toInt32(), 42)
    }

    func testAGroupWithNoTabFoundKeepsWhatTheBrowserSaid() throws {
        let js = try page()
        js.evaluateScript("group.id = 999;")
        XCTAssertTrue(try XCTUnwrap(settle(js, "chrome.tabGroups.get(999)")).contains(#""windowId":1"#))
    }

    func testTabsThatCantBeHadLeaveTheGroupAsGiven() throws {
        let js = try page()
        js.evaluateScript(#"chrome.tabs.query = () => { throw new Error("no tabs"); };"#)
        XCTAssertTrue(try XCTUnwrap(settle(js, "chrome.tabGroups.get(555)")).contains(#""windowId":1"#))
        js.evaluateScript("chrome.tabs.query = () => Promise.resolve({ not: 'a list' });")
        XCTAssertTrue(try XCTUnwrap(settle(js, "chrome.tabGroups.get(555)")).contains(#""windowId":1"#))
    }
}
