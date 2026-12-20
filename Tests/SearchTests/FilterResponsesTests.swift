import WebKit
import XCTest
@testable import Search

@MainActor
final class FilterResponsesTests: XCTestCase {
    private let rules = """
    ||alpha.example/events/$xhr,redirect=noopjson
    ||alpha.example/events/
    /record?kind=sample$xmlhttprequest
    /record?kind=sample$redirect=noopjson,domain=alpha.example|beta.example,xmlhttprequest
    @@||alpha.example/events/keep$xhr
    @@||other.example/events/
    @@/record?kind=sample$domain=beta.example
    @@||alpha.example/account$document
    """

    func testOnlySupportedScopedRulesQualify() {
        let result = FilterRules.convert(rules)
        XCTAssertEqual(result.skipped, 0)
        let responses = result.responses
        XCTAssertNotNil(responses.script(for: "alpha.example"))
        XCTAssertNotNil(responses.script(for: "beta.example"))
        XCTAssertNil(responses.script(for: "notalpha.example"))
        XCTAssertNil(responses.script(for: "other.example"))
        for text in [
            "||alpha.example/events/",
            "||alpha.example/events/$xhr,redirect=https://other.example",
            "||alpha.example/events/$script,redirect=noopjs",
            "||alpha.example/events/$xhr,redirect=noopjson,redirect=nooptext",
            "||alpha.example/a*b*c$xhr,redirect=noopjson",
            "||alpha.example/events/$image\n||alpha.example/events/$xhr,redirect-rule=noopjson",
            "||alpha.example/events/$xhr,redirect-rule=noopjson",
            "/record*send\n/record*send$xhr,redirect=noopjson,domain=alpha.example",
            "/record\n/record$xhr,redirect=noopjson",
            "/record\n/record$xhr,redirect=noopjson,domain=alpha.example,third-party",
            "/record\n/record$xhr,redirect=noopjson,domain=alpha.example|~beta.example",
        ] {
            XCTAssertNil(FilterRules.convert(text).responses.script(for: "alpha.example"), text)
        }
    }

    func testRedirectSuppliesABlockAndConditionalRedirectNeedsOne() throws {
        let direct = FilterRules.convert("||alpha.example/events/$redirect=noop.json")
        XCTAssertEqual(direct.count, 1)
        XCTAssertEqual(direct.skipped, 0)
        let rule = try XCTUnwrap(direct.chunks.first?.first)
        let trigger = try XCTUnwrap(rule["trigger"] as? FilterRules.Rule)
        XCTAssertEqual(trigger["resource-type"] as? [String], ["fetch", "raw"])
        XCTAssertEqual(trigger["load-type"] as? [String], ["first-party"])
        XCTAssertEqual(trigger["if-domain"] as? [String], ["*alpha.example"])
        XCTAssertEqual(rule["action"] as? [String: String], ["type": "block"])
        XCTAssertNotNil(direct.responses.script(for: "sub.alpha.example"))
        let conditional = "||alpha.example/events/$xhr,redirect-rule=nooptext"
        let block = "||alpha.example/events/$xmlhttprequest"
        for input in [conditional + "\n" + block, block + "\n" + conditional] {
            let result = FilterRules.convert(input)
            XCTAssertEqual(result.count, 1)
            XCTAssertEqual(result.skipped, 0)
            XCTAssertNotNil(result.responses.script(for: "alpha.example"))
        }
        let scoped = "||alpha.example/events/$domain=alpha.example,xmlhttprequest,1p"
        XCTAssertNotNil(FilterRules.convert(scoped + "\n" + conditional).responses.script(for: "alpha.example"))
        for narrower in ["3p", "image", "match-case", "domain=beta.example"] {
            let rules = FilterRules.convert("||alpha.example/events/$" + narrower + "\n" + conditional)
            XCTAssertNil(rules.responses.script(for: "alpha.example"), narrower)
        }
        let alone = FilterRules.convert(conditional)
        XCTAssertTrue(alone.chunks.isEmpty)
        XCTAssertEqual(alone.skipped, 1)
        XCTAssertNil(alone.responses.script(for: "alpha.example"))
    }

    func testResourcesAndMethodsInWebKit() async throws {
        let result = FilterRules.convert("""
        ||alpha.example/api/*/result^$xhr,redirect=noopjson
        ||alpha.example/note|$xhr,redirect=noop.txt,match-case
        ||alpha.example/lib$xhr,redirect=noopjs
        ||alpha.example/style$xhr,redirect=noop.css
        ||alpha.example/frame$xhr,redirect=noopframe
        ||alpha.example/conflict$xhr,redirect=nooptext
        ||alpha.example/conflict$xhr,redirect=noopjson
        @@||alpha.example/api/keep/$xhr
        """)
        XCTAssertEqual(result.skipped, 0)
        let source = try XCTUnwrap(result.responses.script(for: "sub.alpha.example"))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        for script in ["window.fetch = async () => new Response('original')", source] {
            config.userContentController.addUserScript(WKUserScript(
                source: script,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            ))
        }
        let web = WKWebView(frame: .zero, configuration: config)
        web.loadHTMLString("<title>Local</title>", baseURL: URL(string: "https://sub.alpha.example/"))
        for _ in 0..<250 where web.isLoading {
            try await Task.sleep(for: .milliseconds(20))
        }
        let values = try await web.callAsyncJavaScript("""
        const results = [];
        for (const method of ['GET', 'POST', 'HEAD', 'PUT', 'DELETE']) {
          const reply = await fetch('/api/v2/result?q=1', {method});
          results.push(reply.headers.get('Content-Type') + ':' + await reply.text());
        }
        for (const path of ['/note', '/lib', '/style', '/frame']) {
          results.push((await fetch(path)).headers.get('Content-Type'));
        }
        for (const path of ['/NOTE', '/note2', '/api/a/results', '/api/keep/result', '/conflict']) {
          results.push(await (await fetch(path)).text());
        }
        for (const method of ['GET', 'POST', 'PUT']) {
          const reply = await new Promise((resolve, reject) => {
            const xhr = new XMLHttpRequest();
            xhr.open(method, '/api/v2/result');
            xhr.responseType = 'json';
            xhr.onload = () => resolve(xhr.status + ':' + JSON.stringify(xhr.response));
            xhr.onerror = () => reject(Error('local XHR failed'));
            xhr.send();
          });
          results.push(reply);
        }
        return results;
        """, in: nil, contentWorld: .page)
        let json = "application/json:{}"
        let expected = [
            json,
            json,
            "application/json:",
            json,
            json,
            "text/plain",
            "application/javascript",
            "text/css",
            "text/html",
        ]
        XCTAssertEqual(
            values as? [String],
            expected + Array(repeating: "original", count: 5)
                + Array(repeating: "200:{}", count: 3)
        )
    }

    func testExceptionsCanExcludeOneSiteOrTheWholePair() {
        let pair = """
        /log$xhr,redirect=noopjson,domain=alpha.example|beta.example
        /log$xhr
        """
        let allow = FilterRules.convert(pair + "\n@@||alpha.example^$document").responses
        XCTAssertNil(allow.script(for: "alpha.example"))
        XCTAssertNotNil(allow.script(for: "beta.example"))
        let both = FilterRules.convert(pair + "\n@@/^[a-z]+:/$xhr")
        XCTAssertNil(both.responses.script(for: "alpha.example"))
        XCTAssertNil(both.responses.script(for: "beta.example"))
        XCTAssertEqual(both.skipped, 0)
    }

    func testResponseFollowsTheInstalledListAndSitePause() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let suite = "responses-\(UUID())"
        let settings = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { settings.removePersistentDomain(forName: suite) }
        let store = try XCTUnwrap(WKContentRuleListStore(url: directory))
        let shield = Shield(store: store, settings: settings)
        let filters = CustomFilters(settings: settings, cache: directory, store: store, shield: shield)
        filters.save(rules)
        filters.setEnabled(true)
        defer { filters.setEnabled(false) }
        try await waitForFilters(filters)
        let site = try XCTUnwrap(URL(string: "https://alpha.example/"))
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let controller = configuration.userContentController
        controller.addUserScript(WKUserScript(
            source: "window.fetch = async () => new Response('forwarded')",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        let web = WKWebView(frame: .zero, configuration: configuration)
        shield.enabled = false
        XCTAssertNil(shield.responseScript(for: site, in: web))
        shield.enabled = true
        let script = try XCTUnwrap(shield.responseScript(for: site, in: web))
        XCTAssertTrue(script.isForMainFrameOnly)
        controller.addUserScript(script)
        func load(_ url: URL) async throws {
            web.loadHTMLString("<title>Fixture</title>", baseURL: url)
            for _ in 0..<250 where web.isLoading || web.url != url {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(web.url, url)
        }
        try await load(site)
        let replies = try await web.callAsyncJavaScript("""
        const post = {method:'POST'};
        const request = new Request(new URL('/events/send', location.href), post);
        const results = await Promise.all([
          fetch(request), fetch('/app/record?kind=sample-1', post),
          fetch(request, {method:'GET'}), fetch('/events/keep', post),
          fetch('/events/send'), fetch('/control', post),
          fetch('https://other.example/events/send', post), fetch('/record?kind=other', post)
        ].map(async p => (await p).text()));
        try { await fetch('/events/send', {...post, signal: AbortSignal.abort()}); }
        catch (error) { results.push(error.name); }
        return results;
        """, in: nil, contentWorld: .page)
        XCTAssertEqual(replies as? [String], [
            "{}",
            "{}",
            "{}",
            "forwarded",
            "{}",
            "forwarded",
            "forwarded",
            "forwarded",
            "AbortError",
        ])
        func checkForwarded() async throws {
            let reply = try await web.callAsyncJavaScript("""
            return (await fetch('/events/send', {method:'POST'})).text();
            """, in: nil, contentWorld: .page)
            XCTAssertEqual(reply as? String, "forwarded")
        }
        shield.pause("alpha.example", true)
        XCTAssertNil(shield.responseScript(for: site, in: web))
        try await checkForwarded()
        shield.resumeBlocking(on: "alpha.example")
        try await load(site.appendingPathComponent("account"))
        try await checkForwarded()
        try await load(try XCTUnwrap(URL(string: "https://other.example/")))
        try await checkForwarded()

        let restoredShield = Shield(store: store, settings: settings)
        var preparations = 0
        let restored = CustomFilters(
            settings: settings,
            cache: directory,
            store: store,
            shield: restoredShield,
            onPrepare: { preparations += 1 }
        )
        restored.start()
        try await waitForFilters(restored)
        XCTAssertEqual(preparations, 0, "Expected the cached list")
        XCTAssertNotNil(restoredShield.responseScript(for: site, in: web))
        restored.save("||alpha.example/events/")
        for _ in 0..<500 where restored.ruleCount != 1 {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(preparations, 1)
        XCTAssertNil(restoredShield.responseScript(for: site, in: web))
        restored.setEnabled(false)
        filters.setEnabled(false)
        XCTAssertNil(shield.responseScript(for: site, in: web))
    }

    private func waitForFilters(_ filters: CustomFilters) async throws {
        for _ in 0..<500 where filters.ruleCount == 0 && filters.trouble == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(filters.trouble)
        XCTAssertGreaterThan(filters.ruleCount, 0)
    }
}
