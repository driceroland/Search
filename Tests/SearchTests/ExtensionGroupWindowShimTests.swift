import JavaScriptCore
import XCTest
@testable import Search

/// A tab group's windowId is WebKit's number for the window its tabs are
/// in, never the browser's stand-in: Claude in Chrome opens its next tab
/// with tabs.create in that window, and every one failed "Window not found"
/// (#2256).
@available(macOS 15.4, *)
final class ExtensionGroupWindowShimTests: XCTestCase {
    func testAGroupReadsTheWindowOfItsTabs() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript(#"""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        // The browser answers with its stand-in, 1; WebKit's window is 71.
        chrome.runtime.sendNativeMessage = (app, message) => {
          const group = { id: 7, title: "Claude", collapsed: false, color: "grey", windowId: 1 };
          if (message.api === "tabGroups.get") return Promise.resolve({ value: group });
          if (message.api === "tabGroups.query") return Promise.resolve({ value: [group] });
          return Promise.resolve({ value: false });
        };
        chrome.tabs = { query: () => Promise.resolve([{ id: 488, index: 0, windowId: 71, groupId: 7 }]) };
        """#)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        js.evaluateScript(#"""
        globalThis.seen = [];
        chrome.tabGroups.get(7).then((g) => seen.push("get:" + g.windowId));
        chrome.tabGroups.query({}).then((list) => seen.push("query:" + list[0].windowId));
        chrome.tabGroups.get(7, (g) => seen.push("callback:" + g.windowId));
        """#)
        for _ in 0..<40 { js.evaluateScript("void 0") }
        XCTAssertNil(js.exception?.toString())
        XCTAssertEqual(js.evaluateScript("seen.sort().join(',')")?.toString(), "callback:71,get:71,query:71")
    }
}
