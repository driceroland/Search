import JavaScriptCore
import XCTest
@testable import Search

@available(macOS 15.4, *)
final class ExtensionMenuShimTests: XCTestCase {
    private func page() throws -> JSContext {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + (try String(contentsOf: fixture, encoding: .utf8)))
        js.evaluateScript(#"""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        globalThis.manifest = { icons: {16: "default.png"} };
        chrome.runtime.getManifest = () => manifest;
        globalThis.registered = [];
        chrome.contextMenus = {
          create(props, callback) {
            if (props.icons?.[16] === "/rejected.png") throw new Error("Unsupported icon");
            registered.push(props);
            if (callback) callback();
            return props.id;
          },
          update() {}
        };
        """#)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception)
        return js
    }

    func testRejectedFallbackStillRegistersOnceWithOriginalCallback() throws {
        let js = try page()
        js.evaluateScript(#"""
        manifest.icons[16] = "rejected.png";
        let callbacks = 0;
        const id = chrome.contextMenus.create({id: "save", title: "Save"}, () => callbacks++);
        """#)
        XCTAssertNil(js.exception)
        XCTAssertEqual(js.evaluateScript("id")?.toString(), "save")
        XCTAssertEqual(js.evaluateScript("callbacks")?.toInt32(), 1)
        XCTAssertEqual(js.evaluateScript("JSON.stringify(registered)")?.toString(), #"[{"id":"save","title":"Save"}]"#)
    }

    func testPreservesExplicitIconsAndSkipsChildActionsAndSeparators() throws {
        let js = try page()
        js.evaluateScript(#"""
        chrome.contextMenus.create({icons: {16: "own.png"}});
        chrome.contextMenus.create({parentId: 0});
        chrome.contextMenus.create({type: "separator"});
        chrome.contextMenus.create({title: "Save"});
        """#)
        XCTAssertNil(js.exception)
        XCTAssertEqual(js.evaluateScript("JSON.stringify(registered.map(p => p.icons?.[16]))")?.toString(),
                       #"["own.png",null,null,"/default.png"]"#)
    }

    func testManifestPathsStartAtTheExtensionsRoot() throws {
        let js = try page()
        js.evaluateScript(#"""
        for (const [icons, action] of [[{16: "img/a.png", 32: "/img/b.png", bogus: "c.png", 48: " "}],
                                       [undefined, "toolbar.png"], [undefined, {19: "//t.png"}], [{}, undefined]]) {
            manifest = { icons, action: { default_icon: action } };
            chrome.contextMenus.create({title: "Save"});
        }
        """#)
        XCTAssertNil(js.exception)
        XCTAssertEqual(js.evaluateScript("JSON.stringify(registered.map(p => p.icons ?? null))")?.toString(),
                       #"[{"16":"/img/a.png","32":"/img/b.png"},"/toolbar.png",{"19":"/t.png"},null]"#)
    }
}
