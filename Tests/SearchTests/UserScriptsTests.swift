import JavaScriptCore
import WebKit
import XCTest
@testable import Search

/// User scripts (UserScripts.swift, #2019): off by default, header parsing,
/// @match / @exclude evaluation, world isolation, symlink/size/missing-match
/// safety checks, runtime JS URL guard, and Settings integration.
@MainActor
final class UserScriptsTests: XCTestCase {
    private var tempDir: URL!

    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("search-userscripts-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        try super.tearDownWithError()
    }

    func testHeaderParsingAndDefaults() {
        let source = """
        // ==UserScript==
        // @name         Video Ad Skip
        // @description  Skips mid-roll ads
        // @match        https://*.example.com/watch*
        // @match        *://video.example.org/*
        // @exclude-match https://example.com/watch/settings*
        // @exclude      *login*
        // @run-at       document-start
        // @noframes
        // @inject-into  page
        // ==/UserScript==
        window.__ran = true;
        """

        let header = UserScript.parseHeader(from: source)
        XCTAssertEqual(header.name, "Video Ad Skip")
        XCTAssertEqual(header.description, "Skips mid-roll ads")
        XCTAssertEqual(header.matches.count, 2)
        XCTAssertEqual(header.excludes.count, 2)
        XCTAssertEqual(header.runAt, .documentStart)
        XCTAssertTrue(header.noFrames)
        XCTAssertEqual(header.world, .page)

        let minimal = UserScript.parseHeader(from: "// ==UserScript==\n// @match https://example.com/*\n// ==/UserScript==\n")
        XCTAssertNil(minimal.name)
        XCTAssertEqual(minimal.runAt, .documentEnd)
        XCTAssertFalse(minimal.noFrames)
        XCTAssertEqual(minimal.world, .content)
    }

    func testMatchPatternsAndExclusions() throws {
        let scriptFile = tempDir.appendingPathComponent("adskip.js")
        let source = """
        // ==UserScript==
        // @match        https://*.example.com/watch*
        // @match        *://plain.test/*
        // @exclude-match https://sub.example.com/watch/private*
        // @exclude      *token=secret*
        // ==/UserScript==
        console.log('ok');
        """
        let header = UserScript.parseHeader(from: source)
        let script = UserScript(id: "adskip.js", file: scriptFile, header: header, source: source)

        XCTAssertEqual(script.name, "adskip", "falls back to filename without .js")
        XCTAssertTrue(script.matches(URL(string: "https://example.com/watch?v=1")))
        XCTAssertTrue(script.matches(URL(string: "https://www.example.com/watch/123")))
        XCTAssertTrue(script.matches(URL(string: "https://A.B.EXAMPLE.COM/watch")))
        XCTAssertFalse(script.matches(URL(string: "http://example.com/watch?v=1")), "scheme mismatch")
        XCTAssertFalse(script.matches(URL(string: "https://notexample.com/watch")), "suffix host must not match")
        XCTAssertFalse(script.matches(URL(string: "https://example.com/home")), "path mismatch")

        // Empty path normalizes to `/` so `*://plain.test/*` matches bare origin.
        XCTAssertTrue(script.matches(URL(string: "http://plain.test")))
        XCTAssertTrue(script.matches(URL(string: "https://plain.test/a/b")))

        // Exclusions win over matches.
        XCTAssertFalse(script.matches(URL(string: "https://sub.example.com/watch/private/1")))
        XCTAssertFalse(script.matches(URL(string: "https://example.com/watch?token=secret")))

        // Non-web schemes never match.
        XCTAssertNil(UserScriptPattern.match("file:///*"))
        XCTAssertNil(UserScriptPattern.match("search://settings/*"))
        XCTAssertNil(UserScriptPattern.match("javascript://*"))
        XCTAssertFalse(script.matches(URL(string: "search://settings")))
        XCTAssertFalse(script.matches(URL(string: "file:///tmp/test.html")))
    }

    func testTrailingSlashIsPartOfTheMatch() throws {
        // The page's own address keeps its trailing slash, so `/docs/*` covers `/docs/`.
        let docsPage = try XCTUnwrap(URL(string: "https://example.com/docs/"))
        XCTAssertEqual(UserScriptPattern.normalized(docsPage), "https://example.com/docs/")
        let docs = try XCTUnwrap(UserScriptPattern.match("https://example.com/docs/*"))
        XCTAssertTrue(docs.matches(UserScriptPattern.normalized(docsPage) ?? ""))

        // An empty path still normalizes to `/`.
        let origin = try XCTUnwrap(URL(string: "https://example.com"))
        XCTAssertEqual(UserScriptPattern.normalized(origin), "https://example.com/")

        // `@exclude` written the same way keeps the script off the admin page itself.
        let source = """
        // ==UserScript==
        // @match   https://example.com/*
        // @exclude https://example.com/admin/*
        // ==/UserScript==
        console.log('ok');
        """
        let script = UserScript(
            id: "admin.js",
            file: tempDir.appendingPathComponent("admin.js"),
            header: UserScript.parseHeader(from: source),
            source: source
        )
        XCTAssertFalse(script.matches(URL(string: "https://example.com/admin/")), "excluded trailing-slash page")
        XCTAssertTrue(script.matches(URL(string: "https://example.com/")))
    }

    /// An @exclude can't be stepped around by %-escaping the letters of its
    /// path, natively or in the page's own check, and the two agree.
    func testExcludeHoldsAgainstEscapedLetters() throws {
        let source = """
        // ==UserScript==
        // @match   https://example.com/*
        // @exclude https://example.com/admin/*
        // ==/UserScript==
        globalThis.__ran = (globalThis.__ran || 0) + 1;
        """
        let header = UserScript.parseHeader(from: source)
        let script = UserScript(id: "esc.js", file: tempDir.appendingPathComponent("esc.js"), header: header, source: source)
        XCTAssertEqual(UserScriptPattern.normalized(URL(string: "https://example.com/%61dmin/x?q=%61")!),
                       "https://example.com/admin/x?q=%61")
        XCTAssertEqual(UserScriptPattern.unescapingUnreserved("/a%2Fb%20c%7e%2D%zz%4"), "/a%2Fb%20c~-%zz%4")
        let wrapped = UserScript.wrap(source, matches: header.matches, excludes: header.excludes)
        func guardRuns(_ path: String) -> Bool {
            let ctx = JSContext()!
            ctx.evaluateScript("var location = { protocol: 'https:', hostname: 'example.com', pathname: \(SiteStyles.literal(path)), search: '' }; var __ran = 0;")
            ctx.evaluateScript(wrapped)
            return ctx.evaluateScript("__ran")?.toInt32() == 1
        }
        for path in ["/admin/", "/%61dmin/", "/%61%64%6D%69%6E/x", "/adm%69n/"] {
            XCTAssertFalse(script.matches(URL(string: "https://example.com" + path)), path)
            XCTAssertFalse(guardRuns(path), path)
        }
        for path in ["/", "/docs/", "/%2Fadmin/"] {
            XCTAssertTrue(script.matches(URL(string: "https://example.com" + path)), path)
            XCTAssertTrue(guardRuns(path), path)
        }
    }

    func testFolderLoadingSafetyAndIsolation() async throws {
        let scriptsFolder = tempDir.appendingPathComponent("Scripts", isDirectory: true)
        try FileManager.default.createDirectory(at: scriptsFolder, withIntermediateDirectories: true)

        // Valid content-world script.
        try """
        // ==UserScript==
        // @name   Clean Site
        // @match  https://example.com/*
        // @run-at document-start
        // @noframes
        // ==/UserScript==
        document.documentElement.dataset.clean = '1';
        """.write(to: scriptsFolder.appendingPathComponent("01-clean.js"), atomically: true, encoding: .utf8)

        // Valid page-world script.
        try """
        // ==UserScript==
        // @name        Fetch Hook
        // @match       https://example.com/*
        // @inject-into page
        // ==/UserScript==
        window.__hooked = true;
        """.write(to: scriptsFolder.appendingPathComponent("02-hook.js"), atomically: true, encoding: .utf8)

        // Missing @match rule -> skipped.
        try "console.log('no header');".write(to: scriptsFolder.appendingPathComponent("03-no-match.js"), atomically: true, encoding: .utf8)

        // Oversized script (> 1 MiB) -> skipped.
        let huge = "// ==UserScript==\n// @match https://example.com/*\n// ==/UserScript==\n//" + String(repeating: "a", count: UserScripts.sizeLimit)
        try huge.write(to: scriptsFolder.appendingPathComponent("04-huge.js"), atomically: true, encoding: .utf8)

        // Symlink escaping Scripts folder -> skipped.
        let outside = tempDir.appendingPathComponent("outside.js")
        try "// ==UserScript==\n// @match *://*/*\n// ==/UserScript==\n".write(to: outside, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: scriptsFolder.appendingPathComponent("05-escape.js"), withDestinationURL: outside)

        // Non-.js and hidden files -> ignored silently.
        try "readme".write(to: scriptsFolder.appendingPathComponent("README.txt"), atomically: true, encoding: .utf8)
        try "// ==UserScript==\n// @match *://*/*\n// ==/UserScript==\n".write(to: scriptsFolder.appendingPathComponent(".hidden.js"), atomically: true, encoding: .utf8)

        let store = UserScripts(folder: scriptsFolder)
        let url = URL(string: "https://example.com/page")!

        // Off by default: nothing loaded or returned.
        XCTAssertFalse(store.on)
        XCTAssertTrue(store.loaded.isEmpty)
        XCTAssertTrue(store.scripts(for: url).isEmpty)

        // Turning on scans the folder.
        store.on = true
        await store.reload().value
        XCTAssertEqual(store.loaded.map(\.id), ["01-clean.js", "02-hook.js"])
        XCTAssertEqual(store.skipped.map(\.id), ["03-no-match.js", "04-huge.js", "05-escape.js"])

        // World isolation: never Web.world.
        XCTAssertEqual(store.loaded[0].world, .content)
        XCTAssertTrue(store.loaded[0].world.contentWorld === UserScripts.world)
        XCTAssertFalse(store.loaded[0].world.contentWorld === Web.world)
        XCTAssertEqual(store.loaded[0].script.injectionTime, .atDocumentStart)
        XCTAssertTrue(store.loaded[0].script.isForMainFrameOnly)

        XCTAssertEqual(store.loaded[1].world, .page)
        XCTAssertTrue(store.loaded[1].world.contentWorld === WKContentWorld.page)
        XCTAssertFalse(store.loaded[1].world.contentWorld === Web.world)
        // A page-world script at document-end: checked at document start,
        // before the page's own script, and only in the main frame.
        XCTAssertEqual(store.loaded[1].script.injectionTime, .atDocumentStart)
        XCTAssertTrue(store.loaded[1].script.isForMainFrameOnly)

        // Matching normal tab returns cached WKUserScript instances (identity stability for Tab.arm).
        let first = store.scripts(for: url)
        let second = store.scripts(for: url)
        XCTAssertEqual(first.count, 2)
        XCTAssertTrue(first.elementsEqual(second, by: ===))

        // Private (shy) tabs never receive user scripts.
        XCTAssertTrue(store.scripts(for: url, shy: true).isEmpty)

        // Non-matching site receives none.
        XCTAssertTrue(store.scripts(for: URL(string: "https://other.example.org/")).isEmpty)

        // Turning off clears loaded scripts and stops injection.
        store.on = false
        XCTAssertTrue(store.loaded.isEmpty)
        XCTAssertTrue(store.scripts(for: url).isEmpty)
    }

    func testWrappedRuntimeGuardInJavaScriptCore() throws {
        let source = """
        // ==UserScript==
        // @match   https://*.example.com/watch*
        // @exclude https://example.com/watch/blocked*
        // ==/UserScript==
        globalThis.__ran = (globalThis.__ran || 0) + 1; // trailing comment with no newline
        """.trimmingCharacters(in: .newlines)

        let header = UserScript.parseHeader(from: source)
        let wrapped = UserScript.wrap(source, matches: header.matches, excludes: header.excludes)

        func run(protocol proto: String, host: String, path: String, search: String = "") -> Int {
            let ctx = JSContext()!
            var jsError: String?
            ctx.exceptionHandler = { _, exc in jsError = exc?.toString() }
            ctx.evaluateScript("""
            var location = {
              protocol: \(SiteStyles.literal(proto)),
              hostname: \(SiteStyles.literal(host)),
              pathname: \(SiteStyles.literal(path)),
              search: \(SiteStyles.literal(search))
            };
            var __ran = 0;
            """)
            ctx.evaluateScript(wrapped)
            XCTAssertNil(jsError, "wrapped script threw: \(jsError ?? "")")
            return Int(ctx.objectForKeyedSubscript("__ran")?.toInt32() ?? 0)
        }

        XCTAssertEqual(run(protocol: "https:", host: "www.example.com", path: "/watch", search: "?v=42"), 1)
        XCTAssertEqual(run(protocol: "https:", host: "example.com", path: "/watch/blocked"), 0, "excluded path must not run")
        XCTAssertEqual(run(protocol: "https:", host: "checkout.stripe.com", path: "/watch"), 0, "cross-origin subframe must not run")
        XCTAssertEqual(run(protocol: "search:", host: "example.com", path: "/watch"), 0, "internal protocol must not run")
    }

    func testPageWorldScriptsStayInTheMainFrameUnlessAtDocumentStart() {
        func header(_ lines: String) -> UserScript.Header {
            UserScript.parseHeader(from: "// ==UserScript==\n// @match https://example.com/*\n\(lines)// ==/UserScript==\n")
        }
        func script(_ lines: String) -> WKUserScript {
            UserScript(id: "t.js", file: tempDir.appendingPathComponent("t.js"), header: header(lines), source: "1;").script
        }
        // Page world: main frame only at document-end or -idle, every frame at start.
        XCTAssertTrue(script("// @inject-into page\n").isForMainFrameOnly)
        XCTAssertTrue(script("// @inject-into page\n// @run-at document-idle\n").isForMainFrameOnly)
        XCTAssertFalse(script("// @inject-into page\n// @run-at document-start\n").isForMainFrameOnly)
        XCTAssertTrue(script("// @inject-into page\n// @run-at document-start\n// @noframes\n").isForMainFrameOnly)
        // Its own world: every frame unless @noframes, at the time it asked for.
        XCTAssertFalse(script("").isForMainFrameOnly)
        XCTAssertEqual(script("").injectionTime, .atDocumentEnd)
        XCTAssertTrue(script("// @noframes\n").isForMainFrameOnly)
    }

    /// A page that replaces RegExp.prototype.test or Array.prototype.some
    /// after the check can't make a page-world script run where it doesn't match.
    func testPageWorldGuardTakesItsBuiltInsBeforeThePage() throws {
        let source = "// ==UserScript==\n// @match https://example.com/*\n// @inject-into page\n// ==/UserScript==\nglobalThis.__ran = (globalThis.__ran || 0) + 1;"
        let header = UserScript.parseHeader(from: source)
        let wrapped = UserScript.wrap(source, matches: header.matches, excludes: header.excludes, deferred: true)

        func run(host: String) -> Int {
            let ctx = JSContext()!
            var jsError: String?
            ctx.exceptionHandler = { _, exc in jsError = exc?.toString() }
            ctx.evaluateScript("""
            var location = { protocol: 'https:', hostname: \(SiteStyles.literal(host)), pathname: '/', search: '' };
            var __ran = 0, __later = [];
            function EventTarget() {}
            EventTarget.prototype.addEventListener = function (type, fn) { if (type === 'DOMContentLoaded') __later.push(fn); };
            var document = Object.create(EventTarget.prototype);
            document.readyState = 'loading';
            """)
            // Document start: the check runs now.
            ctx.evaluateScript(wrapped)
            // Then the page's own script replaces the built-ins.
            ctx.evaluateScript("""
            RegExp.prototype.test = function () { return true; };
            RegExp.prototype.exec = function () { return []; };
            Array.prototype.some = function () { return true; };
            String.prototype.toLowerCase = function () { return 'https:'; };
            """)
            XCTAssertEqual(ctx.evaluateScript("__ran")?.toInt32(), 0, "waits for DOMContentLoaded")
            ctx.evaluateScript("for (var i = 0; i < __later.length; i++) __later[i]();")
            XCTAssertNil(jsError, "wrapped script threw: \(jsError ?? "")")
            return Int(ctx.evaluateScript("__ran")?.toInt32() ?? 0)
        }
        XCTAssertEqual(run(host: "example.com"), 1)
        XCTAssertEqual(run(host: "evil.example.org"), 0, "a frame or page it doesn't match never runs it")
    }

    func testReloadReadsAtMostAHundredFilesOffTheMainThread() async throws {
        let folder = tempDir.appendingPathComponent("Scripts", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for n in 1...(UserScripts.fileLimit + 5) {
            try "// ==UserScript==\n// @match https://example.com/*\n// ==/UserScript==\n".write(
                to: folder.appendingPathComponent(String(format: "s%03d.js", n)), atomically: true, encoding: .utf8)
        }
        XCTAssertEqual(UserScripts.fileLimit, 100)
        let (found, skipped) = await Task.detached { UserScripts.scan(folder) }.value
        XCTAssertEqual(found.count, 100)
        XCTAssertEqual(found.first?.id, "s001.js")
        XCTAssertEqual(found.last?.id, "s100.js")
        XCTAssertEqual(skipped.map(\.id), ["5 more files"])

        let store = UserScripts(folder: folder)
        store.on = true
        await store.reload().value
        XCTAssertEqual(store.loaded.count, 100)
        XCTAssertEqual(store.skipped.count, 1)
    }

    /// The list loads in the background, so tabs restored at launch may arm
    /// before it is there: the first scan's end is announced (Browser re-arms
    /// every tab on it, for its next load, never reloading a page), with the
    /// scripts already in place when it fires.
    func testFirstScanAnnouncesItselfOnceTheScriptsAreThere() async throws {
        let folder = tempDir.appendingPathComponent("Scripts", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "// ==UserScript==\n// @match https://example.com/*\n// ==/UserScript==\n".write(
            to: folder.appendingPathComponent("a.js"), atomically: true, encoding: .utf8)
        let store = UserScripts(folder: folder)
        var seen: [Int] = []
        let watch = store.changed.sink { seen.append(store.loaded.count) }
        defer { watch.cancel() }
        store.on = true
        XCTAssertTrue(store.loaded.isEmpty, "read in the background")
        try await wait { !seen.isEmpty }
        XCTAssertEqual(seen, [1], "announced once, after the scan, with the script loaded")
        XCTAssertEqual(store.scripts(for: URL(string: "https://example.com/")).count, 1)
    }

    func testChatGPTExampleOnlyAnswersTheTwoTelemetryPosts() async throws {
        _ = NSApplication.shared
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Examples/UserScripts/chatgpt-telemetry.user.js")
        let source = try String(contentsOf: file, encoding: .utf8)
        let script = UserScript(id: file.lastPathComponent, file: file,
                                header: UserScript.parseHeader(from: source), source: source)
        let site = try XCTUnwrap(URL(string: "https://chatgpt.com/"))
        XCTAssertTrue(script.matches(site))
        XCTAssertFalse(script.matches(try XCTUnwrap(URL(string: "https://other.example/"))))
        XCTAssertTrue(script.script.isForMainFrameOnly)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // Install the stub before the example so even a regression stays offline.
        configuration.userContentController.addUserScript(WKUserScript(
            source: "window.fetch = async () => new Response('forwarded')",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.userContentController.addUserScript(script.script)
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.loadHTMLString("<title>Local fixture</title>", baseURL: site)
        let deadline = Date().addingTimeInterval(5)
        while (web.title != "Local fixture" || web.isLoading) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let responses = try await web.callAsyncJavaScript("""
            const path = '/ces/v1/rgstr?k=client-test', post = {method: 'POST'};
            const flush = new Request(new URL('/ces/statsc/flush', location.href), post);
            const results = await Promise.all([
              fetch(path, post), fetch(flush), fetch(path), fetch(flush, {method: 'GET'}),
              fetch('/ces/v1/rgstr?k=other', post), fetch('/ces/statsc/flush-more', post),
              fetch('https://other.example' + path, post), fetch('/backend-api/conversation', post)
            ].map(async request => (await request).text()));
            try { await fetch(path, {...post, signal: AbortSignal.abort()}); }
            catch (error) { results.push(error.name); }
            return results;
            """, in: nil, contentWorld: .page)
        XCTAssertEqual(responses as? [String], ["{}", "{}"] + Array(repeating: "forwarded", count: 6) + ["AbortError"])
    }

    func testPreferenceOffByDefaultAndFindableInSettings() {
        let key = "sites.scripts"
        let saved = Store.settings.object(forKey: key)
        let savedOn = UserScripts.shared.on
        defer {
            Store.settings.set(saved, forKey: key)
            UserScripts.shared.on = savedOn
        }
        Store.settings.removeObject(forKey: key)

        let prefs = Preferences()
        XCTAssertFalse(prefs.userScripts)
        XCTAssertFalse(UserScripts.shared.on)
        XCTAssertNil(Store.settings.object(forKey: key), "nothing written until turned on")

        let row = SettingsIndex.item(key)
        XCTAssertEqual(row?.keys, [key])
        XCTAssertEqual(row?.within, "pages.extras")
        XCTAssertEqual(row?.advanced, true)
        XCTAssertEqual(row?.group, "pages")
        for word in ["userscript", "greasemonkey", "tampermonkey", "page scripts"] {
            XCTAssertTrue(SettingsIndex.find(word).contains { $0.id == key }, word)
        }

        XCTAssertTrue(SettingsIndex.apply(key, true, to: prefs))
        XCTAssertTrue(prefs.userScripts)
        XCTAssertTrue(UserScripts.shared.on)
        XCTAssertTrue(Preferences().userScripts)
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for the scripts folder")
    }
}
