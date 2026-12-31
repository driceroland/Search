import JavaScriptCore
import WebKit
import XCTest
@testable import Search

@available(macOS 15.4, *)
final class ExtensionWorkerPortTests: XCTestCase {
    func testRealShimEntryCoversContentScriptsAndExtensionPages() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        for content in [true, false] {
            let js = try XCTUnwrap(JSContext())
            js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
            js.evaluateScript("const fixture = recoveryFixture(\(content)); Object.assign(globalThis, fixture.root); window = globalThis; top = globalThis;")
            // Execute the whole shim: slicing after the content-script return
            // would falsely claim that the content path is covered (#506).
            js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
            XCTAssertNil(js.exception?.toString())
            js.evaluateScript("const port = chrome.runtime.connect(); let count = 0; port.onDisconnect.addListener(() => count++); port.postMessage({ question: 'hello' });")
            drain(js)
            XCTAssertEqual(js.evaluateScript("fixture.subscriptions.length")?.toInt32(), 1)
            XCTAssertEqual(js.evaluateScript("count")?.toInt32(), 0)
            js.evaluateScript("fixture.subscriptions[0].resolve(1);")
            drain(js)
            XCTAssertEqual(js.evaluateScript("count")?.toInt32(), 1, "content: \(content)")
            js.evaluateScript("port.nativeDisconnect.fire(port);")
            XCTAssertEqual(js.evaluateScript("count")?.toInt32(), 1)
            XCTAssertEqual(js.evaluateScript("fixture.nativePorts.length")?.toInt32(), 1, "No automatic reconnect")
            XCTAssertEqual(js.evaluateScript("port.posts.length")?.toInt32(), 1, "No replay")
            XCTAssertNil(js.exception?.toString())
        }
    }

    /// WebKit numbers a port in the process that opens it, so two pages'
    /// ports can share a number and hear each other's messages (MetaMask got
    /// one page's request once per open page, under each page's site).
    func testContentScriptPortsAreKeyedSoCrossedPortsHearOnlyTheirOwn() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let shim = ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0")
        // The content script's end.
        let page = try XCTUnwrap(JSContext())
        page.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        page.evaluateScript("const fixture = recoveryFixture(true); Object.assign(globalThis, fixture.root); window = globalThis; top = globalThis;")
        page.evaluateScript(shim)
        XCTAssertNil(page.exception?.toString())
        page.evaluateScript("""
            const port = chrome.runtime.connect({ name: 'provider' }); const heard = []; let gone = 0;
            port.onMessage.addListener((m) => heard.push(m)); port.onDisconnect.addListener(() => gone++);
            port.postMessage({ method: 'eth_requestAccounts' });
            const native = fixture.nativePorts[0], mark = native.connectName.indexOf('\\u2060search-port:');
            const key = native.connectName.slice(mark + '\\u2060search-port:'.length);
            """)
        XCTAssertNil(page.exception?.toString())
        XCTAssertEqual(page.evaluateScript("port.name")?.toString(), "provider", "The extension sees its own name")
        XCTAssertEqual(page.evaluateScript("native.connectName.slice(0, mark)")?.toString(), "provider")
        XCTAssertEqual(page.evaluateScript("key.length > 12")?.toBool(), true)
        XCTAssertEqual(page.evaluateScript("JSON.stringify(native.posts)")?.toString(),
                       page.evaluateScript("JSON.stringify([{ __searchKey: key, message: { method: 'eth_requestAccounts' } }])")?.toString())
        page.evaluateScript("""
            native.onMessage.fire({ __searchKey: 'another-page', message: 'not mine' });
            native.onMessage.fire('plain, from a crossed port');
            native.onMessage.fire({ __searchKey: key, message: { result: ['0x1'] } });
            """)
        XCTAssertEqual(page.evaluateScript("JSON.stringify(heard)")?.toString(), #"[{"result":["0x1"]}]"#)
        page.evaluateScript("native.onMessage.fire({ __searchKey: 'another-page', __searchBye: true });")
        XCTAssertEqual(page.evaluateScript("gone")?.toInt32(), 0, "Another page's goodbye isn't this port's")
        page.evaluateScript("native.onMessage.fire({ __searchKey: key, __searchBye: true });")
        XCTAssertEqual(page.evaluateScript("gone")?.toInt32(), 1)
        page.evaluateScript("native.nativeDisconnect.fire(native);")
        XCTAssertEqual(page.evaluateScript("gone")?.toInt32(), 1, "Once")
        // A page that goes away says goodbye in words: the other end may
        // never hear WebKit's disconnect while another page holds the number.
        page.evaluateScript("""
            const second = chrome.runtime.connect('fixture', { name: 'two' }); const twoNative = fixture.nativePorts[1];
            const twoKey = twoNative.connectName.split('\\u2060search-port:')[1];
            for (const f of fixture.handlers.pagehide || []) f({ persisted: false });
            """)
        XCTAssertEqual(page.evaluateScript("JSON.stringify(twoNative.posts)")?.toString(),
                       page.evaluateScript("JSON.stringify([{ __searchKey: twoKey, __searchBye: true }])")?.toString())
        XCTAssertEqual(page.evaluateScript("twoNative.disconnects")?.toInt32(), 0,
                       "WebKit's disconnect would close the other pages' ports under the same number")
        XCTAssertEqual(page.evaluateScript("fixture.cancellations")?.toInt32(), 2,
                       "Each keyed port that closed, by the other end's goodbye or its page's, lets its worker watch go")
        page.evaluateScript("const third = chrome.runtime.connect({ name: 'three' }); third.disconnect();")
        XCTAssertEqual(page.evaluateScript("fixture.cancellations")?.toInt32(), 3, "So does an explicit disconnect")
        XCTAssertEqual(page.evaluateScript("fixture.nativePorts[2].disconnects")?.toInt32(), 0)
        XCTAssertNil(page.exception?.toString())

        // The extension's end: an extension page here, the worker in use.
        let ext = try XCTUnwrap(JSContext())
        ext.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        ext.evaluateScript("const fixture = recoveryFixture(false); Object.assign(globalThis, fixture.root); window = globalThis; top = globalThis;")
        ext.evaluateScript(shim)
        XCTAssertNil(ext.exception?.toString())
        ext.evaluateScript("""
            const given = [], heard = [], gone = [];
            chrome.runtime.onConnect.addListener((port) => {
              given.push(port.name);
              port.onMessage.addListener((m, p) => { heard.push([port.name, m]); p.postMessage({ echo: m }); });
              port.onDisconnect.addListener(() => gone.push(port.name));
            });
            const events = () => { const l = new Set(); return { addListener: f => l.add(f), removeListener: f => l.delete(f), hasListener: f => l.has(f), fire: (...a) => [...l].forEach(f => f(...a)) }; };
            const crossed = (name, key) => ({ name: name + '\\u2060search-port:' + key, sender: { url: 'https://example.test/', tab: { id: 1 } },
              onMessage: events(), onDisconnect: events(), posts: [], postMessage(m) { this.posts.push(m); }, disconnect() {} });
            const a = crossed('provider', 'keyA'), b = crossed('provider', 'keyB');
            fixture.runtime.onConnect.fire(a); fixture.runtime.onConnect.fire(b);
            // WebKit hands a message from page A to both worker ports.
            for (const p of [a, b]) p.onMessage.fire({ __searchKey: 'keyA', message: 'from A' });
            """)
        XCTAssertNil(ext.exception?.toString())
        XCTAssertEqual(ext.evaluateScript("JSON.stringify(given)")?.toString(), #"["provider","provider"]"#)
        XCTAssertEqual(ext.evaluateScript("JSON.stringify(heard)")?.toString(), #"[["provider","from A"]]"#, "Only A's port takes A's message")
        XCTAssertEqual(ext.evaluateScript("JSON.stringify(a.posts)")?.toString(), #"[{"__searchKey":"keyA","message":{"echo":"from A"}}]"#)
        XCTAssertEqual(ext.evaluateScript("b.posts.length")?.toInt32(), 0)
        ext.evaluateScript("b.onMessage.fire({ __searchKey: 'keyB', __searchBye: true });")
        XCTAssertEqual(ext.evaluateScript("gone.length")?.toInt32(), 1, "B's page went: its port hears onDisconnect")
        ext.evaluateScript("a.onMessage.fire({ __searchKey: 'keyB', message: 'late' });")
        XCTAssertEqual(ext.evaluateScript("heard.length")?.toInt32(), 1)
        // A name of the extension's own that holds the mark: the key is after the last one.
        ext.evaluateScript("""
            const c = crossed('pm\\u2060search-port:zz', 'keyC'); fixture.runtime.onConnect.fire(c);
            c.onMessage.fire({ __searchKey: 'keyC', message: 'from C' });
            """)
        XCTAssertEqual(ext.evaluateScript("given[2] === 'pm\\u2060search-port:zz'")?.toBool(), true)
        XCTAssertEqual(ext.evaluateScript("heard[1][0] === given[2] && heard[1][1] === 'from C'")?.toBool(), true)
        XCTAssertNil(ext.exception?.toString())
    }

    /// WebKit never tells a worker that one of the extension's own pages has
    /// gone: Proton Pass's took its popup for open ever after, and asked its
    /// server and saved its whole cache every 30 seconds (#2858).
    func testAnExtensionPagesPortSaysGoodbyeLastWhenItsPageGoes() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let shim = ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0")
        func context() throws -> JSContext {
            let js = try XCTUnwrap(JSContext())
            js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
            js.evaluateScript("const fixture = recoveryFixture(false); Object.assign(globalThis, fixture.root); window = globalThis; top = globalThis;")
            js.evaluateScript(shim)
            XCTAssertNil(js.exception?.toString())
            return js
        }
        // The popup's end.
        let popup = try context()
        popup.evaluateScript("""
            const fire = (name, event) => { for (const f of [...(fixture.handlers[name] || [])]) f(event); };
            const port = chrome.runtime.connect('fixture', { name: 'popup-1' }), native = fixture.nativePorts[0];
            const [name, key] = native.connectName.split('\\u2060search-port:');
            const said = () => JSON.stringify(native.posts.map((m) => m.message.__searchBye ? 'bye' : m.message.message));
            const keys = () => native.posts.every((m) => Array.isArray(m.__searchPort) && m.message.__searchKey === key);
            addEventListener('unload', () => port.postMessage('last words'));
            port.postMessage('hello');
            fire('pagehide', { persisted: true }); const kept = said();
            fire('pagehide', { persisted: false }); const hidden = said();
            fire('unload', {});
            """)
        XCTAssertNil(popup.exception?.toString())
        XCTAssertEqual(popup.evaluateScript("port.name")?.toString(), "popup-1", "The extension sees its own name")
        XCTAssertEqual(popup.evaluateScript("name")?.toString(), "popup-1")
        XCTAssertEqual(popup.evaluateScript("kept")?.toString(), #"["hello"]"#, "A page kept for Back keeps its port")
        XCTAssertEqual(popup.evaluateScript("hidden")?.toString(), #"["hello"]"#, "Its goodbye waits for what it says as it goes")
        XCTAssertEqual(popup.evaluateScript("said()")?.toString(), #"["hello","last words","bye"]"#)
        XCTAssertEqual(popup.evaluateScript("keys()")?.toBool(), true, "Numbered, and under its key")
        popup.evaluateScript("const second = chrome.runtime.connect({ name: 'two' }); second.disconnect();")
        XCTAssertEqual(popup.evaluateScript("fixture.nativePorts[1].posts[0].message.__searchBye")?.toBool(), true, "So does an explicit disconnect")
        XCTAssertEqual(popup.evaluateScript("fixture.nativePorts[1].disconnects")?.toInt32(), 0,
                       "WebKit's disconnect would close other pages' ports under the same number")
        XCTAssertNil(popup.exception?.toString())

        // The other end, which counts the popups open as Proton Pass does.
        let worker = try context()
        worker.evaluateScript("""
            const ports = new Map(), heard = [];
            chrome.runtime.onConnect.addListener((port) => {
              ports.set(port.name, port);
              port.onMessage.addListener((m) => heard.push(m));
              port.onDisconnect.addListener(({ name }) => ports.delete(name));
            });
            const events = () => { const l = new Set(); return { addListener: f => l.add(f), removeListener: f => l.delete(f), hasListener: f => l.has(f), fire: (...a) => [...l].forEach(f => f(...a)) }; };
            const own = (name, key) => ({ name: name + '\\u2060search-port:' + key, sender: { url: 'webkit-extension://fixture/popup.html' },
              onMessage: events(), onDisconnect: events(), posts: [], postMessage(m) { this.posts.push(m); }, disconnect() {} });
            const a = own('popup-1', 'keyA'), b = own('popup-2', 'keyB');
            fixture.runtime.onConnect.fire(a); fixture.runtime.onConnect.fire(b);
            const open = () => [...ports.keys()].join();
            const both = open();
            // WebKit can hand a message on twice, and to a port that shares the number.
            const hello = { __searchPort: ['a', 1], message: { __searchKey: 'keyA', message: 'hello' } };
            for (const p of [a, a, b]) p.onMessage.fire(hello);
            const bye = { __searchPort: ['a', 2], message: { __searchKey: 'keyA', __searchBye: true } };
            b.onMessage.fire(bye); const crossed = open();
            a.onMessage.fire(bye); const closed = open();
            """)
        XCTAssertNil(worker.exception?.toString())
        XCTAssertEqual(worker.evaluateScript("both")?.toString(), "popup-1,popup-2", "Under the names the pages gave")
        XCTAssertEqual(worker.evaluateScript("JSON.stringify(heard)")?.toString(), #"["hello"]"#, "Once, on its own port alone")
        XCTAssertEqual(worker.evaluateScript("crossed")?.toString(), "popup-1,popup-2", "Another page's goodbye isn't this port's")
        XCTAssertEqual(worker.evaluateScript("closed")?.toString(), "popup-2")
    }

    /// Keeper's store (webext-redux) connects with a null extension id and
    /// the port's name after it. The key went in the id's place, WebKit
    /// threw, and Keeper's script stopped on every page.
    func testAKeyedConnectKeepsEveryShapeChromeTakes() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript("const fixture = recoveryFixture(true); Object.assign(globalThis, fixture.root); window = globalThis; top = globalThis;")
        // As WebKit has it: a connectInfo alone, or an id (a string, or
        // nothing) and then a connectInfo. Anything else throws.
        js.evaluateScript("""
            const make = fixture.runtime.connect, taken = [];
            const native = (...args) => {
              const object = (v) => !!v && typeof v === 'object';
              if (args.length > 2 || (args.length > 1 && object(args[0]) && args[1] !== undefined)
                  || (args.length > 1 && object(args[0]) === false && args[0] != null && typeof args[0] !== 'string'))
                throw new Error("Invalid call to runtime.connect(). The 'extensionID' value is invalid, because a string is expected.");
              taken.push(args);
              return make(...args);
            };
            fixture.runtime.connect = native;
            """)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        js.evaluateScript("""
            const shapes = [[null, { name: 'a' }], [undefined, { name: 'a' }], ['', { name: 'a' }], ['fixture', { name: 'a' }],
              [{ name: 'a' }], [{ name: 'a' }, undefined], [], [null], [undefined], ['fixture'], [null, undefined], [null, { frame: 1 }]];
            const seen = shapes.map((args) => {
              const before = taken.length;
              try {
                const port = chrome.runtime.connect(...args), got = taken[before];
                const info = got.find((v) => v && typeof v === 'object');
                const parts = info.name.split('\\u2060search-port:');
                return [port.name, parts[0], parts[1].length, got.indexOf(info), got.length > 1 ? String(got[0]) : '-'].join('|');
              } catch (e) { return String(e); }
            });
            """)
        XCTAssertNil(js.exception?.toString())
        let seen = js.evaluateScript("seen")?.toArray() as? [String]
        XCTAssertEqual(seen, [
            "a|a|32|1|null", "a|a|32|1|undefined", "a|a|32|1|", "a|a|32|1|fixture",
            "a|a|32|0|-", "a|a|32|0|[object Object]", "||32|0|-", "||32|0|-", "||32|0|-", "||32|1|fixture",
            "||32|1|null", "||32|1|null",
        ])
        XCTAssertEqual(js.evaluateScript("taken[11][1].frame")?.toInt32(), 1, "What else the info says stays")
    }

    /// sendMessage takes the empty id too: the extension's other pages were
    /// told null rather than the message after it.
    func testAMessageSentWithANullIdIsTheOneOtherPagesAreGiven() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + (try String(contentsOf: fixture, encoding: .utf8)))
        js.evaluateScript("""
            const fixture = recoveryFixture(false); Object.assign(globalThis, fixture.root); window = globalThis; top = globalThis;
            const posted = [], sent = [];
            globalThis.BroadcastChannel = class { constructor(name) { this.name = name; } postMessage(m) { if (this.name === 'search-messages') posted.push(m); } };
            Object.getPrototypeOf(fixture.runtime).sendMessage = (...args) => { sent.push(args); return Promise.resolve(1); };
            """)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        js.evaluateScript("""
            const say = (...args) => {
              posted.length = sent.length = 0;
              chrome.runtime.sendMessage(...args);
              return JSON.stringify([posted.filter((m) => 'relay' in m).map((m) => m.relay), posted.filter((m) => 'key' in m).map((m) => m.key),
                sent.some((a) => a.length === args.length && a.every((v, i) => v === args[i]))]);
            };
            """)
        for call in ["{ a: 1 }", "null, { a: 1 }", "undefined, { a: 1 }"] {
            XCTAssertEqual(js.evaluateScript("say(\(call))")?.toString(), #"[[{"a":1}],["{\"a\":1}"],true]"#, call)
        }
        XCTAssertEqual(js.evaluateScript("say('another', { a: 1 })")?.toString(), #"[[],["{\"a\":1}"],true]"#,
                       "Another extension's message isn't handed to these pages")
        XCTAssertNil(js.exception?.toString())
    }

    func testContentScriptsGetChromeReasonAndPlatformEnums() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript("const fixture = recoveryFixture(true); Object.assign(globalThis, fixture.root); window = globalThis; top = globalThis;")
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        // A content script's own code runs after the early return, so read the
        // constants then, not merely once the whole shim has finished.
        js.evaluateScript("globalThis.reasonAtStartup = chrome.runtime.OnInstalledReason.INSTALL;")
        XCTAssertEqual(js.evaluateScript("reasonAtStartup")?.toString(), "install")
        XCTAssertEqual(js.evaluateScript("chrome.runtime.OnInstalledReason.INSTALL")?.toString(), "install")
        XCTAssertEqual(js.evaluateScript("chrome.runtime.OnRestartRequiredReason.OS_UPDATE")?.toString(), "os_update")
        XCTAssertEqual(js.evaluateScript("chrome.runtime.PlatformArch.ARM64")?.toString(), "arm64")
        XCTAssertEqual(js.evaluateScript("chrome.runtime.PlatformOs.MAC")?.toString(), "mac")
        XCTAssertEqual(js.evaluateScript("chrome.runtime.RequestUpdateCheckStatus.NO_UPDATE")?.toString(), "no_update")
    }

    func testCookieChangesWithoutACookieAreNotGivenToListeners() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        js.evaluateScript("""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        const listeners = [];
        chrome.cookies = { onChanged: { addListener: (f) => listeners.push(f), removeListener: (f) => { const i = listeners.indexOf(f); if (i >= 0) listeners.splice(i, 1); },
                                   hasListener: (f) => listeners.includes(f), fire: (...args) => listeners.forEach((f) => f(...args)) } };
        """)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        js.evaluateScript("""
        globalThis.seen = [];
        const listener = (change) => seen.push(change.cookie.name);
        chrome.cookies.onChanged.addListener(listener);
        chrome.cookies.onChanged.addListener(listener);
        chrome.cookies.onChanged.fire(undefined);
        chrome.cookies.onChanged.fire({});
        chrome.cookies.onChanged.fire({ cookie: { name: "session" }, cause: "explicit" });
        """)
        XCTAssertNil(js.exception?.toString())
        XCTAssertEqual(js.evaluateScript("seen.length")?.toInt32(), 1)
        XCTAssertEqual(js.evaluateScript("seen[0]")?.toString(), "session")
        XCTAssertTrue(js.evaluateScript("chrome.cookies.onChanged.hasListener(listener)")?.toBool() == true)
        js.evaluateScript("chrome.cookies.onChanged.removeListener(listener)")
        XCTAssertFalse(js.evaluateScript("chrome.cookies.onChanged.hasListener(listener)")?.toBool() ?? true)
        js.evaluateScript("chrome.cookies.onChanged.fire({ cookie: { name: 'after' }, cause: 'explicit' });")
        XCTAssertEqual(js.evaluateScript("seen.length")?.toInt32(), 1)
    }

    @MainActor
    func testNativeGenerationCatchesLateSubscribersAndIsolatesExtensions() async {
        let recovery = ExtensionWorkerRecovery()
        XCTAssertEqual(recovery.generation(for: "first"), 0)
        recovery.restarted("first")
        let late = await recovery.observe("first", generation: 0, token: "old-page")
        XCTAssertEqual(late, 1)
        XCTAssertEqual(recovery.generation(for: "second"), 0)
        recovery.restarted("first")
        let twice = await recovery.observe("first", generation: 1, token: "old-page")
        XCTAssertEqual(twice, 2)
    }

    @MainActor
    func testObserverLimitIsPerExtensionAndCancellationReleasesCapacity() {
        let recovery = ExtensionWorkerRecovery()
        var retired = 0, rejected = 0, replacement = 0, other = 0
        for index in 0..<ExtensionWorkerRecovery.observerLimit {
            recovery.observe("first", generation: 0, token: "port-\(index)", lifetime: nil) { _ in retired += 1 }
        }
        recovery.observe("first", generation: 0, token: "overflow", lifetime: nil) {
            XCTAssertNil($0); rejected += 1
        }
        XCTAssertEqual(rejected, 1)
        XCTAssertEqual(retired, 0, "Overflow must not evict working ports")
        recovery.observe("second", generation: 0, token: "other", lifetime: nil) { _ in other += 1 }
        XCTAssertEqual(other, 0, "Another extension has its own capacity")
        recovery.observe("first", generation: 0, token: "port-0", lifetime: nil) { _ in replacement += 1 }
        XCTAssertEqual(retired, 1, "Replacing a token at capacity must remain possible")
        XCTAssertEqual(replacement, 0)
        recovery.cancel("first", token: "port-1")
        XCTAssertEqual(retired, 2)
        recovery.observe("first", generation: 0, token: "new", lifetime: nil) { _ in replacement += 1 }
        XCTAssertEqual(replacement, 0)
        recovery.restarted("first")
        XCTAssertEqual(retired, ExtensionWorkerRecovery.observerLimit)
        XCTAssertEqual(replacement, 2)
        XCTAssertEqual(rejected, 1, "A rejected observer is never queued")
        XCTAssertEqual(other, 0)
        recovery.unregister("second")
        XCTAssertEqual(other, 1)
    }

    @MainActor
    func testCancellationDoesNotAdvanceNativeGeneration() {
        let recovery = ExtensionWorkerRecovery()
        var value: Int?, replies = 0
        recovery.observe("first", generation: 0, token: "closing-page", lifetime: nil) { value = $0; replies += 1 }
        recovery.cancel("first", token: "closing-page")
        XCTAssertNil(value)
        XCTAssertEqual(replies, 1)
        XCTAssertEqual(recovery.generation(for: "first"), 0)
    }

    @MainActor
    func testWorkerOnlyWakeRetiresOldPortsButKeepsTheConnectionWakingIt() {
        let recovery = ExtensionWorkerRecovery(), oldWorker = UUID(), freshWorker = UUID()
        var old: [Int?] = [], waking: [Int?] = []
        recovery.observe("first", generation: 0, token: "old-port", lifetime: oldWorker) { old.append($0) }
        recovery.observe("first", generation: 0, token: "new-port", lifetime: nil) { waking.append($0) }
        recovery.createdWorker("first", lifetime: freshWorker)
        XCTAssertEqual(old, [0])
        XCTAssertTrue(waking.isEmpty)
        XCTAssertEqual(recovery.generation(for: "first"), 0)
        recovery.createdWorker("first", lifetime: freshWorker)
        XCTAssertEqual(old, [0], "A repeated creation report is not another restart")
        XCTAssertTrue(waking.isEmpty)
        recovery.createdWorker("first", lifetime: UUID())
        XCTAssertEqual(waking, [0], "The fresh port retires only on the following worker")
    }

    @MainActor
    func testWorkerTeardownDisconnectsItsPortsOnceBeforeAnyReplacement() {
        let recovery = ExtensionWorkerRecovery(), worker = UUID()
        var old: [Int?] = [], waking: [Int?] = [], other: [Int?] = []
        recovery.observe("first", generation: 0, token: "old-port", lifetime: worker) { old.append($0) }
        recovery.observe("first", generation: 0, token: "waking", lifetime: nil) { waking.append($0) }
        recovery.observe("second", generation: 0, token: "other", lifetime: worker) { other.append($0) }
        recovery.retired("first", lifetime: worker)
        XCTAssertEqual(old, [0], "The dead worker's port hears onDisconnect at teardown")
        XCTAssertTrue(waking.isEmpty, "A connection waiting for the next worker keeps its port")
        XCTAssertTrue(other.isEmpty, "Another extension's ports are untouched")
        recovery.createdWorker("first", lifetime: UUID())
        XCTAssertEqual(old, [0], "The replacement doesn't disconnect it a second time")
        XCTAssertTrue(waking.isEmpty)
        recovery.retired("first", lifetime: worker)
        XCTAssertEqual(old, [0], "A late teardown report changes nothing")
        recovery.cancel("first", token: "waking")
        recovery.cancel("second", token: "other")
    }

    @MainActor
    func testReleasingTheWorkerViewRetiresItsPorts() async throws {
        let recovery = ExtensionWorkerRecovery(), worker = UUID()
        var old: [Int?] = []
        recovery.observe("first", generation: 0, token: "old-port", lifetime: worker) { old.append($0) }
        let view = NSObject()
        weak var gone: NSObject?
        autoreleasepool {
            let other = NSObject()
            gone = other
            recovery.watchRetirement(of: other, id: "first", lifetime: worker)
            recovery.watchRetirement(of: view, id: "first", lifetime: UUID())
        }
        for _ in 0..<100 where old.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertNil(gone)
        XCTAssertEqual(old, [0], "Releasing the worker's view disconnects its ports")
        withExtendedLifetime(view) {}
    }

    @MainActor
    func testReloadingSameContextRetiresPortsWithoutStalingCachedShims() {
        let recovery = ExtensionWorkerRecovery()
        var old: [Int?] = [], fresh: [Int?] = []
        recovery.observe("first", generation: 0, token: "old", lifetime: UUID()) { old.append($0) }
        recovery.restarted("first", replacingContext: false)
        XCTAssertEqual(old, [0])
        XCTAssertEqual(recovery.generation(for: "first"), 0)
        recovery.observe("first", generation: 0, token: "fresh", lifetime: nil) { fresh.append($0) }
        recovery.createdWorker("first", lifetime: UUID())
        XCTAssertTrue(fresh.isEmpty)
        recovery.cancel("first", token: "fresh")
    }

    /// A context whose worker is whatever view the test gives it.
    private final class StubContext: WKWebExtensionContext {
        var view: WKWebView?
        var asked = 0
        /// Whether the worker runs at once; otherwise it does at `ran`.
        var answers = true
        var failures: [Swift.Error] = []
        private var waiting: [((any Swift.Error)?) -> Void] = []
        override var isLoaded: Bool { true }
        override var errors: [Swift.Error] { failures }
        override func loadBackgroundContent(completionHandler: @escaping ((any Swift.Error)?) -> Void) {
            asked += 1
            if answers { completionHandler(nil) } else { waiting.append(completionHandler) }
        }
        func ran() {
            let all = waiting
            waiting = []
            all.forEach { $0(nil) }
        }
        @objc(_backgroundWebView) func stubbedBackground() -> WKWebView? { view }
    }

    /// #2592: a worker with a port to an app is held, but holding never
    /// starts one that has gone, nor holds the one after it.
    @MainActor
    func testHoldingAsksOnlyForTheWorkerThatOpenedThePort() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hold-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"manifest_version":3,"name":"Hold","version":"1.0","background":{"service_worker":"bg.js"}}"#.utf8)
            .write(to: folder.appendingPathComponent("manifest.json"))
        try Data().write(to: folder.appendingPathComponent("bg.js"))
        let context = StubContext(for: try await WKWebExtension(resourceBaseURL: folder))
        let recovery = ExtensionWorkerRecovery(), id = context.uniqueIdentifier
        _ = recovery.register(context)
        XCTAssertNil(recovery.worker(of: id), "No worker runs yet")

        context.view = WKWebView()
        let worker = try XCTUnwrap(recovery.worker(of: id))
        recovery.hold(id, worker: worker)
        recovery.hold(id, worker: worker)
        XCTAssertEqual(context.asked, 2)
        XCTAssertEqual(recovery.worker(of: id), worker, "Held, it is the same worker")

        context.view = nil
        recovery.hold(id, worker: worker)
        XCTAssertEqual(context.asked, 2, "A worker that has gone isn't started again")

        context.view = WKWebView()
        recovery.hold(id, worker: worker)
        XCTAssertEqual(context.asked, 2, "Nor is the next one held for the last one's port")
        recovery.unregister(id)
        recovery.hold(id, worker: worker)
        XCTAssertEqual(context.asked, 2)
    }

    /// #2592: a background is waited for while it starts, and only then. One
    /// that failed, ran, or has gone isn't.
    @MainActor
    func testAStartIsWaitedForUntilItRunsFailsOrGoes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("start-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"manifest_version":3,"name":"Start","version":"1.0","background":{"service_worker":"bg.js"}}"#.utf8)
            .write(to: folder.appendingPathComponent("manifest.json"))
        try Data().write(to: folder.appendingPathComponent("bg.js"))
        let context = StubContext(for: try await WKWebExtension(resourceBaseURL: folder))
        context.answers = false
        let recovery = ExtensionWorkerRecovery(), id = context.uniqueIdentifier
        _ = recovery.register(context)
        func start() async throws {
            let view = WKWebView(), before = context.asked
            context.view = view
            recovery.created(view, in: context)
            recovery.follow(context)
            for _ in 0..<100 where context.asked == before { try await Task.sleep(nanoseconds: 10_000_000) }
            XCTAssertEqual(context.asked, before + 1, "WebKit's idle timer is held off as it starts")
        }
        XCTAssertFalse(recovery.isStarting(id), "Nothing runs yet")

        try await start()
        XCTAssertTrue(recovery.isStarting(id))
        context.ran()
        XCTAssertFalse(recovery.isStarting(id), "It runs")
        XCTAssertFalse(recovery.endUnfinishedStart(of: id), "One that runs keeps its process")

        try await start()
        XCTAssertTrue(recovery.isStarting(id))
        context.failures = [NSError(domain: WKWebExtensionContext.errorDomain,
                                    code: WKWebExtensionContext.Error.backgroundContentFailedToLoad.rawValue)]
        XCTAssertFalse(recovery.isStarting(id), "It failed")
        context.failures = []

        try await start()
        XCTAssertTrue(recovery.isStarting(id))
        context.view = nil
        XCTAssertFalse(recovery.isStarting(id), "It went")
    }

    /// Only the process of the background still starting is ever ended: not
    /// one another background or a website's page is in as well.
    @MainActor
    func testACutOffStartEndsNoProcessButItsOwn() async throws {
        final class Page: WKWebView {
            var pid = 0
            @objc(_webProcessIdentifier) var stubbedProcess: Int { pid }
        }
        // Pages of a web process each, really running. One stands in for two.
        func loaded(_ url: String) async throws -> PageView {
            let view = PageView(frame: .zero, configuration: WKWebViewConfiguration())
            view.loadHTMLString("<p>page</p>", baseURL: URL(string: url))
            for _ in 0..<500 where view.isLoading || WebProcess.id(of: view) == nil { try await Task.sleep(nanoseconds: 10_000_000) }
            return view
        }
        let real = try await loaded("https://one.example/")
        let pid = try XCTUnwrap(WebProcess.id(of: real)), born = try XCTUnwrap(Stuck.started(pid))
        func alive() -> Bool { Stuck.started(pid) == born }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("own-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"manifest_version":3,"name":"Own","version":"1.0","background":{"service_worker":"bg.js"}}"#.utf8)
            .write(to: folder.appendingPathComponent("manifest.json"))
        try Data().write(to: folder.appendingPathComponent("bg.js"))
        func starting(_ pid: pid_t, in recovery: ExtensionWorkerRecovery) async throws -> (StubContext, Page) {
            let context = StubContext(for: try await WKWebExtension(resourceBaseURL: folder)), view = Page()
            context.answers = false
            view.pid = Int(pid)
            context.view = view
            _ = recovery.register(context)
            recovery.created(view, in: context)
            recovery.follow(context)
            for _ in 0..<100 where context.asked == 0 { try await Task.sleep(nanoseconds: 10_000_000) }
            return (context, view)
        }
        let recovery = ExtensionWorkerRecovery(), other = ExtensionWorkerRecovery()
        let (context, view) = try await starting(pid, in: recovery)
        let id = context.uniqueIdentifier

        // WebKit has it in another process now, or in none.
        view.pid = Int(getpid())
        XCTAssertFalse(recovery.endUnfinishedStart(of: id))
        view.pid = 0
        XCTAssertFalse(recovery.endUnfinishedStart(of: id))
        view.pid = Int(pid)

        // Another profile's or extension's background is in it.
        var second: (StubContext, Page)? = try await starting(pid, in: other)
        XCTAssertFalse(recovery.endUnfinishedStart(of: id))
        XCTAssertTrue(alive())
        other.unregister(try XCTUnwrap(second).0.uniqueIdentifier)
        second = nil

        // A website's page is in it.
        Web.pages.add(real)
        XCTAssertFalse(recovery.endUnfinishedStart(of: id))
        Web.pages.remove(real)
        XCTAssertTrue(alive())
        XCTAssertTrue(recovery.isStarting(id), "Left alone, it is still waited for")

        // Its own, and nobody else's.
        XCTAssertTrue(recovery.endUnfinishedStart(of: id))
        for _ in 0..<300 where alive() { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertFalse(alive())
        XCTAssertFalse(recovery.endUnfinishedStart(of: id), "Once")
    }

    @MainActor
    func testOnlyAnExtensionsOwnAddressesAreItsPages() {
        let id = "abcdefghijklmnopabcdefghijklmnop", other = "bcdefghijklmnopabcdefghijklmnopa"
        func own(_ url: String) -> Bool { ExtensionWorkerRecovery.isPage(URL(string: url), of: id) }
        XCTAssertTrue(own("\(Extensions.scheme)://\(id)/page.html"))
        XCTAssertFalse(own("\(Extensions.scheme)://\(other)/page.html"))
        XCTAssertFalse(own("https://\(id)/page.html"))
        XCTAssertFalse(own("about:blank"))
        XCTAssertFalse(ExtensionWorkerRecovery.isPage(nil, of: id))
    }

    @MainActor
    func testUnregisterCancelsPendingObserversWithoutClaimingRestart() {
        let recovery = ExtensionWorkerRecovery()
        recovery.restarted("first")
        var replies: [Int?] = [], other: [Int?] = []
        recovery.observe("first", generation: 1, token: "pending", lifetime: nil) { replies.append($0) }
        recovery.observe("second", generation: 0, token: "pending", lifetime: nil) { other.append($0) }
        recovery.unregister("first")
        XCTAssertEqual(replies.count, 1)
        XCTAssertNil(replies[0])
        recovery.createdWorker("first", lifetime: UUID())
        XCTAssertEqual(replies.count, 1)
        XCTAssertEqual(recovery.generation(for: "first"), 1, "Cleanup must preserve a previous context generation")
        XCTAssertTrue(other.isEmpty, "Another extension's subscriptions are retained")
        recovery.cancel("second", token: "pending")
        XCTAssertEqual(other.count, 1)
    }

    func testWorkerSocketClosedWhileConnectingNeverOpens() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/shim-harness.js")
        let harness = try String(contentsOf: fixture, encoding: .utf8)
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript("const console = { log() {}, error() {} };\n" + harness)
        // JavaScriptCore alone has none of a worker's DOM: just enough of it
        // for the shim's WebSocket, with this context standing in as the worker.
        js.evaluateScript("""
        const fixture = recoveryFixture(false);
        Object.assign(globalThis, fixture.root);
        window = globalThis; top = globalThis;
        class ServiceWorkerGlobalScope { static [Symbol.hasInstance](x) { return x === globalThis; } }
        class Event { constructor(type) { this.type = type; } }
        class MessageEvent extends Event { constructor(type, init) { super(type); Object.assign(this, init); } }
        class EventTarget { dispatchEvent() { return true; } }
        class DOMException extends Error {}
        globalThis.WebSocket = function () {};
        globalThis.URL = class { constructor(href) { this.href = href; this.protocol = "wss:"; this.hash = ""; this.origin = "wss://socket.test"; } };
        const sockets = [];
        chrome.runtime.connectNative = (name) => { const port = fixture.makePort(); sockets.push(port); return port; };
        """)
        js.evaluateScript(ExtensionShims.script.replacingOccurrences(of: "__SEARCH_WORKER_GENERATION__", with: "0"))
        XCTAssertNil(js.exception?.toString())
        js.evaluateScript("""
        globalThis.seen = [];
        const watch = (ws, name) => { ws.onopen = () => seen.push(name + ":open"); ws.onclose = (e) => seen.push(name + ":close " + e.code); };
        const kept = new WebSocket("wss://socket.test/"), closed = new WebSocket("wss://socket.test/");
        watch(kept, "kept"); watch(closed, "closed");
        closed.close();
        """)
        drain(js)
        // The browser opens both: the close came before the hello, or was lost.
        js.evaluateScript("""
        const [keptPort, closedPort] = sockets.filter((port) => port.posts.some((m) => m && m.open));
        keptPort.onMessage.fire({ opened: "" }); closedPort.onMessage.fire({ opened: "" });
        globalThis.states = [kept.readyState, closed.readyState];
        globalThis.closes = JSON.stringify(closedPort.posts.filter((m) => "close" in m));
        closedPort.onMessage.fire({ closed: 1006, reason: "", clean: false });
        """)
        drain(js)
        XCTAssertNil(js.exception?.toString())
        XCTAssertEqual(js.evaluateScript("JSON.stringify(states)")?.toString(), "[1,2]")
        XCTAssertEqual(js.evaluateScript("closes")?.toString(), #"[{"close":1000,"reason":""},{"close":1000,"reason":""}]"#, "Said again once it opened")
        XCTAssertEqual(js.evaluateScript("JSON.stringify(seen)")?.toString(), #"["kept:open","closed:close 1006"]"#)
        XCTAssertEqual(js.evaluateScript("closed.readyState")?.toInt32(), 3)
    }

    @MainActor
    func testLiveFixtureParsesWithoutWebKitErrors() async throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("ExtensionWorkerRecovery/extension")
        let fixture = try await WKWebExtension(resourceBaseURL: folder)
        XCTAssertTrue(fixture.errors.isEmpty, "The live fixture must not create WebKit manifest errors")
    }

    private func drain(_ js: JSContext) {
        for _ in 0..<40 { js.evaluateScript("void 0") }
        XCTAssertNil(js.exception?.toString())
    }
}
